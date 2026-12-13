import SwiftData
import SwiftUI

@main
struct MyRunningTotalApp: App {
    private let container: ModelContainer
    @State private var requestedCounterID: UUID?

    init() {
        if CommandLine.arguments.contains("-screenshot-demo-data") {
            let demoContainer = RunningTotalStore.makeContainer(inMemory: true)
            Self.seedScreenshotDemoData(in: demoContainer)
            self.container = demoContainer
        } else {
            CloudKitSyncMonitor.shared.startMonitoring()
            self.container = RunningTotalStore.sharedContainer
        }
        RunningTotalStore.onCountersChanged = {
            RunningTotalShortcuts.updateAppShortcutParameters()
        }
        RunningTotalShortcuts.updateAppShortcutParameters()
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

    private static func seedScreenshotDemoData(in container: ModelContainer) {
        let context = ModelContext(container)
        let now = Date()
        let cal = Calendar.current

        let water = Counter(
            name: "Water",
            unitLabel: "oz",
            unitPosition: .suffix,
            decimalPrecision: .zero,
            showKeypad: true,
            allowSubtraction: true,
            allowNegativeTotals: false,
            resetCadence: .daily,
            targetValue: Decimal(64),
            accentColor: .slateBlue,
            quickPresets: [8, 16, -8],
            sortOrder: 0
        )
        let coffee = Counter(
            name: "Eating Out",
            unitLabel: "$",
            unitPosition: .prefix,
            decimalPrecision: .two,
            showKeypad: true,
            allowSubtraction: true,
            allowNegativeTotals: true,
            resetCadence: .monthly,
            monthlyStartDay: 1,
            targetValue: Decimal(200),
            accentColor: .terracotta,
            quickPresets: [Decimal(string: "6.50")!, Decimal(15), Decimal(25)],
            sortOrder: 1
        )
        let miles = Counter(
            name: "Miles Run",
            unitLabel: "mi",
            unitPosition: .suffix,
            decimalPrecision: .one,
            showKeypad: true,
            allowSubtraction: false,
            allowNegativeTotals: false,
            resetCadence: .weekly,
            weeklyStartDay: 2,
            targetValue: Decimal(20),
            accentColor: .sageGreen,
            quickPresets: [Decimal(3), Decimal(5)],
            sortOrder: 2
        )

        context.insert(water)
        context.insert(coffee)
        context.insert(miles)

        let waterEntries: [(Decimal, TimeInterval, String)] = [
            (16, -5 * 3600, "Morning glass"),
            (16, -3 * 3600, "After workout"),
            (16, -1 * 3600, "Lunch bottle"),
            (64, -26 * 3600, "Yesterday total")
        ]
        for (amt, offset, note) in waterEntries {
            let e = LedgerEntry(amount: amt, timestamp: now.addingTimeInterval(offset), note: note, counter: water)
            context.insert(e)
        }

        let coffeeEntries: [(Decimal, Int, String)] = [
            (Decimal(string: "6.75")!, 0, "Iced latte"),
            (Decimal(string: "18.50")!, -1, "Taco truck lunch"),
            (Decimal(string: "32.40")!, -3, "Dinner with friends")
        ]
        for (amt, dayOffset, note) in coffeeEntries {
            let ts = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
            let e = LedgerEntry(amount: amt, timestamp: ts, note: note, counter: coffee)
            context.insert(e)
        }

        let mileEntries: [(Decimal, Int, String)] = [
            (Decimal(string: "4.2")!, 0, "Morning park loop"),
            (Decimal(string: "6.5")!, -2, "Tempo run")
        ]
        for (amt, dayOffset, note) in mileEntries {
            let ts = cal.date(byAdding: .day, value: dayOffset, to: now) ?? now
            let e = LedgerEntry(amount: amt, timestamp: ts, note: note, counter: miles)
            context.insert(e)
        }

        try? context.save()
        AppPreferences.lastActiveCounterID = water.id
    }
}
