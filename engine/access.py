"""Access rights of one user or group inside one database (decision 015).

`read_access` reads what a role may do: database (connect, create schemas, temporary tables), each schema (create
objects, run functions, default rights on tables created later) and each table / view (SELECT, INSERT, UPDATE,
DELETE, TRUNCATE, REFERENCES, TRIGGER), as granted directly and as it works in effect (groups, PUBLIC, ownership).

`build_access` turns the wanted state the UI sends into GRANT / REVOKE / ALTER DEFAULT PRIVILEGES statements, diffed
against what is there now, and adds what makes them work: USAGE on the schema, CONNECT on the database and USAGE on
the sequences behind serial columns when rows may be inserted. Everything is built with `psycopg.sql` and runs in one
transaction; PostgreSQL decides whether the saved login may grant it.
"""

from __future__ import annotations

import logging

import psycopg
from psycopg import sql
from psycopg.rows import dict_row

from . import admin
from .db import DbActionError, check_name, connect, require_supported, _missing_database, _primary
from .util import EngineError

log = logging.getLogger(__name__)

TABLE_PRIVS = ("SELECT", "INSERT", "UPDATE", "DELETE", "TRUNCATE", "REFERENCES", "TRIGGER")
DB_PRIVS = ("CONNECT", "CREATE", "TEMPORARY")
MAX_TABLES = 5000
MAX_CHANGES = 20000

_SCHEMA_FILTER = """n.nspname !~ '^pg_' AND n.nspname <> 'information_schema'
  AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend e WHERE e.classid = 'pg_catalog.pg_namespace'::regclass
                  AND e.objid = n.oid AND e.deptype = 'e')"""

_ROLE_SQL = """
SELECT r.oid, r.rolname AS name, r.rolcanlogin AS login, r.rolsuper AS superuser, r.rolinherit AS inherit,
       COALESCE((SELECT json_agg(b.rolname ORDER BY b.rolname) FROM pg_catalog.pg_auth_members m
                 JOIN pg_catalog.pg_roles b ON b.oid = m.roleid WHERE m.member = r.oid), '[]') AS member_of
FROM pg_catalog.pg_roles r WHERE r.rolname = %s
"""

_DB_SQL = """
SELECT d.datname AS name, pg_catalog.pg_get_userbyid(d.datdba) AS owner,
       pg_catalog.pg_has_role(%(rid)s, d.datdba, 'USAGE') AS is_owner,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(d.datacl,
                 pg_catalog.acldefault('d', d.datdba))) a WHERE a.grantee = %(rid)s), '{}') AS direct,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(d.datacl,
                 pg_catalog.acldefault('d', d.datdba))) a WHERE a.grantee = 0), '{}') AS public,
       ARRAY(SELECT p FROM unnest(ARRAY['CONNECT', 'CREATE', 'TEMPORARY']) p
             WHERE pg_catalog.has_database_privilege(%(rid)s, d.oid, p)) AS effective
FROM pg_catalog.pg_database d WHERE d.datname = pg_catalog.current_database()
"""

_SCHEMAS_SQL = f"""
SELECT n.nspname AS name, pg_catalog.pg_get_userbyid(n.nspowner) AS owner,
       pg_catalog.pg_has_role(%(rid)s, n.nspowner, 'USAGE') AS is_owner,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(n.nspacl,
                 pg_catalog.acldefault('n', n.nspowner))) a WHERE a.grantee = %(rid)s), '{{}}') AS direct,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(n.nspacl,
                 pg_catalog.acldefault('n', n.nspowner))) a WHERE a.grantee = 0), '{{}}') AS public,
       pg_catalog.has_schema_privilege(%(rid)s, n.oid, 'USAGE') AS eff_usage,
       pg_catalog.has_schema_privilege(%(rid)s, n.oid, 'CREATE') AS eff_create,
       (SELECT count(*) FROM pg_catalog.pg_proc p WHERE p.pronamespace = n.oid AND p.prokind IN ('f', 'p'))::int AS routines,
       (SELECT count(*) FROM pg_catalog.pg_proc p WHERE p.pronamespace = n.oid AND p.prokind IN ('f', 'p')
          AND EXISTS (SELECT 1 FROM pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
                      WHERE a.grantee = %(rid)s AND a.privilege_type = 'EXECUTE'))::int AS routines_direct,
       (SELECT count(*) FROM pg_catalog.pg_proc p WHERE p.pronamespace = n.oid AND p.prokind IN ('f', 'p')
          AND pg_catalog.has_function_privilege(%(rid)s, p.oid, 'EXECUTE'))::int AS routines_effective,
       (SELECT count(*) FROM pg_catalog.pg_class c WHERE c.relnamespace = n.oid AND c.relkind = 'S')::int AS sequences,
       COALESCE((SELECT array_agg(DISTINCT a.privilege_type::text) FROM pg_catalog.pg_default_acl da,
                 pg_catalog.aclexplode(da.defaclacl) a WHERE da.defaclnamespace = n.oid AND da.defaclrole = n.nspowner
                 AND da.defaclobjtype = 'r' AND a.grantee = %(rid)s), '{{}}') AS future
FROM pg_catalog.pg_namespace n
WHERE {_SCHEMA_FILTER}
ORDER BY n.nspname
"""

