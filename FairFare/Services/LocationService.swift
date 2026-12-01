import Foundation
import CoreLocation
import MapKit
import Combine

enum KhulnaDistrict {
    private typealias Boundary = (polygons: [[[[Double]]]], region: MKCoordinateRegion)
    private static let boundary = loadBoundary()

    static var searchRegion: MKCoordinateRegion { boundary?.region ?? MKCoordinateRegion() }

    static func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
        guard let polygons = boundary?.polygons else { return false }
        return polygons.contains { polygon in
            guard let exterior = polygon.first, isInside(coordinate, ring: exterior) else { return false }
            return !polygon.dropFirst().contains { isInside(coordinate, ring: $0) }
        }
    }

    static func validate() throws {
        guard boundary != nil else { throw FairFareError.boundaryUnavailable }
    }

    private static func loadBoundary() -> Boundary? {
        guard let url = Bundle.main.url(forResource: "khulna_district_boundary", withExtension: "geojson"),
              let file = try? JSONDecoder().decode(BoundaryFile.self, from: Data(contentsOf: url)),
              let khulna = file.features.first(where: { $0.properties.shapeName == "Khulna" }),
              khulna.geometry.type == "MultiPolygon" else { return nil }
        let points = khulna.geometry.coordinates.flatMap { $0 }.flatMap { $0 }
        guard points.allSatisfy({ $0.count >= 2 }) else { return nil }
        let lons = points.map { $0[0] }
        let lats = points.map { $0[1] }
        guard let minLon = lons.min(), let maxLon = lons.max(), let minLat = lats.min(), let maxLat = lats.max() else {
            return nil
        }
        let center = CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2)
        let span = MKCoordinateSpan(latitudeDelta: (maxLat - minLat) * 1.05, longitudeDelta: (maxLon - minLon) * 1.05)
        return (khulna.geometry.coordinates, MKCoordinateRegion(center: center, span: span))
    }

    private static func isInside(_ coordinate: CLLocationCoordinate2D, ring: [[Double]]) -> Bool {
        guard ring.count >= 3 else { return false }
        var inside = false
        var previous = ring[ring.count - 1]
        for current in ring {
            let (lon1, lat1, lon2, lat2) = (current[0], current[1], previous[0], previous[1])
            if (lat1 > coordinate.latitude) != (lat2 > coordinate.latitude),
               coordinate.longitude < (lon2 - lon1) * (coordinate.latitude - lat1) / (lat2 - lat1) + lon1 {
                inside.toggle()
            }
            previous = current
        }
        return inside
    }

    private struct BoundaryFile: Decodable {
        struct Feature: Decodable {
            struct Properties: Decodable { let shapeName: String }
            struct Geometry: Decodable { let type: String; let coordinates: [[[[Double]]]] }
            let properties: Properties
            let geometry: Geometry
        }
        let features: [Feature]
    }
}

@MainActor
final class LocationService: NSObject, ObservableObject, CLLocationManagerDelegate, MKLocalSearchCompleterDelegate {
    @Published private(set) var suggestions: [LocationField: [MKLocalSearchCompletion]] = [:]
    @Published private(set) var isChecking: [LocationField: Bool] = [:]
    @Published private(set) var searchError: String?

    private static let maxSuggestions = 6
    private static let checkBatchSize = 3

