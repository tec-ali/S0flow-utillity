import ActivityKit
import Foundation

/// Gemeinsam für App und Widget-Extension: Daten der Live Activity "Limit wird gleich zurückgesetzt".
struct ResetAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Zeitpunkt, an dem das Limit zurückgesetzt wird.
        var resetAt: Date
        /// Limit nach dem Reset in km/h.
        var limit: Int
        /// true = Reset ist passiert.
        var done: Bool
        var de: Bool
    }

    var scooterName: String
}
