import Foundation
import Supabase

struct LocalChatMessage: Identifiable {
    let id = UUID()
    let role: String
    var content: String
    var toolActions: [ToolAction] = []
    var widgets: [AskWidget] = []
    var components: [ActionComponent] = []
    var suggestions: [String] = []
    var isStreaming: Bool = false
}

struct ToolAction: Identifiable {
    let id = UUID()
    let tool: String
    let description: String
    var result: String?
    var isComplete: Bool = false
    var success: Bool = true
}

struct AskWidget: Identifiable {
    let id: UUID
    let type: String
    let title: String
    let subtitle: String?
    let items: [AskWidgetItem]

    init(
        id: UUID = UUID(),
        type: String,
        title: String,
        subtitle: String? = nil,
        items: [AskWidgetItem] = []
    ) {
        self.id = id
        self.type = type
        self.title = title
        self.subtitle = subtitle
        self.items = items
    }
}

struct AskWidgetItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String?
    let category: String?
    let chips: [String]
    let url: String?
}

@MainActor
final class AskViewModel: ObservableObject {
    @Published var messages: [LocalChatMessage] = []
    @Published var inputText = ""
    @Published var isThinking = false
    @Published var currentToolAction: String?
    @Published var agentStatus: String?

    private var streamTask: Task<Void, Never>?

    func sendMessage(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        inputText = ""
        messages.append(LocalChatMessage(role: "user", content: trimmed))
        isThinking = true
        currentToolAction = nil
        agentStatus = nil

        streamTask = Task {
            await streamResponse(message: trimmed)
        }
    }

    func clearChat() {
        streamTask?.cancel()
        streamTask = nil
        messages = []
        isThinking = false
        currentToolAction = nil
        agentStatus = nil
    }


    private func streamResponse(message: String) async {
        let url = Config.supabaseURL.appendingPathComponent("functions/v1/ask-screenshots")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Config.supabaseAnonKey, forHTTPHeaderField: "apikey")

        // Get auth token (fallback to refresh if needed)
        do {
            let accessToken = try await getValidAccessToken()
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        } catch {
            messages.append(LocalChatMessage(role: "assistant", content: "Couldn't connect right now. Please try again."))
            isThinking = false
            return
        }

        // Build conversation history
        let history = messages.dropLast().filter { $0.role == "user" || $0.role == "assistant" }
            .map { ["role": $0.role, "content": $0.content] }

        let body: [String: Any] = [
            "message": message,
            "conversation_history": history
        ]

        guard let jsonData = try? JSONSerialization.data(withJSONObject: body) else {
            messages.append(LocalChatMessage(role: "assistant", content: "Failed to encode request."))
            isThinking = false
            return
        }
        request.httpBody = jsonData

        // Add empty assistant message for streaming
        let assistantIndex = messages.count
        messages.append(LocalChatMessage(role: "assistant", content: "", isStreaming: true))

