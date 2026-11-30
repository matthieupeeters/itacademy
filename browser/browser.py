"""Data access for the event and detail browser (index.sql).

SQLPage runs on its own SQLite database and cannot query another database, so index.sql
passes the request's GET variables to this script through sqlpage.exec:

    python browser/browser.py query -- <get-variables-json>

The script reads the configuration (BROWSER_CONFIG, default config/demo.json), queries the
configured source (SQLite or SQL Server) and prints exactly one JSON object with everything
the page shows: filter fields with their options, the result table and the CSV rows.
It always exits with code 0, so that sqlpage.exec never fails the page; errors are
{"ok": false, "error": "..."}.
"""

import json
import os
import re
import sqlite3
import sys
from pathlib import Path
from urllib.parse import unquote, urlencode, urlsplit

PROJECT_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = "config/demo.json"
KEY_PATTERN = r"[a-z][a-z0-9_]{0,39}"
MAX_VALUES_PER_FILTER = 500  # keeps the number of query parameters well below SQL Server's 2100

# The questions from the Excel version, each a set of row fields (see docs/analysis).
VIEWS = [
    {"key": "gebeurtenissen", "label": "Welke gebeurtenissen komen voor", "rows": ["type", "gebeurtenis"]},
    {"key": "details", "label": "Welke gebeurtenisdetails komen voor", "rows": ["type", "detail"]},
    {"key": "uitkomsten", "label": "Welke gebeurtenisuitkomsten komen voor", "rows": ["type", "detail", "uitkomst"]},
    {"key": "combinaties", "label": "Welke gebeurtenis- en detailcombinaties komen voor",
     "rows": ["type", "gebeurtenis", "detail"]},
    {"key": "jaren", "label": "Welke details komen voor in welk incidentiejaar", "rows": ["type", "detail", "jaar"]},
]
# Clicking a value of these fields filters on it and opens the next view.
DRILL = {"gebeurtenis": "details", "detail": "uitkomsten"}
REQUIRED_FIELDS = ("type", "gebeurtenis", "detail", "uitkomst", "jaar")
COUNT_LABEL = "Aantal episodes"
PCT_LABEL = "% van totaal"


class UserError(Exception):
    """An error with a message that is meant for the user."""


def main() -> int:
    try:
        if len(sys.argv) != 4 or sys.argv[1:3] != ["query", "--"]:
            raise UserError("Usage: browser.py query -- <get-variables-json>")
        config = load_config()
        result = run_query(config, parse_variables(sys.argv[3]))
        print(json.dumps({"ok": True, **result}))
    except UserError as e:
        print(json.dumps({"ok": False, "error": str(e)}))
    except Exception as e:  # show unexpected errors in the UI instead of a blank failure
        print(json.dumps({"ok": False, "error": describe_error(e)}))
    return 0


def describe_error(e: Exception) -> str:
    if type(e).__module__ == "pyodbc":
        return f"SQL Server error: {e.args[-1]}"
    if isinstance(e, sqlite3.Error):
        return f"SQLite error: {e}"
    return f"{type(e).__name__}: {e}"


# --- Configuration ------------------------------------------------------------------------

def load_config() -> dict:
    name = os.environ.get("BROWSER_CONFIG") or read_dotenv().get("BROWSER_CONFIG") or DEFAULT_CONFIG
    path = PROJECT_ROOT / name
    try:
        config = json.loads(path.read_text(encoding="utf-8"))
    except FileNotFoundError as e:
        raise UserError(f"Configuration file {name} not found (BROWSER_CONFIG in .env).") from e
    except json.JSONDecodeError as e:
        raise UserError(f"Configuration file {name} is not valid JSON: {e}") from e
    config["_name"] = name
    check_config(config)
    return config


