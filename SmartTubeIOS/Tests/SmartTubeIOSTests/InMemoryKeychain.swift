import Foundation

@testable import SmartTubeIOSCore

/// In-memory keychain fake at the `KeychainStore` seam. The hostless simulator test
/// runner has no keychain entitlement, so tests never touch `SystemKeychain`.
final class InMemoryKeychain: KeychainStore, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String]

    init(_ items: [String: String] = [:]) { self.items = items }

    func string(forKey key: String) -> String? { lock.withLock { items[key] } }
    func set(_ value: String?, forKey key: String) { lock.withLock { items[key] = value } }
}
