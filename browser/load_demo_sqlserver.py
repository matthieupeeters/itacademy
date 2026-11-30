"""Copies the fictitious demo data from sqlpage/sqlpage.db to SQL Server, for config/sqlserver-demo.json.

    python browser/load_demo_sqlserver.py [--database GebeurtenisDemo]

Uses SQLSERVER_URL from .env. Creates the database when it doesn't exist and replaces the
demo tables in it. Start SQLPage once first, so that sqlpage/sqlpage.db holds the demo data.
"""

import argparse
import re
import sqlite3
import sys

import browser

TABLES = ["tumorsoort", "episode", "gebeurtenis", "detail", "gebeurtenis_detail", "uitkomst",
          "feit_gebeurtenis_detail"]
TYPES = {"INTEGER": "int", "TEXT": "nvarchar(200)"}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--database", default="GebeurtenisDemo")
    args = parser.parse_args()
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]{0,63}", args.database):
        sys.exit("Database name: letters, digits and _ only.")
    sqlite_path = browser.PROJECT_ROOT / "sqlpage" / "sqlpage.db"
    if not sqlite_path.exists():
        sys.exit(f"{sqlite_path} not found. Start SQLPage once to create it.")

    try:
        master = browser.connect_sqlserver({"database": "master"}, readonly=False)
        master.execute(f"IF DB_ID('{args.database}') IS NULL CREATE DATABASE [{args.database}]")
        master.close()
        target = browser.connect_sqlserver({"database": args.database}, readonly=False)
    except browser.UserError as e:
        sys.exit(str(e))

    source = sqlite3.connect(f"{sqlite_path.as_uri()}?mode=ro", uri=True)
    for table in reversed(TABLES):
        target.execute(f"DROP TABLE IF EXISTS dbo.[{table}]")
    for table in TABLES:
        columns = source.execute(f"SELECT name, type, \"notnull\" FROM pragma_table_info('{table}')").fetchall()
        definitions = ", ".join(f"[{name}] {TYPES[type]}{' NOT NULL' if notnull else ''}"
                                for name, type, notnull in columns)
        target.execute(f"CREATE TABLE dbo.[{table}] ({definitions})")
        rows = source.execute(f"SELECT * FROM [{table}]").fetchall()
        # One transaction per table: with autocommit, SQL Server flushes its log after every row.
        target.autocommit = False
        cursor = target.cursor()
        cursor.fast_executemany = True
        cursor.executemany(f"INSERT INTO dbo.[{table}] VALUES ({', '.join('?' * len(columns))})", rows)
        target.commit()
        target.autocommit = True
        print(f"{table}: {len(rows)} rows")
    target.execute("CREATE INDEX ix_feit_episode ON dbo.feit_gebeurtenis_detail (episode_id)")
    target.close()
    print(f"Loaded into database {args.database}. Set BROWSER_CONFIG=config/sqlserver-demo.json in .env to use it.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
