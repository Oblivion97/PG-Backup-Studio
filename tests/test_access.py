"""Access rights (decision 015) and group members. Unit tests run anywhere; the rest need PostgreSQL."""
import secrets

import pytest

from engine import access, admin
from engine.db import DbActionError

from conftest import PREFIX, connect, drop_database, pg_settings

H = {"X-PGBS": "1"}
DB = PREFIX + "access"
GROUP = PREFIX + "acc_readers"
USER = PREFIX + "acc_user"
OWNER = PREFIX + "acc_owner"


def as_text(stmts):
    return [s.as_string(None) for s in stmts]


def state(**over):
    """A small fake `_read` result: schema app with t1 (role has SELECT) and t2 (nothing), 2 functions, sequences."""
    st = {
        "role": {"name": "r", "login": False, "superuser": False, "member_of": []},
        "database": {"name": "d", "owner": "o", "is_owner": False, "direct": [], "public": ["CONNECT", "TEMPORARY"],
                     "effective": ["CONNECT", "TEMPORARY"]},
        "schemas": [{"name": "app", "owner": "o", "is_owner": False, "direct": ["USAGE"], "public": [], "eff_usage": True,
                     "eff_create": False, "routines": 2, "routines_direct": 0, "routines_effective": 2, "sequences": 1,
                     "future": []},
                    {"name": "s2", "owner": "o", "is_owner": False, "direct": [], "public": [], "eff_usage": False,
                     "eff_create": False, "routines": 0, "routines_direct": 0, "routines_effective": 0, "sequences": 0,
                     "future": []}],
        "tables": [{"schema": "app", "name": "t1", "kind": "r", "is_owner": False, "direct": ["SELECT"], "effective": ["SELECT"],
                    "sequences": [["app", "t1_id_seq"]]},
                   {"schema": "app", "name": "t2", "kind": "r", "is_owner": False, "direct": [], "effective": [], "sequences": []},
                   {"schema": "s2", "name": "x", "kind": "v", "is_owner": False, "direct": [], "effective": [], "sequences": []}],
        "truncated": False,
    }
    st.update(over)
    return st


# ---------------------------------------------------------------- unit

def test_all_tables_diff_grants_missing_and_revokes_extra():
    sql = as_text(access.build_access(state(), [{"kind": "all_tables", "schema": "app", "privs": ["SELECT", "INSERT", "UPDATE"]}]))
    assert 'GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA "app" TO "r"' in sql      # t2 lacked SELECT too
    assert not any("REVOKE" in s for s in sql)
    assert 'GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA "app" TO "r"' in sql             # serial columns keep working
    assert not any("USAGE ON SCHEMA" in s for s in sql)                                     # already has usage


def test_all_tables_union_and_intersection():
    st = state()
    sql = as_text(access.build_access(st, [{"kind": "all_tables", "schema": "app", "privs": ["SELECT"]}]))
    assert sql == ['GRANT SELECT ON ALL TABLES IN SCHEMA "app" TO "r"']   # t2 lacked it; nothing to revoke
    sql = as_text(access.build_access(st, [{"kind": "all_tables", "schema": "app", "privs": []}]))
    assert 'REVOKE SELECT ON ALL TABLES IN SCHEMA "app" FROM "r"' in sql
    assert 'REVOKE USAGE, SELECT ON ALL SEQUENCES IN SCHEMA "app" FROM "r"' in sql
    assert 'REVOKE USAGE ON SCHEMA "app" FROM "r"' in sql                  # nothing left inside


def test_single_table_after_bulk_and_prerequisites():
    sql = as_text(access.build_access(state(), [
        {"kind": "all_tables", "schema": "app", "privs": ["SELECT"]},
        {"kind": "table", "schema": "app", "name": "t1", "privs": ["SELECT", "INSERT", "DELETE"]},
        {"kind": "table", "schema": "s2", "name": "x", "privs": ["SELECT"]}]))
    assert 'GRANT INSERT, DELETE ON TABLE "app"."t1" TO "r"' in sql
    assert 'GRANT USAGE, SELECT ON SEQUENCE "app"."t1_id_seq" TO "r"' in sql
    assert 'GRANT USAGE ON SCHEMA "s2" TO "r"' in sql                      # added so the view can be reached
    assert sql.index('GRANT USAGE ON SCHEMA "s2" TO "r"') < sql.index('GRANT SELECT ON TABLE "s2"."x" TO "r"')


