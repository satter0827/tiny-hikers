import HikersCore
import SwiftUI
import UniformTypeIdentifiers

private struct DiagnosticReport: Transferable {
    let diagnostics: Diagnostics
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { try await $0.diagnostics.sharedReport() }
            .suggestedFileName("Photokotoko-diagnostics.json")
    }
}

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
    let diagnostics: Diagnostics
    @Environment(\.dismiss) private var dismiss
    @State private var confirming = false
    @State private var failure = false
    @State private var deleted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(playText("report.title")).font(.title2.bold())
                Spacer()
                Button(playText("close")) { dismiss() }.accessibilityIdentifier("closeDiagnostics")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    #if DEBUG
                        Text(playText("report.details"))
                    #else
                        Text(playText("report.session"))
                    #endif
                    Text(playText("report.privacy")).foregroundStyle(.secondary)
                    if let info = Publication.current {
                        if let policy = info.link(\.privacyURL) {
                            Link(playText("help.privacy"), destination: policy)
                        }
                        if let support = info.link(\.supportURL) {
                            Link(playText("help.contact"), destination: support)
                        }
                    }
                    if deleted {
                        Text(playText("report.deleted")).accessibilityIdentifier("diagnosticsDeleted")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if !deleted {
                ShareLink(
                    item: DiagnosticReport(diagnostics: diagnostics),
                    preview: SharePreview(playText("report.title"))
                ) {
                    Label(playText("report.share"), systemImage: "square.and.arrow.up").frame(
                        maxWidth: .infinity)
                }.buttonStyle(.borderedProminent).accessibilityIdentifier("shareDiagnostics")
                Button(playText("report.delete"), role: .destructive) { confirming = true }
                    .frame(maxWidth: .infinity).accessibilityIdentifier("deleteDiagnostics")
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
            }
        }.padding(20)
            #if os(macOS)
                .frame(minWidth: 370, idealWidth: 480, minHeight: 360, idealHeight: 540)
            #endif
            .alert(playText("report.error"), isPresented: $failure) { Button(playText("close")) {} }
    }
}
