import Foundation

public enum AppPreferences {
    private static let lastActiveCounterKey = "lastActiveCounterID"
    private static let pendingDeepLinkCounterKey = "pendingDeepLinkCounterID"
    private static let hapticsEnabledKey = "hapticsEnabled"
    private static let locallyCreatedCounterIDsKey = "locallyCreatedCounterIDs"

    private static var defaults: UserDefaults {
        AppGroup.defaults ?? .standard
    }

    public static var lastActiveCounterID: UUID? {
        get {
            guard let raw = defaults.string(forKey: lastActiveCounterKey) else { return nil }
            return UUID(uuidString: raw)
        }
        set {
            defaults.set(newValue?.uuidString, forKey: lastActiveCounterKey)
        }
    }

    public static var pendingDeepLinkCounterID: UUID? {
        get {
            guard let raw = defaults.string(forKey: pendingDeepLinkCounterKey) else { return nil }
            return UUID(uuidString: raw)
        }
        set {
            defaults.set(newValue?.uuidString, forKey: pendingDeepLinkCounterKey)
        }
    }

    /// Device-local registry of counter IDs created by this install (UserDefaults, never synced).
    /// Pruning only ever deletes IDs in this registry, so counters synced in from
    /// another device (never registered here) are never removed.
    public static var locallyCreatedCounterIDs: Set<UUID> {
        get {
            guard let raw = defaults.stringArray(forKey: locallyCreatedCounterIDsKey) else { return [] }
            return Set(raw.compactMap(UUID.init(uuidString:)))
        }
        set {
            defaults.set(newValue.map(\.uuidString), forKey: locallyCreatedCounterIDsKey)
        }
    }

    public static func registerLocallyCreatedCounter(_ id: UUID) {
        locallyCreatedCounterIDs.insert(id)
    }

    public static var hapticsEnabled: Bool {
        get {
            if defaults.object(forKey: hapticsEnabledKey) == nil {
                return true
            }
            return defaults.bool(forKey: hapticsEnabledKey)
        }
        set {
            defaults.set(newValue, forKey: hapticsEnabledKey)
        }
    }
}
