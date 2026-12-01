import Foundation
import CoreLocation
import FirebaseAuth
import FirebaseFirestore

struct FirestoreService {
    private let db = Firestore.firestore()
    private let routeToleranceMeters = 500.0

    func saveUser(_ user: UserModel) async throws {
        try await write(db.collection("users").document(user.uid), user, merge: true)
    }

    func fetchUser(uid: String) async throws -> UserModel? {
        try await db.collection("users").document(uid).getDocument().data(as: UserModel.self)
    }

    func fetchVehicleRate(_ vehicle: VehicleType) async throws -> VehicleRate {
        let path = "vehicles/\(vehicle.rawValue)"
        let snapshot = try await db.collection("vehicles").document(vehicle.rawValue).getDocument()
        guard snapshot.exists else { throw FairFareError.vehicleMissing(path) }
        let rate: VehicleRate
        do {
            rate = try snapshot.data(as: VehicleRate.self)
        } catch let error as DecodingError {
            let problem = Self.describe(error)
            throw FairFareError.vehicleFieldInvalid("\(path).\(problem.field) \(problem.reason)")
        }
        if let problem = FareCalculator.invalidField(in: rate) {
            throw FairFareError.vehicleFieldInvalid("\(path).\(problem.field) \(problem.reason)")
        }
        return rate
    }

    private static func describe(_ error: DecodingError) -> (field: String, reason: String) {
        switch error {
        case .keyNotFound(let key, _):
            return (key.stringValue, "is missing")
        case .typeMismatch(let type, let context), .valueNotFound(let type, let context):
            let expected = type == Bool.self ? "true or false" : type == String.self ? "text" : "a number"
            return (context.codingPath.last?.stringValue ?? "document", "must be \(expected)")
        default:
            return ("document", "could not be read")
        }
    }

    func findRouteFare(pickup: LocationSelection, destination: LocationSelection, vehicle: VehicleType) async throws -> RouteFare? {
        let snapshot = try await db.collection("routeFares")
            .whereField("pickupLocation", isEqualTo: RouteFare.normalizeLocationName(pickup.name))
            .whereField("destinationLocation", isEqualTo: RouteFare.normalizeLocationName(destination.name))
            .whereField("vehicleType", isEqualTo: vehicle.rawValue)
            .whereField("isActive", isEqualTo: true)
            .getDocuments()

        let pickupPoint = CLLocation(latitude: pickup.latitude, longitude: pickup.longitude)
        let destinationPoint = CLLocation(latitude: destination.latitude, longitude: destination.longitude)
        var matches: [(fare: RouteFare, offset: Double)] = []
        for document in snapshot.documents {
            guard let fare = try? document.data(as: RouteFare.self), isWellFormed(fare) else { continue }
            let pickupOffset = pickupPoint.distance(from: CLLocation(latitude: fare.pickupLatitude, longitude: fare.pickupLongitude))
            let destinationOffset = destinationPoint.distance(from: CLLocation(latitude: fare.destinationLatitude, longitude: fare.destinationLongitude))
            guard pickupOffset <= routeToleranceMeters, destinationOffset <= routeToleranceMeters else { continue }
            matches.append((fare, pickupOffset + destinationOffset))
        }

        matches.sort { $0.offset < $1.offset }
        guard let best = matches.first else { return nil }
        if matches.count > 1, matches[1].offset - best.offset < 1 {
            throw FairFareError.ambiguousRouteFare
        }
        return best.fare
    }

    func submitFare(_ submission: FareSubmission) async throws {
        guard Auth.auth().currentUser?.uid == submission.userID else { throw FairFareError.notSignedIn }
        guard !submission.id.isEmpty, submission.actualFare.isFinite,
              submission.actualFare > 0, submission.actualFare <= 100_000 else {
            throw FairFareError.invalidSubmission
        }
        try await write(db.collection("fareSubmissions").document(submission.id), submission)
    }

    func saveHistory(_ record: FareHistory) async throws {
        guard Auth.auth().currentUser?.uid == record.userID else { throw FairFareError.notSignedIn }
        guard !record.id.isEmpty else { throw FairFareError.invalidRecord }
        try await write(db.collection("fareHistory").document(record.id), record)
    }

    func fetchHistory() async throws -> [FareHistory] {
        guard let uid = Auth.auth().currentUser?.uid else { throw FairFareError.notSignedIn }
        // Sorted on the device: filtering by userID plus ordering by createdAt needs a Firestore composite index.
        let snapshot = try await db.collection("fareHistory")
            .whereField("userID", isEqualTo: uid)
            .getDocuments()
        return snapshot.documents
            .compactMap { try? $0.data(as: FareHistory.self) }
            .sorted { $0.createdAt > $1.createdAt }
    }

    private func isWellFormed(_ fare: RouteFare) -> Bool {
        let pickup = CLLocationCoordinate2D(latitude: fare.pickupLatitude, longitude: fare.pickupLongitude)
        let destination = CLLocationCoordinate2D(latitude: fare.destinationLatitude, longitude: fare.destinationLongitude)
        return CLLocationCoordinate2DIsValid(pickup) && CLLocationCoordinate2DIsValid(destination)
            && fare.minimumFare.isFinite && fare.minimumFare >= 0
            && fare.maximumFare.isFinite && fare.maximumFare >= fare.minimumFare
    }

    // The SDK's setData(from:) is synchronous with a completion callback; wait for the server's answer.
    private func write<T: Encodable>(_ ref: DocumentReference, _ value: T, merge: Bool = false) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            do {
                try ref.setData(from: value, merge: merge) { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                }
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
