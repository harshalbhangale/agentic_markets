import express, { type Response } from "express";
import { randomUUID } from "node:crypto";
import { config } from "../config.js";
import { pool } from "../db.js";
import { requireUser, type AuthedRequest } from "../auth.js";
import { safeFetch } from "../safeFetch.js";

// Port of supabase/functions/action-agent/index.ts.
// Routes are mounted by the lead at /v1, so the endpoint is POST /v1/action-agent.

const router = express.Router();

// The source used this model string. Kept as-is so behavior is unchanged in the port.
const MODEL = "claude-sonnet-4-5-20250929";
const ANTHROPIC_URL = "https://api.anthropic.com/v1/messages";
const ANTHROPIC_VERSION = "2023-06-01";
const MAX_ITERATIONS = 8;
const CONVERSATION_TTL_MS = 5 * 60 * 1000; // 5 minutes

// ─── Minimal Anthropic wire types (plain fetch, no SDK) ──────────

type JsonObject = Record<string, any>;

interface ContentBlock {
  type: string;
  [key: string]: any;
}

interface Message {
  role: "user" | "assistant";
  content: string | ContentBlock[];
}

interface ToolDefinition {
  name: string;
  description: string;
  input_schema: JsonObject;
}

// ─── Conversation State (in-memory, for two-phase input flow) ─────

interface ConversationState {
  userId: string;
  messages: Message[];
  screenshot: JsonObject;
  actionType: string;
  toolCallId: string; // The tool_use_id for request_user_input
  createdAt: number;
}

const conversations = new Map<string, ConversationState>();

function cleanupConversations() {
  const now = Date.now();
  for (const [id, state] of conversations) {
    if (now - state.createdAt > CONVERSATION_TTL_MS) {
      conversations.delete(id);
    }
  }
}

// ─── Tool Definitions ────────────────────────────────────────

const tools: ToolDefinition[] = [
  {
    name: "web_search",
    description:
      "Search the internet using Brave Search. Use this to find current prices, store availability, directions, reviews, or any real-time information needed to fulfill the action.",
    input_schema: {
      type: "object" as const,
      properties: {
        query: {
          type: "string",
          description: "The search query",
        },
      },
      required: ["query"],
    },
  },
  {
    name: "web_fetch",
    description:
      "Fetch and read the text content of a webpage. Use this to get details from a URL found in a screenshot or search result.",
    input_schema: {
      type: "object" as const,
      properties: {
        url: {
          type: "string",
          description: "The URL to fetch",
        },
      },
      required: ["url"],
    },
  },
  {
    name: "request_user_input",
    description: `Request input from the user before processing. Use this when you need parameters like target servings, preferences, quantities, or filters before you can complete the action. The user will fill in the inputs and you will receive their responses.

Input component types:
- number_input: Stepper for quantities. Props: id (string), label (string), default_value (number), min? (number), max? (number), step? (number)
- text_input: Free text field. Props: id (string), label (string), placeholder? (string)
- select_input: Single or multi-select. Props: id (string), label (string), options (array of {label, value}), multi_select? (boolean)`,
    input_schema: {
      type: "object" as const,
      properties: {
        prompt: {
          type: "string",
          description:
            "Brief text explaining what you need from the user",
        },
        components: {
          type: "array",
          description: "Input components for the user to fill in",
          items: {
            type: "object",
            properties: {
              type: {
                type: "string",
                enum: ["number_input", "text_input", "select_input"],
              },
              id: { type: "string", description: "Unique identifier for this input" },
              label: { type: "string", description: "Label shown to the user" },
              default_value: { description: "Default value for number inputs" },
              min: { type: "number" },
              max: { type: "number" },
              step: { type: "number" },
              placeholder: { type: "string" },
              options: {
                type: "array",
                items: {
                  type: "object",
                  properties: {
                    label: { type: "string" },
                    value: { type: "string" },
                  },
                },
              },
              multi_select: { type: "boolean" },
            },
            required: ["type", "id", "label"],
          },
        },
      },
      required: ["prompt", "components"],
    },
  },
  {
    name: "respond_with_ui",
    description: `Return structured UI components to display to the user. Call this tool ONCE at the end of your processing to provide rich, interactive results. You MUST call this tool in every final response.

IMPORTANT: Each component is a FLAT JSON object — all properties sit at the top level alongside "type". Do NOT nest properties inside a "props" sub-object.

Component types available (properties go at top level, not nested):
- header: {"type":"header","text":"Section Title","icon":"cart"}
- text: {"type":"text","text":"Paragraph content","style":"body"} (style: "body" | "caption" | "bold")
- checklist: {"type":"checklist","items":[{"label":"Item","checked":false,"subtitle":"optional"}]}
- data_card: {"type":"data_card","title":"Card Title","rows":[{"label":"Key","value":"Val","icon":"star"}]}
- link_button: {"type":"link_button","text":"Open","url":"https://...","icon":"link"}
- action_button: {"type":"action_button","text":"Do Something","action_type":"buy","icon":"cart"}
- tip: {"type":"tip","text":"Helpful note","icon":"lightbulb"}
- divider: {"type":"divider"}
- comparison_table: {"type":"comparison_table","headers":["A","B"],"rows":[["1","2"]]}
- map_link: {"type":"map_link","address":"123 Main St","label":"Store"}

Use SF Symbol names for icons (e.g. "cart", "dollarsign.circle", "clock", "star.fill", "mappin").`,
    input_schema: {
      type: "object" as const,
      properties: {
        components: {
          type: "array",
          description: "Array of UI components to render",
          items: {
            type: "object",
            properties: {
              type: {
                type: "string",
                enum: [
                  "header",
                  "text",
                  "checklist",
                  "data_card",
                  "link_button",
                  "action_button",
                  "tip",
                  "divider",
                  "comparison_table",
                  "map_link",
                ],
              },
              text: { type: "string" },
              style: { type: "string" },
              icon: { type: "string" },
              title: { type: "string" },
              items: {
                type: "array",
                items: {
                  type: "object",
                  properties: {
                    label: { type: "string" },
                    checked: { type: "boolean" },
                    subtitle: { type: "string" },
                  },
                },
              },
              rows: {},
              headers: { type: "array", items: { type: "string" } },
              url: { type: "string" },
              address: { type: "string" },
              label: { type: "string" },
              action_type: { type: "string" },
            },
            required: ["type"],
          },
        },
      },
      required: ["components"],
    },
  },
];

