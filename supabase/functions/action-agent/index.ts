import { createClient } from "npm:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const BRAVE_SEARCH_API_KEY = Deno.env.get("BRAVE_SEARCH_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const MAX_ITERATIONS = 8;
const CONVERSATION_TTL_MS = 5 * 60 * 1000; // 5 minutes

// ─── Conversation State (in-memory, for two-phase input flow) ─────

interface ConversationState {
  messages: Anthropic.MessageParam[];
  screenshot: Record<string, unknown>;
  actionType: string;
  toolCallId: string; // The tool_use_id for request_user_input
  createdAt: number;
}

const conversations = new Map<string, ConversationState>();

// Clean up expired conversations periodically
function cleanupConversations() {
  const now = Date.now();
  for (const [id, state] of conversations) {
    if (now - state.createdAt > CONVERSATION_TTL_MS) {
      conversations.delete(id);
    }
  }
}

// ─── Tool Definitions ────────────────────────────────────────

const tools: Anthropic.Tool[] = [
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

async function executeTool(
  name: string,
  input: Record<string, unknown>
): Promise<string> {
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
    const response = await fetch(
      `https://api.search.brave.com/res/v1/web/search?q=${encodeURIComponent(query)}&count=5`,
      {
        headers: {
          Accept: "application/json",
          "Accept-Encoding": "gzip",
          "X-Subscription-Token": BRAVE_SEARCH_API_KEY,
        },
      }
    );
    if (!response.ok) {
      return JSON.stringify({ error: `Search failed: ${response.status}` });
    }
    const data = await response.json();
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
    const response = await fetch(url, {
      headers: { "User-Agent": "Airshot/1.0" },
      redirect: "follow",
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

// ─── SSE Helpers ─────────────────────────────────────────────

function sseEvent(
  writer: WritableStreamDefaultWriter<Uint8Array>,
  type: string,
  data: Record<string, unknown>
): Promise<void> {
  const encoder = new TextEncoder();
  const payload = JSON.stringify({ type, ...data });
  return writer.write(encoder.encode(`data: ${payload}\n\n`));
}

// ─── System Prompt ───────────────────────────────────────────

function buildSystemPrompt(
  actionType: string,
  screenshot: Record<string, unknown>
): string {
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

// ─── Main Handler ────────────────────────────────────────────

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers":
          "authorization, x-client-info, apikey, content-type",
      },
    });
  }

  cleanupConversations();

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  // Auth
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return new Response(JSON.stringify({ error: "Missing Authorization header" }), {
      status: 401,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }
  const token = authHeader.replace("Bearer ", "");
  const { data: { user }, error: authError } = await supabase.auth.getUser(token);

  if (authError || !user) {
    console.error("Auth failed:", authError?.message ?? "No user returned");
    return new Response(JSON.stringify({ error: "Unauthorized", detail: authError?.message }), {
      status: 401,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }

  const { action_type, screenshot, conversation_id, user_inputs } = await req.json();

  if (!action_type || !screenshot) {
    return new Response(
      JSON.stringify({ error: "action_type and screenshot are required" }),
      { status: 400, headers: { "Content-Type": "application/json" } }
    );
  }

  // Set up SSE stream
  const { readable, writable } = new TransformStream<Uint8Array>();
  const writer = writable.getWriter();
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY });

  // Run agentic loop in background
  (async () => {
    try {
      let messages: Anthropic.MessageParam[];
      let isResume = false;

      // Check if this is a resume from user input
      if (conversation_id && user_inputs) {
        if (conversations.has(conversation_id)) {
          // Best case: resume from saved state
          const state = conversations.get(conversation_id)!;
          conversations.delete(conversation_id);

          messages = [
            ...state.messages,
            {
              role: "user" as const,
              content: [
                {
                  type: "tool_result" as const,
                  tool_use_id: state.toolCallId,
                  content: JSON.stringify({
                    user_inputs,
                    message: "The user has provided their input. Now process the action with these values.",
                  }),
                },
              ],
            },
          ];
        } else {
          // Conversation state lost (cold start) — reconstruct with user inputs
          console.log(`Conversation ${conversation_id} not found in memory, reconstructing with user inputs`);
          const inputSummary = Object.entries(user_inputs as Record<string, unknown>)
            .map(([k, v]) => `${k}: ${v}`)
            .join(", ");
          messages = [{
            role: "user" as const,
            content: `Execute the "${action_type}" action on this screenshot. The user has already provided their input: ${inputSummary}. Use these values directly — do NOT call request_user_input again. Process the action and call respond_with_ui with the results.`,
          }];
        }
        isResume = true;
      } else {
        // Fresh conversation
        const userContent = `Execute the "${action_type}" action on this screenshot.`;
        messages = [{ role: "user" as const, content: userContent }];
      }

      let iteration = 0;
      let uiComponents: unknown[] | null = null;

      while (iteration < MAX_ITERATIONS) {
        iteration++;

        await sseEvent(writer, "status", {
          content:
            iteration === 1 && !isResume
              ? "Analyzing your screenshot..."
              : "Processing results...",
        });

        // For first iteration of actions needing input, force the tool call
        const needsInputFirst = iteration === 1 && !isResume &&
          ["scale"].includes(action_type);

        const streamParams: Record<string, unknown> = {
          model: "claude-sonnet-4-5-20250929",
          max_tokens: 4096,
          system: buildSystemPrompt(action_type, screenshot),
          messages,
          tools,
        };
        if (needsInputFirst) {
          streamParams.tool_choice = { type: "tool", name: "request_user_input" };
        }

        const stream = anthropic.messages.stream(streamParams as Parameters<typeof anthropic.messages.stream>[0]);

        // Collect tool_use blocks
        const toolUseBlocks: Anthropic.ToolUseBlock[] = [];
        let currentToolName: string | null = null;
        let currentToolId: string | null = null;
        let currentToolJsonChunks: string[] = [];

        for await (const event of stream) {
          switch (event.type) {
            case "content_block_start": {
              const block = event.content_block;
              if (block.type === "tool_use") {
                currentToolName = block.name;
                currentToolId = block.id;
                currentToolJsonChunks = [];
                if (block.name !== "respond_with_ui" && block.name !== "request_user_input") {
                  await sseEvent(writer, "tool_start", {
                    tool: block.name,
                    description: describeToolStart(block.name),
                  });
                }
              }
              break;
            }

            case "content_block_delta": {
              const delta = event.delta;
              if (delta.type === "text_delta") {
                await sseEvent(writer, "text", { content: delta.text });
              } else if (delta.type === "input_json_delta") {
                currentToolJsonChunks.push(delta.partial_json);
              }
              break;
            }

            case "content_block_stop": {
              if (currentToolName && currentToolId) {
                const inputJson = currentToolJsonChunks.join("");
                let parsedInput = {};
                try {
                  parsedInput = JSON.parse(inputJson);
                } catch {
                  // partial json
                }
                toolUseBlocks.push({
                  type: "tool_use",
                  id: currentToolId,
                  name: currentToolName,
                  input: parsedInput,
                } as Anthropic.ToolUseBlock);
                currentToolName = null;
                currentToolId = null;
                currentToolJsonChunks = [];
              }
              break;
            }
          }
        }

        const finalMessage = await stream.finalMessage();
        const assistantContent = finalMessage.content;

        // If no tool calls, we're done
        if (
          finalMessage.stop_reason !== "tool_use" ||
          toolUseBlocks.length === 0
        ) {
          break;
        }

        // Check if any tool call is request_user_input
        const inputRequest = toolUseBlocks.find(
          (t) => t.name === "request_user_input"
        );

        if (inputRequest) {
          const input = inputRequest.input as Record<string, unknown>;

          // Save conversation state for resume
          const convId = crypto.randomUUID();
          messages.push({ role: "assistant", content: assistantContent });

          conversations.set(convId, {
            messages,
            screenshot,
            actionType: action_type,
            toolCallId: inputRequest.id,
            createdAt: Date.now(),
          });

          // Send input_required event to client
          await sseEvent(writer, "input_required", {
            conversation_id: convId,
            prompt: input.prompt,
            components: input.components,
          });

          await sseEvent(writer, "done", { has_components: false, awaiting_input: true });

          // End the stream — client will resume with a new request
          await writer.close();
          return;
        }

        // Execute each tool call (non-input tools)
        const toolResults: Anthropic.ToolResultBlockParam[] = [];

        for (const toolCall of toolUseBlocks) {
          const input = toolCall.input as Record<string, unknown>;

          // Handle respond_with_ui specially
          if (toolCall.name === "respond_with_ui") {
            const rawComponents = input.components as Record<string, unknown>[];
            // Flatten any "props" nesting — Claude sometimes wraps
            // component properties inside a "props" sub-object instead
            // of placing them at the top level where the iOS decoder
            // expects them.
            uiComponents = (rawComponents || []).map((c: Record<string, unknown>) => {
              if (c.props && typeof c.props === "object" && !Array.isArray(c.props)) {
                const { props, ...rest } = c;
                return { ...rest, ...(props as Record<string, unknown>) };
              }
              return c;
            });
            await sseEvent(writer, "components", {
              components: uiComponents,
            });
            toolResults.push({
              type: "tool_result",
              tool_use_id: toolCall.id,
              content: JSON.stringify({
                success: true,
                message: "UI components delivered to user",
              }),
            });
            continue;
          }

          // Regular tool execution
          await sseEvent(writer, "tool_start", {
            tool: toolCall.name,
            description: describeToolCall(toolCall.name, input),
          });

          const result = await executeTool(toolCall.name, input);
          const parsedResult = JSON.parse(result);

          await sseEvent(writer, "tool_end", {
            tool: toolCall.name,
            summary: summarizeToolResult(toolCall.name, parsedResult),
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
        messages.push({ role: "user", content: toolResults });
      }

      await sseEvent(writer, "done", {
        has_components: uiComponents !== null,
      });
    } catch (error) {
      await sseEvent(writer, "error", { message: String(error) });
    } finally {
      await writer.close();
    }
  })();

  return new Response(readable, {
    headers: {
      "Content-Type": "text/event-stream",
      "Cache-Control": "no-cache",
      Connection: "keep-alive",
      "Access-Control-Allow-Origin": "*",
    },
  });
});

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

function describeToolCall(
  name: string,
  input: Record<string, unknown>
): string {
  switch (name) {
    case "web_search":
      return `Searching for "${input.query}"`;
    case "web_fetch":
      return `Reading ${input.url}`;
    default:
      return `Using ${name}`;
  }
}

function summarizeToolResult(
  name: string,
  result: Record<string, unknown>
): string {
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
