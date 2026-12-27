# SPDX-License-Identifier: GPL-3.0-or-later
"""End-to-end test harness for PhysicalAirCombat DSH Agent & LLM services.

Spins up:
  1. A local mock OpenAI + Anthropic + Gemini multimodal/tool-calling server.
  2. The real optional external @deepseek-ai/dsh Cordis bridge (tools/dsh_bridge/server.mjs).
  3. Godot running native/tests/dsh_agent_test.gd in isolated temp APPDATA.
Verifies all requests, image payloads, tool executions, approval gates, and exit code.
"""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
import urllib.request

ROOT = Path(__file__).resolve().parent.parent
GODOT = ROOT / "local" / "toolchains" / "godot" / "Godot_v4.8-stable_win64_console.exe"
BRIDGE_SCRIPT = ROOT / "tools" / "dsh_bridge" / "server.mjs"

STATE = {
    "openai_calls": 0,
    "anthropic_calls": 0,
    "gemini_calls": 0,
    "home_step": 0,
    "pause_step": 0,
    "saw_user_image": False,
    "saw_screenshot_tool_image": False,
    "saw_live_context": False,
    "saw_read_only_replay": False,
    "saw_tools_count": 0,
    "saw_denied_fault": False,
    "saw_clean_tool_order": True,
    "saw_reasoning_echo": False,
    "saw_gemini_merged_user": True,
}


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


def has_image_in_openai_msgs(msgs: list) -> tuple[bool, int]:
    count = 0
    for m in msgs:
        c = m.get("content")
        if isinstance(c, list):
            for part in c:
                if isinstance(part, dict) and part.get("type") == "image_url":
                    url = part.get("image_url", {}).get("url", "")
                    if url.startswith("data:image/"):
                        count += 1
    return count > 0, count