    private let locationManager = CLLocationManager()
    private var completers: [LocationField: MKLocalSearchCompleter] = [:]
    private var checkTasks: [LocationField: Task<Void, Never>] = [:]
    private var verdicts: [String: Bool] = [:]
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        locationManager.delegate = self
        for field in [LocationField.pickup, .destination] {
            let completer = MKLocalSearchCompleter()
            completer.delegate = self
            completer.resultTypes = [.address, .pointOfInterest]
            completer.region = KhulnaDistrict.searchRegion
            completers[field] = completer
        }
    }

    func updateQuery(_ query: String, for field: LocationField) {
        checkTasks[field]?.cancel()
        suggestions[field] = []
        isChecking[field] = false
        searchError = nil
        guard (try? KhulnaDistrict.validate()) != nil else {
            searchError = FairFareError.boundaryUnavailable.localizedDescription
            return
        }
        completers[field]?.queryFragment = query.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func resolve(_ completion: MKLocalSearchCompletion) async throws -> LocationSelection {
        try KhulnaDistrict.validate()
        guard let coordinate = try? await mapCoordinate(for: completion) else {
            throw FairFareError.locationNotFound(completion.title)
        }
        guard KhulnaDistrict.contains(coordinate) else { throw FairFareError.outsideKhulna }
        let name = completion.subtitle.isEmpty ? completion.title : "\(completion.title), \(completion.subtitle)"
        return LocationSelection(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    func currentLocation() async throws -> LocationSelection {
        try KhulnaDistrict.validate()
        guard CLLocationManager.locationServicesEnabled() else { throw FairFareError.locationUnavailable }
        let location = try await awaitLocation()
        let coordinate = location.coordinate
        guard KhulnaDistrict.contains(coordinate) else { throw FairFareError.outsideKhulna }
        let mapItems = try? await MKReverseGeocodingRequest(location: location)?.mapItems
        let name = mapItems?.first?.name ?? "Current Location"
        return LocationSelection(name: name, latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    func completerDidUpdateResults(_ completer: MKLocalSearchCompleter) {
        guard let field = lookupField(of: completer), !completer.queryFragment.isEmpty else { return }
        checkTasks[field]?.cancel()
        let candidates = Array(completer.results.prefix(Self.maxSuggestions))
        checkTasks[field] = Task { await self.verify(candidates, for: field) }
    }

    func completer(_ completer: MKLocalSearchCompleter, didFailWithError error: Error) {
        guard let field = lookupField(of: completer) else { return }
        checkTasks[field]?.cancel()
        suggestions[field] = []
        isChecking[field] = false
        searchError = "Location search failed: \(error.localizedDescription)"
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if locationContinuation != nil { continueLocationRequest() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last, location.horizontalAccuracy >= 0 {
            finishLocation(.success(location))
        } else {
            finishLocation(.failure(FairFareError.locationUnavailable))
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let isDenied = (error as? CLError)?.code == .denied
        finishLocation(.failure(isDenied ? FairFareError.permissionDenied : FairFareError.locationUnavailable))
    }

    private func mapCoordinate(for completion: MKLocalSearchCompletion) async throws -> CLLocationCoordinate2D? {
        let request = MKLocalSearch.Request(completion: completion)
        request.region = KhulnaDistrict.searchRegion
        let coordinate = try await MKLocalSearch(request: request).start().mapItems.first?.location.coordinate
        return coordinate.flatMap { CLLocationCoordinate2DIsValid($0) ? $0 : nil }
    }

    private func verify(_ candidates: [MKLocalSearchCompletion], for field: LocationField) async {
        isChecking[field] = true
        var outcomes = [Bool?](repeating: nil, count: candidates.count)
        for start in stride(from: 0, to: candidates.count, by: Self.checkBatchSize) {
            let indexes = start..<min(start + Self.checkBatchSize, candidates.count)
            let batch = await withTaskGroup(of: (Int, Bool?).self, returning: [(Int, Bool?)].self) { group in
                for index in indexes {
                    group.addTask { [weak self] in (index, await self?.isInKhulna(candidates[index])) }
                }
                return await group.reduce(into: [(Int, Bool?)]()) { $0.append($1) }
            }
            guard !Task.isCancelled else { return }
            for (index, outcome) in batch { outcomes[index] = outcome }
        }
        guard !Task.isCancelled else { return }
        suggestions[field] = candidates.indices.compactMap { outcomes[$0] == true ? candidates[$0] : nil }
        searchError = outcomes.contains { $0 == nil } ? "Some matches could not be checked and were hidden." : nil
        isChecking[field] = false
    }

    private func isInKhulna(_ completion: MKLocalSearchCompletion) async -> Bool? {
        let key = "\(completion.title)|\(completion.subtitle)"
        if let verdict = verdicts[key] { return verdict }
        do {
            let verdict = try await mapCoordinate(for: completion).map(KhulnaDistrict.contains) ?? false
            verdicts[key] = verdict
            return verdict
        } catch {
            return nil
        }
    }

    private func lookupField(of completer: MKLocalSearchCompleter) -> LocationField? { completers.first { $0.value === completer }?.key }

    private func awaitLocation() async throws -> CLLocation {
        try await withCheckedThrowingContinuation { continuation in
            guard locationContinuation == nil else { return continuation.resume(throwing: FairFareError.locationUnavailable) }
            locationContinuation = continuation
            continueLocationRequest()
        }
    }

    private func continueLocationRequest() {
        switch locationManager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse: locationManager.requestLocation()
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .denied, .restricted: finishLocation(.failure(FairFareError.permissionDenied))
        @unknown default: finishLocation(.failure(FairFareError.locationUnavailable))
        }
    }

    private func finishLocation(_ result: Result<CLLocation, Error>) {
        locationContinuation?.resume(with: result)
        locationContinuation = nil
    }
}
