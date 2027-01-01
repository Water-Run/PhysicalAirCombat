# SPDX-License-Identifier: GPL-3.0-or-later
"""Run real DSH HTTP requests against a loopback-only image counter.

This uses the editor binary in headless script mode. It does not start the
game, read a user's profile, capture the screen, or contact an LLM provider.
"""
import argparse
import base64
import io
import json
import os
import subprocess
import tempfile
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
KEY = "pac-isolated-test-value"


def count_marks(encoded, mime):
    raw = base64.b64decode(encoded, validate=True)
    with Image.open(io.BytesIO(raw)) as image:
        assert image.size == (64, 48) and mime == f"image/{image.format.lower()}"
        scan = image.convert("RGB").crop((0, 24, image.width, 25))
        pixels = [scan.getpixel((x, 0)) == (255, 0, 0) for x in range(scan.width)]
    return sum(b and not a for a, b in zip([False] + pixels, pixels))


def observations(node):
    if isinstance(node, list):
        for item in node:
            yield from observations(item)
    if not isinstance(node, dict):
        return
    if node.get("type") == "image_url":
        prefix, data = node["image_url"]["url"].split(",", 1)
        yield count_marks(data, prefix.removeprefix("data:").removesuffix(";base64"))
    elif node.get("type") == "image":
        src = node["source"]
        yield count_marks(src["data"], src["media_type"])
    elif "inlineData" in node:
        src = node["inlineData"]
        yield count_marks(src["data"], src["mimeType"])
    else:
        for child in node.values():
            yield from observations(child)


def answer(proto, text="", tools=()):
    if proto == "anthropic":
        parts = [{"type": "tool_use", "name": name, "input": {}, "id": name} for name in tools]
        return {"content": parts or [{"type": "text", "text": text}]}
    if proto == "gemini":
        parts = [{"functionCall": {"name": name, "args": {}}} for name in tools]
        return {"candidates": [{"content": {"parts": parts or [{"text": text}]}}]}
    calls = [{"id": name, "type": "function", "function": {"name": name, "arguments": "{}"}}
             for name in tools]
    return {"choices": [{"message": {"content": text or None, "tool_calls": calls}}]}


