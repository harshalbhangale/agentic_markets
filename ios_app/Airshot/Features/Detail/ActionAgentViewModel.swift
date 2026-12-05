import Foundation
import Supabase

@MainActor
final class ActionAgentViewModel: ObservableObject {
    @Published var components: [ActionComponent] = []
    @Published var textContent: String = ""
    @Published var isProcessing: Bool = false
    @Published var agentStatus: String?
    @Published var toolActions: [ToolAction] = []
    @Published var errorMessage: String?

    // Two-phase input state
    @Published var inputComponents: [ActionComponent] = []
    @Published var inputPrompt: String?
    @Published var awaitingInput: Bool = false

    private var streamTask: Task<Void, Never>?
    private var conversationId: String?
    private var currentActionType: String?
    private var currentScreenshot: Screenshot?

    func executeAction(type: String, screenshot: Screenshot) {
        // Reset all state
        components = []
        textContent = ""
        isProcessing = true
        agentStatus = nil
        toolActions = []
        errorMessage = nil
        inputComponents = []
        inputPrompt = nil
        awaitingInput = false
        conversationId = nil
        currentActionType = type
        currentScreenshot = screenshot

        streamTask = Task {
            await streamActionResponse(actionType: type, screenshot: screenshot)
        }
    }

    func submitInputs(_ values: [String: Any]) {
        guard let actionType = currentActionType,
              let screenshot = currentScreenshot,
              let convId = conversationId else { return }

        awaitingInput = false
        inputComponents = []
        inputPrompt = nil
        isProcessing = true
        agentStatus = nil

        streamTask = Task {
            await streamActionResponse(
                actionType: actionType,
                screenshot: screenshot,
                conversationId: convId,
                userInputs: values
            )
        }
    }

    func cancel() {
        streamTask?.cancel()
        streamTask = nil
        isProcessing = false
        agentStatus = nil
    }

    // MARK: - SSE Streaming

    private func streamActionResponse(
        actionType: String,
        screenshot: Screenshot,
        conversationId: String? = nil,
        userInputs: [String: Any]? = nil
    ) async {
        let url = Config.supabaseURL.appendingPathComponent("functions/v1/action-agent")

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Config.supabaseAnonKey, forHTTPHeaderField: "apikey")

        // Get auth token
        do {
            let accessToken = try await getValidAccessToken()
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        } catch {
            errorMessage = "Your session expired. Please sign in again."
            isProcessing = false
            return
        }

        // Build request body
        let screenshotPayload: [String: Any] = [
            "id": screenshot.id.uuidString,
            "title": screenshot.title ?? "",
            "category": screenshot.category ?? "",
            "summary": screenshot.summary ?? "",
            "extracted_data": encodeExtractedData(screenshot.extractedData),
            "source_url": screenshot.sourceUrl ?? ""
        ]

        var body: [String: Any] = [
            "action_type": actionType,
            "screenshot": screenshotPayload
        ]
        if let conversationId {
            body["conversation_id"] = conversationId
        }
        if let userInputs {
            body["user_inputs"] = userInputs
        }

        guard let jsonData = try? JSONSerialization.data(withJSONObject: body) else {
            errorMessage = "Failed to encode request."
            isProcessing = false
            return
        }
        request.httpBody = jsonData

