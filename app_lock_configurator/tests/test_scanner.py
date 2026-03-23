from __future__ import annotations

import unittest

from app_lock_configurator.models import ApplicationRecord
from app_lock_configurator.process_monitor import normalize_executable_path
from app_lock_configurator.scanner import deduplicate_records, parse_display_icon


class ScannerTests(unittest.TestCase):
    def test_parse_display_icon_strips_icon_index(self) -> None:
        self.assertEqual(
            parse_display_icon('"C:\\Program Files\\Example\\example.exe",0'),
            "C:\\Program Files\\Example\\example.exe",
        )

    def test_deduplicate_prefers_unique_paths(self) -> None:
        records = [
            ApplicationRecord(name="Example", executable_path="C:/One/example.exe", source="registry"),
            ApplicationRecord(name="Example Duplicate", executable_path="C:/One/example.exe", source="start_menu"),
            ApplicationRecord(name="Missing Path", executable_path="", source="registry"),
            ApplicationRecord(name="Missing Path", executable_path="", source="registry"),
        ]
        deduped = deduplicate_records(records)
        self.assertEqual(len(deduped), 2)

    def test_normalize_executable_path(self) -> None:
        self.assertEqual(
            normalize_executable_path("C:/Program Files/App/app.exe"),
            "c:/program files/app/app.exe",
        )


if __name__ == "__main__":
    unittest.main()
