CREATE TABLE ui_dimension (
    key   TEXT PRIMARY KEY,
    label TEXT NOT NULL,
    sort  INTEGER NOT NULL
);

INSERT INTO ui_dimension (key, label, sort) VALUES
    ('year',        'Year',                1),
    ('quarter',     'Quarter',             2),
    ('month',       'Month',               3),
    ('month_name',  'Month of year',       4),
    ('day_name',    'Day of week',         5),
    ('category',    'Product category',    6),
    ('subcategory', 'Product subcategory', 7),
    ('brand',       'Brand',               8),
    ('product',     'Product',             9),
    ('store',       'Store',              10),
    ('region',      'Store region',       11),
    ('country',     'Store country',      12),
    ('store_type',  'Store type',         13),
    ('segment',     'Customer segment',   14),
    ('age_group',   'Customer age group', 15),
    ('gender',      'Customer gender',    16);

CREATE TABLE ui_measure (
    key   TEXT PRIMARY KEY,
    label TEXT NOT NULL,
    sort  INTEGER NOT NULL
);

INSERT INTO ui_measure (key, label, sort) VALUES
    ('sales',        'Revenue',            1),
    ('profit',       'Profit',             2),
    ('cost',         'Cost',               3),
    ('quantity',     'Units sold',         4),
    ('transactions', 'Transactions',       5),
    ('avg_ticket',   'Average sale value', 6),
    ('margin_pct',   'Margin %',           7);

CREATE TABLE ui_chart_type (
    key   TEXT PRIMARY KEY,
    label TEXT NOT NULL,
    sort  INTEGER NOT NULL
);

INSERT INTO ui_chart_type (key, label, sort) VALUES
    ('line',    'Line',             1),
    ('area',    'Area',             2),
    ('column',  'Column',           3),
    ('bar',     'Bar (horizontal)', 4),
    ('pie',     'Pie',              5),
    ('heatmap', 'Heatmap',          6);
