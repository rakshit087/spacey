import Foundation
import Observation

/// Supporter licence. Spacey is fully usable without one; a $5 key only removes the gentle
/// "Support Spacey" nudge. Implemented against the Lemon Squeezy License API
/// (activate / validate / deactivate); the key lives in the Keychain.
public enum LicenseStatus: Equatable, Sendable {
    case unlicensed
    case checking
    /// `maskedKey` is safe to show, e.g. "••••-••••-3F9A".
    case licensed(maskedKey: String, email: String?)
}

@MainActor
@Observable
public final class LicenseStore {
    public private(set) var status: LicenseStatus = .unlicensed
    public var isSupporter: Bool { if case .licensed = status { return true } else { return false } }

    public init() {}

    /// Activates `key` on this Mac. Throws a user-presentable error.
    public func activate(key: String) async throws {
        // Implemented by the licensing thread.
    }

    /// Frees this Mac's activation and forgets the key.
    public func deactivate() async {}

    /// Re-validates a stored key at launch (offline-tolerant).
    public func refresh() async {}
}
