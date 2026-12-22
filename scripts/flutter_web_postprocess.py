#!/usr/bin/env python3
"""Make a Flutter web build take over from a stale service worker.

Copies the kill-switch SW, writes app_version into version.json, stamps
index.html, and removes Flutter's serviceWorkerSettings so the new page
does not re-register a worker.

Also content-hashes the dart2js bundle (TDS-38): main.dart.js is copied to
main.<sha256[:16]>.dart.js and flutter_bootstrap.js's buildConfig.mainJsPath is
pointed at it, so firebase.json can serve the ~1.2 MB bundle as
`immutable` for a year while the small entry files keep revalidating. A new
build produces a new name, so a deploy can never serve a stale bundle.
"""
from __future__ import annotations

import hashlib
import json
import re
import shutil
import sys
from pathlib import Path

MAIN_JS = "main.dart.js"
# Matches the names produced by hash_main_js (and only those): main.<16 hex>.dart.js.
HASHED_MAIN_JS_RE = re.compile(r"^main\.[0-9a-f]{16}\.dart\.js$")
_MAIN_JS_PATH_RE = re.compile(r'("mainJsPath"\s*:\s*")main\.dart\.js(")')


def hashed_main_js_name(content: bytes) -> str:
    return f"main.{hashlib.sha256(content).hexdigest()[:16]}.dart.js"


def hash_main_js(build_web: Path) -> str | None:
    """Copy main.dart.js to a content-hashed name and point flutter_bootstrap.js at it.

    Returns the hashed file name, or None when the build has no main.dart.js (e.g. wasm-only).
    main.dart.js itself is kept (no-cache) as a fallback for anything that still asks for it.
    """
    main_js = build_web / MAIN_JS
    if not main_js.is_file():
        return None
    bootstrap = build_web / "flutter_bootstrap.js"
    if not bootstrap.is_file():
        raise SystemExit(f"flutter_bootstrap.js missing next to {MAIN_JS}: {bootstrap}")

    for stale in build_web.iterdir():
        if HASHED_MAIN_JS_RE.match(stale.name):
            stale.unlink()

    content = main_js.read_bytes()
    name = hashed_main_js_name(content)
    (build_web / name).write_bytes(content)

    js = bootstrap.read_text(encoding="utf-8")
    js2, n = _MAIN_JS_PATH_RE.subn(lambda m: f"{m.group(1)}{name}{m.group(2)}", js)
    if n == 0:
        # Fail the build instead of shipping a bootstrap that loads the un-hashed bundle
        # (which would silently fall back to the old re-download-every-visit behaviour).
        raise SystemExit(
            'flutter_bootstrap.js has no "mainJsPath":"main.dart.js" entry; '
            "Flutter changed its buildConfig format - update hash_main_js."
        )
    bootstrap.write_text(js2, encoding="utf-8")
    return name


def postprocess(build_web: Path, app_version: str, kill_switch: Path) -> None:
    if not build_web.is_dir():
        raise SystemExit(f"build dir missing: {build_web}")
    if not str(app_version).isdigit():
        raise SystemExit(f"APP_VERSION must be a number, got {app_version!r}")
    if not kill_switch.is_file():
        raise SystemExit(f"kill-switch SW missing: {kill_switch}")

    dest_sw = build_web / "flutter_service_worker.js"
    shutil.copyfile(kill_switch, dest_sw)

    version_path = build_web / "version.json"
    data = {}
    if version_path.is_file():
        try:
            data = json.loads(version_path.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                data = {}
        except json.JSONDecodeError:
            data = {}
    data["app_version"] = str(app_version)
    version_path.write_text(json.dumps(data, separators=(",", ":")), encoding="utf-8")

    index = build_web / "index.html"
    if index.is_file():
        html = index.read_text(encoding="utf-8")
        html = html.replace("__TASHIL_APP_VERSION__", str(app_version))
        index.write_text(html, encoding="utf-8")

    bootstrap = build_web / "flutter_bootstrap.js"
    if bootstrap.is_file():
        js = bootstrap.read_text(encoding="utf-8")
        js2, n = re.subn(
            r"\s*serviceWorkerSettings:\s*\{.*?\},?",
            "",
            js,
            count=1,
            flags=re.S,
        )
        if n:
            bootstrap.write_text(js2, encoding="utf-8")

    hash_main_js(build_web)


def main(argv: list[str]) -> int:
    if len(argv) != 4:
        print("usage: flutter_web_postprocess.py <build/web> <APP_VERSION> <kill-switch.js>", file=sys.stderr)
        return 2
    postprocess(Path(argv[1]), argv[2], Path(argv[3]))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
