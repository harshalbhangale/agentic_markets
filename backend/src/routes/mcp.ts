import express, { Router, type NextFunction, type Request, type Response } from "express";
import { requireUser, type AuthedRequest } from "../auth.js";
import { pool } from "../db.js";
import { downloadUrl } from "../storage.js";

// Airshot MCP server (Model Context Protocol) over HTTP.
// Ported from supabase/functions/mcp-server/index.ts.
//
// Differences from the source:
// - Auth: Supabase Auth tokens are replaced by Privy bearer tokens via requireUser.
// - Data: Supabase client calls are replaced by parameterized SQL scoped to req.userId.
// - Transport: implemented directly as stateless JSON-RPC 2.0 over POST, because
//   @modelcontextprotocol/sdk and zod are not dependencies of this backend.
// - The Supabase OAuth consent and resource-metadata endpoints are not ported.

const SERVER_INFO = { name: "airshot", version: "0.1.0" };
const SUPPORTED_PROTOCOL_VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05"];
const LATEST_PROTOCOL_VERSION = "2025-06-18";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Accept, Authorization, Mcp-Session-Id",
  "Access-Control-Expose-Headers": "Mcp-Session-Id",
};

type Row = Record<string, any>;
type Json = Record<string, any>;

interface ToolResult {
  content: { type: "text"; text: string }[];
  isError?: boolean;
  _meta?: Json;
}

interface Tool {
  name: string;
  title: string;
  description: string;
  inputSchema: Json;
  run: (args: Json, userId: string) => Promise<ToolResult>;
}

interface ResourceDef {
  uri: string;
  name: string;
  title: string;
  description: string;
  mimeType: string;
  read: (userId: string) => Promise<string>;
}

function reply(text: string, isError = false): ToolResult {
  return isError
    ? { content: [{ type: "text", text }], isError: true }
    : { content: [{ type: "text", text }] };
}

// pg returns timestamptz as Date objects; the source printed ISO strings.
function ts(v: unknown): unknown {
  return v instanceof Date ? v.toISOString() : v;
}

function escapeLike(s: string): string {
  return s.replace(/[\\%_]/g, (m) => "\\" + m);
}

function clampInt(n: number, min: number): number {
  return Math.max(min, Math.floor(n));
}

function isPlainObject(v: unknown): v is Json {
  return typeof v === "object" && v !== null && !Array.isArray(v);
}

// Minimal JSON Schema argument check covering the shapes used by the tools below.
// Applies defaults and rejects wrong types or enum values.
function checkValue(prop: Json, v: unknown, path: string): void {
  if (prop.enum && !prop.enum.includes(v)) {
    throw new Error(`${path} must be one of: ${prop.enum.join(", ")}`);
  }
  switch (prop.type) {
    case "string":
      if (typeof v !== "string") throw new Error(`${path} must be a string`);
      break;
    case "number":
      if (typeof v !== "number" || !Number.isFinite(v)) throw new Error(`${path} must be a number`);
      break;
    case "boolean":
      if (typeof v !== "boolean") throw new Error(`${path} must be a boolean`);
      break;
    case "object":
      if (!isPlainObject(v)) throw new Error(`${path} must be an object`);
      break;
    case "array":
      if (!Array.isArray(v)) throw new Error(`${path} must be an array`);
      v.forEach((item, i) => checkValue(prop.items ?? {}, item, `${path}[${i}]`));
      break;
  }
}

function checkArgs(schema: Json, input: unknown): Json {
  const value = input ?? {};
  if (!isPlainObject(value)) throw new Error("arguments must be an object");
  const properties: Record<string, Json> = schema.properties ?? {};
  const required: string[] = schema.required ?? [];
  const out: Json = {};
  for (const [key, prop] of Object.entries(properties)) {
    const v = value[key];
    if (v === undefined) {
      if (required.includes(key)) throw new Error(`${key} is required`);
      if ("default" in prop) out[key] = prop.default;
      continue;
    }
    checkValue(prop, v, key);
    out[key] = v;
  }
  return out;
}

const obj = (properties: Json, required: string[] = []): Json => ({
  type: "object",
  properties,
  ...(required.length ? { required } : {}),
});

const AUTOMATION_STATUS_ICON = (status: unknown): string =>
  status === "active" ? "🟢" : status === "triggered" ? "🔔" : status === "paused" ? "⏸️" : "⏹️";

