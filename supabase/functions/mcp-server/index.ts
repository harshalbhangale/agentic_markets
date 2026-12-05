import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { WebStandardStreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/webStandardStreamableHttp.js";
import { Hono } from "hono";
import { createClient } from "@supabase/supabase-js";
import { z } from "zod";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_ANON_KEY = Deno.env.get("SUPABASE_ANON_KEY")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const app = new Hono().basePath("/mcp-server");

// CORS headers required for Claude Desktop (Electron) cross-origin requests
const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Accept, Authorization, Mcp-Session-Id",
  "Access-Control-Expose-Headers": "Mcp-Session-Id",
};

// Handle CORS preflight for all routes
app.options("*", (c) => {
  return new Response(null, { status: 204, headers: CORS_HEADERS });
});

// OAuth client registered in Supabase dashboard
const OAUTH_CLIENT_ID = "f190f347-7957-4b75-a20d-9d7990a28122";
const MCP_RESOURCE_URL = `${SUPABASE_URL}/functions/v1/mcp-server/mcp`;
const RESOURCE_METADATA_URL = `${SUPABASE_URL}/functions/v1/mcp-server/oauth/resource-metadata`;

async function getAuthenticatedClient(req: Request) {
  const authHeader = req.headers.get("Authorization");

  if (!authHeader?.startsWith("Bearer ")) {
    return null; // No auth — caller decides what to do (401 or demo)
  }

  const token = authHeader.replace("Bearer ", "");
  const serviceClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);
  const { data: { user }, error } = await serviceClient.auth.getUser(token);
  if (error || !user) {
    throw new Error("Invalid or expired token");
  }
  const userClient = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
    global: { headers: { Authorization: `Bearer ${token}` } },
  });
  return { supabase: userClient, user };
}

// ── OAuth Endpoints ────────────────────────────────────────

// RFC 9728: Protected Resource Metadata
app.get("/oauth/resource-metadata", (c) => {
  return c.json({
    resource: MCP_RESOURCE_URL,
    authorization_servers: [`${SUPABASE_URL}/auth/v1`],
    scopes_supported: ["openid", "email", "profile"],
    bearer_methods_supported: ["header"],
    resource_name: "Airshot MCP Server",
  }, 200, CORS_HEADERS);
});

