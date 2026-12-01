# 016 — Admin in four simple tabs: Groups & access, Users, Membership, Overview

_Date: 2026-12-01 · Status: **released in v0.15.0** (user tried it and approved 2026-12-01). Replaces the Users / Groups / Access tabs of 015
(their table-by-table editor stays as "Table by table" from a group). Plan drawn and approved ("go") 2026-12-01._

1. **Groups & access.** Create a group by name. Select it, pick a database and a schema (or all schemas) and choose its
   access in one multi-select: Database (connect, temporary tables, create schemas), Tables & views (read, add, edit,
   delete rows, empty tables, foreign keys & triggers), Sequences & functions (use sequences, run functions),
   Structure (create tables & functions, own everything), Server (pg_read_all_stats, pg_monitor, pg_signal_backend).
   Each kind shows all / some (n of m, amber) / none as granted to the group directly; quick picks (Read only, Read &
   write, Support, Admin) only tick boxes; "Own everything" asks for the group name. "Also for tables, sequences and
   functions created later" sets ALTER DEFAULT PRIVILEGES for the login and the schema owners. Confirm shows plain
   lines with the SQL (copyable) behind a click; one transaction.
2. **Wanted changes, diffed on the server** (`engine/access.py`: `read_group_access`, `build_group_access`). The UI sends
   only kinds added and removed. Added automatically: CONNECT when the group cannot connect, USAGE on each schema while
   anything inside is granted (revoked when nothing is left). Tables / sequences / functions the group owns are never
   revoked from it (per-object REVOKE instead of ON ALL). Ownership moves tables, views, materialized and foreign
   tables, standalone sequences and functions (not extension members; serial / identity sequences follow their table);
   unticking gives them back to the schema owner.
3. **Users**: create with a password (Generate, Copy), Change password (with expiry) per row; rename, limits and
   special permissions under the row's menu; delete. No groups or access on this tab.
4. **Membership**: users × groups grid (optionally groups as rows too, for groups inside groups); changed rows turn
   blue; Save shows the GRANT / REVOKE list and runs it in one transaction (`admin.build_memberships`).
5. **Overview**: per database, every user (or group) with its groups (and the chain above them) and effective access
   from has_*_privilege (groups, PUBLIC, ownership); partial coverage in amber with n/m; each chip's tooltip names the
   groups it comes from; Export CSV.
6. **Fix:** a password expiry of `infinity` (what PostgreSQL stores for "never", and what the app itself writes when
   the expiry is cleared) made "list the roles" fail ("timestamp too large"). Both queries now read it as NULL with
   `isfinite`; a test sets 'infinity' and lists the roles.
7. The Admin tab's CSS moved from `index.html` into `admin.js` (the page has a 150 KB budget).
8. Tests: `tests/test_access.py` (kind status, statement building both ways, ownership, memberships, and against
   PostgreSQL: grant through a group and log in as a member, default privileges for a table created later, overview,
   infinity expiry, API routes).
