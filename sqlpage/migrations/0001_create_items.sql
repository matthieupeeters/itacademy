CREATE TABLE items (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    description TEXT,
    created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

INSERT INTO items (name, description) VALUES
    ('First item', 'Created by the initial migration'),
    ('Second item', 'Edit sqlpage/migrations to change the schema');
