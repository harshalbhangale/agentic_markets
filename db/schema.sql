-- Airshot schema for Amazon RDS for PostgreSQL.
-- user_id is text because Privy user IDs are strings (e.g. "did:privy:...").

CREATE TABLE IF NOT EXISTS screenshots (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         text NOT NULL,
    image_path      text NOT NULL,
    source_app      text,
    status          text NOT NULL DEFAULT 'processing',
    category        text,
    title           text,
    summary         text,
    extracted_data  jsonb NOT NULL DEFAULT '{}'::jsonb,
    source_url      text,
    captured_at     timestamptz,
    processed_at    timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS screenshots_user_idx ON screenshots (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS collections (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id     text NOT NULL,
    name        text NOT NULL,
    type        text NOT NULL CHECK (type IN ('smart', 'manual')),
    category    text,
    icon        text,
    created_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS collections_user_idx ON collections (user_id);
-- One smart collection per user and category (used by process-screenshot).
CREATE UNIQUE INDEX IF NOT EXISTS collections_smart_unique
    ON collections (user_id, category) WHERE type = 'smart';

CREATE TABLE IF NOT EXISTS collection_items (
    collection_id   uuid NOT NULL REFERENCES collections (id) ON DELETE CASCADE,
    screenshot_id   uuid NOT NULL REFERENCES screenshots (id) ON DELETE CASCADE,
    added_at        timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (collection_id, screenshot_id)
);

CREATE TABLE IF NOT EXISTS automations (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id         text NOT NULL,
    screenshot_id   uuid REFERENCES screenshots (id) ON DELETE SET NULL,
    type            text NOT NULL,
    status          text NOT NULL DEFAULT 'active',
    config          jsonb NOT NULL DEFAULT '{}'::jsonb,
    last_checked_at timestamptz,
    triggered_at    timestamptz,
    trigger_data    jsonb,
    expires_at      timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS automations_user_idx ON automations (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS automations_active_idx ON automations (status) WHERE status = 'active';

CREATE TABLE IF NOT EXISTS automation_checks (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    automation_id   uuid NOT NULL REFERENCES automations (id) ON DELETE CASCADE,
    result          jsonb NOT NULL DEFAULT '{}'::jsonb,
    triggered       boolean NOT NULL DEFAULT false,
    checked_at      timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS automation_checks_automation_idx ON automation_checks (automation_id, checked_at DESC);
