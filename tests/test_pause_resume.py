"""Pause and resume a running backup or restore between two tables / components (decision 017).

Fake-engine tests need no database; the `real_` ones run against real PostgreSQL.
"""
import os
import threading
import time

import pytest

from app import create_app
from conftest import connect, pg_settings
from engine.util import Cancelled, JobControl, check_cancel, pause_point
from jobs import JobManager
from store import Store

SERVER = {"name": "Local", "host": "localhost", "port": 5432, "user": "postgres", "password": "pw"}
RESULT = {"file": "x.sql", "size": 1, "objects": 0, "tables": 0, "rows": 0, "warnings": [], "status": "ok"}


@pytest.fixture
def st(tmp_path):
    return Store(tmp_path / "data")


@pytest.fixture
def sid(st):
    return st.save_server(dict(SERVER))["id"]


def until(cond, timeout=5.0):
    end = time.monotonic() + timeout
    while time.monotonic() < end:
        if cond():
            return
        time.sleep(0.01)
    raise AssertionError("condition not reached")


def wait_done(mgr, jid, timeout=60):
    until(lambda: mgr.get_job(jid)["status"] != "running", timeout)
    return mgr.get_job(jid)


class Steps:
    """A fake engine: `n` components, each a table copied in 3 chunks; pause points only between components."""

    def __init__(self, n=200, delay=0.005):
        self.n, self.delay, self.done, self.chunks = n, delay, 0, 0

    def __call__(self, *a, progress=None, cancel=None, **k):
        for i in range(self.n):
            pause_point(cancel)
            progress("table_start", {"name": f"public.t{i}", "size": 3, "est_rows": 3})
            for _ in range(3):
                check_cancel(cancel)      # mid-table: never pauses
                time.sleep(self.delay / 3)
                self.chunks += 1
            progress("table_done", {"name": f"public.t{i}", "rows": 3})
            self.done += 1
        return dict(RESULT)


# ---------------------------------------------------------------- engine: JobControl

def test_job_control_is_a_cancel_event_that_pauses():
    ctl = JobControl()
    events = []
    ctl.on_pause, ctl.on_resume = (lambda: events.append("pause")), (lambda: events.append("resume"))
    pause_point(ctl)                                     # not paused: passes at once
    ctl.pause()
    assert ctl.pause_requested
    check_cancel(ctl)                                    # mid-component checkpoints never wait
    passed = threading.Event()
    t = threading.Thread(target=lambda: (pause_point(ctl), passed.set()))
    t.start()
    assert not passed.wait(0.4) and events == ["pause"]  # held at the checkpoint
    ctl.resume()
    assert passed.wait(2) and events == ["pause", "resume"]
    t.join()


def test_cancel_while_paused_raises():
    ctl = JobControl()
    ctl.pause()
    out = []

    def worker():
        try:
            pause_point(ctl)
        except Cancelled:
            out.append("cancelled")
    t = threading.Thread(target=worker)
    t.start()
    time.sleep(0.1)
    ctl.set()
    t.join(2)
    assert out == ["cancelled"]


def test_plain_event_still_works():
    ev = threading.Event()
    check_cancel(ev)
    ev.set()
    with pytest.raises(Cancelled):
        check_cancel(ev)


# ---------------------------------------------------------------- jobs: pause_job / resume_job

def test_pause_holds_the_job_and_resume_carries_on(st, sid):
    eng = Steps()
    mgr = JobManager(st, backup_fn=eng)
    jid = mgr.start_backup(sid, "db")
    until(lambda: eng.done >= 5)
    assert mgr.pause_job(jid) is True and mgr.pause_job(jid) is False
    until(lambda: mgr.get_job(jid)["paused"])
    snap = mgr.get_job(jid)
    assert snap["status"] == "running" and snap["pause_requested"] and snap["eta_s"] is None
    at, chunks = eng.done, eng.chunks
    assert chunks == 3 * at                              # paused between two tables, never inside one
    assert snap["pause_after"] == f"public.t{at - 1}" and snap["progress"]["current"] is None
    time.sleep(0.3)
    assert eng.done == at and eng.chunks == chunks       # nothing moves while paused
    assert mgr.get_job(jid)["paused_s"] >= 0.25
    assert mgr.resume_job(jid) is True and mgr.resume_job(jid) is False
    snap = wait_done(mgr, jid)
    assert snap["status"] == "success" and eng.done == eng.n   # every step ran exactly once
    assert not snap["paused"] and not snap["pause_requested"] and snap["paused_s"] >= 0.25
    msgs = [x["msg"] for x in snap["log"]]
    assert any(m.startswith("Pause requested: will pause after public.t") for m in msgs)
    assert any(m.startswith("Paused after public.t") for m in msgs) and "Resumed" in msgs
    assert st.get_history(jid)["paused_s"] >= 0.25


