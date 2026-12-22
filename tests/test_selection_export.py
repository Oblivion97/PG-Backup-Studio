"""Backup panel → Tables and data options → Export… / Import…: the rules of static/backup.js, run with Node.js."""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

NODE = shutil.which("node")
pytestmark = pytest.mark.skipif(NODE is None, reason="needs Node.js")
SCRIPT = Path(__file__).resolve().parent.parent / "static" / "backup.js"

HARNESS = r"""
const tkey = (s, t) => s + '\u0000' + t;
const col = (name) => ({ name });
const table = (schema, name, cols = [], def = null) => ({ schema, name, qname: `${schema}.${name}`, order_columns: cols.map(col), default_order_column: def });
const form = (db, schemas, on, tables) => ({ db, mode: 'full', schemasAll: schemas, schemas: new Set(on), opts: new Map(), sel: new Set(), check: { tables } });
const opt = (b, s, t) => b.opts.get(tkey(s, t));
const wire = (doc) => readSelection(JSON.parse(JSON.stringify(doc)));
const refused = (doc) => { try { wire(doc); return null; } catch (e) { return e.message; } };
"""


def run(body: str):
    code = SCRIPT.read_text(encoding="utf-8") + HARNESS + f"\nconsole.log(JSON.stringify((() => {{ {body} }})()));"
    r = subprocess.run([NODE, "-"], input=code, capture_output=True, text=True, encoding="utf-8", timeout=30)
    assert r.returncode == 0, r.stderr
    return json.loads(r.stdout)


SOURCE = """
const a = form('live', ['public', 'audit', 'tmp'], ['public', 'audit'], [table('public', 'orders', ['id', 'created_at'], 'id'), table('public', 'users'), table('audit', 'Log', ['id'], 'id')]);
a.mode = 'data';
setOpt(a, 'public', 'orders', { data: 'latest', order_by: 'created_at', limit: '500' });
setOpt(a, 'audit', 'Log', { data: 'schema' });
a.sel.add(tkey('audit', 'Log'));
"""


def test_file_holds_mode_schemas_and_every_table():
    doc = run(SOURCE + "return selectionDocument(a);")
    assert doc["format"] == "pg-backup-studio-selection" and doc["version"] == 1
    assert doc["database"] == "live" and doc["mode"] == "data"
    assert doc["schemas"] == [{"name": "public", "selected": True}, {"name": "audit", "selected": True}, {"name": "tmp", "selected": False}]
    assert doc["tables"] == [
        {"schema": "public", "table": "orders", "data": "latest", "order_by": "created_at", "limit": 500},
        {"schema": "public", "table": "users", "data": "full"},
        {"schema": "audit", "table": "Log", "data": "schema", "ticked": True}]


def test_import_into_another_database_sets_only_matching_tables():
    r = run(SOURCE + """
    const b = form('other', ['public'], ['public'], [table('public', 'orders', ['id', 'created_at'], 'id'), table('public', 'users'), table('public', 'extra'), table('public', 'Log')]);
    setOpt(b, 'public', 'users', { data: 'schema' });
    setOpt(b, 'public', 'extra', { data: 'schema' });
    b.sel.add(tkey('public', 'extra'));
    const res = applySelection(b, wire(selectionDocument(a)));
    return { res, orders: opt(b, 'public', 'orders'), users: opt(b, 'public', 'users').data, extra: opt(b, 'public', 'extra').data, log: opt(b, 'public', 'Log') || null, sel: b.sel.size };""")
    assert r["orders"] == {"data": "latest", "order_by": "created_at", "limit": 500}
    assert r["users"] == "full", "a table that is full in the file is set back to full"
    assert r["extra"] == "schema" and r["log"] is None, "tables that are not in the file keep their option; the schema must match"
    assert r["res"] == {"matched": ["public.orders", "public.users"], "changed": [], "kept": [], "missing": ["audit.Log"], "others": 2}
    assert r["sel"] == 0


def test_latest_n_without_the_same_ordering_column():
    r = run(SOURCE + """
    const file = wire(selectionDocument(a));
    const other = form('o', ['public'], ['public'], [table('public', 'orders', ['id'], 'id')]);
    const none = form('n', ['public'], ['public'], [table('public', 'orders')]);
    return { other: applySelection(other, file), o: opt(other, 'public', 'orders'), none: applySelection(none, file), n: opt(none, 'public', 'orders') || null };""")
    assert r["o"] == {"data": "latest", "order_by": "id", "limit": 500} and len(r["other"]["changed"]) == 1
    assert r["n"] is None and r["none"]["kept"] == ["public.orders"] and r["none"]["matched"] == []


def test_ticks_come_back():
    assert run(SOURCE + "const f = wire(selectionDocument(a)); a.sel.clear(); applySelection(a, f); return [...a.sel];") == ["audit\0Log"]


def test_other_and_damaged_files_are_refused():
    r = run(SOURCE + """
    const d = selectionDocument(a), t = (x) => ({ ...d, tables: [x] });
    return [null, [], 'x', { format: 'pg-backup-studio-servers', version: 1 }, { ...d, version: 2 }, { ...d, mode: 'functions' }, { ...d, tables: 5 }, { ...d, schemas: [{ name: 'public' }] },
      t({ schema: 'public', table: 'x', data: 'none' }), t({ schema: 'public', data: 'full' }), t({ schema: 'public', table: 'x', data: 'latest', order_by: 'id', limit: 0 }), t(null)].map(refused);""")
    assert all(r), r
    assert "newer version" in r[4]


def test_file_name_has_database_server_and_time():
    r = run("const at = new Date(2026, 11, 2, 9, 5, 7); return [selectionFileName('shop', 'Live server', at), selectionFileName('a/b', 'x:5432 \\\\ \u09a2\u09be\u0995\u09be', at)];")
    assert r == ["shop_Live-server_2026-12-02_090507.json", "a-b_x-5432---\u09a2\u09be\u0995\u09be_2026-12-02_090507.json"]
