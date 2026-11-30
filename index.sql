-- The explorer UI for a fact table is generated from sqlpage/explorer.sql.tpl and the meta_* views
-- (see migration 0004), stored in sqlpage_files, and embedded below. SQLite cannot run dynamic SQL,
-- so generating a page is how table and column names discovered at runtime get into queries.
SET fact_name = COALESCE(
    (SELECT fact_table FROM meta_fact_table WHERE fact_table = $fact),
    (SELECT fact_table FROM meta_fact_table ORDER BY fact_table LIMIT 1));
SET page_path = 'dynamic/' || hex($fact_name) || '.sql';
SET template  = sqlpage.read_file_as_text('sqlpage/explorer.sql.tpl');

INSERT INTO sqlpage_files (path, contents, last_modified)
WITH
a AS (
    SELECT
        attr_key AS k,
        CAST(substr(attr_key, 2) AS INTEGER) AS n,
        dim_ord,
        'd' || dim_ord || '."' || replace(attr_column, '"', '""') || '"' AS col_expr,
        'f."' || replace(fk_column, '"', '""') || '"' AS sort_expr,
        '"' || replace(attr_column, '"', '""') || '"' AS qcol,
        '"' || replace(dim_table, '"', '""') || '"' AS qdim,
        '''' || replace(label, '''', '''''') || '''' AS qlabel,
        '(json_array_length($f_' || attr_key || ') = 0 OR CAST(x."' || replace(attr_column, '"', '""')
            || '" AS TEXT) IN (SELECT value FROM json_each($f_' || attr_key || ')))' AS filt_x
    FROM meta_attribute
    WHERE fact_table = $fact_name
    ORDER BY n
),
d AS (
    SELECT
        dim_ord,
        '"' || replace(fk_column, '"', '""') || '"' AS qfk,
        '"' || replace(dim_key, '"', '""') || '"' AS qkey,
        '"' || replace(dim_table, '"', '""') || '"' AS qdim
    FROM meta_dimension
    WHERE fact_table = $fact_name
    ORDER BY dim_ord
),
dr AS (
    SELECT
        d.*,
        COALESCE((SELECT group_concat(filt_x, ' AND ') FROM a WHERE a.dim_ord = d.dim_ord), '1') AS role_filter,
        COALESCE((SELECT group_concat('json_array_length($f_' || k || ') = 0', ' AND ') FROM a WHERE a.dim_ord = d.dim_ord), '1') AS role_unfiltered
    FROM d
),
m AS (
    SELECT
        '''' || replace(measure_key, '''', '''''') || '''' AS qkey,
        '''' || replace(label, '''', '''''') || '''' AS qlabel,
        expr,
        ord
    FROM meta_measure
    WHERE fact_table = $fact_name
    ORDER BY ord
),
p AS (
    SELECT
        (SELECT COUNT(*) FROM a) AS n_attrs,
        (SELECT group_concat('''' || k || '''', ', ') FROM a) AS attr_keys,
        (SELECT group_concat('(''' || k || ''', ' || qlabel || ')', ', ') FROM a) AS attr_values,
        (SELECT group_concat('        WHEN ''' || k || ''' THEN CAST(' || col_expr || ' AS TEXT)', char(10)) FROM a) AS attr_case,
        (SELECT group_concat(' WHEN ''' || k || ''' THEN ' || qlabel, '') FROM a) AS attr_label_case,
        (SELECT group_concat(' WHEN ''' || k || ''' THEN ' || sort_expr, '') FROM a) AS sort_case,
        COALESCE((SELECT group_concat('(''' || k || ''', ' || n || ', (SELECT COUNT(DISTINCT ' || qcol || ') FROM ' || qdim || '))', ', ')
                  FROM a WHERE dim_ord = 1), '(NULL, NULL, NULL)') AS x_candidates,
        COALESCE((SELECT group_concat('(''' || k || ''', ' || n || ', (SELECT COUNT(DISTINCT ' || qcol || ') FROM ' || qdim || '))', ', ')
                  FROM a WHERE dim_ord = 2), '(NULL, NULL, NULL)') AS series_candidates,
        (SELECT group_concat('LEFT JOIN ' || qdim || ' d' || dim_ord || ' ON d' || dim_ord || '.' || qkey || ' = f.' || qfk, char(10)) FROM dr) AS joins,
        (SELECT group_concat(
            '        keys_' || r.dim_ord || ' AS (SELECT DISTINCT f.' || r.qfk || ' AS key FROM "' || replace($fact_name, '"', '""') || '" f WHERE '
            || COALESCE((SELECT group_concat('(' || o.role_unfiltered || ' OR f.' || o.qfk || ' IN (SELECT x.' || o.qkey || ' FROM ' || o.qdim
                                             || ' x WHERE ' || o.role_filter || '))', ' AND ')
                         FROM dr o WHERE o.dim_ord <> r.dim_ord), '1')
            || '),', char(10)) FROM dr r) AS role_keys,
        (SELECT group_concat(qkey, ', ') FROM m) AS measure_keys,
        (SELECT group_concat('(' || qkey || ', ' || qlabel || ')', ', ') FROM m) AS measure_values,
        (SELECT group_concat('        WHEN ' || qkey || ' THEN ' || expr, char(10)) FROM m) AS measure_case,
        (SELECT group_concat(' WHEN ' || qkey || ' THEN ' || qlabel, '') FROM m) AS measure_label_case,
        COALESCE((SELECT qkey FROM m WHERE ord > 0 ORDER BY ord LIMIT 1), '''count''') AS default_measure,
        (SELECT group_concat('SET f_' || k || ' = CASE WHEN json_valid($' || k || ') THEN iif(json_type($' || k
                             || ') = ''array'', $' || k || ', ''[]'') ELSE ''[]'' END;', char(10)) FROM a) AS filter_sets,
        (SELECT group_concat('(json_array_length($f_' || k || ') = 0 OR CAST(' || col_expr
                             || ' AS TEXT) IN (SELECT value FROM json_each($f_' || k || ')))', char(10) || '  AND ') FROM a) AS filter_where,
        (SELECT group_concat(
            'SELECT ''' || k || '[]'' AS name, ' || qlabel || ' AS label, ''select'' AS type, TRUE AS multiple, TRUE AS dropdown, ''All'' AS placeholder, 2 AS width,' || char(10)
            || '    (SELECT json_group_array(json_object(''label'', v, ''value'', v, ''selected'', json(iif(v IN (SELECT value FROM json_each($f_' || k || ')), ''true'', ''false''))))' || char(10)
            || '     FROM (SELECT CAST(raw AS TEXT) AS v FROM (SELECT DISTINCT ' || qcol || ' AS raw FROM ' || qdim || ' WHERE ' || qcol || ' IS NOT NULL ORDER BY raw))) AS options' || char(10)
            || 'WHERE COALESCE($format, ''html'') <> ''csv'' AND (SELECT COUNT(DISTINCT ' || qcol || ') FROM ' || qdim || ') <= 200;',
            char(10) || char(10)) FROM a) AS filter_fields,
        (SELECT group_concat('''' || k || ''', $f_' || k, ', ') FROM a) AS link_filters,
        (SELECT group_concat('json_array_length($f_' || k || ') > 0', ' OR ') FROM a) AS any_filter,
        (SELECT group_concat(
            'SELECT ''' || k || '[]'', CAST(x.' || qcol || ' AS TEXT) FROM ' || qdim || ' x WHERE x.'
            || (SELECT qkey FROM dr WHERE dr.dim_ord = a.dim_ord) || ' IN (SELECT key FROM keys_' || dim_ord || ') AND '
            || COALESCE((SELECT group_concat(a2.filt_x, ' AND ') FROM a a2 WHERE a2.dim_ord = a.dim_ord AND a2.k <> a.k), '1'),
            char(10) || '            UNION ') FROM a) AS available,
        (SELECT group_concat('SELECT ''' || k || '[]'', CAST(' || qcol || ' AS TEXT) FROM ' || qdim,
                             char(10) || '            UNION ') FROM a) AS members
)
SELECT
    $page_path,
    CAST(
        replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
        replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
        replace(replace(replace(replace(replace(
            $template,
            '{{FACT}}', '"' || replace($fact_name, '"', '""') || '"'),
            '{{FACT_LITERAL}}', '''' || replace($fact_name, '''', '''''') || ''''),
            '{{PAGE_PATH}}', '''' || replace($page_path, '''', '''''') || ''''),
            '{{CSV_NAME}}', '''' || replace($fact_name || '.csv', '''', '''''') || ''''),
            '{{ATTR_KEYS}}', attr_keys),
            '{{ATTR_VALUES}}', attr_values),
            '{{ATTR_CASE}}', attr_case),
            '{{ATTR_LABEL_CASE}}', attr_label_case),
            '{{SORT_CASE}}', sort_case),
            '{{X_CANDIDATES}}', x_candidates),
            '{{SERIES_CANDIDATES}}', series_candidates),
            '{{JOINS}}', joins),
            '{{MEASURE_KEYS}}', measure_keys),
            '{{MEASURE_VALUES}}', measure_values),
            '{{MEASURE_CASE}}', measure_case),
            '{{MEASURE_LABEL_CASE}}', measure_label_case),
            '{{DEFAULT_MEASURE}}', default_measure),
            '{{FILTER_SETS}}', filter_sets),
            '{{FILTER_WHERE}}', filter_where),
            '{{FILTER_FIELDS}}', filter_fields),
            '{{LINK_FILTERS}}', link_filters),
            '{{ANY_FILTER}}', any_filter),
            '{{ROLE_KEYS}}', role_keys),
            '{{AVAILABLE}}', available),
            '{{MEMBERS}}', members)
    AS BLOB),
    CURRENT_TIMESTAMP
