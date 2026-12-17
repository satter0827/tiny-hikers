import Foundation
@preconcurrency import Photos

@MainActor
package final class PhotoLibrary: NSObject, PHPhotoLibraryChangeObserver {
    private var photos: PHFetchResult<PHAsset>?
    private var observing = false
    private let updates = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    package var changes: AsyncStream<Void> { updates.stream }

    nonisolated package func photoLibraryDidChange(_ changeInstance: PHChange) {
        updates.continuation.yield()
    }

    package func request() async {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        }
        refresh()
    }

    package func refresh() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { photos = nil; return }
        if !observing {
            PHPhotoLibrary.shared().register(self)
            observing = true
        }
        let options = PHFetchOptions()
        options.includeHiddenAssets = false
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        photos = PHAsset.fetchAssets(with: .image, options: options)
    }

    private func find(_ id: String) -> (PHAsset, Int)? {
        guard let photos,
            let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject,
            asset.mediaType == .image, !asset.isHidden
        else { return nil }
        let index = photos.index(of: asset)
        return index == NSNotFound ? nil : (asset, index)
    }

    package func contains(_ id: String) -> Bool { find(id) != nil }

    package func adjacent(to id: String) -> [Int: String] {
        guard let photos, let (_, index) = find(id) else { return [:] }
        var result: [Int: String] = [:]
        for direction in [-1, 1] where (0..<photos.count).contains(index + direction) {
            result[direction] = photos.object(at: index + direction).localIdentifier
        }
        return result
    }

    package enum Purpose {
        case prefetch, display

        var options: PHImageRequestOptions {
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = self == .display
            options.deliveryMode = .highQualityFormat
            return options
        }
    }

    package func image(_ id: String, for purpose: Purpose) async throws -> CGImage {
        guard let (asset, _) = find(id) else { throw MediaError.photo }
        let options = purpose.options
        let stream = AsyncThrowingStream<Data, Error> { continuation in
            let request = PHImageManager.default().requestImageDataAndOrientation(
                for: asset, options: options
            ) {
                data, _, _, info in
                if info?[PHImageResultIsDegradedKey] as? Bool == true { return }
                if let data { continuation.yield(data) }
                continuation.finish()
            }
            continuation.onTermination = { reason in
                if case .cancelled = reason { PHImageManager.default().cancelImageRequest(request) }
            }
        }
        for try await data in stream { return try await Photo.decode(data) }
        throw MediaError.photo
    }
}
