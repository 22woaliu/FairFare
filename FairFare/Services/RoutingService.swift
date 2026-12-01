import Foundation
import CoreLocation

struct CalculatedRoute {
    let distanceKm: Double
    let coordinates: [CLLocationCoordinate2D]
}

@MainActor
enum RoutingService {
    private static var nextRequestAt = Date.distantPast

    static func route(from origin: LocationSelection, to destination: LocationSelection, vehicle: VehicleType) async throws -> CalculatedRoute {
        try KhulnaDistrict.validate()
        guard KhulnaDistrict.contains(origin.coordinate), KhulnaDistrict.contains(destination.coordinate) else {
            throw FairFareError.outsideKhulna
        }
        let start = CLLocation(latitude: origin.latitude, longitude: origin.longitude)
        let end = CLLocation(latitude: destination.latitude, longitude: destination.longitude)
        guard start.distance(from: end) >= 5 else { throw FairFareError.identicalLocations }

        let points: [[String: Any]] = [origin, destination].map { ["lat": $0.latitude, "lon": $0.longitude, "type": "break"] }
        let payload: [String: Any] = ["locations": points, "costing": vehicle == .rickshaw ? "bicycle" : "auto",
                                      "directions_options": ["units": "kilometers"]]
        guard let body = try? JSONSerialization.data(withJSONObject: payload),
              let url = URL(string: "https://valhalla1.openstreetmap.de/route") else {
            throw FairFareError.routingUnavailable
        }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("FairFare-iOS/1.0", forHTTPHeaderField: "User-Agent")

        try await waitForRequestSlot()
        guard let result = try? await URLSession.shared.data(for: request) else {
            throw FairFareError.routingUnavailable
        }
        let (data, response) = result
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw (400..<500).contains(status) ? FairFareError.routeUnavailable : FairFareError.routingUnavailable
        }
        guard let decoded = try? JSONDecoder().decode(ValhallaResponse.self, from: data) else {
            throw FairFareError.routingUnavailable
        }
        guard let trip = decoded.trip, trip.summary.length.isFinite, trip.summary.length > 0 else {
            throw FairFareError.routeUnavailable
        }
        guard trip.locations.count == 2 else { throw FairFareError.routeTooFarFromRoad }
        let snapped = trip.locations.map { CLLocation(latitude: $0.lat, longitude: $0.lon) }
        guard snapped[0].distance(from: start) <= 750, snapped[1].distance(from: end) <= 750 else {
            throw FairFareError.routeTooFarFromRoad
        }
        guard let shape = trip.legs.first?.shape, let coordinates = decodePolyline6(shape), coordinates.count >= 2 else {
            throw FairFareError.routeUnavailable
        }
        return CalculatedRoute(distanceKm: trip.summary.length, coordinates: coordinates)
    }

    private static func waitForRequestSlot() async throws {
        let start = max(Date(), nextRequestAt)
        nextRequestAt = start.addingTimeInterval(1)
        let delay = start.timeIntervalSinceNow
        if delay > 0 { try await Task.sleep(for: .seconds(delay)) }
    }

    private static func decodePolyline6(_ encoded: String) -> [CLLocationCoordinate2D]? {
        let bytes = Array(encoded.utf8)
        var index = 0, latitude = 0, longitude = 0
        var coordinates: [CLLocationCoordinate2D] = []
        while index < bytes.count {
            guard let latitudeDelta = decodeValue(bytes, &index), let longitudeDelta = decodeValue(bytes, &index) else { return nil }
            latitude += latitudeDelta
            longitude += longitudeDelta
            let coordinate = CLLocationCoordinate2D(latitude: Double(latitude) / 1e6, longitude: Double(longitude) / 1e6)
            guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
            coordinates.append(coordinate)
        }
        return coordinates
    }

    private static func decodeValue(_ bytes: [UInt8], _ index: inout Int) -> Int? {
        var result = 0, shift = 0
        while index < bytes.count {
            let chunk = Int(bytes[index]) - 63
            index += 1
            guard (0...63).contains(chunk), shift <= 30 else { return nil }
            result |= (chunk & 0x1f) << shift
            shift += 5
            if chunk < 0x20 { return (result & 1) == 1 ? ~(result >> 1) : result >> 1 }
        }
        return nil
    }

    private struct ValhallaResponse: Decodable {
        struct Trip: Decodable {
            struct Summary: Decodable { let length: Double }
            struct Point: Decodable { let lat: Double; let lon: Double }
            struct Leg: Decodable { let shape: String }
            let summary: Summary
            let locations: [Point]
            let legs: [Leg]
        }
        let trip: Trip?
    }
}
