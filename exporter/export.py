"""SQL Server side of the app: list databases and tables, export tables to SQLite,
and load exports into the explorer database (specs 001 and 003).

SQLPage runs on the explorer's SQLite database and cannot query SQL Server itself,
so the pages in export/ call this script through sqlpage.exec:

    python exporter/export.py databases
    python exporter/export.py tables <database>
    python exporter/export.py export <database> [<tables-json>] [--label=NAME] [--explore]
    python exporter/export.py unload --label=NAME

<tables-json> is a JSON array of table object_ids, as posted by the checkboxes in
export/database.sql (e.g. '["581577110", "613577224"]').

The SQL Server connection comes from SQLSERVER_URL (mssql://user:password@host:port),
which SQLPage loads from .env and passes on. When it is not set, .env is read directly.

Every command prints exactly one JSON object and exits with code 0, so that
sqlpage.exec never fails the page: {"ok": true, ...} or {"ok": false, "error": "..."}.
"""

import argparse
import datetime
import decimal
import json
import os
import re
import sqlite3
import sys
import time
import uuid
from pathlib import Path
from urllib.parse import quote, unquote, urlsplit

PROJECT_ROOT = Path(__file__).resolve().parent.parent
EXPORT_DIR = PROJECT_ROOT / "exports"
EXPLORER_DB = PROJECT_ROOT / "sqlpage" / "sqlpage.db"  # inside sqlpage/, which SQLPage never serves
BATCH_SIZE = 5000
LABEL_PATTERN = r"[A-Za-z][A-Za-z0-9_-]{0,39}"

# pyodbc can't read these types directly, so they are converted to text in the SELECT.
TEXT_CONVERSIONS = {
    "geography": "{col}.ToString()",
    "geometry": "{col}.ToString()",
    "hierarchyid": "{col}.ToString()",
    "sql_variant": "CONVERT(nvarchar(4000), {col})",
    "xml": "CONVERT(nvarchar(max), {col})",
    "datetimeoffset": "CONVERT(nvarchar(34), {col}, 127)",
    "time": "CONVERT(varchar(16), {col})",
}

sqlite3.register_adapter(decimal.Decimal, str)
sqlite3.register_adapter(datetime.date, lambda d: d.isoformat())
sqlite3.register_adapter(datetime.datetime, lambda d: d.isoformat(sep=" "))
sqlite3.register_adapter(datetime.time, lambda t: t.isoformat())
sqlite3.register_adapter(uuid.UUID, str)


class UserError(Exception):
    """An error with a message that is meant for the user."""


def main() -> int:
    parser = argparse.ArgumentParser(description="SQL Server to SQLite exporter.")
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("databases", help="list the user databases on the server")
    tables = commands.add_parser("tables", help="list the tables of a database")
    tables.add_argument("database")
    export = commands.add_parser("export", help="export tables to a new SQLite file")
    export.add_argument("database")
    # Optional: sqlpage.exec leaves out NULL arguments, e.g. when no checkbox is ticked.
    export.add_argument("tables", nargs="?", default="", help="JSON array of table object_ids")
    export.add_argument("--label", help="name of the model in the explorer (default: the database name)")
    export.add_argument("--explore", action="store_true", help="also load the tables into the explorer")
    export.add_argument("--out-dir", type=Path, default=EXPORT_DIR)
    export.add_argument("--explorer-db", type=Path, default=EXPLORER_DB)
    unload = commands.add_parser("unload", help="remove a model from the explorer")
    unload.add_argument("--label", required=True)
    unload.add_argument("--explorer-db", type=Path, default=EXPLORER_DB)
    args = parser.parse_args()

    try:
        if args.command == "databases":
            result = list_databases()
        elif args.command == "tables":
            result = list_tables(args.database)
        elif args.command == "export":
            if args.explore:  # check what can be checked before writing any file
                label = check_label(args.label or default_label(args.database))
                open_explorer_db(args.explorer_db).close()
            result = export_tables(args.database, parse_table_ids(args.tables), args.out_dir)
            if args.explore:
                # The file is complete at this point: a failed load is reported next to it, not instead of it.
                try:
                    result["model"] = load_into_explorer(args.explorer_db, label, args.database,
                                                         args.out_dir / result["file"])
                except Exception as e:
                    result["model_error"] = str(e) if isinstance(e, UserError) else describe_error(e)
        else:
            result = unload_model(args.explorer_db, check_label(args.label))
        print(json.dumps({"ok": True, **result}))
    except UserError as e:
        print(json.dumps({"ok": False, "error": str(e)}))
    except Exception as e:  # show unexpected errors in the UI instead of a blank failure
        print(json.dumps({"ok": False, "error": describe_error(e)}))
    return 0


