import SwiftUI

/// Shows a screenshot image. Fetches a presigned URL from the backend once per screenshot id
/// and keeps it for the lifetime of the view.
struct StorageImage<Placeholder: View>: View {
    let screenshotId: String
    let contentMode: ContentMode
    let placeholder: () -> Placeholder

    @State private var loaded: LoadedImage?

    init(
        screenshotId: String,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.screenshotId = screenshotId
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    /// Kept for existing call sites. The value must be a screenshot id, not a storage path.
    init(
        path: String,
        contentMode: ContentMode = .fill,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.init(screenshotId: path, contentMode: contentMode, placeholder: placeholder)
    }

    var body: some View {
        Group {
            if let loaded, loaded.id == screenshotId {
                AsyncImage(url: loaded.url) { phase in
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
        .task(id: screenshotId) {
            // Keep the URL already fetched for this id instead of requesting it again.
            guard loaded?.id != screenshotId else { return }
            do {
                let response = try await BackendClient.shared.send(
                    "GET",
                    "/v1/screenshots/\(screenshotId)",
                    as: ImageResponse.self
                )
                if let url = URL(string: response.imageUrl) {
                    loaded = LoadedImage(id: screenshotId, url: url)
                }
            } catch {
                print("StorageImage image URL error: \(error)")
            }
        }
    }

    private struct LoadedImage {
        let id: String
        let url: URL
    }

    /// Only the presigned URL is decoded here. The rest of the response is ignored.
    private struct ImageResponse: Decodable {
        let imageUrl: String
    }
}
