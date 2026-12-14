import SwiftUI

/// Every session of the season, with Replay for each (from F1's archive when signed in, otherwise
/// from OpenF1), Follow live, and the F1 TV sign-in. Offers the season under way and, once its
/// calendar is out, the next one, whose sessions open as they're run (SeasonSchedule.pickerSeasons).
struct SessionPicker: View {
    let store: PitwallStore
    @Binding var isPresented: Bool
    var schedule = SeasonSchedule.shared

    /// The season picked; until one is, the one under way
    @State private var picked: Int?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let seasons = schedule.pickerSeasons
        let year = picked.flatMap { seasons.contains($0) ? $0 : nil } ?? seasons[0]
        let entry = schedule.seasons[year]
        let meetings = entry?.season?.meetings ?? []
        VStack(spacing: 0) {
            SeasonPopoverHeader(title: "Sessions", detail: nil, height: 52) {
                if seasons.count > 1 {
                    SegmentPills(selection: Binding(get: { year }, set: { picked = $0 }), values: seasons) { String($0) }
                }
                Button("Done") { isPresented = false }
                    .buttonStyle(PillButtonStyle())
                    .keyboardShortcut(.cancelAction)
            }

            VStack(spacing: 10) {
                // Live picks up a new sign-in (car data, radio) by reconnecting
                SignInSection(account: store.account) {
                    if store.source == .live { store.startLive() }
                }

                HStack(spacing: 10) {
                    Button {
                        store.startLive()
                        isPresented = false
                    } label: {
                        Label("Follow live", systemImage: "dot.radiowaves.left.and.right")
                    }
                    .buttonStyle(PillButtonStyle(prominent: true))
                    Text("F1's live feed, for whatever session is running now")
                        .font(.f1(size: 11.5)).foregroundStyle(Theme.muted)
                    Spacer()
                }
            }
            .padding(16)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }

            ZStack {
                if case .failed(let error) = entry {
                    Text(error).font(.f1(size: 12.5)).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).padding(30)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else if entry?.season == nil {
                    ProgressView().controlSize(.small)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else if meetings.isEmpty {
                    Text("No sessions listed for \(String(year)) yet")
                        .font(.f1(size: 12.5)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .transition(.opacity)
                } else {
                    let started = meetings.filter { $0.sessions.contains { $0.phase() != .upcoming } }
                        .sorted { ($0.start ?? .distantPast) > ($1.start ?? .distantPast) }
                    let upcoming = meetings.filter { $0.sessions.allSatisfy { $0.phase() == .upcoming } }
                        .sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            Section {
                                ForEach(started) { row($0) }
                            }
                            if !upcoming.isEmpty {
                                Section {
                                    ForEach(upcoming) { row($0) }
                                } header: {
                                    SectionHeading(title: "Coming up")
                                }
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    .scrollIndicators(.never)
                    .id(year)
                    .transition(.opacity.combined(with: .offset(y: 8)))
                }
            }
            .frame(maxHeight: .infinity)
            .animation(reduceMotion ? nil : Theme.snappy, value: year)
            .animation(Theme.fade, value: entry?.season == nil)
        }
        .frame(width: 620, height: 640)
        .background(PanelBackground())
        .task(id: year) {
            schedule.start(account: store.account)
            schedule.ensure(year)
            // The next season shows once OpenF1 lists it
            schedule.ensure(seasons[0] + 1)
        }
    }

    private func row(_ meeting: Meeting) -> some View {
        MeetingRow(meeting: meeting, current: store.session?.key) { session in
            if session.phase() == .live { store.startLive() } else { store.startReplay(session) }
            isPresented = false
        }
    }
}

/// A pinned caps heading between the list's parts
private struct SectionHeading: View {
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            CapsLabel(title, color: Theme.muted)
            Rectangle().fill(Theme.line).frame(height: 1)
        }
        .padding(.horizontal, 16)
        .frame(height: 30)
        .background(Theme.panelBottom.opacity(0.96))
    }
}

private struct MeetingRow: View {
    let meeting: Meeting
    let current: Int?
    /// Replays a past session, follows a live one
    let open: (SessionRef) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(meeting.name).font(.f1(size: 14, weight: .bold)).foregroundStyle(Theme.text)
                Text(meeting.location).font(.f1(size: 11.5)).foregroundStyle(Theme.dim)
                Spacer()
                if let start = meeting.start {
                    Text(start.formatted(.dateTime.day().month(.abbreviated))).font(.timing(11, weight: .semibold)).foregroundStyle(Theme.dim)
                }
            }
            HStack(spacing: 6) {
                ForEach(meeting.sessions.sorted { ($0.start ?? .distantPast) < ($1.start ?? .distantPast) }) { s in
                    let phase = s.phase()
                    Button { open(s) } label: {
                        HStack(spacing: 5) {
                            if phase == .live { PulseDot(color: s.key == current ? .white : Theme.red, size: 5).frame(width: 8, height: 8) }
                            Text(short(s.name))
                                .font(.f1(size: 11.5, weight: s.isRace ? .bold : .semibold))
                        }
                    }
                    .buttonStyle(SessionChipStyle(current: s.key == current, live: phase == .live))
                    .disabled(phase == .upcoming)
                    .help(help(s, phase))
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .hoverHighlight()
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1).padding(.horizontal, 16) }
    }

    private func help(_ s: SessionRef, _ phase: SessionPhase) -> String {
        switch phase {
        case .live: "Follow \(s.name) live"
        case .past: "Replay \(s.name)"
        case .upcoming: s.start.map { "\(s.name) starts \($0.formatted(date: .abbreviated, time: .shortened))" } ?? s.name
        }
    }

    private func short(_ name: String) -> String {
        switch name {
        case "Practice 1": "FP1"
        case "Practice 2": "FP2"
        case "Practice 3": "FP3"
        case "Sprint Qualifying", "Sprint Shootout": "Sprint Quali"
        default: name
        }
    }
}

