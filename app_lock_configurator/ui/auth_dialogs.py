from __future__ import annotations

from PySide6.QtWidgets import (
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QLabel,
    QLineEdit,
    QMessageBox,
    QVBoxLayout,
)


class PasswordSetupDialog(QDialog):
    def __init__(self, parent=None):
        super().__init__(parent)
        self.setWindowTitle("Set Master PIN / Password")
        self.setModal(True)

        self.password_input = QLineEdit()
        self.password_input.setEchoMode(QLineEdit.EchoMode.Password)
        self.confirm_input = QLineEdit()
        self.confirm_input.setEchoMode(QLineEdit.EchoMode.Password)

        form = QFormLayout()
        form.addRow("PIN / Password:", self.password_input)
        form.addRow("Confirm:", self.confirm_input)

        buttons = QDialogButtonBox(
            QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel
        )
        buttons.accepted.connect(self._validate)
        buttons.rejected.connect(self.reject)

        layout = QVBoxLayout(self)
        layout.addWidget(QLabel("Choose the secret used to unlock protected apps."))
        layout.addLayout(form)
        layout.addWidget(buttons)

    def _validate(self) -> None:
        password = self.password_input.text()
        confirm = self.confirm_input.text()
        if len(password) < 4:
            QMessageBox.warning(self, "Invalid Password", "Use at least 4 characters.")
            return
        if password != confirm:
            QMessageBox.warning(self, "Mismatch", "The confirmation does not match.")
            return
        self.accept()

    def get_password(self) -> str:
        return self.password_input.text()


class UnlockDialog(QDialog):
    def __init__(self, app_name: str, executable_path: str, parent=None):
        super().__init__(parent)
        self.setWindowTitle("Unlock Application")
        self.setModal(True)

        self.password_input = QLineEdit()
        self.password_input.setEchoMode(QLineEdit.EchoMode.Password)

        form = QFormLayout()
        form.addRow("App:", QLabel(app_name))
        form.addRow("Path:", QLabel(executable_path))
        form.addRow("PIN / Password:", self.password_input)

        buttons = QDialogButtonBox(
            QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel
        )
        buttons.accepted.connect(self.accept)
        buttons.rejected.connect(self.reject)

        layout = QVBoxLayout(self)
        layout.addWidget(QLabel("This application is locked. Enter the master PIN / password to continue."))
        layout.addLayout(form)
        layout.addWidget(buttons)

    def get_password(self) -> str:
        return self.password_input.text()
