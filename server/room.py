# SPDX-License-Identifier: GPL-3.0-or-later
"""Authoritative fixed-tick flight room. All mutating calls run on its owning loop."""
from __future__ import annotations

import asyncio
from dataclasses import dataclass, field
import heapq
import json
import math
import secrets
import sys
from pathlib import Path
from typing import Any, Callable

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"tools"))
from host import Simulator, Rejected

ROLES = ("pilot", "agent", "watch", "brain", "director")
# Same vocabulary as AircraftSlot::command. tests/test_operations.py compares them.
BUTTONS = frozenset(("power", "start", *(f"engine{n}" for n in range(1, 11)), "parking", "gear", "flaps",
    "trim", "roll_trim", "yaw_trim", "vent", "cursor_x", "cursor_y", "airbrake", "assist", "split", "radar", "arm", "lock", "mode", "next_weapon", "next_type", "default_weapon",
    "next_track", "look_az", "look_el", "level", "extinguish", "center", "eject", "eject_hold", "canopy",
    "flare", "chaff", "home", "waypoint", "jettison", "jettison_tanks", "silence", "lamp_test", "irst", "nav_lights", "landing_lights", "taxi_lights", "panel_lights",
    "wipers", "window_heat", "augmentation"))
AXES = frozenset(("throttle","yaw","brake","brake_left","brake_right","split","pose","pitch","roll","trigger","center","runup","overrule","cannon","source"))
INTENTS = ("auto", "join", "follow", "patrol", "observe", "evade", "return", "land")
AGENT_LEASE_SECONDS = 5
INPUT_WINDOW_SECONDS = 2
MAX_BATCH = 64

# Settings that are safe to include in the room welcome and audit log.
# Personal settings, connection details and LLM profiles are not missions.
MISSION_KEYS = frozenset("""
    aircraft runway scenario weather loadout livery stations centerTank wingTanks externalFuel fuel assist assistLevel hour seed weatherSeed
    players opponent wingman opposingWingman cover rain humidity temperature wind_north wind_east
    pressure pressure_msl pilotTolerance initialHealth wearMode lifeHours environmentRate reliability
    day date physicsHz sandbox testHeight testSpeed testSink testBank testPitch testOffset testVertical
    testRelative testDirection testSea testGear testCold testPair testPeer testPeerSpeed testPeerSink
    testAspect testPeerBank testPeerPitch testLead testAzimuth testElevation testRange testWeapon testContact
""".split())


@dataclass(eq=False)
class Client:
    role: str
    slot: int
    name: str
    seq: int = -1
    applied_seq: int = -1
    applied_at: int | None = None
    grant: str = "watch"
    release_at: int | None = None
    last_event: int = -1
    expiry: int | None = None
    subscribed: bool = True
    paint_model: str = ""
    livery: int = 0
    inbox: asyncio.Queue = field(default_factory=lambda: asyncio.Queue(maxsize=1))


def checked_index(value: Any, limit: int) -> int:
    if type(value) is not int or not 0 <= value < limit:
        raise Rejected("index outside range")
    return value


def finite(value: Any) -> float:
    if type(value) not in (int, float) or not -1e7 <= value <= 1e7 or not math.isfinite(value):
        raise Rejected("invalid number")
    return value


def key_set() -> dict[str,str]:
    return {role:secrets.token_urlsafe(24) for role in ROLES}