def check_config(config: dict) -> None:
    name = config["_name"]
    source = config.get("source", {})
    if source.get("type") not in ("sqlite", "sqlserver"):
        raise UserError(f"{name}: source.type must be \"sqlite\" or \"sqlserver\".")
    relation = config.get("relation", {})
    if not (isinstance(relation.get("table"), str) or isinstance(relation.get("query"), str)):
        raise UserError(f"{name}: relation needs a \"table\" or a \"query\".")
    if not isinstance(config.get("episode_column"), str):
        raise UserError(f"{name}: episode_column is missing.")
    fields = config.get("fields", {})
    for key, field in fields.items():
        if not re.fullmatch(KEY_PATTERN, key):
            raise UserError(f"{name}: field name {key!r} must be lowercase letters, digits and _.")
        if not isinstance(field.get("column"), str):
            raise UserError(f"{name}: field {key!r} has no column.")
        field.setdefault("label", key)
    missing = [key for key in REQUIRED_FIELDS if key not in fields]
    if missing:
        raise UserError(f"{name}: fields {', '.join(missing)} are required.")
    filters = config.setdefault("filters", [])
    for key in filters + config.get("required_filters", []) + list(config.get("defaults", {})):
        if key not in fields:
            raise UserError(f"{name}: {key!r} is not one of the fields.")
    # Drill-down links filter on these fields, so they must be filters.
    filters.extend(key for key in DRILL if key not in filters)


def read_dotenv() -> dict:
    env_file = PROJECT_ROOT / ".env"
    if not env_file.exists():
        return {}
    pairs = (line.split("=", 1) for line in env_file.read_text().splitlines()
             if "=" in line and not line.lstrip().startswith("#"))
    return {k.strip(): v.strip().strip('"') for k, v in pairs}


# --- Request ------------------------------------------------------------------------------

def parse_variables(variables_json: str) -> dict:
    """GET variables as delivered by sqlpage.variables('get'); multi-selects (name[]) are arrays."""
    try:
        variables = json.loads(variables_json or "{}")
    except json.JSONDecodeError as e:
        raise UserError("Invalid request variables.") from e
    return variables if isinstance(variables, dict) else {}


def read_selection(config: dict, variables: dict) -> tuple[str, dict]:
    views = {v["key"] for v in VIEWS}
    view = variables.get("view")
    first_visit = view is None
    if view not in views:
        view = config.get("default_view", VIEWS[0]["key"])
        if view not in views:
            view = VIEWS[0]["key"]
    selection = {}
    for key in config["filters"]:
        values = variables.get(key)
        if first_visit and values is None:
            values = config.get("defaults", {}).get(key)
        if isinstance(values, str):
            values = [values]
        if not isinstance(values, list):
            continue
        values = list(dict.fromkeys(str(v) for v in values if isinstance(v, (str, int, float))))
        if values:
            selection[key] = values[:MAX_VALUES_PER_FILTER]
    return view, selection


# --- Queries ------------------------------------------------------------------------------

def quote_identifier(name: str) -> str:
    return '"' + name.replace('"', '""') + '"'


def relation_sql(config: dict) -> str:
    relation = config["relation"]
    if "table" in relation:
        return ".".join(quote_identifier(part) for part in relation["table"].split("."))
    return "(" + relation["query"] + ")"


def where_sql(config: dict, selection: dict, exclude: str | None = None) -> tuple[str, list]:
    clauses, params = [], []
    for key, values in selection.items():
        if key == exclude:
            continue
        column = quote_identifier(config["fields"][key]["column"])
        clauses.append(f"{column} IN ({', '.join('?' * len(values))})")
        params.extend(values)
    return (" WHERE " + " AND ".join(clauses) if clauses else ""), params


