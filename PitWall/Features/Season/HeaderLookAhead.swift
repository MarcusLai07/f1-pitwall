import SwiftUI

// The header between sessions: with nothing on the board (or live mode waiting for a session) it
// looks ahead to the next session on the calendar, with a countdown. Plus the Calendar and
// Championship buttons. A port of the look-ahead in src/ui/TopBar.tsx.

/// "NEXT" (or "NOW", when the schedule says it's on but F1's feed hasn't started it) and the
/// next session's meeting and name
struct NextSessionTitle: View {
    let next: SeasonSchedule.NextUp
    /// "Abu Dhabi GP", for a narrow window
    var short = false

    var body: some View {
        HStack(spacing: 9) {
            Text(next.live ? "NOW" : "NEXT")
                .font(.f1(size: 10, weight: .black))
                .tracking(0.6)
                .fixedSize()
                .foregroundStyle(next.live ? .white : SeasonStyle.sky300)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(next.live ? Theme.red : SeasonStyle.sky500.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
                .help(next.live ? "On now by the schedule; F1's feed hasn't started it yet" : "The next session on the calendar")
            VStack(alignment: .leading, spacing: 0) {
                Text(short ? TopBar.shortMeeting(next.meeting.name) : next.meeting.name).font(.f1(size: 14, weight: .bold)).lineLimit(1)
                Text(next.session.name).font(.f1(size: 11, weight: .semibold)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
    }
}

/// The real now, at the next session's circuit and in your time zone, and the countdown to it.
/// Ticks once a second.
struct NextSessionClock: View {
    let next: SeasonSchedule.NextUp
    var schedule = SeasonSchedule.shared

    private static let zone: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "zzz"
        return f
    }()

    var body: some View {
        let offset = Format.gmtOffset(next.session.gmtOffset)
        let short = SeasonSchedule.shortName(next.session.name)
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let now = schedule.now()
            let ms = now.timeIntervalSince1970 * 1000
            let countdown = Group {
                if next.live {
                    LookAheadField(label: short, value: "On now", accent: Theme.red)
                } else if let start = next.session.start {
                    LookAheadField(label: "\(short) in", value: Self.countdown(start.timeIntervalSince(now)), accent: SeasonStyle.amber300)
                        .help("\(next.meeting.name) · \(next.session.name), \(start.formatted(date: .abbreviated, time: .shortened))")
                }
            }
            let track = Format.trackClock(ms, offset: offset)
            let yours = Format.localClock(ms)
            // Narrower, the time zones go, then the track's clock, then yours (HeaderStrip decides when)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) {
                    LookAheadField(label: "Track time", zone: next.session.gmtOffset == nil ? nil : Self.utcLabel(offset), value: track)
                    LookAheadField(label: "Your time", zone: Self.zone.string(from: now), value: yours, accent: SeasonStyle.sky200)
                    countdown
                }
                HStack(spacing: 16) {
                    LookAheadField(label: "Track time", value: track)
                    LookAheadField(label: "Your time", value: yours, accent: SeasonStyle.sky200)
                    countdown
                }
                HStack(spacing: 16) {
                    LookAheadField(label: "Your time", value: yours, accent: SeasonStyle.sky200)
                    countdown
                }
                countdown
            }
        }
    }

    /// 28_351 s → "7:52:31"; past a day, "2d 07:52:31"
    static func countdown(_ seconds: TimeInterval) -> String {
        let s = max(0, Int(seconds))
        let d = s / 86_400, h = (s % 86_400) / 3600, m = (s % 3600) / 60, sec = s % 60
        return d > 0 ? String(format: "%dd %02d:%02d:%02d", d, h, m, sec) : String(format: "%d:%02d:%02d", h, m, sec)
    }

    /// 14_400 s → "UTC+4", -34_200 → "UTC−9:30"
    static func utcLabel(_ seconds: Double) -> String {
        let h = seconds / 3600
        if h == 0 { return "UTC" }
        let a = abs(h)
        let text = a == a.rounded(.down) ? String(Int(a)) : String(format: "%d:%02d", Int(a), Int(((a - a.rounded(.down)) * 60).rounded()))
        return "UTC\(h < 0 ? "−" : "+")\(text)"
    }
}

/// A header field like the session clock's (TopBar's HeaderField)
private struct LookAheadField: View {
    let label: String
    var zone: String?
    let value: String
    var accent: Color = Theme.text

    var body: some View {
        HeaderField(label: label, zone: zone, value: value, accent: accent)
    }
}

/// The Calendar and Championship buttons, each opening its panel in a popover
struct SeasonButtons: View {
    let store: PitwallStore
    @State private var calendar = false
    @State private var championship = false

    var body: some View {
        HStack(spacing: 6) {
            Button { calendar.toggle() } label: {
                Image(systemName: "calendar")
            }
            .buttonStyle(IconButtonStyle(active: calendar))
            .help("Calendar: the season at a glance")
            .popover(isPresented: $calendar, arrowEdge: .bottom) {
                CalendarPanel(account: store.account)
            }

            Button { championship.toggle() } label: {
                Image(systemName: "trophy")
            }
            .buttonStyle(IconButtonStyle(active: championship))
            .help("Championship: standings, the title race, teams and drivers")
            .popover(isPresented: $championship, arrowEdge: .bottom) {
                ChampionshipPanel(account: store.account)
            }
        }
    }
}