FROM p
WHERE n_attrs > 0
ON CONFLICT (path) DO UPDATE SET contents = excluded.contents, last_modified = excluded.last_modified
WHERE sqlpage_files.contents <> excluded.contents;

SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;

SELECT 'alert' AS component, 'warning' AS color, 'No fact tables found' AS title,
    'A fact table is a table with foreign keys to dimension tables, which no other table references. '
    || 'Export one from SQL Server to explore it here.' AS description,
    '/export/' AS link, 'Export from SQL Server' AS link_text
WHERE $fact_name IS NULL;

SELECT 'table' AS component, TRUE AS small
WHERE $fact_name IS NOT NULL;

SELECT
    ft.fact_table AS "Fact table",
    (SELECT group_concat(role || ' → ' || dim_table, ', ')
     FROM (SELECT role, dim_table FROM meta_dimension d WHERE d.fact_table = ft.fact_table ORDER BY dim_ord)) AS "Dimensions",
    (SELECT group_concat(substr(measure_key, 5), ', ')
     FROM (SELECT measure_key FROM meta_measure ms WHERE ms.fact_table = ft.fact_table AND measure_key LIKE 'sum:%' ORDER BY ord)) AS "Measures"
FROM meta_fact_table ft
ORDER BY ft.fact_table;

SELECT 'form' AS component, 'get' AS method, TRUE AS auto_submit
WHERE $fact_name IS NOT NULL;

SELECT 'fact' AS name, 'Fact table' AS label, 'select' AS type, 4 AS width,
    (SELECT json_group_array(json_object('label', fact_table, 'value', fact_table, 'selected', json(iif(fact_table = $fact_name, 'true', 'false'))))
     FROM (SELECT fact_table FROM meta_fact_table ORDER BY fact_table)) AS options
WHERE $fact_name IS NOT NULL;

SELECT 'alert' AS component, 'warning' AS color, 'No dimension attributes' AS title,
    'The dimension tables of ' || $fact_name || ' have no columns besides their keys.' AS description
WHERE $fact_name IS NOT NULL AND NOT EXISTS (SELECT 1 FROM meta_attribute WHERE fact_table = $fact_name);

SELECT 'dynamic' AS component, sqlpage.run_sql(path) AS properties
FROM sqlpage_files
WHERE path = $page_path;
