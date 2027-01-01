# SPDX-License-Identifier: GPL-3.0-or-later
"""Start a local authoritative PhysicalAirCombat simulation, no public relay required."""
import argparse
import asyncio
import contextlib
import json
from pathlib import Path
import sys
import ssl

from websockets.asyncio.server import serve
from websockets.exceptions import ConnectionClosed

from room import Room, Simulator, Rejected, checked_index, key_set


# The place of a row is the number of the preset, here as on every page.
WEATHER=json.loads((Path(__file__).resolve().parents[1]/"native/weather.json").read_text("utf8"))


async def send_updates(peer,client):
    while True:
        await peer.send(await client.inbox.get())


async def connection(room,peer):
    client=sender=None
    try:
        hello=json.loads(await asyncio.wait_for(peer.recv(),timeout=7))
        if not isinstance(hello,dict):raise Rejected("expected join")
        client=room.join(hello)
        await peer.send(json.dumps(room.welcome(client)))
        sender=asyncio.create_task(send_updates(peer,client))
        async def progress(tick,target):
            await peer.send(json.dumps({"op":"progress","requestId":request_id,"tick":tick,"target":target}))

        async for data in peer:
            request_id=None
            try:
                request=json.loads(data)
                if isinstance(request,dict) and "requestId" in request:
                    request_id=checked_index(request["requestId"],2**53)
                notify=request_id is not None and request.get("stepProgress") is True
                result=await room.dispatch(client,request,progress if notify else None)
            except (TypeError,ValueError,KeyError,RecursionError,OverflowError) as error:
                result={"op":"error","message":str(error)[:140]}
            if result is not None:
                if request_id is not None:result["requestId"]=request_id
                await peer.send(json.dumps(result,separators=(",",":")))
    except (TypeError,ValueError,KeyError,TimeoutError,RecursionError,OverflowError):
        await peer.close(1008,"Join denied")
    except ConnectionClosed:
        pass
    finally:
        if client is not None:room.leave(client)
        if sender:
            sender.cancel()
            with contextlib.suppress(asyncio.CancelledError,ConnectionClosed):
                await sender


async def main(args):
    local=Path(args.local)
    local.mkdir(parents=True,exist_ok=True)
    credentials=local/"roles.json"
    if not credentials.exists():
        with credentials.open("x",encoding="utf8") as out:
            json.dump(key_set(),out,indent=2)
        if sys.platform!="win32":credentials.chmod(0o600)
    keys=json.loads(credentials.read_text("utf8"))
    if not all(isinstance(keys.get(role),str) and len(keys[role])>=16 for role in key_set()):
        raise SystemExit("Invalid roles.json")
    context=None
    if args.cert:
        context=ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(args.cert,args.key)
    with Simulator(args.library) as sim, (local/"audit.jsonl").open("a",encoding="utf8") as log:
        config={"players":args.players,"scenario":args.scenario,"aircraft":args.aircraft,
                "runway":args.runway,"weather":args.weather}
        def record(payload):
            log.write(json.dumps(payload,ensure_ascii=False,separators=(",",":"))+"\n")
            if payload["action"]!="input" or payload["tick"]%120==0:log.flush()
        try:
            room=Room(sim,config,keys,paused=args.paused,audit=record)
        except Rejected as exc:
            raise SystemExit(f"Invalid simulation configuration: {exc}") from exc
        async with serve(lambda peer:connection(room,peer),args.bind,args.port,ssl=context,
                         max_size=16384,max_queue=16,compression=None,ping_timeout=12):
            print("Serving",args.bind,args.port,"| Private role keys in",credentials,flush=True)
            await room.run()


if __name__=="__main__":
    cli=argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--bind",default="127.0.0.1")
    cli.add_argument("--port",type=int,default=8777)
    cli.add_argument("--players",type=int,choices=range(1,9),default=2)
    cli.add_argument("--scenario",type=int,choices=range(9),default=8)
    cli.add_argument("--library",type=Path,help="Path to a local aircombat_host library")
    cli.add_argument("--aircraft",default="F-20",help="Player airframe registered in the selected simulation library")
    cli.add_argument("--runway",type=int,default=0)
    cli.add_argument("--weather",type=int,choices=range(len(WEATHER)),metavar=f"0-{len(WEATHER)-1}",help="，".join(f"{i} {w['name']}" for i,w in enumerate(WEATHER)),default=1)
    cli.add_argument("--paused",action="store_true")
    cli.add_argument("--local",default=str(Path(__file__).resolve().parents[1]/"local/server"))
    cli.add_argument("--cert",help="TLS certificate chain for WSS")
    cli.add_argument("--key",help="TLS private key path, never place under the client web root")
    args=cli.parse_args()
    if args.bind not in ("localhost","::1","127.0.0.1") and not args.cert:
        cli.error("Use --cert/--key or bind localhost behind a WSS reverse proxy")
    try:
        asyncio.run(main(args))
    except KeyboardInterrupt:
        pass