def test_connect_added_when_missing_and_database_rights():
    st = state()
    st["database"]["effective"] = []
    sql = as_text(access.build_access(st, [{"kind": "table", "schema": "app", "name": "t2", "privs": ["SELECT"]}]))
    assert sql[0] == 'GRANT CONNECT ON DATABASE "d" TO "r"'
    st = state()
    st["database"]["direct"] = ["CONNECT", "CREATE"]
    sql = as_text(access.build_access(st, [{"kind": "database", "privs": ["CONNECT", "temporary"]}]))
    assert sql == ['REVOKE CREATE ON DATABASE "d" FROM "r"', 'GRANT TEMPORARY ON DATABASE "d" TO "r"']


def test_functions_create_and_future():
    sql = as_text(access.build_access(state(), [
        {"kind": "functions", "schema": "app", "execute": True},
        {"kind": "schema_create", "schema": "app", "create": True},
        {"kind": "future_tables", "schema": "app", "privs": ["SELECT"]}]))
    assert 'GRANT EXECUTE ON ALL ROUTINES IN SCHEMA "app" TO "r"' in sql
    assert 'GRANT CREATE ON SCHEMA "app" TO "r"' in sql
    assert 'ALTER DEFAULT PRIVILEGES FOR ROLE "o" IN SCHEMA "app" GRANT SELECT ON TABLES TO "r"' in sql
    assert access.build_access(state(), [{"kind": "functions", "schema": "app", "execute": False}]) == []   # none granted directly


def test_owned_tables_are_not_revoked_from_their_owner():
    st = state()
    st["tables"][0]["is_owner"] = True
    sql = as_text(access.build_access(st, [{"kind": "all_tables", "schema": "app", "privs": []}]))
    assert not any("ALL TABLES" in s for s in sql) and not any('"t1"' in s for s in sql)
    assert access.build_access(st, [{"kind": "table", "schema": "app", "name": "t1", "privs": []}]) == []


@pytest.mark.parametrize("change, msg", [
    ({"kind": "boom"}, "Unknown change"),
    ({"kind": "all_tables", "schema": "nope", "privs": []}, "does not exist"),
    ({"kind": "table", "schema": "app", "name": "nope", "privs": []}, "does not exist"),
    ({"kind": "all_tables", "schema": "app", "privs": ["DROP"]}, "Unknown privilege"),
    ({"kind": "all_tables", "schema": "app", "privs": "SELECT"}, "list"),
    ({"kind": "functions", "schema": "app", "execute": "yes"}, "true or false"),
])
def test_build_access_rejects(change, msg):
    with pytest.raises(DbActionError, match=msg):
        access.build_access(state(), [change])


def test_group_members_create_and_diff():
    sql = as_text(admin.build_create({"name": "g", "login": False, "members": ["a", "b", "a"]}))
    assert sql[1:] == ['GRANT "g" TO "a"', 'GRANT "g" TO "b"']
    sql = as_text(admin.build_alter("g", {"members": ["b", "c"]}, {"name": "g", "member_of": [], "members": ["a", "b"]}))
    assert sql == ['REVOKE "g" FROM "a"', 'GRANT "g" TO "c"']
    with pytest.raises(DbActionError, match="Members"):
        admin.build_create({"name": "g", "members": "a"})


# ---------------------------------------------------------------- PostgreSQL

def server() -> dict:
    s = pg_settings()
    return {"host": s["host"], "port": s["port"], "user": s["user"], "password": s["password"], "sslmode": "prefer",
            "maintenance_db": "postgres"}


def _drop_roles(conn):
    for r in (USER, GROUP, OWNER):
        conn.execute(f'DROP ROLE IF EXISTS "{r}"')


