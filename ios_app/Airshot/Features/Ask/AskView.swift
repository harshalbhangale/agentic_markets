import SwiftUI
import MarkdownUI

struct AskView: View {
    @StateObject private var viewModel = AskViewModel()
    @FocusState private var isInputFocused: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                AppColors.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    if viewModel.messages.isEmpty {
                        welcomeState
                    } else {
                        chatMessages
                    }
                    inputBar
                }
            }
            .navigationTitle("Ask")
            .toolbar {
                if !viewModel.messages.isEmpty {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            viewModel.clearChat()
                        } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .foregroundColor(AppColors.textSecondary)
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .askFollowUp)) { notification in
            if let suggestion = notification.object as? String {
                viewModel.sendMessage(suggestion)
            }
        }
    }

    // MARK: - Welcome State

    private var welcomeState: some View {
        VStack {
            Spacer()
            VStack(spacing: AppSpacing.xl) {
                ThinkingOrb()
                    .frame(width: 64, height: 64)

                Text("Ask anything about\nyour screenshots")
                    .font(AppTypography.title2)
                    .foregroundColor(AppColors.textPrimary)
                    .multilineTextAlignment(.center)

                Text("I can search, track prices,\ncreate automations, and more.")
                    .font(AppTypography.body)
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)

                VStack(spacing: AppSpacing.sm) {
                    HStack(spacing: AppSpacing.sm) {
                        suggestionChip(icon: "chart.bar", text: "Summarize my week") {
                            viewModel.sendMessage("Summarize my week in screenshots")
                        }
                        suggestionChip(icon: "bag", text: "My products") {
                            viewModel.sendMessage("What products have I saved?")
                        }
                    }
                    HStack(spacing: AppSpacing.sm) {
                        suggestionChip(icon: "airplane", text: "Upcoming travel") {
                            viewModel.sendMessage("Do I have any upcoming flights or travel?")
                        }
                        suggestionChip(icon: "fork.knife", text: "Find recipe") {
                            viewModel.sendMessage("Find the recipe I screenshotted")
                        }
                    }
                }
            }
            .padding(.horizontal, AppSpacing.lg)
            Spacer()
        }
    }

    private func suggestionChip(icon: String, text: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(AppColors.accentPrimary)
                Text(text)
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.textSecondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .fill(AppColors.backgroundSecondary)
            )
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                    .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
            )
        }
        .buttonStyle(ChipButtonStyle())
    }

    // MARK: - Chat Messages

    private var chatMessages: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(viewModel.messages) { message in
                        ChatBubble(message: message)
                            .id(message.id)
                    }

                    // Inline thinking / tool indicator (replaces AgentStatusCard)
                    if viewModel.isThinking || viewModel.currentToolAction != nil {
                        thinkingRow
                            .id("thinking")
                    }
                }
                .padding(.top, AppSpacing.md)
                .padding(.bottom, AppSpacing.lg)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: viewModel.messages.count) {
                withAnimation {
                    proxy.scrollTo(viewModel.messages.last?.id, anchor: .bottom)
                }
            }
            .onChange(of: viewModel.messages.last?.content) {
                if viewModel.messages.last?.isStreaming == true {
                    proxy.scrollTo(viewModel.messages.last?.id, anchor: .bottom)
                }
            }
            .onChange(of: viewModel.isThinking) {
                if viewModel.isThinking {
                    withAnimation { proxy.scrollTo("thinking", anchor: .bottom) }
                }
            }
            .onChange(of: viewModel.currentToolAction) {
                if viewModel.currentToolAction != nil {
                    withAnimation { proxy.scrollTo("thinking", anchor: .bottom) }
                }
            }
        }
    }

    // MARK: - Thinking Row

    private var thinkingRow: some View {
        HStack(spacing: 8) {
            if viewModel.currentToolAction != nil {
                ProgressView()
                    .controlSize(.mini)
                    .tint(AppColors.accentPrimary)
                Text(viewModel.currentToolAction ?? "")
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.accentPrimary)
            } else {
                PulsingDots()
                Text(viewModel.agentStatus ?? "Thinking...")
                    .font(AppTypography.caption)
                    .foregroundColor(AppColors.textTertiary)
            }
            Spacer()
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .animation(.easeInOut(duration: 0.2), value: viewModel.currentToolAction)
        .animation(.easeInOut(duration: 0.2), value: viewModel.agentStatus)
    }

    // MARK: - Input Bar

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: AppSpacing.sm) {
            TextField("Ask about your screenshots...", text: $viewModel.inputText, axis: .vertical)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
                .lineLimit(1...5)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 22)
                        .fill(AppColors.backgroundSecondary)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 22)
                        .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
                )
                .focused($isInputFocused)
                .submitLabel(.send)
                .onSubmit {
                    viewModel.sendMessage(viewModel.inputText)
                }

            Button {
                viewModel.sendMessage(viewModel.inputText)
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(
                        viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? AnyShapeStyle(AppColors.textTertiary)
                        : AnyShapeStyle(.white)
                    )
                    .frame(width: 32, height: 32)
                    .background(
                        Circle()
                            .fill(
                                viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? AppColors.backgroundTertiary
                                    : AppColors.accentPrimary
                            )
                    )
            }
            .disabled(viewModel.inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || viewModel.isThinking)
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, AppSpacing.sm)
        .background {
            Rectangle()
                .fill(AppColors.background)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(AppColors.separator.opacity(0.25))
                        .frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }
}

