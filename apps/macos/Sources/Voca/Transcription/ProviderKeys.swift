// Ключи внешних провайдеров нужны только онлайн-режиму.
#if !OFFLINE_ONLY

import Foundation
import Security
import os

private let keychainLogger = Logger(subsystem: "com.semyonsurkov.voca", category: "ProviderKeys")

enum ProviderKeys {
    static let serviceName = "com.semyonsurkov.voca"

    enum Provider: String, CaseIterable {
        case groq
        case openai
        case openrouter

        var displayName: String {
            switch self {
            case .groq: return "Groq"
            case .openai: return "OpenAI"
            case .openrouter: return "OpenRouter"
            }
        }

        var keychainAccount: String { "api_key_\(rawValue)" }

        var defaultModel: String {
            switch self {
            case .groq: return "whisper-large-v3-turbo"
            case .openai: return "whisper-1"
            case .openrouter: return ""
            }
        }
    }

    // MARK: - Read / Write (login keychain — no extra entitlements needed)

    static func get(_ provider: Provider) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    @discardableResult
    static func set(_ key: String, for provider: Provider) -> Bool {
        guard let data = key.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.keychainAccount
        ]
        let attrs: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, attrs as CFDictionary)

        if status == errSecItemNotFound {
            var newItem = query
            newItem[kSecValueData as String] = data
            let addStatus = SecItemAdd(newItem as CFDictionary, nil)
            if addStatus != errSecSuccess {
                keychainLogger.error("Keychain add failed for \(provider.rawValue): \(addStatus)")
                return false
            }
        } else if status != errSecSuccess {
            keychainLogger.error("Keychain update failed for \(provider.rawValue): \(status)")
            return false
        }
        return true
    }

    static func delete(_ provider: Provider) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: provider.keychainAccount
        ]
        SecItemDelete(query as CFDictionary)
    }
}

#endif
