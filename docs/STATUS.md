# PG Backup Studio — Project Status

_Last updated: 2026-11-23_

Spec: `.claude/commands/pg-backup-studio.md` · Design: `docs/ARCHITECTURE.md` · Decisions:
`docs/decisions/` · Tests: `docs/QA_REPORT.md`

## ▶ Resume here (next action)
**Step 6 — UI: BUILT, waiting for the click-through.** `static/index.html` (about 139 KB, no libraries) and
`tests/test_step6_ui.py` (11 static checks, passing). Next: the user runs `python app.py`, opens
http://127.0.0.1:8000 and goes through ARCHITECTURE §13.7 items 4–12 (the Chrome extension was not connected,
so Claude could not click through it). Then mark Step 6 done and start Step 7.

**Added 2026-12-22 (user request), v0.19.0:** Export… / Import… of the backup selection (mode, schemas, table options) as a
`.json` file, in `static/backup.js`. Tables match by schema and name. Tests: `tests/test_selection_export.py` (Node.js).

**Added 2026-10-28 (user request, built directly):**
- Backup panel lists **every table** (no "large tables only" default): 100 per page, filter, show All / Large /
  Not full, sort by size or name, tick tables (or "select all matching") and set Full / Latest N / Schema only
  for all of them at once.
- **Functions only** backup mode: one `.sql` file per function or procedure in a new folder
  `<db>_functions_YYYYMMDD_HHMMSS`; a repeated name (overloads, same name in two schemas, compared
  case-insensitively) keeps the plain name first, then `name1.sql`, `name2.sql`. Code: `engine/functions.py`.
  History can open and delete the folder; it is not offered as a restore source (each file can be restored
  on its own with "File on this PC"). Tests: `tests/test_functions_backup.py` (4 need PostgreSQL).

**Step 8 — SQL workspace: 8a, 8b, 8c clicked through by the user (2026-10-28); part 8d BUILT (2026-10-28); full suite
with PostgreSQL passed on the user's machine 2026-10-29 (546 passed, 1 skipped); 8d click-through pending.** 8a console, 8b explorer / table viewer / DDL, 8c grid tools and the
editable grid, 8d EXPLAIN / EXPLAIN ANALYZE plan view (ANALYZE always rolled back) and the SQL formatter.
Design: ARCHITECTURE §14 (§14.6 8b, §14.7 8c, §14.8 8d), decision 009. Tests: `tests/test_step8_*.py` (need
PostgreSQL). Next: the user runs the full suite and the §14.8 click-through; then Step 8 is done. Still open from
before: Step 6 click-through, Step 7 (end-to-end tests, README, push to git when the user asks).

**Step 9 — desktop app BUILT (2026-10-29), click-through pending.** Native window (pywebview) around the same
app, random port + per-launch secret cookie, data in %APPDATA%\PG Backup Studio when installed (Settings → App data →
Import… brings the old data over), Browse… for the backup folder, one instance, close asks when work is running.
`build_desktop.bat` → `dist\installer\PG Backup Studio Setup 0.9.0.exe` (Inno Setup, per-user, no admin). Design:
ARCHITECTURE §15, decision 010. Tests: `tests/test_step9_desktop.py`. Next: the user installs it and does the
§15.4 click-through. Released as v0.9.0 on GitHub (2026-10-29).

**Added 2026-10-29 (user request):** Add / Edit server has a "Connection link" field; pasting
`postgresql://user:pw@host:port/db?sslmode=…`, a JDBC URL or `host=… dbname=…` fills host, port, user, password,
SSL mode and maintenance database (`parseConnLink` in `static/index.html`; the link itself is not saved). Released as v0.9.1.

**Fixed 2026-10-29 (not released):** Backup → table list kept jumping to the top when a row's option was changed;
the list now keeps its scroll position (`tablesCard` / `drawBackup`).

**Added 2026-10-29 (user request, not released):** the backup table list moved to `static/backup.js` (served at
`/ws/backup.js`, in `WORKSPACE_SCRIPTS`) and got a **List / Grid** switch (remembered per browser). Grid shows cards
grouped by size ranges fitted to the database's tables (`sizeBounds`: up to 10 groups with about the same number
of tables each, cut at round sizes such as 1.5 / 2 / 2.5 / 3 / 4 / 5 / 6 / 7.5 / 10 × KB, MB, GB); largest range
first, each range sorted by the Sort choice (largest first / by name); filter, show, paging, bulk options and a
"Select group" button work in both views.

