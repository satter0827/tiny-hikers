import Foundation

package struct BridgeChoice: Sendable {
    package let left, right: Int
    package let span: Ridge
    package var center: CGPoint { span.at((span.left + span.right) / 2) }
}

extension Simulation {
    func overlapsBridge(_ span: Ridge) -> Bool {
        actors.contains { actor in
            guard let deck = actor.span else { return false }
            // The original deck in a sample can extend further onto both banks.
            let left = max(deck.left, span.left), right = min(deck.right, span.right)
            guard right - left >= min(deck.width, span.width) / 2 else { return false }
            let x = (left + right) / 2
            return abs(deck.at(x).y - span.at(x).y) < Kind.red.height
        }
    }

    package func bridges(in view: CGRect) -> [BridgeChoice] {
        var choices: [BridgeChoice] = []
        for (i, left) in paths.enumerated() {
            for (j, right) in paths.enumerated() where right.left > left.right {
                // Seat the planks on both banks, including gaps shorter than the minimum deck.
                let gap = right.left - left.right
                let inset = max(8, (Terrain.minimumSpan - gap) / 2 + 1)
                let a = left.at(left.right - inset), b = right.at(right.left + inset)
                guard view.contains(a), view.contains(b),
                    let span = Terrain.bridge(a, b, height: size.height),
                    span.points.allSatisfy(view.contains), !overlapsBridge(span)
                else { continue }
                // Don't skip a nearer bank on the same level.
                guard
                    !paths.contains(where: { other in
                        guard other.left > left.right, other.right < right.left else { return false }
                        let x = (other.left + other.right) / 2
                        return abs(other.at(x).y - span.at(x).y) < Kind.red.height / 2
                    })
                else { continue }
                choices.append(BridgeChoice(left: i, right: j, span: span))
            }
        }
        return choices
    }

    package func bridge(near point: CGPoint?, in view: CGRect, scale: Double = 1) -> Ridge? {
        let p = point ?? CGPoint(x: view.midX, y: view.midY)
        func distance(_ choice: BridgeChoice) -> Double { choice.span.at(p.x).distance(to: p) }
        guard let best = bridges(in: view).min(by: { distance($0) < distance($1) }),
            point == nil || distance(best) * scale <= 64
        else { return nil }
        return best.span
    }
}
