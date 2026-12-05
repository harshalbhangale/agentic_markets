import Foundation

// Public identifiers only: the deployed backend URL and Privy app/client IDs.
enum Config {
    /// Base URL of the Airshot backend (the Express API in /backend).
    static let backendURL = URL(string: "https://tzkrd4zjw77hfu4owrxyzs65dy0nketq.lambda-url.ap-south-1.on.aws")!
    /// Privy app ID (App Settings > Basics).
    static let privyAppId = "cmxaqw9ob00ds0gl0x75a99nm"
    /// Privy app client ID (App Settings > Clients).
    static let privyClientId = "client-WY6gbbAcm9nDvpSBy1CkqygGXYZZacyCrcaxdcU6Zfner"
}