**Changed 2026-10-29 (user request, not released):** Restore → step 2 is now "Restore to": a **Server** list (any
saved server, not only the one in the URL; `state.restore.tsid`, its databases loaded on change with the usual
password prompt), then **New database** or **Existing database**; "Drop and recreate" became a checkbox under
Existing (still asks to type the name). The API already took any `server_id`. `static/index.html` is about 146.3 of
150 KiB.

**Fixed 2026-11-17 (user report), v0.9.2:** the installed app showed a blank window on a PC where Edge WebView2
cannot start (`0x8007139F` in `desktop.log`; a minimal pywebview window fails the same way there, Teams' WebView2
works). `desktop.py` now watches the `pywebview` logger for "WebView2 initialization failed" (pywebview has no
failure callback), closes the blank window, opens the same `/launch/<token>` URL in the default browser and keeps
running behind a "click OK to quit" box (asks first when work is running); Browse… says to type the path. Tests in
`tests/test_step9_desktop.py`. Installer `PG Backup Studio Setup 0.9.2.exe` built 2026-11-17 and includes the
"not released" items above; released as v0.9.2 on GitHub (2026-11-17).

**Changed / added 2026-11-17 (user requests), v0.9.3:** (1) browser mode no longer shows a "click OK to quit" box:
a tray icon (WinForms `NotifyIcon` through pythonnet, no new dependency) opens the app in the browser on click and
has Open / Quit; only Quit stops the app (asks first while work is running), closing the tab does not; a second
launch sets the named event `Local\PGBackupStudio.OpenInBrowser` and the running app reopens its tab
(`run_tray`, `listen_for_second_launch`, `signal_running_instance` in `desktop.py`). (2) Settings → Servers →
Export… / Import…: a `.json` file of chosen servers (format `pg-backup-studio/servers`, version 1; passwords only
when ticked), imported on another PC with the Add-server checks, skipping servers already saved (same host, port,
user, maintenance database) and renaming name clashes to "<name> (2)" (`Store.export_servers` /
`import_servers`, `POST /api/servers/export|import`, `static/servers.js`). (3) The desktop window now allows
downloads (`webview.settings["ALLOW_DOWNLOADS"]`), so server export and the grid's CSV/JSON/… exports get a Save
dialog instead of being cancelled. Tests: `tests/test_server_export.py`, `tests/test_step9_desktop.py`.

**Added 2026-11-17 (user request), v0.9.4:** removing a saved server is easy to find: a **Remove** button next to
**Edit server** in the page header, a right-click menu on sidebar servers (Edit server / Remove server), and the Edit
dialog's button renamed "Remove server" (shared `removeServer` / `serverContextMenu` in `static/servers.js`).
`DELETE /api/servers/<id>` now refuses (409) while a backup/restore runs on that server (`jobs_using(sid)` with any
database) and closes the server's query sessions. Tests: `tests/test_server_remove.py`.