// MARK: - Chat Bubble

struct ChatBubble: View {
    let message: LocalChatMessage
    @State private var showToolDetails = false

    var body: some View {
        if message.role == "user" {
            userMessage
        } else if !message.content.isEmpty || !message.toolActions.isEmpty || !message.widgets.isEmpty || !message.components.isEmpty {
            assistantMessage
        }
        // Empty streaming messages with no tool actions are hidden —
        // the thinking row in the parent view handles that state.
    }

    // MARK: - User Message

    private var userMessage: some View {
        HStack {
            Spacer(minLength: 60)
            Text(message.content)
                .font(AppTypography.body)
                .foregroundColor(AppColors.textPrimary)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 20)
                        .fill(AppColors.backgroundSecondary)
                )
        }
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, 6)
    }

    // MARK: - Assistant Message

    private var assistantMessage: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Collapsible tool actions
            if !message.toolActions.isEmpty {
                toolActionsRow
            }

            if !message.widgets.isEmpty {
                VStack(spacing: AppSpacing.sm) {
                    ForEach(message.widgets) { widget in
                        AskRichWidgetCard(widget: widget)
                    }
                }
            }

            // A2UI rich components
            if !message.components.isEmpty {
                ComponentRendererView(components: message.components)
            }

            // Text content — always use full Markdown rendering (even while streaming)
            if !message.content.isEmpty {
                Markdown(message.content)
                    .markdownTheme(.airshot)
                    .tint(AppColors.accentPrimary)
            }

            // Follow-up suggestion chips
            if !message.suggestions.isEmpty && !message.isStreaming {
                followUpChips
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, AppSpacing.lg)
        .padding(.vertical, 6)
    }

    // MARK: - Follow-Up Chips

    private var followUpChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(message.suggestions, id: \.self) { suggestion in
                    Button {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        NotificationCenter.default.post(name: .askFollowUp, object: suggestion)
                    } label: {
                        Text(suggestion)
                            .font(AppTypography.caption.weight(.medium))
                            .foregroundColor(AppColors.accentPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(
                                Capsule().fill(AppColors.accentPrimary.opacity(0.1))
                            )
                            .overlay(
                                Capsule().stroke(AppColors.accentPrimary.opacity(0.25), lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.top, 4)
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
                        if message.toolActions.allSatisfy(\.isComplete) {
                            Image(systemName: message.toolActions.allSatisfy(\.success)
                                  ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                                .foregroundColor(message.toolActions.allSatisfy(\.success)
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
                    ForEach(message.toolActions) { action in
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
        let count = message.toolActions.count
        let completed = message.toolActions.filter(\.isComplete).count
        if completed == count {
            if count == 1, let first = message.toolActions.first {
                return first.description
            }
            return "Used \(count) tools"
        }
        if let last = message.toolActions.last, !last.isComplete {
            return last.description
        }
        return "Working..."
    }

}

// MARK: - Ask Widgets

private struct AskRichWidgetCard: View {
    let widget: AskWidget
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: iconForWidget(widget.type))
                    .font(.system(size: 12, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundColor(AppColors.accentPrimary)
                Text(widget.title)
                    .font(AppTypography.caption.weight(.semibold))
                    .foregroundColor(AppColors.textPrimary)
                Spacer()
            }

            if let subtitle = widget.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textSecondary)
            }

            if !widget.items.isEmpty {
                VStack(spacing: 8) {
                    ForEach(widget.items.prefix(5)) { item in
                        AskWidgetItemRow(item: item) { urlString in
                            guard let url = URL(string: urlString) else { return }
                            openURL(url)
                        }
                    }
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .fill(AppColors.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.smallCornerRadius)
                .stroke(AppColors.separator.opacity(0.35), lineWidth: 0.5)
        )
    }

    private func iconForWidget(_ type: String) -> String {
        switch type {
        case "screenshot_results":
            return "photo.stack"
        case "web_results":
            return "globe"
        case "screenshot_detail":
            return "doc.text.magnifyingglass"
        case "action_result":
            return "checkmark.seal"
        default:
            return "sparkles.rectangle.stack"
        }
    }
}

private struct AskWidgetItemRow: View {
    let item: AskWidgetItem
    let onOpenURL: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 6) {
                if let category = item.category, !category.isEmpty {
                    Text(category.capitalized)
                        .font(AppTypography.caption2.weight(.semibold))
                        .foregroundColor(AppColors.accentPrimary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(AppColors.accentPrimary.opacity(0.15))
                        )
                }
                Text(item.title)
                    .font(AppTypography.caption.weight(.medium))
                    .foregroundColor(AppColors.textPrimary)
                    .lineLimit(2)
                Spacer(minLength: 0)
                if let url = item.url, !url.isEmpty {
                    Button {
                        onOpenURL(url)
                    } label: {
                        Image(systemName: "arrow.up.right.square")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(AppColors.accentPrimary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if let subtitle = item.subtitle, !subtitle.isEmpty {
                Text(subtitle)
                    .font(AppTypography.caption2)
                    .foregroundColor(AppColors.textSecondary)
                    .lineLimit(2)
            }

            if !item.chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(item.chips, id: \.self) { chip in
                            Text(chip)
                                .font(AppTypography.caption2.weight(.medium))
                                .foregroundColor(AppColors.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    Capsule()
                                        .fill(AppColors.backgroundTertiary)
                                )
                        }
                    }
                }
            }
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Pulsing Dots

struct PulsingDots: View {
    @State private var phase = 0
    let timer = Timer.publish(every: 0.4, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { i in
                Circle()
                    .fill(AppColors.accentPrimary)
                    .frame(width: 5, height: 5)
                    .scaleEffect(phase == i ? 1.0 : 0.5)
                    .opacity(phase == i ? 1.0 : 0.35)
            }
        }
        .onReceive(timer) { _ in
            withAnimation(.easeInOut(duration: 0.3)) {
                phase = (phase + 1) % 3
            }
        }
    }
}

// MARK: - Airshot MarkdownUI Theme

extension Theme {
    static let airshot = Theme()
        .text {
            ForegroundColor(Color(UIColor.label))
            FontSize(15)
        }
        .code {
            FontFamilyVariant(.monospaced)
            FontSize(.em(0.85))
            ForegroundColor(Color("AccentPrimary"))
            BackgroundColor(Color("AccentPrimary").opacity(0.1))
        }
        .link {
            ForegroundColor(Color("AccentPrimary"))
        }
        .strong {
            FontWeight(.semibold)
        }
        .heading1 { configuration in
            configuration.label
                .markdownTextStyle {
                    FontWeight(.bold)
                    FontSize(22)
                    ForegroundColor(Color(UIColor.label))
                }
                .markdownMargin(top: 16, bottom: 8)
        }
        .heading2 { configuration in
            configuration.label
                .markdownTextStyle {
                    FontWeight(.bold)
                    FontSize(19)
                    ForegroundColor(Color(UIColor.label))
                }
                .markdownMargin(top: 14, bottom: 6)
        }
        .heading3 { configuration in
            configuration.label
                .markdownTextStyle {
                    FontWeight(.semibold)
                    FontSize(17)
                    ForegroundColor(Color(UIColor.label))
                }
                .markdownMargin(top: 12, bottom: 4)
        }
        .paragraph { configuration in
            configuration.label
                .relativeLineSpacing(.em(0.2))
                .markdownMargin(top: 0, bottom: 10)
        }
        .listItem { configuration in
            configuration.label
                .markdownMargin(top: .em(0.15))
        }
        .blockquote { configuration in
            HStack(spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color("AccentPrimary").opacity(0.5))
                    .frame(width: 3)
                configuration.label
                    .markdownTextStyle {
                        FontStyle(.italic)
                        ForegroundColor(Color(UIColor.secondaryLabel))
                    }
                    .padding(.leading, 10)
            }
            .markdownMargin(top: 8, bottom: 8)
        }
        .codeBlock { configuration in
            configuration.label
                .markdownTextStyle {
                    FontFamilyVariant(.monospaced)
                    FontSize(.em(0.82))
                }
                .padding(12)
                .background(Color(UIColor.tertiarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .markdownMargin(top: 8, bottom: 8)
        }
}

// MARK: - Notification Names

extension Notification.Name {
    static let askFollowUp = Notification.Name("askFollowUp")
}

// MARK: - Button Style

private struct ChipButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}
