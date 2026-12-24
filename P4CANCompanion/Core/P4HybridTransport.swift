import Foundation

/// Which physical path carried the most recent successful device API call.
enum P4TransportKind: String, Sendable, Equatable {
    case none
    case wifi
    case bluetooth
}

/// Coordinates the Wi-Fi-first / Bluetooth-fallback policy.
///
/// The rule is deliberately simple and visible:
/// 1. Both connected → try Wi-Fi first, always.
/// 2. Wi-Fi fails at the transport level → fall back to the already-connected
///    BLE tunnel and mark Wi-Fi down for a short window, so the next poll does
///    not stall on the dead hotstpot again.
/// 3. While BLE carries requests, a cheap Wi-Fi probe runs at most every few
///    seconds. As soon as Wi-Fi answers again, the next API call prefers it.
/// 4. A real HTTP error (401/404/500…) never triggers BLE fallback: it proves
///    Wi-Fi is alive and the firmware answered; the error is the answer.
actor P4HybridState {
    private var wifiDownUntil: Date?
    private var lastProbeAt: Date = .distantPast
    private var lastTransport: P4TransportKind = .none
    private var lastWiFiFailure: Date?

    /// How long to skip the dead Wi-Fi path before trying it directly again.
    let wifiRetryWindow: TimeInterval = 12

    func preferBluetoothOnly(now: Date = Date()) -> Bool {
        guard let wifiDownUntil else { return false }
        return now < wifiDownUntil
    }

    func noteWiFiSuccess() {
        wifiDownUntil = nil
        lastTransport = .wifi
    }

    func noteBluetoothOnly(now: Date = Date()) {
        lastTransport = .bluetooth
    }

    /// Called after a BLE fallback that followed a Wi-Fi transport failure.
    func noteBluetoothFallback(now: Date = Date()) {
        wifiDownUntil = now.addingTimeInterval(wifiRetryWindow)
        lastWiFiFailure = now
        lastTransport = .bluetooth
    }

    /// Rate-limits the background Wi-Fi reachability probe.
    func claimWiFiProbe(now: Date = Date(), minInterval: TimeInterval = 4) -> Bool {
        if now.timeIntervalSince(lastProbeAt) < minInterval { return false }
        lastProbeAt = now
        return true
    }

    func activeTransport() -> P4TransportKind { lastTransport }

    func resetTransportHint() {
        lastTransport = .none
        wifiDownUntil = nil
    }
}
