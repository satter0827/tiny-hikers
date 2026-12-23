import Foundation

// Fields accepted from callers are enums, numbers and per-operation IDs only.
// Never interpolate Error descriptions, image metadata, URLs or gesture coordinates.
package enum Event: String, Codable, Sendable, CaseIterable {
    case launch, active, inactive, background, disappeared, slowUpdate, updatesResumed
    case restoreStarted, restoreMissing, restoreFailed, restored
    case checkpoint, saveFailed, saveRecovered, saved, cleanupFailed, resetFailed, frameOpened, sampleClosed
    case photoStarted, decoded, visionFallback, visionResult, terrainReady, photoFailed, cancelled
    case exportStarted, exportStep, encoded, delivered, exportFailed, sharePresented, shareDismissed
    case recoveryRequested, sample, edit, committed, captured, grab, release, tap, call, added, removed,
        undone, rejected
    case supportChanged, bridgeDetached, bounced, landed, fell, returnStarted, returned, pickedUp,
        invalidState

    // Keep setup, user actions and failures longer than routine physics and autosaves.
    var isContext: Bool {
        switch self {
        case .landed, .bounced, .supportChanged, .fell, .returnStarted, .returned, .pickedUp,
            .checkpoint, .saved, .updatesResumed, .slowUpdate:
            false
        default:
            true
        }
    }

    func includeInReport(at level: Severity) -> Bool {
        isContext || level == .error || level == .fault
    }
}

package enum Reason: String, Codable, Sendable, CaseIterable {
    case manifestRead, manifestDecode, layout, validation, imageRead, dimensions
    case directory, backup, imageEncode, imageWrite, manifestEncode, manifestWrite, cleanup
    case timer, phase, world, actors, edit, exit, menu, processing, dialog
    case picker, file, decode, vision, noSubject, invalidMask, mask, manual, automatic
    case photo, video, render, effects, mux, finalize, permission, original, save, share
    case limit, bridgeSpan, placement, gather, missingActor, bridgeRemoved, bridgeMoved, renumbered
    case unrelatedRider, invalidFloor, impact, outOfBounds, jump, contact, interrupted
}

package enum Severity: String, Codable, Sendable, CaseIterable {
    case debug, info, notice, error, fault
}

package struct Evidence: Codable, Sendable {
    package var tick: Int?
    package var actor: Int?
    package var kind: Kind?
    package var related: Int?
    package var previousFloor: Int?
    package var floor: Int?
    package var action: Action?
    package var count: Int?
    package var sound: Bool?
    package var share: Bool?
    package var sample: Backdrop?
    package var seed: UInt64?
    package var trigger: Reason?
    package var delayMs: Int?
    package var returnStyle: ReturnStyle?

    package init(
        tick: Int? = nil, actor: Int? = nil, kind: Kind? = nil, related: Int? = nil,
        previousFloor: Int? = nil, floor: Int? = nil, action: Action? = nil, count: Int? = nil,
        sound: Bool? = nil, share: Bool? = nil, sample: Backdrop? = nil, seed: UInt64? = nil,
        trigger: Reason? = nil, delayMs: Int? = nil, returnStyle: ReturnStyle? = nil
    ) {
        self.tick = tick; self.actor = actor; self.kind = kind; self.related = related
        self.previousFloor = previousFloor; self.floor = floor; self.action = action
        self.count = count; self.sound = sound; self.share = share; self.sample = sample
        self.seed = seed; self.trigger = trigger; self.delayMs = delayMs; self.returnStyle = returnStyle
    }
}

#if DEBUG
    enum FailureDomain: String, Codable, Sendable, CaseIterable {
        case cocoa, posix, av, vision, photos, decoding, other

        init(_ error: Error) {
            if error is DecodingError { self = .decoding; return }
            switch (error as NSError).domain {
            case NSCocoaErrorDomain: self = .cocoa
            case NSPOSIXErrorDomain: self = .posix
            case "AVFoundationErrorDomain": self = .av
            case "com.apple.Vision": self = .vision
            case "PHPhotosErrorDomain": self = .photos
            default: self = .other
            }
        }
    }

    struct Entry: Codable, Sendable {
        let session: UUID
        let sequence: Int
        let time: Date
        let version: String
        let build: String
        let platform: Platform
        let os: String
        let operation: UUID
        let elapsedMs: Int
        let level: Severity
        let event: Event
        let reason: Reason?
        let domain: FailureDomain?
        let code: Int?
        let details: Evidence

        func repeats(_ prior: Entry) -> Bool {
            operation == prior.operation && event == prior.event && reason == prior.reason
                && domain == prior.domain && code == prior.code && details.actor == prior.details.actor
                && details.related == prior.details.related && details.floor == prior.details.floor
                && (0..<30).contains(time.timeIntervalSince(prior.time))
        }

        enum Platform: String, Codable, CaseIterable {
            case mac, iPhone, simulator
            static var current: Self {
                #if targetEnvironment(simulator)
                    .simulator
                #elseif os(iOS)
                    .iPhone
                #else
                    .mac
                #endif
            }
        }
    }
#endif
