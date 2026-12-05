-- workbench role bootstrap
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'workbench') THEN
    CREATE ROLE workbench LOGIN;
  END IF;
END
$$;

ALTER ROLE workbench WITH REPLICATION;
