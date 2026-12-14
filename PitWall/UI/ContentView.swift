import AppKit
import SwiftUI

/// The board: the timing tower over the drawer on the left; the map over telemetry, the sector
/// leaderboard and team radio on the right. Native split views, so every divider drags, and the
/// View menu shows or hides the optional panels.
struct ContentView: View {
    /// The map's column is never narrower than this; the tower's, than `Columns.minimum` (so its
    /// sectors always show). With the gutter and the board's edges, that's the window's least width.
    static let minRight: CGFloat = 480
    static let minWidth = Columns.minimum + 8 + minRight + 16

    let store: PitwallStore
    @State private var showSessions = false
    @State private var keyMonitor: Any?
    // Which panels are on the board (View menu)
    @AppStorage(BoardPanel.drawer.key) private var showDrawer = true
    @AppStorage(BoardPanel.telemetry.key) private var showTelemetry = true
    @AppStorage(BoardPanel.sectors.key) private var showSectors = true
    @AppStorage(BoardPanel.radio.key) private var showRadio = true
    /// The drawer folds down to its tab bar (click the open tab)
    @AppStorage(DrawerPanel.expandedKey) private var drawerExpanded = true
    // Where the gutters are, as each first pane's share
    @AppStorage("split.columns") private var columnsSplit = 0.44
    @AppStorage("split.left") private var leftSplit = 0.64
    @AppStorage("split.right") private var rightSplit = 0.58
    @AppStorage("split.lower") private var lowerSplit = 0.6
    @AppStorage("split.side") private var sideSplit = 0.42

    var body: some View {
        VStack(spacing: 0) {
            Isolated { TopBar(store: store, showSessions: $showSessions) }
                .frame(height: TopBar.height)

            BoardSplit(direction: .horizontal, fraction: $columnsSplit, defaultFraction: 0.44, minFirst: Columns.minimum, minSecond: Self.minRight, maxFirst: 1000) {
                leftColumn
            } second: {
                rightColumn
            }
            .padding(8)
            .background(Theme.background)

            if store.source == .replay {
                Isolated { ReplayBar(store: store) }
                    .frame(height: 50)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .font(.f1(size: 13))
        .background(Theme.background)
        .animation(Theme.glide, value: showDrawer)
        .animation(Theme.glide, value: drawerExpanded)
        .animation(Theme.glide, value: showTelemetry)
        .animation(Theme.glide, value: showSectors)
        .animation(Theme.glide, value: showRadio)
        .animation(Theme.glide, value: store.source)
        // The header shares the title bar's row, beside the window buttons
        .ignoresSafeArea(.container, edges: .top)
        .background(TrafficLights(barHeight: TopBar.height))
        .overlay {
            if store.source == .none {
                StartCard(store: store, showSessions: $showSessions)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            }
        }
        .sheet(isPresented: $showSessions) {
            SessionPicker(store: store, isPresented: $showSessions)
        }
        .onAppear {
            installKeys()
            autoplay()
        }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        }
    }

    /// The tower over the drawer (race control and the session's records)
    private var leftColumn: some View {
        BoardSplit(
            direction: .vertical, fraction: $leftSplit, defaultFraction: 0.64,
            showSecond: showDrawer, minFirst: 220, minSecond: 150,
            secondFixed: drawerExpanded ? nil : DrawerPanel.barHeight
        ) {
            Isolated {
                TimingTower(store: store)
                    // New race control messages pop up over the tower's foot, above the drawer
                    .overlay(alignment: .bottomLeading) {
                        RaceControlToasts(store: store).padding(10)
                    }
            }
        } second: {
            Isolated { DrawerPanel(store: store) }
        }
    }

    /// The map over telemetry, the sector leaderboard and team radio
    private var rightColumn: some View {
        BoardSplit(
            direction: .vertical, fraction: $rightSplit, defaultFraction: 0.58,
            showSecond: showTelemetry || showSectors || showRadio, minFirst: 220, minSecond: 200
        ) {
            Isolated {
                Panel {
                    TrackMapView(store: store)
                        .overlay(alignment: .top) { MapBannerView(store: store) }
                        .animation(.easeOut(duration: 0.25), value: store.banners.current)
                }
            }
        } second: {
            BoardSplit(
                direction: .horizontal, fraction: $lowerSplit, defaultFraction: 0.6,
                showFirst: showTelemetry, showSecond: showSectors || showRadio, minFirst: 260, minSecond: 230
            ) {
                Isolated { TelemetryPanel(store: store) }
            } second: {
                BoardSplit(
                    direction: .vertical, fraction: $sideSplit, defaultFraction: 0.42,
                    showFirst: showSectors, showSecond: showRadio, minFirst: 110, minSecond: 110
                ) {
                    Isolated { SectorLeaderboard(store: store) }
                } second: {
                    Isolated { TeamRadioPanel(store: store) }
                }
            }
        }
    }

    /// For profiling and screenshots: launched with `-PitWallReplay '<SessionRef as JSON>'`, load
    /// that replay and play it. `-PitWallReplayAt <minutes>` starts that far in and
    /// `-PitWallSelect 1,4` picks those drivers.
    private func autoplay() {
        // Read raw: as a launch default, JSON would be parsed as a property list
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            args.firstIndex(of: flag).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
        }
        guard store.source == .none,
              let json = value("-PitWallReplay"),
              let session = try? JSONDecoder().decode(SessionRef.self, from: Data(json.utf8))
        else { return }
        store.startReplay(session)
        Task { @MainActor in
            while store.source == .replay, store.replay?.loadProgress != nil || store.status == .loading {
                try? await Task.sleep(for: .milliseconds(250))
            }
            if let minutes = value("-PitWallReplayAt").flatMap(Double.init), let r = store.replay {
                store.seek(to: r.start + minutes * 60_000)
            }
            for num in value("-PitWallSelect")?.split(separator: ",") ?? [] where !store.selected.contains(String(num)) {
                store.toggleSelected(String(num))
            }
            if store.replay?.playing == false { store.togglePlaying() }
        }
    }

