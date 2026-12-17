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
                    Text(playText("report.details"))
                    Text(playText("report.privacy")).foregroundStyle(.secondary)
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
