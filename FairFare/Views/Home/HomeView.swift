import SwiftUI

struct HomeView: View {
    @EnvironmentObject var auth: AuthViewModel
    @StateObject private var fareViewModel = FareViewModel()
    @State private var showResult = false
    @State private var showHistory = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("FairFare").font(.title.bold()).foregroundStyle(.green)
                        Text("Know Your Fare Before You Go!").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Menu {
                        Button("Fare History") { showHistory = true }
                        Button("Log Out", role: .destructive) { auth.logout() }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(.green)
                    }
                }

                VStack(alignment: .leading, spacing: 12) {
                    LocationInput(
                        title: "Pickup location",
                        iconName: "location.fill",
                        field: .pickup,
                        text: $fareViewModel.pickupText,
                        selection: fareViewModel.pickupSelection,
                        locationService: fareViewModel.locationService,
                        onSearchChanged: { fareViewModel.textChanged($0, for: .pickup) },
                        onSelectSuggestion: { suggestion in Task { await fareViewModel.select(suggestion, for: .pickup) } },
                        onCurrentLocation: { Task { await fareViewModel.useCurrentLocation() } }
                    )
                    HStack {
                        Spacer()
                        Button { fareViewModel.swapLocations() } label: {
                            Image(systemName: "arrow.up.arrow.down")
                                .foregroundStyle(.green)
                                .padding(10)
                                .background(.green.opacity(0.1))
                                .clipShape(Circle())
                        }
                        Spacer()
                    }
                    LocationInput(
                        title: "Destination",
                        iconName: "mappin.circle.fill",
                        field: .destination,
                        text: $fareViewModel.destinationText,
                        selection: fareViewModel.destinationSelection,
                        locationService: fareViewModel.locationService,
                        onSearchChanged: { fareViewModel.textChanged($0, for: .destination) },
                        onSelectSuggestion: { suggestion in Task { await fareViewModel.select(suggestion, for: .destination) } }
                    )
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Select vehicle").font(.headline)
                    HStack(spacing: 10) {
                        ForEach(VehicleType.allCases) { vehicle in
                            let isSelected = fareViewModel.selectedVehicle == vehicle
                            Button { fareViewModel.selectedVehicle = vehicle } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: vehicle.icon).font(.title2)
                                    Text(vehicle.title).font(.subheadline.bold())
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(isSelected ? .green : .gray)
                                }
                                .frame(maxWidth: .infinity, minHeight: 112)
                                .foregroundStyle(isSelected ? .green : .primary)
                                .background(isSelected ? .green.opacity(0.08) : .white)
                                .clipShape(RoundedRectangle(cornerRadius: 16))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 16)
                                        .stroke(isSelected ? .green : .gray.opacity(0.15), lineWidth: isSelected ? 2 : 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let errorMessage = fareViewModel.errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }

                Text("Khulna District only. Route coordinates are sent to OpenStreetMap's public Valhalla router.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    Task {
                        await fareViewModel.calculateFare()
                        if fareViewModel.estimate != nil { showResult = true }
                    }
                } label: {
                    if fareViewModel.isLoading {
                        ProgressView().tint(.white)
                    } else {
                        Text("Calculate Fare").fontWeight(.semibold)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(.green)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 16))
                .disabled(fareViewModel.isLoading)
            }
            .padding(20)
        }
        .background(Color(.systemGroupedBackground))
        .navigationDestination(isPresented: $showResult) { FareResultView(viewModel: fareViewModel) }
        .navigationDestination(isPresented: $showHistory) { HistoryView() }
    }
}
