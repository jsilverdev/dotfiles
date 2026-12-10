#!/usr/bin/env python3
"""Tests for the Git bootstrap contract without exact-line string matching."""
from __future__ import annotations

import pathlib
import runpy
import unittest

VALIDATE = runpy.run_path(str(pathlib.Path(__file__).with_name("validate-manifests.py")))
validate_git_installer = VALIDATE["validate_git_installer"]
GIT_OPTIONS = VALIDATE["GIT_OPTIONS"]

GOOD_BOOTSTRAP = (
    'set "GIT_INSTALLER_ARGS=' + " ".join(sorted(GIT_OPTIONS)) + '"\n'
    'call :ensure_package Git.Git git "%GIT_INSTALLER_ARGS%"\n'
    'winget.exe install --id "%PACKAGE_ID%" --custom "%PACKAGE_CUSTOM_ARGS%"\n'
)


class GitBootstrapContractTests(unittest.TestCase):
    def test_expected_options_are_accepted(self) -> None:
        validate_git_installer(GOOD_BOOTSTRAP)

    def test_option_order_and_spacing_can_change(self) -> None:
        reordered = GOOD_BOOTSTRAP.replace(
            " ".join(sorted(GIT_OPTIONS)),
            "   ".join(reversed(sorted(GIT_OPTIONS))),
        ).replace("call :ensure_package", "call    :ensure_package")
        validate_git_installer(reordered)

    def test_missing_option_is_rejected(self) -> None:
        with self.assertRaisesRegex(ValueError, "lost required"):
            validate_git_installer(GOOD_BOOTSTRAP.replace("/o:CurlOption=WinSSL", ""))

    def test_missing_git_parameter_forwarding_is_rejected(self) -> None:
        with self.assertRaisesRegex(ValueError, "does not pass"):
            validate_git_installer(GOOD_BOOTSTRAP.replace('"%GIT_INSTALLER_ARGS%"', '"literal"'))

    def test_missing_custom_flag_is_rejected(self) -> None:
        with self.assertRaisesRegex(ValueError, "does not forward"):
            validate_git_installer(GOOD_BOOTSTRAP.replace('--custom "%PACKAGE_CUSTOM_ARGS%"', ""))


if __name__ == "__main__":
    unittest.main()