// ─── Tool Execution ──────────────────────────────────────────

async function executeTool(name: string, input: JsonObject): Promise<string> {
  switch (name) {
    case "web_search":
      return await webSearch(input.query as string);
    case "web_fetch":
      return await webFetch(input.url as string);
    case "respond_with_ui":
      return JSON.stringify({ success: true, message: "UI components received" });
    case "request_user_input":
      return JSON.stringify({ success: true, message: "Input request sent to user" });
    default:
      return JSON.stringify({ error: `Unknown tool: ${name}` });
  }
}

async function webSearch(query: string): Promise<string> {
  try {
    // Read the key at call time, never hardcoded.
    const response = await fetch(
      `https://api.search.brave.com/res/v1/web/search?q=${encodeURIComponent(query)}&count=5`,
      {
        headers: {
          Accept: "application/json",
          "Accept-Encoding": "gzip",
          "X-Subscription-Token": process.env.BRAVE_SEARCH_API_KEY ?? "",
        },
      }
    );
    if (!response.ok) {
      return JSON.stringify({ error: `Search failed: ${response.status}` });
    }
    const data: JsonObject = await response.json();
    const results = (data.web?.results || [])
      .slice(0, 5)
      .map((r: { title: string; url: string; description: string }) => ({
        title: r.title,
        url: r.url,
        snippet: r.description,
      }));
    return JSON.stringify({ results, query });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
}

async function webFetch(url: string): Promise<string> {
  try {
    const response = await safeFetch(url, {
      headers: { "User-Agent": "Airshot/1.0" },
    });
    if (!response.ok) {
      return JSON.stringify({ error: `Fetch failed: ${response.status}` });
    }
    const html = await response.text();

    // Try to extract JSON-LD structured data (recipe sites almost always have this)
    const jsonLdMatches = html.match(
      /<script[^>]*type=["']application\/ld\+json["'][^>]*>([\s\S]*?)<\/script>/gi
    );
    let structuredData: string | null = null;
    if (jsonLdMatches) {
      for (const match of jsonLdMatches) {
        const jsonContent = match
          .replace(/<script[^>]*>/i, "")
          .replace(/<\/script>/i, "")
          .trim();
        try {
          const parsed = JSON.parse(jsonContent);
          // Handle both single objects and arrays
          const items = Array.isArray(parsed) ? parsed : [parsed];
          for (const item of items) {
            if (item["@type"] === "Recipe" || item["@type"]?.includes?.("Recipe")) {
              structuredData = JSON.stringify({
                name: item.name,
                description: item.description,
                recipeYield: item.recipeYield,
                recipeIngredient: item.recipeIngredient,
                recipeInstructions: typeof item.recipeInstructions === "string"
                  ? item.recipeInstructions
                  : item.recipeInstructions?.map?.((s: { text?: string }) =>
                      typeof s === "string" ? s : s.text
                    ),
                prepTime: item.prepTime,
                cookTime: item.cookTime,
                totalTime: item.totalTime,
                nutrition: item.nutrition,
              });
              break;
            }
            // Check @graph array (common in recipe sites)
            if (item["@graph"]) {
              const recipe = item["@graph"].find(
                (g: { "@type"?: string | string[] }) =>
                  g["@type"] === "Recipe" || g["@type"]?.includes?.("Recipe")
              );
              if (recipe) {
                structuredData = JSON.stringify({
                  name: recipe.name,
                  description: recipe.description,
                  recipeYield: recipe.recipeYield,
                  recipeIngredient: recipe.recipeIngredient,
                  recipeInstructions: typeof recipe.recipeInstructions === "string"
                    ? recipe.recipeInstructions
                    : recipe.recipeInstructions?.map?.((s: { text?: string }) =>
                        typeof s === "string" ? s : s.text
                      ),
                  prepTime: recipe.prepTime,
                  cookTime: recipe.cookTime,
                  totalTime: recipe.totalTime,
                  nutrition: recipe.nutrition,
                });
                break;
              }
            }
          }
        } catch {
          // Not valid JSON, skip
        }
        if (structuredData) break;
      }
    }

    if (structuredData) {
      return JSON.stringify({ url, recipe_data: JSON.parse(structuredData) });
    }

    // Fallback: strip HTML and return plain text
    const text = html
      .replace(/<script[^>]*>[\s\S]*?<\/script>/gi, "")
      .replace(/<style[^>]*>[\s\S]*?<\/style>/gi, "")
      .replace(/<[^>]+>/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 12000);
    return JSON.stringify({ url, text_content: text });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
}

// ─── Anthropic Messages API (plain fetch, streaming SSE) ─────────

interface StreamResult {
  content: ContentBlock[];
  stopReason: string | null;
}

// Calls /v1/messages with stream: true and reassembles the content blocks
// from the SSE events. `onText` receives text deltas as they arrive; `onToolStart`
// fires when a tool_use block starts streaming.
async function streamMessage(
  params: JsonObject,
  onText: (text: string) => Promise<void>,
  onToolStart: (name: string) => Promise<void>
): Promise<StreamResult> {
  if (!config.anthropicApiKey) {
    throw new Error("ANTHROPIC_API_KEY is not configured");
  }

  const upstream = await fetch(ANTHROPIC_URL, {
    method: "POST",
    headers: {
      "content-type": "application/json",
      "x-api-key": config.anthropicApiKey,
      "anthropic-version": ANTHROPIC_VERSION,
    },
    body: JSON.stringify({ ...params, stream: true }),
  });

  if (!upstream.ok || !upstream.body) {
    // Do not include the request or headers in the message; body is Anthropic's error JSON.
    const detail = await upstream.text().catch(() => "");
    throw new Error(`Anthropic API error ${upstream.status}: ${detail.slice(0, 500)}`);
  }

  const blocks = new Map<number, ContentBlock & { _json?: string[] }>();
  let stopReason: string | null = null;

  const reader = upstream.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";

  const handleEvent = async (event: JsonObject) => {
    switch (event.type) {
      case "content_block_start": {
        const block = event.content_block as ContentBlock;
        if (block.type === "tool_use") {
          blocks.set(event.index, { ...block, _json: [] });
          await onToolStart(block.name as string);
        } else if (block.type === "text") {
          blocks.set(event.index, { type: "text", text: block.text ?? "" });
        } else {
          blocks.set(event.index, { ...block });
        }
        break;
      }
      case "content_block_delta": {
        const delta = event.delta;
        const block = blocks.get(event.index);
        if (delta.type === "text_delta") {
          if (block) block.text = (block.text ?? "") + delta.text;
          await onText(delta.text);
        } else if (delta.type === "input_json_delta") {
          block?._json?.push(delta.partial_json);
        }
        break;
      }
      case "content_block_stop": {
        const block = blocks.get(event.index);
        if (block && block.type === "tool_use") {
          const raw = (block._json ?? []).join("");
          let parsed: JsonObject = {};
          try {
            parsed = raw ? JSON.parse(raw) : {};
          } catch {
            // partial json, keep empty input (matches source behavior)
          }
          block.input = parsed;
          delete block._json;
        }
        break;
      }
      case "message_delta": {
        if (event.delta?.stop_reason) stopReason = event.delta.stop_reason;
        break;
      }
      case "error": {
        throw new Error(`Anthropic stream error: ${event.error?.message ?? "unknown"}`);
      }
      default:
        break; // message_start, message_stop, ping
    }
  };

  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });

    let idx: number;
    while ((idx = buffer.indexOf("\n\n")) !== -1) {
      const rawEvent = buffer.slice(0, idx);
      buffer = buffer.slice(idx + 2);
      for (const line of rawEvent.split("\n")) {
        if (!line.startsWith("data:")) continue;
        const payload = line.slice(5).trim();
        if (!payload) continue;
        await handleEvent(JSON.parse(payload));
      }
    }
  }

  const content = [...blocks.entries()]
    .sort(([a], [b]) => a - b)
    .map(([, block]) => {
      const { _json: _ignored, ...rest } = block;
      return rest as ContentBlock;
    });

  return { content, stopReason };
}

