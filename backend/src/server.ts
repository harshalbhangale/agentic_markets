import { randomUUID } from "node:crypto";
import express from "express";
import { requireUser, type AuthedRequest } from "./auth.js";
import { analyzeScreenshot, type AnalysisResult } from "./analysis.js";
import { pool } from "./db.js";
import { config } from "./config.js";
import { fetchImageBase64, uploadUrl, downloadUrl } from "./storage.js";
import askRouter from "./routes/ask.js";
import actionsRouter from "./routes/actions.js";
import automationsRunner from "./routes/automations-runner.js";
import searchRouter from "./routes/search.js";
import mcpRouter from "./routes/mcp.js";

const app = express();
app.use(express.json({ limit: "1mb" }));

type Handler = (req: AuthedRequest, res: express.Response) => Promise<void>;
const wrap = (fn: Handler) => (req: AuthedRequest, res: express.Response) =>
  fn(req, res).catch((err) => {
    console.error(err);
    if (!res.headersSent) res.status(500).json({ error: String(err?.message ?? err) });
  });

const CATEGORY_NAMES: Record<string, string> = {
  product: "Products", article: "Articles", flight: "Travel", hotel: "Travel",
  travel: "Travel", recipe: "Recipes", event: "Events", receipt: "Finance",
  coupon: "Finance", social: "Social", conversation: "Conversations",
  code: "Code", contact: "Contacts", map: "Maps",
};
const CATEGORY_ICONS: Record<string, string> = {
  product: "bag", article: "doc.text", flight: "airplane", hotel: "bed.double",
  travel: "airplane", recipe: "fork.knife", event: "calendar", receipt: "receipt",
  coupon: "tag", social: "person.2", conversation: "bubble.left.and.bubble.right",
  code: "chevron.left.forwardslash.chevron.right", contact: "person.crop.circle", map: "map",
};

app.get("/health", (_req, res) => {
  res.json({ ok: true });
});

// Step 1 of upload: create the row and return a presigned PUT URL for the JPEG.
app.post("/v1/screenshots/uploads", requireUser, wrap(async (req, res) => {
  const id = randomUUID();
  const imagePath = `${req.userId}/${id}.jpg`;
  const sourceApp = typeof req.body?.source_app === "string" ? req.body.source_app : null;
  await pool.query(
    `INSERT INTO screenshots (id, user_id, image_path, source_app, status, captured_at)
     VALUES ($1, $2, $3, $4, 'uploading', now())`,
    [id, req.userId, imagePath, sourceApp]
  );
  res.status(201).json({ id, upload_url: await uploadUrl(imagePath) });
}));

// Step 2 of upload: run analysis on the uploaded image and assign a smart collection.
app.post("/v1/screenshots/:id/process", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query(
    "SELECT * FROM screenshots WHERE id = $1 AND user_id = $2",
    [req.params.id, req.userId]
  );
  const shot = rows[0];
  if (!shot) return void res.status(404).json({ error: "Not found" });

  await pool.query("UPDATE screenshots SET status = 'processing' WHERE id = $1", [shot.id]);
  try {
    const analysis: AnalysisResult = await analyzeScreenshot(await fetchImageBase64(shot.image_path));
    const updated = await pool.query(
      `UPDATE screenshots SET status = 'done', processed_at = now(), category = $2, title = $3,
         summary = $4, extracted_data = $5, source_url = $6
       WHERE id = $1 RETURNING *`,
      [shot.id, analysis.category, analysis.title, analysis.summary,
        analysis.extracted_data ?? {}, analysis.source_url]
    );
    await assignSmartCollection(req.userId!, shot.id, analysis.category);
    res.json({ screenshot: updated.rows[0], analysis });
  } catch (err) {
    await pool.query("UPDATE screenshots SET status = 'failed' WHERE id = $1", [shot.id]);
    throw err;
  }
}));

async function assignSmartCollection(userId: string, screenshotId: string, category: string) {
  // Upsert the smart collection for this category. The partial unique index makes this race-safe.
  await pool.query(
    `INSERT INTO collections (user_id, name, type, category, icon)
     VALUES ($1, $2, 'smart', $3, $4)
     ON CONFLICT (user_id, category) WHERE type = 'smart' DO NOTHING`,
    [userId, CATEGORY_NAMES[category] ?? "Other", category, CATEGORY_ICONS[category] ?? "square.grid.2x2"]
  );
  const { rows } = await pool.query(
    "SELECT id FROM collections WHERE user_id = $1 AND type = 'smart' AND category = $2",
    [userId, category]
  );
  if (rows[0]) {
    await pool.query(
      "INSERT INTO collection_items (collection_id, screenshot_id) VALUES ($1, $2) ON CONFLICT DO NOTHING",
      [rows[0].id, screenshotId]
    );
  }
}

app.get("/v1/screenshots", requireUser, wrap(async (req, res) => {
  const limit = Math.min(Number(req.query.limit ?? 50), 200);
  const offset = Math.max(Number(req.query.offset ?? 0), 0);
  const { rows } = await pool.query(
    `SELECT id, title, category, summary, source_url, source_app, status, captured_at, created_at
     FROM screenshots WHERE user_id = $1 ORDER BY created_at DESC LIMIT $2 OFFSET $3`,
    [req.userId, limit, offset]
  );
  res.json({ screenshots: rows });
}));

app.get("/v1/screenshots/:id", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query("SELECT * FROM screenshots WHERE id = $1 AND user_id = $2", [req.params.id, req.userId]);
  if (!rows[0]) return void res.status(404).json({ error: "Not found" });
  res.json({ screenshot: rows[0], image_url: await downloadUrl(rows[0].image_path) });
}));

