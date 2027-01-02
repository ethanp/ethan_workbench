-- What the Mac's daemon last knew, for the phone to read from the home server:
-- a report of each kind, and the launcher icons apart from it, as they are most
-- of the project list's size and hardly ever change.
CREATE TABLE IF NOT EXISTS mac_status (
    id TEXT PRIMARY KEY,
    report TEXT NOT NULL,
    changed_at BIGINT NOT NULL
);

CREATE TABLE IF NOT EXISTS project_icons (
    id TEXT PRIMARY KEY,
    png_base64 TEXT NOT NULL
);

-- A publication made by provision-sync-app.sh covers every table and takes no
-- single ones.
DO $$
DECLARE
    unpublished TEXT;
BEGIN
    IF EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'powersync' AND puballtables) THEN
        RETURN;
    END IF;
    FOR unpublished IN
        SELECT wanted
        FROM unnest(ARRAY['mac_status', 'project_icons']) AS wanted
        WHERE NOT EXISTS (
            SELECT 1 FROM pg_publication_tables
            WHERE pubname = 'powersync' AND schemaname = 'public' AND tablename = wanted
        )
    LOOP
        EXECUTE format('ALTER PUBLICATION powersync ADD TABLE %I', unpublished);
    END LOOP;
END
$$;
