import AppIntents

public struct RunningTotalShortcuts: AppShortcutsProvider {
    public static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddToTotalIntent(),
            phrases: [
                "Add to \(\.$counter) in \(.applicationName)",
                "Log to \(\.$counter) in \(.applicationName)"
            ],
            shortTitle: "Add to Total",
            systemImageName: "plus.circle"
        )
        AppShortcut(
            intent: GetTotalIntent(),
            phrases: [
                "What is my \(\.$counter) total in \(.applicationName)",
                "Get \(\.$counter) total in \(.applicationName)"
            ],
            shortTitle: "Get Total",
            systemImageName: "sum"
        )
        AppShortcut(
            intent: SetTotalIntent(),
            phrases: [
                "Set \(\.$counter) in \(.applicationName)",
                "Set \(\.$counter) total in \(.applicationName)"
            ],
            shortTitle: "Set Total",
            systemImageName: "equal.circle"
        )
        AppShortcut(
            intent: OpenTotalIntent(),
            phrases: [
                "Open \(\.$counter) in \(.applicationName)"
            ],
            shortTitle: "Open Total",
            systemImageName: "number.square"
        )
    }
}
