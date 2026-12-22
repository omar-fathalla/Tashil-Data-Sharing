#!/usr/bin/env python3
import json
import re
import tempfile
import unittest
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from flutter_web_postprocess import (  # noqa: E402
    HASHED_MAIN_JS_RE,
    hash_main_js,
    hashed_main_js_name,
    postprocess,
)

REPO = Path(__file__).resolve().parent.parent

# Shape of the buildConfig line emitted by Flutter 3.41 / 3.50 (dart2js + canvaskit).
BOOTSTRAP = (
    'if (!window._flutter) { window._flutter = {}; }\n'
    '_flutter.buildConfig = {"engineRevision":"abc","builds":[{"compileTarget":"dart2js",'
    '"renderer":"canvaskit","mainJsPath":"main.dart.js"},{}]};\n'
    'load(){const d=e.mainJsPath??"main.dart.js";}\n'
    '_flutter.loader.load({\n  serviceWorkerSettings: {\n    serviceWorkerVersion: "1"\n  }\n});\n'
)


def _make_build(tmp: str, main_js: bytes | None = b"console.log('app v1');") -> tuple[Path, Path]:
    build = Path(tmp) / "web"
    build.mkdir()
    sw_src = Path(tmp) / "kill.js"
    sw_src.write_text("unregister; caches.delete;", encoding="utf-8")
    (build / "version.json").write_text("{}", encoding="utf-8")
    (build / "index.html").write_text(
        '<html data-app-version="__TASHIL_APP_VERSION__"></html>', encoding="utf-8"
    )
    (build / "flutter_bootstrap.js").write_text(BOOTSTRAP, encoding="utf-8")
    if main_js is not None:
        (build / "main.dart.js").write_bytes(main_js)
    return build, sw_src


class PostprocessTest(unittest.TestCase):
    def test_stamps_version_copies_sw_and_strips_registration(self):
        with tempfile.TemporaryDirectory() as tmp:
            build = Path(tmp) / "web"
            build.mkdir()
            sw_src = Path(tmp) / "kill.js"
            sw_src.write_text("/*kill*/\nself.skipWaiting();\ncaches.delete;\nunregister;\n", encoding="utf-8")
            (build / "version.json").write_text('{"app_name":"tashil_web","version":"1.0.0"}', encoding="utf-8")
            (build / "index.html").write_text(
                '<html data-app-version="__TASHIL_APP_VERSION__"><body></body></html>',
                encoding="utf-8",
            )
            (build / "flutter_bootstrap.js").write_text(
                '_flutter.loader.load({\n  serviceWorkerSettings: {\n    serviceWorkerVersion: "123" /* dep */\n  }\n});\n',
                encoding="utf-8",
            )
            postprocess(build, "171", sw_src)
            self.assertIn("unregister", (build / "flutter_service_worker.js").read_text(encoding="utf-8"))
            self.assertIn("caches.delete", (build / "flutter_service_worker.js").read_text(encoding="utf-8"))
            ver = json.loads((build / "version.json").read_text(encoding="utf-8"))
            self.assertEqual(ver["app_version"], "171")
            self.assertEqual(ver["app_name"], "tashil_web")
            html = (build / "index.html").read_text(encoding="utf-8")
            self.assertIn('data-app-version="171"', html)
            self.assertNotIn("__TASHIL_APP_VERSION__", html)
            boot = (build / "flutter_bootstrap.js").read_text(encoding="utf-8")
            self.assertNotIn("serviceWorkerSettings", boot)
            self.assertIn("_flutter.loader.load({", boot)

    def test_rejects_non_numeric_version(self):
        with tempfile.TemporaryDirectory() as tmp:
            build = Path(tmp) / "web"
            build.mkdir()
            sw_src = Path(tmp) / "kill.js"
            sw_src.write_text("x", encoding="utf-8")
            with self.assertRaises(SystemExit):
                postprocess(build, "nope", sw_src)