@pytest.fixture
def acc_db(pg_admin):
    drop_database(pg_admin, DB)
    _drop_roles(pg_admin)
    pg_admin.execute(f'CREATE ROLE "{OWNER}" NOLOGIN')
    pg_admin.execute(f'CREATE DATABASE "{DB}"')
    c = connect(DB)
    try:
        c.execute('CREATE SCHEMA app; CREATE SCHEMA "odd schema";'
                  'CREATE TABLE app.items (id serial PRIMARY KEY, name text);'
                  'CREATE TABLE app.notes (id int, t text);'
                  'CREATE VIEW app.item_names AS SELECT name FROM app.items;'
                  'CREATE TABLE "odd schema"."Odd ""T""" (x int);'
                  'CREATE FUNCTION app.answer() RETURNS int LANGUAGE sql AS $$SELECT 42$$;'
                  f'ALTER SCHEMA "odd schema" OWNER TO "{OWNER}";')
    finally:
        c.close()
    yield
    drop_database(pg_admin, DB)
    _drop_roles(pg_admin)


def test_read_apply_and_effective_through_group(pg_admin, acc_db):
    srv = server()
    pw = "T-" + secrets.token_urlsafe(18)
    admin.create_role(srv, {"name": GROUP, "login": False})
    admin.create_role(srv, {"name": USER, "login": True, "password": pw, "member_of": [GROUP]})
    d = access.read_access(srv, DB, GROUP)
    assert d["role"]["name"] == GROUP and {s["name"] for s in d["schemas"]} >= {"app", "odd schema"}
    items = next(t for t in d["tables"] if t["name"] == "items")
    assert items["direct"] == [] and items["sequences"] == [["app", "items_id_seq"]]

    changes = [{"kind": "all_tables", "schema": "app", "privs": ["SELECT", "INSERT", "UPDATE"]},
               {"kind": "table", "schema": "app", "name": "notes", "privs": ["SELECT"]},
               {"kind": "functions", "schema": "app", "execute": True},
               {"kind": "future_tables", "schema": "odd schema", "privs": ["SELECT"]},
               {"kind": "table", "schema": "odd schema", "name": 'Odd "T"', "privs": ["SELECT", "DELETE"]}]
    preview = access.preview_access(srv, DB, GROUP, changes)
    assert any("GRANT USAGE ON SCHEMA" in s and "odd schema" in s for s in preview)
    assert access.apply_access(srv, DB, GROUP, changes)["statements"] == len(preview)

    d = access.read_access(srv, DB, GROUP)
    by = {(t["schema"], t["name"]): t for t in d["tables"]}
    assert by[("app", "items")]["direct"] == ["SELECT", "INSERT", "UPDATE"]
    assert by[("app", "notes")]["direct"] == ["SELECT"]
    assert by[("odd schema", 'Odd "T"')]["direct"] == ["SELECT", "DELETE"]
    odd = next(s for s in d["schemas"] if s["name"] == "odd schema")
    assert odd["future"] == ["SELECT"] and odd["direct"] == ["USAGE"]

    # the user gets it through the group: it can really insert (serial sequence included) and read
    u = access.read_access(srv, DB, USER)
    assert next(t for t in u["tables"] if t["name"] == "items")["effective"][:3] == ["SELECT", "INSERT", "UPDATE"]
    s = pg_settings()
    import psycopg
    with psycopg.connect(host=s["host"], port=s["port"], user=USER, password=pw, dbname=DB, autocommit=True) as c:
        c.execute("INSERT INTO app.items (name) VALUES ('x')")
        assert c.execute("SELECT count(*) FROM app.items").fetchone()[0] == 1
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            c.execute("DELETE FROM app.items")

    # applying the same again changes nothing; taking everything away cleans up schema usage too
    assert access.preview_access(srv, DB, GROUP, [{"kind": "all_tables", "schema": "app", "privs": ["SELECT", "INSERT", "UPDATE"]},
                                                 {"kind": "table", "schema": "app", "name": "notes", "privs": ["SELECT"]}]) == []
    access.apply_access(srv, DB, GROUP, [{"kind": "all_tables", "schema": "app", "privs": []},
                                         {"kind": "functions", "schema": "app", "execute": False}])
    d = access.read_access(srv, DB, GROUP)
    assert all(not t["direct"] for t in d["tables"] if t["schema"] == "app")
    assert next(s for s in d["schemas"] if s["name"] == "app")["direct"] == []


def test_missing_role_and_database(pg_admin, acc_db):
    with pytest.raises(DbActionError, match="does not exist"):
        access.read_access(server(), DB, PREFIX + "nobody")
    with pytest.raises(DbActionError, match="does not exist"):
        access.read_access(server(), PREFIX + "no_such_db", OWNER)


