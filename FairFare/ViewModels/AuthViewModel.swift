import Foundation
import FirebaseAuth
import Combine

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var user: UserModel?
    @Published var isAuthenticated = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let store = FirestoreService()
    private var authListener: AuthStateDidChangeListenerHandle?

    init() {
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, firebaseUser in
            let uid = firebaseUser?.uid
            Task { @MainActor [weak self] in
                guard let self, !self.isLoading else { return } // login/register set their own state
                await self.restoreSession(uid: uid)
            }
        }
    }

    deinit {
        if let authListener { Auth.auth().removeStateDidChangeListener(authListener) }
    }

    func login(email: String, password: String) async {
        let email = Self.normalize(email)
        guard !email.isEmpty, !password.isEmpty else { return reject(.missingFields) }
        await perform {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            if let existing = try await store.fetchUser(uid: result.user.uid) { return existing }
            let name = result.user.displayName ?? "FairFare User"
            let model = UserModel(uid: result.user.uid, name: name, email: result.user.email ?? email, createdAt: Date())
            try await store.saveUser(model)
            return model
        }
    }

    func register(name: String, email: String, password: String, confirmation: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let email = Self.normalize(email)
        guard !name.isEmpty, !email.isEmpty, !password.isEmpty, !confirmation.isEmpty else { return reject(.missingFields) }
        guard email.contains("@"), email.contains(".") else { return reject(.invalidEmail) }
        guard password.count >= 8 else { return reject(.weakPassword) }
        guard password == confirmation else { return reject(.passwordMismatch) }
        await perform {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            do {
                let change = result.user.createProfileChangeRequest()
                change.displayName = name
                try await change.commitChanges()
                let model = UserModel(uid: result.user.uid, name: name, email: email, createdAt: Date())
                try await store.saveUser(model)
                return model
            } catch {
                try? await result.user.delete() // no orphan Auth account
                throw error
            }
        }
    }

    func logout() {
        do { try Auth.auth().signOut(); user = nil; isAuthenticated = false }
        catch { errorMessage = "Could not log out. Please try again." }
    }

    func clearError() { errorMessage = nil }

    private func perform(_ work: () async throws -> UserModel) async {
        isLoading = true; errorMessage = nil
        defer { isLoading = false }
        do { user = try await work(); isAuthenticated = true }
        catch { errorMessage = Self.message(for: error) }
    }

    private func restoreSession(uid: String?) async {
        user = nil
        guard let uid else { isAuthenticated = false; return }
        user = try? await store.fetchUser(uid: uid)
        isAuthenticated = true
    }

    private func reject(_ error: FairFareError) { errorMessage = error.localizedDescription }

    private static func normalize(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private static func message(for error: Error) -> String {
        if let error = error as? FairFareError { return error.localizedDescription }
        switch AuthErrorCode(rawValue: (error as NSError).code) {
        case .invalidEmail?: return FairFareError.invalidEmail.localizedDescription
        case .weakPassword?: return FairFareError.weakPassword.localizedDescription
        case .emailAlreadyInUse?: return "This email is already registered."
        case .wrongPassword?, .invalidCredential?, .userNotFound?: return "The email or password is incorrect."
        case .userDisabled?: return "This account has been disabled."
        case .networkError?: return "No network connection. Please try again."
        case .tooManyRequests?: return "Too many attempts. Please wait and try again."
        default: return "Something went wrong. Please try again."
        }
    }
}
