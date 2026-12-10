import Foundation
#if canImport(UIKit)
import UIKit
#endif

public enum Haptics {
    private static func onMain(_ work: @escaping () -> Void) {
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    public static func keypadTap() {
        guard AppPreferences.hapticsEnabled else { return }
        #if canImport(UIKit)
        onMain {
            let generator = UIImpactFeedbackGenerator(style: .light)
            generator.impactOccurred()
        }
        #endif
    }

    public static func submissionSuccess() {
        guard AppPreferences.hapticsEnabled else { return }
        #if canImport(UIKit)
        onMain {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.success)
        }
        #endif
    }

    public static func undoAction() {
        guard AppPreferences.hapticsEnabled else { return }
        #if canImport(UIKit)
        onMain {
            let generator = UIImpactFeedbackGenerator(style: .soft)
            generator.impactOccurred()
        }
        #endif
    }

    public static func negativeBlocked() {
        guard AppPreferences.hapticsEnabled else { return }
        #if canImport(UIKit)
        onMain {
            let generator = UINotificationFeedbackGenerator()
            generator.notificationOccurred(.error)
        }
        #endif
    }

    public static func widgetTrigger() {
        guard AppPreferences.hapticsEnabled else { return }
        #if canImport(UIKit)
        onMain {
            let generator = UIImpactFeedbackGenerator(style: .medium)
            generator.impactOccurred()
        }
        #endif
    }
}
