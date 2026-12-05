import SwiftUI
import Photos

// MARK: - Main Onboarding View

struct OnboardingView: View {
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false
    @State private var currentPage = 0
    @State private var appeared = false
    @State private var photoPermissionGranted = false

    private let totalPages = 4

    var body: some View {
        ZStack {
            // Vivid animated background
            EnhancedAuroraBackground(activePage: currentPage)
                .ignoresSafeArea()

            // Floating decorative screenshots in background
            FloatingScreenshots(activePage: currentPage)
                .ignoresSafeArea()
                .opacity(currentPage == 0 ? 0.6 : (currentPage == 1 ? 0.3 : 0.15))
                .animation(.easeInOut(duration: 0.8), value: currentPage)

            VStack(spacing: 0) {
                TabView(selection: $currentPage) {
                    WelcomePage(appeared: appeared)
                        .tag(0)

                    HowItWorksPage(appeared: appeared, isActive: currentPage == 1)
                        .tag(1)

                    PermissionPage(
                        appeared: appeared,
                        isActive: currentPage == 2,
                        permissionGranted: $photoPermissionGranted
                    )
                    .tag(2)

                    ReadyPage(appeared: appeared, isActive: currentPage == 3) {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            hasCompletedOnboarding = true
                        }
                    }
                    .tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.4), value: currentPage)

                OnboardingNavigation(
                    currentPage: $currentPage,
                    totalPages: totalPages,
                    canAdvancePastPermission: photoPermissionGranted,
                    onFinish: {
                        withAnimation(.easeInOut(duration: 0.4)) {
                            hasCompletedOnboarding = true
                        }
                    }
                )
                .padding(.bottom, AppSpacing.xxl)
            }
        }
        .preferredColorScheme(.dark)
        .onAppear {
            withAnimation(.easeOut(duration: 0.8)) {
                appeared = true
            }
        }
    }
}

// MARK: - Enhanced Aurora Background

private struct EnhancedAuroraBackground: View {
    let activePage: Int

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { context, size in
                let time = timeline.date.timeIntervalSinceReferenceDate

                // Dark base
                context.fill(
                    Path(CGRect(origin: .zero, size: size)),
                    with: .color(Color(hex: "08080E"))
                )

                // Page-reactive aurora — shifts color emphasis per page
                let pageHue: [(Color, Double, Double, Double, Double)] = {
                    switch activePage {
                    case 0: // Welcome — purple/blue dominant
                        return [
                            (Color(hex: "7C5CFC").opacity(0.45), 0.3, 0.2, 1.0, 0.45),
                            (Color(hex: "3B82F6").opacity(0.35), 0.7, 0.3, 1.3, 0.4),
                            (Color(hex: "A855F7").opacity(0.25), 0.5, 0.7, 0.8, 0.35),
                            (Color(hex: "06B6D4").opacity(0.2), 0.15, 0.8, 1.1, 0.3),
                            (Color(hex: "EC4899").opacity(0.15), 0.85, 0.6, 0.9, 0.25),
                        ]
                    case 1: // How it works — blue/teal
                        return [
                            (Color(hex: "3B82F6").opacity(0.4), 0.4, 0.15, 1.0, 0.5),
                            (Color(hex: "06B6D4").opacity(0.35), 0.7, 0.4, 1.2, 0.4),
                            (Color(hex: "7C5CFC").opacity(0.2), 0.2, 0.6, 0.9, 0.35),
                            (Color(hex: "8B5CF6").opacity(0.25), 0.6, 0.75, 1.1, 0.3),
                            (Color(hex: "2563EB").opacity(0.15), 0.9, 0.2, 0.7, 0.25),
                        ]
                    case 2: // Permission — warm purple/magenta
                        return [
                            (Color(hex: "8B5CF6").opacity(0.4), 0.5, 0.2, 0.9, 0.5),
                            (Color(hex: "EC4899").opacity(0.3), 0.3, 0.5, 1.1, 0.4),
                            (Color(hex: "7C5CFC").opacity(0.3), 0.7, 0.4, 1.0, 0.4),
                            (Color(hex: "6366F1").opacity(0.2), 0.2, 0.75, 0.8, 0.3),
                            (Color(hex: "A855F7").opacity(0.15), 0.8, 0.7, 1.2, 0.25),
                        ]
                    default: // Ready — green/teal celebration
                        return [
                            (Color(hex: "34D399").opacity(0.35), 0.5, 0.25, 1.0, 0.5),
                            (Color(hex: "06B6D4").opacity(0.3), 0.3, 0.4, 1.2, 0.4),
                            (Color(hex: "7C5CFC").opacity(0.25), 0.7, 0.6, 0.8, 0.4),
                            (Color(hex: "10B981").opacity(0.2), 0.2, 0.7, 1.1, 0.3),
                            (Color(hex: "3B82F6").opacity(0.15), 0.8, 0.3, 0.9, 0.25),
                        ]
                    }
                }()

                for (color, baseX, baseY, speed, radiusMult) in pageHue {
                    let x = size.width * (baseX + 0.18 * sin(time * speed * 0.5))
                    let y = size.height * (baseY + 0.12 * cos(time * speed * 0.4))
                    let radius = size.width * radiusMult

                    let rect = CGRect(
                        x: x - radius,
                        y: y - radius,
                        width: radius * 2,
                        height: radius * 2
                    )
                    context.fill(
                        Path(ellipseIn: rect),
                        with: .color(color)
                    )
                }
            }
            .blur(radius: 70)
        }
        .animation(.easeInOut(duration: 1.2), value: activePage)
    }
}

