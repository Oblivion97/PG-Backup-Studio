"""Resume a halted backup or restore from its checklist of finished components (decision 018).

The first part needs no database (checklist file, store, job manager, API with fake engines); the `real_` tests halt
real backups and restores against PostgreSQL (app closed, connection killed, error in stop mode) and resume them.
"""
import json
import os
import threading
import time

import pytest

from app import create_app
from conftest import connect, drop_database
from engine.backup import run_backup
from engine.checkpoint import Checkpoint, fingerprint, labels_digest
from engine.restore import run_restore
from engine.util import BackupError, Cancelled, EngineError, JobControl
from jobs import JobManager
from step1_helpers import create_db, fixture_state, read_backup_text, server_dict
from store import Store

SERVER = {"name": "Local", "host": "localhost", "port": 5432, "user": "postgres", "password": "pw"}
H = {"X-PGBS": "1"}


@pytest.fixture
def st(tmp_path):
    return Store(tmp_path / "data")


@pytest.fixture
def sid(st):
    return st.save_server(dict(SERVER))["id"]


def wait_done(mgr, jid, timeout=60):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        snap = mgr.get_job(jid)
        if snap["status"] != "running":
            return snap
        time.sleep(0.02)
    raise AssertionError("job did not finish")


# ---------------------------------------------------------------- checklist file

def test_checkpoint_file_roundtrip(tmp_path):
    ck = Checkpoint(str(tmp_path / "c" / "a.json"))
    assert ck.load() is None
    ck.save({"kind": "restore", "done": 3})
    ck.update(done=4, durable=False)
    assert Checkpoint(ck.path).load() == {"kind": "restore", "done": 4}
    assert not os.path.exists(ck.path + ".tmp")
    ck.remove()
    assert not os.path.exists(ck.path) and Checkpoint(ck.path).load() is None


def test_fingerprint_and_labels(tmp_path):
    f = tmp_path / "x.sql"
    f.write_bytes(b"SELECT 1;\n")
    a = fingerprint(str(f))
    assert a == fingerprint(str(f))
    f.write_bytes(b"SELECT 2;\n")
    assert fingerprint(str(f)) != a
    assert labels_digest([("TABLE", "a")]) != labels_digest([("TABLE", "b")])


# ---------------------------------------------------------------- store

def test_interrupted_backup_keeps_its_part_file_only_with_a_checklist(st, tmp_path):
    keep, drop = tmp_path / "k.sql.part", tmp_path / "d.sql.part"
    keep.write_text("x")
    drop.write_text("x")
    for hid, part in (("aaaaaaaaaaaa", keep), ("bbbbbbbbbbbb", drop)):
        st.add_history({"id": hid, "kind": "backup", "status": "running", "part_file": str(part)})
    Checkpoint(st.checkpoint_path("aaaaaaaaaaaa")).save({"kind": "backup", "part": str(keep), "offset": 1})
    st.mark_interrupted()
    assert keep.exists() and not drop.exists()
    st.delete_history("aaaaaaaaaaaa")
    assert not keep.exists() and not os.path.exists(st.checkpoint_path("aaaaaaaaaaaa"))


# ---------------------------------------------------------------- job manager and API (fake engines)

class FakeBackup:
    """Writes a checklist and a .part file, then fails (attempt 1); succeeds when given a checklist (attempt 2)."""

    def __init__(self, folder):
        self.folder, self.calls = folder, []

    def __call__(self, server, db, opts, progress=None, cancel=None, checkpoint=None):
        self.calls.append(dict(checkpoint.data) if checkpoint and checkpoint.data else None)
        part = os.path.join(self.folder, "b.sql.part")
        if checkpoint.data.get("kind") == "backup":
            return {"file": part[:-5], "size": 1, "objects": 1, "tables": 0, "rows": 0, "warnings": [],
                    "resumed": True}
        with open(part, "w") as f:
            f.write("--")
        checkpoint.save({"kind": "backup", "file": part[:-5], "part": part, "items": 7, "offset": 2,
                         "label": "public.t7"})
        progress("checkpoint", {"done": 7, "label": "public.t7"})
        raise EngineError("could not receive data from server: connection reset")