_TABLES_SQL = f"""
SELECT n.nspname AS schema, c.relname AS name, c.relkind::text AS kind,
       pg_catalog.pg_has_role(%(rid)s, c.relowner, 'USAGE') AS is_owner,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(c.relacl,
                 pg_catalog.acldefault('r', c.relowner))) a WHERE a.grantee = %(rid)s), '{{}}') AS direct,
       ARRAY(SELECT p FROM unnest(ARRAY['SELECT', 'INSERT', 'UPDATE', 'DELETE', 'TRUNCATE', 'REFERENCES', 'TRIGGER']) p
             WHERE pg_catalog.has_table_privilege(%(rid)s, c.oid, p)) AS effective,
       COALESCE((SELECT json_agg(json_build_array(sn.nspname, s.relname)) FROM pg_catalog.pg_depend d
                 JOIN pg_catalog.pg_class s ON s.oid = d.objid AND s.relkind = 'S'
                 JOIN pg_catalog.pg_namespace sn ON sn.oid = s.relnamespace
                 WHERE d.classid = 'pg_catalog.pg_class'::regclass AND d.refclassid = 'pg_catalog.pg_class'::regclass
                   AND d.refobjid = c.oid AND d.deptype = 'a'), '[]') AS sequences
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND NOT c.relispartition AND {_SCHEMA_FILTER}
ORDER BY n.nspname, c.relname
LIMIT {MAX_TABLES + 1}
"""


def _order(privs, allowed=TABLE_PRIVS) -> list[str]:
    s = set(privs)
    return [p for p in allowed if p in s]


def _open(server: dict, dbname: str) -> psycopg.Connection:
    dbname = check_name(dbname)
    try:
        conn = connect(server, dbname, autocommit=True)
    except EngineError as e:
        if _missing_database(e):
            raise DbActionError(f"Database {dbname} does not exist.", "not_found") from e
        raise
    try:
        require_supported(conn)
    except Exception:
        conn.close()
        raise
    return conn


def _read(conn: psycopg.Connection, role: str) -> dict:
    role = check_name(role, "role name")
    with conn.cursor(row_factory=dict_row) as cur:
        r = cur.execute(_ROLE_SQL, (role,)).fetchone()
        if r is None:
            raise DbActionError(f"Role {role} does not exist.", "not_found")
        rid = r.pop("oid")
        p = {"rid": rid}
        database = cur.execute(_DB_SQL, p).fetchone()
        schemas = cur.execute(_SCHEMAS_SQL, p).fetchall()
        tables = cur.execute(_TABLES_SQL, p).fetchall()
    database["direct"] = _order(database["direct"], DB_PRIVS)
    database["public"] = _order(database["public"], DB_PRIVS)
    database["effective"] = _order(database["effective"], DB_PRIVS)
    for s in schemas:
        s["direct"] = _order(s["direct"], ("USAGE", "CREATE"))
        s["public"] = _order(s["public"], ("USAGE", "CREATE"))
        s["future"] = _order(s["future"])
    for t in tables:
        t["direct"] = _order(t["direct"])
        t["effective"] = _order(t["effective"])
    truncated = len(tables) > MAX_TABLES
    return {"role": r, "database": database, "schemas": schemas, "tables": tables[:MAX_TABLES], "truncated": truncated}


def read_access(server: dict, dbname: str, role: str) -> dict:
    """What `role` may do in database `dbname`: granted directly and in effect."""
    conn = _open(server, dbname)
    try:
        caps = admin._caps(conn)
        out = _read(conn, role)
    except EngineError:
        raise
    except psycopg.Error as e:
        raise EngineError(f"Could not read the access rights: {_primary(e)}") from e
    finally:
        conn.close()
    out["capabilities"] = caps
    return out


# ---------------------------------------------------------------- statements

def _privs(value, allowed=TABLE_PRIVS, what="privileges") -> list[str]:
    if not isinstance(value, list) or not all(isinstance(p, str) for p in value):
        raise DbActionError(f"'{what}' must be a list of privilege names.")
    bad = [p for p in value if p.upper() not in allowed]
    if bad:
        raise DbActionError(f"Unknown privilege {bad[0]!r}; use {', '.join(allowed)}.")
    return _order({p.upper() for p in value}, allowed)


def _plist(privs) -> sql.Composable:
    return sql.SQL(", ").join(sql.SQL(p) for p in privs)   # names checked against a fixed list


def _qn(schema: str, name: str) -> sql.Composable:
    return sql.SQL("{}.{}").format(sql.Identifier(schema), sql.Identifier(name))