        do {
            let initialResult = try await URLSession.shared.bytes(for: request)
            var bytes = initialResult.0

            guard let httpResponse = initialResult.1 as? HTTPURLResponse else {
                errorMessage = "Something went wrong. Please try again."
                isProcessing = false
                return
            }

            var effectiveStatusCode = httpResponse.statusCode

            // Auth recovery retry for expired tokens
            if effectiveStatusCode == 401 {
                do {
                    let refreshed = try await SupabaseManager.shared.client.auth.refreshSession()
                    request.setValue("Bearer \(refreshed.accessToken)", forHTTPHeaderField: "Authorization")

                    let retryResult = try await URLSession.shared.bytes(for: request)
                    bytes = retryResult.0

                    guard let retryResponse = retryResult.1 as? HTTPURLResponse else {
                        errorMessage = "Something went wrong. Please try again."
                        isProcessing = false
                        return
                    }
                    effectiveStatusCode = retryResponse.statusCode
                } catch {
                    errorMessage = "Couldn't connect right now. Please try again."
                    isProcessing = false
                    return
                }
            }

            guard effectiveStatusCode == 200 else {
                errorMessage = "Something went wrong (HTTP \(effectiveStatusCode)). Please try again."
                isProcessing = false
                return
            }

            var fullText = ""
            var currentToolActions: [ToolAction] = []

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
                    if let pendingIndex = currentToolActions.lastIndex(where: { !$0.isComplete }) {
                        currentToolActions[pendingIndex] = ToolAction(
                            tool: tool,
                            description: description,
                            result: nil,
                            isComplete: false,
                            success: true
                        )
                    } else {
                        currentToolActions.append(ToolAction(tool: tool, description: description))
                    }
                    toolActions = currentToolActions

                case "tool_end":
                    let summary = event["summary"] as? String
                    let success = event["success"] as? Bool ?? true
                    if !currentToolActions.isEmpty {
                        currentToolActions[currentToolActions.count - 1] = ToolAction(
                            tool: currentToolActions[currentToolActions.count - 1].tool,
                            description: currentToolActions[currentToolActions.count - 1].description,
                            result: summary,
                            isComplete: true,
                            success: success
                        )
                        toolActions = currentToolActions
                    }

                case "text":
                    if let content = event["content"] as? String {
                        fullText += content
                        textContent = fullText
                    }
                    agentStatus = nil

                case "components":
                    if let componentsArray = event["components"] as? [[String: Any]] {
                        parseComponents(componentsArray)
                    }

                case "input_required":
                    if let prompt = event["prompt"] as? String {
                        inputPrompt = prompt
                    }
                    if let convId = event["conversation_id"] as? String {
                        self.conversationId = convId
                    }
                    if let inputArray = event["components"] as? [[String: Any]] {
                        parseInputComponents(inputArray)
                    }
                    // Clear reasoning text so input form shows cleanly
                    fullText = ""
                    textContent = ""
                    awaitingInput = true
                    isProcessing = false
                    agentStatus = nil

                case "error":
                    let msg = event["message"] as? String ?? "Unknown error"
                    if fullText.isEmpty {
                        errorMessage = msg
                    }

                case "done":
                    // Finalize any incomplete tool actions
                    if currentToolActions.contains(where: { !$0.isComplete }) {
                        currentToolActions = currentToolActions.map { action in
                            if action.isComplete { return action }
                            return ToolAction(
                                tool: action.tool,
                                description: action.description,
                                result: action.result,
                                isComplete: true,
                                success: action.success
                            )
                        }
                        toolActions = currentToolActions
                    }
                    break

                default:
                    break
                }
            }

            if fullText.isEmpty && components.isEmpty && errorMessage == nil && !awaitingInput {
                errorMessage = "No results generated. Please try again."
            }

        } catch {
            if !Task.isCancelled {
                if textContent.isEmpty && components.isEmpty {
                    print("Action agent error: \(error)")
                    errorMessage = "Connection error. Please try again."
                }
            }
        }

        if !awaitingInput {
            isProcessing = false
            agentStatus = nil
        }
    }

    // MARK: - Helpers

    private func getValidAccessToken() async throws -> String {
        do {
            let refreshed = try await SupabaseManager.shared.client.auth.refreshSession()
            return refreshed.accessToken
        } catch {
            let session = try await SupabaseManager.shared.client.auth.session
            return session.accessToken
        }
    }

    private func parseComponents(_ rawComponents: [[String: Any]]) {
        do {
            let jsonData = try JSONSerialization.data(withJSONObject: rawComponents)
            let decoded = try JSONDecoder().decode([ActionComponent].self, from: jsonData)
            components = decoded
        } catch {
            print("Failed to decode components: \(error)")
        }
    }

    private func parseInputComponents(_ rawComponents: [[String: Any]]) {
        do {
            let jsonData = try JSONSerialization.data(withJSONObject: rawComponents)
            let decoded = try JSONDecoder().decode([ActionComponent].self, from: jsonData)
            inputComponents = decoded
        } catch {
            print("Failed to decode input components: \(error)")
        }
    }

    private func encodeExtractedData(_ data: [String: AnyCodable]?) -> [String: Any] {
        guard let data else { return [:] }
        var result: [String: Any] = [:]
        for (key, value) in data {
            result[key] = anyCodableToAny(value)
        }
        return result
    }

    private func anyCodableToAny(_ value: AnyCodable) -> Any {
        switch value {
        case .string(let v): return v
        case .int(let v): return v
        case .double(let v): return v
        case .bool(let v): return v
        case .array(let v): return v.map { anyCodableToAny($0) }
        case .dictionary(let v):
            var dict: [String: Any] = [:]
            for (k, val) in v { dict[k] = anyCodableToAny(val) }
            return dict
        case .null: return NSNull()
        }
    }
}
