-- Who asked for a deploy, and which Claude sessions changed the app's source
-- since the version installed before it (JSON), so that a broken app can be
-- traced to the session behind it.
ALTER TABLE deploy_runs
  ADD COLUMN IF NOT EXISTS requested_by TEXT,
  ADD COLUMN IF NOT EXISTS changes TEXT;
