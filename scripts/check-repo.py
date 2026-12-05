#!/usr/bin/env python3
"""Check pinned build inputs without downloading or compiling anything."""

from __future__ import annotations

import hashlib
import re
import shlex
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_LICENSE_SHA256 = "c2386fe4d1c581905ad0f4f782ebf485c85c24499919bd203b50e83ac239c69f"
EXPECTED_ACTIONS = {
    "actions/checkout",
    "actions/upload-artifact",
    "actions/download-artifact",
    "actions/attest",
}


def fail(message: str) -> None:
    print(f"error: {message}", file=sys.stderr)
    raise SystemExit(1)


def read_env(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for number, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if "=" not in line:
            fail(f"{path.name}:{number}: expected KEY=value")
        key, value = line.split("=", 1)
        try:
            parts = shlex.split(value, comments=True)
        except ValueError as exc:
            fail(f"{path.name}:{number}: {exc}")
        values[key.strip()] = " ".join(parts)
    return values


def shell_array(text: str, name: str) -> list[str]:
    match = re.search(rf"(?ms)^{re.escape(name)}=\((.*?)^\)", text)
    if not match:
        fail(f"PKGBUILD has no {name} array")
    try:
        return shlex.split(match.group(1), comments=True)
    except ValueError as exc:
        fail(f"cannot parse {name}: {exc}")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    env = read_env(ROOT / "packaging/build.env")
    required = {
        "PLEAMAR_VERSION",
        "PLEAMAR_TAG",
        "PLEAMAR_COMMIT",
        "PLEAMAR_SOURCE_DATE_EPOCH",
        "PLEAMAR_ARCHIVE_SHA256",
        "PLEAMAR_LOCK_SHA256",
        "PLEAMAR_BUILD_IMAGE",
        "PLEAMAR_CODEGEN_FLAGS",
    }
    missing = sorted(required - env.keys())
    if missing:
        fail("build.env is missing " + ", ".join(missing))

    for key in ("PLEAMAR_ARCHIVE_SHA256", "PLEAMAR_LOCK_SHA256"):
        if not re.fullmatch(r"[0-9a-f]{64}", env[key]):
            fail(f"{key} is not a lowercase SHA-256")
    if not re.fullmatch(r"[0-9a-f]{40}", env["PLEAMAR_COMMIT"]):
        fail("PLEAMAR_COMMIT is not a full Git SHA-1")
    if not re.fullmatch(r"[0-9]+", env["PLEAMAR_SOURCE_DATE_EPOCH"]):
        fail("PLEAMAR_SOURCE_DATE_EPOCH is not an integer")
    if env["PLEAMAR_TAG"] != "v" + env["PLEAMAR_VERSION"]:
        fail("PLEAMAR_TAG does not match PLEAMAR_VERSION")
    if not env["PLEAMAR_BUILD_IMAGE"].startswith("archlinux:base-devel@sha256:"):
        fail("PLEAMAR_BUILD_IMAGE is not the pinned Arch base-devel image")

    flags = env["PLEAMAR_CODEGEN_FLAGS"]
    for required_flag in ("-C target-cpu=bdver2", "-C target-feature=-avx"):
        if required_flag not in flags:
            fail(f"PLEAMAR_CODEGEN_FLAGS lacks {required_flag}")
    for forbidden in ("-march=native", "x86-64-v3", "znver", "avx2"):
        if forbidden in flags.lower():
            fail(f"PLEAMAR_CODEGEN_FLAGS contains unsupported tuning: {forbidden}")

    pkgbuild = (ROOT / "packaging/PKGBUILD").read_text()
    if not re.search(rf"(?m)^pkgname=pleamar$", pkgbuild):
        fail("PKGBUILD must build the standalone pleamar package")
    if not re.search(rf"(?m)^pkgver={re.escape(env['PLEAMAR_VERSION'])}$", pkgbuild):
        fail("PKGBUILD pkgver differs from build.env")
    if "pleamar-wm" in pkgbuild or "marea-plm" in pkgbuild:
        fail("PKGBUILD must not build pleamar-wm or Marea")
    if env["PLEAMAR_ARCHIVE_SHA256"] not in pkgbuild:
        fail("PKGBUILD source checksum differs from build.env")
    if env["PLEAMAR_LOCK_SHA256"] not in pkgbuild:
        fail("PKGBUILD Cargo.lock checksum differs from build.env")
    if f"export SOURCE_DATE_EPOCH={env['PLEAMAR_SOURCE_DATE_EPOCH']}" not in pkgbuild:
        fail("PKGBUILD SOURCE_DATE_EPOCH differs from build.env")
    if "_codegen_flags='" + flags + "'" not in pkgbuild:
        fail("PKGBUILD codegen flags differ from build.env")
    if f"refs/tags/v{env['PLEAMAR_VERSION']}" not in pkgbuild and "refs/tags/v$pkgver" not in pkgbuild:
        fail("PKGBUILD source URL does not pin the upstream tag")

    sources = shell_array(pkgbuild, "source")
    checksums = shell_array(pkgbuild, "sha256sums")
    if len(sources) != len(checksums):
        fail("PKGBUILD source and sha256sums arrays differ in length")
    for source, checksum in zip(sources, checksums, strict=True):
        if "://" in source:
            continue
        path = ROOT / "packaging" / source
        if not path.is_file():
            fail(f"missing package source {path.relative_to(ROOT)}")
        actual = sha256(path)
        if checksum != actual:
            fail(
                f"checksum mismatch for packaging/{source}: "
                f"PKGBUILD has {checksum}, file has {actual}"
            )

    workflow = (ROOT / ".github/workflows/build.yml").read_text()
    if env["PLEAMAR_BUILD_IMAGE"] not in workflow:
        fail("workflow container image differs from build.env")
    uses = re.findall(r"(?m)^\s*uses:\s*([^\s#]+)", workflow)
    pinned: set[str] = set()
    for use in uses:
        if "@" not in use:
            fail(f"workflow action is not pinned: {use}")
        name, ref = use.rsplit("@", 1)
        if not re.fullmatch(r"[0-9a-f]{40}", ref):
            fail(f"workflow action is not pinned to a commit: {use}")
        pinned.add(name)
    if not EXPECTED_ACTIONS.issubset(pinned):
        fail("workflow is missing one or more required pinned Actions")
    if "id-token: write" not in workflow or "attestations: write" not in workflow:
        fail("workflow lacks attestation permissions")

    ignore = (ROOT / ".gitignore").read_text().splitlines()
    for pattern in (".cache/", "dist/", "packaging/src/", "*.pkg.tar.zst"):
        if pattern not in ignore:
            fail(f".gitignore lacks {pattern}")

    license_hash = sha256(ROOT / "LICENSE")
    if license_hash != EXPECTED_LICENSE_SHA256:
        fail("repository MIT LICENSE was changed")

    scene = (ROOT / "packaging/hello.plm").read_text()
    if not scene.startswith("// expect: ok\n"):
        fail("hello.plm must declare its expected check result")
    if not re.search(r"(?m)^language 0\.15$", scene):
        fail("hello.plm must use the pinned upstream language version")

    print("repository inputs: OK")
    print(f"upstream: pleamar {env['PLEAMAR_VERSION']} ({env['PLEAMAR_COMMIT']})")
    print(f"target: x86_64 / bdver2 / no 256-bit AVX")
    print(f"build image: {env['PLEAMAR_BUILD_IMAGE']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
