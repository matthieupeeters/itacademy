-- Spec 001 (story 007): export the selected tables to a new SQLite file.
-- Spec 003 (story 015): optionally load the export into the explorer as a model.
-- Refuse POSTs from other websites (CSRF): browsers always send Origin with a cross-site POST.
SET origin = sqlpage.header('origin');
SET host = sqlpage.header('host');
SELECT 'redirect' AS component, '/export/index.sql' AS link
WHERE $origin IS NOT NULL AND $origin NOT IN ('http://' || $host, 'https://' || $host);
SELECT 'redirect' AS component, 'index.sql' AS link WHERE :db IS NULL;

-- sqlpage.exec arguments can't be expressions, and NULL arguments are left out:
-- without a label or the switch, the flag is simply not passed.
SET label_arg = CASE WHEN COALESCE(:label, '') <> '' THEN '--label=' || :label END;
SET explore_arg = CASE WHEN :explore IS NOT NULL THEN '--explore' END;
-- Options first, then '--', so a database name starting with '-' isn't read as an option.
SET result = sqlpage.exec('python', 'exporter/export.py', 'export', $label_arg, $explore_arg, '--', :db, :tables);
SET ok = json_extract($result, '$.ok');
SET model = json_extract($result, '$.model.label');

SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;

SELECT 'breadcrumb' AS component;
SELECT 'Export' AS title, 'index.sql' AS link;
SELECT :db AS title, 'database.sql?db=' || sqlpage.url_encode(:db) AS link;
SELECT 'Result' AS title, TRUE AS active;

SELECT 'alert' AS component, 'red' AS color, 'alert-circle' AS icon,
    'Export failed' AS title, json_extract($result, '$.error') AS description,
    'database.sql?db=' || sqlpage.url_encode(:db) AS link, 'Back to tables' AS link_text
WHERE $ok = 0;

SELECT 'alert' AS component, 'green' AS color, 'circle-check' AS icon, 'Export finished' AS title,
    printf('%s: %.1f MB, %g seconds', json_extract($result, '$.file'),
           json_extract($result, '$.bytes') / 1048576.0, json_extract($result, '$.seconds')) AS description
WHERE $ok = 1;

SELECT 'alert' AS component, 'azure' AS color, 'chart-bar' AS icon, 'Loaded into the explorer' AS title,
    'The tables are available in the explorer as ' || $model || '.<table>'
    || iif(json_extract($result, '$.model.replaced'), ', replacing the earlier model with that name.', '.') AS description
WHERE $model IS NOT NULL;

SELECT 'alert' AS component, 'orange' AS color, 'alert-triangle' AS icon, 'Not loaded into the explorer' AS title,
    'The export file is complete, but loading it into the explorer failed: ' || json_extract($result, '$.model_error') AS description
WHERE json_extract($result, '$.model_error') IS NOT NULL;

SELECT 'button' AS component WHERE $ok = 1;
SELECT 'Download SQLite file' AS title, 'download' AS icon, 'green' AS color,
    '/exports/' || json_extract($result, '$.file') AS link,
    json_extract($result, '$.file') AS download
WHERE $ok = 1;
-- One button per fact table of the loaded model (the URL is encoded here, see export/index.sql).
SELECT 'Explore ' || substr(ft.fact_table, length($model) + 2) AS title, 'chart-bar' AS icon, 'azure' AS color,
    '/?fact=' || replace(replace(replace(replace(replace(replace(
        ft.fact_table, '%', '%25'), ' ', '%20'), '&', '%26'), '#', '%23'), '+', '%2B'), '?', '%3F') AS link
FROM meta_fact_table ft
WHERE $model IS NOT NULL AND substr(ft.fact_table, 1, length($model) + 1) = $model || '.'
ORDER BY ft.fact_table;
SELECT 'Export again' AS title, 'arrow-back' AS icon,
    'database.sql?db=' || sqlpage.url_encode(:db) AS link
WHERE $ok = 1;

SELECT 'table' AS component, 'Exported tables' AS title, 'Rows' AS align_right WHERE $ok = 1;
SELECT json_extract(value, '$.source') AS "SQL Server table",
    json_extract(value, '$.target') AS "SQLite table",
    printf('%,d', json_extract(value, '$.rows')) AS Rows
FROM json_each($result, '$.tables');
