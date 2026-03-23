from __future__ import annotations

from dataclasses import asdict, dataclass
from pathlib import Path


@dataclass(slots=True)
class ApplicationRecord:
    name: str
    executable_path: str
    source: str
    install_location: str = ""
    display_version: str = ""
    publisher: str = ""

    def normalized_path(self) -> str:
        if not self.executable_path:
            return ""
        return str(Path(self.executable_path).expanduser()).lower()

    def to_dict(self) -> dict:
        return asdict(self)


@dataclass(slots=True)
class ProcessEvent:
    pid: int
    name: str
    executable_path: str