def test_resume_a_failed_backup_through_the_api(st, sid, tmp_path):
    eng = FakeBackup(str(tmp_path))
    mgr = JobManager(st, backup_fn=eng)
    c = create_app(st, mgr).test_client()
    jid = mgr.start_backup(sid, "db", {"out_dir": str(tmp_path)})
    snap = wait_done(mgr, jid)
    assert snap["status"] == "failed" and snap["resume"] == {"done": 7, "label": "public.t7", "tables_done": None,
                                                            "bytes": 2}
    assert snap["components_done"] == 7 and snap["checkpoint_label"] == "public.t7"
    entry = c.get("/api/history", headers=H).get_json()[0]
    assert entry["id"] == jid and entry["resume"]["done"] == 7
    r = c.post(f"/api/history/{jid}/resume", json={}, headers=H)
    assert r.status_code == 202
    rid = r.get_json()["job_id"]
    end = wait_done(mgr, rid)
    assert end["status"] == "success" and end["resumed_from"] == jid
    assert eng.calls[1]["items"] == 7                                    # the checklist moved to the new job
    assert not os.path.exists(st.checkpoint_path(jid)) and not os.path.exists(st.checkpoint_path(rid))
    assert st.get_history(rid)["resumed_from"] == jid
    assert mgr.get_job(jid)["resume"] is None
    r = c.post(f"/api/history/{jid}/resume", json={}, headers=H)
    assert r.status_code == 409                                          # nothing left to resume
    assert "resume" not in c.get("/api/history", headers=H).get_json()[1]


def test_retry_and_user_cancel_drop_the_checklist(st, sid, tmp_path):
    eng = FakeBackup(str(tmp_path))
    mgr = JobManager(st, backup_fn=eng)
    jid = mgr.start_backup(sid, "db", {"out_dir": str(tmp_path)})
    wait_done(mgr, jid)
    assert os.path.exists(st.checkpoint_path(jid)) and (tmp_path / "b.sql.part").exists()
    mgr._backup_fn = lambda *a, progress=None, cancel=None, **k: {"file": "x", "size": 1, "warnings": []}
    rid = mgr.retry(jid)                                                 # Retry starts over
    wait_done(mgr, rid)
    assert not os.path.exists(st.checkpoint_path(jid)) and not (tmp_path / "b.sql.part").exists()

    gate = threading.Event()

    def slow(server, db, opts, progress=None, cancel=None, checkpoint=None):
        checkpoint.save({"kind": "backup", "items": 1})
        while not cancel.is_set():
            gate.wait(0.02)
        raise Cancelled("Cancelled by user")
    mgr._backup_fn = slow
    jid = mgr.start_backup(sid, "db", {"out_dir": str(tmp_path)})
    time.sleep(0.2)
    mgr.cancel_job(jid)
    assert wait_done(mgr, jid)["status"] == "cancelled"
    assert not os.path.exists(st.checkpoint_path(jid))                  # cancelled on purpose: nothing to resume


def test_stale_checklists_are_removed_at_start(st, tmp_path):
    Checkpoint(st.checkpoint_path("zzzzzzzzzzzz")).save({"kind": "restore", "done": 1})
    st.add_history({"id": "yyyyyyyyyyyy", "kind": "restore", "status": "failed"})
    Checkpoint(st.checkpoint_path("yyyyyyyyyyyy")).save({"kind": "restore", "done": 1})
    JobManager(st)
    assert not os.path.exists(st.checkpoint_path("zzzzzzzzzzzz"))
    assert os.path.exists(st.checkpoint_path("yyyyyyyyyyyy"))


# ---------------------------------------------------------------- real PostgreSQL

@pytest.fixture(scope="module")
def server():
    return server_dict()


@pytest.fixture
def scratch(pg_admin):
    made = []

    def make(suffix):
        made.append(create_db(pg_admin, suffix))
        return made[-1]
    yield make
    for n in made:
        drop_database(pg_admin, n)


