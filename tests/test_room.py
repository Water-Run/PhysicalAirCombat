# SPDX-License-Identifier: GPL-3.0-or-later
import asyncio
import contextlib
from pathlib import Path
import sys
import unittest

from websockets.asyncio.server import serve
from websockets.asyncio.client import connect

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"server"))
from room import Room, Simulator, key_set
from main import connection
from agent import Client,Intent


class RoomTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        sim=Simulator()
        self.addCleanup(sim.close)
        self.audit=[]
        self.keys=key_set()
        self.room=Room(sim,dict(players=2,scenario=5,weather=0),self.keys,
                       paused=True,audit=self.audit.append)
        ws=await serve(lambda p:connection(self.room,p),"127.0.0.1",0,compression=None)
        self.addAsyncCleanup(ws.wait_closed)
        self.addCleanup(ws.close)
        self.url=f"ws://127.0.0.1:{ws.sockets[0].getsockname()[1]}"
        runner=asyncio.create_task(self.room.run())
        async def shutdown():
            runner.cancel()
            with contextlib.suppress(asyncio.CancelledError):await runner
        self.addAsyncCleanup(shutdown)

    async def join(self,role,slot=0):
        client=await Client.open(self.url,self.keys[role],role,slot)
        self.addAsyncCleanup(client.close)
        return client

    async def test_time_and_observation(self):
        owner=await self.join("director")
        a=await self.join("pilot")
        b=await self.join("agent",1)
        await a.input({"pitch":.25},at=11)
        await b.input({"roll":.5})
        self.assertEqual((await owner.call("step",steps=10))["tick"],10)
        self.assertEqual((await a.call("observe"))["state"]["axes"][1],0)
        self.assertEqual(self.room.hz,480)
        await owner.call("step",steps=round(.3*self.room.hz))
        first=await a.call("observe")
        second=await b.call("observe")
        self.assertGreater(first["state"]["axes"][1],.15)
        self.assertGreater(second["state"]["roll"],3)
        self.assertLess(abs(first["state"]["roll"]),1.)
        self.assertNotIn("state",first["peers"][0])
        # Two human seats, one wingman and an opposing pair. Exclude self.
        self.assertEqual(len((await owner.call("observe"))["peers"]),4)
        with self.assertRaises(ValueError):await a.call("step",steps=100)
        with self.assertRaises(ValueError):await b.call("fault",part=0,severity=1)
        with self.assertRaises(ValueError):await b.input({"throttle":2})
        await owner.call("step",steps=self.room.hz)
        self.assertLess(abs((await b.call("observe"))["state"]["axes"][0]),.01)
        self.assertTrue(any(x["action"]=="release_timeout" for x in self.audit))

    async def test_ownership(self):
        agent=await self.join("agent")
        pilot=await self.join("pilot")
        with self.assertRaises(ValueError):await agent.input({"throttle":1})
        self.assertFalse((await agent.call("observe"))["controlled"])
        await pilot.input({"throttle":1})
        director=await self.join("director")
        await director.call("take",slot=0)
        with self.assertRaises(ValueError):await pilot.input({"roll":.1})
        await director.input({"throttle":.2})
        await director.call("step",steps=5)
        self.assertAlmostEqual((await director.call("observe"))["state"]["throttle"],.2)
        await director.call("yield")
        self.assertNotIn(0,self.room.owners)
        self.assertTrue(any(r["action"]=="claim" and r["role"]=="director" for r in self.audit))
        self.assertNotIn(self.keys["director"],str(self.audit))

    async def test_constraints(self):
        agent=await self.join("agent")
        await agent.input({"yaw":.1})
        with self.assertRaises(ValueError):await agent.call("input",generation=1,seq=1,axes={"yaw":.3})
        with self.assertRaises(ValueError):await agent.call("input",generation=99,seq=2,axes={})
        with self.assertRaises(ValueError):await agent.input({"pitch":.2},at=self.room.tick+2*self.room.hz+1)
        with self.assertRaises(ValueError):await agent.input(buttons=[["unknown",3]])
        director=await self.join("director")
        await director.call("fault",slot=1,part=3,severity=1.94)
        await director.call("step",steps=24)
        view=await director.call("observe")
        self.assertTrue(any(d["detached"] for d in view["peers"][0]["damage"]))
        await director.call("reset",config={"players":2,"scenario":8})
        self.assertEqual(self.room.tick,0)
        self.assertEqual(self.room.owners,{})
        self.assertEqual(director.hello["generation"],2)

    async def test_brain_contract(self):
        brain=await self.join("brain",2)
        class Good:
            async def choose(self,obs):
                assert "own" not in obs and "peers" not in obs
                return Intent("return",2.)
        class Slow:
            async def choose(self,obs):
                await asyncio.sleep(.15)
                return Intent("land")
        class Bad:
            async def choose(self,obs):
                return Intent("teleport")
        self.assertTrue(await brain.decide(Good()))
        self.assertFalse(await brain.decide(Slow(),timeout=.01))
        self.assertFalse(await brain.decide(Bad()))
        with self.assertRaises(ValueError):await brain.call("intent",generation=1,tick=0,intent="follow",slot=1)
        owner=await self.join("director")
        await owner.call("step",steps=20)
        self.assertEqual((await brain.call("observe"))["state"]["behavior"],"return")
        await owner.call("step",steps=round(2.2*self.room.hz))
        self.assertNotEqual((await brain.call("observe"))["state"]["behavior"],"return")
        with self.assertRaises(ValueError):await brain.call("intent",generation=1,tick=0,intent="join")

    async def test_live(self):
        d=await self.join("director")
        import json
        async with connect(self.url,proxy=None) as ws:
            await ws.send(json.dumps({"op":"join","key":self.keys["pilot"],"role":"pilot","version":1}))
            self.assertEqual(json.loads(await ws.recv())["op"],"joined")
            await d.call("pause",value=False)
            frames=[]
            for _ in range(7):
                frames.append(json.loads(await asyncio.wait_for(ws.recv(),timeout=2)))
            self.assertGreater(frames[-1]["tick"],frames[0]["tick"])
            self.assertTrue(all(f["op"]=="snapshot" for f in frames))
            await d.call("pause",value=True)
        for _ in range(30):
            if not self.room.owners:break
            await asyncio.sleep(.005)
        self.assertFalse(self.room.owners)


if __name__=="__main__":
    unittest.main()
