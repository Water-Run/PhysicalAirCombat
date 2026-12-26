# SPDX-License-Identifier: GPL-3.0-or-later
"""Stamp a dated local release without changing protocol or package IDs."""
from pathlib import Path
import argparse,datetime,re

ROOT=Path(__file__).resolve().parents[1]


def stamp(key):
    if not re.fullmatch(r"\d{4}\.\d{2}\.\d{2}\.\d+",key):
        raise ValueError("Use YYYY.MM.DD.sequence")
    day=datetime.datetime.strptime(key.rsplit(".",1)[0],"%Y.%m.%d").date()
    number=int(key.rsplit(".",1)[1])
    if not 0<=number<100:raise ValueError("Daily build counter outside 0..99")
    code=(day-datetime.date(2000,1,1)).days*100+number
    for file,tags in (("native/project.godot",("config/version",)),
                      ("native/export_presets.cfg",("application/file_version","application/product_version",
                                                    "application/short_version","application/version","version/name"))):
        target=ROOT/file
        text=target.read_text("utf8")
        for tag in tags:
            text,n=re.subn("^"+tag+r'=.*$',tag+'="'+key+'"',text,flags=re.M)
            if n!=1:raise ValueError((tag,n))
        text=re.sub(r"^version/code=\d+$","version/code="+str(code),text,flags=re.M)
        target.write_text(text,encoding="utf8",newline="\n")
    (ROOT/"VERSION").write_text(key+"\n",encoding="utf8",newline="\n")

if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("version")
    stamp(parser.parse_args().version)
