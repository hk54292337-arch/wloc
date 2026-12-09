// wloc — 卡密授权接入（新增文件）
// 基于 ios151/wloc-ios-source 修改，仍按 GNU Affero General Public License v3.0 (AGPL-3.0) 开源。
// 本文件及本次接入的其余新增/改动文件均遵循原仓库 LICENSE。
//
// 对接的授权服务端（已实测通过）：
//   https://api.gggggka.bond/license
//   POST /activate  {"code": "<卡密>", "device_id": "<设备号>"}
//       成功 {"ok": true, "plan": "日卡", "days": 1, "expires_at": ..., "token": "..."}
//       失败 {"ok": false, "error": "bad_request", "message": "缺少卡密或设备标识"}
//   POST /verify    {"token": "<token>", "device_id": "<设备号>"}
//       成功 {"ok": true, "plan": "日卡", "days_left": 0, ...}
//       失败 {"ok": false, "error": "invalid_token" | "device_mismatch",
//             "message": "凭证无效，请重新激活" | "凭证与当前设备不匹配"}
// 注意：代码里不写任何真实卡密和 token，只留占位；token 是凭证，存 Keychain，不存 UserDefaults。

import Foundation
import Security
import UIKit

/// 授权服务端返回的通用结构（/activate 与 /verify 共用，字段按需取）。
struct LicenseResponse: Decodable {
    var ok: Bool
    var plan: String?
    var days: Int?
    var daysLeft: Int?
    var expiresAt: Int?
    var expiresAtISO: String?
    var token: String?
    var message: String?
    var error: String?

    private enum CodingKeys: String, CodingKey {
        case ok, plan, days, token, message, error
        case daysLeft = "days_left"
        case expiresAt = "expires_at"
        case expiresAtISO = "expires_at_iso"
    }
}

enum LicenseError: LocalizedError {
    case noToken
    case serverMessage(String)
    case invalidResponse
    case network(Error)

    var errorDescription: String? {
        switch self {
        case .noToken:
            return "尚未激活，请输入卡密"
        case .serverMessage(let message):
            return message
        case .invalidResponse:
            return "服务端返回异常，请稍后重试"
        case .network(let error):
            return "网络异常：\(error.localizedDescription)"
        }
    }
}

/// 卡密授权管理器：启动校验 + 激活 + token 的 Keychain 存取。
/// 设备号用 UIDevice.current.identifierForVendor 生成后持久化到 UserDefaults，
/// 同一台设备上卸载重装会变（identifierForVendor 的系统行为），换设备必然变，
/// 与服务端“凭证与当前设备不匹配”（device_mismatch）的逻辑对应。
@MainActor
final class LicenseManager: ObservableObject {
    static let shared = LicenseManager()

    /// 服务端地址：改这里即可换授权服务器。
    private static let baseURL = URL(string: "https://api.gggggka.bond/license")!

    // ⚠️ 购买卡密链接（用户已提供，内置）：点“购卡点我”跳转到这里。
    // 如需换商城，改这一行即可；界面上不显示这条地址。
    static let PURCHASE_URL = URL(string: "https://gggggka.bond")!

    private static let deviceIDKey = "wloc.license.device_id"
    private static let keychainService = "com.yu9191.wloc.license"
    private static let keychainAccount = "license-token"

    @Published private(set) var isChecking = true
    @Published private(set) var isLicensed = false
    @Published private(set) var plan: String?
    @Published private(set) var daysLeft: Int?
    @Published private(set) var expiresAt: Date?

    private let session: URLSession = .shared

    // MARK: - 到期与剩余时长

    /// 到期时间文字，例如“2026-12-10 14:32”。未激活时为“—”。
    var expiresAtText: String {
        guard let expiresAt else { return "—" }
        return expiresAt.formatted(date: .numeric, time: .shortened)
    }

    /// 精确剩余时长：不足一天显示小时+分钟，不足一小时只显示分钟，
    /// 一天以上显示天+小时。已过期或未激活时为空。
    var remainingText: String {
        guard let expiresAt else { return "" }
        let seconds = expiresAt.timeIntervalSinceNow
        guard seconds > 0 else { return "已过期" }
        let totalMinutes = Int(seconds / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return hours > 0 ? "剩余 \(days) 天 \(hours) 小时" : "剩余 \(days) 天"
        }
        if hours > 0 {
            return "剩余 \(hours) 小时 \(minutes) 分钟"
        }
        return "剩余 \(minutes) 分钟"
    }