// MARK: - Floating Screenshots (decorative)

private struct FloatingScreenshots: View {
    let activePage: Int
    @State private var phase: CGFloat = 0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let mockups: [(x: Double, y: Double, w: Double, h: Double, rot: Double, speed: Double)] = [
                    (0.12, 0.15, 60, 100, -15, 0.8),
                    (0.82, 0.22, 50, 85, 12, 1.1),
                    (0.08, 0.65, 45, 75, -8, 0.6),
                    (0.88, 0.70, 55, 90, 18, 0.9),
                    (0.50, 0.10, 40, 68, -5, 1.3),
                ]

                for mock in mockups {
                    let x = size.width * mock.x + 8 * sin(time * mock.speed * 0.3)
                    let y = size.height * mock.y + 6 * cos(time * mock.speed * 0.25)
                    let rotation = Angle.degrees(mock.rot + 3 * sin(time * mock.speed * 0.2))

                    context.drawLayer { ctx in
                        ctx.translateBy(x: x, y: y)
                        ctx.rotate(by: rotation)

                        let rect = CGRect(
                            x: -mock.w / 2, y: -mock.h / 2,
                            width: mock.w, height: mock.h
                        )
                        let path = Path(roundedRect: rect, cornerRadius: 8)

                        // Frosted screenshot mockup
                        ctx.fill(path, with: .color(Color.white.opacity(0.06)))
                        ctx.stroke(path, with: .color(Color.white.opacity(0.1)), lineWidth: 0.5)

                        // "Status bar" line
                        let barRect = CGRect(
                            x: -mock.w / 2 + 6, y: -mock.h / 2 + 6,
                            width: mock.w * 0.4, height: 3
                        )
                        ctx.fill(
                            Path(roundedRect: barRect, cornerRadius: 1.5),
                            with: .color(Color.white.opacity(0.12))
                        )

                        // "Content" lines
                        for i in 0..<3 {
                            let lineY = -mock.h / 2 + 18 + Double(i) * 10
                            let lineW = mock.w * (i == 2 ? 0.5 : 0.7)
                            let lineRect = CGRect(
                                x: -mock.w / 2 + 6, y: lineY,
                                width: lineW, height: 2
                            )
                            ctx.fill(
                                Path(roundedRect: lineRect, cornerRadius: 1),
                                with: .color(Color.white.opacity(0.07))
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Glow Ring (reusable pulsing ring behind icons)

private struct GlowRing: View {
    let color: Color
    var size: CGFloat = 120
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [color.opacity(0.4), color.opacity(0.0)],
                        center: .center,
                        startRadius: size * 0.1,
                        endRadius: size * 0.5
                    )
                )
                .frame(width: size, height: size)
                .scaleEffect(pulse ? 1.15 : 0.9)
                .opacity(pulse ? 0.8 : 0.4)

            Circle()
                .stroke(color.opacity(0.3), lineWidth: 1.5)
                .frame(width: size * 0.65, height: size * 0.65)
                .scaleEffect(pulse ? 1.1 : 0.95)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 2.5).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }
}

// MARK: - Shimmer Button Modifier

private struct ShimmerModifier: ViewModifier {
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        content
            .overlay(
                GeometryReader { geo in
                    LinearGradient(
                        colors: [
                            .clear,
                            Color.white.opacity(0.15),
                            Color.white.opacity(0.25),
                            Color.white.opacity(0.15),
                            .clear,
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: geo.size.width * 0.4)
                    .offset(x: geo.size.width * phase)
                    .onAppear {
                        withAnimation(
                            .linear(duration: 2.5)
                            .repeatForever(autoreverses: false)
                            .delay(1)
                        ) {
                            phase = 1.4
                        }
                    }
                }
                .clipShape(Capsule())
            )
    }
}

// MARK: - Welcome Page

private struct WelcomePage: View {
    let appeared: Bool
    @State private var logoScale: CGFloat = 0.1
    @State private var logoOpacity: Double = 0
    @State private var ringVisible = false
    @State private var titleOffset: CGFloat = 40
    @State private var titleOpacity: Double = 0
    @State private var taglineOpacity: Double = 0
    @State private var subtitleOpacity: Double = 0

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: 100)

