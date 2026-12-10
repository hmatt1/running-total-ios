import Foundation

public enum DeepLink {
    public static let scheme = "myrunningtotal"
    public static let counterNavigationNotification = Notification.Name("com.hmatt1.myrunningtotal.counterNavigation")

    public static func counterURL(_ id: UUID) -> URL {
        URL(string: "\(scheme)://counter/\(id.uuidString)")!
    }

    public static func parseCounterID(from url: URL) -> UUID? {
        guard url.scheme?.lowercased() == scheme,
              url.host?.lowercased() == "counter"
        else {
            return nil
        }
        let raw = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return UUID(uuidString: raw)
    }
}
