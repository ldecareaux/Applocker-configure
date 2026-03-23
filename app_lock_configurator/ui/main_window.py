from __future__ import annotations

from pathlib import Path

from PySide6.QtCore import Qt, QTimer
from PySide6.QtGui import QAction
from PySide6.QtWidgets import (
    QFileDialog,
    QHeaderView,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QMainWindow,
    QMessageBox,
    QPushButton,
    QPlainTextEdit,
    QStatusBar,
    QTableWidget,
    QTableWidgetItem,
    QToolBar,
    QVBoxLayout,
    QWidget,
)

from ..auth import AuthError, create_password_record
from ..models import ApplicationRecord, ProcessEvent
from ..policy_exporter import (
    PolicyExportError,
    export_appcontrol_policy_xml,
    export_applocker_policy_xml,
)
from ..process_monitor import ProcessMonitor, normalize_executable_path
from ..scanner import scan_installed_apps
from .auth_dialogs import PasswordSetupDialog, UnlockDialog


class MainWindow(QMainWindow):
    def __init__(self, config_manager, logger, config_path: Path, log_path: Path):
        super().__init__()
        self.config_manager = config_manager
        self.logger = logger
        self.config_path = config_path
        self.log_path = log_path
        self.records: list[ApplicationRecord] = []
        self.undetected_locked_entries: list[dict] = []

        self.setWindowTitle("App Lock Configurator")
        self.resize(1100, 760)

        self.search_input = QLineEdit()
        self.search_input.setPlaceholderText("Search apps by name or path...")
        self.search_input.textChanged.connect(self._apply_search_filter)

        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["Lock", "Application", "Executable Path", "Source"])
        self.table.horizontalHeader().setStretchLastSection(False)
        self.table.horizontalHeader().setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
        self.table.horizontalHeader().setSectionResizeMode(2, QHeaderView.ResizeMode.Stretch)
        self.table.setAlternatingRowColors(True)
        self.table.setSelectionBehavior(QTableWidget.SelectionBehavior.SelectRows)
        self.table.setEditTriggers(QTableWidget.EditTrigger.NoEditTriggers)

        self.log_view = QPlainTextEdit()
        self.log_view.setReadOnly(True)
        self.log_view.setPlaceholderText("Application logs will appear here.")

        self.monitor_button = QPushButton("Start Monitoring")
        self.monitor_button.clicked.connect(self._toggle_monitoring)

        self.refresh_button = QPushButton("Refresh Scan")
        self.refresh_button.clicked.connect(self.refresh_scan)

        self.save_button = QPushButton("Save Config")
        self.save_button.clicked.connect(self.save_settings)

        self.password_button = QPushButton("Set / Change Password")
        self.password_button.clicked.connect(self.change_password)

        controls = QHBoxLayout()
        controls.addWidget(QLabel("Search:"))
        controls.addWidget(self.search_input)
        controls.addWidget(self.refresh_button)
        controls.addWidget(self.save_button)
        controls.addWidget(self.password_button)
        controls.addWidget(self.monitor_button)

        central_layout = QVBoxLayout()
        central_layout.addLayout(controls)
        central_layout.addWidget(self.table)
        central_layout.addWidget(QLabel("Log Output"))
        central_layout.addWidget(self.log_view)

        central = QWidget()
        central.setLayout(central_layout)
        self.setCentralWidget(central)

        self.setStatusBar(QStatusBar())
        self._build_toolbar()

        poll_interval = int(self.config_manager.config["settings"]["poll_interval_seconds"])
        self.process_monitor = ProcessMonitor(
            logger=self.logger,
            locked_paths_provider=self.config_manager.get_locked_paths,
            poll_interval_seconds=poll_interval,
        )
        self.process_monitor.locked_app_detected.connect(self.handle_locked_process)
        self.process_monitor.monitor_error.connect(self._show_error)
        self.process_monitor.monitor_status.connect(self.statusBar().showMessage)

        self.log_timer = QTimer(self)
        self.log_timer.setInterval(2000)
        self.log_timer.timeout.connect(self.refresh_log_view)
        self.log_timer.start()

        if self.config_manager.config["settings"].get("scan_on_startup", True):
            self.refresh_scan()
        self.refresh_log_view()

        if self.config_manager.config["settings"].get("monitor_on_startup") and self.config_manager.has_password():
            self._start_monitoring(show_save_confirmation=False)

    def _build_toolbar(self) -> None:
        toolbar = QToolBar("Main")
        self.addToolBar(toolbar)

        import_action = QAction("Import Config", self)
        import_action.triggered.connect(self.import_config)
        export_config_action = QAction("Export Config (JSON)", self)
        export_config_action.triggered.connect(self.export_config)
        export_applocker_action = QAction("Export AppLocker XML", self)
        export_applocker_action.triggered.connect(self.export_applocker_xml)
        export_app_control_action = QAction("Export App Control XML", self)
        export_app_control_action.triggered.connect(self.export_app_control_xml)
        clear_logs_action = QAction("Clear Logs", self)
        clear_logs_action.triggered.connect(self.clear_logs)
        clear_unlocks_action = QAction("Clear Session Unlocks", self)
        clear_unlocks_action.triggered.connect(self.clear_session_unlocks)

        toolbar.addAction(import_action)
        toolbar.addAction(export_config_action)
        toolbar.addAction(export_applocker_action)
        toolbar.addAction(export_app_control_action)
        toolbar.addAction(clear_logs_action)
        toolbar.addAction(clear_unlocks_action)

    def refresh_scan(self) -> None:
        self.statusBar().showMessage("Scanning installed applications...")
        try:
            self.records = scan_installed_apps(self.logger)
            self._sync_undetected_entries()
            self._populate_table()
            self.statusBar().showMessage(f"Loaded {len(self.records)} applications.")
        except Exception as exc:
            self.logger.exception("Application scan failed.")
            self._show_error(f"Application scan failed: {exc}")

    def _sync_undetected_entries(self) -> None:
        detected_paths = {record.normalized_path() for record in self.records if record.executable_path}
        self.undetected_locked_entries = []
        for entry in self.config_manager.get_locked_apps():
            locked_path = normalize_executable_path(str(entry.get("executable_path", "")))
            if locked_path and locked_path not in detected_paths:
                self.undetected_locked_entries.append(entry)

    def _populate_table(self) -> None:
        locked_paths = self.config_manager.get_locked_paths()
        self.table.setRowCount(0)
        for row_index, record in enumerate(self.records):
            self.table.insertRow(row_index)

            checkbox_item = QTableWidgetItem()
            checkbox_item.setFlags(
                Qt.ItemFlag.ItemIsUserCheckable | Qt.ItemFlag.ItemIsEnabled | Qt.ItemFlag.ItemIsSelectable
            )
            if not record.executable_path:
                checkbox_item.setFlags(Qt.ItemFlag.ItemIsSelectable)
                checkbox_item.setToolTip("No executable path detected for this record.")
            else:
                checked = record.normalized_path() in locked_paths
                checkbox_item.setCheckState(Qt.CheckState.Checked if checked else Qt.CheckState.Unchecked)
            self.table.setItem(row_index, 0, checkbox_item)
            self.table.setItem(row_index, 1, QTableWidgetItem(record.name))
            path_item = QTableWidgetItem(record.executable_path or "[path not detected]")
            if not record.executable_path:
                path_item.setToolTip("This entry cannot be locked until a valid executable path is detected.")
            self.table.setItem(row_index, 2, path_item)
            self.table.setItem(row_index, 3, QTableWidgetItem(record.source))

    def _apply_search_filter(self) -> None:
        query = self.search_input.text().strip().lower()
        for row in range(self.table.rowCount()):
            name = (self.table.item(row, 1).text() if self.table.item(row, 1) else "").lower()
            path = (self.table.item(row, 2).text() if self.table.item(row, 2) else "").lower()
            self.table.setRowHidden(row, bool(query) and query not in name and query not in path)

    def change_password(self) -> None:
        dialog = PasswordSetupDialog(self)
        if dialog.exec():
            try:
                auth_record = create_password_record(dialog.get_password())
                self.config_manager.set_auth_record(auth_record)
                self.logger.info("Master password updated.")
                QMessageBox.information(self, "Password Updated", "The master PIN / password has been saved.")
            except AuthError as exc:
                self._show_error(str(exc))

    def _collect_locked_entries(self) -> list[dict]:
        locked_entries = list(self.undetected_locked_entries)
        for row, record in enumerate(self.records):
            checkbox = self.table.item(row, 0)
            if checkbox is None or not record.executable_path:
                continue
            if checkbox.checkState() == Qt.CheckState.Checked:
                locked_entries.append(record.to_dict())
        return locked_entries

    def save_settings(self) -> None:
        self._save_settings(show_confirmation=True)

    def _save_settings(self, show_confirmation: bool) -> None:
        locked_entries = self._collect_locked_entries()
        self.config_manager.set_locked_apps(locked_entries)
        self.logger.info("Saved %s locked application entries.", len(locked_entries))
        if show_confirmation:
            message = f"Saved configuration to {self.config_path}"
            if locked_entries and not self.config_manager.has_password():
                message += "\n\nA master PIN / password is still required before monitoring can enforce locks."
            QMessageBox.information(self, "Saved", message)

    def export_config(self) -> None:
        destination, _ = QFileDialog.getSaveFileName(
            self,
            "Export Configuration",
            str(self.config_path.parent / "app_lock_config_export.json"),
            "JSON Files (*.json)",
        )
        if not destination:
            return
        self._save_settings(show_confirmation=False)
        self.config_manager.export_to(Path(destination))
        QMessageBox.information(self, "Export Complete", f"Configuration exported to:\n{destination}")

    def _collect_policy_entries(self) -> list[dict]:
        locked_entries = self._collect_locked_entries()
        exportable_entries = [entry for entry in locked_entries if str(entry.get("executable_path", "")).strip()]
        if not exportable_entries:
            raise PolicyExportError("No locked applications with executable paths are selected.")
        return exportable_entries

    def export_applocker_xml(self) -> None:
        destination, _ = QFileDialog.getSaveFileName(
            self,
            "Export AppLocker XML",
            str(self.config_path.parent / "applocker-policy.xml"),
            "XML Files (*.xml)",
        )
        if not destination:
            return
        try:
            self._save_settings(show_confirmation=False)
            export_applocker_policy_xml(self._collect_policy_entries(), Path(destination))
            self.logger.info("Exported AppLocker XML to %s", destination)
            QMessageBox.information(
                self,
                "AppLocker XML Exported",
                "AppLocker XML exported successfully.\n\n"
                "This policy is intended for AppLocker import in Group Policy or local policy tools. "
                "It creates OS-level deny rules and does not preserve the app's PIN-based unlock flow.",
            )
        except Exception as exc:
            self._show_error(f"AppLocker XML export failed: {exc}")

    def export_app_control_xml(self) -> None:
        destination, _ = QFileDialog.getSaveFileName(
            self,
            "Export App Control XML",
            str(self.config_path.parent / "appcontrol-policy.xml"),
            "XML Files (*.xml)",
        )
        if not destination:
            return
        try:
            self._save_settings(show_confirmation=False)
            export_appcontrol_policy_xml(
                self._collect_policy_entries(),
                Path(destination),
                policy_name="App Lock Configurator Deny Policy",
            )
            self.logger.info("Exported App Control XML to %s", destination)
            QMessageBox.information(
                self,
                "App Control XML Exported",
                "App Control for Business XML exported successfully.\n\n"
                "This file is intended for WDAC/App Control for Business deployment in Intune or related Windows policy workflows. "
                "It creates OS-level deny rules and does not preserve the app's PIN-based unlock flow.",
            )
        except Exception as exc:
            self._show_error(f"App Control XML export failed: {exc}")

    def import_config(self) -> None:
        source, _ = QFileDialog.getOpenFileName(
            self,
            "Import Configuration",
            str(self.config_path.parent),
            "JSON Files (*.json)",
        )
        if not source:
            return
        try:
            self.config_manager.import_from(Path(source))
            self.logger.info("Imported configuration from %s", source)
            self.refresh_scan()
            QMessageBox.information(self, "Import Complete", f"Configuration imported from:\n{source}")
        except Exception as exc:
            self._show_error(f"Import failed: {exc}")

    def clear_logs(self) -> None:
        try:
            self.log_path.write_text("", encoding="utf-8")
            self.logger.info("Logs cleared by user.")
            self.refresh_log_view()
        except OSError as exc:
            self._show_error(f"Failed to clear logs: {exc}")

    def refresh_log_view(self) -> None:
        if not self.log_path.exists():
            self.log_view.setPlainText("")
            return
        try:
            lines = self.log_path.read_text(encoding="utf-8").splitlines()
            self.log_view.setPlainText("\n".join(lines[-200:]))
        except OSError as exc:
            self.log_view.setPlainText(f"Could not read log file: {exc}")

    def clear_session_unlocks(self) -> None:
        self.process_monitor.clear_session_unlocks()
        self.statusBar().showMessage("Session unlock cache cleared.")

    def _toggle_monitoring(self) -> None:
        if self.monitor_button.text().startswith("Start"):
            self._start_monitoring()
        else:
            self.process_monitor.stop()
            self.monitor_button.setText("Start Monitoring")

    def _start_monitoring(self, show_save_confirmation: bool = False) -> None:
        self._save_settings(show_confirmation=show_save_confirmation)
        if not self.config_manager.has_password():
            choice = QMessageBox.question(
                self,
                "Password Required",
                "Monitoring requires a master PIN / password. Create one now?",
            )
            if choice == QMessageBox.StandardButton.Yes:
                self.change_password()
            if not self.config_manager.has_password():
                return
        self.process_monitor.start()
        self.monitor_button.setText("Stop Monitoring")

    def handle_locked_process(self, event: ProcessEvent) -> None:
        display_path = event.executable_path
        dialog = UnlockDialog(event.name, display_path, self)
        allowed = False
        if dialog.exec():
            try:
                allowed = self.config_manager.verify_password(dialog.get_password())
            except AuthError as exc:
                self._show_error(str(exc))
                allowed = False

        if allowed:
            self.process_monitor.allow_for_session(event.executable_path)
            self.logger.info("Unlocked %s (pid=%s) for this session.", event.executable_path, event.pid)
            self.statusBar().showMessage(f"Unlocked {event.name} for this session.")
        else:
            self.logger.warning("Unlock denied for %s (pid=%s).", event.executable_path, event.pid)
            self.process_monitor.close_process(event.pid)
            QMessageBox.warning(
                self,
                "Application Closed",
                f"{event.name} was closed because it is locked.",
            )
        self.process_monitor.mark_resolved(event.pid)

    def _show_error(self, message: str) -> None:
        self.logger.error(message)
        QMessageBox.critical(self, "Error", message)

    def closeEvent(self, event) -> None:  # noqa: N802 - Qt API
        self.process_monitor.stop()
        super().closeEvent(event)
