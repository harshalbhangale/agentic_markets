import { randomUUID } from "node:crypto";
import { Router, type Response } from "express";
import { requireUser, type AuthedRequest } from "../auth.js";
import { config } from "../config.js";
import { pool } from "../db.js";
import { safeFetch } from "../safeFetch.js";

// Port of supabase/functions/ask-screenshots. Mounted under /v1 by the server,
// so this route is POST /v1/ask. Response is a text/event-stream of JSON events.

const router = Router();

const MODEL = "claude-sonnet-4-5-20250929";
const MAX_ITERATIONS = 10;
const ANTHROPIC_URL = "https://api.anthropic.com/v1/messages";
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// ─── Types ───────────────────────────────────────────────────

type ToolInput = Record<string, unknown>;

interface ToolDef {
  name: string;
  description: string;
  input_schema: Record<string, unknown>;
}

interface TextBlock {
  type: "text";
  text: string;
}

interface ToolUseBlock {
  type: "tool_use";
  id: string;
  name: string;
  input: ToolInput;
}

interface ToolResultBlock {
  type: "tool_result";
  tool_use_id: string;
  content: string;
}

interface Message {
  role: "user" | "assistant";
  content: string | Array<TextBlock | ToolUseBlock | ToolResultBlock>;
}

type ContentBlock = TextBlock | ToolUseBlock;

// Subset of Anthropic streaming events that this route reads.
interface StreamEvent {
  type: string;
  content_block?: { type: string; id?: string; name?: string; text?: string };
  delta?: { type: string; text?: string; partial_json?: string; stop_reason?: string | null };
  error?: { message?: string };
}

interface ScreenshotRow {
  id: string;
  title: string | null;
  category: string | null;
  summary: string | null;
  extracted_data: Record<string, unknown>;
  source_url: string | null;
  created_at: Date;
}

interface AutomationRow {
  id: string;
  screenshot_id: string | null;
  type: string;
  status: string;
  config: Record<string, unknown>;
  last_checked_at: Date | null;
  triggered_at: Date | null;
  trigger_data: unknown;
  created_at: Date;
}

interface CheckRow {
  id: string;
  result: unknown;
  triggered: boolean;
  checked_at: Date;
}

// ─── Tool Definitions ────────────────────────────────────────

const tools: ToolDef[] = [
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

// ─── Helpers: validation and formatting ──────────────────────

function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_RE.test(value);
}

function clampLimit(value: unknown, fallback: number): number {
  const n = Math.floor(Number(value));
  if (!Number.isFinite(n) || n < 1) return fallback;
  return Math.min(n, 100);
}

// Escape LIKE wildcards so user search text is matched literally.
function likePattern(text: string): string {
  return `%${text.replace(/[\\%_]/g, (m) => `\\${m}`)}%`;
}

