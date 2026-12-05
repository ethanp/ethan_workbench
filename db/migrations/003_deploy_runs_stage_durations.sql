-- Per-stage wall time of a deploy (JSON object: checklist stage id -> milliseconds),
-- so the time-left estimate can be built from stages instead of one whole-run median.
ALTER TABLE deploy_runs
  ADD COLUMN IF NOT EXISTS stage_durations TEXT;
