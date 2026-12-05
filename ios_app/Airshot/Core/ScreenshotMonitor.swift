import Photos
import UIKit

@MainActor
final class ScreenshotMonitor: NSObject, ObservableObject {
    @Published var latestScreenshot: UIImage?
    @Published var isProcessing = false
    @Published var errorMessage: String?
    @Published var processingProgress: (current: Int, total: Int)?

    private var pollTimer: Timer?
    
    /// Key for storing processed asset IDs in UserDefaults
    private static let processedIdsKey = "airshot_processed_asset_ids"
    
    private var processedAssetIds: Set<String> {
        get {
            Set(UserDefaults.standard.stringArray(forKey: Self.processedIdsKey) ?? [])
        }
        set {
            UserDefaults.standard.set(Array(newValue), forKey: Self.processedIdsKey)
        }
    }

    func startMonitoring() {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                switch status {
                case .authorized, .limited:
                    PHPhotoLibrary.shared().register(self)
                    self.checkForNewScreenshots()
                    self.startPolling()
                case .denied, .restricted:
                    self.errorMessage = "Photo access is needed to detect screenshots. You can enable it in Settings."
                case .notDetermined:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    func stopMonitoring() {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
        pollTimer?.invalidate()
        pollTimer = nil
    }

    /// Backup polling timer — PHChange observer can be unreliable in simulator
    private func startPolling() {
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.checkForNewScreenshots()
            }
        }
    }

    func checkForNewScreenshots() {
        guard !isProcessing else { return }

        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        fetchOptions.fetchLimit = 50 // Check up to 50 recent photos
        #if targetEnvironment(simulator)
        fetchOptions.predicate = NSPredicate(
            format: "mediaType == %d",
            PHAssetMediaType.image.rawValue
        )
        #else
        fetchOptions.predicate = NSPredicate(
            format: "mediaType == %d AND (mediaSubtypes & %d) != 0",
            PHAssetMediaType.image.rawValue,
            PHAssetMediaSubtype.photoScreenshot.rawValue
        )
        #endif

        let results = PHAsset.fetchAssets(with: fetchOptions)
        
        // Collect all unprocessed assets
        var unprocessedAssets: [PHAsset] = []
        let alreadyProcessed = processedAssetIds
        
        results.enumerateObjects { asset, _, _ in
            if !alreadyProcessed.contains(asset.localIdentifier) {
                unprocessedAssets.append(asset)
            }
        }
        
        guard !unprocessedAssets.isEmpty else { return }
        
        // Process in reverse order (oldest first) so feed shows chronologically
        unprocessedAssets.reverse()
        
        isProcessing = true
        processingProgress = (current: 0, total: unprocessedAssets.count)
        
        Task {
            for (index, asset) in unprocessedAssets.enumerated() {
                processingProgress = (current: index + 1, total: unprocessedAssets.count)
                
                do {
                    let image = try await loadImage(for: asset)
                    latestScreenshot = image
                    try await uploadAndProcess(image: image, asset: asset)
                    
                    // Mark as processed
                    var ids = processedAssetIds
                    ids.insert(asset.localIdentifier)
                    processedAssetIds = ids
                } catch {
                    print("Screenshot processing error for asset \(asset.localIdentifier): \(error)")
                    // Mark as processed anyway to avoid retrying broken ones forever
                    var ids = processedAssetIds
                    ids.insert(asset.localIdentifier)
                    processedAssetIds = ids
                }
                
                // Brief pause between uploads to avoid overwhelming the backend
                if index < unprocessedAssets.count - 1 {
                    try? await Task.sleep(nanoseconds: 1_000_000_000) // 1 second
                }
            }
            
            processingProgress = nil
            isProcessing = false
            errorMessage = nil
        }
    }
    
    private func loadImage(for asset: PHAsset) async throws -> UIImage {
        try await withCheckedThrowingContinuation { continuation in
            let options = PHImageRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false
            
            PHImageManager.default().requestImage(
                for: asset,
                targetSize: CGSize(width: 1080, height: 1920),
                contentMode: .aspectFit,
                options: options
            ) { image, _ in
                if let image {
                    continuation.resume(returning: image)
                } else {
                    continuation.resume(throwing: NSError(domain: "ScreenshotMonitor", code: -1, userInfo: [NSLocalizedDescriptionKey: "Failed to load image"]))
                }
            }
        }
    }

    private func uploadAndProcess(image: UIImage, asset: PHAsset) async throws {
        guard let imageData = image.jpegData(compressionQuality: 0.8) else {
            throw NSError(domain: "ScreenshotMonitor", code: -2, userInfo: [NSLocalizedDescriptionKey: "Failed to compress image"])
        }

        // 1. Reserve an upload slot and get a presigned S3 PUT URL.
        struct CreateUploadRequest: Encodable {
            let sourceApp: String?

            enum CodingKeys: String, CodingKey {
                case sourceApp = "source_app"
            }
        }

        struct UploadResponse: Decodable {
            let id: String
            let uploadUrl: String
        }

        let upload: UploadResponse = try await BackendClient.shared.send(
            "POST",
            "/v1/screenshots/uploads",
            body: CreateUploadRequest(sourceApp: nil),
            as: UploadResponse.self
        )

        // 2. PUT the JPEG straight to S3. No bearer token here: the URL is presigned.
        guard let putURL = URL(string: upload.uploadUrl) else {
            throw NSError(domain: "ScreenshotMonitor", code: -3, userInfo: [NSLocalizedDescriptionKey: "Invalid upload URL"])
        }
        var putRequest = URLRequest(url: putURL)
        putRequest.httpMethod = "PUT"
        putRequest.setValue("image/jpeg", forHTTPHeaderField: "Content-Type")
        putRequest.timeoutInterval = 120
        let (putData, putResponse) = try await URLSession.shared.upload(for: putRequest, from: imageData)
        try BackendClient.check(putResponse, putData)

        // 3. Run analysis. This is synchronous on the backend and can take 30-120s.
        var processRequest = try await BackendClient.shared.authorizedRequest("POST", "/v1/screenshots/\(upload.id)/process")
        processRequest.timeoutInterval = 180
        let (processData, processResponse) = try await URLSession.shared.data(for: processRequest)
        try BackendClient.check(processResponse, processData)
    }
    
    /// Reset processed IDs — useful for re-processing all screenshots
    func resetProcessedIds() {
        UserDefaults.standard.removeObject(forKey: Self.processedIdsKey)
    }
}

extension ScreenshotMonitor: PHPhotoLibraryChangeObserver {
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            self.checkForNewScreenshots()
        }
    }
}
