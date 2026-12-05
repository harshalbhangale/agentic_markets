// Port of supabase/functions/process-screenshot/index.ts (Claude agent loop).
import { parse } from "node-html-parser";
import { config } from "./config.js";
import { SYSTEM_PROMPT } from "./prompt.js";
import { safeFetch } from "./safeFetch.js";

const MAX_ITERATIONS = 10;
const MODEL = "claude-sonnet-4-5-20250929";

interface PageVerification {
  status: number;
  ok: boolean;
  final_url: string;
  title: string;
  h1: string;
  meta_description: string;
  has_product_schema: boolean;
  product_name: string;
  price: string;
  currency: string;
  availability: string;
  canonical_url: string | null;
  is_soft_404: boolean;
  error: string | null;
}

export interface AnalysisResult {
  category: string;
  title: string;
  summary: string;
  extracted_data: Record<string, unknown>;
  source_url: string | null;
  suggested_actions?: { type: string; label: string }[];
  contact_matches?: { name: string; context: string }[];
  confidence?: number;
}

const FETCH_TOOL = {
  name: "fetch_and_verify_url",
  description:
    "Fetch a URL and verify it is a valid, live page. Returns HTTP status, page title, H1, meta description, product schema data (JSON-LD), price, currency, availability, canonical URL, and soft-404 detection. Use this to verify URLs from web search results before including them in your analysis.",
  input_schema: {
    type: "object",
    properties: {
      url: { type: "string", description: "The full URL to fetch and verify (must include https://)" },
    },
    required: ["url"],
  },
};

export async function fetchAndVerifyPage(url: string): Promise<PageVerification> {
  const empty: PageVerification = {
    status: 0, ok: false, final_url: url, title: "", h1: "", meta_description: "",
    has_product_schema: false, product_name: "", price: "", currency: "", availability: "",
    canonical_url: null, is_soft_404: false, error: null,
  };
  try {
    const resp = await safeFetch(url, {
      headers: {
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        Accept: "text/html",
      },
      signal: AbortSignal.timeout(8000),
    });
    if (!resp.ok) {
      return { ...empty, status: resp.status, final_url: resp.url, error: `HTTP ${resp.status}` };
    }

    const root = parse(await resp.text());
    const title = root.querySelector("title")?.text.trim() ?? "";
    const h1 = root.querySelector("h1")?.text.trim() ?? "";
    const metaDesc = root.querySelector('meta[name="description"]')?.getAttribute("content") ?? "";
    const canonical = root.querySelector('link[rel="canonical"]')?.getAttribute("href") ?? null;

    let productName = "";
    let price = "";
    let currency = "";
    let availability = "";
    let hasProductSchema = false;
    for (const script of root.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        const raw = JSON.parse(script.text || "");
        const items = Array.isArray(raw) ? raw : [raw];
        for (const item of items) {
          if (item["@type"] === "Product") {
            hasProductSchema = true;
            productName = String(item.name ?? "");
            const offers = item.offers as Record<string, unknown> | undefined;
            if (offers?.price) {
              price = String(offers.price);
              currency = String(offers.priceCurrency ?? "");
              availability = String(offers.availability ?? "");
            }
          }
        }
      } catch { /* skip malformed JSON-LD */ }
    }
    if (!price) {
      const ogPrice = root.querySelector('meta[property="product:price:amount"]')?.getAttribute("content");
      const ogCurrency = root.querySelector('meta[property="product:price:currency"]')?.getAttribute("content");
      if (ogPrice) { price = ogPrice; currency = ogCurrency ?? ""; }
    }

    const lowerTitle = title.toLowerCase();
    const lowerH1 = h1.toLowerCase();
    const isSoft404 = lowerTitle.includes("not found") || lowerTitle.includes("404") ||
      lowerH1.includes("not found") || lowerH1.includes("no longer available");

    return {
      status: resp.status, ok: true, final_url: resp.url,
      title: title.substring(0, 300), h1: h1.substring(0, 300),
      meta_description: metaDesc.substring(0, 400),
      has_product_schema: hasProductSchema, product_name: productName.substring(0, 300),
      price, currency, availability, canonical_url: canonical,
      is_soft_404: isSoft404, error: null,
    };
  } catch (e) {
    return { ...empty, error: String(e) };
  }
}

// Calls the Anthropic Messages API directly (no SDK), so the backend has no extra dependency.
async function callClaude(body: unknown): Promise<any> {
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
  return res.json();
}

export async function analyzeScreenshot(base64Image: string): Promise<AnalysisResult> {
  const messages: any[] = [
    {
      role: "user",
      content: [
        { type: "image", source: { type: "base64", media_type: "image/jpeg", data: base64Image } },
        { type: "text", text: "Analyze this screenshot. Follow your system instructions." },
      ],
    },
  ];
  const tools = [
    { type: "web_search_20250305", name: "web_search", max_uses: 3 },
    FETCH_TOOL,
  ];

  for (let i = 0; i < MAX_ITERATIONS; i++) {
    const response = await callClaude({
      model: MODEL,
      max_tokens: 4096,
      system: SYSTEM_PROMPT,
      messages,
      tools,
    });
    messages.push({ role: "assistant", content: response.content });

    if (response.stop_reason === "end_turn") {
      const text = response.content
        .filter((b: any) => b.type === "text")
        .map((b: any) => b.text)
        .join("");
      return parseAnalysisJson(text);
    }

    if (response.stop_reason === "pause_turn") continue;

    if (response.stop_reason === "tool_use") {
      const toolUses = response.content.filter((b: any) => b.type === "tool_use");
      if (toolUses.length === 0) continue;

      const toolResults = [];
      for (const block of toolUses) {
        if (block.name === "fetch_and_verify_url") {
          const result = await fetchAndVerifyPage(block.input.url);
          toolResults.push({ type: "tool_result", tool_use_id: block.id, content: JSON.stringify(result) });
        } else {
          toolResults.push({
            type: "tool_result",
            tool_use_id: block.id,
            content: JSON.stringify({ error: `Unknown tool: ${block.name}` }),
            is_error: true,
          });
        }
      }
      messages.push({ role: "user", content: toolResults });
    }
  }
  throw new Error("Claude agent exceeded max iterations without producing a result");
}

export function parseAnalysisJson(text: string): AnalysisResult {
  try {
    return JSON.parse(text);
  } catch { /* fall through to extraction */ }
  const match = text.replace(/```json\n?/g, "").replace(/```\n?/g, "").trim().match(/\{[\s\S]*\}/);
  if (!match) throw new Error(`No JSON found in Claude response: ${text.substring(0, 200)}`);
  return JSON.parse(match[0]);
}
