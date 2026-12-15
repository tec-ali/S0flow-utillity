import ActivityKit
import Foundation

/// Live Activity für den Cop-Mode-Reset. Ab wenigen Sekunden vor dem Reset sichtbar (iPhone, Sperrbildschirm,
/// Dynamic Island, bei iOS 18 auch Apple Watch). Bei 3, 2, 1 und 0 s wird ein Alert gesendet (Vibration).
final class ResetActivityManager {
    private var activity: Activity<ResetAttributes>?
    private var lastAlertSecond: Int?
    static let showFromSeconds = 10

    var isRunning: Bool { activity != nil }

    func update(remaining: Int, limit: Int, scooter: String, de: Bool) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let resetAt = Date().addingTimeInterval(TimeInterval(remaining))
        let state = ResetAttributes.ContentState(resetAt: resetAt, limit: limit, done: false, de: de)
        if activity == nil {
            let content = ActivityContent(state: state, staleDate: resetAt.addingTimeInterval(30))
            activity = try? Activity.request(attributes: ResetAttributes(scooterName: scooter), content: content, pushType: nil)
            lastAlertSecond = nil
        }
        guard let a = activity else { return }
        let alert = (1...3).contains(remaining) && lastAlertSecond != remaining
        guard alert else { return }
        lastAlertSecond = remaining
        let title = de ? "Reset in \(remaining) s" : "Reset in \(remaining) s"
        let body = de ? "Limit wird auf \(limit) km/h gesetzt" : "Limit goes to \(limit) km/h"
        let cfg = AlertConfiguration(title: LocalizedStringResource(stringLiteral: title),
                                     body: LocalizedStringResource(stringLiteral: body),
                                     sound: .default)
        let content = ActivityContent(state: state, staleDate: resetAt.addingTimeInterval(30))
        Task { await a.update(content, alertConfiguration: cfg) }
    }

    /// Reset ist passiert: letzter Alert (0 s), dann ausblenden.
    func finish(limit: Int, scooter: String, de: Bool) {
        guard let a = activity else { return }
        let state = ResetAttributes.ContentState(resetAt: Date(), limit: limit, done: true, de: de)
        let cfg = AlertConfiguration(title: LocalizedStringResource(stringLiteral: de ? "Limit zurückgesetzt" : "Limit reset"),
                                     body: LocalizedStringResource(stringLiteral: "\(limit) km/h"),
                                     sound: .default)
        let content = ActivityContent(state: state, staleDate: nil)
        activity = nil
        lastAlertSecond = nil
        Task {
            await a.update(content, alertConfiguration: cfg)
            await a.end(content, dismissalPolicy: .after(Date().addingTimeInterval(5)))
        }
    }

    /// Abbrechen (z. B. wieder in Bewegung).
    func cancel() {
        guard let a = activity else { return }
        activity = nil
        lastAlertSecond = nil
        Task { await a.end(nil, dismissalPolicy: .immediate) }
    }
}