class Room:
    def __init__(self,sim: Simulator, config:dict[str,Any], keys:dict[str,str],
                 *, paused=False, audit: Callable[[dict],None] | None = None):
        self.sim=sim
        self.keys=keys
        self.paused=paused
        self.audit=audit
        self.clients:set[Client]=set()
        self.owners:dict[int,Client]={}
        self.queue:dict[tuple[int,int],tuple[Client,int,dict]]= {}
        self._booked:list[int]=[]
        self.stepping=False
        self.generation=0
        info=self.sim.request("info")
        self.hz=int(info["hz"])
        self.piloted={row["id"] for row in info["aircraft"] if row["player"]}
        self.release_ticks=max(1,self.hz//2)
        self.lease_ticks=AGENT_LEASE_SECONDS*self.hz
        self.start(config)

    def start(self,config):
        # The C++ constructor is transactional; validation occurs before
        # replacing the currently running flight.
        if not isinstance(config,dict) or not config.keys()<=MISSION_KEYS:
            raise Rejected("invalid mission settings")
        if any(isinstance(v,dict) or (isinstance(v,list) and k not in ("stations","wingTanks")) for k,v in config.items()):
            raise Rejected("invalid mission setting value")
        if not config.get("sandbox") and config.get("aircraft","F-20") not in self.piloted:
            raise Rejected("room requires a piloted aircraft")
        config={**config,'physicsHz':self.hz}
        result=self.sim.start(**config)
        self.tick=result["tick"]
        self.config=dict(config)
        self.generation+=1
        self.seats=int(config.get("players",1))
        self.total=1+len(self.sim.request("observe",director=True)["peers"])
        self.engine_counts=[len(self.sim.request("observe",slot=i)["state"]["engines"])
                            for i in range(self.seats)]
        self.queue.clear()
        self._booked.clear()
        self.owners.clear()
        for client in self.clients:
            client.last_event=-1
            client.seq=client.applied_seq=-1
            client.release_at=client.expiry=client.applied_at=None
            if client.slot>=self.seats:client.slot=0
            if client.role in ("pilot","agent","brain"):client.role="watch"
        self.log("start",None,config=config)

    def log(self, action, client, **fields):
        if self.audit:
            self.audit({"generation":self.generation,"tick":self.tick,"action":action,
                        "role":client.role if client else "host","name":client.name if client else "host",**fields})

    def join(self,request):
        role=request.get("role")
        key=request.get("key")
        if role not in ROLES or not isinstance(key,str) or not key.isascii() or not secrets.compare_digest(
            key,self.keys[role]):
            raise Rejected("invalid role or credential")
        if request.get("version")!=1 or request.get("op")!="join":
            raise Rejected("version 1 join required")
        slot=checked_index(request.get("slot",0),self.total if role in ("director","brain") else self.seats)
        if role=="brain" and slot<self.seats:raise Rejected("brain must use an AI pilot")
        name=request.get("name",role)
        if not isinstance(name,str) or not name.isprintable() or not 0<len(name)<=40:
            raise Rejected("invalid display name")
        client=Client(role,slot,name,grant=role,subscribed=request.get("stream",True) is True)
        if role=="pilot" and "livery" in request:
            code=request.get("paint_model")
            if not isinstance(code,str) or code not in self.piloted:
                raise Rejected("unknown livery aircraft")
            client.paint_model=code
            client.livery=checked_index(request["livery"],8)
        if role in ("pilot","agent"):
            self.acquire(client,slot)
        self.clients.add(client)
        self.log("join",client,slot=slot)
        return client

    def release(self,client):
        if self.owners.get(client.slot) is client:
            del self.owners[client.slot]
            self.unstick(client.slot)
        client.release_at=client.expiry=client.applied_at=None
        client.applied_seq=-1
        if any(v[0] is client for v in self.queue.values()):
            self.queue={k:v for k,v in self.queue.items() if v[0] is not client}
            self._booked=[t for t,_ in self.queue]
            heapq.heapify(self._booked)

    def leave(self,client):
        self.release(client)
        self.clients.discard(client)
        self.log("leave",client,slot=client.slot)

    def acquire(self,client,slot):
        slot=checked_index(slot,self.seats)
        old=self.owners.get(slot)
        if old is client:return
        if old is not None:
            if client.grant!="director" and not (client.grant=="pilot" and old.role=="agent"):
                raise Rejected("seat occupied")
            self.release(old)
            self.log("superseded",old,slot=slot)
            if old.role!="director":old.role="watch"
        self.release(client)
        self.sim.request("control",slot=slot,mode=2)
        client.role=client.grant
        client.slot=slot
        client.last_event=self.tick-1
        if client.role=="agent":client.expiry=self.tick+self.lease_ticks
        self.owners[slot]=client
        self.log("claim",client,slot=slot)
        if old is not None and old.subscribed:
            # Replace a still-queued "controlled" snapshot immediately.
            self.mail(old,self.snapshot(old))

    def unstick(self,slot):
        # Empty axes release the stick, trigger and brakes but retain throttle.
        try:self.sim.request("input",slot=slot,axes={"center":True},buttons=[["arm",0]])
        except Rejected:pass

    def snapshot(self,client):
        slot=checked_index(client.slot,self.total)
        since=max(0,min(self.tick,client.last_event+1))
        frame=self.sim.request("observe",slot=slot,director=client.role=="director",since=since)
        # Send only the public paint ID. Never accept an asset name or path.
        for plane in [frame["own"], *frame.get("peers",[])]:
            pilot=self.owners.get(plane["slot"])
            if pilot is not None and pilot.role=="pilot" and pilot.paint_model==plane["id"]:
                plane["livery"]=pilot.livery
        client.last_event=self.tick-1
        frame.update(op="snapshot",generation=self.generation,paused=self.paused,
                     controlled=self.owners.get(slot) is client, role=client.role,
                     ack=client.seq,appliedSeq=client.applied_seq,appliedAt=client.applied_at,
                     seatExpiresAt=client.expiry,stepping=self.stepping)
        if client.role=="director":
            frame["ownership"]={str(k):{"name":v.name,"role":v.role} for k,v in self.owners.items()}
        if client.role=="brain":
            # A decision provider sees the same cockpit information as its
            # assigned pilot. It never obtains the authoritative world list.
            frame={k:frame[k] for k in ("op","ok","role","slot","tick","hz","state","generation","paused")}
        return frame

    def welcome(self,client):
        return {"op":"joined","version":1,"hz":self.hz,"slot":client.slot,"seats":self.seats,
                "generation":self.generation,"config":self.config,"role":client.role,
                "controlled":self.owners.get(client.slot) is client,"paused":self.paused,
                "requestIds":True,"stepProgress":True,"releaseTicks":self.release_ticks,"agentLeaseTicks":self.lease_ticks,
                "inputWindowTicks":self.hz*INPUT_WINDOW_SECONDS,"maxBatch":MAX_BATCH,
                "tick":self.tick}

    def controls(self,c,request):
        axes=request.get("axes")
        buttons=request.get("buttons",[])
        if axes is not None and (not isinstance(axes,dict) or not axes.keys()<=AXES):
            raise Rejected("bad controls")
        if axes is not None:
            for k,v in axes.items():
                if k=="source":
                    checked_index(v,7)
                elif k in ("trigger","center","cannon","runup","overrule"):
                    if type(v) is not bool:raise Rejected("expected boolean")
                elif k=="pose":
                    if v is not None and (not isinstance(v,list) or len(v)!=2 or any(abs(finite(a))>3.15 for a in v)):
                        raise Rejected("bad attitude")
                elif v is None and k in ("roll","pitch"):continue
                elif not (-1 if k in ("pitch","yaw","roll","split") else 0)<=finite(v)<=1:
                    raise Rejected("bad axis")
        if not isinstance(buttons,list) or len(buttons)>24:raise Rejected("bad switches")
        for b in buttons:
            if (not isinstance(b,list) or len(b)!=2 or not isinstance(b[0],str) or
                    b[0] not in BUTTONS or abs(finite(b[1]))>180):
                raise Rejected("unknown switch")
            if b[0]=="mode" and (int(b[1])!=b[1] or not 1<=b[1]<=7):raise Rejected("bad mode")
            if b[0] in ("jettison","jettison_tanks") and b[1]!=1:raise Rejected("bad release switch")
            if b[0].startswith("engine") and self.engine_counts[c.slot]<int(b[0][6:]):
                raise Rejected("no such engine")
        payload={"buttons":buttons}
        if axes is not None:
            if c.role=="agent":axes={**axes,"source":6}
            payload["axes"]=axes
        return payload

    def apply_controls(self,c,seq,payload):
        self.sim.request("input",slot=c.slot,**payload)
        c.applied_seq=seq
        c.applied_at=self.tick
        if "axes" in payload or payload["buttons"]:
            c.release_at=self.tick+self.release_ticks
        if c.role=="agent":c.expiry=self.tick+self.lease_ticks

    def submit(self,c,request):
        if self.owners.get(c.slot) is not c:
            raise Rejected("no seat authority")
        seq=checked_index(request.get("seq"),2**53)
        if seq<=c.seq:raise Rejected("stale sequence")
        self.check_generation(request)
        until=self.tick+INPUT_WINDOW_SECONDS*self.hz+1
        if request.get("op")=="schedule":
            # Validate the whole batch before adding a single booking.
            frames=request.get("frames")
            if not isinstance(frames,list) or not 1<=len(frames)<=MAX_BATCH:
                raise Rejected("invalid schedule length")
            batch={}
            last=self.tick
            for entry in frames:
                if not isinstance(entry,dict) or not entry.keys()<={"at","axes","buttons"}:
                    raise Rejected("invalid scheduled input")
                at=checked_index(entry.get("at"),until)
                if at<=last:raise Rejected("scheduled ticks must be increasing and in the future")
                if (at,c.slot) in self.queue:raise Rejected("tick already booked")
                batch[at,c.slot]=(c,seq,self.controls(c,entry))
                last=at
            self.queue.update(batch)
            c.seq=seq
            if c.role=="agent":c.expiry=self.tick+self.lease_ticks
            for (when,_),(_,_,payload) in batch.items():
                heapq.heappush(self._booked,when)
                self.log("input",c,slot=c.slot,at=when,seq=seq,**payload)
            return
        payload=self.controls(c,request)
        when=checked_index(request.get("at",self.tick),until)
        if when<self.tick:raise Rejected("late input")
        if (when,c.slot) in self.queue:raise Rejected("tick already booked")
        if when==self.tick:
            self.apply_controls(c,seq,payload)
        else:
            self.queue[when,c.slot]=(c,seq,payload)
            heapq.heappush(self._booked,when)
            if c.role=="agent":c.expiry=self.tick+self.lease_ticks
        c.seq=seq
        self.log("input",c,slot=c.slot,at=when,seq=seq,**payload)

    def advance(self,count):
        if count==0:return
        target=self.tick+count
        while True:
            stop=target
            for slot,c in tuple(self.owners.items()):
                msg=self.queue.pop((self.tick,slot),None)
                if msg and msg[0] is c:
                    self.apply_controls(c,msg[1],msg[2])
                if c.expiry is not None and self.tick>=c.expiry:
                    self.log("seat_timeout",c,slot=slot)
                    self.release(c)
                    c.role="watch"
                    continue
                if c.release_at is not None and self.tick>=c.release_at:
                    self.unstick(slot)
                    c.release_at=None
                    self.log("release_timeout",c,slot=slot)
                if c.expiry is not None:stop=min(stop,c.expiry)
                if c.release_at is not None:stop=min(stop,c.release_at)
            while self._booked and self._booked[0]<=self.tick:
                heapq.heappop(self._booked)
            if self.tick==target:return
            if self._booked:stop=min(stop,self._booked[0])
            self.sim.request("advance",steps=stop-self.tick)
            self.tick=stop

    def check_generation(self,request):
        generation=request.get("generation")
        if type(generation) is not int or generation!=self.generation:raise Rejected("stale session")

    def _step_count(self,c,request):
        if c.role!="director":raise Rejected("director authority required")
        if not self.paused:raise Rejected("pause before stepping")
        if self.stepping:raise Rejected("manual step in progress")
        return checked_index(request.get("steps",1),10*self.hz+1)

    async def dispatch(self,c,request,progress=None):
        # A large paused step may take seconds of CPU on a busy host.
        # Keep the owner loop responsive to observations and heartbeats
        # without changing the physical step size or accepting a reset.
        if not isinstance(request,dict) or request.get("op")!="step":
            return self.handle(c,request)
        count=self._step_count(c,request)
        target=self.tick+count
        clock=asyncio.get_running_loop().time
        next_report=clock()+.25
        self.stepping=True
        try:
            while self.tick<target:
                self.advance(min(target-self.tick,8))
                if self.tick<target:
                    if progress and clock()>=next_report:
                        await progress(self.tick,target)
                        next_report=clock()+.25
                    await asyncio.sleep(0)
            self.log("step",c,steps=count)
        finally:
            self.stepping=False
        return self.snapshot(c)

    def handle(self,c,request):
        if not isinstance(request,dict):raise Rejected("object required")
        op=request.get("op")
        if op=="observe":return self.snapshot(c)
        if op=="ping":return {"op":"pong","tick":self.tick}
        if op=="input" and c.subscribed and c.role=="watch" and c.grant in ("agent","pilot"):
            # A previously authorised streaming pilot may have sent a final
            # packet before the takeover snapshot arrived. Do not execute it
            # or advance its ack. Send current ownership instead of a warning.
            if c.inbox.empty():self.mail(c,self.snapshot(c))
            return None
        if self.stepping:raise Rejected("manual step in progress")
        if op in ("input","schedule"):
            self.submit(c,request)
            return {"op":"accepted","seq":c.seq,"tick":self.tick} if not c.subscribed else None
        if op=="claim" and c.grant in ("agent","pilot"):
            self.check_generation(request)
            self.acquire(c,request.get("slot",c.slot))
            return self.welcome(c)
        if op=="yield":
            self.release(c)
            if c.role in ("pilot","agent"):c.role="watch"
            self.log("yield",c)
            return self.welcome(c)
        if op=="intent" and c.role in ("brain","director"):
            slot=checked_index(request.get("slot",c.slot),self.total)
            if c.role=="brain" and (slot!=c.slot or slot<self.seats):raise Rejected("wrong AI seat")
            self.check_generation(request)
            stamp=checked_index(request.get("tick"),self.tick+1)
            if self.tick-stamp>self.release_ticks:raise Rejected("expired intent")
            if request.get("intent") not in INTENTS:raise Rejected("invalid intent")
            intent=INTENTS.index(request["intent"])
            duration=finite(request.get("duration",8))
            if not .1<=duration<=120:raise Rejected("invalid duration")
            self.sim.request("assign",slot=slot,intent=intent,duration=duration)
            self.log("intent",c,slot=slot,intent=intent,duration=request.get("duration",8))
            return {"op":"accepted","tick":self.tick}
        if c.role!="director":raise Rejected("director authority required")
        if op=="take":
            self.acquire(c,request["slot"])
            return self.welcome(c)
        if op=="watch":
            slot=checked_index(request["slot"],self.total)
            self.release(c)
            c.slot=slot
            c.last_event=self.tick-1
            return self.welcome(c)
        if op=="pause":
            if type(request.get("value")) is not bool:raise Rejected("boolean required")
            self.paused=request["value"]
            self.log("pause",c,paused=self.paused)
        elif op=="step":
            count=self._step_count(c,request)
            self.advance(count)
            self.log("step",c,steps=count)
        elif op=="fault":
            slot=checked_index(request.get("slot",c.slot),self.total)
            params=dict(part=checked_index(request["part"],24),severity=finite(request["severity"]),
                        fire=request.get("fire",False) is True)
            self.sim.request("fault",slot=slot,**params)
            self.log("fault",c,slot=slot,**params)
        elif op=="reset":
            settings=request.get("config",self.config)
            self.start(settings)
            self.paused=True
            for other in self.clients:
                if other is not c:self.mail(other,self.welcome(other))
            return self.welcome(c)
        else:raise Rejected("unknown operation")
        return self.snapshot(c)

    @staticmethod
    def mail(client,message):
        if client.inbox.full():client.inbox.get_nowait()
        client.inbox.put_nowait(json.dumps(message,ensure_ascii=False,separators=(",",":")))

    async def run(self):
        clock=asyncio.get_running_loop().time
        previous=clock()
        accumulator=0.
        last_sent=0.
        generation=self.generation
        while True:
            now=clock()
            if self.generation!=generation:
                generation=self.generation
                accumulator=0.
                previous=now
            if not self.paused:
                accumulator+=max(0,min(now-previous,.2))*self.hz
                count=int(accumulator)
                if count:
                    self.advance(count)
                    accumulator-=count
            previous=now
            if now-last_sent>=1/30:
                for c in tuple(self.clients):
                    if c.subscribed and c.inbox.empty():
                        self.mail(c,self.snapshot(c))
                last_sent=now
            await asyncio.sleep(.003)
