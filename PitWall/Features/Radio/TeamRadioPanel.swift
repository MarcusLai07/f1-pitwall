import AppKit
import SwiftUI

/// Team radio clips up to the board's time, newest first: driver, track time and length, a play
/// button, and a transcript under each when transcripts are on. A port of the extension's
/// src/widgets/TeamRadio.tsx.
struct TeamRadioPanel: View {
    let store: PitwallStore

    var body: some View {
        let model = store.radio
        Panel("Team radio", accessory: { TranscriptSwitch(transcripts: model.transcripts) }) {
            RadioList(store: store, model: model, player: model.player, transcripts: model.transcripts)
        }
        .onDisappear { model.player.stop() }
    }
}

private struct RadioList: View {
    let store: PitwallStore
    let model: TeamRadioModel
    let player: RadioPlayer
    let transcripts: RadioTranscripts

    /// The newest clip when the list last changed: new clips slide in over it
    @State private var top: URL?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The clips are the source's that's showing, and none while a replay loads
        let current = TeamRadioModel.Origin(source: store.source, session: store.session?.key)
        let clips = model.origin == current && store.status != .loading ? model.clips : []
        // A clip or two arriving on top slides in; a seek or a new session swaps the list at once
        let arriving = top != nil && clips.first?.url != top && clips.prefix(4).contains { $0.url == top }
        Group {
            if clips.isEmpty {
                Text(emptyText)
                    .font(.f1(size: 13))
                    .foregroundStyle(Theme.muted)
                    .multilineTextAlignment(.center)
                    .padding()
                    .transition(.opacity)
            } else {
                let playing = player.playing
                let queued = transcripts.enabled ? Set(transcripts.queue) : []
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(clips) { clip in
                            let isPlaying = playing == clip.url
                            ClipRow(
                                clip: clip,
                                length: model.lengths[clip.url],
                                isPlaying: isPlaying,
                                cantPlay: player.failed.contains(clip.url),
                                line: transcripts.enabled ? line(clip.url, queued: queued) : nil,
                                progress: isPlaying ? player.progress : nil,
                                toggle: { player.toggle(clip.url) }
                            )
                            .equatable()
                            .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
                            .onAppear { model.wantLength(clip.url) }
                        }
                    }
                    .animation(arriving && !reduceMotion ? Theme.glide : nil, value: clips.first?.url)
                }
                .scrollIndicators(.never)
            }
        }
        .onAppear { top = clips.first?.url }
        .onChange(of: clips.first?.url) { _, first in top = first }
    }

    private var emptyText: String {
        if store.source == .none { return "No session" }
        // F1's free feed has no radio
        if store.source == .live && store.feed?.withToken != true { return "Team radio comes with your F1 TV sign-in (click the session name, or ⌘O, to sign in)" }
        return "No team radio yet"
    }

    private func line(_ url: URL, queued: Set<URL>) -> TranscriptLine {
        if let text = transcripts.texts[url] { return text.isEmpty ? .noSpeech : .text(text) }
        if transcripts.failed.contains(url) { return .failed }
        if transcripts.working == url { return .working }
        if queued.contains(url) { return .waiting }
        return .none
    }
}

/// What shows under a clip when transcripts are on
private enum TranscriptLine: Equatable {
    case none, text(String), noSpeech, failed, working, waiting

    var label: String? {
        switch self {
        case .none: nil
        case .text(let t): "“\(t)”"
        case .noSpeech: "No speech"
        case .failed: "Couldn't transcribe"
        case .working: "Transcribing…"
        case .waiting: "Waiting to transcribe"
        }
    }

    var isText: Bool {
        if case .text = self { return true }
        return false
    }
}

private struct ClipRow: View, Equatable {
    let clip: RadioClip
    let length: Double?
    let isPlaying: Bool
    let cantPlay: Bool
    let line: TranscriptLine?
    let progress: RadioPlayer.Progress?
    let toggle: () -> Void

    static func == (a: ClipRow, b: ClipRow) -> Bool {
        a.clip == b.clip && a.length == b.length && a.isPlaying == b.isPlaying && a.cantPlay == b.cantPlay
            && a.line == b.line && a.progress == b.progress
    }