app.get("/v1/collections", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT c.id, c.name, c.type, c.category, c.icon, c.created_at,
            (SELECT count(*)::int FROM collection_items ci WHERE ci.collection_id = c.id) AS item_count
     FROM collections c WHERE c.user_id = $1 ORDER BY c.created_at`,
    [req.userId]
  );
  res.json({ collections: rows });
}));

app.post("/v1/collections", requireUser, wrap(async (req, res) => {
  const name = String(req.body?.name ?? "").trim();
  if (!name) return void res.status(400).json({ error: "name is required" });
  const { rows } = await pool.query(
    "INSERT INTO collections (user_id, name, type, icon) VALUES ($1, $2, 'manual', $3) RETURNING id, name",
    [req.userId, name, req.body?.icon ?? "folder"]
  );
  res.status(201).json({ collection: rows[0] });
}));

app.get("/v1/collections/:id/items", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT s.id, s.title, s.category, s.summary, s.source_url, s.captured_at, ci.added_at
     FROM collection_items ci
     JOIN collections c ON c.id = ci.collection_id
     JOIN screenshots s ON s.id = ci.screenshot_id
     WHERE ci.collection_id = $1 AND c.user_id = $2
     ORDER BY ci.added_at DESC`,
    [req.params.id, req.userId]
  );
  res.json({ items: rows });
}));

app.post("/v1/collections/:id/items", requireUser, wrap(async (req, res) => {
  // Only add when both the collection and the screenshot belong to the caller.
  const { rowCount } = await pool.query(
    `INSERT INTO collection_items (collection_id, screenshot_id)
     SELECT c.id, s.id FROM collections c, screenshots s
     WHERE c.id = $1 AND c.user_id = $3 AND s.id = $2 AND s.user_id = $3
     ON CONFLICT DO NOTHING`,
    [req.params.id, req.body?.screenshot_id, req.userId]
  );
  if (!rowCount) return void res.status(404).json({ error: "Collection or screenshot not found" });
  res.status(201).json({ success: true });
}));

app.get("/v1/automations", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT a.id, a.type, a.status, a.config, a.last_checked_at, a.triggered_at, a.trigger_data,
            a.created_at, a.screenshot_id, s.title AS screenshot_title, s.category AS screenshot_category
     FROM automations a LEFT JOIN screenshots s ON s.id = a.screenshot_id
     WHERE a.user_id = $1 ORDER BY a.created_at DESC`,
    [req.userId]
  );
  res.json({ automations: rows });
}));

app.get("/v1/automations/:id/checks", requireUser, wrap(async (req, res) => {
  const { rows } = await pool.query(
    `SELECT ch.id, ch.result, ch.triggered, ch.checked_at
     FROM automation_checks ch JOIN automations a ON a.id = ch.automation_id
     WHERE ch.automation_id = $1 AND a.user_id = $2 ORDER BY ch.checked_at DESC LIMIT 50`,
    [req.params.id, req.userId]
  );
  res.json({ checks: rows });
}));

app.post("/v1/automations", requireUser, wrap(async (req, res) => {
  const { screenshot_id, type, config: cfg } = req.body ?? {};
  if (typeof type !== "string" || !type) return void res.status(400).json({ error: "type is required" });
  const { rows } = await pool.query(
    `INSERT INTO automations (user_id, screenshot_id, type, status, config)
     VALUES ($1, $2, $3, 'active', $4) RETURNING id, type, status, config`,
    [req.userId, screenshot_id ?? null, type, cfg ?? {}]
  );
  res.status(201).json({ automation: rows[0] });
}));

app.patch("/v1/automations/:id", requireUser, wrap(async (req, res) => {
  const { status, config: cfg } = req.body ?? {};
  const { rows } = await pool.query(
    `UPDATE automations SET status = COALESCE($3, status), config = COALESCE($4, config)
     WHERE id = $1 AND user_id = $2 RETURNING id, type, status, config`,
    [req.params.id, req.userId, status ?? null, cfg ?? null]
  );
  if (!rows[0]) return void res.status(404).json({ error: "Not found" });
  res.json({ automation: rows[0] });
}));

app.delete("/v1/screenshots/:id", requireUser, wrap(async (req, res) => {
  // Removes the row and its collection links. The stored image object is left in S3.
  const { rowCount } = await pool.query(
    "DELETE FROM screenshots WHERE id = $1 AND user_id = $2",
    [req.params.id, req.userId]
  );
  if (!rowCount) return void res.status(404).json({ error: "Not found" });
  res.status(204).end();
}));

app.delete("/v1/automations/:id", requireUser, wrap(async (req, res) => {
  const { rowCount } = await pool.query(
    "DELETE FROM automations WHERE id = $1 AND user_id = $2",
    [req.params.id, req.userId]
  );
  if (!rowCount) return void res.status(404).json({ error: "Not found" });
  res.status(204).end();
}));

// Feature routers. Each router's paths are relative to the mount point.
app.use("/v1", askRouter);            // POST /v1/ask
app.use("/v1", actionsRouter);        // POST /v1/action-agent
app.use("/v1", automationsRunner);    // POST /v1/automations/run
app.use("/v1", searchRouter);         // POST /v1/semantic-search
app.use("/v1/mcp", mcpRouter);        // POST /v1/mcp

app.listen(config.port, () => {
  console.log(`Airshot backend listening on :${config.port}`);
});