def build_access(state: dict, changes) -> list[sql.Composable]:
    """GRANT / REVOKE statements that take `state` (from `_read`) to the wanted `changes`.

    Change kinds:
      {"kind": "database", "privs": [CONNECT, CREATE, TEMPORARY]}      direct rights on the database
      {"kind": "all_tables", "schema": s, "privs": [...]}               every table / view in the schema
      {"kind": "table", "schema": s, "name": t, "privs": [...]}         one table / view (after all_tables)
      {"kind": "functions", "schema": s, "execute": bool}               every function / procedure in the schema
      {"kind": "schema_create", "schema": s, "create": bool}            may create objects in the schema
      {"kind": "future_tables", "schema": s, "privs": [...]}            rights on tables the schema owner creates later
    """
    if not isinstance(changes, list):
        raise DbActionError("'changes' must be a list.")
    if len(changes) > MAX_CHANGES:
        raise DbActionError(f"Too many changes at once (at most {MAX_CHANGES}).")
    role = sql.Identifier(state["role"]["name"])
    db = state["database"]
    schemas = {s["name"]: s for s in state["schemas"]}
    tables = {(t["schema"], t["name"]): dict(t, direct=list(t["direct"])) for t in state["tables"]}
    by_schema: dict[str, list[dict]] = {}
    for t in tables.values():
        by_schema.setdefault(t["schema"], []).append(t)

    def schema_of(c) -> dict:
        name = c.get("schema")
        if not isinstance(name, str) or name not in schemas:
            raise DbActionError(f"Schema {name!r} does not exist in {db['name']} (any more).", "not_found")
        return schemas[name]

    kinds = {"database": [], "all_tables": [], "table": [], "functions": [], "schema_create": [], "future_tables": []}
    for c in changes:
        if not isinstance(c, dict) or c.get("kind") not in kinds:
            raise DbActionError(f"Unknown change: {c!r}.")
        kinds[c["kind"]].append(c)

    out_db: list[sql.Composable] = []
    out_schema: list[sql.Composable] = []
    out_tables: list[sql.Composable] = []
    out_seq: list[sql.Composable] = []
    out_func: list[sql.Composable] = []
    out_future: list[sql.Composable] = []
    touched: set[str] = set()
    granted_any = False
    exec_after: dict[str, bool] = {}
    create_after: dict[str, bool] = {}

    for c in kinds["database"]:
        want = set(_privs(c.get("privs"), DB_PRIVS))
        have = set(db["direct"])
        dbid = sql.Identifier(db["name"])
        if have - want:
            out_db.append(sql.SQL("REVOKE {} ON DATABASE {} FROM {}").format(_plist(_order(have - want, DB_PRIVS)), dbid, role))
        if want - have:
            out_db.append(sql.SQL("GRANT {} ON DATABASE {} TO {}").format(_plist(_order(want - have, DB_PRIVS)), dbid, role))
            granted_any = True

    for c in kinds["all_tables"]:
        s = schema_of(c)
        want = _privs(c.get("privs"))
        rows = by_schema.get(s["name"], [])
        if not rows:
            continue
        touched.add(s["name"])
        if any(t["is_owner"] for t in rows):
            # tables the role owns are left alone: an owner must not revoke its own rights by accident
            for t in rows:
                if not t["is_owner"]:
                    _table_diff(t, want, role, out_tables, out_seq)
                    t["direct"] = list(want)
            granted_any = granted_any or bool(want)
            continue
        have_any = set().union(*(set(t["direct"]) for t in rows))
        have_all = set.intersection(*(set(t["direct"]) for t in rows))
        revoke, grant = _order(have_any - set(want)), _order(set(want) - have_all)
        sid = sql.Identifier(s["name"])
        if revoke:
            out_tables.append(sql.SQL("REVOKE {} ON ALL TABLES IN SCHEMA {} FROM {}").format(_plist(revoke), sid, role))
        if grant:
            out_tables.append(sql.SQL("GRANT {} ON ALL TABLES IN SCHEMA {} TO {}").format(_plist(grant), sid, role))
            granted_any = True
        if s["sequences"]:
            if "INSERT" in grant:
                out_seq.append(sql.SQL("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA {} TO {}").format(sid, role))
            elif not want and have_any:
                out_seq.append(sql.SQL("REVOKE USAGE, SELECT ON ALL SEQUENCES IN SCHEMA {} FROM {}").format(sid, role))
        for t in rows:
            t["direct"] = list(want)

    for c in kinds["table"]:
        s = schema_of(c)
        name = c.get("name")
        t = tables.get((s["name"], name)) if isinstance(name, str) else None
        if t is None:
            raise DbActionError(f"Table {s['name']}.{name} does not exist (any more).", "not_found")
        if t["is_owner"]:
            continue   # the owner has every right on it already
        touched.add(s["name"])
        want = _privs(c.get("privs"))
        if _table_diff(t, want, role, out_tables, out_seq):
            granted_any = granted_any or bool(set(want) - set(t["direct"]))
        t["direct"] = list(want)

    for c in kinds["functions"]:
        s = schema_of(c)
        on = c.get("execute")
        if not isinstance(on, bool):
            raise DbActionError("'execute' must be true or false.")
        if not s["routines"]:
            continue
        touched.add(s["name"])
        exec_after[s["name"]] = on
        sid = sql.Identifier(s["name"])
        if on and s["routines_direct"] < s["routines"]:
            out_func.append(sql.SQL("GRANT EXECUTE ON ALL ROUTINES IN SCHEMA {} TO {}").format(sid, role))
            granted_any = True
        elif not on and s["routines_direct"]:
            out_func.append(sql.SQL("REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA {} FROM {}").format(sid, role))

    for c in kinds["schema_create"]:
        s = schema_of(c)
        on = c.get("create")
        if not isinstance(on, bool):
            raise DbActionError("'create' must be true or false.")
        if s["is_owner"]:
            continue
        touched.add(s["name"])
        create_after[s["name"]] = on
        has = "CREATE" in s["direct"]
        sid = sql.Identifier(s["name"])
        if on and not has:
            out_schema.append(sql.SQL("GRANT CREATE ON SCHEMA {} TO {}").format(sid, role))
            granted_any = True
        elif not on and has:
            out_schema.append(sql.SQL("REVOKE CREATE ON SCHEMA {} FROM {}").format(sid, role))

    future_after: dict[str, list[str]] = {}
    for c in kinds["future_tables"]:
        s = schema_of(c)
        want = _privs(c.get("privs"))
        have = set(s["future"])
        future_after[s["name"]] = want
        touched.add(s["name"])
        head = sql.SQL("ALTER DEFAULT PRIVILEGES FOR ROLE {} IN SCHEMA {} ").format(sql.Identifier(s["owner"]), sql.Identifier(s["name"]))
        if have - set(want):
            out_future.append(head + sql.SQL("REVOKE {} ON TABLES FROM {}").format(_plist(_order(have - set(want))), role))
        if set(want) - have:
            out_future.append(head + sql.SQL("GRANT {} ON TABLES TO {}").format(_plist(_order(set(want) - have)), role))
            granted_any = True

    # the schema itself: USAGE while anything inside is reachable, taken back when nothing is left
    usage: list[sql.Composable] = []
    for name in sorted(touched):
        s = schemas[name]
        if s["is_owner"]:
            continue
        rows = by_schema.get(name, [])
        anything = (any(t["direct"] for t in rows if not t["is_owner"])
                    or exec_after.get(name, s["routines_direct"] > 0)
                    or create_after.get(name, "CREATE" in s["direct"])
                    or bool(future_after.get(name, s["future"])))
        sid = sql.Identifier(name)
        if anything and not s["eff_usage"]:
            usage.append(sql.SQL("GRANT USAGE ON SCHEMA {} TO {}").format(sid, role))
        elif not anything and "USAGE" in s["direct"]:
            usage.append(sql.SQL("REVOKE USAGE ON SCHEMA {} FROM {}").format(sid, role))

    connect_stmt: list[sql.Composable] = []
    db_wanted = set(db["direct"]) if not kinds["database"] else set(_privs(kinds["database"][-1].get("privs"), DB_PRIVS))
    if granted_any and "CONNECT" not in db["effective"] and "CONNECT" not in db_wanted:
        connect_stmt.append(sql.SQL("GRANT CONNECT ON DATABASE {} TO {}").format(sql.Identifier(db["name"]), role))

    return out_db + connect_stmt + usage + out_schema + out_tables + out_seq + out_func + out_future


