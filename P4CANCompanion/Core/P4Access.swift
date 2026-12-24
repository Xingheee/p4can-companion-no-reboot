import Foundation
import Security

/// baicyber v3.29.3-lockfix1 起的「连接密码」。
///
/// 设了密码后，除 `/api/access/*` 之外的接口都回 `401 {"error":"auth-required"}`。
/// - `GET  /api/access/status` → `{configured, board, authorized}`
/// - `POST /api/access/login`  body `password=…` → `{token}` + `Set-Cookie: p4_session=…; Max-Age=43200`
/// - `POST /api/access/resume` body `token=…`    → 用上次的 token 续会话，不用再输密码
/// - `POST /api/access/change` body `current=…&password=…`（password 为空 = 清空密码，只能在板子热点上操作）
///
/// 会话 cookie 由 URLSession 的 cookie 存储自动带上；token 和密码只存钥匙串，按板子 ID 区分。
enum P4AccessStore {
    private static let service = "com.p4can.access"

    static func password(board: String) -> String? { read(account: "pw:" + board) }
    static func token(board: String) -> String? { read(account: "tk:" + board) }

    static func save(password: String?, token: String?, board: String) {
        if let password { write(password, account: "pw:" + board) }
        if let token { write(token, account: "tk:" + board) }
    }

    static func clear(board: String) {
        delete(account: "pw:" + board)
        delete(account: "tk:" + board)
    }

    private static func write(_ value: String, account: String) {
        guard let data = value.data(using: .utf8) else { return }
        delete(account: account)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    private static func read(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

/// 一次 access 状态读数。
struct P4AccessStatus: Equatable, Sendable {
    let configured: Bool
    let authorized: Bool
    let board: String

    var needsLogin: Bool { configured && !authorized }
}

extension P4APIError {
    /// 固件设了连接密码、当前会话未授权。
    var isAuthRequired: Bool { status == 401 && deviceError == "auth-required" }
}
