import Foundation

/// Email-code login through Privy. Step 1 sends a code to the email,
/// step 2 verifies the 6-digit code the user enters.
@MainActor
final class AuthViewModel: ObservableObject {
    enum Step {
        case email
        case code
    }

    @Published var email = ""
    @Published var code = ""
    @Published private(set) var step: Step = .email
    @Published private(set) var sentEmail = ""
    @Published var isLoading = false
    @Published var errorMessage: String?

    // MARK: - Step 1: send code

    func sendCode() async {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidEmail(trimmedEmail) else {
            errorMessage = "Please enter a valid email address."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            try await PrivyManager.shared.sendEmailCode(to: trimmedEmail)
            sentEmail = trimmedEmail
            code = ""
            step = .code
        } catch {
            errorMessage = friendlyError(error)
        }

        isLoading = false
    }

    // MARK: - Step 2: verify code

    func verifyCode() async {
        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmedCode.count == 6, trimmedCode.allSatisfy({ $0.isASCII && $0.isNumber }) else {
            errorMessage = "Enter the 6-digit code from your email."
            return
        }

        isLoading = true
        errorMessage = nil

        do {
            try await PrivyManager.shared.verifyEmailCode(trimmedCode, email: sentEmail)
        } catch {
            errorMessage = friendlyError(error)
        }

        isLoading = false
    }

    /// Returns to step 1 so the user can enter a different email.
    func changeEmail() {
        code = ""
        errorMessage = nil
        step = .email
    }

    // MARK: - Helpers

    private func isValidEmail(_ value: String) -> Bool {
        let parts = value.split(separator: "@")
        return parts.count == 2 && !parts[0].isEmpty && parts[1].contains(".")
    }

    /// Returns nil when there is no message to show (user cancelled).
    private func friendlyError(_ error: Error) -> String? {
        let message = error.localizedDescription.lowercased()
        if message.contains("cancel") {
            return nil
        } else if message.contains("rate limit") || message.contains("too many") || message.contains("429") {
            return "Too many attempts. Please wait a moment."
        } else if message.contains("expired") || (message.contains("invalid") && message.contains("code")) {
            return "That code is incorrect or has expired. Request a new one."
        } else if message.contains("invalid") && message.contains("email") {
            return "Please enter a valid email address."
        }
        return "Something went wrong. Please try again."
    }
}
