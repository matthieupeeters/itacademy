"""Shared helpers for the test suite: the exporter module, throwaway explorer databases,
a private SQLPage instance, and checks for optional parts (SQL Server, sqlpage.exe)."""

import atexit
import functools
import http.client
import importlib.util
import os
import shutil
import socket
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MIGRATIONS = sorted((ROOT / "sqlpage" / "migrations").glob("*.sql"))
SQLPAGE_EXE = ROOT / "sqlpage.exe"
VENV_SCRIPTS = ROOT / ".venv" / "Scripts"
SALES_DB = "SalesDW"

_spec = importlib.util.spec_from_file_location("export", ROOT / "exporter" / "export.py")
export = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(export)


def create_explorer_db(path: Path) -> Path:
    """Creates an explorer database the way SQLPage does on first start: all migrations, in order.
    They are applied once per test run; later calls copy that database."""
    shutil.copyfile(_migrated_db(), path)
    return path


@functools.cache
def _migrated_db() -> Path:
    path = Path(tempfile.mkdtemp(prefix="explorer-db-")) / "explorer.db"
    atexit.register(shutil.rmtree, path.parent, ignore_errors=True)
    db = sqlite3.connect(path)
    try:
        for migration in MIGRATIONS:
            db.executescript(migration.read_text(encoding="utf-8"))
        db.commit()
    finally:
        db.close()
    return path


def create_export_file(path: Path, tables: list[dict], rows: dict[str, list[tuple]]) -> Path:
    """Writes an export file like export_tables() does, from table descriptions as read_tables() returns them."""
    db = sqlite3.connect(path)
    try:
        for table in tables:
            db.execute(export.create_table_sql(table, tables))
            for row in rows.get(table["target"], []):
                db.execute(f"INSERT INTO {export.q(table['target'])} VALUES ({', '.join('?' * len(row))})", row)
        db.commit()
    finally:
        db.close()
    return path


def column(name: str, type_: str = "INT", nullable: bool = False) -> dict:
    return {"name": name, "type": type_, "source_type": type_.lower(), "nullable": nullable}


def table(object_id: int, schema: str, name: str, columns: list[dict], primary_key=(), unique_keys=(),
          foreign_keys=()) -> dict:
    """A table description in the shape read_tables() returns."""
    return {
        "object_id": object_id, "schema": schema, "name": name, "source": f"{schema}.{name}",
        "target": name if schema == "dbo" else f"{schema}_{name}",
        "columns": columns, "primary_key": list(primary_key), "unique_keys": [list(k) for k in unique_keys],
        "foreign_keys": [{"referenced_object_id": ref, "columns": list(cols), "referenced_columns": list(ref_cols)}
                         for ref, cols, ref_cols in foreign_keys],
    }


def star_schema_tables() -> tuple[list[dict], dict[str, list[tuple]]]:
    """A small star schema as it would come out of SQL Server: fact.Sales with keys to dim.Date
    and dim.Product, and a snowflaked dim.Category. Returns the tables and their rows."""
    tables = [
        table(1, "dim", "Category", [column("CategoryKey"), column("Name", "NVARCHAR(50)")],
              primary_key=["CategoryKey"]),
        table(2, "dim", "Product", [column("ProductKey"), column("Name", "NVARCHAR(50)"), column("CategoryKey")],
              primary_key=["ProductKey"], foreign_keys=[(1, ["CategoryKey"], ["CategoryKey"])]),
        table(3, "dim", "Date", [column("DateKey"), column("Year"), column("Month")], primary_key=["DateKey"]),
        table(4, "fact", "Sales", [column("SalesID"), column("DateKey"), column("ProductKey"),
                                   column("Quantity"), column("Amount", "DECIMAL(10,2)")],
              primary_key=["SalesID"],
              foreign_keys=[(3, ["DateKey"], ["DateKey"]), (2, ["ProductKey"], ["ProductKey"])]),
    ]
    rows = {
        "dim_Category": [(1, "Bikes"), (2, "Helmets")],
        "dim_Product": [(10, "Racer", 1), (11, "City", 1), (12, "Lid", 2)],
        "dim_Date": [(20240101, 2024, 1), (20240201, 2024, 2), (20250101, 2025, 1)],
        "fact_Sales": [(1, 20240101, 10, 2, 1000.0), (2, 20240201, 11, 1, 450.5),
                       (3, 20250101, 12, 3, 90.0), (4, 20250101, 10, 1, 500.0)],
    }
    return tables, rows


def run_exporter(*args: str, env: dict | None = None) -> dict:
    """Runs exporter/export.py as the pages do and returns its JSON. Checks the exit code and that
    exactly one JSON object is printed."""
    import json
    python = VENV_SCRIPTS / "python.exe"
    completed = subprocess.run(
        [str(python if python.exists() else sys.executable), str(ROOT / "exporter" / "export.py"), *args],
        capture_output=True, text=True, timeout=300, env={**os.environ, **(env or {})})
    if completed.returncode != 0:
        raise AssertionError(f"exporter exited with {completed.returncode}: {completed.stderr}")
    return json.loads(completed.stdout)


# --- Optional parts ---------------------------------------------------------------------------

