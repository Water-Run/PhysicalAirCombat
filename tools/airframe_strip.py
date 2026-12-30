# SPDX-License-Identifier: GPL-3.0-or-later
"""Pack native frames as an animated WebP with a separate instrument strip.

python tools/airframe_strip.py frames.jsonl view.webp --width 1120 --fps 20
Each line describes a single real frame. Paths are relative to the manifest.
{"file":"000.png","time":0.0,"title":"F-20","phase":"巡航",
 "readings":[["真空速","175 m/s"],["法向载荷","1.00 g","load"],["右翼尖","+18 mm"]]}
"""
from argparse import ArgumentParser
from functools import lru_cache
from io import BytesIO
import json
import os
from pathlib import Path
from struct import pack

from PIL import Image, ImageDraw, ImageFont


@lru_cache(None)
def font(size, bold=False, number=False):
    system = Path(os.environ.get("WINDIR", "C:/Windows")) / "Fonts"
    latin = ["segoeuib.ttf", "segoeui.ttf"] if number else []
    options = [system / x for x in latin + (["msyhbd.ttc", "msyh.ttc"] if bold else ["msyh.ttc"])]
    options.extend([Path("/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"),
                    Path("/System/Library/Fonts/PingFang.ttc")])
    for path in options:
        if path.is_file():
            return ImageFont.truetype(str(path), size)
    raise FileNotFoundError("Install Microsoft YaHei or Noto Sans CJK")


def panel(row, width, progress):
    high = width*2
    u = high/1120
    h = 2*round(87*width/1120)
    graphic = Image.new("RGB", (high,h), "#122335")
    canvas = ImageDraw.Draw(graphic)
    canvas.rectangle((0, 0, high, round(u)), "#425567")

    def draw(x, y, text, size, tint, room, bold=False, num=False):
        text = str(text)
        latin = num and all(ord(c)<128 or c in "°−²·" for c in text)
        n = round(size*u)
        while n>round(10*u) and canvas.textlength(text, font(n,bold,latin))>room*u:
            n -= 1
        ff = font(n,bold,latin)
        left,top,right,bottom = ff.getbbox(text)
        if right-left > (room+3)*u:
            raise ValueError("Caption too long for this column: "+text)
        canvas.text((round(x*u)-left,round(y*u-(top+bottom)/2)),text,fill=tint,font=ff)

    blue,white,muted,gold="#6BC4FF","#F4F8FC","#B1C5D6","#FFBC6A"
    canvas.rounded_rectangle(tuple(round(a*u) for a in (21,20,25,64)),radius=round(u*2),fill=blue)
    draw(39,27,row["title"],20,white,134,True)
    draw(39,57,row["phase"],16,muted,135)
    # Keep individual 540 Hz steps distinct in slow-motion sequences.
    cells=[["时间",f'{float(row["time"]):.3f} s',"time"]]+row["readings"]
    if not 2<=len(cells)<=7:
        raise ValueError("Use one to six instrument readings")
    span=939./len(cells)
    for i,cell in enumerate(cells):
        x=181.+i*span
        canvas.line((round(x*u),round(19*u),round(x*u),round(65*u)),fill="#3C5163",width=max(1,round(u)))
        color={"time":blue,"load":gold}.get(cell[2] if len(cell)>2 else "",white)
        if len(cell)>2 and cell[2]=="utilisation":
            # This is a recorded demand/capacity ratio, not pressure in Pa.
            # No sample means no bar, including after a part is retired.
            demand=float(cell[3])
            if demand<0 or not demand<float("inf"):
                raise ValueError("Invalid demand/capacity ratio")
            color="#FF686C" if demand>=1 else "#FFBC6A" if demand>=.6 else "#64DCC0"
            if demand>0:
                canvas.rectangle((round((x+17)*u),round(75*u),
                                  round((x+17+(span-33)*min(demand,1))*u),round(78*u)),fill=color)
        draw(x+17,24,cell[0],15,muted,span-28)
        draw(x+17,56,cell[1],24,color,span-28,True,True)
    bar=h-max(2,round(3*u))
    canvas.rectangle((0,bar,high,h),fill="#30475C")
    canvas.rectangle((0,bar,round((high-1)*progress),h),fill="#46A9EC")
    return graphic.resize((width,h//2), Image.Resampling.LANCZOS)


def chunk(kind, body):
    return kind+pack("<I",len(body))+body+b"\0"*(len(body)%2)


def u24(n):
    return int(n).to_bytes(3,"little")


def render(row, parent, width, progress):
    with Image.open(parent/row["file"]) as image:
        height=round(width*image.height/image.width)
        scaled=image.convert("RGB").resize((width,height),Image.Resampling.LANCZOS)
    lower=panel(row,width,progress)
    canvas=Image.new("RGB",(width,height+lower.height))
    canvas.paste(scaled)
    canvas.paste(lower,(0,height))
    return canvas


def export(manifest, path, width, fps, quality):
    rows=[json.loads(line) for line in manifest.read_text("utf-8-sig").splitlines() if line.strip()]
    if len(rows)<2 or not 480<=width<=4096 or not 1<=fps<=60:
        raise ValueError("Check number of images, width and fps")
    path.parent.mkdir(parents=True,exist_ok=True)
    # Keep memory independent of sequence length. Each full frame has its
    # own VP8 payload. A fixed display cadence never changes the simulation.
    temp=path.with_suffix(".part")
    with temp.open("wb") as stream:
        for i,row in enumerate(rows):
            image=render(row,manifest.parent,width,i/(len(rows)-1))
            if i==0:
                size=image.size
                stream.write(b"RIFF\0\0\0\0WEBP")
                stream.write(chunk(b"VP8X",bytes([2,0,0,0])+u24(width-1)+u24(size[1]-1)))
                stream.write(chunk(b"ANIM",b"\0\0\0\xff\0\0"))
            if size!=image.size:
                raise ValueError("Every source must have the same aspect ratio")
            data=BytesIO()
            image.save(data,"WEBP",quality=quality,method=4)
            body=data.getvalue()[12:]
            if body[:4] not in (b"VP8 ",b"VP8L"):
                raise ValueError("Expected one RGB WebP image per frame")
            duration=round((i+1)*1000/fps)-round(i*1000/fps)
            head=bytes(6)+u24(width-1)+u24(size[1]-1)+u24(duration)+bytes([2])
            stream.write(chunk(b"ANMF",head+body))
        length=stream.tell()
        stream.seek(4)
        stream.write(pack("<I",length-8))
    with Image.open(temp) as check:
        if check.n_frames!=len(rows) or check.size!=size:
            raise ValueError("WebP stream verification failed")
        for i in range(len(rows)):
            check.seek(i)
            check.load()
    temp.replace(path)
    print(path,len(rows),"frames",size,round(length/1048576,2),"MiB")


if __name__=="__main__":
    cli=ArgumentParser(description=__doc__)
    cli.add_argument("manifest",type=Path)
    cli.add_argument("path",type=Path)
    cli.add_argument("--width",type=int,default=1120)
    cli.add_argument("--fps",type=float,default=20.)
    cli.add_argument("--quality",type=int,default=84,choices=range(1,101),metavar="1..100")
    args=cli.parse_args()
    export(args.manifest,args.path,args.width,args.fps,args.quality)
