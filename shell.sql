-- Page shell with the navigation menu, shared by all pages:
--   SELECT 'dynamic' AS component, sqlpage.run_sql('shell.sql') AS properties;
SELECT 'shell' AS component, 'Data Explorer' AS title, 'chart-bar' AS icon, '/' AS link,
    json_object('title', 'Explore', 'link', '/', 'icon', 'chart-bar') AS menu_item,
    json_object('title', 'Export from SQL Server', 'link', '/export/', 'icon', 'database-export') AS menu_item;