const TOOLS: Tool[] = [
  {
    name: "whoami",
    title: "Who Am I",
    description: "Returns the authenticated user's ID and confirms the MCP server connection is working.",
    inputSchema: obj({}),
    run: async (_a, userId) => reply(`Authenticated as user: ${userId}`),
  },
  {
    name: "search_screenshots",
    title: "Search Screenshots",
    description: "Search your screenshots by text query, category, or date range. Returns matching screenshots with titles, summaries, and categories.",
    inputSchema: obj({
      query: { type: "string", description: "Text search across title and summary" },
      category: { type: "string", description: "Filter by category (e.g. products, travel, recipes, articles)" },
      date_from: { type: "string", description: "Filter from this date (ISO format YYYY-MM-DD)" },
      date_to: { type: "string", description: "Filter to this date (ISO format YYYY-MM-DD)" },
      limit: { type: "number", description: "Max results to return", default: 20 },
    }),
    run: async (a, userId) => {
      const params: unknown[] = [];
      const bind = (v: unknown) => {
        params.push(v);
        return `$${params.length}`;
      };
      const conds = [`user_id = ${bind(userId)}`, "status = 'done'"];
      if (a.category) conds.push(`category = ${bind(a.category)}`);
      if (a.date_from) conds.push(`captured_at >= ${bind(a.date_from)}`);
      if (a.date_to) conds.push(`captured_at <= ${bind(a.date_to)}`);
      if (a.query) {
        const p = bind(`%${escapeLike(a.query)}%`);
        conds.push(`(title ILIKE ${p} OR summary ILIKE ${p})`);
      }
      const { rows } = await pool.query(
        `SELECT id, title, category, summary, source_url, source_app, captured_at, status
         FROM screenshots WHERE ${conds.join(" AND ")}
         ORDER BY captured_at DESC LIMIT ${bind(clampInt(a.limit, 0))}`,
        params
      );
      if (!rows.length) return reply("No screenshots found matching your criteria.");
      const body = rows
        .map((s) =>
          `**${s.title || "Untitled"}** (${s.category || "uncategorized"})\n` +
          `ID: ${s.id}\n` +
          `Summary: ${s.summary || "No summary"}\n` +
          `Source: ${s.source_url || "N/A"} | App: ${s.source_app || "unknown"}\n` +
          `Captured: ${ts(s.captured_at) || "unknown"}`
        )
        .join("\n\n---\n\n");
      return reply(`Found ${rows.length} screenshots:\n\n${body}`);
    },
  },
  {
    name: "get_screenshot",
    title: "Get Screenshot Details",
    description: "Get full details of a specific screenshot including all extracted data (prices, product names, addresses, etc.) and a temporary image URL.",
    inputSchema: obj(
      { screenshot_id: { type: "string", description: "UUID of the screenshot" } },
      ["screenshot_id"]
    ),
    run: async (a, userId) => {
      const { rows } = await pool.query(
        "SELECT * FROM screenshots WHERE id = $1 AND user_id = $2",
        [a.screenshot_id, userId]
      );
      const s = rows[0];
      if (!s) return reply("Screenshot not found: no data", true);

      // Source used a 1 hour signed URL; storage.downloadUrl issues 15 minute URLs.
      let imageUrl: string | null = null;
      if (s.image_path) {
        try {
          imageUrl = await downloadUrl(s.image_path);
        } catch {
          imageUrl = null;
        }
      }

      const detail = {
        id: s.id,
        title: s.title,
        category: s.category,
        summary: s.summary,
        extracted_data: s.extracted_data,
        source_url: s.source_url,
        source_app: s.source_app,
        captured_at: s.captured_at,
        processed_at: s.processed_at,
        image_url: imageUrl,
      };
      return reply(JSON.stringify(detail, null, 2));
    },
  },
  {
    name: "list_collections",
    title: "List Collections",
    description: "List your screenshot collections. Collections group screenshots by topic (e.g. Products, Travel, Recipes).",
    inputSchema: obj({
      type: { type: "string", enum: ["all", "smart", "manual"], default: "all", description: "Filter by collection type" },
    }),
    run: async (a, userId) => {
      const params: unknown[] = [userId];
      let where = "c.user_id = $1";
      if (a.type && a.type !== "all") {
        params.push(a.type);
        where += ` AND c.type = $${params.length}`;
      }
      const { rows } = await pool.query(
        `SELECT c.id, c.name, c.type, c.category, c.icon, c.created_at,
                (SELECT count(*)::int FROM collection_items ci WHERE ci.collection_id = c.id) AS item_count
         FROM collections c WHERE ${where} ORDER BY c.created_at DESC`,
        params
      );
      if (!rows.length) return reply("No collections found.");
      const body = rows
        .map((c) => `${c.icon || "📁"} **${c.name}** (${c.type})\nID: ${c.id} | Items: ${c.item_count || 0} | Category: ${c.category || "—"}`)
        .join("\n\n");
      return reply(`${rows.length} collections:\n\n${body}`);
    },
  },
  {
    name: "get_collection_items",
    title: "Get Collection Items",
    description: "Get screenshots in a specific collection.",
    inputSchema: obj(
      {
        collection_id: { type: "string", description: "UUID of the collection" },
        limit: { type: "number", default: 20 },
        offset: { type: "number", default: 0 },
      },
      ["collection_id"]
    ),
    run: async (a, userId) => {
      // Collection ownership is enforced by the join on c.user_id; screenshot ownership by s.user_id.
      const { rows } = await pool.query(
        `SELECT ci.screenshot_id, ci.added_at, s.title, s.category, s.summary
         FROM collection_items ci
         JOIN collections c ON c.id = ci.collection_id AND c.user_id = $1
         LEFT JOIN screenshots s ON s.id = ci.screenshot_id AND s.user_id = $1
         WHERE ci.collection_id = $2
         ORDER BY ci.added_at DESC LIMIT $3 OFFSET $4`,
        [userId, a.collection_id, clampInt(a.limit, 0), clampInt(a.offset, 0)]
      );
      if (!rows.length) return reply("No items in this collection.");
      const body = rows
        .map((item) =>
          `**${item.title || "Untitled"}** (${item.category || "—"})\n` +
          `ID: ${item.screenshot_id}\n` +
          `Summary: ${item.summary || "—"}\n` +
          `Added: ${ts(item.added_at)}`
        )
        .join("\n\n---\n\n");
      return reply(`${rows.length} items:\n\n${body}`);
    },
  },
  {
    name: "list_automations",
    title: "List Automations",
    description: "List your automations (price watches, restock alerts, flight tracking, etc.). Filter by status or type.",
    inputSchema: obj({
      status: { type: "string", enum: ["all", "active", "triggered", "paused", "expired"], default: "all" },
      type: { type: "string", description: "Filter by type: price_watch, restock, flight_status, reminder, expiry_alert" },
    }),
    run: async (a, userId) => {
      const params: unknown[] = [userId];
      let where = "a.user_id = $1";
      if (a.status && a.status !== "all") {
        params.push(a.status);
        where += ` AND a.status = $${params.length}`;
      }
      if (a.type) {
        params.push(a.type);
        where += ` AND a.type = $${params.length}`;
      }
      const { rows } = await pool.query(
        `SELECT a.id, a.type, a.status, a.config, a.last_checked_at, a.triggered_at,
                s.title AS screenshot_title
         FROM automations a
         LEFT JOIN screenshots s ON s.id = a.screenshot_id AND s.user_id = a.user_id
         WHERE ${where} ORDER BY a.created_at DESC`,
        params
      );
      if (!rows.length) return reply("No automations found.");
      const body = rows
        .map((r) =>
          `${AUTOMATION_STATUS_ICON(r.status)} **${r.type}** — ${r.screenshot_title || "Unknown screenshot"}\n` +
          `ID: ${r.id} | Status: ${r.status}\n` +
          `Config: ${JSON.stringify(r.config)}\n` +
          `Last checked: ${ts(r.last_checked_at) || "never"} | Triggered: ${ts(r.triggered_at) || "never"}`
        )
        .join("\n\n---\n\n");
      return reply(`${rows.length} automations:\n\n${body}`);
    },
  },
  {
    name: "get_automation_detail",
    title: "Get Automation Detail",
    description: "Get full details of an automation including its linked screenshot and check history. Use this to see price history, check results, and trigger data.",
    inputSchema: obj(
      {
        automation_id: { type: "string", description: "UUID of the automation" },
        include_checks: { type: "boolean", default: true, description: "Include check history" },
        checks_limit: { type: "number", default: 50, description: "Max check results to return" },
      },
      ["automation_id"]
    ),
    run: async (a, userId) => {
      const { rows } = await pool.query(
        `SELECT a.*,
                CASE WHEN s.id IS NULL THEN NULL ELSE jsonb_build_object(
                  'id', s.id, 'title', s.title, 'category', s.category, 'summary', s.summary,
                  'source_url', s.source_url, 'extracted_data', s.extracted_data) END AS screenshots
         FROM automations a
         LEFT JOIN screenshots s ON s.id = a.screenshot_id AND s.user_id = a.user_id
         WHERE a.id = $1 AND a.user_id = $2`,
        [a.automation_id, userId]
      );
      const automation = rows[0];
      if (!automation) return reply("Automation not found: no data", true);

      const result: Json = { automation };
      if (a.include_checks) {
        const { rows: checks } = await pool.query(
          `SELECT id, result, triggered, checked_at FROM automation_checks
           WHERE automation_id = $1 ORDER BY checked_at DESC LIMIT $2`,
          [a.automation_id, clampInt(a.checks_limit, 0)]
        );
        result.checks = checks;
        result.total_checks = checks.length;
      }
      return reply(JSON.stringify(result, null, 2));
    },
  },
  {
    name: "get_price_history",
    title: "Get Price History",
    description: "Get price check history for a price_watch automation. Shows price over time, min/max, and trend. Useful for answering 'any price changes on X?'",
    inputSchema: obj(
      {
        automation_id: { type: "string", description: "UUID of a price_watch automation" },
        days: { type: "number", default: 30, description: "Number of days of history to return" },
      },
      ["automation_id"]
    ),
    run: async (a, userId) => {
      const { rows } = await pool.query(
        `SELECT a.id, a.type, a.config, s.title, s.extracted_data
         FROM automations a
         LEFT JOIN screenshots s ON s.id = a.screenshot_id AND s.user_id = a.user_id
         WHERE a.id = $1 AND a.user_id = $2`,
        [a.automation_id, userId]
      );
      const automation = rows[0];
      if (!automation) return reply("Automation not found: no data", true);

      const since = new Date();
      since.setDate(since.getDate() - a.days);

      const { rows: checks } = await pool.query(
        `SELECT result, triggered, checked_at FROM automation_checks
         WHERE automation_id = $1 AND checked_at >= $2 ORDER BY checked_at ASC`,
        [a.automation_id, since.toISOString()]
      );
      if (!checks.length) {
        return reply("No check history found for this automation in the specified period.");
      }

      const priceHistory = checks
        .map((c) => {
          const details = c.result?.details;
          return {
            date: ts(c.checked_at),
            price: details?.current_price ?? details?.price ?? null,
            triggered: c.triggered,
            summary: c.result?.summary,
          };
        })
        .filter((p) => p.price !== null);

      const prices = priceHistory.map((p) => p.price as number);
      const summary = {
        product: automation.title || "Unknown product",
        automation_type: automation.type,
        period_days: a.days,
        total_checks: checks.length,
        price_points: priceHistory.length,
        current_price: prices.length > 0 ? prices[prices.length - 1] : null,
        min_price: prices.length > 0 ? Math.min(...prices) : null,
        max_price: prices.length > 0 ? Math.max(...prices) : null,
        avg_price: prices.length > 0
          ? +(prices.reduce((x: number, y: number) => x + y, 0) / prices.length).toFixed(2)
          : null,
        trend: prices.length >= 2
          ? (prices[prices.length - 1] > prices[0] ? "up" : prices[prices.length - 1] < prices[0] ? "down" : "stable")
          : "insufficient_data",
        price_history: priceHistory,
      };

      return {
        content: [{ type: "text", text: JSON.stringify(summary, null, 2) }],
        _meta: { ui: { resourceUri: "ui://airshot/price-chart" } },
      };
    },
  },
  {
    name: "create_automation",
    title: "Create Automation",
    description: "Create a new automation (price watch, restock alert, etc.) linked to an existing screenshot. The automation will periodically check for changes.",
    inputSchema: obj(
      {
        screenshot_id: { type: "string", description: "UUID of the screenshot to monitor" },
        type: {
          type: "string",
          enum: ["price_watch", "restock", "flight_status", "reminder", "expiry_alert"],
          description: "Automation type",
        },
        config: {
          type: "object",
          additionalProperties: true,
          description: "Type-specific config. price_watch: {target_price, direction}. restock: {check_url}. flight_status: {flight_number, date}.",
        },
      },
      ["screenshot_id", "type"]
    ),
    run: async (a, userId) => {
      const { rows: shots } = await pool.query(
        "SELECT id, title FROM screenshots WHERE id = $1 AND user_id = $2",
        [a.screenshot_id, userId]
      );
      const shot = shots[0];
      if (!shot) return reply("Screenshot not found: no data", true);

      const config = a.config ?? {};
      const { rows } = await pool.query(
        `INSERT INTO automations (user_id, screenshot_id, type, status, config)
         VALUES ($1, $2, $3, 'active', $4::jsonb) RETURNING id`,
        [userId, a.screenshot_id, a.type, JSON.stringify(config)]
      );
      return reply(
        `Automation created!\nType: ${a.type}\nScreenshot: ${shot.title}\nID: ${rows[0].id}\n` +
        `Status: active\nConfig: ${JSON.stringify(config)}`
      );
    },
  },
  {
    name: "update_automation",
    title: "Update Automation",
    description: "Pause, resume, or update the config of an existing automation.",
    inputSchema: obj(
      {
        automation_id: { type: "string", description: "UUID of the automation" },
        action: { type: "string", enum: ["pause", "resume", "update_config"], description: "Action to take" },
        config: { type: "object", additionalProperties: true, description: "New config (only for update_config action)" },
      },
      ["automation_id", "action"]
    ),
    run: async (a, userId) => {
      let setClause: string;
      let value: unknown;
      if (a.action === "pause") {
        setClause = "status = $1";
        value = "paused";
      } else if (a.action === "resume") {
        setClause = "status = $1";
        value = "active";
      } else {
        if (!a.config) return reply("Config required for update_config action", true);
        setClause = "config = $1::jsonb";
        value = JSON.stringify(a.config);
      }
      const { rows } = await pool.query(
        `UPDATE automations SET ${setClause} WHERE id = $2 AND user_id = $3
         RETURNING id, type, status, config`,
        [value, a.automation_id, userId]
      );
      const data = rows[0];
      if (!data) return reply("Error: Automation not found", true);
      return reply(`Automation ${data.id} updated: ${a.action} → status: ${data.status}`);
    },
  },
  {
    name: "create_collection",
    title: "Create Collection",
    description: "Create a new manual collection to organize screenshots.",
    inputSchema: obj(
      {
        name: { type: "string", description: "Collection name" },
        icon: { type: "string", description: "Emoji icon for the collection" },
      },
      ["name"]
    ),
    run: async (a, userId) => {
      const { rows } = await pool.query(
        "INSERT INTO collections (user_id, name, type, icon) VALUES ($1, $2, 'manual', $3) RETURNING id",
        [userId, a.name, a.icon || "📁"]
      );
      return reply(`Collection created: ${a.icon || "📁"} **${a.name}** (ID: ${rows[0].id})`);
    },
  },
  {
    name: "add_to_collection",
    title: "Add to Collection",
    description: "Add one or more screenshots to an existing collection.",
    inputSchema: obj(
      {
        collection_id: { type: "string", description: "UUID of the collection" },
        screenshot_ids: { type: "array", items: { type: "string" }, description: "Array of screenshot UUIDs to add" },
      },
      ["collection_id", "screenshot_ids"]
    ),
    run: async (a, userId) => {
      const { rows: col } = await pool.query(
        "SELECT id FROM collections WHERE id = $1 AND user_id = $2",
        [a.collection_id, userId]
      );
      if (!col.length) return reply("Error: Collection not found", true);

      // The source inserted without checking ownership; every screenshot must belong to the caller.
      const unique = [...new Set<string>(a.screenshot_ids)];
      if (unique.length) {
        const { rows: owned } = await pool.query(
          "SELECT id FROM screenshots WHERE user_id = $1 AND id = ANY($2::uuid[])",
          [userId, unique]
        );
        if (owned.length !== unique.length) {
          return reply("Error: one or more screenshots not found", true);
        }
        await pool.query(
          "INSERT INTO collection_items (collection_id, screenshot_id) SELECT $1::uuid, unnest($2::uuid[])",
          [a.collection_id, a.screenshot_ids]
        );
      }
      return reply(`Added ${a.screenshot_ids.length} screenshot(s) to collection.`);
    },
  },
];

