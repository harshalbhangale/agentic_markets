import { createClient } from "npm:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk";
import { DOMParser } from "https://deno.land/x/deno_dom@v0.1.48/deno-dom-wasm.ts";
import { encodeBase64 } from "https://deno.land/std@0.224.0/encoding/base64.ts";

const ANTHROPIC_API_KEY = Deno.env.get("ANTHROPIC_API_KEY")!;
const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SUPABASE_SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;

const MAX_ITERATIONS = 10;

// ── Fetch & verify a URL (exposed as a tool to Claude) ───────────────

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

async function fetchAndVerifyPage(url: string): Promise<PageVerification> {
  const empty: PageVerification = {
    status: 0, ok: false, final_url: url,
    title: "", h1: "", meta_description: "",
    has_product_schema: false, product_name: "", price: "", currency: "", availability: "",
    canonical_url: null, is_soft_404: false, error: null,
  };
  try {
    const resp = await fetch(url, {
      headers: {
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
        Accept: "text/html",
      },
      redirect: "follow",
      signal: AbortSignal.timeout(8000),
    });

    if (!resp.ok) {
      return { ...empty, status: resp.status, final_url: resp.url, error: `HTTP ${resp.status}` };
    }

    const html = await resp.text();
    const doc = new DOMParser().parseFromString(html, "text/html");
    if (!doc) {
      return { ...empty, status: resp.status, ok: true, final_url: resp.url, error: "Could not parse HTML" };
    }

    const title = doc.querySelector("title")?.textContent?.trim() || "";
    const h1 = doc.querySelector("h1")?.textContent?.trim() || "";
    // deno-lint-ignore no-explicit-any
    const metaDesc = (doc.querySelector('meta[name="description"]') as any)?.getAttribute("content") || "";
    // deno-lint-ignore no-explicit-any
    const canonical = (doc.querySelector('link[rel="canonical"]') as any)?.getAttribute("href") || null;

    let productName = "";
    let price = "";
    let currency = "";
    let availability = "";
    let hasProductSchema = false;
    for (const script of doc.querySelectorAll('script[type="application/ld+json"]')) {
      try {
        const raw = JSON.parse(script.textContent || "");
        const items = Array.isArray(raw) ? raw : [raw];
        for (const item of items) {
          if (item["@type"] === "Product") {
            hasProductSchema = true;
            productName = String(item.name || "");
            const offers = item.offers as Record<string, unknown> | undefined;
            if (offers?.price) {
              price = String(offers.price);
              currency = String(offers.priceCurrency || "");
              availability = String(offers.availability || "");
            }
          }
        }
      } catch { /* skip */ }
    }

    if (!price) {
      // deno-lint-ignore no-explicit-any
      const ogPrice = (doc.querySelector('meta[property="product:price:amount"]') as any)?.getAttribute("content");
      // deno-lint-ignore no-explicit-any
      const ogCurrency = (doc.querySelector('meta[property="product:price:currency"]') as any)?.getAttribute("content");
      if (ogPrice) { price = ogPrice; currency = ogCurrency || ""; }
    }

    const lowerTitle = title.toLowerCase();
    const lowerH1 = h1.toLowerCase();
    const isSoft404 = lowerTitle.includes("not found") || lowerTitle.includes("404") ||
      lowerTitle.includes("page not found") || lowerH1.includes("not found") ||
      lowerH1.includes("page not found") || lowerH1.includes("no longer available");

    return {
      status: resp.status, ok: true, final_url: resp.url,
      title: title.substring(0, 300), h1: h1.substring(0, 300),
      meta_description: metaDesc.substring(0, 400),
      has_product_schema: hasProductSchema, product_name: productName.substring(0, 300),
      price, currency, availability,
      canonical_url: canonical, is_soft_404: isSoft404, error: null,
    };
  } catch (e) {
    return { ...empty, error: String(e) };
  }
}

// ── Tool definition for Claude ───────────────────────────────────────

const FETCH_TOOL: Anthropic.Tool = {
  name: "fetch_and_verify_url",
  description:
    "Fetch a URL and verify it is a valid, live page. Returns HTTP status, page title, H1, meta description, product schema data (JSON-LD), price, currency, availability, canonical URL, and soft-404 detection. Use this to verify URLs from web search results before including them in your analysis.",
  input_schema: {
    type: "object" as const,
    properties: {
      url: {
        type: "string",
        description: "The full URL to fetch and verify (must include https://)",
      },
    },
    required: ["url"],
  },
};

// ── System prompt ────────────────────────────────────────────────────

