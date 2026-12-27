# SPDX-License-Identifier: GPL-3.0-or-later
"""Authoritative fixed-tick flight room. All mutating calls run on its owning loop."""
from __future__ import annotations

import asyncio
from dataclasses import dataclass, field
import json
import math
import secrets
import sys
from pathlib import Path
from typing import Any, Callable

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"tools"))
from host import Simulator, Rejected

ROLES = ("pilot", "agent", "watch", "brain", "director")
BUTTONS = frozenset(("power", "start", "engine1", "engine2", "parking", "gear", "flaps",
    "trim", "roll_trim", "yaw_trim", "vent", "cursor_x", "cursor_y", "airbrake", "assist", "split", "radar", "arm", "lock", "mode", "next_weapon",
    "next_track", "look_az", "look_el", "level", "extinguish", "center", "eject", "eject_hold", "canopy",
    "flare", "chaff", "home", "waypoint", "jettison", "silence", "lamp_test", "irst", "nav_lights", "landing_lights", "taxi_lights", "panel_lights"))
AXES = frozenset(("throttle","yaw","brake","brake_left","brake_right","split","pose","pitch","roll","trigger","center","runup","cannon","source"))
INTENTS = ("auto", "join", "follow", "patrol", "observe", "evade", "return", "land")


@dataclass(eq=False)
class Client:
    role: str
    slot: int
    name: str
    seq: int = -1
    last_input: int = 0
    last_event: int = -1
    expiry: int = 0
    subscribed: bool = True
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
        self.override:set[int]=set()
        self.queue:dict[tuple[int,int],tuple[Client,dict]]= {}
        self.generation=0
        self.start(config)

    def start(self,config):
        # The C++ constructor is transactional; validation occurs before
        # replacing the currently running flight.
        config={**config,'physicsHz':720}
        result=self.sim.start(**config)
        self.hz=result['hz']
        self.tick=result["tick"]
        self.config=dict(config)
        self.generation+=1
        self.seats=int(config.get("players",1))
        self.total=1+len(self.sim.request("observe",director=True)["peers"])
        self.queue.clear()
        self.override.clear()
        self.owners.clear()
        for client in self.clients:
            client.last_event=-1
            client.last_input=client.seq=-1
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
        client=Client(role,slot,name,last_input=self.tick,subscribed=request.get("stream",True) is True)
        if role in ("pilot","agent"):
            self.acquire(client,slot)
        self.clients.add(client)
        self.log("join",client,slot=slot)
        return client

    def release(self,client):
        if self.owners.get(client.slot) is client:
            del self.owners[client.slot]
            self.override.discard(client.slot)
            self.unstick(client.slot)
        self.queue={k:v for k,v in self.queue.items() if v[0] is not client}

    def leave(self,client):
        self.release(client)
        self.clients.discard(client)
        self.log("leave",client,slot=client.slot)

    def acquire(self,client,slot):
        slot=checked_index(slot,self.seats)
        old=self.owners.get(slot)
        if old is not None and old is not client:
            if client.role!="director" and not (client.role=="pilot" and old.role=="agent"):
                raise Rejected("seat occupied")
            self.release(old)
            if old.role!="director":old.role="watch"
        self.release(client)
        self.sim.request("control",slot=slot,mode=2)
        client.slot=slot
        client.last_input=self.tick
        self.owners[slot]=client
        if client.role=="director":self.override.add(slot)
        self.log("claim",client,slot=slot)

    def unstick(self,slot):
        # Empty axes release the stick, trigger and brakes but retain throttle.
        try:self.sim.request("input",slot=slot,axes={"center":True},buttons=[["arm",0]])
        except Rejected:pass

    def snapshot(self,client):
        slot=checked_index(client.slot,self.total)
        since=max(0,min(self.tick,client.last_event+1))
        frame=self.sim.request("observe",slot=slot,director=client.role=="director",since=since)
        client.last_event=self.tick-1
        frame.update(op="snapshot",generation=self.generation,paused=self.paused,
                     controlled=self.owners.get(slot) is client, role=client.role,
                     ack=client.seq)
        if client.role=="director":
            frame["ownership"]={str(k):{"name":v.name,"role":v.role} for k,v in self.owners.items()}
        if client.role=="brain":
            # A decision provider sees the same cockpit information as its
            # assigned pilot. It never obtains the authoritative world list.
            frame={k:frame[k] for k in ("op","ok","slot","tick","state","generation","paused")}
        return frame

    def welcome(self,client):
        return {"op":"joined","version":1,"hz":self.hz,"slot":client.slot,"seats":self.seats,
                "generation":self.generation,"config":self.config,"role":client.role,
                "controlled":self.owners.get(client.slot) is client,"paused":self.paused,
                "tick":self.tick}

    def submit(self,c,request):
        if self.owners.get(c.slot) is not c:
            raise Rejected("no seat authority")
        seq=checked_index(request.get("seq"),2**53)
        if seq<=c.seq:raise Rejected("stale sequence")
        if request.get("generation")!=self.generation:raise Rejected("stale session")
        axes=request.get("axes")
        buttons=request.get("buttons",[])
        if axes is not None and (not isinstance(axes,dict) or not axes.keys()<=AXES):
            raise Rejected("bad controls")
        if axes is not None:
            for k,v in axes.items():
                if k=="source":
                    checked_index(v,7)
                elif k in ("trigger","center","cannon","runup"):
                    if type(v) is not bool:raise Rejected("expected boolean")
                elif k=="pose":
                    if v is not None and (not isinstance(v,list) or len(v)!=2 or any(abs(finite(a))>math.pi+.01 for a in v)):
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
            if b[0]=="engine2" and self.sim.request("observe",slot=c.slot)["state"]["id"]=="F-20":
                raise Rejected("single engine")
        payload={"buttons":buttons}
        if axes is not None:
            if c.role=="agent":axes={**axes,"source":6}
            payload["axes"]=axes
        when=checked_index(request.get("at",self.tick),self.tick+2*self.hz+1)
        if when<self.tick:raise Rejected("late input")
        if when==self.tick:
            self.sim.request("input",slot=c.slot,**payload)
            c.last_input=self.tick
        else:
            if (when,c.slot) in self.queue:raise Rejected("tick already booked")
            self.queue[when,c.slot]=(c,payload)
        c.seq=seq
        self.log("input",c,slot=c.slot,at=when,seq=seq,**payload)

    def advance(self,count):
        target=self.tick+count
        while self.tick<target:
            for slot in list(self.owners):
                c=self.owners[slot]
                msg=self.queue.pop((self.tick,slot),None)
                if msg and msg[0] is c:
                    self.sim.request("input",slot=slot,**msg[1])
                    c.last_input=self.tick
                if self.tick-c.last_input>=self.hz//2:
                    self.unstick(slot)
                    c.last_input=self.tick
                    self.log("release_timeout",c,slot=slot)
            stop=min([target]+[k[0] for k in self.queue if k[0]>self.tick]+
                     [c.last_input+self.hz//2 for c in self.owners.values()])
            self.sim.request("advance",steps=stop-self.tick)
            self.tick=stop

    def handle(self,c,request):
        if not isinstance(request,dict):raise Rejected("object required")
        op=request.get("op")
        if op=="observe":return self.snapshot(c)
        if op=="ping":return {"op":"pong","tick":self.tick}
        if op=="input":
            self.submit(c,request)
            return {"op":"accepted","seq":c.seq,"tick":self.tick} if not c.subscribed else None
        if op=="yield":
            self.release(c)
            if c.role in ("pilot","agent"):c.role="watch"
            self.log("yield",c)
            return self.welcome(c)
        if op=="intent" and c.role in ("brain","director"):
            slot=checked_index(request.get("slot",c.slot),self.total)
            if c.role=="brain" and (slot!=c.slot or slot<self.seats):raise Rejected("wrong AI seat")
            if request.get("generation")!=self.generation:raise Rejected("stale session")
            stamp=checked_index(request.get("tick"),self.tick+1)
            if self.tick-stamp>240:raise Rejected("expired intent")
            intent=INTENTS.index(request["intent"])
            self.sim.request("assign",slot=slot,intent=intent,duration=finite(request.get("duration",8)))
            self.log("intent",c,slot=slot,intent=intent,duration=request.get("duration",8))
            return {"op":"accepted","tick":self.tick}
        if c.role!="director":raise Rejected("director authority required")
        if op=="take":
            self.acquire(c,request["slot"])
            return self.welcome(c)
        if op=="watch":
            self.release(c)
            c.slot=checked_index(request["slot"],self.total)
            return self.welcome(c)
        if op=="pause":
            if type(request.get("value")) is not bool:raise Rejected("boolean required")
            self.paused=request["value"]
            self.log("pause",c,paused=self.paused)
        elif op=="step":
            if not self.paused:raise Rejected("pause before stepping")
            count=checked_index(request.get("steps",1),10*self.hz+1)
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
            if not isinstance(settings,dict) or len(settings)>16:raise Rejected("invalid settings")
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
        while True:
            now=clock()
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