    private static let new = Color(hex: "38bdf8")

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                PlayButton(isPlaying: isPlaying, cantPlay: cantPlay, toggle: toggle)
                ListBadge(tla: clip.tla, colorHex: clip.colorHex)
                Text(clip.time)
                    .font(.timing(12.5, weight: .semibold))
                    .foregroundStyle(isPlaying ? Theme.text : Theme.muted)
                if let length {
                    Text(Self.length(length))
                        .font(.timing(11, weight: .regular))
                        .foregroundStyle(Theme.dim)
                        .help("Length")
                        .transition(.opacity)
                }
                if isPlaying {
                    RadioLevelMeter(running: progress?.running == true)
                        .frame(width: 15, height: 12)
                        .transition(.opacity)
                }
                Spacer(minLength: 0)
                if clip.isNew {
                    Circle()
                        .fill(Self.new)
                        .frame(width: 7, height: 7)
                        .shadow(color: Self.new.opacity(0.7), radius: 3)
                        .help("New")
                        .transition(.opacity)
                }
            }
            .frame(minHeight: 26)
            if let line, let label = line.label {
                HStack(spacing: 6) {
                    if line == .working { PulseDot(color: Theme.muted, size: 4) }
                    Text(label)
                        .font(.f1(size: 12.5, weight: line.isText ? .regular : .medium))
                        .foregroundStyle(line.isText ? Theme.text : Theme.dim)
                        .lineSpacing(1)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.leading, 36)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isPlaying ? Theme.red.opacity(0.07) : .clear)
        .overlay(alignment: .leading) {
            if isPlaying { Theme.red.frame(width: 2).transition(.opacity) }
        }
        .overlay(alignment: .bottom) {
            if let progress {
                ClipProgressBar(progress: progress).frame(height: 2)
            } else {
                Theme.line.frame(height: 1)
            }
        }
        .animation(Theme.fade, value: isPlaying)
        .animation(Theme.fade, value: line)
        .animation(Theme.fade, value: length)
    }

    /// 14.2 → "0:14"
    static func length(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// The round play / pause button
private struct PlayButton: View {
    let isPlaying: Bool
    let cantPlay: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            Image(systemName: cantPlay ? "xmark" : isPlaying ? "pause.fill" : "play.fill")
                .font(.system(size: 9, weight: .bold))
                // The triangle's weight sits left of its box
                .offset(x: cantPlay || isPlaying ? 0 : 0.5)
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(PlayButtonStyle(isPlaying: isPlaying, cantPlay: cantPlay))
        .disabled(cantPlay)
        .help(cantPlay ? "Couldn't load this clip" : isPlaying ? "Pause radio" : "Play radio")
    }
}

private struct PlayButtonStyle: ButtonStyle {
    let isPlaying: Bool
    let cantPlay: Bool

    func makeBody(configuration: Configuration) -> some View {
        Hoverable(configuration, pressed: 0.9, shape: Circle()) { hover in
            let fill: Color = cantPlay ? Color(hex: "18181b") : isPlaying ? Theme.red : hover ? Theme.faint : Theme.border
            configuration.label
                .foregroundStyle(cantPlay ? Color(hex: "52525b") : isPlaying || hover ? Color.white : Color(hex: "e4e4e7"))
                .frame(width: 26, height: 26)
                .background(Circle().fill(fill))
                .overlay(Circle().strokeBorder(Color.white.opacity(isPlaying || cantPlay ? 0 : 0.06), lineWidth: 1))
                .shadow(color: isPlaying ? Theme.red.opacity(0.45) : .clear, radius: 6)
                .animation(Theme.fade, value: isPlaying)
        }
    }
}

/// The transcripts switch and what transcription is up to, in the panel's header
private struct TranscriptSwitch: View {
    let transcripts: RadioTranscripts

    var body: some View {
        let on = transcripts.enabled
        HStack(spacing: 10) {
            if let status {
                Text(status.text)
                    .font(.f1(size: 10.5))
                    .foregroundStyle(status.isError ? Color(hex: "f87171") : Theme.dim)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(status.tip)
                    .transition(.opacity)
            }
            Button { transcripts.setEnabled(!on) } label: {
                HStack(spacing: 7) {
                    Text("Transcripts".uppercased())
                        .font(.caps(9.5))
                        .tracking(0.9)
                    SwitchTrack(on: on)
                }
            }
            .buttonStyle(SwitchButtonStyle(on: on))
            .help("Transcribes radio on this Mac with Apple's speech recognition. The speech model downloads once.")
            .accessibilityLabel("Transcripts")
            .accessibilityValue(on ? "On" : "Off")
            .accessibilityAddTraits(.isToggle)
        }
        .animation(Theme.fade, value: status?.text)
    }

    private var status: (text: String, tip: String, isError: Bool)? {
        switch transcripts.status {
        case .off:
            return nil
        case .preparing(let fraction):
            guard let fraction else { return ("Loading speech model", "", false) }
            return ("Downloading speech model · \(Int(fraction * 100))%", "", false)
        case .ready:
            let pending = transcripts.pending
            return (pending > 0 ? "\(pending) to go" : "Up to date", "", false)
        case .denied:
            return ("Speech recognition is off", "Allow Pit Wall in System Settings → Privacy & Security → Speech Recognition, then switch transcripts off and on.", true)
        case .unavailable:
            return ("Not available on this Mac", "This Mac has no on-device speech recognition for English.", true)
        case .failed(let error):
            return ("Speech model failed to load", error, true)
        }
    }
}

/// A small switch in the board's colours: red when on, the knob sliding across
private struct SwitchTrack: View {
    let on: Bool

