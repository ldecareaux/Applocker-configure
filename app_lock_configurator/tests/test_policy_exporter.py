from __future__ import annotations

import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

from app_lock_configurator.policy_exporter import (
    build_appcontrol_export_script,
    build_applocker_policy_xml,
    export_applocker_policy_xml,
)


LOCKED_APPS = [
    {
        "name": "Example App",
        "executable_path": r"C:\Program Files\Example App\example.exe",
        "source": "registry",
    },
    {
        "name": "Second App",
        "executable_path": r"C:\Tools\Second\second.exe",
        "source": "start_menu",
    },
]


class PolicyExporterTests(unittest.TestCase):
    def test_build_applocker_policy_xml_contains_deny_rules(self) -> None:
        xml_text = build_applocker_policy_xml(LOCKED_APPS)
        root = ET.fromstring(xml_text)
        self.assertEqual(root.tag, "AppLockerPolicy")
        collection = root.find("./RuleCollection")
        self.assertIsNotNone(collection)
        deny_rules = [rule for rule in collection.findall("FilePathRule") if rule.attrib.get("Action") == "Deny"]
        self.assertEqual(len(deny_rules), 2)

    def test_export_applocker_policy_xml_writes_file(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            output_path = Path(temp_dir) / "policy.xml"
            export_applocker_policy_xml(LOCKED_APPS, output_path)
            self.assertTrue(output_path.exists())
            xml_text = output_path.read_text(encoding="utf-8")
            self.assertIn("AppLockerPolicy", xml_text)
            self.assertIn(r"C:\Program Files\Example App\example.exe", xml_text)

    def test_build_appcontrol_export_script_uses_configci_cmdlets(self) -> None:
        script = build_appcontrol_export_script()
        self.assertIn("Import-Module ConfigCI", script)
        self.assertIn("New-CIPolicyRule -FilePathRule $path -Deny", script)
        self.assertIn("Merge-CIPolicy", script)
        self.assertIn("Set-RuleOption -FilePath $OutputPath -Option 3 -Delete", script)


if __name__ == "__main__":
    unittest.main()
