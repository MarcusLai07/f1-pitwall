import SwiftUI

@main
struct PitWallApp: App {
    @State private var store = PitwallStore()

    init() {
        F1Font.register()
        Updater.shared.start()
    }

    var body: some Scene {
        Window("Pit Wall", id: "board") {
            ContentView(store: store)
                .frame(minWidth: ContentView.minWidth, minHeight: 600)
                .preferredColorScheme(.dark)
        }
        .defaultSize(width: 1440, height: 900)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .commands {
            CommandGroup(replacing: .newItem) {}
            UpdateCommands()
            PanelCommands()
            // Space and the arrow keys work on the board itself (ContentView), so they never
            // steal keys from a text field; these are the menu equivalents
            CommandMenu("Playback") {
                Button("Play / Pause (Space)") { store.togglePlaying() }
                    .disabled(store.replay == nil)
                Button("Back 10 Seconds (←)") { store.skip(by: -10) }
                    .disabled(store.replay == nil)
                Button("Forward 10 Seconds (→)") { store.skip(by: 10) }
                    .disabled(store.replay == nil)
                Divider()
                Button("Follow Live") { store.startLive() }
                    .keyboardShortcut("l", modifiers: [.command, .shift])
                Button("Stop") { store.stopSource() }
                    .disabled(store.source == .none)
            }
        }
    }
}
