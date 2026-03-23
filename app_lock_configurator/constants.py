from __future__ import annotations

import os
import sys
from pathlib import Path

APP_NAME = "App Lock Configurator"
APP_DIR_NAME = "AppLockConfigurator"
CONFIG_FILENAME = "config.json"
LOG_FILENAME = "app_lock_configurator.log"


def get_project_root() -> Path:
    return Path(__file__).resolve().parent.parent


def get_data_dir() -> Path:
    if sys.platform == "win32":
        base_dir = os.environ.get("LOCALAPPDATA") or os.environ.get("APPDATA")
        if base_dir:
            return Path(base_dir) / APP_DIR_NAME
    return get_project_root() / "runtime_data"


def get_config_path() -> Path:
    return get_data_dir() / CONFIG_FILENAME


def get_log_path() -> Path:
    return get_data_dir() / LOG_FILENAME