def _table_diff(t: dict, want: list[str], role, out: list, out_seq: list) -> bool:
    have = set(t["direct"])
    revoke, grant = _order(have - set(want)), _order(set(want) - have)
    name = _qn(t["schema"], t["name"])
    if revoke:
        out.append(sql.SQL("REVOKE {} ON TABLE {} FROM {}").format(_plist(revoke), name, role))
    if grant:
        out.append(sql.SQL("GRANT {} ON TABLE {} TO {}").format(_plist(grant), name, role))
    if "INSERT" in grant:
        for sch, seq in t.get("sequences") or []:
            out_seq.append(sql.SQL("GRANT USAGE, SELECT ON SEQUENCE {} TO {}").format(_qn(sch, seq), role))
    return bool(revoke or grant)


def preview_access(server: dict, dbname: str, role: str, changes) -> list[str]:
    conn = _open(server, dbname)
    try:
        stmts = build_access(_read(conn, role), changes)
        return [s.as_string(conn) + ";" for s in stmts]
    except EngineError:
        raise
    except psycopg.Error as e:
        raise EngineError(f"Could not prepare the SQL: {_primary(e)}") from e
    finally:
        conn.close()


def apply_access(server: dict, dbname: str, role: str, changes) -> dict:
    conn = _open(server, dbname)
    try:
        stmts = build_access(_read(conn, role), changes)
        if stmts:
            admin._run(conn, stmts, f"change the access of {role} in {dbname}")
    except EngineError:
        raise
    except psycopg.Error as e:
        raise EngineError(f"Could not change the access: {_primary(e)}") from e
    finally:
        conn.close()
    log.info("changed access of %s in %s on %s:%s (%d statements)", role, dbname, server.get("host"), server.get("port"), len(stmts))
    return {"role": role, "database": dbname, "statements": len(stmts)}


__all__ = ["read_access", "preview_access", "apply_access", "build_access", "TABLE_PRIVS", "DB_PRIVS"]


# ================================================================ group access by kind (decision 016)
#
# The Groups & access tab shows one multi-select of "kinds" of access for a group in one database, over one schema or
# all of them. Each kind is all / some / none of the objects in scope, as granted to the group directly. The UI sends
# only what it adds and removes; the server turns that into GRANT / REVOKE / ALTER … OWNER / ALTER DEFAULT PRIVILEGES.

KIND_TABLE = {"t_select": ("SELECT",), "t_insert": ("INSERT",), "t_update": ("UPDATE",), "t_delete": ("DELETE",),
              "t_truncate": ("TRUNCATE",), "t_refs": ("REFERENCES", "TRIGGER")}
KIND_DB = {"db_connect": "CONNECT", "db_temp": "TEMPORARY", "db_create": "CREATE"}
KIND_SERVER = {"srv_stats": "pg_read_all_stats", "srv_monitor": "pg_monitor", "srv_signal": "pg_signal_backend"}
KINDS = (*KIND_DB, *KIND_TABLE, "seq_use", "fn_exec", "schema_create", "own_all", *KIND_SERVER)
_SEQ_PRIVS = ("USAGE", "SELECT", "UPDATE")
_INSIDE = ("t_select", "t_insert", "t_update", "t_delete", "t_truncate", "t_refs", "seq_use", "fn_exec", "schema_create")
_REL_KEYWORD = {"r": "TABLE", "p": "TABLE", "v": "VIEW", "m": "MATERIALIZED VIEW", "f": "FOREIGN TABLE", "S": "SEQUENCE"}

_G_SCHEMAS = f"""
SELECT n.oid, n.nspname AS name, pg_catalog.pg_get_userbyid(n.nspowner) AS owner, n.nspowner = %(rid)s AS owned,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(n.nspacl,
                 pg_catalog.acldefault('n', n.nspowner))) a WHERE a.grantee = %(rid)s), '{{}}') AS direct,
       pg_catalog.has_schema_privilege(%(rid)s, n.oid, 'USAGE') AS eff_usage
FROM pg_catalog.pg_namespace n
WHERE {_SCHEMA_FILTER} AND (%(schema)s::text IS NULL OR n.nspname = %(schema)s)
ORDER BY n.nspname
"""