class Model(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        pass

    def do_POST(self):
        try:
            body = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
            status, reply = self.infer(body)
        except Exception as exc:
            self.server.failures.append(f"{self.path} {type(exc).__name__}: {exc}")
            status, reply = 400, {"error": "Unexpected request"}
        try:
            data = json.dumps(reply, ensure_ascii=False).encode()
            self.send_response(status)
            self.send_header("Content-Type", "application/json")
            self.send_header("Content-Length", str(len(data)))
            self.end_headers()
            self.wfile.write(data)
        except (BrokenPipeError, ConnectionResetError, ConnectionAbortedError):
            pass  # The slow request is deliberately cancelled while in flight.

    def infer(self, body):
        proto = self.path.split("/")[1]
        key_header = {"openai": "Authorization", "gemini": "x-goog-api-key",
                      "anthropic": "x-api-key"}[proto]
        assert self.headers[key_header] == ("Bearer " if proto == "openai" else "") + KEY
        text = json.dumps(body, ensure_ascii=False)
        assert KEY not in self.path and KEY not in text and "filename.png" not in text
        images = list(observations(body))
        model = body.get("model", "observe")
        if "RECOVER_TABLE" in text:
            assert not images and "capture_screenshot" not in text
            index = self.server.recoveries.get(proto, 0)
            self.server.recoveries[proto] = index + 1
            if index == 0:
                assert body.get("tools")
                data = answer(proto, "| 仪表 | 读数 |\n|---|---|\n| 电压 | ")
                if proto == "anthropic":
                    data.update(stop_reason="max_tokens", usage={"input_tokens": 7, "output_tokens": 10})
                elif proto == "gemini":
                    data["candidates"][0]["finishReason"] = "MAX_TOKENS"
                    data["usageMetadata"] = {"totalTokenCount": 17}
                else:
                    data["choices"][0]["finish_reason"] = "length"
                    data["usage"] = {"total_tokens": 17}
                return 200, data
            assert not body.get("tools") and text.count("电压 | ") == 1 and "接着上一条" in text
            if index == 1:
                return 503, {"error": "temporary"}
            assert index == 2 and "当前模拟器实时上下文" not in text
            return 200, answer(proto, "| 电压 | 27 V |")
        if model == "receipt":
            assert not images and "capture_screenshot" not in text
            index = self.server.receipts
            self.server.receipts += 1
            if index == 0:
                data = answer(proto, tools=["update_settings"])
                data["choices"][0]["message"]["tool_calls"][0]["function"]["arguments"] = '{"changes":{"fov":73}}'
                return 200, data
            assert sum(m["role"] == "tool" for m in body["messages"]) == 1
            if index == 1:
                return 429, {"error": "rate limited"}
            assert not body.get("tools") and "已保存的回执" in text
            if index == 2:
                return 200, answer(proto, tools=["update_settings"])
            assert index == 3
            return 200, answer(proto, "RECEIPT_OK")
        if model == "unrequested":
            assert not images and all(t["function"]["name"] != "capture_screenshot" for t in body["tools"])
            if body["messages"][-1]["role"] == "tool":
                assert "没有请求现场画面" in text
                return 200, answer(proto, "READ_ONLY")
            return 200, answer(proto, tools=["capture_screenshot"])
        if "LONG_STORY" in text:
            assert not images
            if "接着上一条" in text:
                assert not body.get("tools")
                return 200, answer(proto, "| M | 航图 |\n结尾")
            data = answer(proto, "开头\n| 键 | 动作 |\n|---|---|\n| M | ")
            if proto == "anthropic":
                data["stop_reason"] = "max_tokens"
            elif proto == "gemini":
                data["candidates"][0]["finishReason"] = "MAX_TOKENS"
            else:
                data["choices"][0]["finish_reason"] = "length"
            return 200, data
        if model == "extended":
            assert not images and "LONG_TOOLS" in text
            n = sum(row.get("role")=="tool" for row in body["messages"])
            if n == 18:
                return 200, answer(proto, "FINISHED")
            assert n < 18 and body.get("tools")
            data=answer(proto,tools=["search_manual"])
            tc=data["choices"][0]["message"]["tool_calls"][0]
            tc["id"]=f"manual_{n}"
            tc["function"]["arguments"]=json.dumps({"query":f"F-{n+1}"})
            return 200,data
        if model == "repeat":
            assert not images
            if not body.get("tools"):
                assert "停止重复调用" in text
                return 200,answer(proto,"UNCHANGED")
            assert sum(row.get("role")=="tool" for row in body["messages"]) < 4
            return 200,answer(proto,tools=["get_settings"])
        if model == "fragment":
            data=answer(proto,tools=["update_settings"])
            data["choices"][0]["finish_reason"]="length"
            return 200,data
        if model == "slow":
            time.sleep(0.3)
            return 200, answer(proto, "LATE")
        if model == "ping":
            assert not images and "Reply with OK only" in text and "tools" not in body
            return 200, answer(proto, "OK")
        if model == "errors":
            return 401, {"error": {"message": "credential rejected: " + KEY}}
        if model == "limits":
            if "tools" in body:
                return 200, answer(proto, tools=["get_settings"])
            assert "get_settings" in text and "工具调用已结束" in text
            return 200, answer(proto, "SUMMARY")
        if model == "earlier":
            assert "REPLAY" not in text.replace("状态: REPLAY", "") and not images
            assert "第 140 步" in text and "第 150 步" not in text
            return 200, answer(proto, "EARLIER")
        if model == "advance":
            response = answer(proto, tools=["set_flight_controls"])
            response["choices"][0]["message"]["tool_calls"][0]["function"]["arguments"] = '{"advance_seconds":5}'
            return 200, response
        if model == "tank_replay":
            self.server.wet_requests += 1
            assert images == [3] and "只读回放" in text and "TANK_CASE" in text
            assert "update_settings" not in text and "inject_fault" not in text
            results = {m["tool_call_id"]: json.loads(m["content"])
                       for m in body["messages"] if m["role"] == "tool"}
            if not results:
                response = answer(proto, tools=["get_flight_telemetry", "get_damage_report"])
                calls = response["choices"][0]["message"]["tool_calls"]
                calls[1]["function"]["arguments"] = '{"only_damaged":true,"event_limit":4}'
                return 200, response
            flight = results["get_flight_telemetry"]
            damage = results["get_damage_report"]
            assert flight["tick"] == damage["recorded_tick"] == 40
            assert flight["source"] == damage["source"] == "replay"
            tanks = flight["flight"]["visible_detached_tanks"]
            assert len(tanks) == 1 and tanks == damage["visible_remains"]["visible_detached_tanks"]
            assert tanks[0]["opening_m2"] == 0 and tanks[0]["fuel_kg"] > 0
            assert not flight["flight"]["mounted_tanks"]
            assert all(row["key"] != "part_impact" for row in damage["recent_events"])
            return 200, answer(proto, "TANK/40")
        if model == "replay":
            assert images == [3] and "只读回放" in text and "9999" not in text
            assert "update_settings" not in text and "inject_fault" not in text
            assert 'tick\\":150' in text and 'hz\\":480' in text
            if not any(m["role"] == "tool" for m in body["messages"]):
                return 200, answer(proto, tools=["get_flight_telemetry"])
            packet = json.loads(body["messages"][-1]["content"])
            return 200, answer(proto, f'{int(packet["tick"])}/{int(packet["hz"])}')
        if "TEXT_ONLY" in text:
            assert not images and "仅文本" in text
            if "RE_ENABLE" not in text:
                names = {tool["function"]["name"] for tool in body["tools"]}
                assert "capture_screenshot" not in names
            return 200, answer(proto, "NO_IMAGES")
        assert model == "observe" and "COUNT" in text and "当前模拟器实时上下文" in text
        calls = ["capture_screenshot", "get_settings"]
        if images == [1, 2]:
            return 200, answer(proto, tools=calls)
        assert images == [1, 2, 3] and "模拟器截屏" in text
        if proto == "openai":
            messages = body["messages"]
            assert [m["role"] for m in messages[-3:]] == ["tool", "tool", "user"]
            assert [m["tool_call_id"] for m in messages[-3:-1]] == calls
        elif proto == "anthropic":
            result = body["messages"][-1]["content"]
            assert [x["tool_use_id"] for x in result[:2]] == calls
        else:
            result = body["contents"][-1]["parts"]
            assert [x["functionResponse"]["name"] for x in result[:2]] == calls
        self.server.verified.add(proto)
        return 200, answer(proto, ",".join(map(str, images)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", nargs="?", default=os.environ.get("PAC_GODOT", "godot"))
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="pac-dsh-isolated-") as tmp, \
            ThreadingHTTPServer(("127.0.0.1", 0), Model) as server:
        server.failures = []
        server.verified = set()
        server.recoveries = {}
        server.receipts = 0
        server.wet_requests = 0
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            env = dict(os.environ, HOME=tmp, APPDATA=tmp, LOCALAPPDATA=tmp, XDG_DATA_HOME=tmp,
                       XDG_CACHE_HOME=tmp, XDG_CONFIG_HOME=tmp, PAC_DSH_TEST="isolated")
            cmd = [args.godot, "--headless", "--disable-crash-handler", "--path", str(ROOT / "native"),
                   "--max-fps", "60", "-s", "res://tests/dsh_headless.gd", "--", str(server.server_port)]
            flags = getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(subprocess, "BELOW_NORMAL_PRIORITY_CLASS", 0)
            proc = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  text=True, encoding="utf8", errors="replace", timeout=180, creationflags=flags)
            print(proc.stdout.rstrip())
            assert not server.failures, server.failures
            assert proc.returncode == 0 and "ERROR:" not in proc.stdout and "failures=0" in proc.stdout
            assert "leaked at exit" not in proc.stdout
            assert server.verified == {"openai", "anthropic", "gemini"}
            sessions = list(Path(tmp).rglob("*.jsonl"))
            assert sessions and all(KEY.encode() not in f.read_bytes() for f in sessions)
            assert server.wet_requests == 2
            archives = list(Path(tmp).rglob("*.acr"))
            assert len(archives) == 2 and {f.parent.name for f in archives} == {"qa-physics", "qa-tanks"}
            supply = next(f for f in archives if f.parent.name == "qa-physics")
            trace = [*cmd[:cmd.index("-s")], "-s", "res://tests/supply_trace.gd", "--",
                     str(supply), "--rerun"]
            probe = subprocess.run(trace, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                   text=True, encoding="utf8", errors="replace", timeout=30, creationflags=flags)
            assert probe.returncode == 0 and "ERROR:" not in probe.stdout, probe.stdout[-1500:]
            report = json.loads(next(line for line in probe.stdout.splitlines() if line.startswith("{")))
            assert report["frames"] == 49 and report["hz"] == 480 and not report["first_difference"]
            assert report["recorded"] == report["rerun"]
            print("DSH recorded supply and independent rerun agree")
            print("DSH loopback image counter passed for all three adapters")
        finally:
            server.shutdown()
            thread.join()


if __name__ == "__main__":
    main()
