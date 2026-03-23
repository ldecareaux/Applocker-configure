from __future__ import annotations

import threading
import time
from pathlib import Path
from typing import Callable

import psutil

from .models import ProcessEvent

try:  # pragma: no cover - UI dependency
    from PySide6.QtCore import QObject, Signal
except ImportError:  # pragma: no cover - non-GUI test fallback
    class QObject:  # type: ignore
        def __init__(self, *args, **kwargs):
            super().__init__()

    class _Signal:
        def __init__(self, *args, **kwargs):
            self._subscribers = []

        def connect(self, callback):
            self._subscribers.append(callback)

        def emit(self, *args, **kwargs):
            for callback in list(self._subscribers):
                callback(*args, **kwargs)

    def Signal(*args, **kwargs):  # type: ignore
        return _Signal()


def normalize_executable_path(path: str) -> str:
    return str(Path(path)).lower() if path else ""


class ProcessMonitor(QObject):
    locked_app_detected = Signal(object)
    monitor_error = Signal(str)
    monitor_status = Signal(str)

    def __init__(
        self,
        logger,
        locked_paths_provider: Callable[[], set[str]],
        poll_interval_seconds: int = 2,
    ):
        super().__init__()
        self.logger = logger
        self.locked_paths_provider = locked_paths_provider
        self.poll_interval_seconds = max(1, int(poll_interval_seconds))
        self._stop_event = threading.Event()
        self._thread: threading.Thread | None = None
        self._pending_pids: set[int] = set()
        self._allowed_paths_for_session: set[str] = set()
        self._state_lock = threading.Lock()

    def start(self) -> None:
        if self._thread and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(target=self._run, name="ProcessMonitor", daemon=True)
        self._thread.start()
        self.monitor_status.emit("Monitoring started.")
        self.logger.info("Process monitor started.")

    def stop(self) -> None:
        self._stop_event.set()
        if self._thread and self._thread.is_alive():
            self._thread.join(timeout=self.poll_interval_seconds + 1)
        self.monitor_status.emit("Monitoring stopped.")
        self.logger.info("Process monitor stopped.")

    def allow_for_session(self, executable_path: str) -> None:
        normalized = normalize_executable_path(executable_path)
        if normalized:
            with self._state_lock:
                self._allowed_paths_for_session.add(normalized)
            self.logger.info("Session unlock granted for %s", executable_path)

    def clear_session_unlocks(self) -> None:
        with self._state_lock:
            self._allowed_paths_for_session.clear()
        self.logger.info("Session unlock cache cleared.")

    def close_process(self, pid: int) -> bool:
        try:
            proc = psutil.Process(pid)
            proc.terminate()
            proc.wait(timeout=5)
            self.logger.info("Closed locked process pid=%s", pid)
            return True
        except psutil.TimeoutExpired:
            try:
                psutil.Process(pid).kill()
                self.logger.warning("Killed locked process pid=%s after terminate timeout", pid)
                return True
            except Exception as exc:
                message = f"Failed to kill locked process {pid}: {exc}"
                self.logger.error(message)
                self.monitor_error.emit(message)
                return False
        except (psutil.NoSuchProcess, psutil.AccessDenied) as exc:
            message = f"Could not close process {pid}: {exc}"
            self.logger.error(message)
            self.monitor_error.emit(message)
            return False

    def _run(self) -> None:
        while not self._stop_event.is_set():
            try:
                self._check_processes()
            except Exception as exc:
                message = f"Unexpected monitor error: {exc}"
                self.logger.exception(message)
                self.monitor_error.emit(message)
            time.sleep(self.poll_interval_seconds)

    def _check_processes(self) -> None:
        locked_paths = {normalize_executable_path(path) for path in self.locked_paths_provider()}
        with self._state_lock:
            self._pending_pids = {pid for pid in self._pending_pids if psutil.pid_exists(pid)}
            allowed_paths = set(self._allowed_paths_for_session)

        if not locked_paths:
            return

        for proc in psutil.process_iter(["pid", "name", "exe"]):
            try:
                pid = int(proc.info["pid"])
                raw_exe_path = str(proc.info.get("exe") or "")
                exe_path = normalize_executable_path(raw_exe_path)
                if not exe_path:
                    continue
                if exe_path in allowed_paths:
                    continue
                if exe_path not in locked_paths:
                    continue
                with self._state_lock:
                    if pid in self._pending_pids:
                        continue
                    self._pending_pids.add(pid)
                event = ProcessEvent(
                    pid=pid,
                    name=str(proc.info.get("name") or Path(exe_path).name),
                    executable_path=raw_exe_path,
                )
                self.logger.warning(
                    "Locked application detected: pid=%s exe=%s",
                    event.pid,
                    event.executable_path,
                )
                self.locked_app_detected.emit(event)
            except (psutil.NoSuchProcess, psutil.AccessDenied):
                continue

    def mark_resolved(self, pid: int) -> None:
        with self._state_lock:
            self._pending_pids.discard(pid)
