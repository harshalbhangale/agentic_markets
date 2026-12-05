import SwiftUI

/// Applies a frosted glass background to any view.
struct GlassBackgroundModifier: ViewModifier {
    var cornerRadius: CGFloat = AppSpacing.cornerRadius

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(.ultraThinMaterial)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(.white.opacity(0.15), lineWidth: 0.5)
            )
    }
}

/// Applies a frosted glass effect to a header/bar area (no rounded corners).
struct GlassHeaderModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.regularMaterial)
    }
}

/// Applies a frosted glass background to the input bar area.
struct GlassInputBarModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(.thinMaterial)
    }
}

// MARK: - View Extensions

extension View {
    func glassBackground(cornerRadius: CGFloat = AppSpacing.cornerRadius) -> some View {
        modifier(GlassBackgroundModifier(cornerRadius: cornerRadius))
    }

    func glassHeader() -> some View {
        modifier(GlassHeaderModifier())
    }

    func glassInputBar() -> some View {
        modifier(GlassInputBarModifier())
    }
}