class HashMainJsTest(unittest.TestCase):
    def test_copies_bundle_to_hashed_name_and_points_bootstrap_at_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            build, sw_src = _make_build(tmp)
            postprocess(build, "200", sw_src)
            content = b"console.log('app v1');"
            name = hashed_main_js_name(content)
            self.assertRegex(name, HASHED_MAIN_JS_RE)
            self.assertEqual((build / name).read_bytes(), content)
            # Original kept as a no-cache fallback.
            self.assertEqual((build / "main.dart.js").read_bytes(), content)
            boot = (build / "flutter_bootstrap.js").read_text(encoding="utf-8")
            self.assertIn(f'"mainJsPath":"{name}"', boot)
            self.assertNotIn('"mainJsPath":"main.dart.js"', boot)
            # Loader's own default (not the buildConfig) is left alone.
            self.assertIn('mainJsPath??"main.dart.js"', boot)
            self.assertNotIn("serviceWorkerSettings", boot)

    def test_new_content_gets_new_name_and_stale_hashed_files_are_removed(self):
        with tempfile.TemporaryDirectory() as tmp:
            build, _ = _make_build(tmp, b"v1")
            first = hash_main_js(build)
            (build / "main.dart.js").write_bytes(b"v2")
            (build / "flutter_bootstrap.js").write_text(BOOTSTRAP, encoding="utf-8")
            second = hash_main_js(build)
            self.assertNotEqual(first, second)
            self.assertFalse((build / first).exists())
            self.assertTrue((build / second).exists())

    def test_same_content_same_name(self):
        self.assertEqual(hashed_main_js_name(b"x"), hashed_main_js_name(b"x"))

    def test_fails_when_bootstrap_format_changes(self):
        with tempfile.TemporaryDirectory() as tmp:
            build, _ = _make_build(tmp)
            (build / "flutter_bootstrap.js").write_text("_flutter.loader.load({});", encoding="utf-8")
            with self.assertRaises(SystemExit):
                hash_main_js(build)

    def test_no_main_js_is_a_no_op(self):
        with tempfile.TemporaryDirectory() as tmp:
            build, _ = _make_build(tmp, main_js=None)
            self.assertIsNone(hash_main_js(build))
            self.assertIn('"mainJsPath":"main.dart.js"', (build / "flutter_bootstrap.js").read_text())

    def test_hashed_name_pattern_excludes_other_bundles(self):
        for other in ("main.dart.js", "main.dart.js_1.part.js", "main.dart.mjs", "main.abc.dart.js"):
            self.assertIsNone(HASHED_MAIN_JS_RE.match(other), other)


