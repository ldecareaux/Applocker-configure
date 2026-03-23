from __future__ import annotations

import json
import shutil
from copy import deepcopy
from pathlib import Path
from typing import Any

from .auth import verify_secret

DEFAULT_CONFIG = {
    "version": 1,
    "auth": {},
    "locked_apps": [],
    "settings": {
        "scan_on_startup": True,
        "monitor_on_startup": True,
        "poll_interval_seconds": 2,
    },
}


class ConfigError(RuntimeError):
    """Raised when config data is missing or invalid."""


class ConfigManager:
    def __init__(self, config_path: Path):
        self.config_path = Path(config_path)
        self._config: dict[str, Any] | None = None

    @property
    def config(self) -> dict[str, Any]:
        if self._config is None:
            self._config = self.load()
        return self._config

    def load(self) -> dict[str, Any]:
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        if not self.config_path.exists():
            self._config = deepcopy(DEFAULT_CONFIG)
            self.save()
            return self._config

        try:
            raw = json.loads(self.config_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise ConfigError(f"Config file is not valid JSON: {exc}") from exc

        merged = deepcopy(DEFAULT_CONFIG)
        merged.update(raw)
        merged["auth"] = raw.get("auth", {})
        merged["locked_apps"] = raw.get("locked_apps", [])
        merged["settings"] = {**DEFAULT_CONFIG["settings"], **raw.get("settings", {})}
        self._config = merged
        return self._config

    def save(self) -> None:
        if self._config is None:
            self._config = deepcopy(DEFAULT_CONFIG)
        self.config_path.parent.mkdir(parents=True, exist_ok=True)
        self.config_path.write_text(
            json.dumps(self._config, indent=2),
            encoding="utf-8",
        )

    def has_password(self) -> bool:
        auth = self.config.get("auth", {})
        return bool(auth.get("hash") and auth.get("salt"))

    def verify_password(self, candidate: str) -> bool:
        return verify_secret(candidate, self.config.get("auth"))

    def set_auth_record(self, auth_record: dict[str, Any]) -> None:
        self.config["auth"] = auth_record
        self.save()

    def set_locked_apps(self, locked_apps: list[dict[str, Any]]) -> None:
        self.config["locked_apps"] = locked_apps
        self.save()

    def get_locked_apps(self) -> list[dict[str, Any]]:
        return list(self.config.get("locked_apps", []))

    def get_locked_paths(self) -> set[str]:
        paths: set[str] = set()
        for item in self.get_locked_apps():
            raw_path = str(item.get("executable_path", "")).strip()
            if raw_path:
                paths.add(str(Path(raw_path)).lower())
        return paths

    def export_to(self, destination: Path) -> None:
        destination = Path(destination)
        destination.parent.mkdir(parents=True, exist_ok=True)
        self.save()
        shutil.copy2(self.config_path, destination)

    def import_from(self, source: Path) -> None:
        source = Path(source)
        if not source.exists():
            raise ConfigError(f"Import source does not exist: {source}")
        try:
            imported = json.loads(source.read_text(encoding="utf-8"))
        except json.JSONDecodeError as exc:
            raise ConfigError(f"Import file is not valid JSON: {exc}") from exc

        if not isinstance(imported, dict):
            raise ConfigError("Import file must contain a JSON object.")

        self._config = deepcopy(DEFAULT_CONFIG)
        self._config.update(imported)
        self._config["auth"] = imported.get("auth", {})
        self._config["locked_apps"] = imported.get("locked_apps", [])
        self._config["settings"] = {
            **DEFAULT_CONFIG["settings"],
            **imported.get("settings", {}),
        }
        self.save()
