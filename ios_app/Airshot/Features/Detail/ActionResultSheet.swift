import SwiftUI
import MarkdownUI

struct ActionResultSheet: View {
    @ObservedObject var viewModel: ActionAgentViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var showToolDetails = false

    // Input state for two-phase flow
    @State private var numberInputValues: [String: Int] = [:]
    @State private var textInputValues: [String: String] = [:]
    @State private var selectInputValues: [String: Set<String>] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.lg) {
                // Drag handle
                HStack {
                    Spacer()
                    RoundedRectangle(cornerRadius: 3)
                        .fill(.white.opacity(0.3))
                        .frame(width: 40, height: 5)
                    Spacer()
                }
                .padding(.top, AppSpacing.sm)

                // Processing state
                if viewModel.isProcessing {
                    processingView
                }

                // Tool actions (collapsible)
                if !viewModel.toolActions.isEmpty {
                    toolActionsRow
                }

                // Input request (two-phase flow)
                if viewModel.awaitingInput {
                    inputRequestView
                }

                // Dynamic components
                if !viewModel.components.isEmpty {
                    ComponentRendererView(components: viewModel.components)
                }

                // Text explanation (streamed markdown)
                if !viewModel.textContent.isEmpty {
                    Markdown(viewModel.textContent)
                        .markdownTheme(.airshot)
                        .tint(AppColors.accentPrimary)
                        .padding(AppSpacing.cardPadding)
                        .glassBackground()
                }

                // Error state
                if let error = viewModel.errorMessage {
                    HStack(spacing: AppSpacing.sm) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundColor(AppColors.warning)
                        Text(error)
                            .font(AppTypography.body)
                            .foregroundColor(AppColors.textSecondary)
                    }
                    .padding(AppSpacing.cardPadding)
                    .glassBackground()
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            .padding(.bottom, AppSpacing.xxl)
        }
        .background(.ultraThinMaterial)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.hidden)
        .onChange(of: viewModel.awaitingInput) { awaiting in
            if awaiting {
                initializeInputDefaults()
            }
        }
    }

    // MARK: - Input Request View (Two-Phase)

    private var inputRequestView: some View {
        VStack(alignment: .leading, spacing: AppSpacing.md) {
            if let prompt = viewModel.inputPrompt {
                Text(prompt)
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textPrimary)
            }

            ForEach(viewModel.inputComponents) { component in
                inputComponentView(for: component)
            }

            Button {
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                let values = collectInputValues()
                viewModel.submitInputs(values)
            } label: {
                HStack(spacing: AppSpacing.sm) {
                    Image(systemName: "arrow.right.circle.fill")
                        .font(.system(size: 15, weight: .semibold))
                    Text("Continue")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(
                    RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                        .fill(AppColors.accentGradient)
                )
            }
            .buttonStyle(ActionResultButtonStyle())
        }
        .padding(AppSpacing.cardPadding)
        .glassBackground()
    }

    // MARK: - Input Component Router

    @ViewBuilder
    private func inputComponentView(for component: ActionComponent) -> some View {
        switch component {
        case .numberInput(let data):
            numberInputView(data)
        case .textInput(let data):
            textInputView(data)
        case .selectInput(let data):
            selectInputView(data)
        default:
            EmptyView()
        }
    }

    // MARK: - Input Component Views

    private func numberInputView(_ data: ActionComponent.NumberInputData) -> some View {
        VStack(spacing: AppSpacing.sm) {
            Text(data.label)
                .font(AppTypography.caption)
                .foregroundColor(AppColors.textSecondary)

            HStack(spacing: AppSpacing.lg) {
                Button {
                    let current = numberInputValues[data.id] ?? data.defaultValue
                    let step = data.step ?? 1
                    let minVal = data.min ?? 1
                    if current - step >= minVal {
                        numberInputValues[data.id] = current - step
                    }
                } label: {
                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(AppColors.accentPrimary)
                }

                Text("\(numberInputValues[data.id] ?? data.defaultValue)")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundColor(AppColors.textPrimary)
                    .frame(minWidth: 80)
                    .contentTransition(.numericText())
                    .animation(.spring(response: 0.2), value: numberInputValues[data.id])

                Button {
                    let current = numberInputValues[data.id] ?? data.defaultValue
                    let step = data.step ?? 1
                    let maxVal = data.max ?? 200
                    if current + step <= maxVal {
                        numberInputValues[data.id] = current + step
                    }
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(AppColors.accentPrimary)
                }
            }
        }
    }

    private func textInputView(_ data: ActionComponent.TextInputData) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.xs) {
            Text(data.label)
                .font(AppTypography.caption)
                .foregroundColor(AppColors.textSecondary)

            TextField(data.placeholder ?? "", text: Binding(
                get: { textInputValues[data.id] ?? "" },
                set: { textInputValues[data.id] = $0 }
            ))
            .font(AppTypography.body)
            .padding(AppSpacing.cardPadding)
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
    }

    private func selectInputView(_ data: ActionComponent.SelectInputData) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.sm) {
            Text(data.label)
                .font(AppTypography.caption)
                .foregroundColor(AppColors.textSecondary)

            VStack(spacing: 0) {
                ForEach(data.options) { option in
                    let isSelected = selectInputValues[data.id]?.contains(option.value) ?? false
                    Button {
                        var current = selectInputValues[data.id] ?? []
                        if data.multiSelect == true {
                            if isSelected { current.remove(option.value) }
                            else { current.insert(option.value) }
                        } else {
                            current = [option.value]
                        }
                        selectInputValues[data.id] = current
                    } label: {
                        HStack {
                            Text(option.label)
                                .font(AppTypography.body)
                                .foregroundColor(AppColors.textPrimary)
                            Spacer()
                            if isSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(AppColors.accentPrimary)
                            } else {
                                Image(systemName: "circle")
                                    .foregroundColor(AppColors.textTertiary)
                            }
                        }
                        .padding(.vertical, AppSpacing.sm)
                        .padding(.horizontal, AppSpacing.cardPadding)
                    }
                    .buttonStyle(.plain)

                    if option.id != data.options.last?.id {
                        Divider()
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
    }

    // MARK: - Input Helpers

    private func initializeInputDefaults() {
        for component in viewModel.inputComponents {
            switch component {
            case .numberInput(let data):
                if numberInputValues[data.id] == nil {
                    numberInputValues[data.id] = data.defaultValue
                }
            case .selectInput(let data):
                // Pre-select first option for single-select
                if selectInputValues[data.id] == nil, data.multiSelect != true,
                   let first = data.options.first {
                    selectInputValues[data.id] = [first.value]
                }
            default:
                break
            }
        }
    }

    private func collectInputValues() -> [String: Any] {
        var values: [String: Any] = [:]
        for component in viewModel.inputComponents {
            switch component {
            case .numberInput(let data):
                values[data.id] = numberInputValues[data.id] ?? data.defaultValue
            case .textInput(let data):
                values[data.id] = textInputValues[data.id] ?? ""
            case .selectInput(let data):
                let selected = selectInputValues[data.id] ?? []
                if data.multiSelect == true {
                    values[data.id] = Array(selected)
                } else {
                    values[data.id] = selected.first ?? ""
                }
            default:
                break
            }
        }
        return values
    }

    // MARK: - Processing View

    private var processingView: some View {
        HStack(spacing: AppSpacing.sm) {
            if let status = viewModel.agentStatus {
                ProgressView()
                    .controlSize(.mini)
                    .tint(AppColors.accentPrimary)
                Text(status)
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.accentPrimary)
            } else {
                PulsingDots()
                Text("Thinking...")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.textTertiary)
            }
            Spacer()
        }
        .padding(AppSpacing.cardPadding)
        .glassBackground()
        .animation(.easeInOut(duration: 0.2), value: viewModel.agentStatus)
    }

    // MARK: - Tool Actions (Collapsible)

    private var toolActionsRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                    showToolDetails.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Group {
                        if viewModel.toolActions.allSatisfy(\.isComplete) {
                            Image(systemName: viewModel.toolActions.allSatisfy(\.success)
                                  ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundColor(viewModel.toolActions.allSatisfy(\.success)
                                                 ? AppColors.success : AppColors.warning)
                        } else {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(AppColors.accentPrimary)
                        }
                    }
                    .font(.system(size: 12))

                    Text(toolSummaryText)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(AppColors.textSecondary)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(AppColors.textTertiary)
                        .rotationEffect(.degrees(showToolDetails ? 90 : 0))

                    Spacer()
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 10)
                .background(
                    RoundedRectangle(cornerRadius: 8)
                        .fill(AppColors.backgroundSecondary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
                )
            }
            .buttonStyle(.plain)

            if showToolDetails {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(viewModel.toolActions) { action in
                        HStack(spacing: 6) {
                            Image(systemName: action.isComplete
                                  ? (action.success ? "checkmark.circle.fill" : "xmark.circle.fill")
                                  : "circle.dotted")
                                .font(.system(size: 11))
                                .foregroundColor(action.isComplete
                                    ? (action.success ? AppColors.success : AppColors.danger)
                                    : AppColors.accentPrimary)

                            Text(action.description)
                                .font(.system(size: 12))
                                .foregroundColor(AppColors.textSecondary)

                            if let result = action.result {
                                Text("· \(result)")
                                    .font(.system(size: 11))
                                    .foregroundColor(AppColors.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
                .padding(.leading, 10)
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private var toolSummaryText: String {
        let count = viewModel.toolActions.count
        let completed = viewModel.toolActions.filter(\.isComplete).count
        if completed == count {
            if count == 1, let first = viewModel.toolActions.first {
                return first.description
            }
            return "Used \(count) tools"
        }
        if let last = viewModel.toolActions.last, !last.isComplete {
            return last.description
        }
        return "Working..."
    }
}
