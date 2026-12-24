import Foundation

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

expect(P4BLEProtocol.crc32Hex(Data("123456789".utf8)) == "CBF43926", "CRC32 kat")
expect(P4BLEProtocol.crc32Hex(Data("hello".utf8)) == "3610A686", "CRC32 hello")

expect(P4BLEProtocol.apiRequestFrames(method: "GET", path: "/api/state", body: "",
                                      apiId: 1, maxPacket: 64) == [Data("api 1 GET /api/state\n".utf8)],
       "GET frame")
expect(P4BLEProtocol.apiRequestFrames(method: "GET", path: "/api/state", body: "",
                                      apiId: 1, maxPacket: 20) == nil, "oversized header rejected")

let post = P4BLEProtocol.apiRequestFrames(method: "POST", path: "/api/feature?x=1", body: "a\nbc",
                                          apiId: 2, maxPacket: 32)!
expect(post.count == 2, "POST header + body frame")
expect(post[0] == Data("api 2 POST /api/feature?x=1 4\n".utf8), "POST header has body length")
expect(post[1] == Data("apib 2 a bc".utf8), "POST body frame replaces newline and lives in payload")
expect(post.allSatisfy { $0.count <= 32 }, "all frames fit")

let longBody = String(repeating: "x", count: 500)
let chunks = P4BLEProtocol.apiRequestFrames(method: "POST", path: "/api/x", body: longBody,
                                            apiId: 7, maxPacket: 40)!
expect(chunks.count > 2, "large body split into multiple frames")
expect(chunks.allSatisfy { $0.count <= 40 }, "every chunk fits")
let payload = chunks.dropFirst().map { String(decoding: $0.dropFirst("apib 7 ".utf8.count), as: UTF8.self) }.joined()
expect(payload == longBody, "chunks reassemble the body")
expect(P4BLEProtocol.apiRequestFrames(method: "PUT", path: "/api/x", body: "", apiId: 1, maxPacket: 64) == nil,
       "unsupported method")
expect(P4BLEProtocol.apiRequestFrames(method: "GET", path: "/api/a b", body: "", apiId: 1, maxPacket: 64) == nil,
       "space in path rejected")
expect(P4BLEProtocol.apiRequestFrames(method: "POST", path: "/api/x", body: String(repeating: "x", count: 8193),
                                      apiId: 1, maxPacket: 200) == nil, "oversized body rejected")

expect(P4BLEProtocol.trimLine(Data("  ok who\r\n".utf8)) == "ok who", "trim line")
let st = P4BLEProtocol.parseStatus("st fw=v3.29.3-v99 up=120s heap=184320 can=1")
expect(st?["fw"] == "v3.29.3-v99" && st?["up"] == "120s" && st?["can"] == "1", "status parse")
expect(P4BLEProtocol.parseStatus("ok who") == nil, "non-status line")

let header = P4BLEProtocol.parseAPIHeader("j 5 200 13", expectedID: 5)
expect(header?.code == 200 && header?.length == 13, "api header")
expect(P4BLEProtocol.parseAPIHeader("j 5 200 13", expectedID: 4) == nil, "wrong API id")
expect(P4BLEProtocol.parseAPIHeader("j 5 500 999999", expectedID: 5) == nil, "oversized API body")

expect(P4BLEProtocol.parseOTAProgress("p ota 120/2000")?.sent == 120, "ota progress")
expect(P4BLEProtocol.parseOTAProgress("p ota 120/2000")?.total == 2000, "ota total")
expect(P4BLEProtocol.parseOTAProgress("ok ota status active=1 500/2000 crc=DEADBEEF")?.sent == 500, "ota status progress")
expect(P4BLEProtocol.parseOTAProgress("ok ota done bytes=10 crc=0") == nil, "done is not a progress line")

expect(P4BLEProtocol.serviceUUIDString == "5043414e-0001-4e00-8000-00805f9b34fb", "service UUID")
expect(P4BLEProtocol.otaUUIDString == "5043414e-0004-4e00-8000-00805f9b34fb", "OTA UUID")
print("BLEProtocolSmoke: all assertions passed")