def describe_error(e: Exception) -> str:
    if type(e).__module__ == "pyodbc":
        return f"SQL Server error: {e.args[-1]}"
    return f"{type(e).__name__}: {e}"


# --- SQL Server: browsing (spec 001, stories 001 and 003) ---------------------------------

def list_databases() -> dict:
    with connect("master") as source:
        server, version, edition, login = source.execute(
            """SELECT @@SERVERNAME, CAST(SERVERPROPERTY('ProductVersion') AS nvarchar(128)),
                      CAST(SERVERPROPERTY('Edition') AS nvarchar(128)), SUSER_SNAME()""").fetchone()
        # sys.master_files is only visible with VIEW ANY DEFINITION or similar, hence the LEFT JOIN:
        # for other logins the size is unknown. HAS_DBACCESS hides databases the login can't open.
        rows = source.execute(
            """SELECT d.name, SUM(CAST(f.size AS bigint)) * 8 / 1024.0, CONVERT(char(10), d.create_date, 23)
               FROM sys.databases d LEFT JOIN sys.master_files f ON f.database_id = d.database_id
               WHERE d.database_id > 4 AND d.state_desc = 'ONLINE'  -- skip master, tempdb, model, msdb
                 AND HAS_DBACCESS(d.name) = 1
               GROUP BY d.name, d.create_date
               ORDER BY d.name""").fetchall()
    return {
        "server": server, "version": f"{version} ({edition})", "login": login,
        "databases": [{"name": name, "url_name": quote(name, safe=""),
                       "size_mb": None if size is None else round(float(size), 1),
                       "created": created} for name, size, created in rows],
    }


def list_tables(database: str) -> dict:
    with connect(database) as source:
        rows = source.execute(
            """SELECT t.object_id, s.name, t.name, SUM(p.rows)
               FROM sys.tables t
               JOIN sys.schemas s ON s.schema_id = t.schema_id
               JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
               WHERE t.is_ms_shipped = 0
               GROUP BY t.object_id, s.name, t.name
               ORDER BY s.name, t.name""").fetchall()
    return {
        "database": database, "url_name": quote(database, safe=""), "default_label": default_label(database),
        "tables": [{"object_id": str(object_id), "schema": schema, "name": name, "rows": rows}
                   for object_id, schema, name, rows in rows],
    }


