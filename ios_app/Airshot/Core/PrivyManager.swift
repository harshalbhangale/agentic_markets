import Foundation
import PrivySDK

/// Email-code login with Privy. Hands the access token to BackendClient.
@MainActor
final class PrivyManager: ObservableObject {
    static let shared = PrivyManager()

    @Published private(set) var userId: String?

    private let privy: Privy

    private init() {
        let config = PrivyConfig(appId: Config.privyAppId, appClientId: Config.privyClientId)
        privy = PrivySdk.initialize(config: config)
        BackendClient.shared.accessTokenProvider = { [weak self] in
            guard let self else { throw BackendClient.BackendError.notSignedIn }
            guard let user = self.privy.user else { throw BackendClient.BackendError.notSignedIn }
            return try await user.getAccessToken()
        }
    }

    /// True once Privy has a logged-in user.
    var isSignedIn: Bool { userId != nil }

    /// Restores a previous session on launch.
    func restore() async {
        userId = privy.user?.id
    }

    func sendEmailCode(to email: String) async throws {
        try await privy.email.sendCode(to: email)
    }

    func verifyEmailCode(_ code: String, email: String) async throws {
        let user = try await privy.email.loginWithCode(code, sentTo: email)
        userId = user.id
    }

    // Sign-out is not added: the logout call is not confirmed in the Privy Swift docs yet.
}