class MockLlmHandler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        pass

    def _send_json(self, code: int, obj: dict):
        raw = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(raw)))
        self.end_headers()
        self.wfile.write(raw)

    def do_POST(self):
        length = int(self.headers.get("Content-Length", "0"))
        body = json.loads(self.rfile.read(length).decode("utf-8"))

        if self.path.startswith("/openai/"):
            STATE["openai_calls"] += 1
            msgs = body.get("messages", [])
            tools = body.get("tools", [])
            STATE["saw_tools_count"] = max(STATE["saw_tools_count"], len(tools))
            sys_text = msgs[0].get("content", "") if msgs and msgs[0].get("role") == "system" else ""
            if "[当前模拟器实时上下文]" in str(sys_text):
                STATE["saw_live_context"] = True
            has_img, img_cnt = has_image_in_openai_msgs(msgs)
            if has_img:
                STATE["saw_user_image"] = True
            if img_cnt >= 2:
                STATE["saw_screenshot_tool_image"] = True

            all_text = json.dumps(msgs, ensure_ascii=False)
            if "Reply with OK only" in all_text:
                self._send_json(200, {
                    "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": "OK"}}],
                    "usage": {"total_tokens": 12},
                })
                return

            if "我在回放里提问时" in all_text:
                names = {t["function"]["name"] for t in tools}
                STATE["saw_read_only_replay"] = (
                    "只读回放" in str(sys_text) and "get_damage_report" in names and
                    not names.intersection({"aircraft_command", "set_flight_controls", "inject_fault", "update_settings"})
                )
                self._send_json(200, {
                    "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content":
                        "## 当前帧的记录\n\n| 项目 | 读取范围 |\n| --- | --- |\n"
                        "| 机体与设备 | 光标所在的物理步 |\n| 事件 | 截止当前帧 |\n\n"
                        "**回放已暂停**。可用 `← →` 逐帧查看，或[回到开头](pac://replay/0)。"}}],
                    "usage": {"total_tokens": 85},
                })
                return

            if "EXTERNAL_BRIDGE_FLOW" in all_text:
                self._send_json(200, {
                    "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": "DSH 外部桥接多模态通道正常。"}}],
                    "usage": {"total_tokens": 24},
                })
                return

            if "HOME_FLOW" in all_text:
                STATE["home_step"] += 1
                step = STATE["home_step"]
                if step == 1:
                    # Put capture_screenshot FIRST before other parallel tool calls to strictly
                    # verify that tool-returned images are deferred AFTER all tool results!
                    self._send_json(200, {
                        "choices": [{
                            "finish_reason": "tool_calls",
                            "message": {
                                "role": "assistant",
                                "reasoning_content": "先截屏再并行改设置和配歼7G。",
                                "content": None,
                                "tool_calls": [
                                    {"id": "c_cap", "type": "function", "function": {"name": "capture_screenshot", "arguments": json.dumps({"label": "qa_home"})}},
                                    {"id": "c_ctx", "type": "function", "function": {"name": "get_sim_context", "arguments": "{}"}},
                                    {"id": "c_set", "type": "function", "function": {"name": "update_settings", "arguments": json.dumps({"changes": {"physicsHz": 240, "fov": 70, "labels": True}})}},
                                    {"id": "c_plan", "type": "function", "function": {"name": "update_flight_plan", "arguments": json.dumps({"aircraft": "J-7G", "weather": "晴空", "scenario": "空中拦截", "hour": 9.5})}},
                                ],
                            },
                        }],
                        "usage": {"total_tokens": 180},
                    })
                    return
                # Verify step 2 request: ALL 4 tool messages appear contiguously BEFORE the screenshot user message,
                # AND assistant reasoning_content was preserved for deepseek-reasoner compatibility!
                roles = [m.get("role") for m in msgs]
                for idx, m in enumerate(msgs):
                    if m.get("role") == "assistant" and m.get("tool_calls"):
                        if m.get("reasoning_content"):
                            STATE["saw_reasoning_echo"] = True
                        expected = len(m["tool_calls"])
                        if roles[idx + 1 : idx + 1 + expected] != ["tool"] * expected:
                            STATE["saw_clean_tool_order"] = False
                self._send_json(200, {
                    "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "reasoning_content": None, "content": "已完成主页设置与歼-7G空中拦截计划，并核对了截屏预览。"}}],
                    "usage": {"total_tokens": 90},
                })
                return

            if "PAUSE_FLOW" in all_text:
                STATE["pause_step"] += 1
                step = STATE["pause_step"]
                if "denied_by_user" in all_text:
                    STATE["saw_denied_fault"] = True
                if step == 1:
                    self._send_json(200, {
                        "choices": [{
                            "finish_reason": "tool_calls",
                            "message": {
                                "role": "assistant",
                                "content": None,
                                "tool_calls": [
                                    {"id": "p_tel", "type": "function", "function": {"name": "get_flight_telemetry", "arguments": "{}"}},
                                    {"id": "p_dmg", "type": "function", "function": {"name": "get_damage_report", "arguments": "{}"}},
                                    {"id": "p_cmd", "type": "function", "function": {"name": "aircraft_command", "arguments": json.dumps({"commands": [{"key": "level", "value": 1}, {"key": "home", "value": 1}, {"key": "radar", "value": 1}, {"key": "flaps", "value": 0.5}]})}},
                                    {"id": "p_ctl", "type": "function", "function": {"name": "set_flight_controls", "arguments": json.dumps({"throttle": 0.72, "advance_seconds": 0.5})}},
                                    {"id": "p_flt1", "type": "function", "function": {"name": "inject_fault", "arguments": json.dumps({"part": "engine1", "severity": 0.6, "fire": True})}},
                                ],
                            },
                        }],
                    })
                    return
                if step == 2:
                    # Retry inject_fault after user denied first time -> second time approved!
                    self._send_json(200, {
                        "choices": [{
                            "finish_reason": "tool_calls",
                            "message": {
                                "role": "assistant",
                                "content": None,
                                "tool_calls": [
                                    {"id": "p_flt2", "type": "function", "function": {"name": "inject_fault", "arguments": json.dumps({"part": "engine1", "severity": 0.6, "fire": True})}},
                                ],
                            },
                        }],
                    })
                    return
                if step == 3:
                    # Extinguish engine 1 fire!
                    self._send_json(200, {
                        "choices": [{
                            "finish_reason": "tool_calls",
                            "message": {
                                "role": "assistant",
                                "content": None,
                                "tool_calls": [
                                    {"id": "p_ext", "type": "function", "function": {"name": "aircraft_command", "arguments": json.dumps({"commands": [{"key": "extinguish", "value": 1}]})}},
                                ],
                            },
                        }],
                    })
                    return
                self._send_json(200, {
                    "choices": [{"finish_reason": "stop", "message": {"role": "assistant", "content": "已完成平飞/返航设置、特情审批验证与左发灭火。"}}],
                })
                return

        elif self.path.startswith("/anthropic/"):
            STATE["anthropic_calls"] += 1
            if STATE["anthropic_calls"] == 1:
                self._send_json(200, {
                    "stop_reason": "tool_use",
                    "content": [
                        {"type": "thinking", "thinking": "先查一次遥测数据。"},
                        {"type": "tool_use", "id": "toolu_1", "name": "get_flight_telemetry", "input": {}},
                    ],
                    "usage": {"input_tokens": 80, "output_tokens": 30},
                })
                return
            self._send_json(200, {
                "stop_reason": "end_turn",
                "content": [{"type": "text", "text": "Anthropic 多模态与工具调用测试通过。"}],
                "usage": {"input_tokens": 110, "output_tokens": 20},
            })
            return

        elif self.path.startswith("/gemini/"):
            STATE["gemini_calls"] += 1
            # Strictly verify Gemini never receives two consecutive 'user' turns!
            g_roles = [c.get("role") for c in body.get("contents", [])]
            for i in range(1, len(g_roles)):
                if g_roles[i] == g_roles[i - 1]:
                    STATE["saw_gemini_merged_user"] = False
            if STATE["gemini_calls"] == 1:
                self._send_json(200, {
                    "candidates": [{
                        "finishReason": "STOP",
                        "content": {
                            "role": "model",
                            "parts": [
                                {"functionCall": {"name": "search_manual", "args": {"query": "起落架"}}},
                                {"functionCall": {"name": "get_settings", "args": {}}},
                            ],
                        },
                    }],
                    "usageMetadata": {"totalTokenCount": 60},
                })
                return
            self._send_json(200, {
                "candidates": [{
                    "finishReason": "STOP",
                    "content": {
                        "role": "model",
                        "parts": [{"text": "Gemini 多模态与函数调用测试通过（起落架按键 G）。"}],
                    },
                }],
                "usageMetadata": {"totalTokenCount": 90},
            })
            return

        self._send_json(404, {"error": "unknown mock path " + self.path})


