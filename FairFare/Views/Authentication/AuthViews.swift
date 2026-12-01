import SwiftUI

struct LoginView: View {
    @EnvironmentObject var auth: AuthViewModel
    @State private var email = ""
    @State private var password = ""

    var body: some View {
        VStack(spacing: 24) {
            Spacer()
            VStack(alignment: .leading, spacing: 6) {
                Text("FairFare").font(.largeTitle.bold()).foregroundStyle(.green)
                Text("Know Your Fare Before You Go!").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 14) {
                TextField("Email", text: $email)
                    .textContentType(.emailAddress).textInputAutocapitalization(.never).keyboardType(.emailAddress)
                    .fieldStyle()
                SecureField("Password", text: $password).textContentType(.password).fieldStyle()
            }
            if let errorMessage = auth.errorMessage {
                Text(errorMessage).font(.footnote).foregroundStyle(.red).frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { Task { await auth.login(email: email, password: password) } } label: {
                if auth.isLoading { ProgressView().tint(.white) } else { Text("Log In").fontWeight(.semibold) }
            }
            .primaryStyle(disabled: auth.isLoading)
            NavigationLink("Create an account") { RegisterView() }.foregroundStyle(.green)
            Spacer()
        }
        .padding(.horizontal, 24)
        .background(Color(.systemGroupedBackground))
        .onChange(of: [email, password]) { auth.clearError() }
    }
}

struct RegisterView: View {
    @EnvironmentObject var auth: AuthViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Create account").font(.largeTitle.bold())
                VStack(spacing: 14) {
                    TextField("Full name", text: $name).textContentType(.name).fieldStyle()
                    TextField("Email", text: $email)
                        .textContentType(.emailAddress).textInputAutocapitalization(.never).keyboardType(.emailAddress)
                        .fieldStyle()
                    SecureField("Password", text: $password).textContentType(.newPassword).fieldStyle()
                    SecureField("Confirm password", text: $confirmation).textContentType(.newPassword).fieldStyle()
                }
                if let errorMessage = auth.errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
                Button {
                    Task { await auth.register(name: name, email: email, password: password, confirmation: confirmation) }
                } label: {
                    if auth.isLoading { ProgressView().tint(.white) } else { Text("Create Account").fontWeight(.semibold) }
                }
                .primaryStyle(disabled: auth.isLoading)
                Button("Back to login") { dismiss() }.frame(maxWidth: .infinity).foregroundStyle(.green)
            }
            .padding(24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { auth.clearError() }
    }
}

private extension View {
    func fieldStyle() -> some View {
        padding().background(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(.gray.opacity(0.2)))
    }

    func primaryStyle(disabled: Bool) -> some View {
        frame(maxWidth: .infinity).frame(height: 52)
            .background(.green).foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .disabled(disabled)
    }
}
