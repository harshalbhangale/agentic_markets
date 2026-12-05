import Anthropic from "npm:@anthropic-ai/sdk";
import { createClient } from "npm:@supabase/supabase-js@2";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

// ── Types ──────────────────────────────────────────────────────────────────

interface AutomationRow {
  id: string;
  user_id: string;
  screenshot_id: string;
  type: string;
  status: string;
  config: Record<string, unknown>;
  last_checked_at: string | null;
  created_at: string;
}

interface ScreenshotRow {
  id: string;
  title: string;
  category: string;
  summary: string;
  extracted_data: Record<string, unknown>;
  source_url: string | null;
}

interface CheckResult {
  triggered: boolean;
  summary: string;
  details: Record<string, unknown>;
}

// ── Claude check with web search ────────────────────────────────────────────

async function checkAutomation(
  anthropic: Anthropic,
  automation: AutomationRow,
  screenshot: ScreenshotRow
): Promise<CheckResult> {
  const prompt = `You are an automation checker for Airshot, a screenshot intelligence app.

AUTOMATION CONFIG:
- Type: ${automation.type}
- Config: ${JSON.stringify(automation.config)}
- Created: ${automation.created_at}

ORIGINAL SCREENSHOT DATA:
- Title: ${screenshot.title}
- Category: ${screenshot.category}
- Summary: ${screenshot.summary}
- Extracted Data: ${JSON.stringify(screenshot.extracted_data)}
- Source URL: ${screenshot.source_url || "none"}

YOUR TASK:
Search the web to find CURRENT information and determine if this automation's condition has been met.

For each type, here's what to check:
- price_watch: Search for the product's current price. Compare against the target price or original price in config.
- restock: Search whether the product is back in stock.
- flight_status: Search for the flight's current status (delays, gate changes, cancellations).
- reminder: Check if the reminder date/time has arrived or is within the next hour.
- expiry_alert: Check if the expiry date is approaching (within 3 days).
- event: Check if the event is tomorrow or has updates.
- For any other type: Use your best judgment based on the config description.

Return ONLY valid JSON (no markdown fences):
{
  "triggered": true/false,
  "summary": "Brief human-readable explanation of what you found",
  "details": {
    "current_value": "what you found now (e.g. current price, flight status)",
    "original_value": "what it was before (from screenshot data)",
    "change_description": "what changed",
    "source_url": "URL where you found the info",
    "confidence": 0.0-1.0
  }
}`;

  const response = await anthropic.messages.create({
    model: "claude-sonnet-4-5-20250929",
    max_tokens: 1024,
    messages: [{ role: "user", content: prompt }],
    tools: [
      {
        type: "web_search_20250305",
        name: "web_search",
        max_uses: 3,
      },
    ],
  });

  // Extract text blocks from Claude's response
  let responseText = "";
  for (const block of response.content) {
    if (block.type === "text") {
      responseText += block.text;
    }
  }

  const cleanJson = responseText
    .replace(/```json\n?/g, "")
    .replace(/```\n?/g, "")
    .trim();

  const jsonMatch = cleanJson.match(/\{[\s\S]*\}/);
  if (!jsonMatch) {
    throw new Error("No JSON found in Claude response");
  }

  return JSON.parse(jsonMatch[0]) as CheckResult;
}

// ── Notification helpers ────────────────────────────────────────────────────

function buildNotificationTitle(automation: AutomationRow, result: CheckResult): string {
    switch (automation.type) {
        case "price_watch":
            return result.triggered ? "Price dropped!" : "Price unchanged";
        case "restock":
            return result.triggered ? "Back in stock!" : "Still unavailable";
        case "flight_status":
            return result.triggered ? "Flight update!" : "Flight on time";
        default:
            return result.triggered ? "Automation triggered!" : "No changes";
    }
}

function buildNotificationBody(
    automation: AutomationRow,
    screenshot: ScreenshotRow,
    result: CheckResult
): string {
    const name = (automation.config as Record<string, string>).product_name
        || screenshot.title
        || "Item";
    if (result.triggered) {
        const details = result.details as Record<string, string>;
        if (automation.type === "price_watch" && details.current_value) {
            return `${name} → ${details.current_value}`;
        }
        return `${name}: ${result.summary}`;
    }
    return `${name}: ${result.summary}`;
}

