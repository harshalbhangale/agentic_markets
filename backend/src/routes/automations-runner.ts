// Port of supabase/functions/run-automations/index.ts.
// Checks active automations (price_watch, restock, flight_status, ...) against the web using Claude.
//
// - POST /automations/run runs checks for the authenticated caller only.
// - runAutomationsForAllUsers() runs checks across all users, for a scheduler (cron / Lambda).

import { Router, type Response } from "express";
import { requireUser, type AuthedRequest } from "../auth.js";
import { config } from "../config.js";
import { pool } from "../db.js";

const MODEL = "claude-sonnet-4-5-20250929";

// ── Types ──────────────────────────────────────────────────────────────────

interface AutomationRow {
  id: string;
  user_id: string;
  screenshot_id: string | null;
  type: string;
  status: string;
  config: Record<string, unknown>;
  last_checked_at: Date | null;
  created_at: Date;
}

interface ScreenshotRow {
  id: string;
  user_id: string;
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

interface RunResult {
  id: string;
  type: string;
  triggered: boolean;
  summary: string;
  error?: string;
}

export type RunSummary =
  | { message: string; processed: number }
  | { processed: number; triggered: number; results: RunResult[] };

interface ClaudeResponse {
  content: Array<{ type: string; text?: string }>;
}

// ── Anthropic helper (plain fetch, no SDK) ─────────────────────────────────

async function callClaude(body: Record<string, unknown>): Promise<ClaudeResponse> {
  const res = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "x-api-key": config.anthropicApiKey,
      "anthropic-version": "2023-06-01",
      "content-type": "application/json",
    },
    body: JSON.stringify(body),
  });
  if (!res.ok) throw new Error(`Anthropic API ${res.status}: ${await res.text()}`);
  return (await res.json()) as ClaudeResponse;
}

// ── Claude check with web search ────────────────────────────────────────────

async function checkAutomation(automation: AutomationRow, screenshot: ScreenshotRow): Promise<CheckResult> {
  const createdAt = automation.created_at.toISOString();
  const prompt = `You are an automation checker for Airshot, a screenshot intelligence app.

AUTOMATION CONFIG:
- Type: ${automation.type}
- Config: ${JSON.stringify(automation.config)}
- Created: ${createdAt}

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

  const response = await callClaude({
    model: MODEL,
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
      responseText += block.text ?? "";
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

function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

// ── Data access (all queries parameterized) ────────────────────────────────

// userId = null means all users (scheduler path). Otherwise the query is scoped to that user.
async function loadActiveAutomations(userId: string | null): Promise<AutomationRow[]> {
  const columns = "id, user_id, screenshot_id, type, status, config, last_checked_at, created_at";
  const { rows } = userId === null
    ? await pool.query<AutomationRow>(
        `SELECT ${columns} FROM automations WHERE status = 'active'`
      )
    : await pool.query<AutomationRow>(
        `SELECT ${columns} FROM automations WHERE status = 'active' AND user_id = $1`,
        [userId]
      );
  return rows;
}

async function loadScreenshots(ids: string[], userId: string | null): Promise<ScreenshotRow[]> {
  if (ids.length === 0) return [];
  const columns = "id, user_id, title, category, summary, extracted_data, source_url";
  const { rows } = userId === null
    ? await pool.query<ScreenshotRow>(
        `SELECT ${columns} FROM screenshots WHERE id = ANY($1::uuid[])`,
        [ids]
      )
    : await pool.query<ScreenshotRow>(
        `SELECT ${columns} FROM screenshots WHERE id = ANY($1::uuid[]) AND user_id = $2`,
        [ids, userId]
      );
  return rows;
}

// ── Core run ───────────────────────────────────────────────────────────────

// userId = the caller for HTTP runs (every query scoped to it), or null for the all-users scheduler run.
async function runChecks(automations: AutomationRow[], userId: string | null): Promise<RunSummary> {
  if (automations.length === 0) {
    return { message: "No active automations", processed: 0 };
  }

  // Fetch all related screenshots in one query.
  const screenshotIds = [...new Set(automations.map((a) => a.screenshot_id).filter((id): id is string => !!id))];
  const screenshotRows = await loadScreenshots(screenshotIds, userId);

  // Key by owner + id so an automation can only ever read a screenshot its own user owns.
  const screenshotMap = new Map<string, ScreenshotRow>();
  for (const s of screenshotRows) {
    screenshotMap.set(`${s.user_id}:${s.id}`, s);
  }

  const results: RunResult[] = [];

  for (const automation of automations) {
    const screenshot = automation.screenshot_id
      ? screenshotMap.get(`${automation.user_id}:${automation.screenshot_id}`)
      : undefined;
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
    const lastChecked = automation.last_checked_at ? automation.last_checked_at.getTime() : 0;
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
      const checkResult = await checkAutomation(automation, screenshot);

      // Insert check record for history/audit
      await pool.query(
        "INSERT INTO automation_checks (automation_id, result, triggered) VALUES ($1, $2, $3)",
        [
          automation.id,
          JSON.stringify({ summary: checkResult.summary, ...checkResult.details }),
          checkResult.triggered,
        ]
      );

      if (checkResult.triggered) {
        const triggerData = {
          summary: checkResult.summary,
          ...checkResult.details,
          checked_at: new Date().toISOString(),
          notification_title: buildNotificationTitle(automation, checkResult),
          notification_body: buildNotificationBody(automation, screenshot, checkResult),
        };
        await pool.query(
          `UPDATE automations
           SET status = 'triggered', triggered_at = now(), last_checked_at = now(), trigger_data = $3
           WHERE id = $1 AND user_id = $2`,
          [automation.id, automation.user_id, JSON.stringify(triggerData)]
        );
      } else {
        // Just update last_checked_at
        await pool.query(
          "UPDATE automations SET last_checked_at = now() WHERE id = $1 AND user_id = $2",
          [automation.id, automation.user_id]
        );
      }

      results.push({
        id: automation.id,
        type: automation.type,
        triggered: checkResult.triggered,
        summary: checkResult.summary,
      });
    } catch (error) {
      // Record failed check
      await pool.query(
        "INSERT INTO automation_checks (automation_id, result, triggered) VALUES ($1, $2, false)",
        [automation.id, JSON.stringify({ error: String(error) })]
      );

      // Update last_checked_at even on error
      await pool.query(
        "UPDATE automations SET last_checked_at = now() WHERE id = $1 AND user_id = $2",
        [automation.id, automation.user_id]
      );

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
  return { processed: results.length, triggered, results };
}

// ── Public entry points ────────────────────────────────────────────────────

// Runs checks for one user only. Used by POST /automations/run.
export async function runAutomationsForUser(userId: string): Promise<RunSummary> {
  return runChecks(await loadActiveAutomations(userId), userId);
}

// For a scheduler (cron / Lambda). Processes every user's active automations.
export async function runAutomationsForAllUsers(): Promise<RunSummary> {
  return runChecks(await loadActiveAutomations(null), null);
}

// ── HTTP route ─────────────────────────────────────────────────────────────

type Handler = (req: AuthedRequest, res: Response) => Promise<void>;
const wrap = (fn: Handler) => (req: AuthedRequest, res: Response) =>
  fn(req, res).catch((err: unknown) => {
    console.error(err);
    if (!res.headersSent) res.status(500).json({ error: errorMessage(err) });
  });

const router = Router();

router.post("/automations/run", requireUser, wrap(async (req, res) => {
  if (!req.userId) return void res.status(401).json({ error: "Unauthorized" });
  res.json(await runAutomationsForUser(req.userId));
}));

export default router;
