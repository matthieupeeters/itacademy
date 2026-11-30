-- Event and detail browser. All querying happens in browser/browser.py, which reads the
-- configured source (config/*.json, chosen with BROWSER_CONFIG in .env) and returns JSON:
-- filter fields with options, and the table and CSV as lists of SQLPage components.
SET vars = sqlpage.variables('get');
SET result = sqlpage.exec('python', 'browser/browser.py', 'query', '--', $vars);
SET ok = json_extract($result, '$.ok');

-- In CSV mode the csv component must be the first one, so every UI statement below is skipped.
SELECT 'dynamic' AS component, json_extract($result, '$.csv') AS properties
WHERE $format = 'csv' AND $ok = '1';

SELECT 'csv' AS component, 'fout.csv' AS filename
WHERE $format = 'csv' AND COALESCE($ok, '0') <> '1';
SELECT json_extract($result, '$.error') AS fout
WHERE $format = 'csv' AND COALESCE($ok, '0') <> '1';

SELECT 'shell' AS component,
    COALESCE(json_extract($result, '$.title'), 'Gebeurtenis en detail browser') AS title,
    'list-search' AS icon, 'nl' AS language,
    'Bron: ' || COALESCE(json_extract($result, '$.source'), 'onbekend') AS footer
WHERE COALESCE($format, '') <> 'csv';

SELECT 'alert' AS component, 'danger' AS color, 'Fout' AS title,
    json_extract($result, '$.error') AS description
WHERE COALESCE($format, '') <> 'csv' AND COALESCE($ok, '0') <> '1';

SELECT 'form' AS component, 'get' AS method, TRUE AS auto_submit
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1';

SELECT 'view' AS name, 'Vraag' AS label, 'select' AS type, 12 AS width,
    json_extract($result, '$.views') AS options
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1';

SELECT json_extract(value, '$.name') AS name,
    json_extract(value, '$.label')
        || iif(json_extract(value, '$.truncated'), ' (eerste ' || json_array_length(value, '$.options') || ')', '') AS label,
    'select' AS type, TRUE AS multiple, TRUE AS dropdown, 'Alle' AS placeholder,
    iif(json_extract(value, '$.name') IN ('gebeurtenis[]', 'detail[]'), 6, 3) AS width,
    json_extract(value, '$.options') AS options
FROM json_each($result, '$.filters')
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1';

SELECT 'alert' AS component, 'info' AS color, 'Kies eerst een filter' AS title,
    'Om te grote vragen te voorkomen is een keuze nodig voor: '
        || (SELECT group_concat(value, ', ') FROM json_each($result, '$.missing')) || '.' AS description
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_array_length($result, '$.missing') > 0;

SELECT 'alert' AS component, 'warning' AS color, 'Resultaat ingekort' AS title,
    'Alleen de eerste ' || json_extract($result, '$.max_rows')
        || ' regels worden getoond. Verfijn de filters voor een volledig overzicht.' AS description
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_extract($result, '$.truncated');

SELECT 'button' AS component, 'end' AS justify
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_array_length($result, '$.missing') = 0;
SELECT 'Download CSV' AS title, 'download' AS icon, 'primary' AS color,
    json_extract($result, '$.csv_url') AS link
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_array_length($result, '$.missing') = 0;

SELECT 'dynamic' AS component, json_extract($result, '$.table') AS properties
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_array_length($result, '$.missing') = 0;

SELECT 'text' AS component,
    'Aantal episodes telt **unieke** episodes: één episode kan bij meerdere regels voorkomen, '
    || 'dus de regels tellen niet op tot het totaal. Het percentage is het deel van alle episodes in de selectie. '
    || 'Klik op een gebeurtenis of detail om verder in te zoomen.' AS contents_md
WHERE COALESCE($format, '') <> 'csv' AND $ok = '1' AND json_array_length($result, '$.missing') = 0;
