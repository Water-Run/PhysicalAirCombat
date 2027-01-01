# SPDX-License-Identifier: GPL-3.0-or-later
import asyncio
import contextlib
import os
from pathlib import Path
import sys
import unittest

from websockets.asyncio.server import serve
from websockets.asyncio.client import connect

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"server"))
from room import Room, Simulator, key_set, Rejected
from main import connection
from agent import Client,Intent


class PaintProtocol(unittest.TestCase):
    def test_visual_slot_does_not_change_flight(self):
        sim=Simulator(os.environ.get("PAC_TEST_HOST"))
        self.addCleanup(sim.close)

        def trace(slot):
            frame=sim.start(aircraft="MiG-29A",livery=slot,weather=0,weatherSeed=31,
                            seed=82,scenario=0,players=1,physicsHz=540)
            rows=[]
            for steps in (0,12,36,60):
                if steps:
                    frame=sim.frame(steps,axes={"pitch":.04,"roll":-.11})
                plane,state=frame["own"],frame["state"]
                self.assertEqual(plane.get("livery",0),slot)
                rows.append((frame["tick"],plane["position"],plane["angles"],
                             state["fuel"],state["tas"],state["mass"]))
            return rows

        # The host carries the slot even when a client lacks that artwork.
        stock=trace(0)
        for slot in range(1,8):
            self.assertEqual(trace(slot),stock)
        for invalid in (-1,8,9):
            with self.assertRaises(Rejected):
                sim.start(aircraft="MiG-29A",livery=invalid)


class RoomTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        sim=Simulator(os.environ.get("PAC_TEST_HOST"))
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

    async def test_livery_follows_authorized_seat(self):
        self.room.start(dict(players=1,scenario=0,weather=0,aircraft="B737-800",livery=1))
        watcher=self.room.join(dict(op="join",version=1,key=self.keys["director"],role="director",slot=0))
        self.assertEqual(self.room.snapshot(watcher)["own"]["livery"],1)
        pilot=self.room.join(dict(op="join",version=1,key=self.keys["pilot"],role="pilot",slot=0,
                                  paint_model="B737-800",livery=2))
        for client in (pilot,watcher):
            self.assertEqual(self.room.snapshot(client)["own"]["livery"],2)
        self.room.release(pilot)
        self.assertEqual(self.room.snapshot(watcher)["own"]["livery"],1)
        for high in (5,6,7):
            pilot=self.room.join(dict(op="join",version=1,key=self.keys["pilot"],role="pilot",slot=0,
                                      paint_model="B737-800",livery=high))
            self.assertEqual(self.room.snapshot(watcher)["own"]["livery"],high)
            self.room.release(pilot)
        for bad in ("2",-1,8,True):
            with self.assertRaises(Rejected):
                self.room.join(dict(op="join",version=1,key=self.keys["pilot"],role="pilot",slot=0,
                                    paint_model="B737-800",livery=bad))

    async def test_time_and_observation(self):
        owner=await self.join("director")
        a=await self.join("pilot")
        b=await self.join("agent",1)
        await a.input({"pitch":.25},at=11)
        await b.input({"roll":.5})
        self.assertEqual((await owner.call("step",steps=10))["tick"],10)
        self.assertEqual((await a.call("observe"))["state"]["axes"][1],0)
        self.assertEqual(self.room.hz,540)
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
        with self.assertRaises(ValueError):await agent.call("input",generation=True,seq=2,axes={})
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

    async def test_scheduled_inputs_are_atomic_and_cleared_on_takeover(self):
        owner=await self.join("director")
        agent=await self.join("agent")
        good=[{"at":1,"axes":{"throttle":.31}},{"at":8,"axes":{"throttle":.48}},
              {"at":12,"buttons":[["gear",1]]}]
        for bad in [[],good[:1]+[{"at":2,"axes":{"yaw":1.01}}],
                    good[:1]+[{"at":2,"axes":{"pose":[0,3.151]}}],
                    [good[0],good[0]],list(reversed(good)),
                    [{"at":agent.hello["inputWindowTicks"]+1,"axes":{}}],
                    [{"at":i+1} for i in range(agent.hello["maxBatch"]+1)]]:
            with self.assertRaises(ValueError):await agent.schedule(bad)
            self.assertFalse(self.room.queue)
        ack=await agent.schedule(good)
        self.assertEqual(ack["op"],"accepted")
        self.assertEqual(len(self.room.queue),3)
        queued=await agent.call("observe")
        self.assertEqual(queued["ack"],ack["seq"])
        self.assertEqual((queued["appliedSeq"],queued["appliedAt"]),(-1,None))
        with self.assertRaises(ValueError):
            await agent.schedule([{"at":5,"axes":{"roll":1}},good[1]])
        self.assertNotIn((5,0),self.room.queue)
        await owner.call("step",steps=2)
        frame=await agent.call("observe")
        self.assertAlmostEqual(frame["state"]["throttle"],.31)
        self.assertEqual(frame["state"]["source"],6)
        self.assertEqual((frame["appliedSeq"],frame["appliedAt"]),(ack["seq"],1))
        await owner.call("step",steps=7)
        self.assertAlmostEqual((await agent.call("observe"))["state"]["throttle"],.48)
        pilot=await self.join("pilot")
        self.assertFalse(self.room.queue)
        self.assertFalse(self.room._booked)
        await owner.call("step",steps=5)
        self.assertFalse((await pilot.call("observe"))["state"]["gearDown"])
        with self.assertRaises(ValueError):await agent.claim()
        with self.assertRaises(ValueError):await agent.schedule([{"at":16}])
        await pilot.call("yield")
        self.assertTrue((await agent.claim())["controlled"])

    async def test_timeout_releases_axes_once_then_returns_agent_seat(self):
        owner=await self.join("director")
        await owner.call("reset",config={"players":1,"scenario":0})
        agent=await self.join("agent")
        deadline=agent.hello["releaseTicks"]
        lease=agent.hello["agentLeaseTicks"]
        await agent.input({"roll":.32,"throttle":.59})
        await agent.schedule([{"at":deadline,"axes":{"roll":.43,"throttle":.59}}])
        await owner.call("step",steps=deadline)
        self.assertFalse(any(a["action"]=="release_timeout" for a in self.audit))
        await owner.call("step",steps=deadline+2)
        self.assertEqual([a["tick"] for a in self.audit if a["action"]=="release_timeout"],[2*deadline])
        frame=await agent.call("observe")
        self.assertTrue(frame["controlled"])
        self.assertAlmostEqual(frame["state"]["throttle"],.59)
        # At timeout the raw stick is released. The simulated inceptor
        # continues its normal filtered return, not an instantaneous jump.
        self.assertTrue(0.<frame["state"]["axes"][0]<.43)
        settle=self.room.hz//4
        await owner.call("step",steps=settle)
        self.assertAlmostEqual((await agent.call("observe"))["state"]["axes"][0],0.,delta=.01)
        await owner.call("step",steps=lease-deadline-3-settle)
        self.assertIn(0,self.room.owners)
        await owner.call("step",steps=1)
        self.assertNotIn(0,self.room.owners)
        self.assertEqual([a["tick"] for a in self.audit if a["action"]=="seat_timeout"],[deadline+lease])
        self.assertEqual(len([a for a in self.audit if a["action"]=="release_timeout"]),1)
        with self.assertRaises(ValueError):await agent.input({"roll":.1})
        self.assertTrue((await agent.claim())["controlled"])
        pilot=await self.join("pilot")
        await owner.call("step",steps=lease+1)
        self.assertTrue((await pilot.call("observe"))["controlled"])

    async def test_reset_and_concurrent_client_calls_keep_their_own_replies(self):
        owner=await self.join("director")
        actor=await self.join("agent")
        watcher=await self.join("watch")
        await actor.schedule([{"at":3,"axes":{"throttle":.2}}])
        await owner.call("reset",config={"aircraft":"J-7G","players":1,"weather":5,"physicsHz":120})
        with self.assertRaises(ValueError):
            await actor.input({"throttle":.8})
        frame=await actor.call("observe")
        self.assertEqual(frame["op"],"snapshot")
        self.assertEqual((actor.hello["generation"],frame["hz"],frame["state"]["id"]),(2,540,"J-7G"))
        self.assertEqual(actor.hello["role"],"watch")
        self.assertFalse(self.room.queue)
        self.assertEqual((await watcher.call("ping"))["op"],"pong")
        with self.assertRaises(ValueError):await watcher.claim()
        await actor.claim()
        with self.assertRaises(ValueError):await actor.input(buttons=[["engine2",1]])
        results=await asyncio.gather(*(actor.input({"throttle":.3+i*.01}) for i in range(12)))
        self.assertEqual([reply["seq"] for reply in results],list(range(actor.seq-11,actor.seq+1)))
        self.assertEqual(len({reply["requestId"] for reply in results}),12)
        await owner.call("step",steps=1)
        self.assertAlmostEqual((await actor.call("observe"))["state"]["throttle"],.41)
        await owner.call("reset",config={"aircraft":"F-15C","scenario":0,"weather":4})
        self.assertEqual((await actor.call("observe"))["state"]["id"],"F-15C")
        await actor.claim()
        self.assertEqual((await actor.input(buttons=[["engine2",0]]))["op"],"accepted")

    async def test_rejected_watch_and_reset_preserve_current_state(self):
        director=await self.join("director")
        await director.call("take",slot=1)
        await director.input(axes={"roll":.25},at=5)
        with self.assertRaises(ValueError):await director.call("watch",slot=100)
        for settings in [{"players":0},{"aircraft":"F-5A"},{"players":1,"private":"not-a-room-option"}]:
            with self.assertRaises(ValueError):await director.call("reset",config=settings)
        frame=await director.call("observe")
        self.assertTrue(frame["controlled"])
        self.assertEqual((frame["slot"],frame["generation"]),(1,1))
        self.assertIn((5,1),self.room.queue)
        self.assertNotIn("not-a-room-option",str(self.audit))

    async def test_external_tanks_survive_reset_and_only_their_owner_can_release(self):
        director=await self.join("director")
        cfg={"aircraft":"F-15C","players":1,"weather":0,"stations":[16]*8,
             "centerTank":17,"wingTanks":[17,17],"externalFuel":.65}
        await director.call("reset",config=cfg)
        pilot=await self.join("pilot")
        observer=await self.join("watch")
        live=await pilot.call("observe")
        self.assertEqual(live["own"]["wingTanks"],[17,17])
        self.assertEqual(live["own"]["centerTank"],17)
        for settings in [dict(cfg,wingTanks=[17,18]),dict(cfg,externalFuel=1.1),dict(cfg,centerTank=16)]:
            with self.assertRaises(ValueError):await director.call("reset",config=settings)
        with self.assertRaises(ValueError):await observer.input(buttons=[["jettison_tanks",1]])
        with self.assertRaises(ValueError):await pilot.input(buttons=[["jettison_tanks",.5]])
        self.assertEqual((await observer.call("observe"))["own"]["wingTanks"],[17,17])
        await pilot.input(buttons=[["jettison_tanks",1]])
        await director.call("step",steps=2)
        for client in (pilot,observer):
            frame=await client.call("observe")
            self.assertEqual(frame["own"]["externalFuelKg"],0)
            self.assertEqual(frame["state"]["weapon"],16)
            self.assertEqual([item["store"] for item in frame["debris"]],[17,17,17])

    async def test_full_rate_batch_matches_individual_controls(self):
        director=await self.join("director")
        settings={"players":1,"scenario":0,"weather":0,"aircraft":"F-15C","seed":22}
        await director.call("reset",config=settings)
        agent=await self.join("agent")
        frames=[{"at":t,"axes":{"roll":.23 if t%2 else -.12,"pitch":.01*(t%5),"throttle":.6}}
                for t in range(1,agent.hello["maxBatch"]+1)]
        await agent.schedule(frames)
        await director.call("step",steps=len(frames)+1)
        batch=await agent.call("observe")
        await director.call("reset",config=settings)
        await agent.call("observe")
        await agent.claim()
        for item in frames:await agent.input(**item)
        await director.call("step",steps=len(frames)+1)
        separate=await agent.call("observe")
        self.assertEqual(batch["state"],separate["state"])
        self.assertEqual(batch["own"],separate["own"])
        self.assertEqual(batch["tick"],len(frames)+1)

    async def test_cancelled_client_call_cannot_steal_the_next_reply(self):
        import json
        class Peer:
            def __init__(self):
                self.sent=asyncio.Queue()
                self.received=asyncio.Queue()
            async def send(self,body):await self.sent.put(json.loads(body))
            async def recv(self):return await self.received.get()
        peer=Peer()
        client=Client(peer,{"generation":1,"requestIds":True})
        first=asyncio.create_task(client.call("observe"))
        request=await peer.sent.get()
        first.cancel()
        with self.assertRaises(asyncio.CancelledError):await first
        await peer.received.put(json.dumps({"requestId":request["requestId"],"op":"snapshot","tick":4}))
        second=asyncio.create_task(client.call("ping"))
        request=await peer.sent.get()
        await peer.received.put(json.dumps({"requestId":request["requestId"],"op":"pong","tick":9}))
        self.assertEqual((await second)["op"],"pong")

    async def test_long_step_preserves_observations_and_generation(self):
        director=await self.join("director")
        watch=await self.join("watch")
        stepping=asyncio.create_task(director.call("step",steps=self.room.hz//2))
        for _ in range(100):
            await asyncio.sleep(0)
            if self.room.stepping:break
        self.assertTrue(self.room.stepping)
        client=next(c for c in self.room.clients if c.role=="director")
        with self.assertRaises(ValueError):
            self.room.handle(client,{"op":"reset","config":{"players":1}})
        during=await watch.call("observe")
        final=await stepping
        self.assertTrue(during["stepping"])
        self.assertLess(during["tick"],final["tick"])
        self.assertEqual((final["generation"],final["stepping"],final["tick"]),(1,False,self.room.hz//2))

    async def test_explicit_heartbeat_does_not_hold_stick_or_rebook_ticks(self):
        owner=await self.join("director")
        agent=await self.join("agent")
        await agent.input({"roll":.31,"throttle":.52})
        await owner.call("step",steps=10)
        await agent.input()
        frame=await agent.call("observe")
        self.assertEqual(frame["seatExpiresAt"],10+agent.hello["agentLeaseTicks"])
        await owner.call("step",steps=agent.hello["releaseTicks"]-10)
        self.assertEqual([a["tick"] for a in self.audit if a["action"]=="release_timeout"],
                         [agent.hello["releaseTicks"]])

    async def test_inflight_stream_packet_after_takeover_has_no_effect(self):
        import json
        director=await self.join("director")
        async with connect(self.url,proxy=None) as ws:
            await ws.send(json.dumps({"op":"join","role":"pilot","key":self.keys["pilot"],"version":1}))
            hello=json.loads(await ws.recv())
            self.assertTrue(hello["controlled"])
            await director.call("take",slot=0)
            await director.input({"throttle":.29})
            await ws.send(json.dumps({"op":"input","seq":1,"generation":hello["generation"],"axes":{"throttle":.92}}))
            await ws.send('{"op":"ping"}')
            received=False
            for _ in range(12):
                packet=json.loads(await asyncio.wait_for(ws.recv(),timeout=2))
                self.assertNotEqual(packet["op"],"error")
                if packet.get("role")=="watch":
                    self.assertFalse(packet["controlled"])
                    self.assertEqual(packet["ack"],-1)
                    received=True
                if packet["op"]=="pong" and received:break
            self.assertTrue(received)
            await director.call("step",steps=2)
            self.assertAlmostEqual((await director.call("observe"))["state"]["throttle"],.29)
            self.assertFalse(any(a["action"]=="input" and a["role"]=="pilot" for a in self.audit))


if __name__=="__main__":
    unittest.main()
