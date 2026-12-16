import HikersCore
import SwiftUI

struct Stage: View {
    let project: Project
    let frame: Int
    let tool: EditTool?
    let showTrail: Bool
    let showMask: Bool
    let input: ([CGPoint]) -> Void
    @ViewState private var trace: [CGPoint] = []

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            if tool == nil, let scene = project.renderer {
                context.withCGContext { scene.draw(frame: frame, in: $0, size: size) }
            } else {
                context.draw(Image(decorative: project.photo.image, scale: 1), in: rect)
            }
            if showMask || tool == .subject, let map = project.photo.subjects {
                let sx = size.width / Double(map.width), sy = size.height / Double(map.height)
                var mask = Path()
                for y in 0..<map.height {
                    var x = 0
                    while x < map.width {
                        let from = x
                        let id = map.labels[y * map.width + x]
                        repeat { x += 1 } while x < map.width && map.labels[y * map.width + x] == id
                        if id != 0 && (showMask || id == project.subject) {
                            mask.addRect(
                                CGRect(
                                    x: Double(from) * sx, y: Double(y) * sy, width: Double(x - from) * sx,
                                    height: sy))
                        }
                    }
                }
                context.fill(mask, with: .color(.mint.opacity(0.32)))
            }
            if tool != nil || showTrail {
                let points = trace.isEmpty ? project.trail?.points ?? [] : trace
                let positions = points.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
                guard let end = positions.last, let start = positions.first else { return }
                var path = Path()
                path.addLines(positions)
                context.stroke(
                    path, with: .color(.black.opacity(0.5)), style: StrokeStyle(lineWidth: 5, lineCap: .round)
                )
                context.stroke(
                    path, with: .color(.white),
                    style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [5, 6]))
                context.fill(
                    Path(ellipseIn: CGRect(x: start.x - 5, y: start.y - 5, width: 10, height: 10)),
                    with: .color(.white))
                context.draw(
                    Text(Image(systemName: "flag.fill")).font(.title2).foregroundColor(.red),
                    at: end, anchor: .bottomLeading)
            }
        }
        .aspectRatio(project.photo.aspect, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay {
            if tool != nil {
                GeometryReader { proxy in
                    Color.clear.contentShape(Rectangle()).gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { event in
                                guard let point = Self.normalize(event.location, in: proxy.size) else {
                                    return
                                }
                                if tool == .trace { trace.append(point) }
                            }
                            .onEnded { event in
                                defer { trace = [] }
                                guard let p = Self.normalize(event.location, in: proxy.size) else {
                                    input([]); return
                                }
                                input(tool == .trace ? trace + [p] : [p])
                            })
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tool == nil ? "登山隊のプレビュー" : "コースの編集")
        .accessibilityIdentifier("stage")
    }

    static func normalize(_ p: CGPoint, in size: CGSize) -> CGPoint? {
        guard size.width > 0, size.height > 0, p.x >= 0, p.y >= 0, p.x <= size.width, p.y <= size.height
        else { return nil }
        return CGPoint(x: p.x / size.width, y: p.y / size.height)
    }
}