_G_RELS = """
SELECT n.nspname AS schema, c.relname AS name, c.relkind::text AS kind, c.relowner = %(rid)s AS owned,
       EXISTS (SELECT 1 FROM pg_catalog.pg_depend d WHERE d.classid = 'pg_catalog.pg_class'::regclass AND d.objid = c.oid
               AND d.deptype IN ('a', 'i')) AS linked,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(c.relacl,
                 pg_catalog.acldefault(CASE WHEN c.relkind = 'S' THEN 's' ELSE 'r' END::"char", c.relowner))) a
                 WHERE a.grantee = %(rid)s), '{}') AS direct
FROM pg_catalog.pg_class c JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f', 'S') AND n.oid = ANY(%(nsp)s)
  AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend e WHERE e.classid = 'pg_catalog.pg_class'::regclass
                  AND e.objid = c.oid AND e.deptype = 'e')
ORDER BY n.nspname, c.relname
"""

_G_ROUTINES = """
SELECT n.nspname AS schema, p.oid::regprocedure::text AS sig, p.proowner = %(rid)s AS owned,
       EXISTS (SELECT 1 FROM pg_catalog.aclexplode(COALESCE(p.proacl, pg_catalog.acldefault('f', p.proowner))) a
               WHERE a.grantee = %(rid)s AND a.privilege_type = 'EXECUTE') AS can_exec
FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
WHERE p.prokind IN ('f', 'p') AND n.oid = ANY(%(nsp)s)
  AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend e WHERE e.classid = 'pg_catalog.pg_proc'::regclass
                  AND e.objid = p.oid AND e.deptype = 'e')
ORDER BY 1, 2
"""

_G_DEFAULTS = """
SELECT pg_catalog.pg_get_userbyid(da.defaclrole) AS creator, n.nspname AS schema, da.defaclobjtype::text AS objtype,
       array_agg(a.privilege_type::text) AS privs
FROM pg_catalog.pg_default_acl da JOIN pg_catalog.pg_namespace n ON n.oid = da.defaclnamespace,
     pg_catalog.aclexplode(da.defaclacl) a
WHERE n.oid = ANY(%(nsp)s) AND a.grantee = %(rid)s AND da.defaclobjtype IN ('r', 'S', 'f')
GROUP BY 1, 2, 3
"""

_G_MISC = """
SELECT pg_catalog.current_database() AS database, current_user AS login,
       pg_catalog.pg_get_userbyid(d.datdba) AS db_owner, d.datdba = %(rid)s AS db_owned,
       COALESCE((SELECT array_agg(a.privilege_type::text) FROM pg_catalog.aclexplode(COALESCE(d.datacl,
                 pg_catalog.acldefault('d', d.datdba))) a WHERE a.grantee = %(rid)s), '{}') AS db_direct,
       pg_catalog.has_database_privilege(%(rid)s, d.oid, 'CONNECT') AS eff_connect,
       COALESCE((SELECT array_agg(b.rolname::text) FROM pg_catalog.pg_auth_members m JOIN pg_catalog.pg_roles b ON b.oid = m.roleid
                 WHERE m.member = %(rid)s AND b.rolname IN ('pg_read_all_stats', 'pg_monitor', 'pg_signal_backend')), '{}') AS server_roles
FROM pg_catalog.pg_database d WHERE d.datname = pg_catalog.current_database()
"""


def _group_state(conn: psycopg.Connection, role: str, schema: str | None) -> dict:
    role = check_name(role, "role name")
    if schema is not None:
        schema = check_name(schema, "schema name")
    with conn.cursor(row_factory=dict_row) as cur:
        r = cur.execute(_ROLE_SQL, (role,)).fetchone()
        if r is None:
            raise DbActionError(f"Role {role} does not exist.", "not_found")
        rid = r.pop("oid")
        schemas = cur.execute(_G_SCHEMAS, {"rid": rid, "schema": schema}).fetchall()
        if schema is not None and not schemas:
            raise DbActionError(f"Schema {schema} does not exist in this database.", "not_found")
        p = {"rid": rid, "nsp": [s["oid"] for s in schemas]}
        rels = cur.execute(_G_RELS, p).fetchall()
        routines = cur.execute(_G_ROUTINES, p).fetchall()
        defaults = cur.execute(_G_DEFAULTS, p).fetchall()
        misc = cur.execute(_G_MISC, {"rid": rid}).fetchone()
    for s in schemas:
        s.pop("oid")
    creators = list(dict.fromkeys([misc["login"], *(s["owner"] for s in schemas)]))
    creators = [c for c in creators if c != role]
    return {"role": r, "schema": schema, "schemas": schemas, "tables": [x for x in rels if x["kind"] != "S"],
            "sequences": [x for x in rels if x["kind"] == "S"], "routines": routines, "defaults": defaults,
            "misc": misc, "creators": creators}


def _kind_status(st: dict) -> dict:
    tables = [t for t in st["tables"] if not t["owned"]]
    seqs = [s for s in st["sequences"] if not s["owned"]]
    fns = [f for f in st["routines"] if not f["owned"]]
    schemas = [s for s in st["schemas"] if not s["owned"]]
    misc = st["misc"]
    out = {}

    def put(kind, have, total, owner=False):
        state = "owner" if owner else "na" if total == 0 else "all" if have == total else "none" if have == 0 else "some"
        out[kind] = {"state": state, "have": have, "total": total}

    for k, privs in KIND_TABLE.items():
        put(k, sum(all(p in t["direct"] for p in privs) for t in tables), len(tables), owner=bool(st["tables"]) and not tables)
    put("seq_use", sum("USAGE" in s["direct"] for s in seqs), len(seqs), owner=bool(st["sequences"]) and not seqs)
    put("fn_exec", sum(f["can_exec"] for f in fns), len(fns), owner=bool(st["routines"]) and not fns)
    put("schema_create", sum("CREATE" in s["direct"] for s in schemas), len(schemas), owner=bool(st["schemas"]) and not schemas)
    own = [*st["tables"], *[s for s in st["sequences"] if not s["linked"]], *st["routines"]]
    put("own_all", sum(o["owned"] for o in own), len(own))
    for k, priv in KIND_DB.items():
        put(k, int(priv in misc["db_direct"]), 1, owner=misc["db_owned"])
    for k, name in KIND_SERVER.items():
        put(k, int(name in misc["server_roles"]), 1)
    return out


