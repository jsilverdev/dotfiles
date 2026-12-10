#!/usr/bin/env python3
"""Check managed package manifests and required bootstrap behavior."""
from __future__ import annotations

import csv
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parents[2]

GIT_OPTIONS = frozenset(
    {
        "/Components=gitlfs,assoc,windowsterminal",
        "/o:SSHOption=ExternalOpenSSH",
        "/o:CurlOption=WinSSL",
        "/o:CRLFOption=CRLFCommitAsIs",
    }
)


def validate_git_installer(bootstrap: str) -> None:
    """Verify the Git install contract without depending on option order or spacing."""
    declaration = re.search(
        r'^\s*set\s+"GIT_INSTALLER_ARGS=([^"\r\n]+)"\s*$',
        bootstrap,
        flags=re.IGNORECASE | re.MULTILINE,
    )
    if declaration is None:
        raise ValueError("bootstrap.cmd does not define Git installer options")

    actual_options = set(declaration.group(1).split())
    missing = GIT_OPTIONS - actual_options
    if missing:
        raise ValueError("bootstrap.cmd lost required Git installer options: " + ", ".join(sorted(missing)))

    if not re.search(
        r'^\s*call\s+:ensure_package\s+Git\.Git\s+git\s+"%GIT_INSTALLER_ARGS%"',
        bootstrap,
        flags=re.IGNORECASE | re.MULTILINE,
    ):
        raise ValueError("bootstrap.cmd does not pass the Git installer options to ensure_package")

    if not re.search(
        r'\bwinget\.exe\s+install\b[^\r\n]*\s+--custom\s+"%PACKAGE_CUSTOM_ARGS%"',
        bootstrap,
        flags=re.IGNORECASE,
    ):
        raise ValueError("bootstrap.cmd does not forward custom installer arguments to WinGet")


def validate(root: pathlib.Path) -> None:
    with (root / "scripts/windows/managed-apps.csv").open(newline="", encoding="utf-8") as handle:
        reader = csv.DictReader(handle)
        if set(reader.fieldnames or []) != {"Category", "Name", "AppId", "Alias", "Scope"}:
            raise ValueError("managed-apps.csv has an invalid schema")
        apps = list(reader)

    if not apps:
        raise ValueError("managed-apps.csv is empty")
    ids = [row["AppId"] for row in apps]
    if not all(ids) or len(ids) != len(set(ids)):
        raise ValueError("managed-apps.csv contains empty or duplicate AppId values")

    core = [row for row in apps if row["Category"] == "core"]
    if not core or any(not row["Alias"] for row in core):
        raise ValueError("every core WinGet app must define an Alias")
    if any(row["Scope"] != "user" for row in core):
        raise ValueError("every core WinGet app must use user scope")
    if any(row["Category"] not in {"core", "workstation", "optional"} for row in apps):
        raise ValueError("managed-apps.csv contains an unknown category")

    bootstrap = (root / "bootstrap.cmd").read_text(encoding="utf-8")
    validate_git_installer(bootstrap)

    for name in ("packages-debian.txt", "packages-arch.txt", "required-commands.txt"):
        path = root / "scripts/linux" / name
        lines = [
            line.strip()
            for line in path.read_text(encoding="utf-8").splitlines()
            if line.strip() and not line.lstrip().startswith("#")
        ]
        if not lines:
            raise ValueError(f"{name} is empty")
        if len(lines) != len(set(lines)):
            raise ValueError(f"{name} contains duplicates")

    # APT accepts ASCII-armored keyrings with .asc or binary with .gpg.
    linux_installer = (root / "install.sh").read_text(encoding="utf-8")
    if (
        "mise-archive-keyring.asc" not in linux_installer
        or "signed-by=/etc/apt/keyrings/mise-archive-keyring.asc" not in linux_installer
    ):
        raise ValueError("mise APT repository must reference the ASCII-armored .asc keyring")
    if "mise-archive-keyring.pub" in linux_installer:
        raise ValueError("mise APT repository uses a nonstandard .pub keyring extension")


if __name__ == "__main__":
    try:
        validate(ROOT)
    except ValueError as error:
        raise SystemExit(str(error)) from error
    print("manifest-validation-ok")