// ─── SSE Helpers ─────────────────────────────────────────────

// Writes one SSE event. Same wire format as the Supabase function.
function sseEvent(res: Response, type: string, data: JsonObject) {
  if (res.writableEnded || res.destroyed) return;
  res.write(`data: ${JSON.stringify({ type, ...data })}\n\n`);
}

// ─── System Prompt ───────────────────────────────────────────

function buildSystemPrompt(actionType: string, screenshot: JsonObject): string {
  const actionDescriptions: Record<string, string> = {
    shopping_list:
      "Generate a complete shopping list from this recipe screenshot. If a source_url is available, use web_fetch to get the EXACT recipe ingredients (the fetcher extracts structured recipe data automatically). Do NOT make up or guess ingredients — use real data from the page. Group ingredients by category (produce, dairy, pantry, etc.) if possible.",
    scale:
      "Scale the recipe servings. IMMEDIATELY call request_user_input to ask how many servings the user wants — provide a number_input with the original serving count as the default_value (use extracted_data to find the original count, default to a reasonable number if not found). Do NOT search the web first. After receiving the user's target, use web_fetch on the source_url to get the EXACT ingredients (the fetcher extracts structured recipe data automatically), then scale all ingredients proportionally and show the original vs scaled amounts using a comparison_table. Do NOT make up ingredients — use real data.",
    summary:
      "Provide a concise, insightful summary of this screenshot's content. Highlight the key information.",
    key_points:
      "Extract the key points and takeaways from this screenshot. Present them as a clear, organized list.",
    directions:
      "Find directions to the location shown in this screenshot. Provide the address and a map link.",
    expense:
      "Extract expense/receipt information from this screenshot. Show itemized costs, totals, tax, and category.",
    price_compare:
      "Search the web for current prices of this product across multiple retailers. Show a comparison.",
  };

  const actionInstruction =
    actionDescriptions[actionType] ||
    `Process the "${actionType}" action for this screenshot. Analyze the content and provide helpful, actionable results.`;

  return `You are Airshot's Action Agent. You process specific actions on screenshots and return structured UI results.

Your task: ${actionInstruction}

Screenshot context:
- Title: ${screenshot.title || "Unknown"}
- Category: ${screenshot.category || "Unknown"}
- Summary: ${screenshot.summary || "No summary"}
- Extracted Data: ${JSON.stringify(screenshot.extracted_data || {})}
- Source URL: ${screenshot.source_url || "None"}

Instructions:
1. Analyze the screenshot data provided above — it already contains extracted information from the screenshot. Use this data directly instead of web searching.
2. If you need user preferences or parameters before processing, call the request_user_input tool IMMEDIATELY. Do NOT output text explaining what you will do — just call the tool.
   - For recipe scaling: call request_user_input right away with a number_input for target servings
   - For shopping lists: optionally ask dietary restrictions or store preference
   - For directions: ask starting location if not obvious
   - For actions where no input is needed, skip straight to processing.
3. Use web_fetch on the source_url when you need exact details (ingredient lists, full recipe data, product specs). The fetcher automatically extracts structured recipe data from pages. Use web_search only for real-time information (current prices, live status).
4. Process the action and prepare your results
5. You MUST call the respond_with_ui tool with structured components to display results
6. Keep any text output brief — the UI components are the main result, not text explanations
7. CRITICAL: Always use tool calls for actions. Never just describe what you would do in text.

Choose appropriate component types:
- Use "checklist" for lists of items (shopping lists, to-dos, key points)
- Use "data_card" for structured data (prices, nutritional info, flight details, receipt items)
- Use "comparison_table" for comparing options across retailers or services, or for original vs scaled recipe ingredients
- Use "link_button" for external links the user might want to visit
- Use "tip" for helpful suggestions or warnings
- Use "map_link" for location-related actions
- Use "header" to organize sections
- Use "divider" to separate sections visually

Be concise but thorough. Focus on actionable, useful information.`;
}