    /// 剩余不足 48 小时即提醒续费。
    var isExpiringSoon: Bool {
        guard let expiresAt else { return false }
        let seconds = expiresAt.timeIntervalSinceNow
        return seconds > 0 && seconds < 48 * 3600
    }

    private func expiryDate(from response: LicenseResponse) -> Date? {
        if let timestamp = response.expiresAt {
            return Date(timeIntervalSince1970: TimeInterval(timestamp))
        }
        if let iso = response.expiresAtISO, !iso.isEmpty {
            return ISO8601DateFormatter().date(from: iso)
        }
        return nil
    }

    private func applyLicense(plan: String?, daysLeft: Int?, expiresAt: Date?) {
        self.plan = plan
        self.daysLeft = daysLeft
        self.expiresAt = expiresAt
    }

    private func clearLicenseState() {
        plan = nil
        daysLeft = nil
        expiresAt = nil
    }

    // MARK: - 设备号

    /// 持久化的设备标识：第一次生成后一直用同一个，直到卸载 App。
    var deviceID: String {
        let defaults = UserDefaults.standard
        if let saved = defaults.string(forKey: Self.deviceIDKey), !saved.isEmpty {
            return saved
        }
        let fresh = UIDevice.current.identifierForVendor?.uuidString ?? UUID().uuidString
        defaults.set(fresh, forKey: Self.deviceIDKey)
        return fresh
    }

    // MARK: - Token（Keychain）

    private var storedToken: String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let token = String(data: data, encoding: .utf8),
              !token.isEmpty else {
            return nil
        }
        return token
    }

    private func saveToken(_ token: String) {
        guard let data = token.data(using: .utf8) else { return }
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        if SecItemCopyMatching(baseQuery as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        } else {
            var addQuery = baseQuery
            addQuery.merge(attributes) { _, new in new }
            SecItemAdd(addQuery as CFDictionary, nil)
        }
    }

    private func clearToken() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: Self.keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
    }

    // MARK: - 网络请求

    private func post(path: String, body: [String: String]) async throws -> LicenseResponse {
        var request = URLRequest(url: Self.baseURL.appendingPathComponent(path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = try JSONEncoder().encode(body)
        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch {
            throw LicenseError.network(error)
        }
        do {
            return try JSONDecoder().decode(LicenseResponse.self, from: data)
        } catch {
            throw LicenseError.invalidResponse
        }
    }

    // MARK: - 激活 / 校验

    /// 用卡密激活：成功后保存 token 并标记已授权，返回套餐名和天数。
    @discardableResult
    func activate(code: String) async throws -> (plan: String?, days: Int?) {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw LicenseError.serverMessage("请输入卡密")
        }
        let response = try await post(path: "activate", body: [
            "code": trimmed,
            "device_id": deviceID,
        ])
        guard response.ok, let token = response.token, !token.isEmpty else {
            throw LicenseError.serverMessage(response.message ?? "激活失败，请检查卡密")
        }
        saveToken(token)
        isLicensed = true
        applyLicense(
            plan: response.plan,
            daysLeft: response.days,
            expiresAt: expiryDate(from: response)
        )
        return (response.plan, response.days)
    }

    /// 启动时校验：有 token 就调 /verify，通过则进主界面，否则清掉 token、弹激活页。
    @discardableResult
    func verifyOnLaunch() async -> Bool {
        isChecking = true
        defer { isChecking = false }
        guard let token = storedToken else {
            isLicensed = false
            clearLicenseState()
            return false
        }
        do {
            let response = try await post(path: "verify", body: [
                "token": token,
                "device_id": deviceID,
            ])
            guard response.ok else {
                // token 无效或换了设备：清掉旧凭证，重新激活。
                clearToken()
                isLicensed = false
                clearLicenseState()
                return false
            }
            isLicensed = true
            applyLicense(
                plan: response.plan,
                daysLeft: response.daysLeft,
                expiresAt: expiryDate(from: response)
            )
            return true
        } catch {
            // 网络异常时不直接踢出：保留上次授权状态，让用户先用，放到后台再重试。
            // 严格模式可改为失败即未授权，这里按“断网不影响已激活用户”处理。
            if storedToken != nil {
                isLicensed = true
            }
            return isLicensed
        }
    }

    /// 退出登录 / 换卡密：清掉本地 token，下次启动重新激活。
    func signOut() {
        clearToken()
        isLicensed = false
        clearLicenseState()
    }
}