def test_group_members_on_server(pg_admin, acc_db):
    srv = server()
    admin.create_role(srv, {"name": USER, "login": True})
    admin.create_role(srv, {"name": GROUP, "login": False, "members": [USER]})
    g = next(r for r in admin.list_roles(srv)["roles"] if r["name"] == GROUP)
    assert g["members"] == [USER]
    admin.alter_role(srv, GROUP, {"members": []})
    g = next(r for r in admin.list_roles(srv)["roles"] if r["name"] == GROUP)
    assert g["members"] == []


def test_access_api_routes(pg_admin, acc_db, tmp_path):
    from app import create_app
    from engine.console import ConsoleManager
    from jobs import JobManager
    from store import Store
    st = Store(tmp_path / "data")
    s = pg_settings()
    sid = st.save_server({"name": "local", "host": s["host"], "port": s["port"], "user": s["user"],
                          "password": s["password"], "maintenance_db": "postgres"})["id"]
    c = create_app(st, JobManager(st), ConsoleManager()).test_client()
    base = f"/api/servers/{sid}/admin/access"
    assert c.get(base, headers=H).status_code == 400
    r = c.get(f"{base}?db={DB}&role={OWNER}", headers=H)
    assert r.status_code == 200 and r.get_json()["role"]["name"] == OWNER
    body = {"db": DB, "role": OWNER, "changes": [{"kind": "table", "schema": "app", "name": "notes", "privs": ["SELECT"]}]}
    r = c.post(base + "/preview", json=body, headers=H)
    assert r.status_code == 200 and any("GRANT SELECT" in x for x in r.get_json()["sql"])
    assert c.post(base, json=body, headers=H).get_json()["statements"] >= 1
    assert c.post(base, json={"db": DB, "role": OWNER, "changes": [{"kind": "bad"}]}, headers=H).status_code == 400
    assert c.get(f"{base}?db={DB}&role={PREFIX}nobody", headers=H).status_code == 404


# ================================================================ decision 016: access by kind, memberships, overview

def gstate(**over):
    st = {
        "role": {"name": "g", "login": False, "superuser": False, "member_of": []}, "schema": None,
        "schemas": [{"name": "public", "owner": "postgres", "owned": False, "direct": [], "eff_usage": True},
                    {"name": "s2", "owner": "postgres", "owned": False, "direct": [], "eff_usage": False}],
        "tables": [{"schema": "public", "name": "a", "kind": "r", "owned": False, "linked": False, "direct": ["SELECT"]},
                   {"schema": "public", "name": "b", "kind": "v", "owned": False, "linked": False, "direct": []},
                   {"schema": "s2", "name": "c", "kind": "r", "owned": False, "linked": False, "direct": []}],
        "sequences": [{"schema": "public", "name": "a_id_seq", "kind": "S", "owned": False, "linked": True, "direct": []},
                      {"schema": "s2", "name": "free_seq", "kind": "S", "owned": False, "linked": False, "direct": []}],
        "routines": [{"schema": "public", "sig": "public.f(integer)", "owned": False, "can_exec": False}],
        "defaults": [],
        "misc": {"database": "d", "login": "postgres", "db_owner": "postgres", "db_owned": False, "db_direct": [],
                 "eff_connect": False, "server_roles": []},
        "creators": ["postgres"],
    }
    st.update(over)
    return st


def test_kind_status_counts_all_some_none():
    k = access._kind_status(gstate())
    assert k["t_select"] == {"state": "some", "have": 1, "total": 3}
    assert k["t_insert"]["state"] == "none" and k["fn_exec"]["total"] == 1
    assert k["own_all"]["total"] == 5            # 3 tables + 1 standalone sequence + 1 function (serial sequence follows its table)
    assert k["db_connect"]["state"] == "none" and k["srv_stats"]["state"] == "none"


def test_group_read_write_with_prerequisites_and_future():
    sql = as_text(access.build_group_access(gstate(), ["t_select", "t_insert", "seq_use", "fn_exec"], [], True))
    assert sql[0] == 'GRANT CONNECT ON DATABASE "d" TO "g"'                       # added because it could not connect
    assert 'GRANT USAGE ON SCHEMA "s2" TO "g"' in sql and not any('USAGE ON SCHEMA "public"' in s for s in sql)
    assert 'GRANT SELECT, INSERT ON ALL TABLES IN SCHEMA "public" TO "g"' in sql
    assert 'GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA "s2" TO "g"' in sql
    assert 'GRANT EXECUTE ON ALL ROUTINES IN SCHEMA "public" TO "g"' in sql
    assert 'ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "public" GRANT SELECT, INSERT ON TABLES TO "g"' in sql
    assert 'ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "s2" GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO "g"' in sql
    assert any("GRANT EXECUTE ON FUNCTIONS" in s for s in sql)


