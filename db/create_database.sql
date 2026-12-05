-- Run as postgres/viant superuser once to create the workbench database.
-- Source of truth: Flutter/workbench/db/create_database.sql

SELECT 'CREATE DATABASE workbench OWNER workbench'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'workbench')\gexec

GRANT ALL PRIVILEGES ON DATABASE workbench TO workbench;