/// A session to replay: the one playing in red, a live one outlined in red, upcoming ones faint
private struct SessionChipStyle: ButtonStyle {
    var current = false
    var live = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        Hoverable(configuration, pressed: 0.95) { hover in
            let fill: AnyShapeStyle = current ? AnyShapeStyle(Theme.red.opacity(hover ? 1 : 0.9).gradient)
                : live ? AnyShapeStyle(Theme.red.opacity(hover ? 0.26 : 0.16))
                : !enabled ? AnyShapeStyle(Color.clear)
                : configuration.isPressed ? AnyShapeStyle(Color(hex: "34343a"))
                : AnyShapeStyle(hover ? Color(hex: "2a2a2f") : Theme.secondary)
            configuration.label
                .foregroundStyle(current ? .white : !enabled ? Theme.faint : live ? Color(hex: "fca5a5") : hover ? Theme.text : Color(hex: "d4d4d8"))
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(live && !current ? Theme.red.opacity(0.55) : !enabled ? Theme.line : Color.white.opacity(hover ? 0.12 : 0.06), lineWidth: 1)
                )
        }
    }
}

/// F1 TV sign-in. The password goes only to F1 and isn't kept; the token goes in the Keychain.
private struct SignInSection: View {
    let account: F1Account
    var onChange: () -> Void = {}
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?
    @FocusState private var focus: Field?

    private enum Field { case email, password }

    var body: some View {
        Group {
            if account.isSignedIn {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(Theme.green.gradient)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Signed in to F1 TV").font(.f1(size: 12.5, weight: .bold)).foregroundStyle(Theme.text)
                        Text([account.email, account.expires.map { "until \($0.formatted(date: .abbreviated, time: .omitted))" }].compactMap { $0 }.joined(separator: " · "))
                            .font(.f1(size: 11)).foregroundStyle(Theme.muted)
                    }
                    Spacer()
                    Button("Sign out") {
                        account.signOut()
                        onChange()
                    }
                    .buttonStyle(PillButtonStyle())
                }
                .transition(.opacity)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    if let problem = account.problem {
                        Text(problem).font(.f1(size: 11.5, weight: .semibold)).foregroundStyle(Theme.amber)
                    }
                    Text("Replays work without signing in, from OpenF1. Sign in to F1 TV for cars and telemetry live, and F1's fuller archive for replays. Your password goes only to F1.")
                        .font(.f1(size: 11.5)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        TextField("Email", text: $email)
                            .textContentType(.username)
                            .focused($focus, equals: .email)
                            .modifier(FieldChrome(focused: focus == .email))
                        SecureField("Password", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password)
                            .onSubmit(signIn)
                            .modifier(FieldChrome(focused: focus == .password))
                        Button(action: signIn) {
                            ZStack {
                                Text("Sign in").opacity(busy ? 0 : 1)
                                if busy { ProgressView().controlSize(.mini) }
                            }
                            .frame(minWidth: 52)
                        }
                        .buttonStyle(PillButtonStyle(prominent: true))
                        .disabled(busy || email.isEmpty || password.isEmpty)
                        .opacity(busy || email.isEmpty || password.isEmpty ? 0.5 : 1)
                        .animation(Theme.fade, value: email.isEmpty || password.isEmpty)
                    }
                    if let error {
                        Text(error).font(.f1(size: 11.5)).foregroundStyle(Color(hex: "f87171"))
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }
                .animation(Theme.snappy, value: error)
                .transition(.opacity)
            }
        }
        .padding(12)
        .background(Color.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
        .animation(Theme.snappy, value: account.isSignedIn)
    }

    private func signIn() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        busy = true
        error = nil
        Task {
            do {
                try await account.signIn(email: email, password: password)
                password = ""
                onChange()
            } catch {
                self.error = error.localizedDescription
            }
            busy = false
        }
    }
}

/// A dark text field with a hairline edge that turns red while you type in it
private struct FieldChrome: ViewModifier {
    let focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(.f1(size: 12.5))
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(focused ? Theme.red.opacity(0.7) : Theme.border, lineWidth: 1)
            )
            .animation(Theme.fade, value: focused)
    }
}