        do {
            let initialResult = try await URLSession.shared.bytes(for: request)
            var bytes = initialResult.0

            guard let httpResponse = initialResult.1 as? HTTPURLResponse else {
                messages[assistantIndex].content = "Sorry, something went wrong. Please try again."
                messages[assistantIndex].isStreaming = false
                isThinking = false
                return
            }

            var effectiveStatusCode = httpResponse.statusCode

            // One-time auth recovery retry for expired/revoked access tokens.
            if effectiveStatusCode == 401 {
                do {
                    let refreshed = try await SupabaseManager.shared.client.auth.refreshSession()
                    request.setValue("Bearer \(refreshed.accessToken)", forHTTPHeaderField: "Authorization")

                    let retryResult = try await URLSession.shared.bytes(for: request)
                    bytes = retryResult.0

                    guard let retryResponse = retryResult.1 as? HTTPURLResponse else {
                        messages[assistantIndex].content = "Sorry, something went wrong. Please try again."
                        messages[assistantIndex].isStreaming = false
                        isThinking = false
                        return
                    }
                    effectiveStatusCode = retryResponse.statusCode
                } catch {
                    messages[assistantIndex].content = "Couldn't connect right now. Please try again."
                    messages[assistantIndex].isStreaming = false
                    isThinking = false
                    return
                }
            }

            guard effectiveStatusCode == 200 else {
                if effectiveStatusCode == 401 {
                    messages[assistantIndex].content = "Your session expired. Please try again."
                } else {
                    messages[assistantIndex].content = "Sorry, something went wrong (HTTP \(effectiveStatusCode)). Please try again."
                }
                messages[assistantIndex].isStreaming = false
                isThinking = false
                return
            }

            var fullText = ""
            var toolActions: [ToolAction] = []

            for try await line in bytes.lines {
                if Task.isCancelled { break }

                guard line.hasPrefix("data: ") else { continue }
                let jsonStr = String(line.dropFirst(6))

                guard let data = jsonStr.data(using: .utf8),
                      let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let type = event["type"] as? String else { continue }

                switch type {
                case "status":
                    if let content = event["content"] as? String {
                        agentStatus = content
                    }

                case "tool_start":
                    let description = event["description"] as? String ?? "Working..."
                    let tool = event["tool"] as? String ?? "unknown"
                    currentToolAction = description
                    if let pendingIndex = toolActions.lastIndex(where: { !$0.isComplete }) {
                        // Some backends emit multiple tool_start events for one tool call.
                        // Update the pending action instead of creating a duplicate.
                        toolActions[pendingIndex].result = nil
                        toolActions[pendingIndex].success = true
                        toolActions[pendingIndex].isComplete = false
                        toolActions[pendingIndex] = ToolAction(
                            tool: tool,
                            description: description,
                            result: nil,
                            isComplete: false,
                            success: true
                        )
                    } else {
                        toolActions.append(ToolAction(tool: tool, description: description))
                    }
                    messages[assistantIndex].toolActions = toolActions

                case "tool_end":
                    let summary = event["summary"] as? String
                    let success = event["success"] as? Bool ?? true
                    if !toolActions.isEmpty {
                        toolActions[toolActions.count - 1].result = summary
                        toolActions[toolActions.count - 1].isComplete = true
                        toolActions[toolActions.count - 1].success = success
                        messages[assistantIndex].toolActions = toolActions
                    }
                    currentToolAction = nil

                case "text":
                    if let content = event["content"] as? String {
                        fullText += content
                        messages[assistantIndex].content = fullText
                    }
                    isThinking = false
                    agentStatus = nil

                case "widget":
                    if let widgetData = event["widget"] as? [String: Any],
                       let widget = parseWidget(widgetData) {
                        messages[assistantIndex].widgets.append(widget)
                    }

                case "components":
                    if let componentsArray = event["components"] as? [[String: Any]] {
                        do {
                            let jsonData = try JSONSerialization.data(withJSONObject: componentsArray)
                            let decoded = try JSONDecoder().decode([ActionComponent].self, from: jsonData)
                            messages[assistantIndex].components.append(contentsOf: decoded)
                        } catch {
                            print("Failed to decode Ask components: \(error)")
                        }
                    }

                case "suggestions":
                    if let sugArray = event["suggestions"] as? [String] {
                        messages[assistantIndex].suggestions = sugArray
                    }

                case "error":
                    let errorMsg = event["message"] as? String ?? "Unknown error"
                    if fullText.isEmpty {
                        messages[assistantIndex].content = "Sorry, an error occurred: \(errorMsg)"
                    }

                case "done":
                    // Ensure the UI never remains in a perpetual "working" state.
                    if toolActions.contains(where: { !$0.isComplete }) {
                        toolActions = toolActions.map { action in
                            if action.isComplete { return action }
                            return ToolAction(
                                tool: action.tool,
                                description: action.description,
                                result: action.result,
                                isComplete: true,
                                success: action.success
                            )
                        }
                        messages[assistantIndex].toolActions = toolActions
                    }
                    currentToolAction = nil
                    break

                // Legacy event support
                case "thinking":
                    if let content = event["content"] as? String {
                        agentStatus = content
                    }
                case "tool_call":
                    let description = event["description"] as? String ?? "Working..."
                    let tool = event["tool"] as? String ?? "unknown"
                    currentToolAction = description
                    if let pendingIndex = toolActions.lastIndex(where: { !$0.isComplete }) {
                        toolActions[pendingIndex].result = nil
                        toolActions[pendingIndex].success = true
                        toolActions[pendingIndex].isComplete = false
                        toolActions[pendingIndex] = ToolAction(
                            tool: tool,
                            description: description,
                            result: nil,
                            isComplete: false,
                            success: true
                        )
                    } else {
                        toolActions.append(ToolAction(tool: tool, description: description))
                    }
                    messages[assistantIndex].toolActions = toolActions
                case "tool_result":
                    let summary = event["summary"] as? String
                    if !toolActions.isEmpty {
                        toolActions[toolActions.count - 1].result = summary
                        toolActions[toolActions.count - 1].isComplete = true
                        messages[assistantIndex].toolActions = toolActions
                    }
                    currentToolAction = nil

                default:
                    break
                }
            }

            if fullText.isEmpty && messages[assistantIndex].content.isEmpty {
                messages[assistantIndex].content = "I couldn't generate a response. Please try again."
            }

            if toolActions.contains(where: { !$0.isComplete }) {
                toolActions = toolActions.map { action in
                    if action.isComplete { return action }
                    return ToolAction(
                        tool: action.tool,
                        description: action.description,
                        result: action.result,
                        isComplete: true,
                        success: action.success
                    )
                }
                messages[assistantIndex].toolActions = toolActions
            }

            messages[assistantIndex].isStreaming = false

        } catch {
            if !Task.isCancelled {
                if messages.indices.contains(assistantIndex) {
                    if messages[assistantIndex].content.isEmpty {
                        messages[assistantIndex].content = "Connection error. Please try again."
                    }
                    messages[assistantIndex].isStreaming = false
                }
            }
        }

