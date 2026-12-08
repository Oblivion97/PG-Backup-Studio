"""The checklist of a backup or restore, so that a halted job can be resumed (decision 018).

One small JSON file per job. It is written atomically (temporary file, fsync, rename), so after a crash or power
loss it holds either the old or the new checklist, never half of one. The engine writes it at each checkpoint:

- restore: `done` = how many components of the file are committed in the target database. Components are committed
  in short transactions; just before a COMMIT the file records that transaction's id as `pending` (durably), so a
  resume can ask the server whether that COMMIT happened (`resolve_restore`).
- backup: `items` = how many plan items are complete in the `.part` file and `offset` = the file's size after them
  (fsynced first). A resume cuts the file back to `offset`, dropping whatever was half written after it.

`fingerprint` identifies the restore file, `labels` the backup plan prefix, so a resume never continues into a file
or a database that changed meanwhile.
"""

from __future__ import annotations

import hashlib
import json
import logging
import os
from typing import Any

log = logging.getLogger(__name__)

FINGERPRINT_BYTES = 1 << 20


class Checkpoint:
    """Load, save and remove one job's checklist file."""

    def __init__(self, path: str):
        self.path = path
        self.data: dict[str, Any] = {}

    def load(self) -> dict | None:
        try:
            with open(self.path, encoding="utf-8") as f:
                data = json.load(f)
        except FileNotFoundError:
            return None
        except (OSError, ValueError) as e:
            log.warning("checkpoint %s unreadable: %s", self.path, e)
            return None
        if not isinstance(data, dict):
            return None
        self.data = data
        return data

    def save(self, data: dict | None = None, durable: bool = True) -> None:
        """Replace the file with `data` (default: `self.data`); `durable` fsyncs before the rename."""
        if data is not None:
            self.data = data
        os.makedirs(os.path.dirname(self.path) or ".", exist_ok=True)
        tmp = self.path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(self.data, f, ensure_ascii=False)
            if durable:
                f.flush()
                os.fsync(f.fileno())
        os.replace(tmp, self.path)

    def update(self, durable: bool = True, **changes) -> None:
        self.data.update(changes)
        self.save(durable=durable)

    def remove(self) -> None:
        for p in (self.path, self.path + ".tmp"):
            try:
                os.remove(p)
            except FileNotFoundError:
                pass
            except OSError as e:
                log.warning("could not remove %s: %s", p, e)


def fingerprint(path: str) -> dict:
    """Size, modification time and a hash of the first MiB: enough to notice another or a changed file."""
    st = os.stat(path)
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read(FINGERPRINT_BYTES))
    return {"size": st.st_size, "mtime_ns": st.st_mtime_ns, "head_sha256": h.hexdigest()}


def labels_digest(labels) -> str:
    """Hash of a sequence of (kind, name) labels: the backup plan prefix that a resume must find again."""
    h = hashlib.sha256()
    for kind, name in labels:
        h.update(f"{kind}\x1f{name}\x1e".encode("utf-8"))
    return h.hexdigest()
