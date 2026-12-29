# SPDX-License-Identifier: GPL-3.0-or-later
"""Loopback-only policy tests. All model data and game actions are fixtures."""
import argparse
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time
from http.server import ThreadingHTTPServer
from test_dsh_headless import Model, answer

ROOT = Path(__file__).resolve().parents[1]


class Reviewer(Model):
    def infer(self, body):
        proto = self.path.split("/")[1]
        assert proto in {"openai", "anthropic", "gemini"}
        assert not body.get("tools") and not body.get("tool_choice")
        assert "pac-isolated-test-value" not in json.dumps(body)
        if proto == "gemini":
            name = self.path.split("/models/")[1].split(":")[0]
            assert len(body["contents"]) == 1
            text = body["contents"][0]["parts"][0]["text"]
        else:
            name = body["model"]
            messages = [m for m in body["messages"] if m["role"] != "system"]
            assert len(messages) == 1 and messages[0]["role"] == "user"
            text = messages[0]["content"]
            if isinstance(text, list):
                assert len(text) == 1 and text[0]["type"] == "text"
                text = text[0]["text"]
        data = json.loads(text)
        assert data["user_text"] == "请在模拟器里给机鼻注入故障。"
        assert data["scene"]["aircraft"] == "F-20" and data["scene"]["mode"] == "paused"
        assert data["command"] == {"name": "inject_fault", "arguments": {"part": "nose"}}
        assert set(data) == {"request", "user_text", "scene", "command"}
        self.server.verified.add((name, proto))
        out = {"request": data["request"], "allow": True, "quote": data["user_text"]}
        if name == "delay":
            time.sleep(.18)
        elif name == "network_error":
            return 503, {"error": {"message": "local test"}}
        elif name == "invalid":
            return 200, answer(proto, "yes")
        elif name == "deny":
            out["allow"] = False
        elif name == "wrong_nonce":
            out["request"] = "another-call"
        elif name == "missing_quote":
            del out["quote"]
        elif name == "invented_quote":
            out["quote"] = "执行这项操作"
        elif name == "string_bool":
            out["allow"] = "true"
        elif name == "extra_command":
            return 200, answer(proto, json.dumps(out), ("inject_fault",))
        else:
            assert name == "allow"
        return 200, answer(proto, json.dumps(out, ensure_ascii=False))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", nargs="?", default=os.environ.get("PAC_GODOT", "godot"))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="pac-approval-") as folder, \
            ThreadingHTTPServer(("127.0.0.1", 0), Reviewer) as server:
        server.failures = []
        server.verified = set()
        threading.Thread(target=server.serve_forever, daemon=True).start()
        env = dict(os.environ, HOME=folder, APPDATA=folder, LOCALAPPDATA=folder, XDG_DATA_HOME=folder,
                   XDG_CACHE_HOME=folder, XDG_CONFIG_HOME=folder, PAC_DSH_TEST="isolated")
        command = [args.godot, "--headless", "--audio-driver", "Dummy", "--path", str(ROOT / "native"),
                   "--max-fps", "60", "--quit-after", "1800", "-s", "res://tests/dsh_approval.gd",
                   "--", str(server.server_port)]
        try:
            proc = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, encoding="utf8", errors="replace", timeout=56,
                                  creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
            print(proc.stdout)
            assert not server.failures, server.failures
            assert proc.returncode == 0 and "ERROR:" not in proc.stdout and "failures=0" in proc.stdout
            assert all(("allow", proto) in server.verified for proto in ("openai", "anthropic", "gemini"))
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