// ── Main handler ───────────────────────────────────────────────────────────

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
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY });

  // This function can be called via cron (no auth) or manually (with auth)
  // For cron invocations, we use service role key and process all users
  // For manual invocations, we can optionally filter by user
  let filterUserId: string | null = null;

  const authHeader = req.headers.get("Authorization");
  if (authHeader) {
    try {
      const body = await req.json().catch(() => ({}));
      filterUserId = (body as Record<string, string>).user_id || null;
    } catch {
      // no body is fine
    }
  }

  // Fetch all active automations (optionally filtered by user)
  let query = supabase
    .from("automations")
    .select("*")
    .eq("status", "active");

  if (filterUserId) {
    query = query.eq("user_id", filterUserId);
  }

  const { data: automations, error: fetchError } = await query;

  if (fetchError) {
    return new Response(JSON.stringify({ error: fetchError.message }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }

  if (!automations || automations.length === 0) {
    return new Response(
      JSON.stringify({ message: "No active automations", processed: 0 }),
      { headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" } }
    );
  }

  // Fetch all related screenshots in one query
  const screenshotIds = [...new Set(automations.map((a: AutomationRow) => a.screenshot_id))];
  const { data: screenshots } = await supabase
    .from("screenshots")
    .select("id, title, category, summary, extracted_data, source_url")
    .in("id", screenshotIds);

  const screenshotMap = new Map<string, ScreenshotRow>();
  for (const s of screenshots || []) {
    screenshotMap.set(s.id, s as ScreenshotRow);
  }

  // Process each automation
  const results: Array<{ id: string; type: string; triggered: boolean; summary: string; error?: string }> = [];

  for (const automation of automations as AutomationRow[]) {
    const screenshot = screenshotMap.get(automation.screenshot_id);
    if (!screenshot) {
      results.push({
        id: automation.id,
        type: automation.type,
        triggered: false,
        summary: "Screenshot not found",
        error: "missing_screenshot",
      });
      continue;
    }

    // Skip if not enough time has elapsed based on check_frequency
    const freq = (automation.config as Record<string, unknown>)?.check_frequency as string || "every_6h";
    const lastChecked = automation.last_checked_at ? new Date(automation.last_checked_at).getTime() : 0;
    const now = Date.now();
    const intervals: Record<string, number> = {
      "hourly": 60 * 60 * 1000,
      "every_6h": 6 * 60 * 60 * 1000,
      "daily": 24 * 60 * 60 * 1000,
      "weekly": 7 * 24 * 60 * 60 * 1000,
    };
    const interval = intervals[freq] || intervals["every_6h"];
    if (lastChecked && (now - lastChecked) < interval * 0.9) {
      results.push({ id: automation.id, type: automation.type, triggered: false, summary: "Skipped (not due)" });
      continue;
    }

    try {
      const checkResult = await checkAutomation(anthropic, automation, screenshot);

      // Insert check record for history/audit
      await supabase.from("automation_checks").insert({
          automation_id: automation.id,
          result: {
              summary: checkResult.summary,
              ...checkResult.details,
          },
          triggered: checkResult.triggered,
      });

      if (checkResult.triggered) {
        // Update automation as triggered
        await supabase
          .from("automations")
          .update({
            status: "triggered",
            triggered_at: new Date().toISOString(),
            last_checked_at: new Date().toISOString(),
            trigger_data: {
              summary: checkResult.summary,
              ...checkResult.details,
              checked_at: new Date().toISOString(),
              notification_title: buildNotificationTitle(automation, checkResult),
              notification_body: buildNotificationBody(automation, screenshot, checkResult),
            },
          })
          .eq("id", automation.id);
      } else {
        // Just update last_checked_at
        await supabase
          .from("automations")
          .update({ last_checked_at: new Date().toISOString() })
          .eq("id", automation.id);
      }

      results.push({
        id: automation.id,
        type: automation.type,
        triggered: checkResult.triggered,
        summary: checkResult.summary,
      });
    } catch (error) {
      // Record failed check
      await supabase.from("automation_checks").insert({
          automation_id: automation.id,
          result: { error: String(error) },
          triggered: false,
      });

      // Update last_checked_at even on error
      await supabase
        .from("automations")
        .update({ last_checked_at: new Date().toISOString() })
        .eq("id", automation.id);

      results.push({
        id: automation.id,
        type: automation.type,
        triggered: false,
        summary: `Error: ${String(error)}`,
        error: String(error),
      });
    }
  }

  const triggered = results.filter((r) => r.triggered).length;

  return new Response(
    JSON.stringify({
      processed: results.length,
      triggered,
      results,
    }),
    {
      headers: {
        "Content-Type": "application/json",
        "Access-Control-Allow-Origin": "*",
      },
    }
  );
});