def connect(database: str):
    try:
        import pyodbc
    except ImportError as e:
        raise UserError("Python package pyodbc is not installed. Start the app with start.ps1, "
                        "or run: pip install -r exporter/requirements.txt") from e

    url = os.environ.get("SQLSERVER_URL") or read_dotenv().get("SQLSERVER_URL")
    if not url:
        raise UserError("SQLSERVER_URL is not set. Copy .env.example to .env and fill it in.")
    parts = urlsplit(url)
    if parts.scheme != "mssql" or not parts.hostname:
        raise UserError("SQLSERVER_URL must look like mssql://user:password@host:port")

    drivers = [d for d in pyodbc.drivers() if re.fullmatch(r"ODBC Driver \d+ for SQL Server", d)]
    if not drivers:
        raise UserError("No Microsoft ODBC Driver for SQL Server found. Install ODBC Driver 18 for SQL Server.")
    driver = max(drivers, key=lambda d: int(re.search(r"\d+", d).group()))

    def odbc_value(value: str) -> str:
        return "{" + value.replace("}", "}}") + "}"

    # TrustServerCertificate: the local development container uses a self-signed certificate.
    connection_string = (
        f"DRIVER={odbc_value(driver)};SERVER={parts.hostname},{parts.port or 1433};"
        f"DATABASE={odbc_value(database)};UID={odbc_value(unquote(parts.username or ''))};"
        f"PWD={odbc_value(unquote(parts.password or ''))};TrustServerCertificate=yes")
    try:
        return pyodbc.connect(connection_string, autocommit=True, timeout=10)
    except pyodbc.Error as e:
        if e.args and e.args[0] in ("28000", "42000"):  # login failed, or the database doesn't exist or is closed to it
            raise UserError(f"Cannot open database {database!r} with this login. Check that the database exists "
                            f"and SQLSERVER_URL in .env. ({e.args[-1].split(';')[0]})") from e
        raise


def read_dotenv() -> dict:
    env_file = PROJECT_ROOT / ".env"
    if not env_file.exists():
        return {}
    pairs = (line.split("=", 1) for line in env_file.read_text().splitlines()
             if "=" in line and not line.lstrip().startswith("#"))
    return {k.strip(): v.strip().strip('"') for k, v in pairs}


# --- SQL Server to SQLite export (spec 001, story 007) ------------------------------------

def parse_table_ids(tables_json: str) -> list[int]:
    if not tables_json.strip():
        raise UserError("Select at least one table to export.")
    try:
        ids = [int(t) for t in json.loads(tables_json)]
    except (ValueError, TypeError) as e:
        raise UserError(f"Invalid table selection: {tables_json!r}") from e
    if not ids:
        raise UserError("Select at least one table to export.")
    return ids


def export_tables(database: str, table_ids: list[int], out_dir: Path) -> dict:
    started = time.monotonic()
    with connect(database) as source:
        tables = read_tables(source, table_ids)
        target, partial = reserve_file_name(out_dir, safe_file_name(database))
        try:
            dest = sqlite3.connect(partial)
            try:
                for table in tables:
                    dest.execute(create_table_sql(table, tables))
                    table["rows"] = copy_rows(source, dest, table)
                dest.commit()
            finally:
                dest.close()
            partial.replace(target)
        finally:
            partial.unlink(missing_ok=True)

    return {
        "database": database,
        "file": target.name,
        "bytes": target.stat().st_size,
        "seconds": round(time.monotonic() - started, 1),
        "tables": [{"source": t["source"], "target": t["target"], "rows": t["rows"]} for t in tables],
    }


