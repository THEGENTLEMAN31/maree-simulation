#!/usr/bin/env python
"""Test Playwright automatisé — client web v3 (T13).

Lance le serveur v3 (ws://127.0.0.1:8766), sert le front web sur un HTTP
static, charge la page dans Chromium, vérifie :
  - connexion WS v3 (hello reçu, monde chargé, hash OK),
  - agents rendus (agentCount > 0),
  - zéro erreur JS console,
  - capture d'écran archivée.

Exécution : uv run python tests/v3/test_web_client.py
"""

from __future__ import annotations

import http.server
import socketserver
import subprocess
import sys
import threading
import time
from pathlib import Path

from playwright.sync_api import sync_playwright

ROOT = Path(__file__).resolve().parents[2]
WEB = ROOT / "web"
V3_SERVE = ROOT / "scripts" / "v3_serve.py"
WS_PORT = 8766
HTTP_PORT = 8998
SCREENSHOT = ROOT / "captures" / "t13_web_client.png"
SCREENSHOT.parent.mkdir(parents=True, exist_ok=True)

socketserver.TCPServer.allow_reuse_address = True


def wait_port(host: str, port: int, timeout: float = 30.0) -> None:
    import socket

    deadline = time.time() + timeout
    last_err = None
    while time.time() < deadline:
        try:
            with socket.create_connection((host, port), timeout=1.0):
                return
        except OSError as exc:
            last_err = exc
            time.sleep(0.25)
    raise TimeoutError(f"port {host}:{port} pas ouvert après {timeout}s ({last_err})")


class SilentHandler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, directory=str(WEB), **kwargs)

    def log_message(self, fmt, *args):  # silence
        pass


def main() -> int:
    # 1) Serveur HTTP statique pour le front web (importmap/ES modules).
    httpd = socketserver.TCPServer(("127.0.0.1", HTTP_PORT), SilentHandler)
    thread = threading.Thread(target=httpd.serve_forever, daemon=True)
    thread.start()

    # 2) Serveur v3 WebSocket.
    v3 = subprocess.Popen(
        [sys.executable, str(V3_SERVE), "--start-now", "--tick-ms", "120"],
        cwd=str(ROOT),
        stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT,
        text=True,
    )
    v3_log = Path("/tmp/v3serve_test.log")
    v3_log.write_text("")

    def _drain_v3() -> None:
        try:
            with v3_log.open("a", encoding="utf-8") as f:
                for line in v3.stdout or []:
                    f.write(line)
        except Exception:
            pass

    drain = threading.Thread(target=_drain_v3, daemon=True)
    drain.start()

    try:
        wait_port("127.0.0.1", WS_PORT, timeout=60.0)
        wait_port("127.0.0.1", HTTP_PORT)

        errors: list[str] = []
        console_errors: list[str] = []

        with sync_playwright() as p:
            browser = p.chromium.launch(headless=True, args=["--no-sandbox", "--disable-gpu"])
            context = browser.new_context(
                viewport={"width": 1440, "height": 900},
                accept_downloads=False,
            )
            page = context.new_page()

            page.on("console", lambda msg: console_errors.append(msg.text) if msg.type == "error" else None)
            page.on("pageerror", lambda exc: errors.append(str(exc)))

            page.goto(f"http://127.0.0.1:{HTTP_PORT}/index.html", wait_until="domcontentloaded")

            # Attendre la connexion WS, le monde et le rendu des agents.
            def maree_eval(expr: str):
                try:
                    return page.evaluate(expr)
                except Exception:
                    return None

            connected = world_ok = agent_count = None
            deadline = time.time() + 45.0
            while time.time() < deadline:
                connected = maree_eval("window.__maree__ ? window.__maree__.connected() : false")
                world_ok = maree_eval("window.__maree__ ? window.__maree__.worldReceived() : false")
                agent_count = maree_eval("window.__maree__ ? window.__maree__.agentCount() : 0")
                if connected and world_ok and agent_count > 0:
                    break
                time.sleep(0.5)

            if not (connected and world_ok and agent_count > 0):
                diag = maree_eval("({maree: typeof window.__maree__, errors: window.__maree_errors__ ? window.__maree_errors__.slice(-5) : []})")
                raise AssertionError(
                    f"état client non atteint: connected={connected} world_ok={world_ok} "
                    f"agent_count={agent_count} diag={diag}"
                )

            # Laisser passer quelques ticks pour le rendu + fumée.
            page.wait_for_timeout(800)

            agent_count = page.evaluate("window.__maree__.agentCount()")
            connected = page.evaluate("window.__maree__.connected()")
            world_ok = page.evaluate("window.__maree__.worldReceived()")
            run_id = page.evaluate("window.__maree__.runId()")
            tick = page.evaluate("window.__maree__.tick()")
            js_errors = page.evaluate("window.__maree_errors__")

            all_errors = errors + console_errors + [e for e in js_errors if e]

            page.screenshot(path=str(SCREENSHOT), full_page=True)
            browser.close()

        print(f"run_id={run_id} tick={tick} connected={connected} world_ok={world_ok} agents={agent_count}")
        print(f"capture : {SCREENSHOT} ({SCREENSHOT.stat().st_size} octets)")

        assert connected, "WS v3 non connecté"
        assert world_ok, "monde/hash non reçu"
        assert agent_count > 0, "aucun agent rendu"
        assert not all_errors, f"erreurs JS console : {all_errors[:10]}"

        print("GATES V3 WEB : OK (connexion, monde, agents, zéro erreur console)")
        return 0
    finally:
        v3.terminate()
        try:
            v3.wait(timeout=10)
        except subprocess.TimeoutExpired:
            v3.kill()
        httpd.shutdown()


if __name__ == "__main__":
    sys.exit(main())
