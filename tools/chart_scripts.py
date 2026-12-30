# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake a character subset for switching the local script of existing labels.
Regenerate on a Windows workstation after adding CJK names. At runtime the
same mapping is used on each platform. Original OSM keys stay untouched.
"""
from pathlib import Path
import ctypes
import re

ROOT=Path(__file__).resolve().parents[1]
OUTPUT=ROOT/"native/zh_script.gd"


def generate():
    labels=(ROOT/"data/city/place-names.json").read_text("utf8")
    labels+=(ROOT/"data/city/chart-hierarchy.json").read_text("utf8")
    labels+=(ROOT/"data/city/place-supplement.json").read_text("utf8")
    for key in ("places","catalog"):
        labels+=(ROOT/"data/airfield-guide"/(key+".json")).read_text("utf8")
    for path in sorted((ROOT/"native").rglob("*.gd")):
        if path!=OUTPUT and "tests" not in path.parts:
            labels+=path.read_text("utf8")
    alphabet=sorted(set(re.findall("[\u3400-\u9fff]",labels)))
    mapping=ctypes.windll.kernel32.LCMapStringW
    out=ctypes.create_unicode_buffer(4)
    def convert(cp,flag):
        if mapping(0x0804,flag,cp,-1,out,len(out))==0:
            raise ctypes.WinError()
        return out.value
    table=''
    for key,flag in [("CN",0x02000000),("TW",0x04000000)]:
        rows=[(c,convert(c,flag)) for c in alphabet]
        pairs=[(a,b) for a,b in rows if a!=b and len(b)==1]
        table+=f'const {key}_KEYS:="{"".join(a for a,_ in pairs)}"\n'
        table+=f'const {key}_TEXT:="{"".join(b for _,b in pairs)}"\n'
    return table


if __name__=="__main__":
    source=OUTPUT.read_text("utf8")
    OUTPUT.write_text(source[:source.index("# BEGIN TABLE\n")+14]+generate()+source[source.index("# END TABLE"):],encoding="utf8",newline="\n")