const SYSTEM_PROMPT = `You are Airshot's screenshot analysis engine. Analyze the screenshot and identify what the user captured.

Your task:
1. Look at the screenshot and identify the content type and extract key information
2. Use web_search to find the actual page URL for this content (e.g., the product listing, article, event page)
3. Use fetch_and_verify_url to verify the best URL candidate works (returns 200, has matching content, not a soft-404)
4. Return structured JSON with your analysis

Categories: product, article, flight, hotel, event, recipe, receipt, coupon, contact, social, conversation, code, map, other

Return ONLY valid JSON (no markdown, no explanation, just the JSON object):
{
  "category": "string",
  "confidence": 0.0-1.0,
  "title": "concise descriptive title",
  "summary": "1-2 sentence description enriched with web search data if available",
  "extracted_data": {
    // For product: product_name, retailer, price, current_price (from web), availability, rating, brand
    // For flight: airline, flight_number, date, time, passenger, seat, booking_ref, departure, arrival, gate
    // For article: title, author, publication, topic_tags, published_date
    // For recipe: dish_name, cuisine, prep_time, cook_time, servings, ingredients (array)
    // For event: event_name, date, time, venue, address, price, organizer
    // For receipt: store, items (array), total, date, payment_method
    // For other categories: relevant key-value pairs
  },
  "source_url": "verified direct page URL or null",
  "suggested_actions": [
    { "type": "price_watch|reminder|share|open_url|add_calendar|shopping_list|track_flight|save_recipe", "label": "human-readable label" }
  ],
  "contact_matches": [
    { "name": "full name if detected", "context": "passenger|recipient|sender|mentioned" }
  ]
}

CRITICAL RULES:
- source_url MUST be a verified working URL (you confirmed with fetch_and_verify_url that it returns 200 and matches the content)
- NEVER return a homepage URL as source_url
- If you can't verify a URL works, set source_url to null
- Pay attention to bundles vs individual products — if the screenshot shows multiple items together, search for the bundle
- Extract ALL visible text data from the screenshot, don't skip details`;

// ── Claude agent loop ────────────────────────────────────────────────

interface AnalysisResult {
  category: string;
  title: string;
  summary: string;
  extracted_data: Record<string, unknown>;
  source_url: string | null;
  suggested_actions?: { type: string; label: string }[];
  contact_matches?: { name: string; context: string }[];
  confidence?: number;
}

