from __future__ import annotations

import unittest

from app_lock_configurator.auth import AuthError, create_password_record, verify_secret


class AuthTests(unittest.TestCase):
    def test_create_and_verify_password_record(self) -> None:
        record = create_password_record("1234")
        self.assertTrue(verify_secret("1234", record))
        self.assertFalse(verify_secret("9999", record))

    def test_empty_password_rejected(self) -> None:
        with self.assertRaises(AuthError):
            create_password_record("")


if __name__ == "__main__":
    unittest.main()
