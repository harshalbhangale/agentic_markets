import { createClient } from "npm:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const BRAVE_SEARCH_API_KEY = Deno.env.get("BRAVE_SEARCH_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const MAX_ITERATIONS = 10;

// ─── Tool Definitions ────────────────────────────────────────

const tools: Anthropic.Tool[] = [
  {
    name: "web_search",
    description:
      "Search the internet using Brave Search. Use this to find current prices, news, reviews, or any information the user might need based on their screenshots.",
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
    name: "query_screenshots",
    description:
      "Search and filter the user's screenshot library. Returns matching screenshots with their AI-analyzed data.",
    input_schema: {
      type: "object" as const,
      properties: {
        category: {
          type: "string",
          description:
            "Filter by category: product, article, flight, hotel, event, recipe, receipt, social, code, other",
        },
        search: {
          type: "string",
          description:
            "Text search across title and summary fields",
        },
        limit: {
          type: "number",
          description: "Maximum results to return (default 10)",
        },
      },
    },
  },
  {
    name: "get_screenshot_detail",
    description:
      "Get full details of a specific screenshot including all extracted data fields.",
    input_schema: {
      type: "object" as const,
      properties: {
        screenshot_id: {
          type: "string",
          description: "The UUID of the screenshot",
        },
      },
      required: ["screenshot_id"],
    },
  },
  {
    name: "query_automations",
    description:
      "Search the user's existing automations. Use this FIRST when a user asks about a product, price, flight, or anything that might already have an automation set up. This prevents creating duplicate automations and lets you report on tracking status.",
    input_schema: {
      type: "object" as const,
      properties: {
        status: {
          type: "string",
          enum: ["active", "paused", "triggered", "expired"],
          description:
            "Filter by automation status. Omit to return all statuses.",
        },
        type: {
          type: "string",
          description:
            "Filter by automation type: price_watch, reminder, restock, flight_status, etc.",
        },
        screenshot_id: {
          type: "string",
          description:
            "Filter by the screenshot this automation relates to",
        },
      },
    },
  },
  {
    name: "get_automation_checks",
    description:
      "Get the recent check history for a specific automation. Shows past price checks, status checks, and whether any triggered. Use this to answer questions like 'has the price changed?' or 'what happened with my tracking?'",
    input_schema: {
      type: "object" as const,
      properties: {
        automation_id: {
          type: "string",
          description: "The UUID of the automation to get check history for",
        },
        limit: {
          type: "number",
          description: "Maximum number of checks to return (default 10)",
        },
      },
      required: ["automation_id"],
    },
  },
  {
    name: "create_automation",
    description:
      "Create a new automation for the user. IMPORTANT: Always use query_automations first to check if one already exists for this product/item. Automations are persistent background tasks that monitor or act on screenshot-related data. Examples: price tracking, reminders, notifications.",
    input_schema: {
      type: "object" as const,
      properties: {
        screenshot_id: {
          type: "string",
          description: "The screenshot this automation relates to",
        },
        type: {
          type: "string",
          description:
            "Automation type: price_watch, reminder, restock, flight_status, or any custom type",
        },
        description: {
          type: "string",
          description:
            "Human-readable description of what this automation does",
        },
        config: {
          type: "object",
          description:
            "Configuration object with automation-specific settings (e.g. target_price, check_interval, urls_to_monitor)",
        },
      },
      required: ["screenshot_id", "type", "description"],
    },
  },
  {
    name: "manage_collection",
    description:
      "Create a new collection or add a screenshot to an existing collection. Collections are folders that organize screenshots by topic, trip, project, etc.",
    input_schema: {
      type: "object" as const,
      properties: {
        action: {
          type: "string",
          enum: ["create", "add_item"],
          description: "Whether to create a new collection or add to existing",
        },
        name: {
          type: "string",
          description: "Collection name (for create action)",
        },
        collection_id: {
          type: "string",
          description: "Existing collection ID (for add_item action)",
        },
        screenshot_id: {
          type: "string",
          description: "Screenshot to add (for add_item action)",
        },
        icon: {
          type: "string",
          description: "SF Symbol icon name for the collection",
        },
      },
      required: ["action"],
    },
  },
  {
    name: "respond_with_ui",
    description: `Return rich UI components inline in the chat. Use this when your response benefits from structured visual display rather than plain text.

Component types:
- header: Section header. Props: text (string), icon? (SF Symbol)
- text: Paragraph. Props: text (string), style? ("body" | "caption" | "bold")
- checklist: Interactive checklist. Props: items [{label, checked, subtitle?}]
- data_card: Key-value card. Props: title (string), rows [{label, value, icon?}]
- link_button: URL button. Props: text (string), url (string), icon? (SF Symbol)
- tip: Helpful note. Props: text (string), icon? (SF Symbol)
- divider: Separator. No props.
- comparison_table: Table. Props: headers (string[]), rows (string[][])
- map_link: Maps link. Props: address (string), label? (string)
- price_chart: Line chart. Props: title (string), points [{date: "YYYY-MM-DD", value: number}], currency? (string), target_price? (number)
- progress_gauge: Circular progress. Props: label (string), current (number), target (number), unit? (string), subtitle? (string)
- timeline: Event timeline. Props: items [{date, title, subtitle?, icon?, highlighted?}]

Use SF Symbol names for icons (e.g. "cart", "dollarsign.circle", "clock", "star.fill").`,
    input_schema: {
      type: "object" as const,
      properties: {
        components: {
          type: "array",
          description:
            "Array of UI component objects. IMPORTANT: Each component is a FLAT object — all properties sit at the top level alongside 'type'. Do NOT nest properties inside a 'props' sub-object.",
          items: {
            type: "object",
            description:
              "A flat component object. Example: {\"type\":\"header\",\"text\":\"Title\",\"icon\":\"star\"} or {\"type\":\"data_card\",\"title\":\"Info\",\"rows\":[{\"label\":\"A\",\"value\":\"1\"}]}. Never wrap properties in a 'props' key.",
            properties: {
              type: {
                type: "string",
                enum: [
                  "header", "text", "checklist", "data_card", "link_button",
                  "action_button", "tip", "divider", "comparison_table",
                  "map_link", "price_chart", "image_carousel",
                  "progress_gauge", "timeline",
                ],
              },
              text: { type: "string", description: "Text content (for header, text, tip, link_button, action_button)" },
              title: { type: "string", description: "Title (for data_card, price_chart)" },
              icon: { type: "string", description: "SF Symbol name" },
              style: { type: "string", description: "Text style: body, caption, bold" },
              items: { type: "array", description: "Array items (for checklist, timeline)" },
              rows: { type: "array", description: "Data rows (for data_card, comparison_table)" },
              headers: { type: "array", description: "Column headers (for comparison_table)" },
              url: { type: "string", description: "URL (for link_button)" },
              action_type: { type: "string", description: "Action type (for action_button)" },
              address: { type: "string", description: "Address (for map_link)" },
              label: { type: "string", description: "Label (for map_link, progress_gauge)" },
              points: { type: "array", description: "Price data points (for price_chart)" },
              currency: { type: "string", description: "Currency code (for price_chart)" },
              target_price: { type: "number", description: "Target price (for price_chart)" },
              current: { type: "number", description: "Current value (for progress_gauge)" },
              target: { type: "number", description: "Target value (for progress_gauge)" },
              unit: { type: "string", description: "Unit (for progress_gauge)" },
              subtitle: { type: "string", description: "Subtitle (for progress_gauge)" },
              screenshot_ids: { type: "array", description: "Screenshot IDs (for image_carousel)" },
              captions: { type: "array", description: "Captions (for image_carousel)" },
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
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  switch (name) {
    case "web_search":
      return await webSearch(input.query as string);
    case "web_fetch":
      return await webFetch(input.url as string);
    case "query_screenshots":
      return await queryScreenshots(input, userId, supabase);
    case "get_screenshot_detail":
      return await getScreenshotDetail(
        input.screenshot_id as string,
        userId,
        supabase
      );
    case "query_automations":
      return await queryAutomations(input, userId, supabase);
    case "get_automation_checks":
      return await getAutomationChecks(input, userId, supabase);
    case "create_automation":
      return await createAutomation(input, userId, supabase);
    case "manage_collection":
      return await manageCollection(input, userId, supabase);
    case "respond_with_ui":
      return JSON.stringify({ success: true, message: "UI components displayed" });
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
      return JSON.stringify({
        error: `Search failed: ${response.status}`,
      });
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
    // Simple text extraction: strip tags, collapse whitespace
    const text = html
      .replace(/<script[^>]*>[\s\S]*?<\/script>/gi, "")
      .replace(/<style[^>]*>[\s\S]*?<\/style>/gi, "")
      .replace(/<[^>]+>/g, " ")
      .replace(/\s+/g, " ")
      .trim()
      .slice(0, 3000);
    return JSON.stringify({ url, text_content: text });
  } catch (e) {
    return JSON.stringify({ error: String(e) });
  }
}

async function queryScreenshots(
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  let query = supabase
    .from("screenshots")
    .select(
      "id, title, category, summary, extracted_data, source_url, created_at"
    )
    .eq("user_id", userId)
    .eq("status", "done")
    .order("created_at", { ascending: false })
    .limit((input.limit as number) || 10);

  if (input.category) {
    query = query.eq("category", input.category as string);
  }
  if (input.search) {
    query = query.or(
      `title.ilike.%${input.search}%,summary.ilike.%${input.search}%`
    );
  }

  const { data, error } = await query;
  if (error) return JSON.stringify({ error: error.message });
  return JSON.stringify({ screenshots: data, count: data?.length || 0 });
}

async function getScreenshotDetail(
  screenshotId: string,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  const { data, error } = await supabase
    .from("screenshots")
    .select("*")
    .eq("id", screenshotId)
    .eq("user_id", userId)
    .single();

  if (error) return JSON.stringify({ error: error.message });
  return JSON.stringify(data);
}

async function queryAutomations(
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  let query = supabase
    .from("automations")
    .select(
      "id, screenshot_id, type, status, config, last_checked_at, triggered_at, trigger_data, created_at"
    )
    .eq("user_id", userId)
    .order("created_at", { ascending: false })
    .limit(20);

  if (input.status) {
    query = query.eq("status", input.status as string);
  }
  if (input.type) {
    query = query.eq("type", input.type as string);
  }
  if (input.screenshot_id) {
    query = query.eq("screenshot_id", input.screenshot_id as string);
  }

  const { data, error } = await query;
  if (error) return JSON.stringify({ error: error.message });
  return JSON.stringify({ automations: data, count: data?.length || 0 });
}

async function getAutomationChecks(
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  // Verify the automation belongs to the user
  const { data: automation, error: authError } = await supabase
    .from("automations")
    .select("id")
    .eq("id", input.automation_id as string)
    .eq("user_id", userId)
    .single();

  if (authError || !automation) {
    return JSON.stringify({ error: "Automation not found or access denied" });
  }

  const { data, error } = await supabase
    .from("automation_checks")
    .select("id, result, triggered, checked_at")
    .eq("automation_id", input.automation_id as string)
    .order("checked_at", { ascending: false })
    .limit((input.limit as number) || 10);

  if (error) return JSON.stringify({ error: error.message });
  return JSON.stringify({ checks: data, count: data?.length || 0 });
}

async function createAutomation(
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  const { data, error } = await supabase
    .from("automations")
    .insert({
      user_id: userId,
      screenshot_id: input.screenshot_id,
      type: input.type,
      status: "active",
      config: {
        description: input.description,
        ...(input.config as Record<string, unknown> || {}),
      },
    })
    .select("id, type, status")
    .single();

  if (error) return JSON.stringify({ error: error.message });
  return JSON.stringify({
    success: true,
    automation: data,
    message: `Automation "${input.description}" created successfully`,
  });
}

async function manageCollection(
  input: Record<string, unknown>,
  userId: string,
  supabase: ReturnType<typeof createClient>
): Promise<string> {
  if (input.action === "create") {
    const { data, error } = await supabase
      .from("collections")
      .insert({
        user_id: userId,
        name: input.name,
        type: "manual",
        icon: input.icon || "folder",
      })
      .select("id, name")
      .single();

    if (error) return JSON.stringify({ error: error.message });
    return JSON.stringify({ success: true, collection: data });
  } else if (input.action === "add_item") {
    const { error } = await supabase.from("collection_items").insert({
      collection_id: input.collection_id,
      screenshot_id: input.screenshot_id,
    });
    if (error) return JSON.stringify({ error: error.message });
    return JSON.stringify({ success: true, message: "Item added to collection" });
  }
  return JSON.stringify({ error: "Invalid action" });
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
  screenshotContext: string,
  automationContext: string
): string {
  return `You are Airshot's AI agent. You help users find, understand, and take action on their saved screenshots.

You have access to powerful tools:
- **query_automations**: Check the user's existing automations (price tracking, reminders, etc.)
- **get_automation_checks**: See the check history and results for a specific automation
- **web_search**: Search the internet for current prices, information, reviews
- **web_fetch**: Read the full content of any webpage
- **query_screenshots**: Search the user's screenshot library
- **get_screenshot_detail**: Get full details of a specific screenshot
- **create_automation**: Set up persistent automations (price tracking, reminders, etc.)
- **manage_collection**: Organize screenshots into collections
- **respond_with_ui**: Display rich UI components (price charts, data cards, timelines, progress gauges) inline in chat

When a user asks something:
1. Check if the user already has relevant automations — look at the active automations below and use query_automations if needed
2. If an automation exists for the item they're asking about, report its status and recent check results using get_automation_checks
3. NEVER suggest creating an automation that already exists — instead report on the existing one
4. Use tools proactively — don't just describe what you could do, actually DO it
5. If finding a product price, SEARCH the web and report real results
6. Be concise but thorough in your final response

You are an agent that ACTS, not just a chatbot that talks.

User's active automations:
${automationContext || "No automations set up yet."}

When presenting structured data, prefer using respond_with_ui with appropriate components rather than plain text:
- Price history → use price_chart component
- Product comparisons → use comparison_table or data_card
- Step-by-step events → use timeline
- Progress toward a goal → use progress_gauge

User's recent screenshots for context:
${screenshotContext || "No screenshots saved yet."}`;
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

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  // Auth
  const authHeader = req.headers.get("Authorization")!;
  const {
    data: { user },
  } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));

  if (!user) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { "Content-Type": "application/json" },
    });
  }

  const { message, conversation_history } = await req.json();

  // Load screenshot context
  const { data: screenshots } = await supabase
    .from("screenshots")
    .select(
      "id, title, category, summary, extracted_data, source_url, created_at"
    )
    .eq("user_id", user.id)
    .eq("status", "done")
    .order("created_at", { ascending: false })
    .limit(20);

  const screenshotContext = (screenshots || [])
    .map(
      (s: any, i: number) =>
        `[${i + 1}] ID:${s.id} | ${s.category} | "${s.title}" | ${s.summary} | Data:${JSON.stringify(s.extracted_data)} | URL:${s.source_url || "none"}`
    )
    .join("\n");

  // Load active automations context
  const { data: automations } = await supabase
    .from("automations")
    .select(
      "id, screenshot_id, type, status, config, last_checked_at, triggered_at, trigger_data, created_at"
    )
    .eq("user_id", user.id)
    .in("status", ["active", "triggered"])
    .order("created_at", { ascending: false })
    .limit(20);

  const automationContext = (automations || [])
    .map(
      (a: any, i: number) =>
        `[${i + 1}] ID:${a.id} | Type:${a.type} | Status:${a.status} | Screenshot:${a.screenshot_id} | Config:${JSON.stringify(a.config)} | LastChecked:${a.last_checked_at || "never"} | Triggered:${a.triggered_at || "no"}${a.trigger_data ? ` | TriggerData:${JSON.stringify(a.trigger_data)}` : ""}`
    )
    .join("\n");

  // Set up SSE stream
  const { readable, writable } = new TransformStream<Uint8Array>();
  const writer = writable.getWriter();
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY });

  // Run agentic loop in background
  (async () => {
    try {
      const messages: Anthropic.MessageParam[] = [
        ...(conversation_history || []).map(
          (m: { role: string; content: string }) => ({
            role: m.role as "user" | "assistant",
            content: m.content,
          })
        ),
        { role: "user" as const, content: message },
      ];

      let iteration = 0;
      const actionsTaken: Array<{
        tool: string;
        input: Record<string, unknown>;
        summary: string;
      }> = [];

      while (iteration < MAX_ITERATIONS) {
        iteration++;

        await sseEvent(writer, "status", {
          content:
            iteration === 1
              ? "Analyzing your request..."
              : "Processing results...",
        });

        // Use streaming API for real-time text delivery
        const stream = anthropic.messages.stream({
          model: "claude-sonnet-4-5-20250929",
          max_tokens: 2048,
          system: buildSystemPrompt(screenshotContext, automationContext),
          messages,
          tools,
        });

        // Collect tool_use blocks as they complete
        const toolUseBlocks: Anthropic.ToolUseBlock[] = [];
        // Track current tool_use being built from deltas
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
                await sseEvent(writer, "tool_start", {
                  tool: block.name,
                  description: describeToolStart(block.name),
                });
              }
              break;
            }

            case "content_block_delta": {
              const delta = event.delta;
              if (delta.type === "text_delta") {
                // Stream text chunk to client immediately
                await sseEvent(writer, "text", { content: delta.text });
              } else if (delta.type === "input_json_delta") {
                currentToolJsonChunks.push(delta.partial_json);
              }
              break;
            }

            case "content_block_stop": {
              // If we were building a tool_use block, finalize it
              if (currentToolName && currentToolId) {
                const inputJson = currentToolJsonChunks.join("");
                let parsedInput = {};
                try {
                  parsedInput = JSON.parse(inputJson);
                } catch {
                  // partial json — ignore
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

        // Get the final assembled message for conversation history
        const finalMessage = await stream.finalMessage();
        const assistantContent = finalMessage.content;

        // If no tool calls, we're done
        if (finalMessage.stop_reason !== "tool_use" || toolUseBlocks.length === 0) {
          break;
        }

        // Execute each tool call
        const toolResults: Anthropic.ToolResultBlockParam[] = [];

        for (const toolCall of toolUseBlocks) {
          // Update tool description with actual input
          await sseEvent(writer, "tool_start", {
            tool: toolCall.name,
            description: describeToolCall(
              toolCall.name,
              toolCall.input as Record<string, unknown>
            ),
          });

          const result = await executeTool(
            toolCall.name,
            toolCall.input as Record<string, unknown>,
            user.id,
            supabase
          );

          // Emit A2UI components directly to client
          if (toolCall.name === "respond_with_ui") {
            const components = (toolCall.input as Record<string, unknown>).components;
            if (Array.isArray(components)) {
              // Flatten any "props" nesting — Claude sometimes wraps
              // component properties inside a "props" sub-object instead
              // of placing them at the top level where the iOS decoder
              // expects them.
              const flatComponents = components.map((c: Record<string, unknown>) => {
                if (c.props && typeof c.props === "object" && !Array.isArray(c.props)) {
                  const { props, ...rest } = c;
                  return { ...rest, ...(props as Record<string, unknown>) };
                }
                return c;
              });
              await sseEvent(writer, "components", { components: flatComponents });
            }
          }

          const parsedResult = JSON.parse(result);
          const summary = summarizeToolResult(toolCall.name, parsedResult);

          await sseEvent(writer, "tool_end", {
            tool: toolCall.name,
            summary,
            success: !parsedResult.error,
          });

          const widget = buildWidgetFromToolResult(
            toolCall.name,
            parsedResult,
            toolCall.input as Record<string, unknown>
          );
          if (widget) {
            await sseEvent(writer, "widget", { widget });
          }

          toolResults.push({
            type: "tool_result",
            tool_use_id: toolCall.id,
            content: result,
          });

          actionsTaken.push({
            tool: toolCall.name,
            input: toolCall.input as Record<string, unknown>,
            summary: describeToolCall(
              toolCall.name,
              toolCall.input as Record<string, unknown>
            ),
          });
        }

        // Add assistant message and tool results to conversation
        messages.push({ role: "assistant", content: assistantContent });
        messages.push({ role: "user", content: toolResults });
      }

      // Generate follow-up suggestions
      try {
        // Collect the final assistant text from the last response
        const lastAssistantContent = messages
          .filter((m) => m.role === "assistant")
          .pop();
        const fullAssistantText = lastAssistantContent
          ? typeof lastAssistantContent.content === "string"
            ? lastAssistantContent.content
            : Array.isArray(lastAssistantContent.content)
              ? (lastAssistantContent.content as Anthropic.ContentBlock[])
                  .filter((b): b is Anthropic.TextBlock => b.type === "text")
                  .map((b) => b.text)
                  .join("")
              : ""
          : "";

        const suggestionResponse = await anthropic.messages.create({
          model: "claude-sonnet-4-5-20250929",
          max_tokens: 200,
          temperature: 0.7,
          system:
            'Generate 2-3 short follow-up question suggestions (max 6 words each) based on the conversation. Return ONLY a JSON array of strings. Example: ["Track this price?", "Compare alternatives?", "Show similar items?"]',
          messages: [
            ...messages.slice(-4),
            {
              role: "assistant" as const,
              content: fullAssistantText || "I found some results for you.",
            },
          ],
        });
        const sugText =
          suggestionResponse.content[0].type === "text"
            ? suggestionResponse.content[0].text
            : "[]";
        const sugMatch = sugText.match(/\[[\s\S]*?\]/);
        if (sugMatch) {
          const suggestions = JSON.parse(sugMatch[0]);
          await sseEvent(writer, "suggestions", { suggestions });
        }
      } catch (e) {
        console.log("Suggestions generation skipped:", e);
      }

      await sseEvent(writer, "done", { actions_taken: actionsTaken });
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
    case "query_screenshots":
      return "Browsing your screenshots...";
    case "get_screenshot_detail":
      return "Getting screenshot details...";
    case "query_automations":
      return "Checking your automations...";
    case "get_automation_checks":
      return "Loading check history...";
    case "create_automation":
      return "Creating automation...";
    case "manage_collection":
      return "Managing collection...";
    case "respond_with_ui":
      return "Preparing results...";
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
    case "query_screenshots":
      return input.search
        ? `Searching screenshots for "${input.search}"`
        : input.category
          ? `Looking for ${input.category} screenshots`
          : "Browsing your screenshot library";
    case "get_screenshot_detail":
      return "Getting screenshot details";
    case "query_automations":
      return input.screenshot_id
        ? "Checking automations for this screenshot"
        : input.type
          ? `Looking for ${input.type} automations`
          : "Checking your automations";
    case "get_automation_checks":
      return "Loading automation check history";
    case "create_automation":
      return `Creating: ${input.description || input.type}`;
    case "manage_collection":
      return input.action === "create"
        ? `Creating collection "${input.name}"`
        : "Adding to collection";
    case "respond_with_ui":
      return "Preparing rich results";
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
      return "Page content loaded";
    case "query_screenshots": {
      const count = result.count as number;
      return `Found ${count} screenshot${count !== 1 ? "s" : ""}`;
    }
    case "get_screenshot_detail":
      return "Screenshot details loaded";
    case "query_automations": {
      const count = result.count as number;
      return `Found ${count} automation${count !== 1 ? "s" : ""}`;
    }
    case "get_automation_checks": {
      const checkCount = result.count as number;
      return `Loaded ${checkCount} check${checkCount !== 1 ? "s" : ""}`;
    }
    case "create_automation":
      return "Automation created";
    case "manage_collection":
      return result.message as string || "Collection updated";
    case "respond_with_ui":
      return "Results displayed";
    default:
      return "Done";
  }
}

function buildWidgetFromToolResult(
  name: string,
  result: Record<string, unknown>,
  input: Record<string, unknown>
): Record<string, unknown> | null {
  if (result.error) return null;

  switch (name) {
    case "query_screenshots":
      return buildScreenshotResultsWidget(result, input);
    case "web_search":
      return buildWebResultsWidget(result);
    case "get_screenshot_detail":
      return buildScreenshotDetailWidget(result);
    case "query_automations":
      return buildAutomationResultsWidget(result);
    case "get_automation_checks":
      return null; // Check history is conveyed in text
    case "create_automation":
      return buildActionWidget("Automation created", result.message as string);
    case "manage_collection":
      return buildActionWidget("Collection updated", result.message as string);
    default:
      return null;
  }
}

function buildScreenshotResultsWidget(
  result: Record<string, unknown>,
  input: Record<string, unknown>
): Record<string, unknown> | null {
  const screenshots = Array.isArray(result.screenshots)
    ? (result.screenshots as Array<Record<string, unknown>>)
    : [];
  if (screenshots.length === 0) return null;

  const category = typeof input.category === "string"
    ? input.category
    : null;
  const count = typeof result.count === "number"
    ? result.count
    : screenshots.length;

  return {
    id: crypto.randomUUID(),
    type: "screenshot_results",
    title: category
      ? `${titleCase(category)} Screenshots`
      : "Screenshot Matches",
    subtitle: `Found ${count} screenshot${count === 1 ? "" : "s"}`,
    items: screenshots.slice(0, 8).map((s) => screenshotToWidgetItem(s)),
  };
}

function buildWebResultsWidget(
  result: Record<string, unknown>
): Record<string, unknown> | null {
  const results = Array.isArray(result.results)
    ? (result.results as Array<Record<string, unknown>>)
    : [];
  if (results.length === 0) return null;

  return {
    id: crypto.randomUUID(),
    type: "web_results",
    title: "Web Results",
    subtitle: typeof result.query === "string"
      ? `for "${result.query}"`
      : `Found ${results.length} result${results.length === 1 ? "" : "s"}`,
    items: results.slice(0, 5).map((r, index) => {
      const url = asString(r.url);
      const domain = url ? extractDomain(url) : "";
      const chips = [domain].filter(Boolean);
      return {
        id: asString(r.url) || asString(r.title) || `web-${index}`,
        title: asString(r.title) || "Untitled result",
        subtitle: asString(r.snippet),
        chips,
        url,
      };
    }),
  };
}

function buildScreenshotDetailWidget(
  result: Record<string, unknown>
): Record<string, unknown> | null {
  if (!result.id) return null;
  const item = screenshotToWidgetItem(result);
  return {
    id: crypto.randomUUID(),
    type: "screenshot_detail",
    title: "Screenshot Details",
    subtitle: item.category
      ? `Category: ${titleCase(item.category)}`
      : undefined,
    items: [item],
  };
}

function buildActionWidget(
  title: string,
  message?: string
): Record<string, unknown> {
  return {
    id: crypto.randomUUID(),
    type: "action_result",
    title,
    subtitle: message,
    items: [],
  };
}

function buildAutomationResultsWidget(
  result: Record<string, unknown>
): Record<string, unknown> | null {
  const automations = Array.isArray(result.automations)
    ? (result.automations as Array<Record<string, unknown>>)
    : [];
  if (automations.length === 0) return null;

  return {
    id: crypto.randomUUID(),
    type: "action_result",
    title: "Your Automations",
    subtitle: `${automations.length} automation${automations.length === 1 ? "" : "s"} found`,
    items: automations.slice(0, 5).map((a) => {
      const config =
        a.config && typeof a.config === "object"
          ? (a.config as Record<string, unknown>)
          : {};
      return {
        id: asString(a.id),
        title: asString(config.description) || asString(a.type),
        subtitle: `Status: ${asString(a.status)} | Last checked: ${asString(a.last_checked_at) || "never"}`,
        chips: [titleCase(asString(a.type)), titleCase(asString(a.status))],
      };
    }),
  };
}

function screenshotToWidgetItem(
  screenshot: Record<string, unknown>
): Record<string, unknown> {
  const extracted = (screenshot.extracted_data &&
      typeof screenshot.extracted_data === "object" &&
      !Array.isArray(screenshot.extracted_data))
    ? (screenshot.extracted_data as Record<string, unknown>)
    : {};

  const chips = buildScreenshotChips(extracted);
  const fallbackId = asString(screenshot.title) || crypto.randomUUID();

  return {
    id: asString(screenshot.id) || fallbackId,
    title: asString(screenshot.title) || "Untitled screenshot",
    subtitle: asString(screenshot.summary),
    category: asString(screenshot.category),
    chips,
    url: asString(screenshot.source_url) || asString(extracted.url),
  };
}

function buildScreenshotChips(
  extracted: Record<string, unknown>
): string[] {
  const preferredKeys = [
    "price",
    "current_price",
    "retailer",
    "brand",
    "rating",
    "size",
    "date",
    "departure_time",
    "venue",
    "total",
    "reading_time",
  ];

  const labels: Record<string, string> = {
    price: "Price",
    current_price: "Price",
    retailer: "Store",
    brand: "Brand",
    rating: "Rating",
    size: "Size",
    date: "Date",
    departure_time: "Departs",
    venue: "Venue",
    total: "Total",
    reading_time: "Read",
  };

  const chips: string[] = [];
  for (const key of preferredKeys) {
    const raw = extracted[key];
    if (raw == null) continue;
    const value = asString(raw);
    if (!value) continue;
    chips.push(`${labels[key] || titleCase(key)} ${value}`);
    if (chips.length >= 3) break;
  }

  return chips;
}

function asString(value: unknown): string {
  if (typeof value === "string") return value;
  if (typeof value === "number" || typeof value === "boolean") {
    return String(value);
  }
  return "";
}

function extractDomain(url: string): string {
  try {
    return new URL(url).hostname.replace(/^www\./, "");
  } catch {
    return "";
  }
}

function titleCase(value: string): string {
  return value
    .replace(/_/g, " ")
    .split(" ")
    .filter(Boolean)
    .map((word) => word[0].toUpperCase() + word.slice(1).toLowerCase())
    .join(" ");
}
