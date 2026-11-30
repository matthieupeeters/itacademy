"""Export from SQL Server, end to end (spec 001 and 003), against the SalesDW sample database
(sqlserver/README.md). Skipped when it can't be reached, or when SKIP_SQLSERVER is set."""

import html
import json
import re
import sqlite3
import tempfile
import unittest
from pathlib import Path

import support
from support import SALES_DB, SQLPageServer, create_explorer_db, requires_sqlserver, run_exporter, sales_table_ids


@requires_sqlserver
class ExporterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.ids = sales_table_ids()
        cls.tables = {f"{t['schema']}.{t['name']}": t for t in run_exporter("tables", "--", SALES_DB)["tables"]}

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def export(self, names, *options):
        ids = json.dumps([self.ids[n] for n in names])
        return run_exporter("export", f"--out-dir={self.dir}", *options, "--", SALES_DB, ids)

    def test_databases(self):
        result = run_exporter("databases")
        self.assertTrue(result["ok"], result)
        self.assertIn(SALES_DB, [d["name"] for d in result["databases"]])
        self.assertTrue(result["server"] and result["login"] and result["version"])

    def test_tables(self):
        result = run_exporter("tables", "--", SALES_DB)
        self.assertEqual(result["default_label"], SALES_DB)
        self.assertIn("fact.Sales", self.tables)
        self.assertGreater(self.tables["fact.Sales"]["rows"], 0)

    def test_export_everything(self):
        result = self.export(list(self.ids))
        self.assertTrue(result["ok"], result)
        file = self.dir / result["file"]
        self.assertRegex(result["file"], rf"^{SALES_DB}_\d{{8}}_\d{{6}}\.sqlite$")
        self.assertEqual(result["bytes"], file.stat().st_size)
        self.assertEqual(list(self.dir.glob("*.partial")), [])
        self.assertEqual({t["source"]: t["rows"] for t in result["tables"]},
                         {name: t["rows"] for name, t in self.tables.items()})

        db = sqlite3.connect(file)
        try:
            self.assertEqual(db.execute("PRAGMA integrity_check").fetchone(), ("ok",))
            self.assertEqual(db.execute("PRAGMA foreign_key_check").fetchall(), [])
            names = {r[0] for r in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
            self.assertEqual(names, {t["target"] for t in result["tables"]})
            self.assertIn("fact_Sales", names)  # schema prefix, except for dbo
            for target, rows in [(t["target"], t["rows"]) for t in result["tables"]]:
                self.assertEqual(db.execute(f'SELECT COUNT(*) FROM "{target}"').fetchone()[0], rows, target)
            references = {r[2] for r in db.execute("SELECT * FROM pragma_foreign_key_list('fact_Sales')")}
            self.assertIn("dim_Date", references)
            # Dates as ISO 8601 text, decimals as numbers
            types = {r[1]: r[2] for r in db.execute("PRAGMA table_info('dim_Date')")}
            date_column = next(name for name, type_ in types.items() if type_ == "DATE")
            value = db.execute(f'SELECT "{date_column}" FROM dim_Date LIMIT 1').fetchone()[0]
            self.assertRegex(value, r"^\d{4}-\d{2}-\d{2}$")
            decimals = [r[1] for r in db.execute("PRAGMA table_info('fact_Sales')") if r[2].startswith("DECIMAL")]
            self.assertTrue(decimals)
            self.assertEqual(db.execute(f'SELECT typeof("{decimals[0]}") FROM fact_Sales LIMIT 1').fetchone()[0], "real")
        finally:
            db.close()

    def test_foreign_keys_to_tables_not_exported_are_left_out(self):
        result = self.export(["fact.Sales", "dim.Date"])
        self.assertTrue(result["ok"], result)
        db = sqlite3.connect(self.dir / result["file"])
        try:
            references = {r[2] for r in db.execute("SELECT * FROM pragma_foreign_key_list('fact_Sales')")}
        finally:
            db.close()
        self.assertEqual(references, {"dim_Date"})

    def test_unique_file_names(self):
        first, second = self.export(["dim.Region"]), self.export(["dim.Region"])
        self.assertNotEqual(first["file"], second["file"])
        self.assertEqual(len(list(self.dir.glob("*.sqlite"))), 2)

    def test_dropped_table(self):
        result = run_exporter("export", f"--out-dir={self.dir}", "--", SALES_DB, "[1]")
        self.assertFalse(result["ok"])
        self.assertIn("Tables not found", result["error"])
        self.assertEqual(list(self.dir.iterdir()), [])  # no file left behind

    def test_unknown_database(self):
        result = run_exporter("tables", "--", "NoSuchDatabase_" + "x" * 8)
        self.assertFalse(result["ok"])
        self.assertIn("Cannot open database", result["error"])

    def test_export_and_load(self):
        explorer = create_explorer_db(self.dir / "explorer.db")
        result = self.export(list(self.ids), "--label=Sdw", "--explore", f"--explorer-db={explorer}")
        self.assertTrue(result["ok"], result)
        self.assertNotIn("model_error", result)
        self.assertEqual(result["model"]["label"], "Sdw")
        self.assertIn("Sdw.fact_Sales", result["model"]["tables"])
        db = sqlite3.connect(explorer)
        try:
            facts = {r[0] for r in db.execute("SELECT fact_table FROM meta_fact_table")}
            self.assertIn("Sdw.fact_Sales", facts)
            roles = [r[0] for r in db.execute(
                "SELECT role FROM meta_dimension WHERE fact_table = 'Sdw.fact_Sales' ORDER BY dim_ord")]
            self.assertIn("Date", roles)  # DateKey -> Date
            self.assertEqual(db.execute("SELECT source_database, table_count FROM export_model").fetchone(),
                             (SALES_DB, len(self.ids)))
        finally:
            db.close()

    def test_failed_load_keeps_the_export(self):
        explorer = create_explorer_db(self.dir / "explorer.db")
        # The checks before the export pass; make loading itself fail on a clashing table name.
        db = sqlite3.connect(explorer)
        db.execute('CREATE VIEW "M.dim_Region" AS SELECT 1')
        db.close()
        result = self.export(["dim.Region"], "--label=M", "--explore", f"--explorer-db={explorer}")
        self.assertTrue(result["ok"], result)
        self.assertIn("model_error", result)
        self.assertTrue((self.dir / result["file"]).exists())


@requires_sqlserver
class ExportPagesTest(unittest.TestCase):
    """The export pages in a private SQLPage instance, talking to SQL Server."""

    @classmethod
    def setUpClass(cls):
        if reason := support.sqlpage_skip_reason():
            raise unittest.SkipTest(reason)
        cls.server = SQLPageServer().start()
        cls.ids = sales_table_ids()

    @classmethod
    def tearDownClass(cls):
        cls.server.stop()

    def test_index(self):
        text = html.unescape(self.server.request("/export/").text)
        self.assertIn("Connected to SQL Server", text)
        self.assertIn(f"database.sql?db={SALES_DB}", text)

    def test_database(self):
        response = self.server.request("/export/database.sql", {"db": SALES_DB, "all": "1"})
        text = html.unescape(response.text)
        self.assertIn("Export to SQLite", text)
        self.assertIn("fact.Sales", text)
        self.assertIn(f'value="{self.ids["fact.Sales"]}"', text)
        self.assertIn(f'value="{SALES_DB}"', text)  # default model name

    def test_unknown_database(self):
        text = self.server.request("/export/database.sql", {"db": "-h"}).text
        self.assertIn("Cannot list the tables", text)

    def test_export_and_explore(self):
        data = [("db", SALES_DB), ("label", "Web"), ("explore", "on")] + [("tables[]", i) for i in self.ids.values()]
        response = self.server.request("/export/run.sql", data=data)
        text = html.unescape(response.text)
        self.assertIn("Export finished", text, text[-2000:])
        self.assertIn("Loaded into the explorer", text)
        self.assertIn("/?fact=Web.fact_Sales", text)

        file = re.search(r'href="/exports/([^"]+\.sqlite)"', text).group(1)
        self.assertTrue((self.server.exports / file).exists())
        download = self.server.request(f"/exports/{file}")
        self.assertEqual(download.status, 200)
        self.assertTrue(download.body.startswith(b"SQLite format 3\0"))

        explorer = self.server.request("/", {"fact": "Web.fact_Sales"})
        self.assertEqual(explorer.status, 200)
        self.assertIn("Web.dim_Date", html.unescape(explorer.text))

        self.assertIn("Web", [r[0] for r in self.server.query("SELECT label FROM export_model")])
        self.server.request("/export/unload.sql", data={"label": "Web"})
        self.assertEqual(self.server.query("SELECT label FROM export_model"), [])


if __name__ == "__main__":
    unittest.main()