def read_group_access(server: dict, dbname: str, role: str, schema: str | None = None) -> dict:
    """Each kind of access of `role` in `dbname` (one schema or all): all / some / none, granted directly."""
    conn = _open(server, dbname)
    try:
        caps = admin._caps(conn)
        st = _group_state(conn, role, schema)
    except EngineError:
        raise
    except psycopg.Error as e:
        raise EngineError(f"Could not read the access rights: {_primary(e)}") from e
    finally:
        conn.close()
    return {"role": st["role"], "database": st["misc"]["database"], "schema": schema,
            "schemas": [s["name"] for s in st["schemas"]], "kinds": _kind_status(st), "future": bool(st["defaults"]),
            "creators": st["creators"], "counts": {"tables": len(st["tables"]), "sequences": len(st["sequences"]),
                                                   "routines": len(st["routines"])},
            "capabilities": caps}


def _kinds(value, what) -> list[str]:
    if value is None:
        return []
    if not isinstance(value, list) or not all(isinstance(k, str) for k in value):
        raise DbActionError(f"'{what}' must be a list of access kinds.")
    bad = [k for k in value if k not in KINDS]
    if bad:
        raise DbActionError(f"Unknown access kind {bad[0]!r}.")
    return list(dict.fromkeys(value))


def build_group_access(st: dict, add, remove, future) -> list[sql.Composable]:
    """Statements for adding / removing kinds of access (see `KINDS`) and for access to objects created later."""
    add, remove = _kinds(add, "add"), _kinds(remove, "remove")
    if set(add) & set(remove):
        raise DbActionError("The same access cannot be added and removed at once.")
    if future is not None and not isinstance(future, bool):
        raise DbActionError("'future' must be true or false.")
    status = _kind_status(st)
    role = sql.Identifier(st["role"]["name"])
    misc = st["misc"]
    db = sql.Identifier(misc["database"])
    after = ({k for k, v in status.items() if v["state"] in ("all", "some")} - set(remove)) | set(add)
    by_schema = {s["name"]: s for s in st["schemas"]}
    tables_in = {name: [t for t in st["tables"] if t["schema"] == name] for name in by_schema}
    seqs_in = {name: [q for q in st["sequences"] if q["schema"] == name] for name in by_schema}
    fns_in = {name: [f for f in st["routines"] if f["schema"] == name] for name in by_schema}

    out_db, out_usage, out_create, out_owner, out_tables, out_seq, out_fn, out_future, out_srv = ([] for _ in range(9))

    for k, priv in KIND_DB.items():
        if misc["db_owned"]:
            continue
        has = priv in misc["db_direct"]
        if k in add and not has:
            out_db.append(sql.SQL("GRANT {} ON DATABASE {} TO {}").format(sql.SQL(priv), db, role))
        elif k in remove and has:
            out_db.append(sql.SQL("REVOKE {} ON DATABASE {} FROM {}").format(sql.SQL(priv), db, role))
    inside_added = any(k in add for k in (*_INSIDE, "own_all"))
    if inside_added and not misc["eff_connect"] and "db_connect" not in add and "db_connect" not in remove:
        out_db.append(sql.SQL("GRANT CONNECT ON DATABASE {} TO {}").format(db, role))

    for k, name in KIND_SERVER.items():
        has = name in misc["server_roles"]
        if k in add and not has:
            out_srv.append(sql.SQL("GRANT {} TO {}").format(sql.Identifier(name), role))
        elif k in remove and has:
            out_srv.append(sql.SQL("REVOKE {} FROM {}").format(sql.Identifier(name), role))

    def ref(obj) -> sql.Composable:
        return sql.SQL("{}.{}").format(sql.Identifier(obj["schema"]), sql.Identifier(obj["name"]))

    for name, s in by_schema.items():
        sid = sql.Identifier(name)
        tabs, seqs, fns = tables_in[name], seqs_in[name], fns_in[name]
        # tables
        grant = _order({p for k in add if k in KIND_TABLE for p in KIND_TABLE[k]})
        revoke = _order({p for k in remove if k in KIND_TABLE for p in KIND_TABLE[k]})
        if tabs and grant:
            out_tables.append(sql.SQL("GRANT {} ON ALL TABLES IN SCHEMA {} TO {}").format(_plist(grant), sid, role))
        if tabs and revoke:
            if any(t["owned"] for t in tabs):   # never take an owner's own rights away
                for t in tabs:
                    held = _order(set(revoke) & set(t["direct"]))
                    if not t["owned"] and held:
                        out_tables.append(sql.SQL("REVOKE {} ON TABLE {} FROM {}").format(_plist(held), ref(t), role))
            else:
                out_tables.append(sql.SQL("REVOKE {} ON ALL TABLES IN SCHEMA {} FROM {}").format(_plist(revoke), sid, role))
        # sequences
        if seqs and "seq_use" in add:
            out_seq.append(sql.SQL("GRANT USAGE, SELECT, UPDATE ON ALL SEQUENCES IN SCHEMA {} TO {}").format(sid, role))
        if seqs and "seq_use" in remove:
            if any(q["owned"] for q in seqs):
                for q in seqs:
                    if not q["owned"] and q["direct"]:
                        out_seq.append(sql.SQL("REVOKE ALL ON SEQUENCE {} FROM {}").format(ref(q), role))
            else:
                out_seq.append(sql.SQL("REVOKE ALL ON ALL SEQUENCES IN SCHEMA {} FROM {}").format(sid, role))
        # functions
        if fns and "fn_exec" in add:
            out_fn.append(sql.SQL("GRANT EXECUTE ON ALL ROUTINES IN SCHEMA {} TO {}").format(sid, role))
        if fns and "fn_exec" in remove:
            if any(f["owned"] for f in fns):
                for f in fns:
                    if not f["owned"] and f["can_exec"]:
                        out_fn.append(sql.SQL("REVOKE EXECUTE ON ROUTINE {} FROM {}").format(sql.SQL(f["sig"]), role))
            else:
                out_fn.append(sql.SQL("REVOKE EXECUTE ON ALL ROUTINES IN SCHEMA {} FROM {}").format(sid, role))
        # the schema itself
        if not s["owned"]:
            if "schema_create" in add and "CREATE" not in s["direct"]:
                out_create.append(sql.SQL("GRANT CREATE ON SCHEMA {} TO {}").format(sid, role))
            elif "schema_create" in remove and "CREATE" in s["direct"]:
                out_create.append(sql.SQL("REVOKE CREATE ON SCHEMA {} FROM {}").format(sid, role))
            needs = bool(after & set(_INSIDE))
            if needs and not s["eff_usage"]:
                out_usage.append(sql.SQL("GRANT USAGE ON SCHEMA {} TO {}").format(sid, role))
            elif not needs and "USAGE" in s["direct"] and any(k in remove for k in _INSIDE):
                out_usage.append(sql.SQL("REVOKE USAGE ON SCHEMA {} FROM {}").format(sid, role))
        # ownership: everything in the schema to the role, or back to the schema's owner
        if "own_all" in add or "own_all" in remove:
            giving = "own_all" in add
            target = role if giving else sql.Identifier(s["owner"] if s["owner"] != st["role"]["name"] else misc["login"])
            objs = [*tabs, *[q for q in seqs if not q["linked"]]]
            for o in objs:
                if o["owned"] != giving:
                    out_owner.append(sql.SQL("ALTER {} {} OWNER TO {}").format(sql.SQL(_REL_KEYWORD[o["kind"]]), ref(o), target))
            for f in fns:
                if f["owned"] != giving:
                    out_owner.append(sql.SQL("ALTER ROUTINE {} OWNER TO {}").format(sql.SQL(f["sig"]), target))

    # objects created later: ALTER DEFAULT PRIVILEGES for each creator in each schema, diffed
    want_future = bool(st["defaults"]) if future is None else future
    have = {(d["creator"], d["schema"], d["objtype"]): set(d["privs"]) for d in st["defaults"]}
    want_by_type = {"r": set(_order({p for k in after if k in KIND_TABLE for p in KIND_TABLE[k]})) if want_future else set(),
                    "S": set(_SEQ_PRIVS) if want_future and "seq_use" in after else set(),
                    "f": {"EXECUTE"} if want_future and "fn_exec" in after else set()}
    word = {"r": "TABLES", "S": "SEQUENCES", "f": "FUNCTIONS"}
    order = {"r": TABLE_PRIVS, "S": _SEQ_PRIVS, "f": ("EXECUTE",)}
    keys = {(c, n) for c in st["creators"] for n in by_schema} | {(c, n) for c, n, _ in have}
    for creator, name in sorted(keys):
        head = sql.SQL("ALTER DEFAULT PRIVILEGES FOR ROLE {} IN SCHEMA {} ").format(sql.Identifier(creator), sql.Identifier(name))
        for t in ("r", "S", "f"):
            cur = have.get((creator, name, t), set())
            want = want_by_type[t] if creator in st["creators"] else set()
            if cur - want:
                out_future.append(head + sql.SQL("REVOKE {} ON {} FROM {}").format(_plist(_order(cur - want, order[t])), sql.SQL(word[t]), role))
            if want - cur:
                out_future.append(head + sql.SQL("GRANT {} ON {} TO {}").format(_plist(_order(want - cur, order[t])), sql.SQL(word[t]), role))

    return out_db + out_usage + out_create + out_owner + out_tables + out_seq + out_fn + out_future + out_srv


