"""Loading exports into the explorer as models, and removing them (spec 003), on a throwaway
explorer database. No SQL Server needed: export files are written with create_table_sql()."""

import sqlite3
import tempfile
import unittest
from pathlib import Path

from support import create_explorer_db, create_export_file, export, run_exporter, star_schema_tables


class ModelTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.db_path = create_explorer_db(self.dir / "explorer.db")
        self.tables, self.rows = star_schema_tables()
        self.export_file = create_export_file(self.dir / "SalesDW_20240101_000000.sqlite", self.tables, self.rows)

    def tearDown(self):
        self.tmp.cleanup()

    def query(self, sql, *params):
        db = sqlite3.connect(self.db_path)
        try:
            rows = db.execute(sql, params).fetchall()
            db.commit()
            return rows
        finally:
            db.close()

    def table_names(self, prefix):
        return [r[0] for r in self.query("SELECT name FROM sqlite_master WHERE type = 'table' AND name LIKE ? "
                                         "ORDER BY name", prefix + "%")]

    def load(self, label="SalesDW", export_file=None):
        return export.load_into_explorer(self.db_path, label, "SalesDW", export_file or self.export_file)

    def test_load(self):
        result = self.load()
        self.assertEqual(result, {"label": "SalesDW", "replaced": False, "tables": [
            "SalesDW.dim_Category", "SalesDW.dim_Date", "SalesDW.dim_Product", "SalesDW.fact_Sales"]})
        self.assertEqual(self.table_names("SalesDW."), result["tables"])
        self.assertEqual(self.query('SELECT COUNT(*), SUM(Amount) FROM "SalesDW.fact_Sales"'), [(4, 2040.5)])
        label, database, export_file, table_count, row_count = self.query(
            "SELECT label, source_database, export_file, table_count, row_count FROM export_model")[0]
        self.assertEqual((label, database, export_file, table_count, row_count),
                         ("SalesDW", "SalesDW", self.export_file.name, 4, 12))

    def test_loaded_model_is_discovered(self):
        self.load()
        facts = [r[0] for r in self.query("SELECT fact_table FROM meta_fact_table ORDER BY 1")]
        self.assertEqual(facts, ["SalesDW.fact_Sales", "fact_sales"])
        self.assertEqual(
            self.query("SELECT role, dim_table FROM meta_dimension WHERE fact_table = 'SalesDW.fact_Sales' ORDER BY dim_ord"),
            [("Date", "SalesDW.dim_Date"), ("Product", "SalesDW.dim_Product")])
        self.assertIn(("sum:Amount",), self.query("SELECT measure_key FROM meta_measure WHERE fact_table = 'SalesDW.fact_Sales'"))

    def test_foreign_keys_point_into_the_model(self):
        self.load()
        targets = {r[0] for r in self.query("""SELECT "table" FROM pragma_foreign_key_list('SalesDW.fact_Sales')""")}
        self.assertEqual(targets, {"SalesDW.dim_Date", "SalesDW.dim_Product"})
        self.assertEqual(self.query("""PRAGMA foreign_key_check"""), [])

    def test_reload_replaces_the_model(self):
        self.load()
        self.query("INSERT INTO sqlpage_files (path, contents) VALUES (?, 'x')",
                   f"dynamic/{'SalesDW.fact_Sales'.encode().hex().upper()}.sql")
        smaller = [t for t in self.tables if t["name"] in ("Date",)]
        other_file = create_export_file(self.dir / "other.sqlite", smaller, self.rows)
        result = self.load(label="salesdw", export_file=other_file)  # labels are case-insensitive
        self.assertTrue(result["replaced"])
        self.assertEqual(self.table_names("SalesDW."), ["salesdw.dim_Date"])
        self.assertEqual(self.query("SELECT label, table_count FROM export_model"), [("salesdw", 1)])
        self.assertEqual(self.query("SELECT path FROM sqlpage_files"), [])  # generated page removed

    def test_models_are_independent(self):
        self.load("A")
        self.load("B")
        export.unload_model(self.db_path, "A")
        self.assertEqual(self.table_names("A."), [])
        self.assertEqual(len(self.table_names("B.")), 4)
        self.assertEqual(self.query("SELECT label FROM export_model"), [("B",)])

    def test_label_prefix_is_exact(self):
        self.load("Sales")
        self.load("SalesDW")
        export.unload_model(self.db_path, "Sales")
        self.assertEqual(len(self.table_names("SalesDW.")), 4)

    def test_failed_load_changes_nothing(self):
        self.load()
        before = self.query("SELECT type, name, sql FROM sqlite_master ORDER BY name")
        models = self.query("SELECT * FROM export_model")
        # Not written by create_table_sql(): the unquoted name isn't prefixed, so copying the rows fails
        # after the old model's tables were already dropped.
        broken = self.dir / "broken.sqlite"
        db = sqlite3.connect(broken)
        db.executescript("CREATE TABLE a (x INT); INSERT INTO a VALUES (1);")
        db.close()
        with self.assertRaises(sqlite3.Error):
            self.load(export_file=broken)
        self.assertEqual(self.query("SELECT type, name, sql FROM sqlite_master ORDER BY name"), before)
        self.assertEqual(self.query("SELECT * FROM export_model"), models)

    def test_unload(self):
        self.load()
        self.assertEqual(export.unload_model(self.db_path, "salesDW"), {"label": "salesDW", "tables_removed": 4})
        self.assertEqual(self.table_names("SalesDW."), [])
        self.assertEqual(self.query("SELECT * FROM export_model"), [])
        self.assertTrue(self.export_file.exists())  # the export file is kept

    def test_unload_unknown_model(self):
        with self.assertRaisesRegex(export.UserError, "no model named 'Nope'"):
            export.unload_model(self.db_path, "Nope")

    def test_explorer_db_must_exist_and_be_migrated(self):
        with self.assertRaisesRegex(export.UserError, "not found"):
            export.open_explorer_db(self.dir / "missing.db")
        sqlite3.connect(self.dir / "empty.db").close()
        with self.assertRaisesRegex(export.UserError, "no export_model table"):
            export.open_explorer_db(self.dir / "empty.db")


