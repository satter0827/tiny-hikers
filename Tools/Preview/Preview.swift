import HikersUI
import SwiftUI

@main
struct Preview: App {
    var body: some SwiftUI.Scene {
        Window("ちいさな登山隊", id: "studio") {
            HikersView().frame(minWidth: 530, minHeight: 610)
        }.defaultSize(width: 620, height: 820).windowResizability(.contentMinSize)
    }
}
