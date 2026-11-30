-- Spec 001 (story 003): pick the tables of a database to export.
-- Spec 003 (story 015): choose whether, and under which name, to load them into the explorer.
SELECT 'redirect' AS component, 'index.sql' AS link WHERE $db IS NULL;

-- '--' ends the options, so a database name starting with '-' isn't read as one.
SET result = sqlpage.exec('python', 'exporter/export.py', 'tables', '--', $db);
SET ok = json_extract($result, '$.ok');

SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;

SELECT 'breadcrumb' AS component;
SELECT 'Export' AS title, 'index.sql' AS link;
SELECT $db AS title, TRUE AS active;

SELECT 'alert' AS component, 'red' AS color, 'alert-circle' AS icon,
    'Cannot list the tables' AS title, json_extract($result, '$.error') AS description,
    'index.sql' AS link, 'Back to databases' AS link_text
WHERE $ok = 0;

SELECT 'button' AS component, 'sm' AS size WHERE $ok = 1;
SELECT 'Select all' AS title, 'checks' AS icon,
    'database.sql?db=' || json_extract($result, '$.url_name') || '&all=1' AS link
WHERE $ok = 1;
SELECT 'Clear selection' AS title, 'square' AS icon,
    'database.sql?db=' || json_extract($result, '$.url_name') AS link
WHERE $ok = 1;

SELECT 'form' AS component, 'Choose tables to export' AS title, 'run.sql' AS action,
    'Export to SQLite' AS validate, 'file-export' AS validate_icon, 'green' AS validate_color
WHERE $ok = 1;
SELECT 'hidden' AS type, 'db' AS name, $db AS value WHERE $ok = 1;
SELECT 'switch' AS type, 'explore' AS name, 'Load into the explorer' AS label, TRUE AS checked, 6 AS width,
    'Shows the exported tables in the explorer right after the export.' AS description
WHERE $ok = 1;
SELECT 'text' AS type, 'label' AS name, 'Model name in the explorer' AS label, 6 AS width, TRUE AS required,
    json_extract($result, '$.default_label') AS value, '[A-Za-z][A-Za-z0-9_\-]{0,39}' AS pattern,
    'Tables appear as <name>.<table>. Loading replaces an earlier model with the same name.' AS description
WHERE $ok = 1;
SELECT 'header' AS type, 'Tables' AS label WHERE $ok = 1;
SELECT 'checkbox' AS type, 'tables[]' AS name,
    json_extract(value, '$.object_id') AS value,
    json_extract(value, '$.schema') || '.' || json_extract(value, '$.name') AS label,
    printf('%,d rows', json_extract(value, '$.rows')) AS description,
    COALESCE($all, '') = '1' AS checked,
    4 AS width
FROM json_each($result, '$.tables');