            // Hero icon with glow ring
            ZStack {
                if ringVisible {
                    GlowRing(color: AppColors.accentPrimary, size: 180)
                        .transition(.opacity)
                }

                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 72, weight: .thin))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: "A78BFA"), Color(hex: "60A5FA"), Color(hex: "34D4B0")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .scaleEffect(logoScale)
                    .opacity(logoOpacity)
                    .shadow(color: AppColors.accentPrimary.opacity(0.5), radius: 30, y: 5)
            }
            .frame(height: 180)

            Spacer()
                .frame(height: 32)

            // Title
            Text("Airshot")
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .foregroundColor(.white)
                .offset(y: titleOffset)
                .opacity(titleOpacity)

            Spacer()
                .frame(height: 12)

            // Tagline with gradient accent
            Text("Your screenshots, automated.")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(
                    LinearGradient(
                        colors: [Color.white.opacity(0.6), Color(hex: "A78BFA")],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .opacity(taglineOpacity)

            Spacer()
                .frame(height: 24)

            // Subtitle
            Text("Take a screenshot. AI figures out what you want.\nActions happen instantly.")
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Color.white.opacity(0.5))
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .opacity(subtitleOpacity)
                .padding(.horizontal, 48)

            Spacer()
        }
        .onChange(of: appeared) { _, newValue in
            guard newValue else { return }
            withAnimation(.spring(response: 0.8, dampingFraction: 0.6).delay(0.15)) {
                logoScale = 1.0
                logoOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.6).delay(0.4)) {
                ringVisible = true
            }
            withAnimation(.easeOut(duration: 0.7).delay(0.55)) {
                titleOffset = 0
                titleOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.6).delay(0.8)) {
                taglineOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.6).delay(1.1)) {
                subtitleOpacity = 1.0
            }
        }
    }
}

// MARK: - How It Works Page

private struct HowItWorksPage: View {
    let appeared: Bool
    let isActive: Bool

    @State private var headerOpacity: Double = 0
    @State private var stepsVisible = [false, false, false]
    @State private var lineProgress: CGFloat = 0

    private let steps: [(icon: String, title: String, desc: String, color: Color)] = [
        ("camera.on.rectangle.fill", "Screenshot", "Capture anything interesting", Color(hex: "60A5FA")),
        ("sparkles", "AI Analyzes", "Understands context & intent", Color(hex: "A78BFA")),
        ("bolt.fill", "Auto-Actions", "Saves, organizes, acts for you", Color(hex: "34D399")),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: 80)

            Text("How It Works")
                .font(.system(size: 32, weight: .bold))
                .foregroundColor(.white)
                .opacity(headerOpacity)

            Spacer()
                .frame(height: 48)