def halt_after(n_checkpoints, ctl, kill_db=None):
    """A progress callback that halts the job after `n` checkpoints: like closing the app (cancel with the
    progress kept), or by killing its connection on the server (`kill_db`)."""
    seen = {"n": 0}

    def progress(event, data):
        if event != "checkpoint":
            return
        seen["n"] += 1
        if seen["n"] == n_checkpoints:
            if kill_db:
                with connect() as c:
                    c.execute("SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = %s"
                              " AND application_name = 'PG Backup Studio' AND pid <> pg_backend_pid()", (kill_db,))
            else:
                ctl.keep_progress = True
                ctl.set()
    return progress


def no_comments(text):
    return [ln for ln in text.splitlines() if ln.strip() and not ln.startswith("--")]


@pytest.mark.parametrize("gz", [False, True])
def test_real_backup_halted_then_resumed_matches_a_full_backup(server, src_db, scratch, tmp_path, gz):
    ref = run_backup(server, src_db, {"out_dir": str(tmp_path / "ref"), "gzip": gz})
    ck = Checkpoint(str(tmp_path / "ck.json"))
    ctl = JobControl()
    with pytest.raises(Cancelled):
        run_backup(server, src_db, {"out_dir": str(tmp_path / "out"), "gzip": gz}, progress=halt_after(4, ctl),
                   cancel=ctl, checkpoint=ck)
    state = Checkpoint(ck.path).load()
    assert state["items"] > 0 and os.path.isfile(state["part"])
    with open(state["part"], "ab") as f:
        f.write(b"half written garbage that the resume must cut off")
    seen = []
    res = run_backup(server, src_db, {"out_dir": str(tmp_path / "out"), "gzip": gz},
                     progress=lambda e, d: seen.append(e), checkpoint=Checkpoint(ck.path))
    assert res["resumed"] and res["file"] == state["file"] and not os.path.exists(state["part"])
    assert "resume" in seen and any("resumed after" in w for w in res["warnings"])
    assert no_comments(read_backup_text(res["file"])) == no_comments(read_backup_text(ref["file"]))
    target = scratch("resume_b" + ("gz" if gz else ""))
    out = run_restore(server, target, res["file"])
    assert out["status"] == "ok" and out["error_count"] == 0, out["errors"][:3]
    assert fixture_state(target) == fixture_state(src_db)


def test_real_backup_resume_refused_when_the_objects_changed(server, src_db, tmp_path):
    ck = Checkpoint(str(tmp_path / "ck.json"))
    ctl = JobControl()
    with pytest.raises(Cancelled):
        run_backup(server, src_db, {"out_dir": str(tmp_path)}, progress=halt_after(3, ctl), cancel=ctl, checkpoint=ck)
    data = Checkpoint(ck.path).load()
    data["labels"] = "something else"
    Checkpoint(ck.path).save(data)
    with pytest.raises(BackupError, match="added, removed or renamed"):
        run_backup(server, src_db, {"out_dir": str(tmp_path)}, checkpoint=Checkpoint(ck.path))
    assert os.path.isfile(data["part"])                                  # still there for a later attempt


def test_real_user_cancel_discards_the_part_file(server, src_db, tmp_path):
    ck = Checkpoint(str(tmp_path / "ck.json"))
    ctl = JobControl()

    def progress(event, data):
        if event == "checkpoint" and data["done"] >= 3:
            ctl.set()   # a Cancel by the user: no keep_progress
    with pytest.raises(Cancelled):
        run_backup(server, src_db, {"out_dir": str(tmp_path / "o")}, progress=progress, cancel=ctl, checkpoint=ck)
    assert os.listdir(tmp_path / "o") == []


@pytest.mark.parametrize("how", ["app_closed", "connection_killed"])
def test_real_restore_halted_then_resumed_without_errors(server, src_db, scratch, tmp_path, how):
    backup = run_backup(server, src_db, {"out_dir": str(tmp_path)})
    target = scratch("resume_r_" + how)
    ck = Checkpoint(str(tmp_path / "ck.json"))
    ctl = JobControl()
    first = run_restore(server, target, backup["file"], progress=halt_after(3, ctl, target if how != "app_closed" else None),
                        cancel=ctl, checkpoint=ck)
    assert first["status"] == ("cancelled" if how == "app_closed" else "failed"), first["errors"][:3]
    state = Checkpoint(ck.path).load()
    assert state["done"] > 0
    second = run_restore(server, target, backup["file"], checkpoint=Checkpoint(ck.path))
    assert second["status"] == "ok", second["errors"][:3]
    assert second["error_count"] == 0                                    # nothing was applied twice
    assert second["resumed_after"] >= state["done"]
    assert fixture_state(target) == fixture_state(src_db)