const RESOURCES: ResourceDef[] = [
  {
    uri: "airshot://screenshots/recent",
    name: "recent-screenshots",
    title: "Recent Screenshots",
    description: "Your 10 most recent analyzed screenshots",
    mimeType: "application/json",
    read: async (userId) => {
      const { rows } = await pool.query(
        `SELECT id, title, category, summary, captured_at FROM screenshots
         WHERE user_id = $1 AND status = 'done' ORDER BY captured_at DESC LIMIT 10`,
        [userId]
      );
      return JSON.stringify(rows, null, 2);
    },
  },
  {
    uri: "airshot://automations/active",
    name: "active-automations",
    title: "Active Automations",
    description: "Your currently active automations (price watches, alerts, etc.)",
    mimeType: "application/json",
    read: async (userId) => {
      const { rows } = await pool.query(
        `SELECT a.id, a.type, a.status, a.config, a.last_checked_at,
                CASE WHEN s.id IS NULL THEN NULL ELSE jsonb_build_object('title', s.title) END AS screenshots
         FROM automations a
         LEFT JOIN screenshots s ON s.id = a.screenshot_id AND s.user_id = a.user_id
         WHERE a.user_id = $1 AND a.status = 'active' ORDER BY a.created_at DESC`,
        [userId]
      );
      return JSON.stringify(rows, null, 2);
    },
  },
  {
    uri: "airshot://automations/triggered",
    name: "triggered-alerts",
    title: "Triggered Alerts",
    description: "Automations that have recently triggered (price drops, restocks, etc.)",
    mimeType: "application/json",
    read: async (userId) => {
      const { rows } = await pool.query(
        `SELECT a.id, a.type, a.status, a.trigger_data, a.triggered_at,
                CASE WHEN s.id IS NULL THEN NULL ELSE jsonb_build_object('title', s.title) END AS screenshots
         FROM automations a
         LEFT JOIN screenshots s ON s.id = a.screenshot_id AND s.user_id = a.user_id
         WHERE a.user_id = $1 AND a.status = 'triggered'
         ORDER BY a.triggered_at DESC LIMIT 20`,
        [userId]
      );
      return JSON.stringify(rows, null, 2);
    },
  },
  {
    uri: "ui://airshot/price-chart",
    name: "price-chart-widget",
    title: "Price Chart Widget",
    description: "Interactive price history chart",
    mimeType: "text/html",
    read: async () => generatePriceChartHtml(),
  },
];

