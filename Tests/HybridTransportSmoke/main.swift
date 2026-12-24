import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

let state = P4HybridState()
let t0 = Date(timeIntervalSince1970: 1_000_000)

func check() async {
    var value = await state.activeTransport()
    expect(value == .none, "starts with no transport")
    var flag = await state.preferBluetoothOnly(now: t0)
    expect(flag == false, "defaults to Wi-Fi-first")

    await state.noteWiFiSuccess()
    value = await state.activeTransport()
    expect(value == .wifi, "Wi-Fi marks active")
    flag = await state.preferBluetoothOnly(now: t0)
    expect(flag == false, "Wi-Fi healthy => no BLE-only")

    await state.noteBluetoothFallback(now: t0)
    value = await state.activeTransport()
    expect(value == .bluetooth, "fallback marks BLE active")
    flag = await state.preferBluetoothOnly(now: t0.addingTimeInterval(1))
    expect(flag, "fallback window uses BLE first")
    flag = await state.preferBluetoothOnly(now: t0.addingTimeInterval(13))
    expect(flag == false, "Wi-Fi is retried after the window")

    flag = await state.claimWiFiProbe(now: t0.addingTimeInterval(1))
    expect(flag == true, "first probe allowed")
    flag = await state.claimWiFiProbe(now: t0.addingTimeInterval(2))
    expect(flag == false, "probe is rate limited")
    flag = await state.claimWiFiProbe(now: t0.addingTimeInterval(5))
    expect(flag == true, "probe allowed after interval")

    await state.noteWiFiSuccess()
    value = await state.activeTransport()
    expect(value == .wifi, "recovered Wi-Fi takes priority again")
    flag = await state.preferBluetoothOnly(now: t0.addingTimeInterval(1))
    expect(flag == false, "recovered Wi-Fi clears down window")

    await state.noteBluetoothOnly(now: t0)
    value = await state.activeTransport()
    expect(value == .bluetooth, "BLE-only request is reflected for status UI")

    await state.resetTransportHint()
    value = await state.activeTransport()
    expect(value == .none, "device reset clears transport hint")
}

let semaphore = DispatchSemaphore(value: 0)
Task {
    await check()
    semaphore.signal()
}
semaphore.wait()
print("HybridTransportSmoke: all assertions passed")
