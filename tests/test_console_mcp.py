# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise both generations of MCP against an isolated live command bus."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time

def check(godot, project, exe, readonly):
    with tempfile.TemporaryDirectory(prefix="pac-command-") as temp:
        env=dict(os.environ, APPDATA=temp, XDG_DATA_HOME=temp, HOME=temp, PAC_TEST_ROOT=Path(temp).as_posix())
        args=[godot,"--headless","--path",project,"--max-fps","60","-s",
              "res://tests/command_bus.gd","--","mcp"]
        if readonly:args.append("readonly")
        game=subprocess.Popen(args,env=env,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,
                              text=True, encoding="utf8",errors="replace")
        try:
            files=[]
            # Wait for engine startup independently of the command deadline.
            for line in game.stdout:
                print(line.rstrip(),flush=True)
                if 'MCP ready' in line:break
                if 'ERROR:' in line:raise RuntimeError(line)
            for _ in range(50):
                files=list(Path(temp).rglob("mcp-session.json"))
                if files and files[0].stat().st_size>0:break
                if game.poll() is not None:raise RuntimeError(game.stdout.read()[:1200])
                time.sleep(.05)
            assert files,"session not created"
            session=files[0]
            port=json.loads(session.read_text())["port"]
            with socket.create_connection(("127.0.0.1",port),timeout=2) as probe:
                probe.sendall(b'{"token":"stale","op":"line","input":"Set-FlightPlan -Hour 21"}\n')
                assert not probe.recv(200)
            bridge=subprocess.Popen([exe,"--session",str(session)],stdin=subprocess.PIPE,stdout=subprocess.PIPE,
                                    text=True,encoding="utf8")
            try:
                def call(name,params=None,idx=1,modern=False):
                    arg={"jsonrpc":"2.0","method":name,"params":params or {}}
                    if modern:arg["params"]["_meta"]={"io.modelcontextprotocol/protocolVersion":"2026-07-28"}
                    if idx is not None:arg["id"]=idx
                    bridge.stdin.write(json.dumps(arg,ensure_ascii=False)+"\n")
                    bridge.stdin.flush()
                    if idx is None:return
                    response=json.loads(bridge.stdout.readline())
                    assert response["id"]==idx,response
                    return response
                def cmd(text,name="pac_execute"):
                    result=call("tools/call",{"name":name,"arguments":{"input":text}})["result"]
                    assert result["isError"]!=result["structuredContent"]["ok"]
                    return result["structuredContent"]
                assert call("server/discover",modern=True)["result"]["resultType"]=="complete"
                assert call("tools/list",modern=True)["result"]["cacheScope"]=="public"
                assert "error" in call("tools/list")
                assert call("initialize",{"protocolVersion":"2025-11-25"})["result"]["protocolVersion"]=="2025-11-25"
                call("notifications/initialized",idx=None)
                assert len(call("tools/list")["result"]["tools"])==2
                assert cmd("Get-Command")["ok"]
                assert "Set-FlightPlan" in cmd("Set-Fl","pac_complete")["suggestions"]
                assert cmd("Find-Manual -Query 副翼")["articles"][0]["title"]=="副翼"
                assert not cmd("Set-FlightPlan -Hour 6; Get-Settings")["ok"]
                assert not cmd("Set-Fault -Part engine2")["ok"]
                assert not cmd("Get-Screenshot")["ok"]
                for invalid in ("Set-Gear 2", "Invoke-Aircraft -Key gear -Value 2",
                                'Invoke-Aircraft -Commands [{"key":"gear","value":2}]'):
                    response=cmd(invalid)
                    assert not response["ok"] and "Set-Gear" in response["error"],response
                assert cmd("Get-Settings")["selection"]["hour"]==16.5
                assert cmd("Set-FlightPlan -Hour 8.5 -Aircraft J-7G")["ok"]!=readonly
                assert cmd("Get-Settings")["selection"]["hour"]==(16.5 if readonly else 8.5)
                assert "error" in call("tools/call",{"name":"invalid","arguments":{}})
                assert "error" in call("tools/call",{"name":"pac_execute","arguments":{"input":{}}})
                print("MCP queries, controls, validation, token gate and permission mode passed",readonly,flush=True)
            finally:
                bridge.stdin.close()
                bridge.wait(timeout=5)
        finally:
            if files:(files[0].parent/"mcp-test.end").touch()
            output=game.communicate(timeout=30)[0]
            if not files:print(output[:1200])
            assert game.returncode==0 and "ERROR" not in output and "Command bus OK" in output,output[:1400]
            assert not list(Path(temp).rglob("mcp-session.json"))

if __name__=="__main__":
    for read_only in (True,False):
        check(*sys.argv[1:4],read_only)