function isoOrNull(value: unknown): string | null {
  if (value instanceof Date) return value.toISOString();
  if (typeof value === "string") return value;
  return null;
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

const isTextBlock = (b: ContentBlock): b is TextBlock => b.type === "text";
const isToolUseBlock = (b: ContentBlock): b is ToolUseBlock => b.type === "tool_use";

// ─── Anthropic API (plain fetch) ─────────────────────────────

async function anthropicRequest(body: Record<string, unknown>, signal?: AbortSignal) {
  const res = await fetch(ANTHROPIC_URL, {
    method: "POST",
    headers: {
      "x-api-key": config.anthropicApiKey,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify(body),
    signal,
  });
  if (!res.ok) {
    const detail = await res.text();
    throw new Error(`Anthropic API error ${res.status}: ${detail.slice(0, 500)}`);
  }
  return res;
}

// Reads a server-sent event stream from Anthropic and calls onEvent per JSON event.
async function readAnthropicStream(
  upstream: Awaited<ReturnType<typeof anthropicRequest>>,
  onEvent: (event: StreamEvent) => Promise<void>
): Promise<void> {
  if (!upstream.body) throw new Error("Anthropic returned an empty stream");
  const reader = upstream.body.getReader();
  const decoder = new TextDecoder();
  let buffer = "";
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    buffer += decoder.decode(value, { stream: true });
    let boundary = buffer.indexOf("\n\n");
    while (boundary !== -1) {
      const frame = buffer.slice(0, boundary);
      buffer = buffer.slice(boundary + 2);
      const data = frame
        .split("\n")
        .filter((line) => line.startsWith("data:"))
        .map((line) => line.slice(5).trim())
        .join("\n");
      if (data && data !== "[DONE]") await onEvent(JSON.parse(data) as StreamEvent);
      boundary = buffer.indexOf("\n\n");
    }
  }
}

// ─── Tool Execution ──────────────────────────────────────────

async function executeTool(name: string, input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  try {
    switch (name) {
      case "web_search":
        return await webSearch(String(input.query ?? ""));
      case "web_fetch":
        return await webFetch(String(input.url ?? ""));
      case "query_screenshots":
        return await queryScreenshots(input, userId);
      case "get_screenshot_detail":
        return await getScreenshotDetail(input.screenshot_id, userId);
      case "query_automations":
        return await queryAutomations(input, userId);
      case "get_automation_checks":
        return await getAutomationChecks(input, userId);
      case "create_automation":
        return await createAutomation(input, userId);
      case "manage_collection":
        return await manageCollection(input, userId);
      case "respond_with_ui":
        return { success: true, message: "UI components displayed" };
      default:
        return { error: `Unknown tool: ${name}` };
    }
  } catch (err) {
    return { error: err instanceof Error ? err.message : String(err) };
  }
}

async function webSearch(query: string): Promise<Record<string, unknown>> {
  const apiKey = process.env.BRAVE_SEARCH_API_KEY;
  if (!apiKey) return { error: "Web search is not configured" };
  const response = await fetch(
    `https://api.search.brave.com/res/v1/web/search?q=${encodeURIComponent(query)}&count=5`,
    {
      headers: {
        Accept: "application/json",
        "Accept-Encoding": "gzip",
        "X-Subscription-Token": apiKey,
      },
    }
  );
  if (!response.ok) return { error: `Search failed: ${response.status}` };
  const data = (await response.json()) as {
    web?: { results?: Array<{ title: string; url: string; description: string }> };
  };
  const results = (data.web?.results ?? [])
    .slice(0, 5)
    .map((r) => ({ title: r.title, url: r.url, snippet: r.description }));
  return { results, query };
}

async function webFetch(url: string): Promise<Record<string, unknown>> {
  let parsed: URL;
  try {
    parsed = new URL(url);
  } catch {
    return { error: "Invalid URL" };
  }
  if (parsed.protocol !== "http:" && parsed.protocol !== "https:") {
    return { error: "Only http and https URLs can be fetched" };
  }
  const response = await safeFetch(parsed, {
    headers: { "User-Agent": "Airshot/1.0" },
  });
  if (!response.ok) return { error: `Fetch failed: ${response.status}` };
  const html = await response.text();
  // Simple text extraction: strip tags, collapse whitespace
  const text = html
    .replace(/<script[^>]*>[\s\S]*?<\/script>/gi, "")
    .replace(/<style[^>]*>[\s\S]*?<\/style>/gi, "")
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 3000);
  return { url, text_content: text };
}

async function queryScreenshots(input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  const params: unknown[] = [userId];
  const where = ["user_id = $1", "status = 'done'"];
  if (input.category) {
    params.push(String(input.category));
    where.push(`category = $${params.length}`);
  }
  if (input.search) {
    params.push(likePattern(String(input.search)));
    const p = `$${params.length}`;
    where.push(`(title ILIKE ${p} OR summary ILIKE ${p})`);
  }
  params.push(clampLimit(input.limit, 10));
  const { rows } = await pool.query<ScreenshotRow>(
    `SELECT id, title, category, summary, extracted_data, source_url, created_at
     FROM screenshots
     WHERE ${where.join(" AND ")}
     ORDER BY created_at DESC
     LIMIT $${params.length}`,
    params
  );
  return { screenshots: rows, count: rows.length };
}

async function getScreenshotDetail(screenshotId: unknown, userId: string): Promise<Record<string, unknown>> {
  if (!isUuid(screenshotId)) return { error: "Screenshot not found" };
  const { rows } = await pool.query(
    "SELECT * FROM screenshots WHERE id = $1 AND user_id = $2",
    [screenshotId, userId]
  );
  return rows[0] ?? { error: "Screenshot not found" };
}

async function queryAutomations(input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  const params: unknown[] = [userId];
  const where = ["user_id = $1"];
  if (input.status) {
    params.push(String(input.status));
    where.push(`status = $${params.length}`);
  }
  if (input.type) {
    params.push(String(input.type));
    where.push(`type = $${params.length}`);
  }
  if (input.screenshot_id) {
    if (!isUuid(input.screenshot_id)) return { error: "Invalid screenshot_id" };
    params.push(input.screenshot_id);
    where.push(`screenshot_id = $${params.length}`);
  }
  const { rows } = await pool.query<AutomationRow>(
    `SELECT id, screenshot_id, type, status, config, last_checked_at, triggered_at, trigger_data, created_at
     FROM automations
     WHERE ${where.join(" AND ")}
     ORDER BY created_at DESC
     LIMIT 20`,
    params
  );
  return { automations: rows, count: rows.length };
}

