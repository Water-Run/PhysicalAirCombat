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

    @classmethod
    async def open(cls,url,key,role="agent",slot=0,name="PhysicalAirCombat agent"):
        peer=await connect(url,compression=None,proxy=None)
        try:
            await peer.send(json.dumps(dict(op="join",version=1,slot=slot,name=name,role=role,
                                            key=key,stream=False)))
            hello=json.loads(await peer.recv())
            if hello.get("op")!="joined":
                raise ValueError("join failed")
            return cls(peer,hello)
        except BaseException:
            await peer.close()
            raise

    async def call(self,op,**kwargs):
        await self.peer.send(json.dumps(dict(kwargs,op=op),separators=(",",":"),allow_nan=False))
        message=json.loads(await asyncio.wait_for(self.peer.recv(),timeout=10))
        if message.get("op")=="error":raise ValueError(message["message"])
        if message.get("op")=="joined":self.hello=message
        return message

    async def input(self,axes=None,buttons=(),at=None):
        self.seq+=1
        fields={"seq":self.seq,"generation":self.hello["generation"],"buttons":buttons}
        if axes is not None:fields["axes"]=axes
        if at is not None:fields["at"]=at
        return await self.call("input",**fields)

    async def decide(self,brain:PilotBrain,timeout=1.5):
        obs=await self.call("observe")
        if obs.get("role")=="watch" or "state" not in obs:return False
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