def test_group_remove_cleans_up_usage_and_defaults():
    st = gstate()
    st["schemas"][1]["direct"] = ["USAGE"]
    st["defaults"] = [{"creator": "postgres", "schema": "s2", "objtype": "r", "privs": ["SELECT"]}]
    sql = as_text(access.build_group_access(st, [], ["t_select"], None))
    assert 'REVOKE SELECT ON ALL TABLES IN SCHEMA "public" FROM "g"' in sql
    assert 'REVOKE USAGE ON SCHEMA "s2" FROM "g"' in sql
    assert 'ALTER DEFAULT PRIVILEGES FOR ROLE "postgres" IN SCHEMA "s2" REVOKE SELECT ON TABLES FROM "g"' in sql


def test_group_ownership_both_ways_and_server_roles():
    sql = as_text(access.build_group_access(gstate(), ["own_all", "srv_stats", "srv_signal"], [], False))
    assert 'ALTER TABLE "public"."a" OWNER TO "g"' in sql and 'ALTER VIEW "public"."b" OWNER TO "g"' in sql
    assert 'ALTER SEQUENCE "s2"."free_seq" OWNER TO "g"' in sql
    assert not any("a_id_seq" in s for s in sql)                                   # moves with its table
    assert 'ALTER ROUTINE public.f(integer) OWNER TO "g"' in sql
    assert sql[-2:] == ['GRANT "pg_read_all_stats" TO "g"', 'GRANT "pg_signal_backend" TO "g"']
    st = gstate()
    for t in st["tables"]:
        t["owned"] = True
    sql = as_text(access.build_group_access(st, [], ["own_all"], False))
    assert 'ALTER TABLE "public"."a" OWNER TO "postgres"' in sql                   # back to the schema owner


def test_group_never_revokes_from_owned_tables():
    st = gstate()
    st["tables"][0]["owned"] = True
    st["tables"][1]["direct"] = ["SELECT"]
    sql = as_text(access.build_group_access(st, [], ["t_select"], False))
    assert 'REVOKE SELECT ON TABLE "public"."b" FROM "g"' in sql
    assert not any("ALL TABLES IN SCHEMA \"public\"" in s for s in sql) and not any('"public"."a"' in s for s in sql)


@pytest.mark.parametrize("add, remove, future, msg", [
    (["nope"], [], None, "Unknown access kind"), (["t_select"], ["t_select"], None, "added and removed"),
    ("t_select", [], None, "list"), ([], [], "yes", "true or false")])
def test_group_access_rejects(add, remove, future, msg):
    with pytest.raises(DbActionError, match=msg):
        access.build_group_access(gstate(), add, remove, future)


def test_memberships_statements():
    sql = as_text(admin.build_memberships([{"group": "g", "member": "u"}], [{"group": "g2", "member": "u"}]))
    assert sql == ['REVOKE "g2" FROM "u"', 'GRANT "g" TO "u"']
    with pytest.raises(DbActionError, match="itself"):
        admin.build_memberships([{"group": "g", "member": "g"}], None)