            // Timeline with connecting line
            ZStack(alignment: .leading) {
                // Animated connecting line
                GeometryReader { geo in
                    let lineX: CGFloat = 40
                    let lineTop: CGFloat = 30
                    let lineHeight = geo.size.height - 60

                    // Track line (dim)
                    Path { path in
                        path.move(to: CGPoint(x: lineX, y: lineTop))
                        path.addLine(to: CGPoint(x: lineX, y: lineTop + lineHeight))
                    }
                    .stroke(Color.white.opacity(0.06), lineWidth: 2)

                    // Progress line (animated)
                    Path { path in
                        path.move(to: CGPoint(x: lineX, y: lineTop))
                        path.addLine(to: CGPoint(x: lineX, y: lineTop + lineHeight * lineProgress))
                    }
                    .stroke(
                        LinearGradient(
                            colors: [Color(hex: "60A5FA"), Color(hex: "A78BFA"), Color(hex: "34D399")],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 2
                    )
                }

                // Step cards
                VStack(spacing: 28) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                        TimelineStepCard(
                            icon: step.icon,
                            title: step.title,
                            description: step.desc,
                            accentColor: step.color,
                            stepNumber: index + 1,
                            isVisible: stepsVisible[index]
                        )
                    }
                }
            }
            .padding(.horizontal, 20)

            Spacer()
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            withAnimation(.easeOut(duration: 0.4)) {
                headerOpacity = 1.0
            }
            withAnimation(.easeInOut(duration: 1.2).delay(0.2)) {
                lineProgress = 1.0
            }
            for i in 0..<3 {
                withAnimation(.spring(response: 0.5, dampingFraction: 0.75).delay(0.3 + Double(i) * 0.2)) {
                    stepsVisible[i] = true
                }
            }
        }
    }
}

private struct TimelineStepCard: View {
    let icon: String
    let title: String
    let description: String
    let accentColor: Color
    let stepNumber: Int
    let isVisible: Bool

    var body: some View {
        HStack(spacing: 16) {
            // Step number circle on the timeline
            ZStack {
                Circle()
                    .fill(accentColor.opacity(0.2))
                    .frame(width: 40, height: 40)

                Circle()
                    .stroke(accentColor.opacity(0.5), lineWidth: 1.5)
                    .frame(width: 40, height: 40)

                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(accentColor)
            }

            // Card content
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)

                Text(description)
                    .font(.system(size: 14, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.6))
            }

            Spacer()

            // Step number badge
            Text("\(stepNumber)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(accentColor.opacity(0.6))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(accentColor.opacity(0.1))
                )
        }
        .padding(16)
        .background(stepCardBackground)
        .scaleEffect(isVisible ? 1.0 : 0.92)
        .opacity(isVisible ? 1.0 : 0)
        .offset(x: isVisible ? 0 : -30)
    }

    @ViewBuilder
    private var stepCardBackground: some View {
        if #available(iOS 26, *) {
            RoundedRectangle(cornerRadius: 14)
                .fill(.clear)
                .glassEffect(.regular, in: .rect(cornerRadius: 14))
        } else {
            RoundedRectangle(cornerRadius: 14)
                .fill(.ultraThinMaterial)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(Color.white.opacity(0.08), lineWidth: 0.5)
                )
        }
    }
}

// MARK: - Permission Page

private struct PermissionPage: View {
    let appeared: Bool
    let isActive: Bool
    @Binding var permissionGranted: Bool

    @State private var contentOpacity: Double = 0
    @State private var buttonScale: CGFloat = 0.9
    @State private var benefitsVisible = [false, false, false]
    @State private var isRequesting = false

    private let benefits: [(icon: String, title: String, sub: String)] = [
        ("bolt.fill", "Instant Detection", "Screenshots analyzed the moment you take them"),
        ("brain", "Smart Understanding", "AI reads text, products, links \u{2014} everything"),
        ("lock.shield.fill", "Private & Secure", "Analysis happens via your account, not shared"),
    ]

