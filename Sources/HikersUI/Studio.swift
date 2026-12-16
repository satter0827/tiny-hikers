import Foundation
import HikersCore
import HikersMedia
import HikersRendering

enum EditTool: String, CaseIterable {
    case subject = "登るもの"
    case summit = "山頂"
    case trace = "道を描く"

    var instruction: String {
        switch self {
        case .subject: "登ってほしいものをタップしてください。"
        case .summit: "旗を立てたい場所をタップしてください。"
        case .trace: "出発地点から山頂まで、一筆でなぞってください。"
        }
    }
}

struct Project {
    let photo: Photo
    let sample: Mountain?
    let original: URL?
    var subject: UInt8?
    private(set) var renderer: ExpeditionRenderer?
    private(set) var performance: Performance?
    var trail: Trail? { renderer?.plan.trail }

    init(sample: Mountain) {
        let scene = ExpeditionRenderer(sample)
        self.sample = sample
        original = nil
        photo = Photo(image: scene.background, subjects: nil)
        renderer = scene
        performance = scene.plan.performance
    }

    init(photo: Photo, original: URL? = nil) {
        self.original = original
        sample = nil
        self.photo = photo
        guard let subjects = photo.subjects else { return }
        for id in subjects.candidates {
            if let path = subjects.route(for: id, aspect: photo.aspect) {
                subject = id
                setTrail(path)
                break
            }
        }
    }

    mutating func setTrail(_ path: Trail, performance: Performance? = nil) {
        self.performance = performance
        renderer = ExpeditionRenderer(
            photo: photo.image, plan: Expedition(trail: path, performance: performance))
    }

    var tools: [EditTool] {
        var options: [EditTool] = []
        if let subjects = photo.subjects, subjects.candidates.count > 1 { options.append(.subject) }
        if subject != nil || sample != nil { options.append(.summit) }
        return options + [.trace]
    }

    mutating func change(_ tool: EditTool, points: [CGPoint]) -> Bool {
        guard let goal = points.last else { return false }
        var id = subject
        let path: Trail?
        switch tool {
        case .trace:
            path = Trail(points, aspect: photo.aspect)
        case .subject:
            guard let map = photo.subjects, let selected = map.subject(at: goal) else { return false }
            id = selected
            path = map.route(for: selected, aspect: photo.aspect)
        case .summit:
            if let id, let map = photo.subjects {
                path = map.route(for: id, aspect: photo.aspect, goal: goal)
            } else if let sample {
                let ridge = sample.route
                let x = min(925, max(75, Int(goal.x * 1000)))
                let start = x >= 500 ? 75 : 925
                let line = stride(from: start, through: x, by: start < x ? 2 : -2).map {
                    CGPoint(x: Double($0) / 1000, y: ridge.height(Double($0)) / 900)
                }
                path = Trail(line, aspect: photo.aspect)
            } else {
                return false
            }
        }
        guard let path else { return false }
        setTrail(path)
        subject = id
        return true
    }
}

/// Keep the accepted scene intact until decoding or a manual edit succeeds.
struct Studio {
    private(set) var current = Project(sample: .cat)
    private(set) var draft: Project?
    private var active = true
    private var interrupted = false
    private(set) var revision = 0
    private(set) var invalidEdit = false
    var tool: EditTool = .trace {
        didSet { if tool != oldValue { invalidEdit = false } }
    }
    var playback: Playback
    var project: Project { draft ?? current }
    var editing: Bool { draft != nil }
    var canCommit: Bool { draft?.trail != nil && !invalidEdit }
    var instruction: String {
        guard invalidEdit else { return tool.instruction }
        switch tool {
        case .subject: return "別の被写体を選ぶか、道を描いてください。"
        case .summit: return "被写体の上の輪郭に沿って、山頂を選び直してください。"
        case .trace: return "写真の端から少し離して、長めの線を描いてください。"
        }
    }

    init(now: Double) { playback = Playback(now: now) }

    mutating func accept(_ project: Project, now: Double) {
        guard project.trail != nil else {
            edit(project)
            return
        }
        draft = nil
        current = project
        revision += 1
        playback = Playback(now: now)
        playback.loops = project.sample != nil
        interrupted = false
        invalidEdit = false
        if !active { interrupt() }
    }

    // Editing and application inactivity may overlap or finish in either order.
    private mutating func interrupt() {
        guard playback.playing else { return }
        interrupted = true
        playback.seek(playback.frame)
    }

    private mutating func restore(now: Double) {
        guard active, !editing, interrupted else { return }
        interrupted = false
        playback.resume(now: now)
    }

    mutating func setActive(_ value: Bool, now: Double) {
        active = value
        if active { restore(now: now) } else { interrupt() }
    }

    mutating func edit(_ new: Project? = nil) {
        interrupt()
        draft = new ?? current
        invalidEdit = false
        tool = new != nil ? .trace : project.tools[0]
    }

    @discardableResult
    mutating func input(_ points: [CGPoint]) -> Bool {
        guard editing else { return false }
        invalidEdit = draft?.change(tool, points: points) != true
        return !invalidEdit
    }

    mutating func cancel(now: Double) {
        guard editing else { return }
        draft = nil
        invalidEdit = false
        restore(now: now)
    }

    mutating func commit(now: Double) {
        if let draft, canCommit { accept(draft, now: now) }
    }

    mutating func selectPerformance(_ performance: Performance?, now: Double) {
        guard let trail = current.trail else { return }
        var changed = current
        changed.setTrail(trail, performance: performance)
        accept(changed, now: now)
    }
}