async function getAutomationChecks(input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  const denied = { error: "Automation not found or access denied" };
  const automationId = input.automation_id;
  if (!isUuid(automationId)) return denied;

  const owned = await pool.query(
    "SELECT id FROM automations WHERE id = $1 AND user_id = $2",
    [automationId, userId]
  );
  if (!owned.rows[0]) return denied;

  const { rows } = await pool.query<CheckRow>(
    `SELECT ch.id, ch.result, ch.triggered, ch.checked_at
     FROM automation_checks ch
     JOIN automations a ON a.id = ch.automation_id
     WHERE ch.automation_id = $1 AND a.user_id = $2
     ORDER BY ch.checked_at DESC
     LIMIT $3`,
    [automationId, userId, clampLimit(input.limit, 10)]
  );
  return { checks: rows, count: rows.length };
}

async function createAutomation(input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  if (typeof input.type !== "string" || !input.type) return { error: "type is required" };

  let screenshotId: string | null = null;
  if (input.screenshot_id) {
    const requested = input.screenshot_id;
    if (!isUuid(requested)) return { error: "Screenshot not found" };
    const owned = await pool.query(
      "SELECT id FROM screenshots WHERE id = $1 AND user_id = $2",
      [requested, userId]
    );
    if (!owned.rows[0]) return { error: "Screenshot not found" };
    screenshotId = requested;
  }

  const automationConfig = {
    description: input.description,
    ...(isPlainObject(input.config) ? input.config : {}),
  };
  const { rows } = await pool.query(
    `INSERT INTO automations (user_id, screenshot_id, type, status, config)
     VALUES ($1, $2, $3, 'active', $4)
     RETURNING id, type, status`,
    [userId, screenshotId, input.type, automationConfig]
  );
  return {
    success: true,
    automation: rows[0],
    message: `Automation "${input.description}" created successfully`,
  };
}

async function manageCollection(input: ToolInput, userId: string): Promise<Record<string, unknown>> {
  if (input.action === "create") {
    const name = String(input.name ?? "").trim();
    if (!name) return { error: "name is required" };
    const { rows } = await pool.query(
      `INSERT INTO collections (user_id, name, type, icon)
       VALUES ($1, $2, 'manual', $3)
       RETURNING id, name`,
      [userId, name, String(input.icon || "folder")]
    );
    return { success: true, collection: rows[0] };
  }

  if (input.action === "add_item") {
    const collectionId = input.collection_id;
    const screenshotId = input.screenshot_id;
    if (!isUuid(collectionId) || !isUuid(screenshotId)) {
      return { error: "Collection or screenshot not found" };
    }
    // Both the collection and the screenshot must belong to the caller.
    const check = await pool.query(
      `SELECT
         EXISTS (SELECT 1 FROM collections WHERE id = $1 AND user_id = $3) AS has_collection,
         EXISTS (SELECT 1 FROM screenshots WHERE id = $2 AND user_id = $3) AS has_screenshot`,
      [collectionId, screenshotId, userId]
    );
    if (!check.rows[0].has_collection || !check.rows[0].has_screenshot) {
      return { error: "Collection or screenshot not found" };
    }
    await pool.query(
      `INSERT INTO collection_items (collection_id, screenshot_id)
       VALUES ($1, $2)
       ON CONFLICT DO NOTHING`,
      [collectionId, screenshotId]
    );
    return { success: true, message: "Item added to collection" };
  }

  return { error: "Invalid action" };
}

// ─── SSE Helpers ─────────────────────────────────────────────

