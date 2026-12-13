import AppIntents
import Foundation
import SwiftData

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
        let context = ModelContext(RunningTotalStore.sharedContainer)
        guard let model = RunningTotalStore.counter(with: counter.id, in: context) else {
            throw RunningTotalStoreError.counterNotFound
        }
        guard !model.isArchived else {
            throw RunningTotalStoreError.counterArchived
        }
        AppPreferences.pendingDeepLinkCounterID = model.id
        AppPreferences.lastActiveCounterID = model.id
        await MainActor.run {
            NotificationCenter.default.post(
                name: DeepLink.counterNavigationNotification,
                object: model.id
            )
        }
        return .result()
    }
}