// ─── Helpers ─────────────────────────────────────────────────

function describeToolStart(name: string): string {
  switch (name) {
    case "web_search":
      return "Searching the web...";
    case "web_fetch":
      return "Reading webpage...";
    default:
      return `Using ${name}...`;
  }
}

function describeToolCall(name: string, input: JsonObject): string {
  switch (name) {
    case "web_search":
      return `Searching for "${input.query}"`;
    case "web_fetch":
      return `Reading ${input.url}`;
    default:
      return `Using ${name}`;
  }
}

function summarizeToolResult(name: string, result: JsonObject): string {
  if (result.error) return `Error: ${result.error}`;

  switch (name) {
    case "web_search": {
      const results = result.results as Array<{ title: string }>;
      return `Found ${results?.length || 0} results`;
    }
    case "web_fetch":
      return result.recipe_data ? "Recipe data extracted" : "Page content loaded";
    default:
      return "Done";
  }
}

// ─── Main Handler ────────────────────────────────────────────

router.post("/action-agent", requireUser, async (req: AuthedRequest, res) => {
  cleanupConversations();

  const userId = req.userId!;
  const { action_type, screenshot, conversation_id, user_inputs } = req.body ?? {};

  if (!action_type || !screenshot) {
    res.status(400).json({ error: "action_type and screenshot are required" });
    return;
  }

  // Streaming starts here. Before this point, errors return JSON; after it,
  // errors are sent as an SSE "error" event, the same as the Supabase function.
  res.writeHead(200, {
    "Content-Type": "text/event-stream",
    "Cache-Control": "no-cache",
    Connection: "keep-alive",
  });
  res.flushHeaders();

  try {
    let messages: Message[];
    let isResume = false;

    // Check if this is a resume from user input
    if (conversation_id && user_inputs) {
      const saved = conversations.get(conversation_id);
      if (saved && saved.userId === userId) {
        // Best case: resume from saved state (only for the user who created it)
        conversations.delete(conversation_id);

        messages = [
          ...saved.messages,
          {
            role: "user",
            content: [
              {
                type: "tool_result",
                tool_use_id: saved.toolCallId,
                content: JSON.stringify({
                  user_inputs,
                  message: "The user has provided their input. Now process the action with these values.",
                }),
              },
            ],
          },
        ];
      } else {
        // Conversation state lost (restart) or belongs to another user — reconstruct with user inputs
        const inputSummary = Object.entries(user_inputs as Record<string, unknown>)
          .map(([k, v]) => `${k}: ${v}`)
          .join(", ");
        messages = [
          {
            role: "user",
            content: `Execute the "${action_type}" action on this screenshot. The user has already provided their input: ${inputSummary}. Use these values directly — do NOT call request_user_input again. Process the action and call respond_with_ui with the results.`,
          },
        ];
      }
      isResume = true;
    } else {
      // Fresh conversation
      messages = [{ role: "user", content: `Execute the "${action_type}" action on this screenshot.` }];
    }

    let iteration = 0;
    let uiComponents: unknown[] | null = null;

    while (iteration < MAX_ITERATIONS) {
      iteration++;

      sseEvent(res, "status", {
        content:
          iteration === 1 && !isResume
            ? "Analyzing your screenshot..."
            : "Processing results...",
      });

      // For first iteration of actions needing input, force the tool call
      const needsInputFirst = iteration === 1 && !isResume && ["scale"].includes(action_type);

      const params: JsonObject = {
        model: MODEL,
        max_tokens: 4096,
        system: buildSystemPrompt(action_type, screenshot),
        messages,
        tools,
      };
      if (needsInputFirst) {
        params.tool_choice = { type: "tool", name: "request_user_input" };
      }

      const { content: assistantContent, stopReason } = await streamMessage(
        params,
        async (text) => sseEvent(res, "text", { content: text }),
        async (name) => {
          if (name !== "respond_with_ui" && name !== "request_user_input") {
            sseEvent(res, "tool_start", { tool: name, description: describeToolStart(name) });
          }
        }
      );

      const toolUseBlocks = assistantContent.filter((b) => b.type === "tool_use");

      // If no tool calls, we're done
      if (stopReason !== "tool_use" || toolUseBlocks.length === 0) {
        break;
      }

      // Check if any tool call is request_user_input
      const inputRequest = toolUseBlocks.find((t) => t.name === "request_user_input");

      if (inputRequest) {
        const input = inputRequest.input as JsonObject;

        // Save conversation state for resume
        const convId = randomUUID();
        messages.push({ role: "assistant", content: assistantContent });

        conversations.set(convId, {
          userId,
          messages,
          screenshot,
          actionType: action_type,
          toolCallId: inputRequest.id as string,
          createdAt: Date.now(),
        });

        sseEvent(res, "input_required", {
          conversation_id: convId,
          prompt: input.prompt,
          components: input.components,
        });

        sseEvent(res, "done", { has_components: false, awaiting_input: true });
        res.end();
        return;
      }

      // Execute each tool call (non-input tools)
      const toolResults: JsonObject[] = [];

      for (const toolCall of toolUseBlocks) {
        const input = toolCall.input as JsonObject;

        // Handle respond_with_ui specially
        if (toolCall.name === "respond_with_ui") {
          const rawComponents = (input.components ?? []) as JsonObject[];
          // Flatten any "props" nesting — Claude sometimes wraps component
          // properties inside a "props" sub-object instead of placing them at
          // the top level where the iOS decoder expects them.
          uiComponents = rawComponents.map((c: JsonObject) => {
            if (c.props && typeof c.props === "object" && !Array.isArray(c.props)) {
              const { props, ...rest } = c;
              return { ...rest, ...(props as JsonObject) };
            }
            return c;
          });
          sseEvent(res, "components", { components: uiComponents });
          toolResults.push({
            type: "tool_result",
            tool_use_id: toolCall.id,
            content: JSON.stringify({ success: true, message: "UI components delivered to user" }),
          });
          continue;
        }

        // Regular tool execution
        sseEvent(res, "tool_start", {
          tool: toolCall.name,
          description: describeToolCall(toolCall.name as string, input),
        });

        const result = await executeTool(toolCall.name as string, input);
        const parsedResult: JsonObject = JSON.parse(result);

        sseEvent(res, "tool_end", {
          tool: toolCall.name,
          summary: summarizeToolResult(toolCall.name as string, parsedResult),
          success: !parsedResult.error,
        });

        toolResults.push({
          type: "tool_result",
          tool_use_id: toolCall.id,
          content: result,
        });
      }

      // Add to conversation for next iteration
      messages.push({ role: "assistant", content: assistantContent });
      messages.push({ role: "user", content: toolResults as ContentBlock[] });
    }

    sseEvent(res, "done", { has_components: uiComponents !== null });
  } catch (error) {
    console.error("action-agent failed:", error instanceof Error ? error.message : "unknown error");
    sseEvent(res, "error", { message: String(error) });
  } finally {
    if (!res.writableEnded) res.end();
  }
});

export default router;
