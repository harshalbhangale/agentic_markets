import SwiftUI

struct ThinkingOrb: View {
    @State private var scale: CGFloat = 0.9
    @State private var opacity: Double = 0.5
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Circle()
            .fill(AppColors.accentGradient)
            .frame(width: 40, height: 40)
            .scaleEffect(scale)
            .opacity(opacity)
            .blur(radius: colorScheme == .dark ? 8 : 4)
            .onAppear {
                withAnimation(.easeInOut(duration: 2.0).repeatForever(autoreverses: true)) {
                    scale = 1.1
                    opacity = 1.0
                }
            }
    }
}