def reserve_file_name(out_dir: Path, base: str) -> tuple[Path, Path]:
    """Returns a new `<base>_<timestamp>[_n].sqlite` that doesn't exist yet, and its .partial file,
    which is created here so that concurrent exports can't pick the same name."""
    out_dir.mkdir(parents=True, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d_%H%M%S")
    for n in range(1, 1000):
        target = out_dir / f"{base}_{stamp}{'' if n == 1 else f'_{n}'}.sqlite"
        partial = target.with_suffix(".sqlite.partial")
        if target.exists():
            continue
        try:
            partial.open("x").close()  # an empty file is a valid new SQLite database
        except FileExistsError:
            continue
        return target, partial
    raise UserError("Too many exports of this database in one second.")


def read_tables(source, table_ids: list[int]) -> list[dict]:
    """Reads names, columns, keys and foreign keys of the selected tables."""
    # Filtered here rather than with IN (...): SQL Server allows at most 2100 parameters.
    selected = set(table_ids)
    rows = [r for r in source.execute(
        """SELECT t.object_id, s.name, t.name
           FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
           ORDER BY s.name, t.name""").fetchall() if r[0] in selected]
    missing = selected - {r[0] for r in rows}
    if missing:
        raise UserError(f"Tables not found (were they dropped?): object_id {sorted(missing)}")

    tables = []
    for object_id, schema, name in rows:
        keys = read_keys(source, object_id)
        tables.append({
            "object_id": object_id,
            "schema": schema,
            "name": name,
            "source": f"{schema}.{name}",
            # SQLite has no schemas: dbo tables keep their name, others get a schema prefix.
            "target": name if schema == "dbo" else f"{schema}_{name}",
            "columns": read_columns(source, object_id),
            "primary_key": keys.pop("primary", []),
            "unique_keys": list(keys.values()),
            "foreign_keys": read_foreign_keys(source, object_id),
        })

    targets = [t["target"].lower() for t in tables]
    duplicates = {t for t in targets if targets.count(t) > 1}
    if duplicates:
        raise UserError(f"These tables would get the same name in SQLite: {', '.join(sorted(duplicates))}")
    return tables


def read_keys(source, object_id: int) -> dict:
    """Primary key (as "primary") and unique keys: column lists by index id. Unique keys are kept
    because foreign keys may reference them, and SQLite requires the referenced columns to be unique."""
    keys: dict = {}
    for index_id, is_primary, column in source.execute(
            """SELECT i.index_id, i.is_primary_key, c.name
               FROM sys.indexes i
               JOIN sys.index_columns ic ON ic.object_id = i.object_id AND ic.index_id = i.index_id
               JOIN sys.columns c ON c.object_id = ic.object_id AND c.column_id = ic.column_id
               WHERE i.object_id = ? AND i.is_unique = 1 AND i.has_filter = 0 AND ic.is_included_column = 0
               ORDER BY i.index_id, ic.key_ordinal""", object_id):
        keys.setdefault("primary" if is_primary else index_id, []).append(column)
    return keys


def read_columns(source, object_id: int) -> list[dict]:
    # Alias types (sysname, or user-defined like AdventureWorks' Name) are mapped to their base type,
    # so that SQLite gets a type name it understands. CLR types (geography, ...) keep their own name.
    rows = source.execute(
        """SELECT c.name, CASE WHEN ty.user_type_id <> ty.system_type_id AND ty.is_assembly_type = 0
                               THEN TYPE_NAME(c.system_type_id) ELSE ty.name END,
                  c.max_length, c.precision, c.scale, c.is_nullable
           FROM sys.columns c JOIN sys.types ty ON ty.user_type_id = c.user_type_id
           WHERE c.object_id = ?
           ORDER BY c.column_id""",
        object_id,
    ).fetchall()
    return [{"name": name, "type": sqlite_type(type_name, max_length, precision, scale),
             "source_type": type_name, "nullable": bool(nullable)}
            for name, type_name, max_length, precision, scale, nullable in rows]


def read_foreign_keys(source, object_id: int) -> list[dict]:
    rows = source.execute(
        """SELECT fk.object_id, pc.name, fk.referenced_object_id, rc.name
           FROM sys.foreign_keys fk
           JOIN sys.foreign_key_columns fkc ON fkc.constraint_object_id = fk.object_id
           JOIN sys.columns pc ON pc.object_id = fkc.parent_object_id AND pc.column_id = fkc.parent_column_id
           JOIN sys.columns rc ON rc.object_id = fkc.referenced_object_id AND rc.column_id = fkc.referenced_column_id
           WHERE fk.parent_object_id = ?
           ORDER BY fk.object_id, fkc.constraint_column_id""",
        object_id,
    ).fetchall()
    keys: dict[int, dict] = {}
    for fk_id, column, referenced_id, referenced_column in rows:
        key = keys.setdefault(fk_id, {"referenced_object_id": referenced_id, "columns": [], "referenced_columns": []})
        key["columns"].append(column)
        key["referenced_columns"].append(referenced_column)
    return list(keys.values())


def sqlite_type(type_name: str, max_length: int, precision: int, scale: int) -> str:
    """Keeps the SQL Server type name, so SQLite's type affinity rules give a sensible storage class."""
    t = type_name.upper()
    if type_name in ("varchar", "char", "varbinary", "binary"):
        return f"{t}({'MAX' if max_length == -1 else max_length})"
    if type_name in ("nvarchar", "nchar"):
        return f"{t}({'MAX' if max_length == -1 else max_length // 2})"
    if type_name in ("decimal", "numeric"):
        return f"{t}({precision},{scale})"
    if type_name in ("datetime2", "datetimeoffset", "time"):
        return f"{t}({scale})"
    return t


def create_table_sql(table: dict, tables: list[dict]) -> str:
    lines = [f"{q(c['name'])} {c['type']}{'' if c['nullable'] else ' NOT NULL'}" for c in table["columns"]]
    if table["primary_key"]:
        lines.append(f"PRIMARY KEY ({', '.join(map(q, table['primary_key']))})")
    for columns in table["unique_keys"]:
        lines.append(f"UNIQUE ({', '.join(map(q, columns))})")
    exported = {t["object_id"]: t["target"] for t in tables}
    for fk in table["foreign_keys"]:
        if fk["referenced_object_id"] in exported:  # only keep keys between exported tables
            lines.append(f"FOREIGN KEY ({', '.join(map(q, fk['columns']))}) "
                         f"REFERENCES {q(exported[fk['referenced_object_id']])} "
                         f"({', '.join(map(q, fk['referenced_columns']))})")
    return f"CREATE TABLE {q(table['target'])} (\n  " + ",\n  ".join(lines) + "\n)"


def copy_rows(source, dest, table: dict) -> int:
    select_list = ", ".join(
        TEXT_CONVERSIONS.get(c["source_type"], "{col}").format(col=bracket(c["name"])) for c in table["columns"])
    cursor = source.execute(f"SELECT {select_list} FROM {bracket(table['schema'])}.{bracket(table['name'])}")
    insert = f"INSERT INTO {q(table['target'])} VALUES ({', '.join('?' * len(table['columns']))})"
    count = 0
    while batch := cursor.fetchmany(BATCH_SIZE):
        dest.executemany(insert, [tuple(row) for row in batch])
        count += len(batch)
    return count


# --- Explorer models (spec 003, stories 015 and 020) --------------------------------------

def default_label(database: str) -> str:
    label = re.sub(r"[^A-Za-z0-9_-]+", "_", database).strip("_-")[:40]
    return label if re.fullmatch(LABEL_PATTERN, label) else "export"


def check_label(label: str) -> str:
    if not re.fullmatch(LABEL_PATTERN, label or ""):
        raise UserError("A model name starts with a letter and contains at most 40 letters, digits, '_' or '-'.")
    return label


def load_into_explorer(explorer_db: Path, label: str, database: str, export_file: Path) -> dict:
    """Copies the tables of an export file into the explorer database as "<label>.<table>",
    replacing an earlier model with the same label. Runs in one transaction."""
    db = open_explorer_db(explorer_db)
    try:
        db.execute("ATTACH DATABASE ? AS export", (str(export_file),))
        db.execute("BEGIN IMMEDIATE")
        removed = drop_model_tables(db, label)
        tables = [r[0] for r in db.execute(
            "SELECT name FROM export.sqlite_master WHERE type = 'table' ORDER BY name")]
        rows = 0
        for name in tables:
            create_sql = db.execute("SELECT sql FROM export.sqlite_master WHERE name = ?", (name,)).fetchone()[0]
            db.execute(prefix_table_names(create_sql, tables, f"{label}."))
            db.execute(f"INSERT INTO main.{q(label + '.' + name)} SELECT * FROM export.{q(name)}")
            rows += db.execute(f"SELECT COUNT(*) FROM main.{q(label + '.' + name)}").fetchone()[0]
        db.execute(
            """INSERT INTO export_model (label, source_server, source_database, export_file, table_count, row_count)
               VALUES (?, ?, ?, ?, ?, ?)""",
            (label, server_name(), database, export_file.name, len(tables), rows))
        db.execute("COMMIT")
        return {"label": label, "tables": [f"{label}.{t}" for t in tables], "replaced": removed > 0}
    except BaseException:
        if db.in_transaction:
            db.execute("ROLLBACK")
        raise
    finally:
        db.close()


def unload_model(explorer_db: Path, label: str) -> dict:
    db = open_explorer_db(explorer_db)
    try:
        db.execute("BEGIN IMMEDIATE")
        known = db.execute("SELECT COUNT(*) FROM export_model WHERE label = ? COLLATE NOCASE", (label,)).fetchone()[0]
        removed = drop_model_tables(db, label)
        db.execute("COMMIT")
    except BaseException:
        if db.in_transaction:
            db.execute("ROLLBACK")
        raise
    finally:
        db.close()
    if not removed and not known:
        raise UserError(f"There is no model named {label!r} in the explorer.")
    return {"label": label, "tables_removed": removed}


def open_explorer_db(path: Path) -> sqlite3.Connection:
    if not path.exists():
        raise UserError(f"Explorer database {path.name} not found. Start the app once to create it.")
    db = sqlite3.connect(path, isolation_level=None, timeout=30)  # manual transactions
    if not db.execute("SELECT 1 FROM sqlite_master WHERE name = 'export_model'").fetchone():
        db.close()
        raise UserError("The explorer database has no export_model table. Restart SQLPage to apply its migrations.")
    return db


def drop_model_tables(db: sqlite3.Connection, label: str) -> int:
    """Drops the tables of a model and the explorer pages generated for them, and unregisters it.
    Model names are case-insensitive, like SQLite table names."""
    prefix = f"{label}."
    tables = [r[0] for r in db.execute(
        "SELECT name FROM main.sqlite_master WHERE type = 'table' AND lower(substr(name, 1, ?)) = lower(?)",
        (len(prefix), prefix))]
    db.execute("DELETE FROM export_model WHERE label = ? COLLATE NOCASE", (label,))
    for name in tables:
        db.execute(f"DROP TABLE main.{q(name)}")
        # index.sql stores a generated page per fact table as dynamic/<hex of the UTF-8 name>.sql
        db.execute("DELETE FROM sqlpage_files WHERE path = ?", (f"dynamic/{name.encode().hex().upper()}.sql",))
    return len(tables)


def prefix_table_names(create_sql: str, tables: list[str], prefix: str) -> str:
    """Puts `prefix` before the table name and the REFERENCES targets of a CREATE TABLE
    statement that create_table_sql() wrote, where all names are double-quoted."""
    def prefixed(match: re.Match) -> str:
        name = match.group(2).replace('""', '"')
        return match.group(1) + (q(prefix + name) if name in tables else match.group(0)[len(match.group(1)):])
    return re.sub(r'((?:^CREATE TABLE|REFERENCES) )"((?:[^"]|"")*)"', prefixed, create_sql)


def server_name() -> str:
    url = os.environ.get("SQLSERVER_URL") or read_dotenv().get("SQLSERVER_URL") or ""
    parts = urlsplit(url)
    return f"{parts.hostname}:{parts.port or 1433}" if parts.hostname else "unknown"


# --- Helpers -------------------------------------------------------------------------------

def q(identifier: str) -> str:
    """Quotes an identifier for SQLite."""
    return '"' + identifier.replace('"', '""') + '"'


def bracket(identifier: str) -> str:
    """Quotes an identifier for SQL Server."""
    return "[" + identifier.replace("]", "]]") + "]"


def safe_file_name(name: str) -> str:
    return re.sub(r"[^A-Za-z0-9_.-]+", "_", name).strip("._") or "export"


if __name__ == "__main__":
    sys.exit(main())
