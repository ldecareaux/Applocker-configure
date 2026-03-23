from __future__ import annotations

import os
import sys
from pathlib import Path
from typing import Iterable

from .models import ApplicationRecord

try:
    import winreg  # type: ignore
except ImportError:  # pragma: no cover - non-Windows fallback
    winreg = None

try:  # pragma: no cover - Windows-only dependency
    import win32com.client  # type: ignore
except ImportError:  # pragma: no cover - non-Windows fallback
    win32com = None

UNINSTALL_REGISTRY_PATHS = [
    r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
]

START_MENU_DIRS = [
    Path(os.environ.get("ProgramData", "")) / "Microsoft/Windows/Start Menu/Programs",
    Path(os.environ.get("APPDATA", "")) / "Microsoft/Windows/Start Menu/Programs",
]

COMMON_INSTALL_DIRS = [
    Path(os.environ.get("ProgramFiles", "")),
    Path(os.environ.get("ProgramFiles(x86)", "")),
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs",
]

SKIP_EXECUTABLE_KEYWORDS = {
    "uninstall",
    "unin",
    "update",
    "updater",
    "crash",
    "helper",
    "setup",
    "install",
}


def normalize_path(path: str) -> str:
    return str(Path(path).expanduser()).lower() if path else ""


def parse_display_icon(value: str) -> str:
    if not value:
        return ""
    cleaned = value.strip().strip('"')
    if "," in cleaned:
        cleaned = cleaned.split(",", 1)[0].strip().strip('"')
    return cleaned if cleaned.lower().endswith(".exe") else ""


def _iter_registry_apps(logger) -> Iterable[ApplicationRecord]:
    if sys.platform != "win32" or winreg is None:
        return []

    results: list[ApplicationRecord] = []
    hives = [winreg.HKEY_LOCAL_MACHINE, winreg.HKEY_CURRENT_USER]
    access_flags = [0, getattr(winreg, "KEY_WOW64_32KEY", 0), getattr(winreg, "KEY_WOW64_64KEY", 0)]

    for hive in hives:
        for base_path in UNINSTALL_REGISTRY_PATHS:
            for access_flag in access_flags:
                try:
                    root = winreg.OpenKey(hive, base_path, 0, winreg.KEY_READ | access_flag)
                except OSError:
                    continue

                index = 0
                while True:
                    try:
                        subkey_name = winreg.EnumKey(root, index)
                        index += 1
                    except OSError:
                        break

                    try:
                        subkey = winreg.OpenKey(root, subkey_name)
                    except OSError:
                        continue

                    values = {}
                    for field in ["DisplayName", "DisplayIcon", "InstallLocation", "DisplayVersion", "Publisher"]:
                        try:
                            values[field] = winreg.QueryValueEx(subkey, field)[0]
                        except OSError:
                            values[field] = ""

                    display_name = str(values.get("DisplayName", "")).strip()
                    if not display_name:
                        continue

                    exe_candidates = _resolve_registry_executables(
                        display_name,
                        str(values.get("DisplayIcon", "")),
                        str(values.get("InstallLocation", "")),
                    )

                    if not exe_candidates:
                        results.append(
                            ApplicationRecord(
                                name=display_name,
                                executable_path="",
                                source="registry",
                                install_location=str(values.get("InstallLocation", "")),
                                display_version=str(values.get("DisplayVersion", "")),
                                publisher=str(values.get("Publisher", "")),
                            )
                        )
                        continue

                    for exe_path in exe_candidates:
                        label = display_name
                        exe_name = Path(exe_path).name
                        if len(exe_candidates) > 1:
                            label = f"{display_name} ({exe_name})"
                        results.append(
                            ApplicationRecord(
                                name=label,
                                executable_path=exe_path,
                                source="registry",
                                install_location=str(values.get("InstallLocation", "")),
                                display_version=str(values.get("DisplayVersion", "")),
                                publisher=str(values.get("Publisher", "")),
                            )
                        )
    logger.info("Registry scan found %s records before dedupe.", len(results))
    return results


def _resolve_registry_executables(
    display_name: str,
    display_icon: str,
    install_location: str,
) -> list[str]:
    candidates: list[str] = []
    icon_path = parse_display_icon(display_icon)
    if icon_path and Path(icon_path).exists():
        candidates.append(icon_path)

    if install_location and Path(install_location).exists():
        candidates.extend(find_executables_in_directory(Path(install_location), preferred_name=display_name))

    seen: set[str] = set()
    deduped: list[str] = []
    for candidate in candidates:
        key = normalize_path(candidate)
        if key and key not in seen:
            seen.add(key)
            deduped.append(str(Path(candidate)))
    return deduped[:5]


