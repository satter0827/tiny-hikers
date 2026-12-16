import HikersUI
import SwiftUI

@main
struct Preview: App {
    var body: some SwiftUI.Scene {
        Window(
            Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Photokotoko",
            id: "studio"
        ) {
            HikersView().frame(minWidth: 360, minHeight: 530)
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 407, height: 882).windowResizability(
            .contentMinSize)
    }
}
