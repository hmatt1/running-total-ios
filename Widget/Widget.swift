import SwiftUI
import WidgetKit

@main
struct MyRunningTotalWidgetBundle: WidgetBundle {
    var body: some Widget {
        SmallCounterWidget()
        MultiCounterGridWidget()
        LockScreenCounterWidget()
        LogPresetControlWidget()
        OpenCounterControlWidget()
    }
}
