-- Spec 001 (story 001): show the SQL Server connection and choose a database to export from.
-- Spec 003 (story 020): list the models loaded into the explorer, and remove them.
-- SQLPage runs on the explorer's SQLite database, so exporter/export.py queries SQL Server
-- and returns JSON.
SET result = sqlpage.exec('python', 'exporter/export.py', 'databases');
SET ok = json_extract($result, '$.ok');

SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;

SELECT 'alert' AS component, 'red' AS color, 'plug-connected-x' AS icon,
    'Cannot connect to SQL Server' AS title,
    json_extract($result, '$.error') || ' Check SQLSERVER_URL in .env and restart the app.' AS description
WHERE $ok = 0;

SELECT 'datagrid' AS component, 'Connected to SQL Server' AS title, 'plug-connected' AS icon WHERE $ok = 1;
SELECT 'Server' AS title, json_extract($result, '$.server') AS description WHERE $ok = 1;
SELECT 'Version' AS title, json_extract($result, '$.version') AS description WHERE $ok = 1;
SELECT 'Login' AS title, json_extract($result, '$.login') AS description WHERE $ok = 1;

SELECT 'list' AS component, 'Choose a database to export from' AS title,
    'No user databases found on this server.' AS empty_title
WHERE $ok = 1;
SELECT json_extract(value, '$.name') AS title,
    'database.sql?db=' || json_extract(value, '$.url_name') AS link,
    'database' AS icon,
    COALESCE(printf('%.1f MB, ', json_extract(value, '$.size_mb')), '') || 'created ' || json_extract(value, '$.created') AS description
FROM json_each($result, '$.databases');

-- Models: exports loaded into the explorer, as "<label>.<table>" tables.
SELECT 'table' AS component, 'Models in the explorer' AS title, TRUE AS small,
    'Model' AS markdown, 'Exports you load into the explorer are listed here.' AS empty_description;
SELECT
    -- Link to the model's first fact table. The URL is encoded here because
    -- sqlpage.url_encode() can't be applied per row.
    COALESCE('[' || m.label || '](/?fact=' || replace(replace(replace(replace(replace(replace(replace(replace(
        (SELECT ft.fact_table FROM meta_fact_table ft
         WHERE substr(ft.fact_table, 1, length(m.label) + 1) = m.label || '.'
         ORDER BY ft.fact_table LIMIT 1),
        '%', '%25'), ' ', '%20'), '&', '%26'), '#', '%23'), '+', '%2B'), '?', '%3F'), '(', '%28'), ')', '%29') || ')',
        m.label) AS Model,
    m.source_server || ' / ' || m.source_database AS Source,
    m.table_count AS Tables,
    printf('%,d', m.row_count) AS Rows,
    m.loaded_at || ' UTC' AS Loaded
FROM export_model m
ORDER BY m.label;

SELECT 'form' AS component, 'unload.sql' AS action, 'Remove a model' AS title,
    'Remove from explorer' AS validate, 'trash' AS validate_icon, 'red' AS validate_color
WHERE EXISTS (SELECT 1 FROM export_model);
SELECT 'label' AS name, 'Model' AS label, 'select' AS type, TRUE AS required, 6 AS width,
    'The exported SQLite file is kept.' AS description,
    (SELECT json_group_array(json_object('label', label, 'value', label)) FROM export_model ORDER BY label) AS options
WHERE EXISTS (SELECT 1 FROM export_model);