        isThinking = false
        currentToolAction = nil
        agentStatus = nil
    }

    private func getValidAccessToken() async throws -> String {
        // Always refresh to guarantee a non-expired token —
        // the Supabase gateway rejects expired JWTs before
        // the edge function code runs.
        do {
            let refreshed = try await SupabaseManager.shared.client.auth.refreshSession()
            return refreshed.accessToken
        } catch {
            // If refresh fails, fall back to current session token
            let session = try await SupabaseManager.shared.client.auth.session
            return session.accessToken
        }
    }

    private func parseWidget(_ data: [String: Any]) -> AskWidget? {
        guard
            let type = data["type"] as? String,
            let title = data["title"] as? String
        else {
            return nil
        }

        let subtitle = data["subtitle"] as? String
        let id = parseWidgetID(data["id"])
        let rawItems = data["items"] as? [[String: Any]] ?? []
        let items = rawItems.enumerated().compactMap { parseWidgetItem(indexedItem: $0) }
        return AskWidget(id: id, type: type, title: title, subtitle: subtitle, items: items)
    }

    private func parseWidgetID(_ rawValue: Any?) -> UUID {
        if let idString = rawValue as? String, let uuid = UUID(uuidString: idString) {
            return uuid
        }
        return UUID()
    }

    private func parseWidgetItem(indexedItem: (offset: Int, element: [String: Any])) -> AskWidgetItem? {
        let data = indexedItem.element
        guard let title = data["title"] as? String else { return nil }
        let id = (data["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedID: String
        if let id, !id.isEmpty {
            resolvedID = id
        } else {
            resolvedID = "\(indexedItem.offset)-\(title)"
        }
        let chips = (data["chips"] as? [String]) ?? []

        return AskWidgetItem(
            id: resolvedID,
            title: title,
            subtitle: data["subtitle"] as? String,
            category: data["category"] as? String,
            chips: chips,
            url: data["url"] as? String
        )
    }
}
