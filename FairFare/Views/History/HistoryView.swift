import SwiftUI

struct HistoryView: View {
    @State private var history: [FareHistory] = []
    @State private var isLoading = true
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Loading fare history...").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                VStack(spacing: 16) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                    Text(errorMessage).multilineTextAlignment(.center)
                    Button("Try Again") { Task { await load() } }.foregroundStyle(.green)
                }
                .padding()
            } else if history.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath").font(.largeTitle).foregroundStyle(.green)
                    Text("No saved fares").font(.headline)
                    Text("Calculated fares you save will appear here.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            } else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        ForEach(history) { HistoryCard(fare: $0) }
                    }
                    .padding(20)
                }
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Fare History")
        .task { await load() }
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            history = try await FirestoreService().fetchHistory()
        } catch {
            errorMessage = "Could not load fare history: \(error.localizedDescription)"
        }
    }
}

private struct HistoryCard: View {
    let fare: FareHistory

    private var vehicle: VehicleType? { VehicleType(rawValue: fare.vehicleType) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(vehicle?.title ?? fare.vehicleType, systemImage: vehicle?.icon ?? "car.fill")
                    .font(.headline)
                Spacer()
                Text(fare.fareRangeText).font(.headline).foregroundStyle(.green)
            }
            VStack(alignment: .leading, spacing: 6) {
                Label(fare.pickupLocation, systemImage: "location.fill")
                Label(fare.destinationLocation, systemImage: "mappin.circle.fill")
            }
            .font(.subheadline)
            HStack {
                Text(String(format: "%.1f km", fare.distanceInKm))
                Spacer()
                Text(fare.createdAt.formatted(date: .abbreviated, time: .shortened))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.04), radius: 6, y: 2)
    }
}
