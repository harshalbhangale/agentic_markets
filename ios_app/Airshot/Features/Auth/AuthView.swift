import SwiftUI

struct AuthView: View {
    @StateObject private var viewModel = AuthViewModel()

    // Entrance animations
    @State private var logoVisible = false
    @State private var taglineVisible = false
    @State private var formVisible = false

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
                    if viewModel.step == .email {
                        emailStep
                    } else {
                        codeStep
                    }

                    if let error = viewModel.errorMessage {
                        Text(error)
                            .font(AppTypography.caption)
                            .foregroundColor(AppColors.danger)
                            .multilineTextAlignment(.center)
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, AppSpacing.xl)
                .padding(.bottom, AppSpacing.xxl)
                .opacity(formVisible ? 1 : 0)
                .offset(y: formVisible ? 0 : 15)
            }
        }
        .onAppear {
            runEntranceAnimation()
        }
    }

    // MARK: - Step 1: email

    private var emailStep: some View {
        VStack(spacing: AppSpacing.md) {
            TextField("Email", text: $viewModel.email)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(AppSpacing.cardPadding)
                .background(
                    RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                        .fill(AppColors.backgroundSecondary)
                )
                .onSubmit {
                    Task { await viewModel.sendCode() }
                }

            primaryButton(title: "Send Code") {
                Task { await viewModel.sendCode() }
            }
        }
    }

    // MARK: - Step 2: code

    private var codeStep: some View {
        VStack(spacing: AppSpacing.md) {
            Text("Enter the 6-digit code sent to \(viewModel.sentEmail)")
                .font(AppTypography.caption)
                .foregroundColor(AppColors.textSecondary)
                .multilineTextAlignment(.center)

            TextField("000000", text: $viewModel.code)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
                .multilineTextAlignment(.center)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .padding(AppSpacing.cardPadding)
                .background(
                    RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                        .fill(AppColors.backgroundSecondary)
                )
                .onChange(of: viewModel.code) { _, newValue in
                    let digits = String(newValue.filter { $0.isNumber }.prefix(6))
                    if digits != newValue {
                        viewModel.code = digits
                    }
                }
                .onSubmit {
                    Task { await viewModel.verifyCode() }
                }

            primaryButton(title: "Verify") {
                Task { await viewModel.verifyCode() }
            }

            Button {
                Task { await viewModel.sendCode() }
            } label: {
                Text("Resend code")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.accentPrimary)
            }
            .disabled(viewModel.isLoading)

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    viewModel.changeEmail()
                }
            } label: {
                Text("Use a different email")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.accentPrimary)
            }
            .disabled(viewModel.isLoading)
        }
    }

    // MARK: - Shared button

    private func primaryButton(title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if viewModel.isLoading {
                    ProgressView()
                        .tint(.white)
                } else {
                    Text(title)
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
    }

    private func runEntranceAnimation() {
        withAnimation(.spring(response: 0.8, dampingFraction: 0.7).delay(0.2)) {
            logoVisible = true
        }
        withAnimation(.easeOut(duration: 0.6).delay(0.5)) {
            taglineVisible = true
        }
        withAnimation(.easeOut(duration: 0.6).delay(1.0)) {
            formVisible = true
        }
    }
}
