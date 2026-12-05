import Foundation
import SwiftUI

@MainActor
final class SettingsViewModel: ObservableObject {
    @Published var userEmail = ""
    @Published var authProvider = ""
    @Published var accessToken = ""
    @Published var showToken = false
    @Published var copiedField: String?

    let mcpServerUrl = "https://YOUR_PROJECT_REF.supabase.co/functions/v1/mcp-server/mcp"

    var configSnippet: String {
        """
        {
          "mcpServers": {
            "airshot": {
              "url": "\(mcpServerUrl)",
              "headers": {
                "Authorization": "Bearer \(accessToken)"
              }
            }
          }
        }
        """
    }

    var claudeCodeCommand: String {
        "claude mcp add airshot -t http \(mcpServerUrl) --header \"Authorization: Bearer \(accessToken)\""
    }

    func loadUserInfo() async {
        do {
            let session = try await SupabaseManager.shared.client.auth.session
            userEmail = session.user.email ?? "Unknown"
            accessToken = session.accessToken

            // Determine auth provider from identities
            if let firstIdentity = session.user.identities?.first {
                authProvider = firstIdentity.provider
            } else {
                authProvider = "email"
            }
        } catch {
            userEmail = "Not signed in"
            accessToken = ""
            authProvider = ""
        }
    }

    var authProviderDisplay: String {
        switch authProvider {
        case "google": return "Google"
        case "apple": return "Apple"
        case "email": return "Email"
        default: return authProvider.capitalized
        }
    }

    var authProviderIcon: String {
        switch authProvider {
        case "google": return "g.circle.fill"
        case "apple": return "apple.logo"
        case "email": return "envelope.fill"
        default: return "person.fill"
        }
    }

    func copyToClipboard(_ text: String, field: String = "url") {
        UIPasteboard.general.string = text
        copiedField = field

        // Reset after 2 seconds
        Task {
            try? await Task.sleep(for: .seconds(2))
            if copiedField == field {
                copiedField = nil
            }
        }
    }

    func signOut() async {
        do {
            try await SupabaseManager.shared.client.auth.signOut()
        } catch {
            print("Sign out error: \(error)")
        }
    }
}
