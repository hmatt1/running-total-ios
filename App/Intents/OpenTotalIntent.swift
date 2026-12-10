import AppIntents
import Foundation

public struct OpenTotalIntent: AppIntent {
    public static var title: LocalizedStringResource = "Open Total"
    public static var description = IntentDescription(
        "Opens My Running Total directly to a chosen counter."
    )
    public static var openAppWhenRun: Bool = true

    @Parameter(title: "Counter")
    public var counter: CounterAppEntity

    public static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$counter)")
    }

    public init() {}

    public init(counter: CounterAppEntity) {
        self.counter = counter
    }

    public func perform() async throws -> some IntentResult {
        AppPreferences.pendingDeepLinkCounterID = counter.id
        AppPreferences.lastActiveCounterID = counter.id
        await MainActor.run {
            NotificationCenter.default.post(
                name: DeepLink.counterNavigationNotification,
                object: counter.id
            )
        }
        return .result()
    }
}
