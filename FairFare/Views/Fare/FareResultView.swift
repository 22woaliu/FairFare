import SwiftUI
import MapKit

struct FareResultView: View {
    @ObservedObject var viewModel: FareViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var actualFareInput = ""

    var body: some View {
        ScrollView {
            if let estimate = viewModel.estimate, let route = viewModel.route,
               let pickup = viewModel.pickupSelection, let destination = viewModel.destinationSelection {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        Text("Your Estimated Fare").font(.headline).foregroundStyle(.secondary)
                        Text(FareViewModel.rangeText(estimate))
                            .font(.system(size: 34, weight: .bold))
                            .foregroundStyle(.green)
                            .minimumScaleFactor(0.75)
                            .lineLimit(1)
                    }
                    .padding(.vertical, 12)

                    Map(initialPosition: .region(mapRegion(pickup, destination))) {
                        MapPolyline(coordinates: route.coordinates).stroke(.green, lineWidth: 5)
                        Marker("Pickup", coordinate: pickup.coordinate)
                        Marker("Destination", coordinate: destination.coordinate)
                    }
                    .mapControlVisibility(.hidden)
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    VStack(alignment: .leading, spacing: 14) {
                        detailRow("location.fill", "Pickup", pickup.name)
                        detailRow("mappin.circle.fill", "Destination", destination.name)
                        detailRow(viewModel.selectedVehicle.icon, "Vehicle", viewModel.selectedVehicle.title)
                        detailRow("road.lanes", "Route distance",
                                  String(format: "%.2f km (%.0f m)", route.distanceKm, route.distanceKm * 1000))
                    }
                    .cardStyle()

                    VStack(alignment: .leading, spacing: 12) {
                        Text("Fare Estimate").font(.headline)
                        HStack {
                            Text("Source")
                            Spacer()
                            Text(estimate.source.rawValue).fontWeight(.semibold).foregroundStyle(.green)
                        }
                        if let baseFare = estimate.baseFare, let distanceCharge = estimate.distanceCharge {
                            breakdownRow("Starting fare", baseFare)
                            breakdownRow("Distance charge", distanceCharge)
                        }
                        Divider()
                        breakdownRow("Estimated minimum", estimate.minimum)
                        breakdownRow("Estimated maximum", estimate.maximum)
                    }
                    .cardStyle()

                    if estimate.source == .distanceBased && !estimate.ratesVerified {
                        Label("Fallback rates are unverified sample values. Confirm them with local research.",
                              systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(.orange)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if let saveMessage = viewModel.saveMessage {
                        Label(saveMessage, systemImage: "checkmark.circle.fill").font(.footnote).foregroundStyle(.green)
                    }
                    if let errorMessage = viewModel.errorMessage {
                        Text(errorMessage).font(.footnote).foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Text("This is an estimate. Actual fares may vary with local conditions and negotiation.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("Route by Valhalla · Map data © OpenStreetMap contributors")
                        .font(.caption2).foregroundStyle(.secondary)

                    Button { Task { await viewModel.saveResult() } } label: {
                        if viewModel.isSaving {
                            ProgressView().tint(.white)
                        } else {
                            Label("Save to Fare History", systemImage: "square.and.arrow.down").fontWeight(.semibold)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(.green)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(viewModel.isSaving)

                    DisclosureGroup("Submit an actual fare for review") {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Submissions are not official fares. An administrator must review them.")
                                .font(.footnote).foregroundStyle(.secondary)
                            HStack {
                                Text("৳")
                                TextField("Fare paid", text: $actualFareInput).keyboardType(.decimalPad)
                            }
                            .padding()
                            .background(Color(.systemGroupedBackground))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            Button { Task { await viewModel.submitActualFare(actualFareInput) } } label: {
                                if viewModel.isSubmitting { ProgressView() } else { Text("Submit for Review") }
                            }
                            .disabled(viewModel.isSubmitting)
                            if let submissionMessage = viewModel.submissionMessage {
                                Text(submissionMessage)
                                    .font(.footnote)
                                    .foregroundStyle(submissionMessage.hasPrefix("Submitted") ? .green : .red)
                            }
                        }
                        .padding(.top, 10)
                    }
                    .font(.subheadline)
                    .cardStyle()

                    Button("Calculate Another Fare") { dismiss() }.foregroundStyle(.green)
                }
                .padding(20)
            } else {
                ContentUnavailableView("No fare result", systemImage: "map", description: Text("Return home and calculate a route first."))
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Fare Result")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailRow(_ icon: String, _ title: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Image(systemName: icon).foregroundStyle(.green).frame(width: 24)
            Text(title).foregroundStyle(.secondary).frame(width: 105, alignment: .leading)
            Text(value).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func breakdownRow(_ title: String, _ amount: Double) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("৳\(Int(amount.rounded()))").fontWeight(.semibold)
        }
    }

    private func mapRegion(_ pickup: LocationSelection, _ destination: LocationSelection) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(
                latitude: (pickup.latitude + destination.latitude) / 2,
                longitude: (pickup.longitude + destination.longitude) / 2
            ),
            span: MKCoordinateSpan(
                latitudeDelta: max(abs(pickup.latitude - destination.latitude) * 1.8, 0.01),
                longitudeDelta: max(abs(pickup.longitude - destination.longitude) * 1.8, 0.01)
            )
        )
    }
}

private extension View {
    func cardStyle() -> some View {
        padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }
}
