import Foundation

struct FareEstimate: Equatable {
    enum Source: String {
        case routeReference = "Local Route Reference"
        case distanceBased = "Distance-Based Estimate"
    }
    let source: Source
    let distanceKm: Double
    let minimum: Double
    let maximum: Double
    let baseFare: Double?
    let distanceCharge: Double?
    let ratesVerified: Bool
}

enum FareCalculator {
    static func fromRouteReference(distanceKm: Double, record: RouteFare) -> FareEstimate {
        FareEstimate(
            source: .routeReference,
            distanceKm: distanceKm,
            minimum: record.minimumFare,
            maximum: record.maximumFare,
            baseFare: nil,
            distanceCharge: nil,
            ratesVerified: true
        )
    }

    /// First rate field that cannot produce a fallback estimate, or nil when all are usable.
    /// Matches the firestore.rules bounds for vehicles (numbers >= 0, uncertainty in 0...1).
    static func invalidField(in rate: VehicleRate) -> (field: String, reason: String)? {
        let numbers: [(field: String, value: Double)] = [
            ("baseFare", rate.baseFare), ("perKm", rate.perKm),
            ("minimumFare", rate.minimumFare), ("uncertaintyPercentage", rate.uncertaintyPercentage)
        ]
        if let bad = numbers.first(where: { !($0.value.isFinite && $0.value >= 0) }) {
            return (bad.field, "must be 0 or more")
        }
        if rate.uncertaintyPercentage > 1 {
            return ("uncertaintyPercentage", "must be between 0 and 1 (0.15 means 15%)")
        }
        return nil
    }

    static func fromRates(distanceKm: Double, rate: VehicleRate) throws -> FareEstimate {
        guard distanceKm.isFinite, distanceKm > 0 else { throw FairFareError.invalidDistance }
        guard rate.isActive else { throw FairFareError.vehicleUnavailable }
        if let problem = invalidField(in: rate) {
            throw FairFareError.vehicleFieldInvalid("\(problem.field) \(problem.reason)")
        }
        let distanceCharge = distanceKm * rate.perKm
        let minimum = max(rate.baseFare + distanceCharge, rate.minimumFare)
        let maximum = minimum * (1 + rate.uncertaintyPercentage)
        guard minimum.isFinite, maximum.isFinite else { throw FairFareError.vehicleFieldInvalid("the computed fare is out of range") }
        return FareEstimate(
            source: .distanceBased,
            distanceKm: distanceKm,
            minimum: minimum,
            maximum: maximum,
            baseFare: rate.baseFare,
            distanceCharge: distanceCharge,
            ratesVerified: rate.ratesVerified
        )
    }
}
