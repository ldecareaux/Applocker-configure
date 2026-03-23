from __future__ import annotations

import sys

from PySide6.QtWidgets import QApplication

from app_lock_configurator.config_manager import ConfigManager
from app_lock_configurator.constants import APP_NAME, get_config_path, get_log_path
from app_lock_configurator.logger import configure_logging
from app_lock_configurator.ui.main_window import MainWindow


def main() -> int:
    config_path = get_config_path()
    log_path = get_log_path()
    logger = configure_logging(log_path)
    config_manager = ConfigManager(config_path)
    config_manager.load()

    app = QApplication(sys.argv)
    app.setApplicationName(APP_NAME)
    window = MainWindow(
        config_manager=config_manager,
        logger=logger,
        config_path=config_path,
        log_path=log_path,
    )
    window.show()
    return app.exec()


if __name__ == "__main__":
    raise SystemExit(main())