function sendEvent(res: Response, type: string, data: Record<string, unknown>): void {
  if (res.writableEnded || res.destroyed) return;
  res.write(`data: ${JSON.stringify({ type, ...data })}\n\n`);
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

// ─── Agent Loop ──────────────────────────────────────────────

// Streams one model turn to the client and returns the assembled content blocks.
async function streamTurn(
  res: Response,
  system: string,
  messages: Message[],
  signal: AbortSignal
): Promise<{ content: ContentBlock[]; stopReason: string | null }> {
  const upstream = await anthropicRequest(
    { model: MODEL, max_tokens: 2048, stream: true, system, messages, tools },
    signal
  );

  const content: ContentBlock[] = [];
  let text: TextBlock | null = null;
  let tool: { block: ToolUseBlock; json: string[] } | null = null;
  let stopReason: string | null = null;

  await readAnthropicStream(upstream, async (event) => {
    switch (event.type) {
      case "content_block_start": {
        const block = event.content_block;
        text = null;
        tool = null;
        if (block?.type === "tool_use") {
          tool = {
            block: { type: "tool_use", id: block.id ?? "", name: block.name ?? "", input: {} },
            json: [],
          };
          sendEvent(res, "tool_start", {
            tool: block.name,
            description: describeToolStart(block.name ?? ""),
          });
        } else if (block?.type === "text") {
          text = { type: "text", text: "" };
        }
        break;
      }
      case "content_block_delta": {
        const delta = event.delta;
        if (delta?.type === "text_delta") {
          const chunk = delta.text ?? "";
          if (text) text.text += chunk;
          sendEvent(res, "text", { content: chunk });
        } else if (delta?.type === "input_json_delta" && tool) {
          tool.json.push(delta.partial_json ?? "");
        }
        break;
      }
      case "content_block_stop": {
        if (text) {
          content.push(text);
          text = null;
        } else if (tool) {
          let input: ToolInput = {};
          try {
            input = JSON.parse(tool.json.join(""));
          } catch {
            // Malformed tool input: fall back to empty input, as the source did.
          }
          content.push({ ...tool.block, input });
          tool = null;
        }
        break;
      }
      case "message_delta": {
        stopReason = event.delta?.stop_reason ?? stopReason;
        break;
      }
      case "error": {
        throw new Error(event.error?.message ?? "Anthropic stream error");
      }
    }
  });

  return { content, stopReason };
}

async function runAgentLoop(args: {
  res: Response;
  userId: string;
  messages: Message[];
  system: string;
  signal: AbortSignal;
}): Promise<void> {
  const { res, userId, messages, system, signal } = args;
  const actionsTaken: Array<{ tool: string; input: ToolInput; summary: string }> = [];
  let finalText = "";
  let iteration = 0;

  while (iteration < MAX_ITERATIONS && !signal.aborted) {
    iteration++;
    sendEvent(res, "status", {
      content: iteration === 1 ? "Analyzing your request..." : "Processing results...",
    });

    const turn = await streamTurn(res, system, messages, signal);
    finalText = turn.content.filter(isTextBlock).map((b) => b.text).join("");
    const toolCalls = turn.content.filter(isToolUseBlock);

    if (turn.stopReason !== "tool_use" || toolCalls.length === 0) break;

    const toolResults: ToolResultBlock[] = [];
    for (const call of toolCalls) {
      sendEvent(res, "tool_start", {
        tool: call.name,
        description: describeToolCall(call.name, call.input),
      });

      const parsedResult = await executeTool(call.name, call.input, userId);

      // Emit A2UI components directly to client
      if (call.name === "respond_with_ui") {
        const components = call.input.components;
        if (Array.isArray(components)) {
          // Flatten any "props" nesting: the iOS decoder expects properties at the top level.
          const flatComponents = components.map((c: Record<string, unknown>) => {
            if (c.props && typeof c.props === "object" && !Array.isArray(c.props)) {
              const { props, ...rest } = c;
              return { ...rest, ...(props as Record<string, unknown>) };
            }
            return c;
          });
          sendEvent(res, "components", { components: flatComponents });
        }
      }

      const summary = summarizeToolResult(call.name, parsedResult);
      sendEvent(res, "tool_end", {
        tool: call.name,
        summary,
        success: !parsedResult.error,
      });

      const widget = buildWidgetFromToolResult(call.name, parsedResult, call.input);
      if (widget) sendEvent(res, "widget", { widget });

      toolResults.push({
        type: "tool_result",
        tool_use_id: call.id,
        content: JSON.stringify(parsedResult),
      });

      actionsTaken.push({
        tool: call.name,
        input: call.input,
        summary: describeToolCall(call.name, call.input),
      });
    }

    messages.push({ role: "assistant", content: turn.content });
    messages.push({ role: "user", content: toolResults });
  }

  // Generate follow-up suggestions. Uses the final assistant text of this run.
  try {
    const upstream = await anthropicRequest(
      {
        model: MODEL,
        max_tokens: 200,
        temperature: 0.7,
        system:
          'Generate 2-3 short follow-up question suggestions (max 6 words each) based on the conversation. Return ONLY a JSON array of strings. Example: ["Track this price?", "Compare alternatives?", "Show similar items?"]',
        messages: [
          ...messages.slice(-4),
          { role: "assistant", content: finalText || "I found some results for you." },
        ],
      },
      signal
    );
    const data = (await upstream.json()) as { content: Array<{ type: string; text?: string }> };
    const first = data.content[0];
    const sugText = first?.type === "text" ? first.text ?? "[]" : "[]";
    const sugMatch = sugText.match(/\[[\s\S]*?\]/);
    if (sugMatch) {
      sendEvent(res, "suggestions", { suggestions: JSON.parse(sugMatch[0]) });
    }
  } catch (err) {
    console.log("Suggestions generation skipped:", err);
  }

  sendEvent(res, "done", { actions_taken: actionsTaken });
}

// ─── Route ───────────────────────────────────────────────────

type Handler = (req: AuthedRequest, res: Response) => Promise<void>;
const wrap = (fn: Handler) => (req: AuthedRequest, res: Response) =>
  fn(req, res).catch((err) => {
    console.error(err);
    if (!res.headersSent) res.status(500).json({ error: String(err?.message ?? err) });
  });

router.post("/ask", requireUser, wrap(async (req, res) => {
  const userId = req.userId!;
  const { message, conversation_history } = req.body ?? {};
  if (typeof message !== "string" || !message.trim()) {
    return void res.status(400).json({ error: "message is required" });
  }
  if (!config.anthropicApiKey) {
    return void res.status(500).json({ error: "ANTHROPIC_API_KEY is not configured" });
  }

  // Load context: recent screenshots and active automations for this user only.
  const [shots, autos] = await Promise.all([
    pool.query<ScreenshotRow>(
      `SELECT id, title, category, summary, extracted_data, source_url, created_at
       FROM screenshots
       WHERE user_id = $1 AND status = 'done'
       ORDER BY created_at DESC
       LIMIT 20`,
      [userId]
    ),
    pool.query<AutomationRow>(
      `SELECT id, screenshot_id, type, status, config, last_checked_at, triggered_at, trigger_data, created_at
       FROM automations
       WHERE user_id = $1 AND status = ANY($2)
       ORDER BY created_at DESC
       LIMIT 20`,
      [userId, ["active", "triggered"]]
    ),
  ]);

  const screenshotContext = shots.rows
    .map(
      (s, i) =>
        `[${i + 1}] ID:${s.id} | ${s.category} | "${s.title}" | ${s.summary} | Data:${JSON.stringify(s.extracted_data)} | URL:${s.source_url || "none"}`
    )
    .join("\n");

  const automationContext = autos.rows
    .map(
      (a, i) =>
        `[${i + 1}] ID:${a.id} | Type:${a.type} | Status:${a.status} | Screenshot:${a.screenshot_id} | Config:${JSON.stringify(a.config)} | LastChecked:${isoOrNull(a.last_checked_at) || "never"} | Triggered:${isoOrNull(a.triggered_at) || "no"}${a.trigger_data ? ` | TriggerData:${JSON.stringify(a.trigger_data)}` : ""}`
    )
    .join("\n");

  const history: Message[] = (Array.isArray(conversation_history) ? conversation_history : [])
    .filter((m: { role?: unknown; content?: unknown }) =>
      (m?.role === "user" || m?.role === "assistant") && typeof m.content === "string"
    )
    .map((m: { role: "user" | "assistant"; content: string }) => ({ role: m.role, content: m.content }));

  const messages: Message[] = [...history, { role: "user", content: message }];

  // Stop model calls if the client disconnects.
  const abort = new AbortController();
  res.on("close", () => abort.abort());

  res.status(200);
  res.setHeader("Content-Type", "text/event-stream");
  res.setHeader("Cache-Control", "no-cache");
  res.setHeader("Connection", "keep-alive");
  res.flushHeaders();

  try {
    await runAgentLoop({
      res,
      userId,
      messages,
      system: buildSystemPrompt(screenshotContext, automationContext),
      signal: abort.signal,
    });
  } catch (err) {
    // Headers are already sent, so report failures as an SSE error event.
    console.error(err);
    sendEvent(res, "error", { message: String(err) });
  } finally {
    res.end();
  }
}));

export default router;

// ─── Descriptions and widgets (client display helpers) ───────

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
    id: randomUUID(),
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
    id: randomUUID(),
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
    id: randomUUID(),
    type: "screenshot_detail",
    title: "Screenshot Details",
    subtitle: item.category
      ? `Category: ${titleCase(item.category as string)}`
      : undefined,
    items: [item],
  };
}

function buildActionWidget(
  title: string,
  message?: string
): Record<string, unknown> {
  return {
    id: randomUUID(),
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
    id: randomUUID(),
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
  const fallbackId = asString(screenshot.title) || randomUUID();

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
