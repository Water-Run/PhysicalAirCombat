# SPDX-License-Identifier: GPL-3.0-or-later
"""Small asynchronous client for local automation, multiplayer and decision plugins."""
import asyncio
from dataclasses import dataclass
import json
from typing import Protocol

from websockets.asyncio.client import connect


@dataclass(frozen=True)
class Intent:
    name: str
    seconds: float=5


class PilotBrain(Protocol):
    async def choose(self, observation: dict) -> Intent:
        """Choose a high-level simulator intent using only an assigned pilot's observations."""
        ...


class Client:
    def __init__(self,peer,hello):
        self.peer=peer
        self.hello=hello
        self.seq=0
        self._request_id=0
        self._lock=asyncio.Lock()

    @classmethod
    async def open(cls,url,key,role="agent",slot=0,name="PhysicalAirCombat agent"):
        peer=await connect(url,compression=None,proxy=None,max_size=4*1024*1024)
        try:
            await peer.send(json.dumps(dict(op="join",version=1,slot=slot,name=name,role=role,
                                            key=key,stream=False)))
            hello=json.loads(await asyncio.wait_for(peer.recv(),timeout=10))
            if hello.get("op")!="joined":
                raise ValueError("join failed")
            return cls(peer,hello)
        except BaseException:
            await peer.close()
            raise

    async def call(self,op,**kwargs):
        # A reset sends a new welcome even to non-streaming clients. Never
        # mistake it (or a late reply to a cancelled call) for an input ack.
        async with self._lock:
            self._request_id+=1
            request_id=self._request_id if self.hello.get("requestIds") else None
            fields=dict(kwargs,op=op)
            if request_id is not None:fields["requestId"]=request_id
            if op=="step" and self.hello.get("stepProgress"):fields["stepProgress"]=True
            await self.peer.send(json.dumps(fields,separators=(",",":"),allow_nan=False))
            return await self._receive(request_id,op)

    async def _receive(self,request_id,op):
        clock=asyncio.get_running_loop().time
        deadline=clock()+10
        while True:
            message=json.loads(await asyncio.wait_for(self.peer.recv(),timeout=max(0.,deadline-clock())))
            reply=message.get("op")
            if reply=="joined" and message["generation"]>=self.hello["generation"]:
                self.hello=message
            if request_id is not None and message.get("requestId")!=request_id:
                continue
            if reply=="progress" and op=="step":
                deadline=clock()+10
                continue
            if reply=="joined" and op not in ("take","watch","reset","claim","yield"):
                continue
            if reply=="error":raise ValueError(message["message"])
            if reply=="snapshot":
                for key in ("generation","role","controlled","tick","slot","paused","seatExpiresAt"):
                    if key in message:self.hello[key]=message[key]
            return message

    async def input(self,axes=None,buttons=(),at=None):
        self.seq+=1
        fields={"seq":self.seq,"generation":self.hello["generation"],"buttons":buttons}
        if axes is not None:fields["axes"]=axes
        if at is not None:fields["at"]=at
        return await self.call("input",**fields)

    async def schedule(self,frames):
        """Book ordered, future simulator ticks in a single all-or-none request."""
        self.seq+=1
        return await self.call("schedule",generation=self.hello["generation"],seq=self.seq,frames=frames)

    async def claim(self,slot=None):
        """Reacquire a released pilot seat using the original role only."""
        return await self.call("claim",generation=self.hello["generation"],
                               slot=self.hello["slot"] if slot is None else slot)

    async def decide(self,brain:PilotBrain,timeout=1.5):
        obs=await self.call("observe")
        if obs.get("role") not in (None,"brain","director") or "state" not in obs:return False
        try:
            proposal=await asyncio.wait_for(brain.choose(obs["state"]),timeout=timeout)
            if not isinstance(proposal,Intent):return False
            await self.call("intent",generation=obs["generation"],tick=obs["tick"],
                            intent=proposal.name,duration=proposal.seconds)
            return True
        except (TimeoutError,TypeError,ValueError,KeyError):
            # No order: the simulator continues its onboard policy.
            return False

    async def close(self):
        await self.peer.close()