function rpcResult(id: string | number | null, result: unknown): Json {
  return { jsonrpc: "2.0", id, result };
}

function rpcError(id: string | number | null, code: number, message: string): Json {
  return { jsonrpc: "2.0", id, error: { code, message } };
}

async function handleRpc(msg: unknown, userId: string): Promise<Json | null> {
  const m = isPlainObject(msg) ? msg : null;
  const id = m && (typeof m.id === "string" || typeof m.id === "number") ? m.id : null;
  if (!m || m.jsonrpc !== "2.0" || typeof m.method !== "string") {
    return rpcError(id, -32600, "Invalid Request");
  }
  // Notifications carry no id and get no response.
  if (m.id === undefined) return null;

  const params: Json = isPlainObject(m.params) ? m.params : {};
  try {
    switch (m.method) {
      case "initialize": {
        const requested = params.protocolVersion;
        const protocolVersion = SUPPORTED_PROTOCOL_VERSIONS.includes(requested)
          ? requested
          : LATEST_PROTOCOL_VERSION;
        return rpcResult(id, {
          protocolVersion,
          capabilities: { tools: {}, resources: {} },
          serverInfo: SERVER_INFO,
        });
      }
      case "ping":
        return rpcResult(id, {});
      case "tools/list":
        return rpcResult(id, {
          tools: TOOLS.map(({ name, title, description, inputSchema }) => ({ name, title, description, inputSchema })),
        });
      case "tools/call": {
        const tool = TOOLS.find((t) => t.name === params.name);
        if (!tool) return rpcError(id, -32602, `Unknown tool: ${String(params.name)}`);
        let args: Json;
        try {
          args = checkArgs(tool.inputSchema, params.arguments);
        } catch (err) {
          return rpcError(id, -32602, `Invalid arguments for ${tool.name}: ${(err as Error).message}`);
        }
        try {
          return rpcResult(id, await tool.run(args, userId));
        } catch (err) {
          // Same shape as the source: tool failures are isError results, not JSON-RPC errors.
          return rpcResult(id, reply(`Error: ${(err as Error).message}`, true));
        }
      }
      case "resources/list":
        return rpcResult(id, {
          resources: RESOURCES.map(({ uri, name, title, description, mimeType }) => ({ uri, name, title, description, mimeType })),
        });
      case "resources/read": {
        const resource = RESOURCES.find((r) => r.uri === params.uri);
        if (!resource) return rpcError(id, -32002, `Resource not found: ${String(params.uri)}`);
        return rpcResult(id, {
          contents: [{ uri: resource.uri, mimeType: resource.mimeType, text: await resource.read(userId) }],
        });
      }
      default:
        return rpcError(id, -32601, `Method not found: ${m.method}`);
    }
  } catch (err) {
    console.error("mcp: request failed:", (err as Error).message);
    return rpcError(id, -32603, "Internal error");
  }
}