def test_cancel_the_pause_before_it_takes_effect(st, sid):
    gate = threading.Event()

    def engine(*a, progress=None, cancel=None, **k):
        pause_point(cancel)
        progress("table_start", {"name": "public.big", "size": 1, "est_rows": 1})
        gate.wait(5)                                     # in the middle of public.big
        progress("table_done", {"name": "public.big", "rows": 1})
        pause_point(cancel)                              # would pause here
        return dict(RESULT)
    mgr = JobManager(st, backup_fn=engine)
    jid = mgr.start_backup(sid, "db")
    until(lambda: mgr.get_job(jid)["progress"]["current"] is not None)
    assert mgr.pause_job(jid)
    snap = mgr.get_job(jid)
    assert snap["pause_requested"] and not snap["paused"] and snap["pause_after"] == "public.big"
    assert mgr.resume_job(jid)                           # "Cancel pause"
    assert not mgr.get_job(jid)["pause_requested"]
    gate.set()
    snap = wait_done(mgr, jid)
    assert snap["status"] == "success" and snap["paused_s"] == 0
    assert "Pause cancelled before it took effect" in [x["msg"] for x in snap["log"]]


def test_transfer_cannot_pause(st, sid):
    from engine.transfer import Spec
    gate = threading.Event()

    def engine(*a, progress=None, cancel=None, **k):
        gate.wait(5)
        return {"rows_written": 0, "rows_read": 0, "target": "x"}
    mgr = JobManager(st, transfer_fn=engine)
    spec = Spec("a", "public", "t", None, "b", "public", "t", False, [], same_server=True)
    jid = mgr.start_transfer(sid, sid, spec)
    assert mgr.get_job(jid)["can_pause"] is False and mgr.pause_job(jid) is False
    gate.set()
    assert wait_done(mgr, jid)["status"] == "success"


def test_cancel_a_paused_job(st, sid):
    eng = Steps()
    mgr = JobManager(st, backup_fn=eng)
    jid = mgr.start_backup(sid, "db")
    mgr.pause_job(jid)
    until(lambda: mgr.get_job(jid)["paused"])
    assert mgr.cancel_job(jid)
    assert mgr.pause_job(jid) is False and mgr.resume_job(jid) is False
    snap = wait_done(mgr, jid, 3)
    assert snap["status"] == "cancelled" and snap["error"] == "Cancelled by user"
    assert eng.done < eng.n


def test_shutdown_cancels_a_paused_job(st, sid):
    eng = Steps()
    mgr = JobManager(st, backup_fn=eng)
    jid = mgr.start_backup(sid, "db")
    mgr.pause_job(jid)
    until(lambda: mgr.get_job(jid)["paused"])
    mgr.shutdown(timeout=3)
    snap = mgr.get_job(jid)
    assert snap["status"] == "cancelled" and "closed" in snap["error"]


def test_pause_restore_and_unknown_or_finished_jobs(st, sid, tmp_path):
    f = tmp_path / "b.sql"
    f.write_text("SELECT 1;")
    eng = Steps()
    mgr = JobManager(st, restore_fn=eng, prepare_fn=lambda job: None)
    jid = mgr.start_restore(sid, "db", str(f))
    assert mgr.pause_job(jid)
    until(lambda: mgr.get_job(jid)["paused"])
    assert mgr.resume_job(jid)
    assert wait_done(mgr, jid)["status"] == "success" and eng.done == eng.n
    assert mgr.pause_job(jid) is False and mgr.resume_job(jid) is False
    assert mgr.pause_job("nope") is False and mgr.resume_job("nope") is False


