import Foundation
import Combine
import FirebaseAuth
import MapKit

@MainActor
final class FareViewModel: ObservableObject {
    @Published var pickupText = ""
    @Published var destinationText = ""
    @Published var pickupSelection: LocationSelection?
    @Published var destinationSelection: LocationSelection?
    @Published var selectedVehicle: VehicleType = .cng
    @Published var estimate: FareEstimate?
    @Published var route: CalculatedRoute?
    @Published var isLoading = false
    @Published var isSaving = false
    @Published var isSubmitting = false
    @Published var errorMessage: String?
    @Published var saveMessage: String?
    @Published var submissionMessage: String?

    let locationService = LocationService()
    private let firestoreService = FirestoreService()

    static func rangeText(_ estimate: FareEstimate) -> String {
        "৳\(Int(estimate.minimum.rounded())) – ৳\(Int(estimate.maximum.rounded()))"
    }

    func select(_ completion: MKLocalSearchCompletion, for field: LocationField) async {
        await perform { assign(try await locationService.resolve(completion), to: field) }
    }

    func useCurrentLocation() async {
        await perform { assign(try await locationService.currentLocation(), to: .pickup) }
    }

    func textChanged(_ text: String, for field: LocationField) {
        let selectedName = field == .pickup ? pickupSelection?.name : destinationSelection?.name
        guard selectedName != text else { return }
        if field == .pickup { pickupSelection = nil } else { destinationSelection = nil }
        clearResult()
        locationService.updateQuery(text, for: field)
    }

    func swapLocations() {
        swap(&pickupText, &destinationText)
        swap(&pickupSelection, &destinationSelection)
        clearResult()
        errorMessage = nil
    }

    func calculateFare() async {
        clearResult()
        errorMessage = nil
        guard let pickup = pickupSelection, let destination = destinationSelection,
              pickupText == pickup.name, destinationText == destination.name else {
            errorMessage = "Choose both pickup and destination from the location suggestions."
            return
        }
        guard RouteFare.normalizeLocationName(pickup.name) != RouteFare.normalizeLocationName(destination.name) else {
            errorMessage = FairFareError.identicalLocations.localizedDescription
            return
        }
        isLoading = true
        defer { isLoading = false }
        await perform {
            let calculated = try await RoutingService.route(from: pickup, to: destination, vehicle: selectedVehicle)
            if let record = try await firestoreService.findRouteFare(pickup: pickup, destination: destination, vehicle: selectedVehicle) {
                estimate = FareCalculator.fromRouteReference(distanceKm: calculated.distanceKm, record: record)
            } else {
                let rate = try await firestoreService.fetchVehicleRate(selectedVehicle)
                estimate = try FareCalculator.fromRates(distanceKm: calculated.distanceKm, rate: rate)
            }
            route = calculated
        }
    }

    func saveResult() async {
        guard saveMessage == nil else { return }
        guard let estimate, let uid = Auth.auth().currentUser?.uid else {
            errorMessage = "There is no fare result to save."
            return
        }
        isSaving = true
        defer { isSaving = false }
        let record = FareHistory(
            id: UUID().uuidString, userID: uid,
            pickupLocation: pickupText, destinationLocation: destinationText,
            vehicleType: selectedVehicle.rawValue, distanceInKm: estimate.distanceKm,
            estimatedMinimumFare: estimate.minimum, estimatedMaximumFare: estimate.maximum,
            createdAt: Date()
        )
        do {
            try await firestoreService.saveHistory(record)
            saveMessage = "Saved to fare history."
        } catch {
            errorMessage = "Could not save this fare: \(error.localizedDescription)"
        }
    }

    func submitActualFare(_ text: String) async {
        guard let uid = Auth.auth().currentUser?.uid else {
            submissionMessage = "Please log in to submit a fare."
            return
        }
        let normalized = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let actualFare = Double(normalized), actualFare.isFinite, actualFare > 0 else {
            submissionMessage = FairFareError.invalidSubmission.localizedDescription
            return
        }
        isSubmitting = true
        submissionMessage = nil
        defer { isSubmitting = false }
        let submission = FareSubmission(
            id: UUID().uuidString, userID: uid,
            pickupLocation: pickupText, destinationLocation: destinationText,
            vehicleType: selectedVehicle.rawValue, actualFare: actualFare,
            submissionDate: Date(), status: "pending"
        )
        do {
            try await firestoreService.submitFare(submission)
            submissionMessage = "Submitted for administrator review."
        } catch {
            submissionMessage = "Could not submit the fare: \(error.localizedDescription)"
        }
    }

    private func perform(_ work: () async throws -> Void) async {
        errorMessage = nil
        do { try await work() } catch { errorMessage = error.localizedDescription }
    }

    private func assign(_ selection: LocationSelection, to field: LocationField) {
        if field == .pickup {
            pickupSelection = selection
            pickupText = selection.name
        } else {
            destinationSelection = selection
            destinationText = selection.name
        }
        clearResult()
        locationService.updateQuery("", for: field)
    }

    private func clearResult() {
        estimate = nil
        route = nil
        saveMessage = nil
        submissionMessage = nil
    }
}
