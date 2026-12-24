import Foundation

/// Pure wire-format helpers for the P4-CAN BLE link. Kept separate from
/// CoreBluetooth so the framing can be regression-tested on any platform.
///
/// Source of truth: baicyber/P4can-Bluetooth README (HTTP-over-BLE tunnel) and
/// the firmware strings in v3.29.3-v99:
///   `ok who api=1 mtu=… fw=… proto=… name=P4-CAN chunk=… ota=…`
///   `j <id> <code> <len>` / raw body / `j <id> end`
enum P4BLEProtocol {
    static let serviceUUIDString = "5043414e-0001-4e00-8000-00805f9b34fb"
    static let commandUUIDString = "5043414e-0002-4e00-8000-00805f9b34fb"
    static let responseUUIDString = "5043414e-0003-4e00-8000-00805f9b34fb"
    static let otaUUIDString = "5043414e-0004-4e00-8000-00805f9b34fb"

    /// Build the exact BLE frames for one HTTP-over-BLE transaction.
    /// Returns nil when the request is malformed or a frame cannot fit in the
    /// current ATT payload (the caller turns this into an inline error).
    static func apiRequestFrames(method: String, path: String, body: String,
                                 apiId: Int, maxPacket: Int) -> [Data]? {
        guard method == "GET" || method == "POST" else { return nil }
        let bodyBytes = Array(body.utf8)
        guard bodyBytes.count <= 8192 else { return nil }
        let pathBytes = Array(path.utf8)
        guard !pathBytes.isEmpty, pathBytes.allSatisfy({ $0 >= 33 && $0 <= 126 }) else { return nil }

        var clean = bodyBytes
        for index in clean.indices where clean[index] == 10 || clean[index] == 13 {
            clean[index] = 32
        }
        var header = "api \(apiId) \(method) \(path)"
        if !clean.isEmpty { header += " \(clean.count)" }
        header += "\n"
        var frames: [Data] = [Data(header.utf8)]

        if !clean.isEmpty {
            let prefix = "apib \(apiId) "
            let chunk = min(160, maxPacket - prefix.utf8.count)
            guard chunk > 0 else { return nil }
            var offset = 0
            while offset < clean.count {
                let end = min(offset + chunk, clean.count)
                var frame = Data(prefix.utf8)
                frame.append(contentsOf: clean[offset..<end])
                frames.append(frame)
                offset = end
            }
        }
        guard frames.allSatisfy({ $0.count <= maxPacket }) else { return nil }
        return frames
    }

    /// Strip leading/trailing ASCII whitespace (firmware appends `\r\n`).
    static func trimLine(_ data: Data) -> String {
        var bytes = [UInt8](data)
        while let first = bytes.first, first <= 32 { bytes.removeFirst() }
        while let last = bytes.last, last <= 32 { bytes.removeLast() }
        return String(bytes: bytes, encoding: .utf8) ?? ""
    }

    /// Parse the single `st k=v k=v` status line returned by the firmware.
    static func parseStatus(_ line: String) -> [String: String]? {
        guard line.hasPrefix("st ") else { return nil }
        var status: [String: String] = [:]
        for token in line.split(separator: " ") {
            if let eq = token.firstIndex(of: "="), eq != token.startIndex {
                status[String(token[..<eq])] = String(token[token.index(after: eq)...])
            }
        }
        return status
    }

    /// Parse `j <id> <httpCode> <length>` (used only when no API code was seen).
    static func parseAPIHeader(_ line: String, expectedID: Int) -> (code: Int, length: Int)? {
        let parts = line.split(separator: " ").map(String.init)
        guard parts.count == 4, parts[0] == "j", Int(parts[1]) == expectedID,
              let code = Int(parts[2]), let length = Int(parts[3]),
              (0...262_144).contains(length) else { return nil }
        return (code, length)
    }

    /// Parse OTA progress from `p ota sent/total` or `ok ota status active=1 sent/total crc=…`.
    static func parseOTAProgress(_ line: String) -> (sent: Int, total: Int)? {
        let isProgress = line.hasPrefix("p ota ")
        let isStatus = line.hasPrefix("ok ota status ")
        guard isProgress || isStatus else { return nil }
        guard let fraction = line.split(separator: " ").first(where: { $0.contains("/") }) else { return nil }
        let nums = fraction.split(separator: "/")
        guard nums.count == 2, let sent = Int(nums[0]), let total = Int(nums[1]),
              sent >= 0, sent <= total else { return nil }
        return (sent, total)
    }

    static func crc32Hex(_ data: Data) -> String {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                crc = (crc & 1) == 1 ? (crc >> 1) ^ 0xedb8_8320 : crc >> 1
            }
        }
        return String(format: "%08X", crc ^ 0xffff_ffff)
    }
}