def main() -> int:
    mock_port = free_port()
    server = ThreadingHTTPServer(("127.0.0.1", mock_port), MockLlmHandler)
    t = threading.Thread(target=server.serve_forever, daemon=True)
    t.start()

    bridge_port = 0
    bridge_proc = None
    node_exe = shutil.which("node")
    if node_exe and BRIDGE_SCRIPT.exists():
        bridge_port = free_port()
        bridge_proc = subprocess.Popen(
            [node_exe, str(BRIDGE_SCRIPT), "--port", str(bridge_port)],
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        for _ in range(40):
            try:
                with urllib.request.urlopen(f"http://127.0.0.1:{bridge_port}/health", timeout=1) as resp:
                    info = json.loads(resp.read().decode("utf-8"))
                    print(f"[test] external DSH bridge ready: {info}")
                    break
            except Exception:
                time.sleep(0.1)

    tmp_appdata = tempfile.mkdtemp(prefix="pac-dsh-test-")
    env = os.environ.copy()
    env["APPDATA"] = tmp_appdata
    cmd = [
        str(GODOT),
        "--path", str(ROOT / "native"),
        "--",
        "--qa",
        "--offline",
        "--windowed",
        "--dsh-test",
        f"--dsh-mock={mock_port}",
    ]
    if bridge_port:
        cmd.append(f"--dsh-bridge={bridge_port}")

    print("[test] running:", " ".join(cmd))
    try:
        proc = subprocess.run(cmd, env=env, timeout=90)
        print("[test] mock server stats:", json.dumps(STATE, ensure_ascii=False))
        assert proc.returncode == 0, f"Godot exited with {proc.returncode}"
        assert STATE["saw_read_only_replay"], "Replay did not receive a read-only tool list"
        assert STATE["saw_live_context"], "Missing live simulator context in system prompt"
        assert STATE["saw_user_image"], "Missing multimodal user image in HTTP payload"
        assert STATE["saw_screenshot_tool_image"], "Missing capture_screenshot multimodal return image"
        assert STATE["saw_tools_count"] >= 16, f"Expected >=16 tools, got {STATE['saw_tools_count']}"
        assert STATE["saw_denied_fault"], "Expected denied fault result recorded in conversation"
        assert STATE["saw_clean_tool_order"], "Tool-returned screenshot broke contiguous tool message ordering!"
        assert STATE["saw_reasoning_echo"], "Assistant reasoning_content not preserved on tool_calls turn!"
        assert STATE["saw_gemini_merged_user"], "Gemini received consecutive identical roles on parallel tool call!"
        assert STATE["anthropic_calls"] >= 2, "Anthropic tool loop did not complete"
        assert STATE["gemini_calls"] >= 2, "Gemini tool loop did not complete"
        # Verify credential isolation: API key only in qa-llm.cfg, never in display.ini
        user_dir = Path(tmp_appdata) / "Godot" / "app_userdata" / "PhysicalAirCombat"
        llm_cfg = user_dir / "qa-llm.cfg"
        assert llm_cfg.exists(), f"Missing {llm_cfg}"
        disp_ini = user_dir / "display.ini"
        if disp_ini.exists():
            assert "sk-pac-secret-99887766" not in disp_ini.read_text(encoding="utf-8", errors="ignore"), "API key leaked to display.ini!"
        print("[test] ALL DSH END-TO-END ASSERTIONS PASSED!")
        return 0
    finally:
        server.shutdown()
        if bridge_proc is not None:
            bridge_proc.terminate()
            try:
                bridge_proc.wait(timeout=3)
            except Exception:
                bridge_proc.kill()
        shutil.rmtree(tmp_appdata, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
