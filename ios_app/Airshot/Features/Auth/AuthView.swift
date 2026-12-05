import SwiftUI

struct AuthView: View {
    @StateObject private var viewModel = AuthViewModel()
    @Environment(\.colorScheme) private var colorScheme

    // Entrance animations
    @State private var logoVisible = false
    @State private var taglineVisible = false
    @State private var formVisible = false
    @State private var socialVisible = false

    var body: some View {
        ZStack {
            // Background
            AppColors.background.ignoresSafeArea()

            VStack(spacing: 0) {
                Spacer()

                // Logo section
                VStack(spacing: AppSpacing.md) {
                    // Animated icon
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 72, weight: .light))
                        .foregroundStyle(AppColors.accentGradient)
                        .scaleEffect(logoVisible ? 1 : 0.5)
                        .opacity(logoVisible ? 1 : 0)

                    Text("Airshot")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .foregroundColor(AppColors.textPrimary)
                        .opacity(taglineVisible ? 1 : 0)
                        .offset(y: taglineVisible ? 0 : 10)

                    Text("Screenshot intent, automated")
                        .font(AppTypography.body)
                        .foregroundColor(AppColors.textSecondary)
                        .opacity(taglineVisible ? 1 : 0)
                        .offset(y: taglineVisible ? 0 : 10)
                }
                .padding(.bottom, AppSpacing.xxl)

                Spacer()

                // Auth form
                VStack(spacing: AppSpacing.md) {
                    // Social auth buttons
                    VStack(spacing: AppSpacing.sm) {
                        // Apple Sign In
                        Button {
                            Task { await viewModel.signInWithApple() }
                        } label: {
                            HStack(spacing: AppSpacing.sm) {
                                Image(systemName: "apple.logo")
                                    .font(.system(size: 18))
                                Text("Continue with Apple")
                                    .font(AppTypography.button)
                            }
                            .foregroundColor(colorScheme == .dark ? .white : .white)
                            .frame(maxWidth: .infinity)
                            .padding(AppSpacing.cardPadding)
                            .background(
                                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                                    .fill(Color.black)
                            )
                        }

                        // Google Sign In
                        Button {
                            Task { await viewModel.signInWithGoogle() }
                        } label: {
                            HStack(spacing: AppSpacing.sm) {
                                Text("G")
                                    .font(.system(size: 18, weight: .bold))
                                Text("Continue with Google")
                                    .font(AppTypography.button)
                            }
                            .foregroundColor(AppColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(AppSpacing.cardPadding)
                            .background(
                                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                                    .fill(AppColors.backgroundSecondary)
                            )
                        }
                    }
                    .opacity(socialVisible ? 1 : 0)
                    .offset(y: socialVisible ? 0 : 15)

                    // Divider
                    HStack {
                        Rectangle()
                            .fill(AppColors.separator)
                            .frame(height: 0.5)
                        Text("or")
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.textTertiary)
                        Rectangle()
                            .fill(AppColors.separator)
                            .frame(height: 0.5)
                    }
                    .opacity(formVisible ? 1 : 0)

                    // Email/password fields
                    VStack(spacing: AppSpacing.sm) {
                        TextField("Email", text: $viewModel.email)
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textPrimary)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .padding(AppSpacing.cardPadding)
                            .background(
                                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                                    .fill(AppColors.backgroundSecondary)
                            )

                        SecureField("Password", text: $viewModel.password)
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textPrimary)
                            .textContentType(.password)
                            .padding(AppSpacing.cardPadding)
                            .background(
                                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                                    .fill(AppColors.backgroundSecondary)
                            )
                    }
                    .opacity(formVisible ? 1 : 0)
                    .offset(y: formVisible ? 0 : 15)

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.danger)
                            .transition(.opacity)
                    }

                    // Sign in button
                    Button {
                        Task { await viewModel.signIn() }
                    } label: {
                        Group {
                            if viewModel.isLoading {
                                ProgressView()
                                    .tint(.white)
                            } else {
                                Text(viewModel.isSignUp ? "Create Account" : "Sign In")
                                    .font(AppTypography.button)
                            }
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(AppSpacing.cardPadding)
                        .background(
                            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                                .fill(
                                    LinearGradient(
                                        colors: [AppColors.accentPrimary, AppColors.accentSecondary],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                        )
                    }
                    .disabled(viewModel.isLoading)
                    .opacity(formVisible ? 1 : 0)
                    .offset(y: formVisible ? 0 : 15)

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            viewModel.isSignUp.toggle()
                            viewModel.errorMessage = nil
                        }
                    } label: {
                        Text(viewModel.isSignUp ? "Already have an account? Sign In" : "Don't have an account? Sign Up")
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.accentPrimary)
                    }
                    .opacity(formVisible ? 1 : 0)
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.bottom, AppSpacing.xxl)
            }
        }
        .onAppear {
            runEntranceAnimation()
        }
    }

    private func runEntranceAnimation() {
        withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.2)) {
            logoVisible = true
        }
        withAnimation(.easeOut(duration: 0.6).delay(0.5)) {
            taglineVisible = true
        }
        withAnimation(.easeOut(duration: 0.6).delay(0.8)) {
            socialVisible = true
        }
        withAnimation(.easeOut(duration: 0.6).delay(1.0)) {
            formVisible = true
        }
    }
}
