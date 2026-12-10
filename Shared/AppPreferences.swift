import Foundation

public enum AppPreferences {
    private static let lastActiveCounterKey = "lastActiveCounterID"
    private static let pendingDeepLinkCounterKey = "pendingDeepLinkCounterID"
    private static let hapticsEnabledKey = "hapticsEnabled"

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