class CommandLineTest(unittest.TestCase):
    """The exporter as the pages call it: always one JSON object and exit code 0."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.db_path = create_explorer_db(self.dir / "explorer.db")

    def tearDown(self):
        self.tmp.cleanup()

    def test_unload(self):
        tables, rows = star_schema_tables()
        export.load_into_explorer(self.db_path, "M", "SalesDW", create_export_file(self.dir / "e.sqlite", tables, rows))
        result = run_exporter("unload", "--label=M", f"--explorer-db={self.db_path}")
        self.assertEqual(result, {"ok": True, "label": "M", "tables_removed": 4})

    def test_errors_are_json(self):
        cases = [
            (["unload", "--label=Nope", f"--explorer-db={self.db_path}"], "no model named"),
            (["unload", "--label=1bad", f"--explorer-db={self.db_path}"], "starts with a letter"),
            (["export", "--", "SalesDW"], "Select at least one table"),
            (["export", "--", "SalesDW", "[]"], "Select at least one table"),
            (["export", "--", "SalesDW", "nonsense"], "Invalid table selection"),
            (["export", "--label=bad name", "--explore", "--", "SalesDW", "[1]"], "starts with a letter"),
            (["export", "--explore", f"--explorer-db={self.dir / 'missing.db'}", "--", "SalesDW", "[1]"], "not found"),
        ]
        for args, message in cases:
            with self.subTest(args=args):
                result = run_exporter(*args)
                self.assertFalse(result["ok"])
                self.assertIn(message, result["error"])

    def test_missing_connection_settings(self):
        # A malformed SQLSERVER_URL is reported as an error, not raised.
        result = run_exporter("databases", env={"SQLSERVER_URL": "http://nope"})
        self.assertFalse(result["ok"])
        self.assertIn("mssql://", result["error"])

    def test_options_after_double_dash_are_data(self):
        result = run_exporter("export", "--", "-h", "[]")
        self.assertEqual(result, {"ok": False, "error": "Select at least one table to export."})


if __name__ == "__main__":
    unittest.main()
