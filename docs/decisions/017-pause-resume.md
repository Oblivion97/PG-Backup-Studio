# 017 — Pause and resume a running backup or restore

_Date: 2026-12-07 · Status: **implemented, waiting for the user's review**. Requests: "make options for restore or the
backup pausable and play if user wants and db will restore or the backup from that stage". Then: "the pause and
resume won't be available during the middle of a table or component … it will show user after this (name) component
or table … will be pause. if user want he can cancel his pause before the pause happens"._

1. **A pause takes effect only between two tables or components, never inside one.** The job's cancel event is now an
   `engine.util.JobControl`. It is still a `threading.Event` (set = cancel), so `check_cancel` and `cancel_on_event`
   are unchanged and Cancel still stops at the next COPY chunk. `pause()` closes a gate that only the new
   `pause_point` waits at:
   - backup: before each plan item (object or table; a function file in functions mode);
   - restore: before each component, meaning the statements of one labelled object (for example a table, its COPY
     and its grants). In a file without labels, each statement is a component.
   While a job waits there it keeps its connection, snapshot (backup), open file and file position. **Resume** opens
   the gate and the same thread goes on with the next component. Nothing runs twice and nothing is skipped. A paused
   backup writes the same file as an unpaused one.
2. **"Will pause after …".** Pressing Pause answers with the component in progress (`pause_after`: the table being
   copied, or for a restore the object being restored). The card shows *Pause pending* and *will pause after X* until
   the job reaches the boundary. **Cancel pause** withdraws it before it happens, and the job keeps going. Once
   paused, the card shows *Paused after X* and **Resume**.
3. **Transfers cannot be paused** (one table, one transaction: there is no boundary inside it). `can_pause` is false
   and `pause_job` refuses.
4. **Status stays `running`.** A paused job still counts against the 4-job limit and still blocks drop, rename and
   recreate of its database. Snapshots add `pause_requested`, `paused`, `paused_s`, `pause_after` and `can_pause`. The
   ETA is hidden while paused and leaves paused time out afterwards. History records `paused_s`.
5. **Cancel works while paused** (the gate notices it within 0.2 s). Closing the app cancels a paused job like a
   running one. Its checklist is kept, so it can be resumed later (decision 018).
6. **Server timeouts are switched off for the restore session** (`db.no_session_timeouts`: `statement_timeout`,
   `idle_in_transaction_session_timeout` and, on PostgreSQL 14+, `idle_session_timeout`). The backup session already
   had them off. TCP keepalives keep a paused connection alive.
7. **What a pause holds:** a paused restore commits its open checkpoint transaction before it waits (decision 018),
   so it holds nothing. A paused backup keeps its REPEATABLE READ snapshot and ACCESS SHARE locks: ALTER, DROP and
   TRUNCATE on those tables wait, and vacuum cannot remove rows newer than the snapshot. The card says so while
   paused.
8. **API:** `POST /api/jobs/<id>/pause` → `{paused, pause_after}`, and `POST /api/jobs/<id>/resume` → `{resumed}`
   (also withdraws a pending pause). Both return false when the job is finished, cancelling, a transfer, or not
   paused, and 404 for an unknown job.
