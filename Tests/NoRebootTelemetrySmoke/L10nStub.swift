import Foundation

/// Tiny stand-in so the telemetry model can be tested on macOS without UIKit.
/// Production uses Core/L10n.swift; the model only needs the string helper.
enum L10n {
    static var isEnglish = false
    static func t(_ zh: String, _ en: String) -> String { isEnglish ? en : zh }
    static func chinese(_ text: String) -> String { text }
}