const router = Router();

router.use((req: Request, res: Response, next: NextFunction) => {
  for (const [key, value] of Object.entries(CORS_HEADERS)) res.setHeader(key, value);
  if (req.method === "OPTIONS") {
    res.status(204).end();
    return;
  }
  next();
});

// Stateless transport: each POST is an independent JSON-RPC request or batch.
router.post(
  "/",
  requireUser,
  express.json({ limit: "1mb" }),
  async (req: AuthedRequest, res: Response) => {
    try {
      const userId = req.userId;
      if (!userId) {
        res.status(401).json({ error: "Invalid or expired token" });
        return;
      }
      const body: unknown = req.body;
      if (typeof body !== "object" || body === null) {
        res.status(400).json(rpcError(null, -32700, "Parse error"));
        return;
      }
      if (Array.isArray(body)) {
        if (body.length === 0) {
          res.status(400).json(rpcError(null, -32600, "Invalid Request"));
          return;
        }
        const responses = (await Promise.all(body.map((m) => handleRpc(m, userId))))
          .filter((r): r is Json => r !== null);
        if (responses.length === 0) {
          res.status(202).end();
          return;
        }
        res.json(responses);
        return;
      }
      const out = await handleRpc(body, userId);
      if (out === null) {
        res.status(202).end();
        return;
      }
      res.json(out);
    } catch (err) {
      console.error("mcp: request failed:", (err as Error).message);
      if (!res.headersSent) res.status(500).json(rpcError(null, -32603, "Internal error"));
    }
  }
);

