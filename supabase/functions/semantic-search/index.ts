import { createClient } from "jsr:@supabase/supabase-js@2";
import Anthropic from "npm:@anthropic-ai/sdk@0.39.0";

const anthropic = new Anthropic();

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response(null, {
      headers: {
        "Access-Control-Allow-Origin": "*",
        "Access-Control-Allow-Headers": "authorization, apikey, content-type",
      },
    });
  }

  const authHeader = req.headers.get("Authorization");
  const supabase = createClient(
    Deno.env.get("SUPABASE_URL")!,
    Deno.env.get("SUPABASE_ANON_KEY")!,
    { global: { headers: { Authorization: authHeader! } } }
  );

  const { data: { user }, error: authError } = await supabase.auth.getUser();
  if (authError || !user) {
    return new Response(JSON.stringify({ error: "Unauthorized" }), { status: 401 });
  }

  const { query } = await req.json();
  if (!query || typeof query !== "string") {
    return new Response(JSON.stringify({ error: "Missing query" }), { status: 400 });
  }

  // Fetch all user screenshots
  const { data: screenshots } = await supabase
    .from("screenshots")
    .select("id, title, category, summary, extracted_data")
    .eq("user_id", user.id)
    .eq("status", "done")
    .order("created_at", { ascending: false })
    .limit(200);

  if (!screenshots || screenshots.length === 0) {
    return new Response(JSON.stringify({ results: [] }), {
      headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
    });
  }

  // Build screenshot catalog for Claude
  const catalog = screenshots.map((s: any, i: number) => {
    const data = s.extracted_data || {};
    const details = Object.entries(data)
      .filter(([k]) => !["raw_text", "ocr_text", "embedding"].includes(k))
      .map(([k, v]) => `${k}: ${JSON.stringify(v)}`)
      .join(", ");
    return `[${i}] id=${s.id} | category=${s.category} | title=${s.title || "untitled"} | summary=${s.summary || ""} | ${details}`;
  }).join("\n");

  const response = await anthropic.messages.create({
    model: "claude-sonnet-4-5-20250929",
    max_tokens: 500,
    temperature: 0,
    system: "You are a semantic search engine. Given a user query and a catalog of screenshots, return the IDs of matching screenshots ranked by relevance. Return ONLY a JSON array of matching screenshot IDs (UUIDs). If nothing matches, return []. Be generous with matching — consider semantic similarity, not just exact keywords.",
    messages: [{
      role: "user",
      content: `Query: "${query}"\n\nScreenshots:\n${catalog}`,
    }],
  });

  const text = response.content[0].type === "text" ? response.content[0].text : "[]";
  const match = text.match(/\[[\s\S]*?\]/);
  const matchedIds: string[] = match ? JSON.parse(match[0]) : [];

  return new Response(JSON.stringify({ results: matchedIds }), {
    headers: { "Content-Type": "application/json", "Access-Control-Allow-Origin": "*" },
  });
});
