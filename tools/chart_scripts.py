# SPDX-License-Identifier: GPL-3.0-or-later
"""Bake a character subset for switching the local script of existing labels.
Regenerate on a Windows workstation after adding CJK names. At runtime the
same mapping is used on each platform. Original OSM keys stay untouched.

python tools/chart_scripts.py             all characters, Windows only
python tools/chart_scripts.py --add REF   macOS: only characters whose labels are
                                          new since the git revision REF. Every
                                          other row stays as Windows wrote it.
"""
import argparse
from pathlib import Path
import ctypes
import re
import subprocess

ROOT=Path(__file__).resolve().parents[1]
OUTPUT=ROOT/"native/zh_script.gd"


DATA=["data/city/place-names.json","data/city/chart-hierarchy.json","data/city/place-supplement.json",
      "data/airfield-guide/places.json","data/airfield-guide/catalog.json"]
FLAGS=[("CN",0x02000000),("TW",0x04000000)]


def characters(read,scripts):
    labels="".join(read(name) for name in DATA)
    for name in scripts:
        if name!="native/zh_script.gd" and "tests" not in Path(name).parts:
            labels+=read(name)
    return set(re.findall("[\u3400-\u9fff]",labels))


def current():
    scripts=[p.relative_to(ROOT).as_posix() for p in sorted((ROOT/"native").rglob("*.gd"))]
    return characters(lambda name:(ROOT/name).read_text("utf8"),scripts)


def table(rows):
    """Rows of (character, replacement) for each script."""
    out=""
    for key,pairs in rows.items():
        pairs=sorted((a,b) for a,b in pairs if a!=b and len(b)==1)
        out+=f'const {key}_KEYS:="{"".join(a for a,_ in pairs)}"\n'
        out+=f'const {key}_TEXT:="{"".join(b for _,b in pairs)}"\n'
    return out


def generate():
    mapping=ctypes.windll.kernel32.LCMapStringW
    out=ctypes.create_unicode_buffer(4)
    def convert(cp,flag):
        if mapping(0x0804,flag,cp,-1,out,len(out))==0:
            raise ctypes.WinError()
        return out.value
    return table({key:[(c,convert(c,flag)) for c in current()] for key,flag in FLAGS})


def transform(text,name):
    """One ICU transform of Core Foundation."""
    cf=ctypes.CDLL("/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation")
    cf.CFStringCreateWithCString.restype=cf.CFStringCreateMutableCopy.restype=ctypes.c_void_p
    cf.CFStringCreateWithCString.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_uint32]
    cf.CFStringCreateMutableCopy.argtypes=[ctypes.c_void_p,ctypes.c_long,ctypes.c_void_p]
    cf.CFStringTransform.argtypes=[ctypes.c_void_p,ctypes.c_void_p,ctypes.c_void_p,ctypes.c_bool]
    cf.CFStringTransform.restype=cf.CFStringGetCString.restype=ctypes.c_bool
    cf.CFStringGetCString.argtypes=[ctypes.c_void_p,ctypes.c_char_p,ctypes.c_long,ctypes.c_uint32]
    utf8=0x08000100
    value=cf.CFStringCreateMutableCopy(None,0,cf.CFStringCreateWithCString(None,text.encode(),utf8))
    if not cf.CFStringTransform(value,None,cf.CFStringCreateWithCString(None,name.encode(),utf8),False):
        raise SystemExit(name+" is not available")
    out=ctypes.create_string_buffer(8*len(text)+8)
    cf.CFStringGetCString(value,out,len(out),utf8)
    return out.value.decode()


def extend(ref,source):
    git=lambda *a:subprocess.run(["git",*a],cwd=ROOT,check=True,capture_output=True,text=True).stdout
    scripts=[v for v in git("ls-tree","-r","--name-only",ref,"native").splitlines() if v.endswith(".gd")]
    known=characters(lambda name:git("show",ref+":"+name),scripts)
    fresh=sorted(current()-known)
    rows={}
    for key,name in (("CN","Hant-Hans"),("TW","Hans-Hant")):
        old=dict(zip(*(re.search(f'const {key}_{part}:="(.*)"',source)[1] for part in ("KEYS","TEXT"))))
        # How far the two libraries agree on what is known.
        same=sum(transform(c,name)==old.get(c,c) for c in sorted(known))
        print(key,"agrees on",same,"of",len(known))
        added=[(c,transform(c,name)) for c in fresh if c not in old]
        print(key,"new rows","".join(a+b+" " for a,b in added if a!=b))
        rows[key]=list(old.items())+added
    return table(rows)


if __name__=="__main__":
    cli=argparse.ArgumentParser()
    cli.add_argument("--add",metavar="REF")
    args=cli.parse_args()
    source=OUTPUT.read_text("utf8")
    fresh=extend(args.add,source) if args.add else generate()
    with OUTPUT.open("w",encoding="utf8",newline="\n") as stream:
        stream.write(source[:source.index("# BEGIN TABLE\n")+14]+fresh+source[source.index("# END TABLE"):])
