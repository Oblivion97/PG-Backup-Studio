# 018 — A checklist of finished components; resume a halted backup or restore

_Date: 2026-12-08 · Status: **implemented, waiting for the user's review**. Request: "the app should keep the track
like a check list of the components when backup and restore the db. so when fails it can start from there when the
process halts due to network or pc shutdown or something and when it resumes it will remove the last component since
it could be corrupted and then continue from there again"._

## Checklist file
`<data dir>/checkpoints/<history id>.json` (`engine/checkpoint.py`), written atomically: temporary file, fsync,
rename. After a crash it holds the old or the new checklist, never half of one. It is removed when the job succeeds,
is cancelled by the user, is retried (Retry starts over) or its History entry is deleted. At start-up, checklists
whose entry is gone or no longer failed / cancelled / interrupted are removed too. A job left `running` by a killed
app becomes `interrupted` as before, but its `.part` file is now kept when it has a checklist.

## Restore
- Outside single-transaction mode the file runs **component by component inside short transactions** (about 1 s or
  50 statements, always ended at a component boundary). Each component sits behind `SAVEPOINT pgbs_c`. In continue
  mode each statement also has its own savepoint, so one failed statement is recorded and the component goes on,
  as before.
- Just before each COMMIT the checklist durably records the transaction id and how many components it completes;
  after the COMMIT it records `done`. A halt (network, power, app closed) **rolls the open transaction back on the
  server**. That is how "remove the last component, it could be corrupted" happens: the component in progress
  disappears completely. On resume, the server is asked whether the pending transaction committed
  (`pg_xact_status` on PostgreSQL 13+, `txid_status` on 12), so the checklist is exact even if the app died between
  COMMIT and the file write.
- **Resume** restores into the same database as it is. It skips the finished components and still runs their
  session settings (`SET`, `set_config`), and starts again at the component that was rolled back. The file must be
  unchanged (size, mtime and a hash of its first MiB).
- In stop mode an error rolls back its whole component and commits the finished ones before it. After the cause is
  fixed, Resume continues at that component.
- Statements that cannot run in a transaction block (SQLSTATE 25001, e.g. `CREATE INDEX CONCURRENTLY`) make their
  component run again in autocommit. Files that issue their own `BEGIN` / `COMMIT` switch to autocommit for the rest
  of the run. In those two cases a resume may repeat the last component ("already exists" errors).
- Single-transaction restores are all or nothing: no checklist, Retry instead.

## Backup
- The backup writes its plan item by item. After every table, and at most once a second otherwise, it makes the
  `.part` file durable (fsync) and saves `items`, `offset` (file size at that point), a hash of the item labels so
  far, and the counters. A gzip member is ended at each checkpoint, so the file cut at `offset` is still valid gzip
  (concatenated members).
- A halted backup (failure, app closed) **keeps** its `.part` file. A Cancel by the user discards it, as before.
- **Resume** opens a new snapshot, rebuilds the plan and checks that the items before the checkpoint are the same
  ones (same labels). It then **cuts the `.part` file back to `offset`**, dropping whatever was half written after the
  last checkpoint, writes `-- Resumed <time>` and goes on with the next item. If objects were added, removed or
  renamed before that point, the resume is refused (use Retry).
- **Trade-off, shown as a warning in the result:** the objects after the resume point are read in a later snapshot,
  so a resumed backup is not one single point in time. Rows changed between the two snapshots can make foreign keys
  between early and late tables disagree.
- Functions-mode backups (one file per function) have no checklist: they are quick, so Retry is used.

## API and UI
- `GET /api/history` adds `resume: {done, label, …}` to entries that can be resumed. Job snapshots add `resume`,
  `components_done`, `checkpoint_label` and `resumed_from`.
- `POST /api/history/<id>/resume` → 202 `{job_id}`. Body `{password?}`. 409 when there is nothing to resume or a
  resume is already running. The new History entry records `resumed_from`, and the checklist moves to it, so a
  resumed job that halts again can be resumed again.
- Activity cards and History rows get **Resume** next to Retry. A confirmation says where it continues ("after X, N
  components done") and, for a backup, the snapshot trade-off. The restore card shows the committed components.
