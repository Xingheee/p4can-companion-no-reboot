import Foundation

/// Value types for the **P4can-No-Reboot** firmware family (baicyber).
///
/// The firmware owns the truth. This file deliberately only projects the fields
/// that the UI needs and never invents missing readings: an absent field becomes
/// `nil`, not `false` or zero.
///
/// Source of truth: `feifan_eap_norestart.h` → `feifanEapNrConfigJson()` and
/// the top-level `/api/feifan/status` object. Newer firmware can add fields;
/// decoding stays additive and forward-compatible.
struct NoRebootTelemetry: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// `/api/feifan/status` was not seen or contains no `eapNr` object.
        case unavailable
        case off
        case blocked
        case waitingForFirstFrame
        case replaying
        case ready
        case fault
    }

    let present: Bool
    let enabled: Bool
    let prereq: Bool
    let banned: Bool
    let restore: Bool
    let cacheValid: Bool
    let cacheHex: String
    let cacheLength: Int
    let stockRx: Int
    let stockMs: Int
    let replayOk: Int
    let replayFail: Int
    let replayBusy: Int
    let replaySkip: Int
    let burst: Int
    let lastReplayMs: Int
    let lastErrorName: String
    let windowActive: Bool?
    let armReason: String?
    let endReason: String?
    let wakeRearms: Int?
    let echoOk: Int?
    let echoMissStreak: Int?
    let wakeCount: Int?
    let uptimeSeconds: Int?

    /// No data: used before the first successful `/api/feifan/status` read.
    static let empty = NoRebootTelemetry(root: P4JSON.null)

    init(root: [String: P4JSON]?) {
        guard let root, let e = root["eapNr"]?.objectValue else {
            present = false
            enabled = false
            prereq = false
            banned = false
            restore = false
            cacheValid = false
            cacheHex = ""
            cacheLength = 0
            stockRx = 0
            stockMs = 0
            replayOk = 0
            replayFail = 0
            replayBusy = 0
            replaySkip = 0
            burst = 0
            lastReplayMs = 0
            lastErrorName = ""
            windowActive = nil
            armReason = nil
            endReason = nil
            wakeRearms = nil
            echoOk = nil
            echoMissStreak = nil
            wakeCount = nil
            uptimeSeconds = nil
            return
        }

        present = true
        enabled = e["enabled"]?.boolValue ?? false
        prereq = e["prereq"]?.boolValue ?? false
        banned = e["banned"]?.boolValue ?? false
        restore = e["restore"]?.boolValue ?? false
        cacheValid = e["cacheValid"]?.boolValue ?? false
        cacheHex = e["cacheHex"]?.stringValue ?? ""
        cacheLength = Self.integer(e["cacheLen"])
        stockRx = Self.integer(e["stockRx"])
        stockMs = Self.integer(e["stockMs"])
        replayOk = Self.integer(e["replayOk"])
        replayFail = Self.integer(e["replayFail"])
        replayBusy = Self.integer(e["replayBusy"])
        replaySkip = Self.integer(e["replaySkip"])
        burst = Self.integer(e["burst"])
        lastReplayMs = Self.integer(e["lastMs"])
        lastErrorName = e["lastErrName"]?.stringValue ?? ""
        windowActive = e["windowActive"]?.boolValue
        armReason = e["armReason"]?.stringValue
        endReason = e["endReason"]?.stringValue
        wakeRearms = Self.optionalInteger(e["wakeRearms"])
        echoOk = Self.optionalInteger(e["echoOk"])
        echoMissStreak = Self.optionalInteger(e["echoMissStreak"])
        wakeCount = Self.optionalInteger(e["wakeCount"])
        uptimeSeconds = Self.optionalInteger(root["uptimeSec"])
    }

    init(root: P4JSON?) {
        self.init(root: root?.objectValue)
    }

    /// A human-readable state that only depends on values the firmware reported.
    ///
    /// `windowActive` only exists on newer firmware (eapnr3+); older builds
    /// therefore fall through to `ready` instead of pretending a window is live.
    var phase: Phase {
        guard present else { return .unavailable }
        guard enabled else { return .off }
        guard prereq else { return .blocked }
        guard cacheValid else { return .waitingForFirstFrame }
        if windowActive == true { return .replaying }
        if lastErrorName == "send-failed", replayFail > 0 { return .fault }
        return .ready
    }

    /// True when the firmware log endpoint should be offered. The UI only
    /// reaches this state after the caller has confirmed the endpoint exists.
    var hasReplayAttempts: Bool { replayOk + replayFail + replayBusy > 0 }

    /// Format the cached 0x331 frame as spaced, upper-case bytes. Invalid or
    /// short values still display safely because they are known device data.
    var formattedCacheHex: String {
        guard cacheValid, !cacheHex.isEmpty else { return "—" }
        let pairs = stride(from: 0, to: cacheHex.count, by: 2).map { offset -> String in
            let start = cacheHex.index(cacheHex.startIndex, offsetBy: offset)
            let end = cacheHex.index(start, offsetBy: min(2, cacheHex.count - offset))
            return String(cacheHex[start..<end]).uppercased()
        }
        return pairs.joined(separator: " ")
    }

    /// Seconds since the last replay, derived from the same status payload.
    /// Returns nil rather than a made-up negative age.
    var lastReplayAgeSeconds: Int? {
        guard lastReplayMs > 0, let uptimeSeconds else { return nil }
        let nowMs = uptimeSeconds * 1000
        guard nowMs >= lastReplayMs else { return nil }
        return (nowMs - lastReplayMs) / 1000
    }

    private static func integer(_ value: P4JSON?) -> Int {
        Int(value?.intValue ?? 0)
    }

    private static func optionalInteger(_ value: P4JSON?) -> Int? {
        value?.intValue.map { Int($0) }
    }
}
