import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

func decode(_ object: [String: Any]) -> P4JSON {
    let data = try! JSONSerialization.data(withJSONObject: object)
    return try! JSONDecoder().decode(P4JSON.self, from: data)
}

let empty = NoRebootTelemetry.empty
expect(!empty.present, "empty payload has no eapNr")
expect(empty.phase == .unavailable, "no payload is unavailable")
expect(empty.formattedCacheHex == "—", "no cache renders as dash")

func telemetry(_ overrides: [String: Any]) -> NoRebootTelemetry {
    var eap: [String: Any] = [
        "enabled": true,
        "prereq": true,
        "banned": true,
        "restore": true,
        "cacheValid": true,
        "cacheLen": 8,
        "cacheHex": "001122AABBCCDDEE",
        "stockRx": 14,
        "stockMs": 500,
        "replayOk": 37,
        "replayFail": 0,
        "replayBusy": 3,
        "replaySkip": 1,
        "burst": 60,
        "lastMs": 95000,
    ]
    for (key, value) in overrides { eap[key] = value }
    return NoRebootTelemetry(root: decode(["ok": true, "uptimeSec": 100, "eapNr": eap]))
}

let ready = telemetry([:])
expect(ready.present, "eapNr parsed")
expect(ready.phase == .ready, "fully configured payload is ready")
expect(ready.cacheLength == 8, "cache length parsed")
expect(ready.formattedCacheHex == "00 11 22 AA BB CC DD EE", "cache hex grouped in bytes")
expect(ready.lastReplayAgeSeconds == 5, "age derived from uptime and last replay")
expect(ready.stockRx == 14 && ready.replayOk == 37 && ready.replayBusy == 3, "counters parsed")

expect(telemetry(["enabled": false]).phase == .off, "disabled is off")
expect(telemetry(["prereq": false]).phase == .blocked, "missing prerequisite is blocked")
expect(telemetry(["cacheValid": false]).phase == .waitingForFirstFrame, "no cached frame waits")
expect(telemetry(["windowActive": true]).phase == .replaying, "reported active window is replaying")
expect(telemetry(["lastErrName": "send-failed", "replayFail": 2]).phase == .fault, "send-failed with failure count is fault")
expect(telemetry(["lastErrName": "TX-busy", "replayBusy": 3]).phase == .ready, "TX busy is a yield, not a failure")

let optional = telemetry([
    "windowActive": false,
    "armReason": "boot",
    "endReason": "stock",
    "wakeRearms": 4,
    "echoOk": 12,
    "echoMissStreak": 2,
    "wakeCount": 3,
])
expect(optional.windowActive == false, "optional window state parsed")
expect(optional.wakeRearms == 4 && optional.echoOk == 12 && optional.echoMissStreak == 2, "optional diagnostics parsed")
expect(optional.endReason == "stock" && optional.armReason == "boot", "optional reasons parsed")
expect(optional.wakeCount == 3, "wake count parsed")

let malformed = NoRebootTelemetry(root: decode(["ok": true, "uptimeSec": 2, "eapNr": ["enabled": true]]))
expect(malformed.present && malformed.phase == .blocked, "missing booleans stay false, not invented")
expect(malformed.cacheHex.isEmpty && malformed.formattedCacheHex == "—", "missing cache stays empty")
expect(malformed.lastReplayAgeSeconds == nil, "zero last replay has no derived age")

print("NoRebootTelemetrySmoke: all assertions passed")