def test_api_pause_and_resume(st, sid):
    eng = Steps()
    mgr = JobManager(st, backup_fn=eng)
    c = create_app(st, mgr).test_client()
    h = {"X-PGBS": "1"}
    jid = mgr.start_backup(sid, "db")
    r = c.post(f"/api/jobs/{jid}/pause", headers=h).get_json()
    assert r["paused"] is True and r["pause_after"] is None or r["pause_after"].startswith("public.t")
    until(lambda: c.get(f"/api/jobs/{jid}", headers=h).get_json()["paused"])
    assert c.post(f"/api/jobs/{jid}/resume", headers=h).get_json() == {"resumed": True}
    assert c.post(f"/api/jobs/{jid}/resume", headers=h).get_json() == {"resumed": False}
    assert c.post("/api/jobs/nope/pause", headers=h).status_code == 404
    assert c.post("/api/jobs/nope/resume", headers=h).status_code == 404
    assert wait_done(mgr, jid)["status"] == "success"


# ---------------------------------------------------------------- real PostgreSQL

@pytest.fixture
def pg(tmp_path, pg_admin):
    s = pg_settings()
    st = Store(tmp_path / "data")
    sid = st.save_server({"name": "pg", "host": s["host"], "port": s["port"], "user": s["user"],
                          "password": s["password"]})["id"]
    return st, sid


def _counts(db):
    with connect(db) as c:
        rels = [r[0] for r in c.execute(
            "SELECT c.oid::regclass::text FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace"
            " WHERE c.relkind = 'r' AND n.nspname !~ '^pg_' AND n.nspname <> 'information_schema' ORDER BY 1")]
        return {t: c.execute(f"SELECT count(*) FROM ONLY {t}").fetchone()[0] for t in rels}


def _strip_header(path):
    with open(path, encoding="utf-8") as f:
        return [ln for ln in f if not ln.startswith("-- ")]


def test_real_backup_paused_mid_copy_then_restore_paused(pg, src_db, restore_db, tmp_path):
    st, sid = pg
    mgr = JobManager(st)
    ref = wait_done(mgr, mgr.start_backup(sid, src_db, {"out_dir": str(tmp_path / "ref"), "filename": "ref.sql"}))
    assert ref["status"] == "success", ref["error"]

    jid = mgr.start_backup(sid, src_db, {"out_dir": str(tmp_path / "out"), "filename": "p.sql",
                                         "speed_limit_mb_s": 0.1})
    until(lambda: mgr.get_job(jid)["progress"]["current"] is not None, 60)
    assert mgr.pause_job(jid)
    until(lambda: mgr.get_job(jid)["paused"], 10)
    paused = mgr.get_job(jid)
    assert paused["progress"]["current"] is None and paused["pause_after"]   # between two tables
    held = paused["progress"]["bytes_written"]
    time.sleep(1.0)
    assert mgr.get_job(jid)["progress"]["bytes_written"] == held
    assert mgr.resume_job(jid)
    end = wait_done(mgr, jid, 120)
    assert end["status"] == "success", end["error"]
    assert end["result"]["rows"] == ref["result"]["rows"]
    assert _strip_header(end["file"]) == _strip_header(ref["file"])   # same content as an unpaused backup

    target = restore_db("pause")
    with connect() as c:
        c.execute(f'CREATE DATABASE "{target}" TEMPLATE template0')
    with connect(target) as c:   # a role-level timeout must not end a paused restore
        c.execute(f'ALTER DATABASE "{target}" SET idle_session_timeout = \'300ms\'')
        c.execute(f'ALTER DATABASE "{target}" SET statement_timeout = \'300ms\'')
    rid = mgr.start_restore(sid, target, end["file"])
    until(lambda: mgr.get_job(rid)["phase"] == "restore", 30)
    # pauses only once the component in progress is complete
    assert mgr.pause_job(rid)
    until(lambda: mgr.get_job(rid)["paused"] or mgr.get_job(rid)["status"] != "running", 30)
    if mgr.get_job(rid)["status"] == "running":
        time.sleep(1.0)                                  # longer than both timeouts
        assert mgr.resume_job(rid)
    rend = wait_done(mgr, rid, 120)
    assert rend["status"] == "success" and rend["error_count"] == 0, rend["result"]
    assert _counts(target) == _counts(src_db)