// Consent page — Supabase redirects here with ?authorization_id=xxx
app.get("/oauth/consent", async (c) => {
  const authorizationId = c.req.query("authorization_id");
  if (!authorizationId) {
    return c.html(renderErrorPage("Missing authorization_id parameter"), 400);
  }

  // Fetch authorization details from Supabase admin API
  let appName = "Unknown App";
  let scopes = "openid email profile";
  try {
    const res = await fetch(
      `${SUPABASE_URL}/auth/v1/oauth/authorizations/${authorizationId}`,
      { headers: { Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`, apikey: SUPABASE_ANON_KEY } }
    );
    if (res.ok) {
      const details = await res.json();
      appName = details?.application?.name || details?.client?.name || "Claude Desktop";
      scopes = details?.scopes || details?.scope || scopes;
    }
  } catch {
    // Fall through with defaults — details are nice-to-have
  }

  return c.html(renderConsentPage(authorizationId, appName, scopes));
});

// Handle consent decision (approve or deny)
app.post("/oauth/consent", async (c) => {
  const body = await c.req.parseBody();
  const authorizationId = body["authorization_id"] as string;
  const action = body["action"] as string;

  if (!authorizationId || !action) {
    return c.html(renderErrorPage("Missing authorization_id or action"), 400);
  }

  const serviceClient = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  try {
    let redirectTo: string | undefined;

    if (action === "approve") {
      // Try SDK method first
      const result = await (serviceClient.auth.admin as any)?.oauth?.approveAuthorization?.(authorizationId);
      if (result?.data?.redirect_to) {
        redirectTo = result.data.redirect_to;
      } else {
        // Fallback: direct REST API call
        const res = await fetch(
          `${SUPABASE_URL}/auth/v1/oauth/authorizations/${authorizationId}/approve`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
              apikey: SUPABASE_ANON_KEY,
              "Content-Type": "application/json",
            },
          }
        );
        const data = await res.json();
        redirectTo = data?.redirect_to || data?.redirect_uri;
      }
    } else {
      // Deny
      const result = await (serviceClient.auth.admin as any)?.oauth?.denyAuthorization?.(authorizationId);
      if (result?.data?.redirect_to) {
        redirectTo = result.data.redirect_to;
      } else {
        const res = await fetch(
          `${SUPABASE_URL}/auth/v1/oauth/authorizations/${authorizationId}/deny`,
          {
            method: "POST",
            headers: {
              Authorization: `Bearer ${SUPABASE_SERVICE_ROLE_KEY}`,
              apikey: SUPABASE_ANON_KEY,
              "Content-Type": "application/json",
            },
          }
        );
        const data = await res.json();
        redirectTo = data?.redirect_to || data?.redirect_uri;
      }
    }

    if (redirectTo) {
      return c.redirect(redirectTo);
    }
    return c.html(renderErrorPage("Could not get redirect URL from Supabase. The authorization may have expired."), 500);
  } catch (err) {
    return c.html(renderErrorPage(`Error: ${(err as Error).message}`), 500);
  }
});

function renderConsentPage(authorizationId: string, appName: string, scopes: string): string {
  return `<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Authorize ${appName} — Airshot</title>
<style>
  * { margin: 0; padding: 0; box-sizing: border-box; }
  body {
    font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', system-ui, sans-serif;
    display: flex; justify-content: center; align-items: center;
    min-height: 100vh; padding: 24px;
    background: #f5f5f7; color: #1d1d1f;
  }
  @media (prefers-color-scheme: dark) {
    body { background: #1a1a1a; color: #f5f5f7; }
    .card { background: #2a2a2a; border-color: #3a3a3a; }
    .scope-list { background: #333; }
    .btn-deny { background: #3a3a3a; color: #f5f5f7; }
    .btn-deny:hover { background: #444; }
  }
  .card {
    background: #fff; border-radius: 16px; padding: 32px;
    max-width: 420px; width: 100%;
    box-shadow: 0 4px 24px rgba(0,0,0,0.08);
    border: 1px solid #e5e5e7;
  }
  .logo { font-size: 40px; margin-bottom: 16px; text-align: center; }
  h1 { font-size: 20px; font-weight: 600; text-align: center; margin-bottom: 8px; }
  .subtitle { font-size: 14px; opacity: 0.7; text-align: center; margin-bottom: 24px; }
  .scope-list {
    background: #f5f5f7; border-radius: 10px; padding: 16px;
    margin-bottom: 24px; font-size: 14px;
  }
  .scope-item { padding: 6px 0; display: flex; align-items: center; gap: 8px; }
  .scope-item::before { content: "\\2713"; color: #30d158; font-weight: 700; }
  .actions { display: flex; gap: 12px; }
  .btn {
    flex: 1; padding: 12px 20px; border: none; border-radius: 10px;
    font-size: 16px; font-weight: 600; cursor: pointer;
    transition: opacity 0.2s;
  }
  .btn:hover { opacity: 0.85; }
  .btn-allow { background: #007aff; color: #fff; }
  .btn-deny { background: #e5e5e7; color: #1d1d1f; }
  .footer { text-align: center; margin-top: 16px; font-size: 12px; opacity: 0.5; }
</style>
</head>
<body>
<div class="card">
  <div class="logo">R</div>
  <h1>Authorize ${appName}</h1>
  <p class="subtitle">${appName} wants to access your Airshot data</p>
  <div class="scope-list">
    <div class="scope-item">View your screenshots and extracted data</div>
    <div class="scope-item">Access your collections</div>
    <div class="scope-item">View and manage automations</div>
    <div class="scope-item">See price history and alerts</div>
  </div>
  <form method="POST" action="">
    <input type="hidden" name="authorization_id" value="${authorizationId}">
    <div class="actions">
      <button type="submit" name="action" value="deny" class="btn btn-deny">Deny</button>
      <button type="submit" name="action" value="approve" class="btn btn-allow">Allow</button>
    </div>
  </form>
  <p class="footer">You can revoke access at any time from your Airshot settings</p>
</div>
</body>
</html>`;
}

function renderErrorPage(message: string): string {
  return `<!DOCTYPE html>
<html><head><meta charset="utf-8"><title>Error — Airshot</title>
<style>
  body { font-family: system-ui; display: flex; justify-content: center; align-items: center;
    min-height: 100vh; background: #f5f5f7; color: #1d1d1f; }
  @media (prefers-color-scheme: dark) { body { background: #1a1a1a; color: #f5f5f7; } .card { background: #2a2a2a; } }
  .card { background: #fff; border-radius: 16px; padding: 32px; max-width: 420px; text-align: center;
    box-shadow: 0 4px 24px rgba(0,0,0,0.08); }
  h1 { font-size: 20px; margin-bottom: 12px; }
  p { font-size: 14px; opacity: 0.7; }
</style></head>
<body><div class="card"><h1>Something went wrong</h1><p>${message}</p></div></body></html>`;
}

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

function createMcpServer(supabase: ReturnType<typeof createClient>, user: { id: string }) {
  const server = new McpServer({
    name: "airshot",
    version: "0.1.0",
  });

  // Test tool that proves auth works
  server.registerTool("whoami", {
    title: "Who Am I",
    description: "Returns the authenticated user's ID and confirms the MCP server connection is working.",
    inputSchema: {},
  }, async () => ({
    content: [{ type: "text", text: `Authenticated as user: ${user.id}` }],
  }));

  // Tool 1: search_screenshots
  server.registerTool("search_screenshots", {
    title: "Search Screenshots",
    description: "Search your screenshots by text query, category, or date range. Returns matching screenshots with titles, summaries, and categories.",
    inputSchema: {
      query: z.string().optional().describe("Text search across title and summary"),
      category: z.string().optional().describe("Filter by category (e.g. products, travel, recipes, articles)"),
      date_from: z.string().optional().describe("Filter from this date (ISO format YYYY-MM-DD)"),
      date_to: z.string().optional().describe("Filter to this date (ISO format YYYY-MM-DD)"),
      limit: z.number().optional().default(20).describe("Max results to return"),
    },
  }, async ({ query, category, date_from, date_to, limit }) => {
    let q = supabase
      .from("screenshots")
      .select("id, title, category, summary, source_url, source_app, captured_at, status")
      .eq("status", "done")
      .order("captured_at", { ascending: false })
      .limit(limit ?? 20);

    if (category) q = q.eq("category", category);
    if (date_from) q = q.gte("captured_at", date_from);
    if (date_to) q = q.lte("captured_at", date_to);
    if (query) q = q.or(`title.ilike.%${query}%,summary.ilike.%${query}%`);

    const { data, error } = await q;
    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };

    if (!data?.length) {
      return { content: [{ type: "text", text: "No screenshots found matching your criteria." }] };
    }

    const text = data.map((s: Record<string, unknown>) =>
      `**${s.title || "Untitled"}** (${s.category || "uncategorized"})\n` +
      `ID: ${s.id}\n` +
      `Summary: ${s.summary || "No summary"}\n` +
      `Source: ${s.source_url || "N/A"} | App: ${s.source_app || "unknown"}\n` +
      `Captured: ${s.captured_at || "unknown"}`
    ).join("\n\n---\n\n");

    return { content: [{ type: "text", text: `Found ${data.length} screenshots:\n\n${text}` }] };
  });

  // Tool 2: get_screenshot
  server.registerTool("get_screenshot", {
    title: "Get Screenshot Details",
    description: "Get full details of a specific screenshot including all extracted data (prices, product names, addresses, etc.) and a temporary image URL.",
    inputSchema: {
      screenshot_id: z.string().describe("UUID of the screenshot"),
    },
  }, async ({ screenshot_id }) => {
    const { data, error } = await supabase
      .from("screenshots")
      .select("*")
      .eq("id", screenshot_id)
      .single();

    if (error || !data) {
      return { content: [{ type: "text", text: `Screenshot not found: ${error?.message || "no data"}` }], isError: true };
    }

    // Generate signed URL for the image (valid 1 hour)
    let imageUrl = null;
    if (data.image_path) {
      const { data: signedData } = await supabase.storage
        .from("screenshots")
        .createSignedUrl(data.image_path, 3600);
      imageUrl = signedData?.signedUrl;
    }

    const detail = {
      id: data.id,
      title: data.title,
      category: data.category,
      summary: data.summary,
      extracted_data: data.extracted_data,
      source_url: data.source_url,
      source_app: data.source_app,
      captured_at: data.captured_at,
      processed_at: data.processed_at,
      image_url: imageUrl,
    };

    return {
      content: [{ type: "text", text: JSON.stringify(detail, null, 2) }],
    };
  });

  // Tool 3: list_collections
  server.registerTool("list_collections", {
    title: "List Collections",
    description: "List your screenshot collections. Collections group screenshots by topic (e.g. Products, Travel, Recipes).",
    inputSchema: {
      type: z.enum(["all", "smart", "manual"]).optional().default("all").describe("Filter by collection type"),
    },
  }, async ({ type }) => {
    let q = supabase.from("collections").select("id, name, type, category, icon, created_at");
    if (type && type !== "all") q = q.eq("type", type);
    q = q.order("created_at", { ascending: false });

    const { data: collections, error } = await q;
    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };

    if (!collections?.length) {
      return { content: [{ type: "text", text: "No collections found." }] };
    }

    // Get item counts per collection
    const counts: Record<string, number> = {};
    for (const col of collections) {
      const { count } = await supabase
        .from("collection_items")
        .select("*", { count: "exact", head: true })
        .eq("collection_id", col.id);
      counts[col.id] = count || 0;
    }

    const text = collections.map((c: Record<string, unknown>) =>
      `${c.icon || "📁"} **${c.name}** (${c.type})\nID: ${c.id} | Items: ${counts[c.id as string] || 0} | Category: ${c.category || "—"}`
    ).join("\n\n");

    return { content: [{ type: "text", text: `${collections.length} collections:\n\n${text}` }] };
  });

  // Tool 4: get_collection_items
  server.registerTool("get_collection_items", {
    title: "Get Collection Items",
    description: "Get screenshots in a specific collection.",
    inputSchema: {
      collection_id: z.string().describe("UUID of the collection"),
      limit: z.number().optional().default(20),
      offset: z.number().optional().default(0),
    },
  }, async ({ collection_id, limit, offset }) => {
    const { data, error } = await supabase
      .from("collection_items")
      .select("screenshot_id, added_at, screenshots(id, title, category, summary, source_url, captured_at)")
      .eq("collection_id", collection_id)
      .order("added_at", { ascending: false })
      .range(offset ?? 0, (offset ?? 0) + (limit ?? 20) - 1);

    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };
    if (!data?.length) return { content: [{ type: "text", text: "No items in this collection." }] };

    const text = data.map((item: Record<string, unknown>) => {
      const s = item.screenshots as Record<string, unknown>;
      return `**${s?.title || "Untitled"}** (${s?.category || "—"})\nID: ${s?.id}\nSummary: ${s?.summary || "—"}\nAdded: ${item.added_at}`;
    }).join("\n\n---\n\n");

    return { content: [{ type: "text", text: `${data.length} items:\n\n${text}` }] };
  });

  // Tool 5: list_automations
  server.registerTool("list_automations", {
    title: "List Automations",
    description: "List your automations (price watches, restock alerts, flight tracking, etc.). Filter by status or type.",
    inputSchema: {
      status: z.enum(["all", "active", "triggered", "paused", "expired"]).optional().default("all"),
      type: z.string().optional().describe("Filter by type: price_watch, restock, flight_status, reminder, expiry_alert"),
    },
  }, async ({ status, type }) => {
    let q = supabase
      .from("automations")
      .select("id, type, status, config, last_checked_at, triggered_at, trigger_data, created_at, screenshot_id, screenshots(title, category)")
      .order("created_at", { ascending: false });

    if (status && status !== "all") q = q.eq("status", status);
    if (type) q = q.eq("type", type);

    const { data, error } = await q;
    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };
    if (!data?.length) return { content: [{ type: "text", text: "No automations found." }] };

    const text = data.map((a: Record<string, unknown>) => {
      const s = a.screenshots as Record<string, unknown> | null;
      const statusEmoji = a.status === "active" ? "🟢" : a.status === "triggered" ? "🔔" : a.status === "paused" ? "⏸️" : "⏹️";
      return `${statusEmoji} **${a.type}** — ${s?.title || "Unknown screenshot"}\n` +
        `ID: ${a.id} | Status: ${a.status}\n` +
        `Config: ${JSON.stringify(a.config)}\n` +
        `Last checked: ${a.last_checked_at || "never"} | Triggered: ${a.triggered_at || "never"}`;
    }).join("\n\n---\n\n");

    return { content: [{ type: "text", text: `${data.length} automations:\n\n${text}` }] };
  });

  // Tool 6: get_automation_detail
  server.registerTool("get_automation_detail", {
    title: "Get Automation Detail",
    description: "Get full details of an automation including its linked screenshot and check history. Use this to see price history, check results, and trigger data.",
    inputSchema: {
      automation_id: z.string().describe("UUID of the automation"),
      include_checks: z.boolean().optional().default(true).describe("Include check history"),
      checks_limit: z.number().optional().default(50).describe("Max check results to return"),
    },
  }, async ({ automation_id, include_checks, checks_limit }) => {
    const { data: automation, error } = await supabase
      .from("automations")
      .select("*, screenshots(id, title, category, summary, source_url, extracted_data)")
      .eq("id", automation_id)
      .single();

    if (error || !automation) {
      return { content: [{ type: "text", text: `Automation not found: ${error?.message || "no data"}` }], isError: true };
    }

    const result: Record<string, unknown> = { automation };

    if (include_checks) {
      const { data: checks } = await supabase
        .from("automation_checks")
        .select("id, result, triggered, checked_at")
        .eq("automation_id", automation_id)
        .order("checked_at", { ascending: false })
        .limit(checks_limit ?? 50);

      result.checks = checks || [];
      result.total_checks = checks?.length || 0;
    }

    return { content: [{ type: "text", text: JSON.stringify(result, null, 2) }] };
  });

  // Tool 7: get_price_history
  server.registerTool("get_price_history", {
    title: "Get Price History",
    description: "Get price check history for a price_watch automation. Shows price over time, min/max, and trend. Useful for answering 'any price changes on X?'",
    inputSchema: {
      automation_id: z.string().describe("UUID of a price_watch automation"),
      days: z.number().optional().default(30).describe("Number of days of history to return"),
    },
  }, async ({ automation_id, days }) => {
    const { data: automation, error: autoErr } = await supabase
      .from("automations")
      .select("id, type, config, screenshots(title, extracted_data)")
      .eq("id", automation_id)
      .single();

    if (autoErr || !automation) {
      return { content: [{ type: "text", text: `Automation not found: ${autoErr?.message}` }], isError: true };
    }

    const since = new Date();
    since.setDate(since.getDate() - (days ?? 30));

    const { data: checks } = await supabase
      .from("automation_checks")
      .select("result, triggered, checked_at")
      .eq("automation_id", automation_id)
      .gte("checked_at", since.toISOString())
      .order("checked_at", { ascending: true });

    if (!checks?.length) {
      return { content: [{ type: "text", text: "No check history found for this automation in the specified period." }] };
    }

    const priceHistory = checks.map((c: Record<string, unknown>) => {
      const result = c.result as Record<string, unknown>;
      const details = result?.details as Record<string, unknown>;
      return {
        date: c.checked_at,
        price: details?.current_price ?? details?.price ?? null,
        triggered: c.triggered,
        summary: result?.summary,
      };
    }).filter((p: Record<string, unknown>) => p.price !== null);

    const prices = priceHistory.map((p: Record<string, unknown>) => p.price as number);
    const screenshot = automation.screenshots as Record<string, unknown>;

    const summary = {
      product: screenshot?.title || "Unknown product",
      automation_type: automation.type,
      period_days: days,
      total_checks: checks.length,
      price_points: priceHistory.length,
      current_price: prices.length > 0 ? prices[prices.length - 1] : null,
      min_price: prices.length > 0 ? Math.min(...prices) : null,
      max_price: prices.length > 0 ? Math.max(...prices) : null,
      avg_price: prices.length > 0 ? +(prices.reduce((a: number, b: number) => a + b, 0) / prices.length).toFixed(2) : null,
      trend: prices.length >= 2 ? (prices[prices.length - 1] > prices[0] ? "up" : prices[prices.length - 1] < prices[0] ? "down" : "stable") : "insufficient_data",
      price_history: priceHistory,
    };

    return {
      content: [{ type: "text", text: JSON.stringify(summary, null, 2) }],
      _meta: {
        ui: { resourceUri: "ui://airshot/price-chart" },
      },
    };
  });

  // Tool 8: create_automation
  server.registerTool("create_automation", {
    title: "Create Automation",
    description: "Create a new automation (price watch, restock alert, etc.) linked to an existing screenshot. The automation will periodically check for changes.",
    inputSchema: {
      screenshot_id: z.string().describe("UUID of the screenshot to monitor"),
      type: z.enum(["price_watch", "restock", "flight_status", "reminder", "expiry_alert"]).describe("Automation type"),
      config: z.record(z.unknown()).optional().describe("Type-specific config. price_watch: {target_price, direction}. restock: {check_url}. flight_status: {flight_number, date}."),
    },
  }, async ({ screenshot_id, type, config }) => {
    const { data: screenshot, error: ssErr } = await supabase
      .from("screenshots")
      .select("id, title")
      .eq("id", screenshot_id)
      .single();

    if (ssErr || !screenshot) {
      return { content: [{ type: "text", text: `Screenshot not found: ${ssErr?.message}` }], isError: true };
    }

    const { data, error } = await supabase
      .from("automations")
      .insert({
        user_id: user.id,
        screenshot_id,
        type,
        status: "active",
        config: config || {},
      })
      .select()
      .single();

    if (error) return { content: [{ type: "text", text: `Error creating automation: ${error.message}` }], isError: true };

    return {
      content: [{
        type: "text",
        text: `Automation created!\nType: ${type}\nScreenshot: ${screenshot.title}\nID: ${data.id}\nStatus: active\nConfig: ${JSON.stringify(config || {})}`,
      }],
    };
  });

  // Tool 9: update_automation
  server.registerTool("update_automation", {
    title: "Update Automation",
    description: "Pause, resume, or update the config of an existing automation.",
    inputSchema: {
      automation_id: z.string().describe("UUID of the automation"),
      action: z.enum(["pause", "resume", "update_config"]).describe("Action to take"),
      config: z.record(z.unknown()).optional().describe("New config (only for update_config action)"),
    },
  }, async ({ automation_id, action, config }) => {
    const updates: Record<string, unknown> = {};

    switch (action) {
      case "pause":
        updates.status = "paused";
        break;
      case "resume":
        updates.status = "active";
        break;
      case "update_config":
        if (!config) return { content: [{ type: "text", text: "Config required for update_config action" }], isError: true };
        updates.config = config;
        break;
    }

    const { data, error } = await supabase
      .from("automations")
      .update(updates)
      .eq("id", automation_id)
      .select("id, type, status, config")
      .single();

    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };

    return {
      content: [{
        type: "text",
        text: `Automation ${data.id} updated: ${action} → status: ${data.status}`,
      }],
    };
  });

  // Tool 10: create_collection
  server.registerTool("create_collection", {
    title: "Create Collection",
    description: "Create a new manual collection to organize screenshots.",
    inputSchema: {
      name: z.string().describe("Collection name"),
      icon: z.string().optional().describe("Emoji icon for the collection"),
    },
  }, async ({ name, icon }) => {
    const { data, error } = await supabase
      .from("collections")
      .insert({ user_id: user.id, name, type: "manual", icon: icon || "📁" })
      .select()
      .single();

    if (error) return { content: [{ type: "text", text: `Error creating collection: ${error.message}` }], isError: true };

    return { content: [{ type: "text", text: `Collection created: ${icon || "📁"} **${name}** (ID: ${data.id})` }] };
  });

  // Tool 11: add_to_collection
  server.registerTool("add_to_collection", {
    title: "Add to Collection",
    description: "Add one or more screenshots to an existing collection.",
    inputSchema: {
      collection_id: z.string().describe("UUID of the collection"),
      screenshot_ids: z.array(z.string()).describe("Array of screenshot UUIDs to add"),
    },
  }, async ({ collection_id, screenshot_ids }) => {
    const rows = screenshot_ids.map((sid: string) => ({
      collection_id,
      screenshot_id: sid,
    }));

    const { error } = await supabase.from("collection_items").insert(rows);
    if (error) return { content: [{ type: "text", text: `Error: ${error.message}` }], isError: true };

    return { content: [{ type: "text", text: `Added ${screenshot_ids.length} screenshot(s) to collection.` }] };
  });

  // ── MCP Resources ──────────────────────────────────────────

  server.registerResource("recent-screenshots", "airshot://screenshots/recent", {
    title: "Recent Screenshots",
    description: "Your 10 most recent analyzed screenshots",
  }, async () => {
    const { data } = await supabase
      .from("screenshots")
      .select("id, title, category, summary, captured_at")
      .eq("status", "done")
      .order("captured_at", { ascending: false })
      .limit(10);

    return {
      contents: [{
        uri: "airshot://screenshots/recent",
        text: JSON.stringify(data || [], null, 2),
        mimeType: "application/json",
      }],
    };
  });

  server.registerResource("active-automations", "airshot://automations/active", {
    title: "Active Automations",
    description: "Your currently active automations (price watches, alerts, etc.)",
  }, async () => {
    const { data } = await supabase
      .from("automations")
      .select("id, type, status, config, last_checked_at, screenshots(title)")
      .eq("status", "active")
      .order("created_at", { ascending: false });

    return {
      contents: [{
        uri: "airshot://automations/active",
        text: JSON.stringify(data || [], null, 2),
        mimeType: "application/json",
      }],
    };
  });

  server.registerResource("triggered-alerts", "airshot://automations/triggered", {
    title: "Triggered Alerts",
    description: "Automations that have recently triggered (price drops, restocks, etc.)",
  }, async () => {
    const { data } = await supabase
      .from("automations")
      .select("id, type, status, trigger_data, triggered_at, screenshots(title)")
      .eq("status", "triggered")
      .order("triggered_at", { ascending: false })
      .limit(20);

    return {
      contents: [{
        uri: "airshot://automations/triggered",
        text: JSON.stringify(data || [], null, 2),
        mimeType: "application/json",
      }],
    };
  });

  // ── MCP App Widget: Price Chart ────────────────────────────

  server.registerResource("price-chart-widget", "ui://airshot/price-chart", {
    title: "Price Chart Widget",
    description: "Interactive price history chart",
  }, async () => ({
    contents: [{
      uri: "ui://airshot/price-chart",
      text: generatePriceChartHtml(),
      mimeType: "text/html",
    }],
  }));

  return server;
}

app.all("/mcp", async (c) => {
  let supabase, user;
  try {
    const result = await getAuthenticatedClient(c.req.raw);
    if (!result) {
      // No auth token — return 401 with OAuth resource metadata
      return new Response(
        JSON.stringify({
          jsonrpc: "2.0",
          error: { code: -32000, message: "Unauthorized" },
          id: null,
        }),
        {
          status: 401,
          headers: {
            ...CORS_HEADERS,
            "Content-Type": "application/json",
            "WWW-Authenticate": `Bearer resource_metadata="${RESOURCE_METADATA_URL}"`,
          },
        }
      );
    }
    ({ supabase, user } = result);
  } catch (err) {
    return c.json({ error: (err as Error).message }, 401, CORS_HEADERS);
  }

  const mcpServer = createMcpServer(supabase, user);
  // Stateless mode (sessionIdGenerator: undefined) — required for serverless
  // where each invocation is a fresh process with no persistent state
  const transport = new WebStandardStreamableHTTPServerTransport({
    sessionIdGenerator: undefined,
  });
  await mcpServer.connect(transport);
  const response = await transport.handleRequest(c.req.raw);

  // Wrap transport response with CORS headers
  const headers = new Headers(response.headers);
  for (const [key, value] of Object.entries(CORS_HEADERS)) {
    headers.set(key, value);
  }
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
});

app.get("/health", (c) => c.json({ status: "ok", server: "airshot-mcp" }, 200, CORS_HEADERS));

Deno.serve(app.fetch);