def _group_run(server, dbname, role, schema, add, remove, future, *, apply: bool):
    conn = _open(server, dbname)
    try:
        stmts = build_group_access(_group_state(conn, role, schema), add, remove, future)
        if apply and stmts:
            admin._run(conn, stmts, f"change the access of {role} in {dbname}")
        return [s.as_string(conn) + ";" for s in stmts]
    except EngineError:
        raise
    except psycopg.Error as e:
        raise EngineError(f"Could not change the access: {_primary(e)}") from e
    finally:
        conn.close()


def preview_group_access(server: dict, dbname: str, role: str, schema, add, remove, future) -> list[str]:
    return _group_run(server, dbname, role, schema, add, remove, future, apply=False)


def apply_group_access(server: dict, dbname: str, role: str, schema, add, remove, future) -> dict:
    done = _group_run(server, dbname, role, schema, add, remove, future, apply=True)
    log.info("changed access of %s in %s on %s:%s (%d statements)", role, dbname, server.get("host"), server.get("port"), len(done))
    return {"role": role, "database": dbname, "statements": len(done)}


# ================================================================ overview (decision 016)

_OVERVIEW_SQL = f"""
WITH nsp AS (SELECT n.oid FROM pg_catalog.pg_namespace n WHERE {_SCHEMA_FILTER}),
     rel AS (SELECT c.oid, c.relowner FROM pg_catalog.pg_class c WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f')
               AND c.relnamespace IN (SELECT oid FROM nsp) OFFSET 0),
     seq AS (SELECT c.oid, c.relkind FROM pg_catalog.pg_class c WHERE c.relkind = 'S' AND c.relnamespace IN (SELECT oid FROM nsp)
               OFFSET 0),
     fn AS (SELECT p.oid FROM pg_catalog.pg_proc p WHERE p.prokind IN ('f', 'p') AND p.pronamespace IN (SELECT oid FROM nsp)
              AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend e WHERE e.classid = 'pg_catalog.pg_proc'::regclass
                              AND e.objid = p.oid AND e.deptype = 'e') OFFSET 0)
SELECT r.rolname AS name, r.rolcanlogin AS login, r.rolsuper AS superuser, CASE WHEN pg_catalog.isfinite(r.rolvaliduntil) THEN r.rolvaliduntil END AS valid_until,
       pg_catalog.has_database_privilege(r.oid, pg_catalog.current_database(), 'CONNECT') AS db_connect,
       pg_catalog.has_database_privilege(r.oid, pg_catalog.current_database(), 'TEMPORARY') AS db_temp,
       pg_catalog.has_database_privilege(r.oid, pg_catalog.current_database(), 'CREATE') AS db_create,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'SELECT'))::int AS t_select,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'INSERT'))::int AS t_insert,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'UPDATE'))::int AS t_update,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'DELETE'))::int AS t_delete,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'TRUNCATE'))::int AS t_truncate,
       (SELECT count(*) FROM rel WHERE pg_catalog.has_table_privilege(r.oid, rel.oid, 'REFERENCES')
                                   AND pg_catalog.has_table_privilege(r.oid, rel.oid, 'TRIGGER'))::int AS t_refs,
       (SELECT count(*) FROM seq WHERE CASE WHEN seq.relkind = 'S' THEN pg_catalog.has_sequence_privilege(r.oid, seq.oid, 'USAGE') END)::int AS seq_use,
       (SELECT count(*) FROM fn WHERE pg_catalog.has_function_privilege(r.oid, fn.oid, 'EXECUTE'))::int AS fn_exec,
       (SELECT count(*) FROM nsp WHERE pg_catalog.has_schema_privilege(r.oid, nsp.oid, 'CREATE'))::int AS schema_create,
       (SELECT count(*) FROM rel WHERE pg_catalog.pg_has_role(r.oid, rel.relowner, 'USAGE'))::int AS own_all,
       pg_catalog.pg_has_role(r.oid, 'pg_read_all_stats', 'USAGE') AS srv_stats,
       pg_catalog.pg_has_role(r.oid, 'pg_monitor', 'USAGE') AS srv_monitor,
       pg_catalog.pg_has_role(r.oid, 'pg_signal_backend', 'USAGE') AS srv_signal,
       COALESCE((SELECT json_agg(b.rolname ORDER BY b.rolname) FROM pg_catalog.pg_auth_members m
                 JOIN pg_catalog.pg_roles b ON b.oid = m.roleid WHERE m.member = r.oid AND b.rolname !~ '^pg_'), '[]') AS groups,
       COALESCE((SELECT json_agg(u.rolname ORDER BY u.rolname) FROM pg_catalog.pg_auth_members m
                 JOIN pg_catalog.pg_roles u ON u.oid = m.member WHERE m.roleid = r.oid), '[]') AS members
FROM pg_catalog.pg_roles r
WHERE r.rolname !~ '^pg_'
ORDER BY r.rolcanlogin DESC, r.rolname
"""