    var body: some View {
        VStack(spacing: 0) {
            Spacer()
                .frame(height: 70)

            // Icon with glow
            ZStack {
                GlowRing(
                    color: permissionGranted ? AppColors.success : Color(hex: "A78BFA"),
                    size: 140
                )

                Image(systemName: permissionGranted ? "checkmark.shield.fill" : "photo.on.rectangle.angled")
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(
                        permissionGranted
                        ? LinearGradient(colors: [Color(hex: "34D399"), Color(hex: "06B6D4")], startPoint: .top, endPoint: .bottom)
                        : LinearGradient(colors: [Color(hex: "A78BFA"), Color(hex: "60A5FA")], startPoint: .topLeading, endPoint: .bottomTrailing)
                    )
                    .contentTransition(.symbolEffect(.replace))
            }
            .opacity(contentOpacity)

            Spacer()
                .frame(height: 24)

            Text(permissionGranted ? "You're All Set" : "Photo Library Access")
                .font(.system(size: 28, weight: .bold))
                .foregroundColor(.white)
                .opacity(contentOpacity)
                .animation(.easeInOut, value: permissionGranted)

            Spacer()
                .frame(height: 8)

            Text(permissionGranted
                 ? "Airshot will now detect your screenshots automatically."
                 : "Airshot watches for new screenshots to analyze them instantly.")
                .font(.system(size: 15, weight: .regular))
                .foregroundColor(Color.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
                .opacity(contentOpacity)

            Spacer()
                .frame(height: 32)

            // Benefits
            VStack(spacing: 16) {
                ForEach(Array(benefits.enumerated()), id: \.offset) { index, benefit in
                    HStack(spacing: 14) {
                        Image(systemName: benefit.icon)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(AppColors.accentGradient)
                            .frame(width: 32, height: 32)
                            .background(
                                Circle().fill(AppColors.accentPrimary.opacity(0.12))
                            )

                        VStack(alignment: .leading, spacing: 2) {
                            Text(benefit.title)
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(.white)
                            Text(benefit.sub)
                                .font(.system(size: 13, weight: .regular))
                                .foregroundColor(Color.white.opacity(0.6))
                        }

                        Spacer()
                    }
                    .opacity(benefitsVisible[index] ? 1.0 : 0)
                    .offset(y: benefitsVisible[index] ? 0 : 12)
                }
            }
            .padding(.horizontal, 32)

            Spacer()

            // CTA Button
            if !permissionGranted {
                Button {
                    requestPhotoAccess()
                } label: {
                    HStack(spacing: 10) {
                        if isRequesting {
                            ProgressView()
                                .tint(.white)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.system(size: 16, weight: .semibold))
                            Text("Allow Photo Access")
                                .font(.system(size: 17, weight: .semibold))
                        }
                    }
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)
                    .background(
                        Capsule().fill(
                            LinearGradient(
                                colors: [Color(hex: "7C5CFC"), Color(hex: "6366F1"), Color(hex: "4F46E5")],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    )
                    .modifier(ShimmerModifier())
                    .shadow(color: AppColors.accentPrimary.opacity(0.4), radius: 20, y: 8)
                }
                .scaleEffect(buttonScale)
                .disabled(isRequesting)
                .padding(.horizontal, 32)
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(AppColors.success)
                    Text("Access Granted")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(AppColors.success)
                }
                .transition(.scale.combined(with: .opacity))
            }

            Spacer()
                .frame(height: 80)
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            withAnimation(.easeOut(duration: 0.6).delay(0.1)) {
                contentOpacity = 1.0
            }
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7).delay(0.2)) {
                buttonScale = 1.0
            }
            for i in 0..<3 {
                withAnimation(.easeOut(duration: 0.4).delay(0.4 + Double(i) * 0.12)) {
                    benefitsVisible[i] = true
                }
            }
            checkCurrentPermission()
        }
    }

    private func checkCurrentPermission() {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status == .authorized || status == .limited {
            permissionGranted = true
        }
    }

    private func requestPhotoAccess() {
        isRequesting = true
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                isRequesting = false
                withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
                    permissionGranted = (status == .authorized || status == .limited)
                }
            }
        }
    }
}

// MARK: - Ready Page

private struct ReadyPage: View {
    let appeared: Bool
    let isActive: Bool
    let onGetStarted: () -> Void