async function analyzeScreenshot(base64Image: string): Promise<AnalysisResult> {
  const anthropic = new Anthropic({ apiKey: ANTHROPIC_API_KEY });

  // deno-lint-ignore no-explicit-any
  const messages: any[] = [
    {
      role: "user",
      content: [
        {
          type: "image",
          source: { type: "base64", media_type: "image/jpeg", data: base64Image },
        },
        { type: "text", text: "Analyze this screenshot. Follow your system instructions." },
      ],
    },
  ];

  // deno-lint-ignore no-explicit-any
  const tools: any[] = [
    { type: "web_search_20250305", name: "web_search", max_uses: 3 },
    FETCH_TOOL,
  ];

  for (let iteration = 0; iteration < MAX_ITERATIONS; iteration++) {
    console.log(`[process-screenshot] Claude iteration ${iteration + 1}/${MAX_ITERATIONS}`);

    const response = await anthropic.messages.create({
      model: "claude-sonnet-4-5-20250929",
      max_tokens: 4096,
      system: SYSTEM_PROMPT,
      // deno-lint-ignore no-explicit-any
      messages: messages as any,
      // deno-lint-ignore no-explicit-any
      tools: tools as any,
    });

    console.log(`[process-screenshot] stop_reason=${response.stop_reason}, content_blocks=${response.content.length}`);

    // Add assistant response to conversation
    messages.push({ role: "assistant", content: response.content });

    // Check stop reason
    if (response.stop_reason === "end_turn") {
      // Extract final text from response
      const textBlocks = response.content.filter(
        (b): b is Anthropic.TextBlock => b.type === "text"
      );
      const text = textBlocks.map((b) => b.text).join("");
      return parseAnalysisJson(text);
    }

    if (response.stop_reason === "pause_turn") {
      // API paused a long-running turn (e.g., after web search)
      // Continue the conversation
      console.log(`[process-screenshot] pause_turn — continuing...`);
      continue;
    }

    if (response.stop_reason === "tool_use") {
      // Find client-side tool_use blocks (not server_tool_use)
      const toolUseBlocks = response.content.filter(
        (b): b is Anthropic.ToolUseBlock => b.type === "tool_use"
      );

      if (toolUseBlocks.length === 0) {
        // Only server-side tools were used, continue
        continue;
      }

      // Execute each tool and collect results
      // deno-lint-ignore no-explicit-any
      const toolResults: any[] = [];
      for (const block of toolUseBlocks) {
        if (block.name === "fetch_and_verify_url") {
          const input = block.input as { url: string };
          console.log(`[process-screenshot] fetch_and_verify_url: ${input.url}`);
          const result = await fetchAndVerifyPage(input.url);
          console.log(`[process-screenshot] → status=${result.status} ok=${result.ok} product="${result.product_name.substring(0, 50)}"`);
          toolResults.push({
            type: "tool_result",
            tool_use_id: block.id,
            content: JSON.stringify(result),
          });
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

function parseAnalysisJson(text: string): AnalysisResult {
  try {
    return JSON.parse(text);
  } catch { /* try regex */ }

  const jsonMatch = text
    .replace(/```json\n?/g, "")
    .replace(/```\n?/g, "")
    .trim()
    .match(/\{[\s\S]*\}/);

  if (!jsonMatch) {
    throw new Error(`No JSON found in Claude response: ${text.substring(0, 200)}`);
  }

  return JSON.parse(jsonMatch[0]);
}

// ── Main handler ─────────────────────────────────────────────────────

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      },
    });
  }

  const supabase = createClient(SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY);

  const authHeader = req.headers.get("Authorization");
  if (!authHeader) {
    return new Response(JSON.stringify({ error: "Missing Authorization" }), {
      status: 401,
      headers: { "Content-Type": "application/json" },
    });
  }

  const { data: { user } } = await supabase.auth.getUser(authHeader.replace("Bearer ", ""));
  if (!user) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), {
      status: 401,
      headers: { "Content-Type": "application/json" },
    });
  }

  const { image_path, source_app } = await req.json();
  console.log(`[process-screenshot] Start: ${image_path}`);

  // Insert processing record
  const { data: screenshot, error: insertError } = await supabase
    .from("screenshots")
    .insert({
      user_id: user.id,
      image_path,
      source_app,
      status: "processing",
      captured_at: new Date().toISOString(),
    })
    .select()
    .single();

  if (insertError) {
    console.error(`[process-screenshot] Insert error: ${insertError.message}`);
    return new Response(JSON.stringify({ error: insertError.message }), {
      status: 500,
      headers: { "Content-Type": "application/json" },
    });
  }

  try {
    // Download image from Storage
    const { data: imageData, error: dlErr } = await supabase.storage
      .from("screenshots")
      .download(image_path);
    if (dlErr) throw dlErr;

    // Base64 encode
    const ab = await imageData.arrayBuffer();
    const base64Image = encodeBase64(new Uint8Array(ab));

    // Run Claude analysis
    console.log(`[process-screenshot] Calling Claude...`);
    const analysis = await analyzeScreenshot(base64Image);
    console.log(`[process-screenshot] Result: ${analysis.category} — ${analysis.title} [url=${analysis.source_url}]`);

    // Save to DB
    const { data: updated, error: updateErr } = await supabase
      .from("screenshots")
      .update({
        status: "done",
        processed_at: new Date().toISOString(),
        category: analysis.category,
        title: analysis.title,
        summary: analysis.summary,
        extracted_data: analysis.extracted_data || {},
        source_url: analysis.source_url,
      })
      .eq("id", screenshot.id)
      .select()
      .single();

    if (updateErr) throw updateErr;

    // Collection assignment (with race condition handling)
    try {
      const { data: existingCol } = await supabase
        .from("collections")
        .select("id")
        .eq("user_id", user.id)
        .eq("type", "smart")
        .eq("category", analysis.category)
        .single();

      let colId: string;
      if (existingCol) {
        colId = existingCol.id;
      } else {
        const names: Record<string, string> = {
          product: "Products", article: "Articles", flight: "Travel", hotel: "Travel",
          travel: "Travel", recipe: "Recipes", event: "Events", receipt: "Finance",
          coupon: "Finance", social: "Social", conversation: "Conversations",
          code: "Code", contact: "Contacts", map: "Maps",
        };
        const icons: Record<string, string> = {
          product: "bag", article: "doc.text", flight: "airplane", hotel: "bed.double",
          travel: "airplane", recipe: "fork.knife", event: "calendar", receipt: "receipt",
          coupon: "tag", social: "person.2", conversation: "bubble.left.and.bubble.right",
          code: "chevron.left.forwardslash.chevron.right", contact: "person.crop.circle", map: "map",
        };
        const { data: newCol, error: colInsertErr } = await supabase
          .from("collections")
          .insert({
            user_id: user.id,
            name: names[analysis.category] || "Other",
            type: "smart",
            category: analysis.category,
            icon: icons[analysis.category] || "square.grid.2x2",
          })
          .select()
          .single();

        if (colInsertErr) {
          const { data: refetched } = await supabase
            .from("collections")
            .select("id")
            .eq("user_id", user.id)
            .eq("type", "smart")
            .eq("category", analysis.category)
            .single();
          colId = refetched?.id ?? "";
        } else {
          colId = newCol!.id;
        }
      }

      if (colId) {
        await supabase.from("collection_items").insert({
          collection_id: colId,
          screenshot_id: screenshot.id,
        });
      }
    } catch (colErr) {
      console.warn(`[process-screenshot] Collection assignment failed (non-fatal): ${colErr}`);
    }

    console.log(`[process-screenshot] Done! ${screenshot.id}`);
    return new Response(JSON.stringify({ screenshot: updated, analysis }), {
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  } catch (error) {
    console.error(`[process-screenshot] FAILED ${screenshot.id}: ${error}`);
    console.error(`[process-screenshot] Stack: ${error instanceof Error ? error.stack : "N/A"}`);
    await supabase.from("screenshots").update({ status: "failed" }).eq("id", screenshot.id);
    return new Response(JSON.stringify({ error: String(error) }), {
      status: 500,
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }
});
