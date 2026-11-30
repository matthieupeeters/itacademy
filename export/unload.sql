-- Spec 003 (story 020): remove a model from the explorer. The exported file is kept.
-- Refuse POSTs from other websites (CSRF): browsers always send Origin with a cross-site POST.
SET origin = sqlpage.header('origin');
SET host = sqlpage.header('host');
SELECT 'redirect' AS component, '/export/index.sql' AS link
WHERE $origin IS NOT NULL AND $origin NOT IN ('http://' || $host, 'https://' || $host);
SELECT 'redirect' AS component, 'index.sql' AS link WHERE COALESCE(:label, '') = '';

SET label_arg = '--label=' || :label;
SET result = sqlpage.exec('python', 'exporter/export.py', 'unload', $label_arg);

SELECT 'redirect' AS component, 'index.sql' AS link WHERE json_extract($result, '$.ok') = 1;

SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;
SELECT 'alert' AS component, 'red' AS color, 'alert-circle' AS icon,
    'Could not remove the model' AS title, json_extract($result, '$.error') AS description,
    'index.sql' AS link, 'Back' AS link_text;