def test_group_access_users_and_overview_on_server(pg_admin, acc_db):
    srv = server()
    pw = "T-" + secrets.token_urlsafe(18)
    admin.create_role(srv, {"name": GROUP, "login": False})
    admin.create_role(srv, {"name": USER, "login": True, "password": pw})
    admin.apply_memberships(srv, [{"group": GROUP, "member": USER}], [])
    d = access.read_group_access(srv, DB, GROUP)
    assert d["kinds"]["t_select"]["state"] == "none" and d["counts"]["tables"] >= 4
    out = access.apply_group_access(srv, DB, GROUP, None, ["db_connect", "t_select", "t_insert", "seq_use", "fn_exec"], [], True)
    assert out["statements"] > 0
    d = access.read_group_access(srv, DB, GROUP)
    assert all(d["kinds"][k]["state"] == "all" for k in ("t_select", "t_insert", "seq_use", "fn_exec", "db_connect")) and d["future"]
    assert access.preview_group_access(srv, DB, GROUP, None, ["t_select"], [], None) == []   # nothing left to do

    s = pg_settings()
    import psycopg
    with psycopg.connect(host=s["host"], port=s["port"], user=USER, password=pw, dbname=DB, autocommit=True) as c:
        c.execute("INSERT INTO app.items (name) VALUES ('via group')")
        assert c.execute("SELECT app.answer()").fetchone()[0] == 42
        with pytest.raises(psycopg.errors.InsufficientPrivilege):
            c.execute("DELETE FROM app.items")

    # a table created later by the login is covered by the default privileges
    c = connect(DB)
    try:
        c.execute("CREATE TABLE app.later (x int)")
    finally:
        c.close()
    ov = access.overview(srv, DB)
    u = next(r for r in ov["roles"] if r["name"] == USER)
    assert u["groups"] == [GROUP] and u["t_select"] == ov["totals"]["tables"] and u["t_delete"] == 0 and u["db_connect"]

    access.apply_group_access(srv, DB, GROUP, "app", [], ["t_insert"], None)
    assert access.read_group_access(srv, DB, GROUP, "app")["kinds"]["t_insert"]["state"] == "none"
    access.apply_group_access(srv, DB, GROUP, None, [], ["t_select", "seq_use", "fn_exec"], False)
    assert not access.read_group_access(srv, DB, GROUP)["future"]


def test_infinite_password_expiry_is_read_as_never(pg_admin, acc_db):
    srv = server()
    pg_admin.execute(f"CREATE ROLE \"{USER}\" LOGIN VALID UNTIL 'infinity'")
    r = next(x for x in admin.list_roles(srv)["roles"] if x["name"] == USER)
    assert r["valid_until"] is None
    assert next(x for x in access.overview(srv, DB)["roles"] if x["name"] == USER)["valid_until"] is None
    admin.alter_role(srv, USER, {"valid_until": None})        # the app itself writes 'infinity' for "never"
    assert next(x for x in admin.list_roles(srv)["roles"] if x["name"] == USER)["valid_until"] is None


def test_new_api_routes(pg_admin, acc_db, tmp_path):
    from app import create_app
    from engine.console import ConsoleManager
    from jobs import JobManager
    from store import Store
    st = Store(tmp_path / "data")
    s = pg_settings()
    sid = st.save_server({"name": "local", "host": s["host"], "port": s["port"], "user": s["user"],
                          "password": s["password"], "maintenance_db": "postgres"})["id"]
    c = create_app(st, JobManager(st), ConsoleManager()).test_client()
    base = f"/api/servers/{sid}/admin"
    assert c.get(f"{base}/group-access?db={DB}&role={OWNER}", headers=H).get_json()["kinds"]["t_select"]
    body = {"db": DB, "role": OWNER, "schema": "app", "add": ["t_select"], "remove": [], "future": None}
    assert any("GRANT SELECT" in x for x in c.post(base + "/group-access/preview", json=body, headers=H).get_json()["sql"])
    assert c.post(base + "/group-access", json=body, headers=H).get_json()["statements"] >= 1
    assert c.get(f"{base}/overview?db={DB}", headers=H).get_json()["totals"]["tables"] >= 4
    assert c.get(f"{base}/overview", headers=H).status_code == 400
    admin.create_role(server(), {"name": USER, "login": True})
    m = {"add": [{"group": OWNER, "member": USER}], "remove": []}
    assert c.post(base + "/memberships/preview", json=m, headers=H).get_json()["sql"] == [f'GRANT "{OWNER}" TO "{USER}";']
    assert c.post(base + "/memberships", json=m, headers=H).get_json()["statements"] == 1


def test_overview_sequence_check_cannot_hit_other_relations():
    """has_sequence_privilege() raises "... is not a sequence" if the planner runs it on an index or table
    before the relkind filter (seen on a real server). The overview must guard it and fence its CTEs."""
    sql = access._OVERVIEW_SQL
    assert "CASE WHEN seq.relkind = 'S' THEN pg_catalog.has_sequence_privilege" in sql
    assert sql.count("OFFSET 0") >= 3
