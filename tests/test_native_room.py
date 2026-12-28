# SPDX-License-Identifier: GPL-3.0-or-later
"""Exercise the actual Godot WebSocketPeer against an isolated authority."""
import asyncio
import os
from pathlib import Path
import sys
import contextlib
import subprocess
import tempfile
from websockets.asyncio.server import serve

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/"server"))
from main import connection
from room import Room,Simulator,key_set
from agent import Client


async def test(executable):
    keys=key_set()
    log=[]
    with Simulator(os.environ.get("PAC_TEST_HOST")) as sim, tempfile.TemporaryDirectory(prefix="pac-room-") as profile:
        room=Room(sim,dict(players=2,scenario=4,weather=0),keys,audit=log.append)
        async with serve(lambda peer:connection(room,peer),"127.0.0.1",0,compression=None) as server:
            port=server.sockets[0].getsockname()[1]
            url=f"ws://127.0.0.1:{port}"
            driver=asyncio.create_task(room.run())
            director=await Client.open(url,keys["director"],role="director",slot=0,name="QA supervisor")
            agent=await Client.open(url,keys["agent"],role="agent",slot=0,name="QA assistant")
            flags=getattr(subprocess,"CREATE_NO_WINDOW",0)|getattr(subprocess,"BELOW_NORMAL_PRIORITY_CLASS",0)
            proc=await asyncio.create_subprocess_exec(str(executable),"--headless","--disable-crash-handler","--path",str(ROOT/"native"),
                "-s","res://tests/room_client.gd",cwd=ROOT,
                stdout=asyncio.subprocess.PIPE,stderr=asyncio.subprocess.STDOUT,
                creationflags=flags,env={**os.environ,"AC_TEST_KEY":keys["pilot"],"AC_TEST_PORT":str(port),
                    "APPDATA":profile,"LOCALAPPDATA":profile,"XDG_DATA_HOME":profile,"HOME":profile})
            try:
                for _ in range(470):
                    actor=room.owners.get(0)
                    if actor and actor.role=="pilot" and actor.seq>8:break
                    if proc.returncode is not None:break
                    await asyncio.sleep(.015)
                assert not (await agent.call("observe"))["controlled"]
                await director.call("take",slot=0)
                output,_=await asyncio.wait_for(proc.communicate(),timeout=19)
                assert not any(k in repr(log)+repr(output) for k in keys.values())
                print(output.decode("utf8","replace")[-1040:])
                assert proc.returncode==0 and b"Native room OK" in output and b"ERROR" not in output
            finally:
                if proc.returncode is None:
                    proc.terminate()
                    await proc.wait()
                await agent.close()
                await director.close()
                driver.cancel()
                with contextlib.suppress(asyncio.CancelledError):
                    await driver


if __name__=="__main__":
    asyncio.run(test(sys.argv[1]))
