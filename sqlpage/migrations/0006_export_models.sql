-- Exports loaded into the explorer (spec 003). exporter/export.py writes this table and creates
-- the model's tables as "<label>.<table>"; export/index.sql lists it.
CREATE TABLE export_model (
    label           TEXT PRIMARY KEY,
    source_server   TEXT NOT NULL,
    source_database TEXT NOT NULL,
    export_file     TEXT NOT NULL,
    table_count     INTEGER NOT NULL,
    row_count       INTEGER NOT NULL,
    loaded_at       TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);
