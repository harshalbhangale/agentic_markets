// Port of supabase/functions/semantic-search/index.ts.
// Ranks the caller's screenshots against a query using Claude.

import { Router, type Response } from "express";
import { requireUser, type AuthedRequest } from "../auth.js";
import { config } from "../config.js";
import { pool } from "../db.js";

const MODEL = "claude-sonnet-4-5-20250929";

interface ScreenshotRow {
  id: string;
  title: string | null;
  category: string | null;
  summary: string | null;
  extracted_data: Record<string, unknown> | null;
}

interface ClaudeResponse {
  content: Array<{ type: string; text?: string }>;
}

// Plain fetch to the Anthropic Messages API (no SDK).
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

function errorMessage(err: unknown): string {
  return err instanceof Error ? err.message : String(err);
}

type Handler = (req: AuthedRequest, res: Response) => Promise<void>;
const wrap = (fn: Handler) => (req: AuthedRequest, res: Response) =>
  fn(req, res).catch((err: unknown) => {
    console.error(err);
    if (!res.headersSent) res.status(500).json({ error: errorMessage(err) });
  });

const router = Router();

router.post("/semantic-search", requireUser, wrap(async (req, res) => {
  const userId = req.userId;
  if (!userId) return void res.status(401).json({ error: "Unauthorized" });

  const query = req.body?.query;
  if (!query || typeof query !== "string") {
    return void res.status(400).json({ error: "Missing query" });
  }

  // Fetch the caller's completed screenshots (newest first, capped at 200).
  const { rows: screenshots } = await pool.query<ScreenshotRow>(
    `SELECT id, title, category, summary, extracted_data
     FROM screenshots
     WHERE user_id = $1 AND status = 'done'
     ORDER BY created_at DESC
     LIMIT 200`,
    [userId]
  );

  if (screenshots.length === 0) {
    return void res.json({ results: [] });
  }

  // Build screenshot catalog for Claude
  const catalog = screenshots.map((s, i) => {
    const data = s.extracted_data || {};
    const details = Object.entries(data)
      .filter(([k]) => !["raw_text", "ocr_text", "embedding"].includes(k))
      .map(([k, v]) => `${k}: ${JSON.stringify(v)}`)
      .join(", ");
    return `[${i}] id=${s.id} | category=${s.category} | title=${s.title || "untitled"} | summary=${s.summary || ""} | ${details}`;
  }).join("\n");

  const response = await callClaude({
    model: MODEL,
    max_tokens: 500,
    temperature: 0,
    system: "You are a semantic search engine. Given a user query and a catalog of screenshots, return the IDs of matching screenshots ranked by relevance. Return ONLY a JSON array of matching screenshot IDs (UUIDs). If nothing matches, return []. Be generous with matching — consider semantic similarity, not just exact keywords.",
    messages: [{
      role: "user",
      content: `Query: "${query}"\n\nScreenshots:\n${catalog}`,
    }],
  });

  const first = response.content[0];
  const text = first?.type === "text" ? (first.text ?? "[]") : "[]";
  const match = text.match(/\[[\s\S]*?\]/);
  const matchedIds: string[] = match ? JSON.parse(match[0]) : [];

  res.json({ results: matchedIds });
}));

export default router;
