import Foundation
import os

public enum AppGroup {
    private static let expectedSuffix = "com.hmatt1.myrunningtotal"
    private static let infoPlistKey = "APP_GROUP_ID"
    private static let log = Logger(subsystem: "com.hmatt1.myrunningtotal", category: "AppGroup")

    public static let cloudKitContainerIdentifier = "iCloud.com.hmatt1.myrunningtotal"
    public static let identifier: String? = resolve()

    public static var containerURL: URL? {
        guard let identifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier)
    }

    public static var defaults: UserDefaults? {
        guard let identifier else { return nil }
        return UserDefaults(suiteName: identifier)
    }

    public static var storeURL: URL? {
        containerURL?.appendingPathComponent("MyRunningTotal.sqlite")
    }

    private static func resolve() -> String? {
        var candidates: [String] = []
        if let override = Bundle.main.object(forInfoDictionaryKey: infoPlistKey) as? String,
           !override.isEmpty {
            candidates.append(override)
        }
        candidates.append("group." + expectedSuffix)

        let provisioned = provisionedAppGroups()
        candidates.append(contentsOf: provisioned.filter { $0.hasSuffix(expectedSuffix) })
        candidates.append(contentsOf: provisioned)

        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: candidate) != nil {
                log.info("Resolved app group: \(candidate, privacy: .public)")
                return candidate
            }
        }
        log.error("No usable app group. Profile listed: \(provisioned, privacy: .public)")
        return nil
    }

    public static func provisionedAppGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let plist = embeddedPlist(in: data),
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else {
            return []
        }
        return groups
    }

    private static func embeddedPlist(in data: Data) -> [String: Any]? {
        let openTag = Data("<plist".utf8)
        let closeTag = Data("</plist>".utf8)
        guard let start = data.range(of: openTag)?.lowerBound,
              let end = data.range(of: closeTag, options: .backwards)?.upperBound,
              start < end
        else {
            return nil
        }
        let slice = Data(data[start..<end])
        return (try? PropertyListSerialization.propertyList(from: slice, options: [], format: nil)) as? [String: Any]
    }
}