    var body: some View {
        ZStack(alignment: on ? .trailing : .leading) {
            Capsule()
                .fill(on ? Theme.red : Theme.secondary)
                .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.1), lineWidth: 1))
            Circle()
                .fill(on ? Color.white : Theme.muted)
                .frame(width: 11, height: 11)
                .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                .padding(2)
        }
        .frame(width: 26, height: 15)
        .animation(Theme.snappy, value: on)
    }
}

private struct SwitchButtonStyle: ButtonStyle {
    let on: Bool

    func makeBody(configuration: Configuration) -> some View {
        Hoverable(configuration) { hover in
            configuration.label
                .foregroundStyle(on || hover ? Theme.text : Theme.muted)
                .padding(.leading, 8)
                .padding(.trailing, 3)
                .frame(height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(hover ? Theme.hover : .clear))
        }
    }
}

// MARK: - Core Animation

/// A little level meter while a clip plays: four bars that bounce, run by Core Animation so playback
/// never redraws SwiftUI. While the clip loads or stalls, the bars rest low and breathe.
private struct RadioLevelMeter: NSViewRepresentable {
    let running: Bool

    func makeNSView(context: Context) -> LevelMeterView { LevelMeterView() }

    func updateNSView(_ view: LevelMeterView, context: Context) {
        view.running = running
    }
}

private final class LevelMeterView: NSView {
    private static let count = 4
    private static let periods: [CFTimeInterval] = [0.42, 0.31, 0.53, 0.37]
    private static let peaks: [CGFloat] = [0.9, 1, 0.7, 0.85]
    private static let rest: CGFloat = 0.28

    var running = false {
        didSet { if running != oldValue { restart() } }
    }
    private var bars: [CALayer] = []

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for _ in 0..<Self.count {
            let bar = CALayer()
            bar.backgroundColor = NSColor(Theme.red).cgColor
            bar.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(bar)
            bars.append(bar)
        }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let n = CGFloat(Self.count)
        let gap: CGFloat = 1.5
        let w = max(1.5, (bounds.width - gap * (n - 1)) / n)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            bar.position = CGPoint(x: CGFloat(i) * (w + gap) + w / 2, y: 0)
            bar.cornerRadius = w / 2
        }
        CATransaction.commit()
        restart()
    }

    private func restart() {
        let now = CACurrentMediaTime()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, bar) in bars.enumerated() {
            bar.removeAllAnimations()
            bar.transform = CATransform3DMakeScale(1, Self.rest, 1)
            if running {
                let bounce = CABasicAnimation(keyPath: "transform.scale.y")
                bounce.fromValue = Self.rest
                bounce.toValue = Self.peaks[i]
                bounce.duration = Self.periods[i]
                bounce.autoreverses = true
                bounce.repeatCount = .infinity
                bounce.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                // Out of step with each other
                bounce.beginTime = now - Double(i) * 0.13
                bounce.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
                bar.add(bounce, forKey: "level")
            } else {
                let breathe = CABasicAnimation(keyPath: "opacity")
                breathe.fromValue = 1
                breathe.toValue = 0.35
                breathe.duration = 0.7
                breathe.autoreverses = true
                breathe.repeatCount = .infinity
                breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                breathe.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
                bar.add(breathe, forKey: "level")
            }
        }
        CATransaction.commit()
    }
}

/// The playing clip's progress: a line Core Animation draws and moves on its own, so playback
/// never redraws SwiftUI. It's told only where playback stood at its last event.
private struct ClipProgressBar: NSViewRepresentable {
    let progress: RadioPlayer.Progress

    func makeNSView(context: Context) -> ProgressLineView { ProgressLineView() }

    func updateNSView(_ view: ProgressLineView, context: Context) {
        view.progress = progress
    }
}

private final class ProgressLineView: NSView {
    var progress: RadioPlayer.Progress? {
        didSet { if progress != oldValue { restart() } }
    }

    private let fill = CALayer()

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 1, alpha: 0.07).cgColor
        fill.backgroundColor = NSColor(Theme.red).cgColor
        fill.anchorPoint = .zero
        fill.shadowColor = NSColor(Theme.red).cgColor
        fill.shadowOpacity = 0.6
        fill.shadowRadius = 2
        fill.shadowOffset = .zero
        layer?.addSublayer(fill)
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        restart()
    }

    /// Puts the line where playback is now and, while it plays, runs it to the end in the clip's time
    private func restart() {
        guard let progress else { return }
        let width = bounds.width
        let now = CACurrentMediaTime()
        let fraction = progress.fraction(at: now)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.removeAllAnimations()
        fill.frame = CGRect(x: 0, y: 0, width: width * fraction, height: bounds.height)
        CATransaction.commit()
        guard progress.running, let duration = progress.duration, fraction < 1 else { return }
        let run = CABasicAnimation(keyPath: "bounds.size.width")
        run.fromValue = width * fraction
        run.toValue = width
        run.duration = (1 - fraction) * duration
        run.fillMode = .forwards
        run.isRemovedOnCompletion = false
        fill.add(run, forKey: "progress")
    }
}
