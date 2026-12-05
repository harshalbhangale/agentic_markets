import Foundation
import Supabase
import AuthenticationServices

@MainActor
final class AuthViewModel: ObservableObject {
    @Published var email = ""
    @Published var password = ""
    @Published var isSignUp = false
    @Published var isLoading = false
    @Published var errorMessage: String?

    // MARK: - Email/Password Auth

    func signIn() async {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty, !password.isEmpty else {
            errorMessage = "Please enter email and password"
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            if isSignUp {
                try await SupabaseManager.shared.client.auth.signUp(
                    email: trimmedEmail,
                    password: password
                )
            } else {
                try await SupabaseManager.shared.client.auth.signIn(
                    email: trimmedEmail,
                    password: password
                )
            }
        } catch {
            errorMessage = friendlyError(error)
        }

        isLoading = false
    }

    // MARK: - Apple Sign In

    func signInWithApple() async {
        isLoading = true
        errorMessage = nil

        do {
            try await SupabaseManager.shared.client.auth.signInWithOAuth(
                provider: .apple,
                redirectTo: URL(string: "airshot://auth-callback")
            )
        } catch {
            errorMessage = friendlyError(error)
        }

        isLoading = false
    }

    // MARK: - Google Sign In

    func signInWithGoogle() async {
        isLoading = true
        errorMessage = nil

        do {
            try await SupabaseManager.shared.client.auth.signInWithOAuth(
                provider: .google,
                redirectTo: URL(string: "airshot://auth-callback")
            )
        } catch {
            errorMessage = friendlyError(error)
        }

        isLoading = false
    }

    // MARK: - Helpers

    private func friendlyError(_ error: Error) -> String {
        let message = error.localizedDescription.lowercased()
        if message.contains("rate limit") || message.contains("429") {
            return "Too many attempts. Please wait a moment."
        } else if message.contains("invalid") && message.contains("email") {
            return "Please enter a valid email address."
        } else if message.contains("invalid login") || message.contains("credentials") {
            return "Incorrect email or password."
        } else if message.contains("already registered") || message.contains("already exists") {
            return "An account with this email already exists."
        } else if message.contains("weak password") || message.contains("password") {
            return "Password must be at least 6 characters."
        } else if message.contains("cancelled") || message.contains("canceled") {
            return nil ?? ""  // User cancelled — no error to show
        }
        return "Something went wrong. Please try again."
    }
}
