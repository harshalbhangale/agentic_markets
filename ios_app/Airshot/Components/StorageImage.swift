import SwiftUI

struct StorageImage<Placeholder: View>: View {
    let path: String
    let contentMode: ContentMode
    let placeholder: () -> Placeholder

    @State private var signedURL: URL?

    init(
        path: String,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.path = path
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let signedURL {
                AsyncImage(url: signedURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: contentMode)
                    case .failure:
                        placeholder()
                    default:
                        placeholder()
                    }
                }
            } else {
                placeholder()
            }
        }
        .task(id: path) {
            do {
                signedURL = try await SupabaseManager.shared.client.storage
                    .from("screenshots")
                    .createSignedURL(path: path, expiresIn: 3600)
            } catch {
                print("StorageImage signed URL error: \(error)")
            }
        }
    }
}