    /// Space plays and pauses, ← → skip 10 s — except while typing in a text field
    private func installKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                  store.replay != nil,
                  !(event.window?.firstResponder is NSText),
                  event.window?.attachedSheet == nil
            else { return event }
            switch event.keyCode {
            case 49: store.togglePlaying() // space
            case 123: store.skip(by: -10) // ←
            case 124: store.skip(by: 10) // →
            default: return event
            }
            return nil
        }
    }
}

/// With nothing playing: follow live or pick a session
private struct StartCard: View {
    let store: PitwallStore
    @Binding var showSessions: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(LinearGradient(colors: [Color(hex: "ff2a1f"), Theme.red], startPoint: .top, endPoint: .bottom))
                    .frame(width: 7, height: 30)
                    .transformEffect(CGAffineTransform(a: 1, b: 0, c: -0.22, d: 1, tx: 3, ty: 0))
                Text("PIT WALL").font(.f1(size: 30, weight: .black)).tracking(3)
            }
            Text("F1 live timing, track map and telemetry")
                .font(.f1(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button {
                    store.startLive()
                } label: {
                    Label("Follow live", systemImage: "dot.radiowaves.left.and.right")
                }
                .buttonStyle(PillButtonStyle(prominent: true, height: 36))
                Button {
                    showSessions = true
                } label: {
                    Label("Replay a session…", systemImage: "play.rectangle")
                }
                .buttonStyle(PillButtonStyle(height: 36))
            }
            .padding(.top, 4)
            if !store.account.isSignedIn {
                Text("Replays work without an account, from OpenF1. Sign in to F1 TV (in Sessions) for cars and telemetry live.")
                    .font(.f1(size: 11.5)).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 380)
            }
        }
        .padding(.horizontal, 40)
        .padding(.vertical, 32)
        .background(PanelBackground().opacity(0.92).clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous)))
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.border, lineWidth: 1))
        .shadow(color: .black.opacity(0.6), radius: 40, y: 10)
    }
}

/// The panels the View menu can hide, and where their setting is kept
enum BoardPanel: String, CaseIterable {
    case drawer, telemetry, sectors, radio

    var key: String { "panel.\(rawValue)" }

    var title: String {
        switch self {
        case .drawer: "Drawer"
        case .telemetry: "Telemetry"
        case .sectors: "Sector Leaderboard"
        case .radio: "Team Radio"
        }
    }
}

/// View ▸ panel toggles
struct PanelCommands: Commands {
    @AppStorage(BoardPanel.drawer.key) private var drawer = true
    @AppStorage(BoardPanel.telemetry.key) private var telemetry = true
    @AppStorage(BoardPanel.sectors.key) private var sectors = true
    @AppStorage(BoardPanel.radio.key) private var radio = true

    var body: some Commands {
        CommandGroup(before: .toolbar) {
            Toggle(BoardPanel.drawer.title, isOn: $drawer).keyboardShortcut("1", modifiers: [.command, .option])
            Toggle(BoardPanel.telemetry.title, isOn: $telemetry).keyboardShortcut("2", modifiers: [.command, .option])
            Toggle(BoardPanel.sectors.title, isOn: $sectors).keyboardShortcut("3", modifiers: [.command, .option])
            Toggle(BoardPanel.radio.title, isOn: $radio).keyboardShortcut("4", modifiers: [.command, .option])
            Divider()
        }
    }
}