def test_real_restore_stop_mode_rolls_back_the_failing_component(server, scratch, tmp_path):
    f = tmp_path / "x.sql"
    f.write_text("-- Type: TABLE; Name: public.a\nCREATE TABLE public.a (id int);\nINSERT INTO public.a VALUES (1);\n"
                 "-- Type: TABLE; Name: public.b\nCREATE TABLE public.b (id int);\nINSERT INTO public.b VALUES (1/0);\n"
                 "-- Type: TABLE; Name: public.c\nCREATE TABLE public.c (id int);\n", encoding="utf-8")
    target = scratch("resume_stop")
    ck = Checkpoint(str(tmp_path / "ck.json"))
    res = run_restore(server, target, str(f), {"on_error": "stop"}, checkpoint=ck)
    assert res["status"] == "failed" and res["error_count"] == 1
    with connect(target) as c:
        tables = [r[0] for r in c.execute("SELECT relname FROM pg_class WHERE relname IN ('a','b','c') ORDER BY 1")]
    assert tables == ["a"]                                               # b was rolled back completely
    assert Checkpoint(ck.path).load()["done"] == 1
    f.write_text(f.read_text(encoding="utf-8").replace("1/0", "2"), encoding="utf-8")
    with pytest.raises(EngineError, match="changed"):                    # another file: no resume
        run_restore(server, target, str(f), checkpoint=Checkpoint(ck.path))


def test_real_restore_statement_that_cannot_run_in_a_transaction(server, scratch, tmp_path):
    f = tmp_path / "x.sql"
    f.write_text("CREATE TABLE public.t (id int);\nCREATE INDEX CONCURRENTLY t_i ON public.t (id);\n"
                 "BEGIN;\nINSERT INTO public.t VALUES (1);\nCOMMIT;\nINSERT INTO public.t VALUES (2);\n",
                 encoding="utf-8")
    target = scratch("resume_notx")
    res = run_restore(server, target, str(f), checkpoint=Checkpoint(str(tmp_path / "ck.json")))
    assert res["status"] == "ok" and res["error_count"] == 0, res["errors"]
    with connect(target) as c:
        assert c.execute("SELECT count(*) FROM public.t").fetchone()[0] == 2
        assert c.execute("SELECT count(*) FROM pg_class WHERE relname = 't_i'").fetchone()[0] == 1


def test_real_resume_job_end_to_end(pg_admin, src_db, scratch, tmp_path):
    from conftest import pg_settings
    s = pg_settings()
    st = Store(tmp_path / "data")
    sid = st.save_server({"name": "pg", "host": s["host"], "port": s["port"], "user": s["user"],
                          "password": s["password"]})["id"]
    mgr = JobManager(st)
    backup = wait_done(mgr, mgr.start_backup(sid, src_db, {"out_dir": str(tmp_path)}), 120)
    target = scratch("resume_job")
    rid = mgr.start_restore(sid, target, backup["file"], target={"mode": "existing"})
    while (mgr.get_job(rid)["components_done"] or 0) < 3 and mgr.get_job(rid)["status"] == "running":
        time.sleep(0.01)
    job = mgr._jobs[rid]
    job.closing = True                       # as if the app were closed now
    job.cancel_event.keep_progress = True
    mgr.cancel_job(rid)
    first = wait_done(mgr, rid)
    assert first["status"] == "cancelled" and first["resume"]["done"] >= 3
    again = wait_done(mgr, mgr.resume(rid), 120)
    assert again["status"] == "success" and again["error_count"] == 0, again["result"]["errors"][:3]
    assert fixture_state(target) == fixture_state(src_db)
