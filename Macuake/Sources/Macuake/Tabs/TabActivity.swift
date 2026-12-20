import Foundation

/// Something that happened in a terminal pane that the user may want to know about.
enum TerminalActivity: Equatable {
    /// Shell integration reported the end of a command (OSC 133).
    case commandFinished(command: String, exitCode: Int?, duration: TimeInterval)
    /// The terminal rang the bell (BEL) — programs use it to ask for attention.
    case bell
    /// A program asked for a desktop notification (OSC 9 / OSC 777).
    case notification(title: String, body: String)
}

/// Marker shown on a tab with unseen activity.
enum TabActivity: Equatable {
    case succeeded
    case failed
    case attention

    /// Higher wins when several events pile up on an unseen tab.
    var priority: Int {
        switch self {
        case .succeeded: return 0
        case .failed: return 1
        case .attention: return 2
        }
    }
}

/// What to do about an activity event. Pure, so it can be unit tested.
struct ActivityDecision: Equatable {
    var badge: TabActivity?
    var notification: (title: String, body: String)?

    static func == (lhs: ActivityDecision, rhs: ActivityDecision) -> Bool {
        lhs.badge == rhs.badge
            && lhs.notification?.title == rhs.notification?.title
            && lhs.notification?.body == rhs.notification?.body
    }
}

enum ActivityPolicy {
    static let notifyKey = "notifyOnCommandFinish"
    static let thresholdKey = "notifyCommandThreshold"
    static let defaultThreshold: TimeInterval = 10

    /// - Parameters:
    ///   - onScreen: the tab is the active one and the panel is visible.
    ///   - notifyEnabled: the user wants system notifications for long commands.
    ///   - threshold: minimum command duration (seconds) worth a notification.
    static func decide(
        _ event: TerminalActivity,
        tabName: String,
        onScreen: Bool,
        notifyEnabled: Bool,
        threshold: TimeInterval
    ) -> ActivityDecision {
        guard !onScreen else { return ActivityDecision() }

        switch event {
        case let .commandFinished(command, exitCode, duration):
            let failed = (exitCode ?? 0) != 0
            var decision = ActivityDecision(badge: failed ? .failed : .succeeded)
            if notifyEnabled && duration >= threshold {
                let name = command.isEmpty ? "Command" : command
                let status: String
                if let exitCode, exitCode != 0 {
                    status = "Failed (exit \(exitCode))"
                } else {
                    status = "Finished"
                }
                decision.notification = (
                    title: failed ? "✗ \(name)" : "✓ \(name)",
                    body: "\(status) after \(formatDuration(duration)) · \(tabName)"
                )
            }
            return decision

        case .bell:
            return ActivityDecision(badge: .attention)

        case let .notification(title, body):
            return ActivityDecision(
                badge: .attention,
                notification: (title: title.isEmpty ? tabName : title, body: body)
            )
        }
    }

    /// "45s", "2m 05s", "1h 03m".
    static func formatDuration(_ seconds: TimeInterval) -> String {
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        if total < 3600 { return String(format: "%dm %02ds", total / 60, total % 60) }
        return String(format: "%dh %02dm", total / 3600, (total % 3600) / 60)
    }
}