**Added 2026-11-17 (user request, approved after review), v0.10.0:**
per-server **Admin** tab with Sessions (stale detection, cancel / end) and Roles & users (create / edit / drop,
SCRAM passwords made in the app, memberships). Design: decision 011. Tests: `tests/test_admin.py` (19, passed against
the user's local PostgreSQL 18.6) plus a headless-Edge run of the whole panel. Merged to main and released as
v0.10.0.

**Added 2026-11-17 (user request), v0.11.0:** macOS and Linux builds (decision 012): macOS `.dmg` per architecture
with the native window; Linux in browser mode (page Quit button) as AppImage, .deb, .rpm and .tar.gz for x86_64 and
aarch64, built on Rocky Linux 8 (glibc 2.28) and install-tested on 16 distribution images. Built and attached by
`.github/workflows/build-mac-linux.yml` when a release is published; Windows still via `build_desktop.bat`.
`desktop.py --selftest` checks a build. Single instance + reopen on macOS / Linux via app.lock / app.sock.

**Added 2026-11-19 (user request, approved after trying it), v0.13.0:** Retry for a failed / cancelled /
interrupted backup or restore (Activity + History, works after a restart; a restore retry asks drop-and-recreate or
restore-as-is), TCP keepalives so a dropped network fails a job within ~90 s instead of hanging, and native folder /
file dialogs in browser mode (`native_dialogs.py`), including Browse… for Restore → File on this PC. A new default backup folder in Settings now replaces the folder
each database remembered. Decision 014.

**Added 2026-12-07 (user request), v0.16.0:** Backup → "Back up everything this login can read". Permission
problems no longer have to block: tables the login cannot read (no SELECT, row-level security, or a schema without
USAGE) are saved as structure only, unreadable sequences without their value; everything else is backed up in full,
the file is marked partial and each reduced object is a warning. Option `skip_unreadable` (check API, backup options,
saved per database); `precheck.resolve_unreadable`.

**Added 2026-12-09 (user request), v0.18.0:** The backup table list has a page-size dropdown (10, 25, 50, 100, 200, 500,
1000; default 100, remembered per browser), filters for Full only / Latest N only / Schema only, and a selection
summary: a count per data option (click to filter) and the table names under each option.

**Added 2026-12-08 (user request), v0.17.0:** Pause / Resume for running backups and restores, taking effect only
between components ("will pause after X", Cancel pause). A checklist of finished components so a halted backup or
restore (network, PC shutdown, app closed) can be resumed: a restore's unfinished component is rolled back by the
server, a backup's `.part` file is cut back to its last checkpoint. New tab icon and launch splash screen.
Decisions 017 and 018.

**Fixed 2026-12-01 (user report), v0.15.1:** Admin → Overview failed with "… is not a sequence" on some servers
(the planner ran the sequence check on an index); the check is now guarded. Decision 016.

**Added 2026-12-01 (user request, approved after trying it), v0.15.0:** Admin in four simple tabs — Groups & access
(create a group, pick everything it may do from one multi-select dropdown, Confirm), Users (create, set and change
passwords), Membership (tick users into groups) and Overview (which user has which groups and what access, CSV);
Sessions unchanged, the old table-by-table editor stays as "Table by table". Fixed "timestamp too large: infinity"
when a role's expiry was cleared. Decision 016. Tests: `tests/test_access.py`.

**Added 2026-11-22 (user request), v0.14.0:** simpler Admin tab — Users · Groups · Access · Sessions. Short user and
group forms (groups and members as chips, the rest under "More options"); Access picks a user or group and a database
and sets per schema (or per table) No access / Read only / Read & write / Read, write & delete / Full control / Custom
from a dropdown, plus run functions, create tables, tables created later and database rights; schema USAGE, CONNECT
and serial sequences are added automatically. `engine/access.py`, decision 015.
Tests: `tests/test_retry.py`.

**Added 2026-11-17 (user request, approved after trying it), v0.12.0:** Transfer tab
(decision 013): copy a table's rows into a table of another database on any saved server; compare → direct
(identical columns) / column mapping (different) / create table (missing); add, skip existing or delete first;
optional read-only row filter; or a query's result as the source (SQL workspace → Transfer rows…); SQL review; one target transaction; a `transfer` job in Activity and History.
Code `engine/transfer.py`, `static/transfer.js`; tests `tests/test_transfer.py` (21, need PostgreSQL).

**Planned, not started:** faster, self-adjusting backups (background priority, writer thread, compression level,
"Auto" speed, opt-in parallel workers within a connection budget). See `docs/PLAN_backup_speed.md`.

How to start a new session (PowerShell, in this folder):
```
$env:PGPASSWORD = '<postgres password>'
claude --agent project-lead
```
The lead reads the spec + this file and continues from "Resume here". `claude --continue` reopens
the previous conversation instead.

## Overall progress (estimate, 2026-10-27)
**About 77% done by effort** (6 of 8 steps finished = 75% by step count).

| # | Step | Weight | Status |
|---|---|---|---|
| 0 | Project setup | 5% | ✅ Done |
| 1 | Backup + restore engine | 30% | ✅ Done |
| 2 | Pre-check, safety, partial backups | 15% | ✅ Done |
| 3 | Storage and jobs | 10% | ✅ Done |
| 4 | Database management | 7% | ✅ Done |
| 5 | JSON API | 10% | ✅ Done |
| 6 | UI | 15% | 🔨 Built, click-through pending |
| 7 | End-to-end + README | 8% | ⏳ |

The engine (Steps 1–2) was the hardest and riskiest part. The remaining steps are standard app
work, but the app can't be used from a browser until Step 6. Update this table when each step
closes.

## Decisions from the user
- Code lives directly in this folder (no `pgbackup/` subfolder).
- Python 3.14, local PostgreSQL 18 for testing.
- No git yet; it gets pushed to git once the app works.
- This file tracks done / left / open questions.

## Build progress

| # | Step | Status |
|---|---|---|
| 0 | Project setup | ✅ Done — QA PASS 64/64 (2026-10-25) |
| 1 | Backup + restore engine | ✅ Done — QA PASS 216 passed after 1 fix round (2026-10-25) |
| 2 | Pre-check, safety, partial backups | ✅ Done — QA PASS 380 passed, 3 xfail minor (2026-10-26) |
| 3 | Storage and jobs | ✅ Done — full suite 443 passed, 1 skipped (POSIX-only) (2026-10-27) |
| 4 | Database management | ✅ Done — full suite 460 passed + 1 fix re-run 42/42 (2026-10-27) |
| 5 | JSON API | ✅ Done — full suite 471 passed + flaky Step 4 test replaced, re-run 18/18 (2026-10-27) |
| 6 | UI | 🔨 Built (approved 2026-10-27); static checks 11/11; click-through pending |
| 7 | End-to-end + docs (README) | ⏳ Not started — then push to git |
| 9 | Desktop app + installer | 🔨 built 2026-10-29; click-through pending |
| 8 | SQL workspace (8a–8d) | 🔨 8a–8c done, 8d built (2026-10-28); click-through pending |

## What works now (engine, storage, jobs, database management, JSON API; no UI yet)
- **Backup** (`engine/backup.py`):
  - reads every object from the catalogs (no pg_dump) and writes one `.sql` / `.sql.gz` file
  - modes: full, schema-only and data-only; schema filter; owners/grants on/off
  - one read-only snapshot, with up-front ACCESS SHARE locks under `lock_timeout`
  - speed limit
  - per-table Full / Latest N / Schema only, giving a `_partial` file name, a header block and
    FKs written as NOT VALID
  - `GRANT ALL` when the full privilege set is held
  - progress callback and cancel (works even during lock waits)
- **Pre-check** (`engine/precheck.py`):
  - permission problems (SELECT/USAGE/RLS) that block the start
  - table sizes, large flags, ordering-column suggestions, index advice, impact estimate,
    current locks
- **Restore** (`engine/restore.py`):
  - Python splitter/executor (no psql); plain or gzip (detected by magic bytes)
  - continue / stop / single-transaction modes
  - missing roles become warnings; progress and cancel
- **Storage** (`store.py`): servers, settings, history, backup profiles in `data/*.json`; atomic
  replace, one lock per folder, corrupt files moved aside, `version` field, `data/` restricted to
  the user + SYSTEM with `icacls`, history capped (default 1000).
- **Jobs** (`jobs.py`): background backup/restore threads, percent/ETA/200-line log snapshots,
  cancel, max 4 running, no two restores into one DB, history written at start and end, profile +
  default output folder saved after a successful backup, app close cancels jobs, `interrupted`
  after a hard kill.
- **Database management** (`engine/db.py`): list databases / roles / templates, sessions count,
  emptiness check, create, drop (typed name), rename, clone, kill connections; protected templates and
  maintenance DB; 63-byte names; retry when sessions reconnect. Restore targets existing / create /
  recreate in `jobs.py` (phase "preparing"); `jobs_using()` for the API.
- **JSON API** (`app.py`): every endpoint of ARCHITECTURE §12.2; Host + `X-PGBS` header guard against
  other websites; passwords never returned; unstored passwords asked once and kept in memory; one
  `{error, code}` format; open folder only for files recorded in history. `python app.py` serves it.
- **Tests:** 472 passing against PG 18.4 in about 16 min. In cmd: `set PGPASSWORD=<pw>` then
  `python -m pytest -q` (PowerShell: `$env:PGPASSWORD='<pw>'; python -m pytest -q`).

## Step history

### Step 0 — Project setup (QA PASS 64/64)
- `requirements.txt` (Flask 3.1.3, psycopg 3.3.6 binary, pytest 9.1.1), `.gitignore`,
  `app.py` (127.0.0.1:8000, PORT override), `static/index.html`, module stubs.
- `tests/conftest.py` and `tests/fixtures/sample_db.sql`, which covers every acceptance-test object.

### Step 1 — Backup + restore engine (QA PASS)
- Approved decisions:
  1. missing-role grants → warnings
  2. uncovered object kinds → "NOT INCLUDED" warning
  3. data-only restore → triggers off during the load
  4. extensions always included
  5. restore into an existing empty DB only, until Step 4
- QA round 1 FAIL with 4 bugs:
  - newline in a name broke the restore
  - raw zlib error on a damaged gzip
  - BOM not handled
  - empty schema list "succeeded"
- All four were fixed; the re-run passed.

### Step 2 — Pre-check, safety, partial backups (QA PASS)
- Approved decisions:
  1. lock tables at the start like pg_dump; this fixes a Step 1 gap where a concurrent TRUNCATE
     could silently save 0 rows
  2. narrower FK NOT VALID rule
  3. no "ignore" in the pre-check
  4. MAINTAIN → `GRANT ALL`
  5. profile file saving deferred to Step 3
- A sequence-privilege bug (with more than about 50 sequences) was found and fixed.
- About 130 QA tests: read-only users, no writes, lock timeout, 7 kinds of DDL against the
  up-front lock, cancel, FK matrix, index advice checked against EXPLAIN, concurrent DDL,
  too-many-locks.

### Step 3 — Storage and jobs (PASS, 2026-10-27)
- Approved decisions (all six recommendations):
  1. app closed during a job → cancel (15 s grace); hard kill → `interrupted` at next start and
     its recorded `.part` deleted; no resume
  2. history entry created at job start (`running`)
  3. `data/` restricted with `icacls` to the user + SYSTEM
  4. history capped at 1000 (configurable 50–100000); trimming never deletes files
  5. max 4 jobs at once; no two restores into the same DB
  6. last successful output folder becomes the default; each DB keeps its own profile
- Engine changes: `.part` reserved with exclusive create (parallel backups in the same second get
  distinct names); an explicit file name that already exists is now an error, not an overwrite;
  new `file` progress event; `bytes_written` on `object` / `table_done`.
- Fixed S2-3 (pre-check: 4500 tables 5.6 s → 0.58 s; batched index checks), S2-4 (dropped schema
  retried), S2-5 (non-dict settings).
- New tests: `tests/test_step3_store.py`, `tests/test_step3_jobs.py` (fake engine + real PG).

### Step 4 — Database management (PASS, 2026-10-27)
- Approved decisions (all six recommendations): protect template0/template1/maintenance DB from drop
  and rename; refuse actions on a DB a running job uses; restore target created inside the job;
  non-empty existing target refused unless allowed; kill without superuser reports `failed`; create
  uses server defaults, restore "new" uses template0 + UTF8.
- QA found 1 bug: the maintenance-DB fallback never triggered for `localhost` (psycopg drops the
  SQLSTATE when several addresses fail). Fixed by also matching the server message; re-run 42/42.
- New tests: `tests/test_step4_dbmgmt.py` (18).

### Step 5 — JSON API (PASS, 2026-10-27)
- Approved decisions (all seven recommendations): Host + `X-PGBS: 1` + JSON-only guard; unstored
  passwords via `/connect`, kept in memory only; `{error, code}` with fixed status codes; slow calls
  inside the request (only backup/restore are jobs); open folder only for history files; DB names with
  `/` not usable in URL actions; failed connection test is `{ok: false}`, not an error.
- Full suite: 471 passed, 1 failed, 1 skipped. The failure was a timing-dependent Step 4 test (a
  reconnecting session raced the rename). Replaced by a deterministic test that keeps the session
  open and checks the 3 retries and `in_use`; `tests/test_step4_dbmgmt.py` re-run 18/18.
- New tests: `tests/test_step5_api.py` (11; every response is scanned for the stored password).

## Known limitations (to go in the README)
- Not reproduced:
  - the original grantor
  - column storage/compression and statistics targets
  - typed tables
  - grants on extension-owned objects
- Separately attached partitions come back in the parent's column order (the data is correct).
- Range types with a canonical function only get a "may not restore" warning.
- Owner ACLs with MAINTAIN that aren't the full set stay an explicit list, which fails on
  PG 12–16 targets.
- Restoring as a non-superuser gives `OWNER TO` errors (the data still restores). Use a superuser,
  or back up without owners/grants.
- Choosing only some schemas can give restore errors when triggers, rules or FKs reference
  unselected schemas (the backup warns).
- Tables with only column-level grants can't be locked up front, so the TRUNCATE race remains for
  them.
- A schema-only table is still locked at the start; a lock error may name a child partition.
- The default ordering column for a composite PK is the first column by position.
- Restoring into a non-empty database is refused unless allowed (then "already exists" errors are expected).
- Run only one app instance per `data/` folder (two processes could overwrite each other's change).
- Backup files must be UTF-8. A BOM is tolerated, and CRLF-converted files still restore.
- Functions-only backups contain functions and procedures, not aggregates. Each file is restored on its own;
  types or tables a function uses must already exist in the target.
- Database names containing `/` are listed and can be backed up / restored, but drop / rename / kill /
  profile need a name without `/`.

## Environment (verified)
- Windows 11, Python 3.14.6, PostgreSQL 18.4 at localhost:5432, user `postgres`.
- Tests take the password from `PGPASSWORD`; it is never stored in any file.
- Test databases and roles are always named `pgbs_test_*`.

## Open questions
- Only PG 18 is installed, so PG 12–17 is covered only by tests with a patched server version.
  Real testing would need Docker or extra installs.
- The fixture role `pgbs_test_reader` is cluster-level. Restoring the fixture onto another server
  gives missing-role warnings, which is by design.
