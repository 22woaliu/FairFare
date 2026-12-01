import Foundation
import CoreLocation
import FirebaseFirestore

enum VehicleType: String, CaseIterable, Codable, Identifiable {
    case cng, rickshaw
    var id: String { rawValue }
    var title: String {
        switch self {
        case .cng: "CNG"
        case .rickshaw: "Rickshaw"
        }
    }
    var icon: String {
        switch self {
        case .cng: "car.fill"
        case .rickshaw: "bicycle"
        }
    }
}

struct LocationSelection: Identifiable, Equatable {
    let name: String
    let latitude: Double
    let longitude: Double
    var id: String { "\(name)|\(latitude)|\(longitude)" }
    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

enum LocationField: Hashable { case pickup, destination }

struct UserModel: Codable, Equatable {
    var uid: String
    var name: String
    var email: String
    var createdAt: Date
}

struct VehicleRate: Codable, Equatable {
    var name: String
    var baseFare: Double
    var perKm: Double
    var minimumFare: Double
    var uncertaintyPercentage: Double
    var ratesVerified: Bool
    var isActive: Bool

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .name)
        baseFare = try c.decode(Double.self, forKey: .baseFare)
        perKm = try c.decode(Double.self, forKey: .perKm)
        minimumFare = try c.decode(Double.self, forKey: .minimumFare)
        uncertaintyPercentage = try c.decode(Double.self, forKey: .uncertaintyPercentage)
        ratesVerified = try c.decodeIfPresent(Bool.self, forKey: .ratesVerified) ?? false
        isActive = try c.decode(Bool.self, forKey: .isActive)
    }
}

struct RouteFare: Codable, Identifiable, Equatable {
    @DocumentID var id: String?
    var pickupLocation: String
    var destinationLocation: String
    var pickupLatitude: Double
    var pickupLongitude: Double
    var destinationLatitude: Double
    var destinationLongitude: Double
    var vehicleType: String
    var minimumFare: Double
    var maximumFare: Double
    var isActive: Bool
    var createdAt: Date
    var updatedAt: Date

    static func normalizeLocationName(_ name: String) -> String {
        let folded = name.folding(
            options: [.diacriticInsensitive, .caseInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
        let normalizedScalars = folded.unicodeScalars.map { scalar in
            CharacterSet.alphanumerics.contains(scalar) ? String(scalar) : " "
        }.joined()
        let ignoredAdministrativeTerms: Set<Substring> = ["bangladesh", "district", "division"]
        var words: [Substring] = []
        for word in normalizedScalars.split(whereSeparator: \.isWhitespace)
        where !ignoredAdministrativeTerms.contains(word) && words.last != word {
            words.append(word)
        }
        return words.joined(separator: " ")
    }
}

struct FareSubmission: Codable, Equatable {
    var id: String
    var userID: String
    var pickupLocation: String
    var destinationLocation: String
    var vehicleType: String
    var actualFare: Double
    var submissionDate: Date
    var status: String
}

struct FareHistory: Codable, Identifiable, Equatable {
    var id: String
    var userID: String
    var pickupLocation: String
    var destinationLocation: String
    var vehicleType: String
    var distanceInKm: Double
    var estimatedMinimumFare: Double
    var estimatedMaximumFare: Double
    var createdAt: Date

    var fareRangeText: String {
        "৳\(Int(estimatedMinimumFare.rounded())) – ৳\(Int(estimatedMaximumFare.rounded()))"
    }
}

enum FairFareError: LocalizedError {
    case missingFields, invalidEmail, weakPassword, passwordMismatch, notSignedIn
    case invalidRecord, ambiguousRouteFare, vehicleUnavailable, invalidSubmission
    case vehicleMissing(String), vehicleFieldInvalid(String)
    case invalidDistance, chooseSuggestions, identicalLocations
    case outsideKhulna, boundaryUnavailable, locationNotFound(String), permissionDenied, locationUnavailable
    case routeUnavailable, routeTooFarFromRoad, routingUnavailable
    case message(String)

    var errorDescription: String? {
        switch self {
        case .missingFields: "Please fill in all required fields."
        case .invalidEmail: "Enter a valid email address."
        case .weakPassword: "Password must be at least 8 characters."
        case .passwordMismatch: "Passwords do not match."
        case .notSignedIn: "Please log in to continue."
        case .invalidRecord: "A stored record is incomplete or invalid."
        case .ambiguousRouteFare: "More than one route fare matches these locations. Ask an administrator to review the route records."
        case .vehicleMissing(let path): "No fallback rate document at \(path). Create it in Firestore."
        case .vehicleFieldInvalid(let detail): "Invalid fallback rate: \(detail). Fix it in Firestore."
        case .vehicleUnavailable: "This vehicle is currently unavailable."
        case .invalidSubmission: "Enter an actual fare between ৳1 and ৳100,000."
        case .invalidDistance: "The route distance could not be determined."
        case .chooseSuggestions: "Choose each location from the suggestions list."
        case .identicalLocations: "Pickup and destination must be different places."
        case .outsideKhulna: "FairFare only covers Khulna district. Choose a location inside it."
        case .boundaryUnavailable: "The Khulna district boundary could not be loaded."
        case .locationNotFound(let name): "Could not find \"\(name)\" in Khulna district."
        case .permissionDenied: "Location access is off. Enable it in Settings to use your current location."
        case .locationUnavailable: "Your current location is unavailable right now."
        case .routeUnavailable: "No road route could be found between these locations."
        case .routeTooFarFromRoad: "One of the locations is too far from a road. Pick a point closer to a road."
        case .routingUnavailable: "The routing service is unavailable. Try again shortly."
        case .message(let text): text
        }
    }
}