@functools.cache
def sqlserver_url() -> str | None:
    return os.environ.get("SQLSERVER_URL") or export.read_dotenv().get("SQLSERVER_URL")


@functools.cache
def sqlserver_skip_reason() -> str | None:
    """Why the SQL Server tests can't run, or None when they can."""
    if os.environ.get("SKIP_SQLSERVER"):
        return "SKIP_SQLSERVER is set"
    if not sqlserver_url():
        return "SQLSERVER_URL is not set"
    try:
        import pyodbc  # noqa: F401
    except ImportError:
        return "pyodbc is not installed (run the tests with .venv\\Scripts\\python.exe)"
    result = run_exporter("tables", "--", SALES_DB)
    if not result["ok"]:
        return f"SQL Server database {SALES_DB} is not available: {result['error']}"
    return None


def requires_sqlserver(test):
    reason = sqlserver_skip_reason()
    return unittest.skip(reason)(test) if reason else test


def sales_table_ids() -> dict[str, str]:
    """object_id per "schema.name" of the SalesDW tables."""
    return {f"{t['schema']}.{t['name']}": t["object_id"] for t in run_exporter("tables", "--", SALES_DB)["tables"]}


# --- A private SQLPage instance -----------------------------------------------------------------

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Response:
    def __init__(self, status: int, headers, body: bytes):
        self.status, self.headers, self.body = status, headers, body

    @property
    def text(self) -> str:
        return self.body.decode("utf-8")


class SQLPageServer:
    """SQLPage running on a free port in a temporary copy of the project, with its own explorer
    database and exports/ folder, so tests never touch the developer's data or running instances."""

    COPY = ["index.sql", "shell.sql", "export", "exporter", "sqlpage/sqlpage.json",
            "sqlpage/migrations", "sqlpage/explorer.sql.tpl"]

    def __init__(self):
        self.dir = Path(tempfile.mkdtemp(prefix="sqlpage-test-"))
        for item in self.COPY:
            source, target = ROOT / item, self.dir / item
            target.parent.mkdir(parents=True, exist_ok=True)
            if source.is_dir():
                shutil.copytree(source, target, ignore=shutil.ignore_patterns("__pycache__"))
            else:
                shutil.copy2(source, target)
        (self.dir / "exports").mkdir()
        self.db_path = self.dir / "sqlpage" / "sqlpage.db"
        self.exports = self.dir / "exports"
        with socket.socket() as s:
            s.bind(("127.0.0.1", 0))
            self.port = s.getsockname()[1]
        self.base_url = f"http://127.0.0.1:{self.port}"
        self.process = None
        self.log = self.dir / "sqlpage.log"

    def start(self):
        env = {**os.environ, "LISTEN_ON": f"127.0.0.1:{self.port}",
               # sqlpage.exec('python', ...) must find the virtual environment with pyodbc
               "PATH": f"{VENV_SCRIPTS}{os.pathsep}{os.environ.get('PATH', '')}"}
        env.pop("DATABASE_URL", None)
        if sqlserver_url():
            env["SQLSERVER_URL"] = sqlserver_url()
        with open(self.log, "wb") as log:
            self.process = subprocess.Popen([str(SQLPAGE_EXE)], cwd=self.dir, env=env,
                                            stdout=log, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + 60
        while time.monotonic() < deadline:
            if self.process.poll() is not None:
                raise RuntimeError(f"SQLPage exited during startup:\n{self.log.read_text(errors='replace')}")
            try:
                with socket.create_connection(("127.0.0.1", self.port), timeout=1):
                    return self
            except OSError:
                time.sleep(0.2)
        self.stop()
        raise RuntimeError(f"SQLPage did not start within 60 s:\n{self.log.read_text(errors='replace')}")

    def stop(self):
        if self.process and self.process.poll() is None:
            self.process.terminate()
            self.process.wait(timeout=10)
        shutil.rmtree(self.dir, ignore_errors=True)

    def request(self, path: str, params=None, data=None, headers=None, follow=True) -> Response:
        """GET (or POST when data is given). params and data are dicts or lists of pairs."""
        url = self.base_url + path
        if params:
            url += "?" + urllib.parse.urlencode(params)
        body = urllib.parse.urlencode(data).encode() if data is not None else None
        req = urllib.request.Request(url, data=body, headers=headers or {})
        opener = urllib.request.build_opener() if follow else urllib.request.build_opener(NoRedirect)
        try:
            with opener.open(req, timeout=300) as response:
                return Response(response.status, response.headers, response.read())
        except urllib.error.HTTPError as e:
            with e:
                return Response(e.code, e.headers, e.read())
        except http.client.RemoteDisconnected as e:
            raise AssertionError(f"SQLPage closed the connection for {url}") from e

    def query(self, sql: str, params=()) -> list[tuple]:
        db = sqlite3.connect(self.db_path, timeout=30)
        try:
            return db.execute(sql, params).fetchall()
        finally:
            db.close()


def sqlpage_skip_reason() -> str | None:
    if os.environ.get("SKIP_SQLPAGE"):
        return "SKIP_SQLPAGE is set"
    if not SQLPAGE_EXE.exists():
        return "sqlpage.exe not found; run start.ps1 once to download it"
    return None
