import SwiftData
import SwiftUI

@main
struct MyRunningTotalApp: App {
    private let container: ModelContainer
    @State private var requestedCounterID: UUID?

    init() {
        self.container = RunningTotalStore.sharedContainer
    }

    var body: some Scene {
        WindowGroup {
            PrimaryEntryView(requestedCounterID: $requestedCounterID)
                .onOpenURL { url in
                    if let id = DeepLink.parseCounterID(from: url) {
                        requestedCounterID = id
                    }
                }
        }
        .modelContainer(container)
    }
}
