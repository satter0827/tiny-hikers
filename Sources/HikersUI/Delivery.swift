import HikersMedia
import SwiftUI
import UniformTypeIdentifiers

#if os(iOS)
    import Photos
    import UIKit
#else
    import AppKit
#endif

final class Delivery: Identifiable, Sendable {
    let id = UUID()
    let kind: Output
    let url: URL

    init(_ kind: Output) throws {
        self.kind = kind
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Hike-" + id.uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        url = folder.appendingPathComponent("ちいさな登山隊." + kind.suffix)
    }

    // The system may dismiss a share sheet without invoking its completion.
    deinit { discard() }

    func discard() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    func finishSharing(current: inout Delivery?) -> Bool {
        discard()
        guard current?.id == id else { return false }
        current = nil
        return true
    }

    struct OriginalFile: Error {}

    #if os(macOS)
        // Only the save panel may authorize replacement. Keep the original read-only.
        func writeConfirmed(to destination: URL, protecting original: URL?) throws {
            if let original {
                let source = original.standardizedFileURL.resolvingSymlinksInPath()
                let target = destination.standardizedFileURL.resolvingSymlinksInPath()
                guard source != target else { throw OriginalFile() }
                if FileManager.default.fileExists(atPath: target.path),
                    FileManager.default.fileExists(atPath: source.path)
                {
                    let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey]
                    let a = try source.resourceValues(forKeys: keys).fileResourceIdentifier
                    let b = try target.resourceValues(forKeys: keys).fileResourceIdentifier
                    if let a, let b, a.isEqual(b) { throw OriginalFile() }
                }
            }
            try Data(contentsOf: url, options: .mappedIfSafe).write(to: destination, options: .atomic)
        }
    #endif

    @MainActor
    func save(protecting original: URL?) async throws -> Bool {
        #if os(iOS)
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else { throw MediaError.permission }
            try Task.checkCancellation()
            try await PHPhotoLibrary.shared().performChanges {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(
                    with: self.kind == .video ? .video : .photo, fileURL: self.url, options: nil)
            }
        #else
            let panel = NSSavePanel()
            panel.allowedContentTypes = [kind == .video ? .mpeg4Movie : .jpeg]
            panel.nameFieldStringValue = url.lastPathComponent
            panel.canCreateDirectories = true
            guard await panel.begin() == .OK, let destination = panel.url else { return false }
            try writeConfirmed(to: destination, protecting: original)
        #endif
        return true
    }
}

#if os(iOS)
    struct Sharing: UIViewControllerRepresentable {
        let item: Delivery
        let finish: (Delivery, Bool) -> Void
        func makeUIViewController(context: Context) -> UIActivityViewController {
            let controller = UIActivityViewController(activityItems: [item.url], applicationActivities: nil)
            controller.completionWithItemsHandler = { _, _, _, error in
                DispatchQueue.main.async { finish(item, error != nil) }
            }
            return controller
        }
        func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
    }
#else
    struct Sharing: NSViewRepresentable {
        let item: Delivery
        let finish: (Delivery, Bool) -> Void

        @MainActor
        final class Coordinator: NSObject, @preconcurrency NSSharingServicePickerDelegate,
            NSSharingServiceDelegate
        {
            let parent: Sharing
            var picker: NSSharingServicePicker?
            init(_ parent: Sharing) { self.parent = parent }

            func sharingServicePicker(
                _ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?
            ) {
                if service == nil { parent.finish(parent.item, false) }
            }
            func sharingServicePicker(
                _ sharingServicePicker: NSSharingServicePicker,
                delegateFor sharingService: NSSharingService
            ) -> NSSharingServiceDelegate? { self }
            func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
                parent.finish(parent.item, false)
            }
            func sharingService(
                _ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error
            ) {
                parent.finish(parent.item, (error as NSError).code != NSUserCancelledError)
            }
        }
        func makeCoordinator() -> Coordinator { Coordinator(self) }
        func makeNSView(context: Context) -> NSView {
            let anchor = NSView()
            let coordinator = context.coordinator
            DispatchQueue.main.async {
                let picker = NSSharingServicePicker(items: [item.url])
                coordinator.picker = picker
                picker.delegate = coordinator
                picker.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .minY)
            }
            return anchor
        }
        func updateNSView(_ nsView: NSView, context: Context) {}
    }
#endif