def run_query(config: dict, variables: dict) -> dict:
    view_key, selection = read_selection(config, variables)
    view = next(v for v in VIEWS if v["key"] == view_key)
    fields = config["fields"]
    source = f"{relation_sql(config)} AS src"
    episode = quote_identifier(config["episode_column"])
    max_rows = int(config.get("max_rows", 1000))
    max_options = int(config.get("max_options", 500))

    with connect(config) as db:
        filters = []
        for key in config["filters"]:
            where, params = where_sql(config, selection, exclude=key) if config.get("cascade_options", True) else ("", [])
            column = quote_identifier(fields[key]["column"])
            cursor = db.execute(f"SELECT DISTINCT {column} FROM {source}{where} ORDER BY {column}", params)
            values = [to_text(row[0]) for row in cursor.fetchmany(max_options + 1) if row[0] is not None]
            truncated = len(values) > max_options
            values = values[:max_options]
            selected = selection.get(key, [])
            values += [v for v in selected if v not in values]  # keep selected values visible, so they can be removed
            filters.append({
                "name": key + "[]", "label": fields[key]["label"], "truncated": truncated,
                "options": [{"label": v, "value": v, "selected": v in selected} for v in values],
            })

        missing = [fields[key]["label"] for key in config.get("required_filters", []) if key not in selection]
        rows, total, truncated = [], None, False
        if not missing:
            where, params = where_sql(config, selection)
            total = db.execute(f"SELECT COUNT(DISTINCT {episode}) FROM {source}{where}", params).fetchone()[0]
            columns = ", ".join(quote_identifier(fields[key]["column"]) for key in view["rows"])
            cursor = db.execute(
                f"SELECT {columns}, COUNT(DISTINCT {episode}) FROM {source}{where} "
                f"GROUP BY {columns} ORDER BY {columns}", params)
            rows = cursor.fetchmany(max_rows + 1)
            truncated = len(rows) > max_rows
            rows = rows[:max_rows]

    return {
        "title": config.get("title", "Gebeurtenis en detail browser"),
        "source": config.get("source", {}).get("description") or describe_source(config),
        "view": view_key,
        "views": [{"label": v["label"], "value": v["key"], "selected": v["key"] == view_key} for v in VIEWS],
        "filters": filters,
        "missing": missing,
        "total": total,
        "row_count": len(rows),
        "truncated": truncated,
        "max_rows": max_rows,
        "csv_url": "?" + query_string(view_key, selection, format="csv"),
        "table": table_components(config, view, selection, rows, total),
        "csv": csv_components(config, view, rows, total),
    }


def to_text(value) -> str:
    return value if isinstance(value, str) else str(value)


def query_string(view: str, selection: dict, **extra) -> str:
    pairs = [("view", view)] + [(key + "[]", v) for key, values in selection.items() for v in values]
    return urlencode(pairs + list(extra.items()))


def percentage(count: int, total: int | None) -> float | None:
    return round(100 * count / total, 2) if total else None


def escape_markdown(text: str) -> str:
    return re.sub(r"([\\`*_\[\]()<>#!|])", r"\\\1", text)


def table_components(config: dict, view: dict, selection: dict, rows: list, total) -> list:
    """The table as a list of SQLPage components, rendered by the dynamic component."""
    fields = config["fields"]
    labels = [fields[key]["label"] for key in view["rows"]]
    linked = [fields[key]["label"] for key in view["rows"] if key in DRILL]
    components = [{
        "component": "table", "sort": True, "search": True, "markdown": linked,
        "align_right": [COUNT_LABEL, PCT_LABEL], "empty_description": "Geen gegevens voor deze selectie.",
    }]
    for row in rows:
        values = row[:-1]
        item = {}
        for i, key in enumerate(view["rows"]):
            text = "-" if values[i] is None else to_text(values[i])
            if key in DRILL and values[i] is not None:
                # Filter on this value and on the drill fields left of it, e.g. event and detail.
                drilled = dict(selection)
                for left_key, left_value in zip(view["rows"][:i + 1], values[:i + 1]):
                    if left_key in DRILL and left_value is not None:
                        drilled[left_key] = [to_text(left_value)]
                text = f"[{escape_markdown(text)}](?{query_string(DRILL[key], drilled)})"
            elif key in DRILL:
                text = "\\-"
            item[labels[i]] = text
        item[COUNT_LABEL] = row[-1]
        item[PCT_LABEL] = percentage(row[-1], total)
        components.append(item)
    if total is not None:
        footer = {label: "" for label in labels}
        footer[labels[0]] = "Totaal (unieke episodes)"
        components.append({**footer, COUNT_LABEL: total, PCT_LABEL: 100.0 if total else None, "_sqlpage_footer": True})
    return components


