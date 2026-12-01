import SwiftUI
import MapKit

struct LocationInput: View {
    let title: String
    let iconName: String
    let field: LocationField
    @Binding var text: String
    let selection: LocationSelection?
    @ObservedObject var locationService: LocationService
    let onSearchChanged: (String) -> Void
    let onSelectSuggestion: (MKLocalSearchCompletion) -> Void
    var onCurrentLocation: (() -> Void)?

    private var suggestions: [MKLocalSearchCompletion] { locationService.suggestions[field] ?? [] }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: iconName).foregroundStyle(.green).frame(width: 22)
                TextField(title, text: $text)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .onChange(of: text) { _, newValue in onSearchChanged(newValue) }
                if let onCurrentLocation {
                    Button(action: onCurrentLocation) {
                        Image(systemName: "location.fill")
                            .foregroundStyle(.green)
                            .accessibilityLabel("Use current location for pickup")
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding()

            if selection?.name != text {
                Divider().padding(.horizontal, 12)
                if locationService.isChecking[field] == true {
                    HStack(spacing: 8) {
                        ProgressView()
                        Text("Checking Khulna District locations…").font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                } else if !suggestions.isEmpty {
                    ForEach(Array(suggestions.enumerated()), id: \.offset) { _, suggestion in
                        Button { onSelectSuggestion(suggestion) } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(suggestion.title).foregroundStyle(.primary)
                                if !suggestion.subtitle.isEmpty {
                                    Text(suggestion.subtitle).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                } else if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text("No matching locations inside Khulna District.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }

                if let searchError = locationService.searchError {
                    Text(searchError)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                }
            }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .shadow(color: .black.opacity(0.04), radius: 5, y: 2)
    }
}
