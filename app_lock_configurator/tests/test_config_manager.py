from __future__ import annotations

import tempfile
import unittest
from pathlib import Path

from app_lock_configurator.auth import create_password_record
from app_lock_configurator.config_manager import ConfigError, ConfigManager


class ConfigManagerTests(unittest.TestCase):
    def test_load_creates_default_config(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            manager = ConfigManager(Path(tmp_dir) / "config.json")
            config = manager.load()
            self.assertEqual(config["version"], 1)
            self.assertTrue(manager.config_path.exists())

    def test_set_and_verify_password(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            manager = ConfigManager(Path(tmp_dir) / "config.json")
            manager.load()
            manager.set_auth_record(create_password_record("2468"))
            self.assertTrue(manager.verify_password("2468"))
            self.assertFalse(manager.verify_password("1111"))

    def test_import_invalid_json_raises(self) -> None:
        with tempfile.TemporaryDirectory() as tmp_dir:
            manager = ConfigManager(Path(tmp_dir) / "config.json")
            invalid_path = Path(tmp_dir) / "invalid.json"
            invalid_path.write_text("{bad json", encoding="utf-8")
            with self.assertRaises(ConfigError):
                manager.import_from(invalid_path)


if __name__ == "__main__":
    unittest.main()