class FirebaseCacheHeadersTest(unittest.TestCase):
    """Guards the TDS-38 caching contract in firebase.json."""

    def setUp(self):
        cfg = json.loads((REPO / "firebase.json").read_text(encoding="utf-8"))
        self.rules = cfg["hosting"]["headers"]

    def _cache_control(self, source):
        values = [
            h["value"]
            for r in self.rules
            if r["source"] == source
            for h in r["headers"]
            if h["key"].lower() == "cache-control"
        ]
        self.assertEqual(len(values), 1, f"expected one Cache-Control rule for {source}")
        return values[0]

    def _global_header(self, key):
        values = [
            h["value"]
            for r in self.rules
            if r["source"] == "**"
            for h in r["headers"]
            if h["key"].lower() == key.lower()
        ]
        self.assertEqual(len(values), 1, f"expected one global {key} header")
        return values[0]

    def test_security_headers_on_every_response(self):
        """TDS-31: hardened headers on every Hosting response."""
        self.assertEqual(self._global_header("X-Content-Type-Options"), "nosniff")
        self.assertEqual(self._global_header("X-Frame-Options"), "DENY")
        self.assertEqual(self._global_header("Referrer-Policy"), "strict-origin-when-cross-origin")
        pp = self._global_header("Permissions-Policy")
        for feature in ("camera=()", "microphone=()", "geolocation=()"):
            self.assertIn(feature, pp)
        hsts = self._global_header("Strict-Transport-Security")
        self.assertIn("includeSubDomains", hsts)
        self.assertRegex(hsts, r"max-age=(\d{8,})")

    def test_csp_blocks_inline_script_and_allows_flutter(self):
        csp = self._global_header("Content-Security-Policy")
        directives = {
            d.strip().split()[0]: d.strip().split()[1:]
            for d in csp.split(";")
            if d.strip()
        }
        script = directives["script-src"]
        # No inline / eval script: the boot logic lives in web/tashil_boot.js.
        self.assertNotIn("'unsafe-inline'", script)
        self.assertNotIn("'unsafe-eval'", script)
        # CanvasKit: wasm compile + engine files from gstatic.
        self.assertIn("'wasm-unsafe-eval'", script)
        self.assertIn("https://www.gstatic.com", script)
        self.assertIn("https://fonts.gstatic.com", directives["font-src"])
        self.assertIn("https://fonts.googleapis.com", directives["style-src"])
        # API (Cloud Run, different origin) + fonts/canvaskit fetches + tenant logos.
        self.assertIn("https:", directives["connect-src"])
        self.assertEqual(directives["frame-ancestors"], ["'none'"])
        self.assertEqual(directives["object-src"], ["'none'"])
        self.assertEqual(directives["base-uri"], ["'self'"])

    def test_index_html_has_no_inline_script(self):
        html = (REPO / "tashil_web" / "web" / "index.html").read_text(encoding="utf-8")
        for m in re.finditer(r"<script\b([^>]*)>(.*?)</script>", html, flags=re.S | re.I):
            self.assertIn("src=", m.group(1), "inline <script> would be blocked by the CSP")
            self.assertEqual(m.group(2).strip(), "")
        self.assertNotRegex(html, r"\son[a-z]+\s*=", "inline event handlers are blocked by the CSP")

    def test_same_origin_api_rewrite_and_canonical_host_redirect(self):
        """TDS-33: /api/** rewrites to Cloud Run and tashil_boot.js unifies data.sw-point.com."""
        cfg = json.loads((REPO / "firebase.json").read_text(encoding="utf-8"))
        rewrites = cfg["hosting"]["rewrites"]
        api_rewrites = [r for r in rewrites if r.get("source") == "/api/**"]
        self.assertEqual(len(api_rewrites), 1)
        self.assertEqual(api_rewrites[0]["run"]["serviceId"], "tashil-backend")

        boot = (REPO / "tashil_web" / "web" / "tashil_boot.js").read_text(encoding="utf-8")
        self.assertIn("data.sw-point.com", boot)
        self.assertIn("https://www.data.sw-point.com", boot)
        self.assertIn("window.location.replace", boot)
        self.assertIn("window.location.pathname", boot)
        self.assertIn("window.location.search", boot)
        self.assertIn("window.location.hash", boot)

    def test_hashed_bundle_is_immutable_and_last(self):
        self.assertEqual(self._cache_control("/main.*.dart.js"), "public, max-age=31536000, immutable")
        # Later rules win in Firebase Hosting; keep the immutable rule after the catch-all ones.
        self.assertEqual(self.rules[-1]["source"], "/main.*.dart.js")

    def test_entry_files_revalidate_and_are_edge_cacheable(self):
        for source in ("/", "/@(index.html|flutter_bootstrap.js|tashil_boot.js|main.dart.js|version.json|flutter_service_worker.js)"):
            cc = self._cache_control(source)
            # Browser revalidates on every load (new deploys picked up immediately)...
            self.assertIn("max-age=0", cc)
            self.assertIn("must-revalidate", cc)
            # ...but the CDN may store it so it can answer If-None-Match with 304.
            # `no-cache` / `private` make Firebase Hosting skip the edge cache -> always 200.
            self.assertIn("public", cc)
            self.assertIn("s-maxage=", cc)
            self.assertNotIn("no-cache", cc)
            self.assertNotIn("immutable", cc)


if __name__ == "__main__":
    unittest.main()
