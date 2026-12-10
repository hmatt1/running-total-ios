import SwiftUI
import WidgetKit

@main
struct MyRunningTotalWidgetBundle: WidgetBundle {
    var body: some Widget {
        SmallCounterWidget()
        MediumSingleCounterWidget()
        MultiCounterGridWidget()
        LockScreenCounterWidget()
        LogPresetControlWidget()
        OpenCounterControlWidget()
    }
}