// No server-initiated streams or sessions in stateless mode.
router.all("/", (_req: Request, res: Response) => {
  res.status(405).json(rpcError(null, -32000, "Method not allowed."));
});

router.use((err: any, _req: Request, res: Response, _next: NextFunction) => {
  if (err?.type === "entity.parse.failed") {
    res.status(400).json(rpcError(null, -32700, "Parse error"));
    return;
  }
  if (err?.type === "entity.too.large") {
    res.status(413).json(rpcError(null, -32600, "Request too large"));
    return;
  }
  console.error("mcp: unhandled error:", err?.message ?? err);
  res.status(500).json(rpcError(null, -32603, "Internal error"));
});

export default router;

// MCP App widget HTML for the price chart (copied verbatim from the source).
function generatePriceChartHtml(): string {
  return `<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif;
    padding: 16px;
  }
  @media (prefers-color-scheme: dark) {
    body { background: #1a1a1a; color: #e5e5e5; --grid: #333; --line: #60a5fa; --dot: #93c5fd; }
  }
  @media (prefers-color-scheme: light) {
    body { background: #fff; color: #1a1a1a; --grid: #e5e5e7; --line: #2563eb; --dot: #3b82f6; }
  }
  .header { margin-bottom: 12px; }
  .title { font-size: 16px; font-weight: 600; }
  .subtitle { font-size: 13px; opacity: 0.7; margin-top: 2px; }
  .stats { display: flex; gap: 16px; margin-bottom: 16px; }
  .stat { text-align: center; }
  .stat-value { font-size: 20px; font-weight: 700; }
  .stat-label { font-size: 11px; opacity: 0.6; text-transform: uppercase; }
  .trend-up { color: #ef4444; }
  .trend-down { color: #22c55e; }
  .trend-stable { color: #a3a3a3; }
  canvas { width: 100%; height: 200px; }
</style>
</head>
<body>
<div class="header">
  <div class="title" id="productName">Loading...</div>
  <div class="subtitle" id="period"></div>
</div>
<div class="stats">
  <div class="stat"><div class="stat-value" id="currentPrice">-</div><div class="stat-label">Current</div></div>
  <div class="stat"><div class="stat-value" id="minPrice">-</div><div class="stat-label">Min</div></div>
  <div class="stat"><div class="stat-value" id="maxPrice">-</div><div class="stat-label">Max</div></div>
  <div class="stat"><div class="stat-value" id="trendIndicator">-</div><div class="stat-label">Trend</div></div>
</div>
<canvas id="chart"></canvas>
<script type="module">
import { App } from "https://esm.sh/@modelcontextprotocol/ext-apps@latest";

const app = new App();
await app.connect();

app.ontoolresult = (result) => {
  try {
    const data = typeof result.data === "string" ? JSON.parse(result.data) : result.data;
    renderChart(data);
  } catch (e) {
    document.getElementById("productName").textContent = "Error loading data";
  }
};

function renderChart(data) {
  document.getElementById("productName").textContent = data.product || "Product";
  document.getElementById("period").textContent = data.period_days + " day history";
  document.getElementById("currentPrice").textContent = data.current_price != null ? "$" + data.current_price : "-";
  document.getElementById("minPrice").textContent = data.min_price != null ? "$" + data.min_price : "-";
  document.getElementById("maxPrice").textContent = data.max_price != null ? "$" + data.max_price : "-";

  const trendEl = document.getElementById("trendIndicator");
  if (data.trend === "up") { trendEl.textContent = "Up"; trendEl.className = "stat-value trend-up"; }
  else if (data.trend === "down") { trendEl.textContent = "Down"; trendEl.className = "stat-value trend-down"; }
  else { trendEl.textContent = "Stable"; trendEl.className = "stat-value trend-stable"; }

  const history = data.price_history || [];
  if (!history.length) return;

  const canvas = document.getElementById("chart");
  const ctx = canvas.getContext("2d");
  const dpr = window.devicePixelRatio || 1;
  canvas.width = canvas.offsetWidth * dpr;
  canvas.height = canvas.offsetHeight * dpr;
  ctx.scale(dpr, dpr);

  const w = canvas.offsetWidth, h = canvas.offsetHeight;
  const pad = { top: 10, right: 10, bottom: 30, left: 50 };
  const prices = history.map(p => p.price);
  const minP = Math.min(...prices), maxP = Math.max(...prices);
  const range = maxP - minP || 1;

  const style = getComputedStyle(document.body);
  const lineColor = style.getPropertyValue("--line").trim() || "#2563eb";
  const gridColor = style.getPropertyValue("--grid").trim() || "#e5e5e7";
  const dotColor = style.getPropertyValue("--dot").trim() || "#3b82f6";
  const fgColor = style.color;

  // Grid lines
  ctx.strokeStyle = gridColor; ctx.lineWidth = 0.5;
  for (let i = 0; i <= 4; i++) {
    const y = pad.top + (h - pad.top - pad.bottom) * (i / 4);
    ctx.beginPath(); ctx.moveTo(pad.left, y); ctx.lineTo(w - pad.right, y); ctx.stroke();
    ctx.fillStyle = fgColor; ctx.font = "10px system-ui";
    ctx.fillText("$" + (maxP - range * i / 4).toFixed(0), 2, y + 3);
  }

  // Price line
  ctx.strokeStyle = lineColor; ctx.lineWidth = 2; ctx.lineJoin = "round";
  ctx.beginPath();
  history.forEach((p, i) => {
    const x = pad.left + (w - pad.left - pad.right) * (i / (history.length - 1 || 1));
    const y = pad.top + (h - pad.top - pad.bottom) * (1 - (p.price - minP) / range);
    i === 0 ? ctx.moveTo(x, y) : ctx.lineTo(x, y);
  });
  ctx.stroke();

  // Data points
  history.forEach((p, i) => {
    const x = pad.left + (w - pad.left - pad.right) * (i / (history.length - 1 || 1));
    const y = pad.top + (h - pad.top - pad.bottom) * (1 - (p.price - minP) / range);
    ctx.fillStyle = p.triggered ? "#ef4444" : dotColor;
    ctx.beginPath(); ctx.arc(x, y, p.triggered ? 5 : 3, 0, Math.PI * 2); ctx.fill();
  });

  // Date labels
  ctx.fillStyle = fgColor; ctx.font = "10px system-ui";
  [0, Math.floor(history.length / 2), history.length - 1].forEach(i => {
    if (i >= history.length) return;
    const x = pad.left + (w - pad.left - pad.right) * (i / (history.length - 1 || 1));
    const d = new Date(history[i].date);
    ctx.fillText(d.toLocaleDateString("en-US", { month: "short", day: "numeric" }), x - 15, h - 5);
  });
}
</script>
</body>
</html>`;
}
