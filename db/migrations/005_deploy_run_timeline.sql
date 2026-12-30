-- Preserve request-to-install timing for iteration metrics.
ALTER TABLE deploy_runs
  ADD COLUMN IF NOT EXISTS batch_id TEXT,
  ADD COLUMN IF NOT EXISTS requested_at BIGINT,
  ADD COLUMN IF NOT EXISTS dispatched_at BIGINT,
  ADD COLUMN IF NOT EXISTS checklist TEXT;
