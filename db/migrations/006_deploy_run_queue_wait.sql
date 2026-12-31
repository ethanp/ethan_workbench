-- What each run waited on before it began, to measure the queue's order.
ALTER TABLE deploy_runs
  ADD COLUMN IF NOT EXISTS queue_wait TEXT;
