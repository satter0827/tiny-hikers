import Foundation
import HikersCore

let playText = PlayText()

struct PlayText: Sendable {
    let bundle: Bundle
    private let textLocale: Locale
    private let numberLocale: Locale

    init(bundle: Bundle = .module, locale: Locale = .current) {
        self.bundle = bundle
        // Plural rules follow the translation, while replay times follow the user's region.
        textLocale = Locale(identifier: bundle.preferredLocalizations.first ?? locale.identifier)
        numberLocale = locale
    }

    func callAsFunction(_ key: String, _ arguments: CVarArg...) -> String {
        let fallback = bundle.localizedString(forKey: "app.name", value: "Photokotoko", table: nil)
        let format = bundle.localizedString(forKey: key, value: fallback, table: nil)
        if arguments.isEmpty { return format }
        return String(format: format, locale: textLocale, arguments: arguments)
    }

    func counts(people: Int, toys: Int) -> String {
        self("stage.counts", self("count.people", people), self("count.toys", toys))
    }

    func time(frame: Int, total: Int) -> String {
        func seconds(_ frames: Int) -> String {
            (Double(frames) / Double(Recording.fps)).formatted(
                .number.locale(numberLocale).precision(.fractionLength(1)))
        }
        return self("replay.time", seconds(frame), seconds(total))
    }

    func feedback(_ issue: Studio.Feedback) -> String {
        switch issue {
        case .saveError: self("error.saveWorld")
        case .peopleLimit: self("limit.people", Simulation.peopleLimit)
        case .itemLimit: self("limit.toys", Simulation.itemLimit)
        case .noGap: self("bridge.noGap")
        }
    }

    func addLabel(_ kind: Kind) -> String {
        switch kind {
        case .red, .yellow, .green, .bridge: self("add.\(kind.rawValue)")
        default: self("add.toy", self("kind.\(kind.rawValue)"))
        }
    }

    func name(_ actor: Actor, in actors: [Actor]) -> String {
        let kind = self("kind.\(actor.kind.rawValue)")
        if actor.kind.person {
            let ornament = self("hat.\(actor.personality.ornament)")
            return self(actor.personality.stitched ? "name.stitched" : "name.hat", kind, ornament)
        }
        let matches = actors.filter { $0.kind == actor.kind }
        guard matches.count > 1, let index = matches.firstIndex(where: { $0.id == actor.id }) else {
            return kind
        }
        return self("name.toy", kind, index + 1)
    }
}

enum ReportIssue: String, CaseIterable {
    case openPhoto, movement, saveWork, shareWork, other

    func label(_ text: PlayText = playText) -> String {
        text("report.\(rawValue)")
    }

    func report(version: String?, text: PlayText = playText) -> String? {
        guard let version, !version.isEmpty else { return nil }
        return label(text) + "\n" + text("report.version", version)
    }
}