    @State private var ringScale: CGFloat = 0
    @State private var checkScale: CGFloat = 0
    @State private var checkOpacity: Double = 0
    @State private var textOpacity: Double = 0
    @State private var buttonOpacity: Double = 0
    @State private var celebrationVisible = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            // Celebration rings + checkmark
            ZStack {
                if celebrationVisible {
                    ForEach(0..<3, id: \.self) { i in
                        Circle()
                            .stroke(
                                AppColors.success.opacity(0.15 - Double(i) * 0.04),
                                lineWidth: 1.5
                            )
                            .frame(width: 140 + CGFloat(i) * 50, height: 140 + CGFloat(i) * 50)
                            .scaleEffect(ringScale)
                    }
                }

                GlowRing(color: AppColors.success, size: 160)
                    .opacity(checkOpacity)

                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 80, weight: .light))
                    .foregroundStyle(
                        LinearGradient(
                            colors: [Color(hex: "34D399"), Color(hex: "06B6D4")],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .scaleEffect(checkScale)
                    .opacity(checkOpacity)
                    .shadow(color: AppColors.success.opacity(0.5), radius: 30, y: 5)
            }

            Spacer()
                .frame(height: 40)

            VStack(spacing: 10) {
                Text("Ready to Go")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundColor(.white)

                Text("Take a screenshot of anything.\nAirshot handles the rest.")
                    .font(.system(size: 16, weight: .regular))
                    .foregroundColor(Color.white.opacity(0.6))
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
            }
            .opacity(textOpacity)

            Spacer()

            // Get Started CTA
            Button(action: onGetStarted) {
                HStack(spacing: 8) {
                    Text("Get Started")
                        .font(.system(size: 18, weight: .bold))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(
                    Capsule().fill(
                        LinearGradient(
                            colors: [Color(hex: "34D399"), Color(hex: "06B6D4")],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                )
                .modifier(ShimmerModifier())
                .shadow(color: AppColors.success.opacity(0.4), radius: 20, y: 8)
            }
            .opacity(buttonOpacity)
            .padding(.horizontal, 32)

            Spacer()
                .frame(height: 80)
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            celebrationVisible = true
            withAnimation(.spring(response: 0.7, dampingFraction: 0.5).delay(0.1)) {
                checkScale = 1.0
                checkOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 1.0).delay(0.3)) {
                ringScale = 1.0
            }
            withAnimation(.easeOut(duration: 0.6).delay(0.5)) {
                textOpacity = 1.0
            }
            withAnimation(.easeOut(duration: 0.5).delay(0.7)) {
                buttonOpacity = 1.0
            }
        }
    }
}

// MARK: - Navigation

private struct OnboardingNavigation: View {
    @Binding var currentPage: Int
    let totalPages: Int
    let canAdvancePastPermission: Bool
    let onFinish: () -> Void

    var body: some View {
        HStack {
            // Skip button
            if currentPage < totalPages - 1 {
                Button("Skip") {
                    withAnimation(.easeInOut(duration: 0.3)) { currentPage = totalPages - 1 }
                }
                .font(.system(size: 15, weight: .medium))
                .foregroundColor(Color.white.opacity(0.4))
            } else {
                Color.clear.frame(width: 60, height: 1)
            }

            Spacer()

            // Page indicators — pill-style
            HStack(spacing: 6) {
                ForEach(0..<totalPages, id: \.self) { index in
                    Capsule()
                        .fill(
                            index == currentPage
                            ? AnyShapeStyle(LinearGradient(
                                colors: [AppColors.accentPrimary, AppColors.accentSecondary],
                                startPoint: .leading,
                                endPoint: .trailing
                              ))
                            : AnyShapeStyle(Color.white.opacity(0.15))
                        )
                        .frame(width: index == currentPage ? 28 : 8, height: 8)
                        .animation(.spring(response: 0.35, dampingFraction: 0.75), value: currentPage)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(navBackground)

            Spacer()

            // Next button
            if currentPage < totalPages - 1 {
                let isPermPage = currentPage == 2
                let nextDisabled = isPermPage && !canAdvancePastPermission
                Button {
                    withAnimation(.easeInOut(duration: 0.3)) { currentPage += 1 }
                } label: {
                    ZStack {
                        Circle()
                            .fill(AppColors.accentPrimary.opacity(nextDisabled ? 0.05 : 0.15))
                            .frame(width: 48, height: 48)

                        Image(systemName: "arrow.right")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(nextDisabled ? .white.opacity(0.2) : .white)
                    }
                }
                .disabled(nextDisabled)
            } else {
                Color.clear.frame(width: 60, height: 1)
            }
        }
        .padding(.horizontal, AppSpacing.xl)
    }

    @ViewBuilder
    private var navBackground: some View {
        if #available(iOS 26, *) {
            Capsule()
                .fill(.clear)
                .glassEffect(.regular, in: .capsule)
        } else {
            Capsule()
                .fill(.ultraThinMaterial)
        }
    }
}