_OVERVIEW_TOTALS = f"""
WITH nsp AS (SELECT n.oid FROM pg_catalog.pg_namespace n WHERE {_SCHEMA_FILTER})
SELECT (SELECT count(*) FROM pg_catalog.pg_class c WHERE c.relkind IN ('r', 'p', 'v', 'm', 'f') AND c.relnamespace IN (SELECT oid FROM nsp))::int AS tables,
       (SELECT count(*) FROM pg_catalog.pg_class c WHERE c.relkind = 'S' AND c.relnamespace IN (SELECT oid FROM nsp))::int AS sequences,
       (SELECT count(*) FROM pg_catalog.pg_proc p WHERE p.prokind IN ('f', 'p') AND p.pronamespace IN (SELECT oid FROM nsp)
          AND NOT EXISTS (SELECT 1 FROM pg_catalog.pg_depend e WHERE e.classid = 'pg_catalog.pg_proc'::regclass
                          AND e.objid = p.oid AND e.deptype = 'e'))::int AS routines,
       (SELECT count(*) FROM nsp)::int AS schemas
"""


def overview(server: dict, dbname: str) -> dict:
    """Every role's effective access in `dbname` (through groups, PUBLIC and ownership) with its groups and members."""
    conn = _open(server, dbname)
    try:
        with conn.cursor(row_factory=dict_row) as cur:
            totals = cur.execute(_OVERVIEW_TOTALS).fetchone()
            roles = cur.execute(_OVERVIEW_SQL).fetchall()
    except psycopg.Error as e:
        raise EngineError(f"Could not read the overview: {_primary(e)}") from e
    finally:
        conn.close()
    for r in roles:
        vu = r["valid_until"]
        r["valid_until"] = None if vu is None or vu.year >= 9999 else vu.isoformat()
    return {"database": dbname, "totals": totals, "roles": roles}


__all__ += ["read_group_access", "preview_group_access", "apply_group_access", "build_group_access", "overview", "KINDS"]