def find_executables_in_directory(directory: Path, preferred_name: str = "") -> list[str]:
    if not directory.exists():
        return []

    preferred_terms = {term.lower() for term in preferred_name.replace("-", " ").split() if term}
    ranked: list[tuple[int, str]] = []
    for path in list(directory.glob("*.exe")) + list(directory.glob("*/*.exe")):
        name = path.name.lower()
        if any(keyword in name for keyword in SKIP_EXECUTABLE_KEYWORDS):
            continue
        score = 0
        for term in preferred_terms:
            if term in name:
                score += 2
        if path.stem.lower() == directory.name.lower():
            score += 3
        ranked.append((score, str(path)))

    ranked.sort(key=lambda item: (-item[0], item[1].lower()))
    return [path for _, path in ranked[:5]]


def _iter_start_menu_apps(logger) -> Iterable[ApplicationRecord]:
    if sys.platform != "win32" or win32com is None:
        return []

    records: list[ApplicationRecord] = []
    shell = win32com.client.Dispatch("WScript.Shell")
    for start_menu_dir in START_MENU_DIRS:
        if not start_menu_dir.exists():
            continue
        for shortcut_path in start_menu_dir.rglob("*.lnk"):
            try:
                shortcut = shell.CreateShortcut(str(shortcut_path))
                target = str(shortcut.Targetpath or "").strip()
            except Exception as exc:  # pragma: no cover - COM errors are Windows-specific
                logger.warning("Failed to read shortcut %s: %s", shortcut_path, exc)
                continue

            if not target.lower().endswith(".exe"):
                continue
            display_name = shortcut_path.stem
            records.append(
                ApplicationRecord(
                    name=display_name,
                    executable_path=target,
                    source="start_menu",
                    install_location=str(Path(target).parent),
                )
            )
    logger.info("Start Menu scan found %s records before dedupe.", len(records))
    return records


def _iter_common_directory_apps(logger) -> Iterable[ApplicationRecord]:
    if sys.platform != "win32":
        return []

    results: list[ApplicationRecord] = []
    for install_root in COMMON_INSTALL_DIRS:
        if not install_root or not install_root.exists():
            continue
        try:
            children = [child for child in install_root.iterdir() if child.is_dir()]
        except OSError as exc:
            logger.warning("Cannot enumerate %s: %s", install_root, exc)
            continue

        for child in children:
            for exe_path in find_executables_in_directory(child, preferred_name=child.name):
                label = child.name
                exe_name = Path(exe_path).name
                if Path(exe_path).stem.lower() != child.name.lower():
                    label = f"{child.name} ({exe_name})"
                results.append(
                    ApplicationRecord(
                        name=label,
                        executable_path=exe_path,
                        source="common_dirs",
                        install_location=str(child),
                    )
                )
    logger.info("Common directory scan found %s records before dedupe.", len(results))
    return results


def deduplicate_records(records: Iterable[ApplicationRecord]) -> list[ApplicationRecord]:
    deduped: list[ApplicationRecord] = []
    by_path: set[str] = set()
    by_name_without_path: set[tuple[str, str]] = set()

    for record in records:
        path_key = record.normalized_path()
        if path_key:
            if path_key in by_path:
                continue
            by_path.add(path_key)
        else:
            name_key = (record.name.strip().lower(), record.source)
            if name_key in by_name_without_path:
                continue
            by_name_without_path.add(name_key)
        deduped.append(record)

    deduped.sort(key=lambda item: (item.name.lower(), item.executable_path.lower(), item.source))
    return deduped


def scan_installed_apps(logger) -> list[ApplicationRecord]:
    if sys.platform != "win32":
        logger.warning("Installed application scanning is only available on Windows.")
        return []

    records: list[ApplicationRecord] = []
    records.extend(_iter_registry_apps(logger))
    records.extend(_iter_start_menu_apps(logger))
    records.extend(_iter_common_directory_apps(logger))
    deduped = deduplicate_records(records)
    logger.info("Application scan completed with %s unique records.", len(deduped))
    return deduped