def csv_components(config: dict, view: dict, rows: list, total) -> list:
    """CSV with ';' and a decimal comma by default, as Excel with Dutch settings expects."""
    fields = config["fields"]
    decimal_comma = config.get("csv_decimal_comma", True)
    components = [{"component": "csv", "filename": f"gebeurtenis_detail_{view['key']}.csv",
                   "separator": config.get("csv_separator", ";")}]
    for row in rows:
        item = {fields[key]["label"]: "" if value is None else to_text(value) for key, value in zip(view["rows"], row)}
        pct = percentage(row[-1], total)
        if pct is not None and decimal_comma:
            pct = str(pct).replace(".", ",")
        components.append({**item, COUNT_LABEL: row[-1], PCT_LABEL: pct})
    return components


# --- Sources ------------------------------------------------------------------------------

def describe_source(config: dict) -> str:
    source = config["source"]
    if source["type"] == "sqlite":
        return f"SQLite: {source.get('path', 'sqlpage/sqlpage.db')}"
    return f"SQL Server: {source.get('database') or '(database from the connection string)'}"


def connect(config: dict):
    source = config["source"]
    if source["type"] == "sqlite":
        path = PROJECT_ROOT / source.get("path", "sqlpage/sqlpage.db")
        if not path.exists():
            raise UserError(f"SQLite database {path} not found. Start SQLPage once to create it.")
        return closing_connection(sqlite3.connect(f"{path.as_uri()}?mode=ro", uri=True))
    return closing_connection(connect_sqlserver(source))


class closing_connection:
    """Closes the connection on exit; sqlite3 and pyodbc connections only commit or roll back."""

    def __init__(self, connection):
        self.connection = connection

    def __enter__(self):
        return self.connection

    def __exit__(self, *exc):
        self.connection.close()


def connect_sqlserver(source: dict, readonly: bool = True):
    """Connects with the URL or ODBC connection string in the environment variable source.connection_env.

    mssql://user:password@host:port uses SQL Server authentication; an ODBC connection string
    (Driver=...;Server=...;Trusted_Connection=yes) allows Windows authentication.
    """
    try:
        import pyodbc
    except ImportError as e:
        raise UserError("Python package pyodbc is not installed. Start the app with start.ps1, "
                        "or run: pip install -r browser/requirements.txt") from e

    env_name = source.get("connection_env", "SQLSERVER_URL")
    value = os.environ.get(env_name) or read_dotenv().get(env_name)
    if not value:
        raise UserError(f"{env_name} is not set. Add it to .env (see .env.example).")
    database = source.get("database")

    if value.startswith("mssql://"):
        parts = urlsplit(value)
        if not parts.hostname:
            raise UserError(f"{env_name} must look like mssql://user:password@host:port")
        drivers = [d for d in pyodbc.drivers() if re.fullmatch(r"ODBC Driver \d+ for SQL Server", d)]
        if not drivers:
            raise UserError("No Microsoft ODBC Driver for SQL Server found. Install ODBC Driver 18 for SQL Server.")
        driver = max(drivers, key=lambda d: int(re.search(r"\d+", d).group()))
        connection_string = (
            f"DRIVER={odbc_value(driver)};SERVER={parts.hostname},{parts.port or 1433};"
            f"UID={odbc_value(unquote(parts.username or ''))};PWD={odbc_value(unquote(parts.password or ''))};"
            f"TrustServerCertificate={'yes' if source.get('trust_server_certificate', True) else 'no'}")
    else:
        connection_string = value.rstrip(";")
    if database:
        connection_string += f";DATABASE={odbc_value(database)}"

    try:
        connection = pyodbc.connect(connection_string, autocommit=True, timeout=10, readonly=readonly)
    except pyodbc.Error as e:
        raise UserError(f"Cannot connect to SQL Server with {env_name}"
                        f"{f' (database {database})' if database else ''}: {e.args[-1].split(';')[0]}") from e
    connection.timeout = int(source.get("query_timeout", 60))  # seconds per query
    return connection


def odbc_value(value: str) -> str:
    return "{" + value.replace("}", "}}") + "}"


if __name__ == "__main__":
    sys.exit(main())
