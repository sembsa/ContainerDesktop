import SwiftUI

extension View {
    /// Drops every SwiftUI animation below this view while the system's Reduce
    /// Motion setting is on. Applied once per window rather than per animation.
    func respectsReduceMotion() -> some View { modifier(ReduceMotionModifier()) }
}

private struct ReduceMotionModifier: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.transaction { transaction in
            guard reduceMotion else { return }
            transaction.animation = nil
            // Without this, `.animation(_:value:)` further down puts one back.
            transaction.disablesAnimations = true
        }
    }
}
