import HikersCore
import SwiftUI

struct Publication: Decodable {
    let privacyURL: String
    let supportURL: String
    let contactEmail: String

    static let current: Self? = {
        guard let url = Bundle.module.url(forResource: "Publication", withExtension: "json"),
            let data = try? Data(contentsOf: url)
        else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }()

    func link(_ path: KeyPath<Self, String>) -> URL? {
        guard let url = URL(string: self[keyPath: path]), url.scheme == "https",
            url.host != nil, url.user == nil, url.password == nil
        else { return nil }
        return url
    }
}

struct DiagnosticPanel: View {
    #if DEBUG
        let diagnostics: Diagnostics?
    #endif
    @Environment(\.dismiss) private var dismiss
    @State private var selection: ReportIssue?
    private static let version =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        let report = selection?.report(version: Self.version)
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(playText("report.title")).font(.title2.bold())
                Spacer()
                Button(playText("close")) { dismiss() }.accessibilityIdentifier("closeDiagnostics")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(playText("report.question")).font(.headline)
                    VStack(spacing: 0) {
                        ForEach(ReportIssue.allCases, id: \.self) { issue in
                            Button {
                                selection = issue
                            } label: {
                                Label(
                                    issue.label(),
                                    systemImage: selection == issue ? "checkmark.circle.fill" : "circle"
                                )
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                                .accessibilityAddTraits(selection == issue ? .isSelected : [])
                                .accessibilityIdentifier("report-\(issue.rawValue)")
                        }
                    }
                    Divider()
                    Text(playText("report.privacy")).foregroundStyle(.secondary)
                    if let report {
                        Text(verbatim: report).font(.body.bold())
                            .accessibilityIdentifier("reportPreview")
                    }
                    ShareLink(item: report ?? "") {
                        Label(playText("share"), systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).disabled(report == nil)
                        .accessibilityIdentifier("shareDiagnostics")
                    if let info = Publication.current {
                        if let policy = info.link(\.privacyURL) {
                            Link(playText("help.privacy"), destination: policy)
                        }
                        if let support = info.link(\.supportURL) {
                            Link(playText("help.contact"), destination: support)
                        }
                    }
                    #if DEBUG
                        if let diagnostics { DiagnosticHistory(diagnostics: diagnostics) }
                    #endif
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(20)
            #if os(macOS)
                .frame(minWidth: 370, idealWidth: 480, minHeight: 360, idealHeight: 620)
            #endif
    }
}

#if DEBUG
    private struct DiagnosticHistory: View {
        let diagnostics: Diagnostics
        @State private var confirming = false
        @State private var failure = false
        @State private var deleted = false

        var body: some View {
            Divider()
            Text(playText("report.details")).font(.footnote)
            if deleted {
                Text(playText("report.deleted")).accessibilityIdentifier("diagnosticsDeleted")
            } else {
                Button(playText("report.delete"), role: .destructive) { confirming = true }
                    .accessibilityIdentifier("deleteDiagnostics")
                    .confirmationDialog(
                        playText("report.confirm"), isPresented: $confirming, titleVisibility: .visible
                    ) {
                        Button(playText("report.clear"), role: .destructive) {
                            Task {
                                do {
                                    try await diagnostics.clear()
                                    deleted = true
                                } catch { failure = true }
                            }
                        }
                        Button(playText("cancel"), role: .cancel) {}
                    }
                    .alert(playText("report.error"), isPresented: $failure) { Button(playText("close")) {} }
            }
        }
    }
#endif
