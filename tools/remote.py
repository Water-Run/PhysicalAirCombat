# SPDX-License-Identifier: GPL-3.0-or-later
"""Run the heavy work of this checkout on another computer.

The tracked files travel over SSH to a mirror of their own, the command runs
there, and the output and the files asked for come back. Only the standard
library is needed here, on Windows, macOS or Linux.

  python tools/remote.py test                     build and run every CTest check
  python tools/remote.py test -R control_feel     only the matching checks
  python tools/remote.py build world_checks       build targets of the test tree
  python tools/remote.py run -- ./build/world_checks . formation
  python tools/remote.py run --get build/out -- python tools/tank_bays.py check J-10A
  python tools/remote.py bake J-7G F-20           tools/bake.mjs, generated models come back
  python tools/remote.py godot -- --headless -s res://tests/interface.gd
  python tools/remote.py godot --get build/pictures -- -s res://tests/interface.gd
  python tools/remote.py clean                    remove the mirror when a line of work is done
  python tools/remote.py status                   load, memory and disk over there

`local/remote.json` names the computer and is never committed:
  {"via": "JUMP", "host": "HOST", "root": "pac-work/lines", "name": "render", "slots": 1, "jobs": 6}
`via` may be left out. `name` is the mirror, one for each line of work.

A run waits while the computer is short of memory and refuses to start with
less than 20 GB of disk. Pictures, logs and temporary files of a mirror are
dropped once they are three days old, whole mirrors after a week without use.
"""
import argparse, hashlib, io, json, os, re, shlex, subprocess, sys, tarfile, time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
# Made there, or private, or too large to compare each time.
KEPT = ("build", "build-native", "node_modules", "native/.godot", "native/bin", "native/generated", "data/city", "data/city.version", "data/city.own", "local", "out", "home", ".used")


def settings():
    path = ROOT/"local/remote.json"
    if not path.exists():
        # A linked worktree shares the file of the main checkout.
        common = subprocess.run(["git", "rev-parse", "--path-format=absolute", "--git-common-dir"], cwd=ROOT,
                                capture_output=True, text=True, check=True).stdout.strip()
        path = Path(common).parent/"local/remote.json"
    if not path.exists():
        sys.exit("local/remote.json is missing. See the head of tools/remote.py.")
    conf = {"root": "pac-work/lines", "slots": 1, "jobs": 6} | json.loads(path.read_text("utf8"))
    conf.setdefault("name", re.sub(r"[^a-z0-9-]+", "-", ROOT.name.lower()))
    for key in ("root", "name"):
        if not re.fullmatch(r"[a-z0-9-]+(/[a-z0-9-]+)*", conf[key]):
            sys.exit(f"local/remote.json: {key} may hold a-z, 0-9, - and /")
    return conf


def client():
    """The ssh of Windows itself never ends when its input is a pipe. The one that comes with Git does."""
    if os.name == "nt":
        core = Path(subprocess.run(["git", "--exec-path"], capture_output=True, text=True, check=True).stdout.strip())
        for folder in core.parents:
            if (folder/"usr/bin/ssh.exe").exists():
                return str(folder/"usr/bin/ssh.exe")
    return "ssh"


SSH = client()


def shell(conf, command):
    """The argument list that runs one command on the far side."""
    opts = ["-o", "LogLevel=ERROR", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", "-o", "ServerAliveInterval=30"]
    if conf.get("via"):
        return [SSH, *opts, conf["via"], shlex.join(["ssh", *opts, conf["host"], command])]
    return [SSH, *opts, conf["host"], command]


def script(conf, text, stream=False):
    """Feed a script to bash over there. Its text never meets a quoting rule."""
    far = subprocess.Popen(shell(conf, "bash -s"), stdin=subprocess.PIPE, stdout=None if stream else subprocess.PIPE,
                           stderr=None if stream else subprocess.PIPE)
    out, err = far.communicate(text.encode())
    if stream:
        return far.returncode
    if far.returncode:
        sys.exit(err.decode("utf8", "replace")[-900:] or "the far side failed")
    return out.decode()


def tracked():
    def names(*which):
        return subprocess.run(["git", "ls-files", "-z", *which], cwd=ROOT,
                              capture_output=True, check=True).stdout.decode().split("\0")
    # The engine makes a .uid for every script. Those in the repository go along,
    # or an export would carry numbers that no longer match.
    found = names("--cached")+[n for n in names("--others", "--exclude-standard") if not n.endswith(".uid")]
    return sorted({n for n in found if n and not n.startswith(("local/", "data/city/"))
                   and (ROOT/n).is_file() and not (ROOT/n).is_symlink()})


def sync(conf):
    began = time.time()
    with ThreadPoolExecutor(4) as pool:
        files = tracked()
        here = dict(zip(files, pool.map(lambda n: hashlib.sha256((ROOT/n).read_bytes()).hexdigest(), files)))
    prune = " -o ".join(f"-path ./{k}" for k in KEPT)
    there = {}
    for line in script(conf, f"""set -e
cd ~; mkdir -p {conf['root']}; cd {conf['root']}
if [ ! -e {conf['name']} ]; then
 # The first time, start from the sources of a mirror that is already there.
 mkdir -p {conf['name']}; near=$(ls -td */.used 2>/dev/null | head -1)
 [ -z "$near" ] || (cd "$(dirname "$near")" && tar -cf - --exclude ./data/city $(printf ' --exclude ./%s' {' '.join(KEPT)}) .) | tar -xf - -C {conf['name']}
 rm -f {conf['name']}/.used
fi
cd {conf['name']}
find . \\( {prune} \\) -prune -o -type f -print0 | xargs -0 -n 200 $(command -v sha256sum || echo shasum -a 256)
""").splitlines():
        there[line[66:].removeprefix("./")] = line[:64]
    send = [n for n in files if there.get(n) != here[n]]
    # A .uid made over there stays for as long as its script does.
    gone = [n for n in there if n not in here and not (n.endswith(".uid") and n[:-4] in here)]
    if gone:
        script(conf, f"cd ~/{conf['root']}/{conf['name']} && python3 - <<'X'\nimport os\nfor f in {gone!r}:os.remove(f)\nX\n")
    if send:
        far = subprocess.Popen(shell(conf, f"tar -C {conf['root']}/{conf['name']} -xzmf -"), stdin=subprocess.PIPE,
                               stderr=subprocess.PIPE)
        with tarfile.open(fileobj=far.stdin, mode="w|gz") as tar:
            for name in send:
                data = (ROOT/name).read_bytes()
                info = tarfile.TarInfo(name)
                info.size, info.mode, info.mtime = len(data), 0o755 if data[:2] == b"#!" else 0o644, int(time.time())
                tar.addfile(info, io.BytesIO(data))
        far.stdin.close()
        err = far.stderr.read()
        if far.wait():
            sys.exit("sending failed: "+err.decode("utf8", "replace")[-400:])
    print(f"{len(files)} files, sent {len(send)}, removed {len(gone)}, {time.time()-began:.0f} s", flush=True)


# The far side. A slot limits how many lines work at once, so that a shared
# computer stays usable. The tools live in ~/pac-work/tools, see docs/remote.md.
PREFACE = """set -o pipefail
cd ~/{root}/{name} || exit 5
W=~/pac-work; S=$(echo $W/tools/py/lib/python3*/site-packages)
export PATH="$W/tools/bin:$W/tools/py/bin:$S/cmake/data/bin:/opt/homebrew/bin:$PATH" JSBSIM_DEBUG=0 PYTHONDONTWRITEBYTECODE=1 JOBS={jobs}
export GODOT="${{GODOT:-$(ls $W/tools/godot/Godot.app/Contents/MacOS/Godot $W/tools/godot/godot 2>/dev/null | head -1)}}"
# City data does not travel with the sources. Each version of it is kept over there once.
if [ "$(cat data/city.version 2>/dev/null)" != {city} ] && [ ! -e data/city.own ]; then
 C=$W/city/{city}; [ -d $C ] || {{ C=$(ls -td $W/city/*/ | head -1); echo "city data {city} is not there, using $(basename $C)"; }}
 rm -rf data/city; mkdir -p data; cp -Rc $C data/city 2>/dev/null || cp -R $C data/city; basename $C > data/city.version
fi
touch .used; find ~/{root} -mindepth 2 -maxdepth 2 -name .used -mtime +7 2>/dev/null | while read -r f; do rm -rf "$(dirname "$f")"; done
find build/pictures home/Library/Logs home/.local/share/godot -type f -mtime +3 -delete 2>/dev/null
[ -e node_modules ] || [ ! -d $W/tools/node_modules ] || ln -s $W/tools/node_modules node_modules
"""
CONFIGURE = """[ -f build/build.ninja ] || cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DAIRCOMBAT_SIM=ON \
-DAIRCOMBAT_BUILD_LAB=ON -DAIRCOMBAT_NATIVE=OFF -DPython3_EXECUTABLE=$W/tools/py/bin/python > build.log 2>&1 || {{ tail -20 build.log; exit 6; }}
ninja -C build -j $JOBS {targets} > build.log 2>&1 || {{ grep -E "error|FAILED" build.log | head -30; exit 7; }}
echo "built in $SECONDS s"
"""
NATIVE = """[ -f build-native/build.ninja ] || cmake -S . -B build-native -G Ninja -DCMAKE_BUILD_TYPE=Release -DAIRCOMBAT_SIM=ON \
-DAIRCOMBAT_BUILD_LAB=OFF -DAIRCOMBAT_NATIVE=ON -DAIRCOMBAT_GODOT_CPP=$W/terrain-tools/godot-cpp \
-DPython3_EXECUTABLE=$W/tools/py/bin/python > build-native.log 2>&1 || { tail -20 build-native.log; exit 6; }
ninja -C build-native -j $JOBS aircombat_native > build-native.log 2>&1 || { grep -E "error|FAILED" build-native.log | head -30; exit 7; }
mkdir -p native/bin home; L=$(find build-native -name "libaircombat_native*.dylib" -o -name "libaircombat_native*.so" | head -1)
T=native/bin/libaircombat.${L##*.}
# Written beside and renamed: macOS kills what loads a signed library that was
# overwritten in place while an older process still held it.
cmp -s "$L" "$T" || { cp "$L" "$T.new" && mv -f "$T.new" "$T"; }
[ -d native/.godot/imported ] || { cp -Rc $W/main-view/native/.godot native/.godot 2>/dev/null; true; }
HOME=$PWD/home "$GODOT" --path native --headless --import > home/import.log 2>&1
echo "library and import ready in $SECONDS s, $(grep -c ERROR home/import.log) import errors"
"""
# Waits for a free slot, then holds it for as long as the work runs. The work
# is stopped as a group when the time is up or the connection is gone.
HOLDER = r"""
import fcntl,os,signal,subprocess,sys,time
slots,limit,body=int(sys.argv[1]),float(sys.argv[2]),sys.stdin.read()
folder=os.path.expanduser('~/pac-work/slots');os.makedirs(folder,exist_ok=True)
def spare():
    # Share of the memory that programs can still have.
    try:
        if sys.platform=='darwin':
            return float(subprocess.run(['memory_pressure','-Q'],capture_output=True,text=True).stdout.rsplit(':',1)[1].strip(' %\n'))/100
        rows=dict(l.split(':') for l in open('/proc/meminfo'));return int(rows['MemAvailable'].split()[0])/int(rows['MemTotal'].split()[0])
    except Exception:return 1.
disk=os.statvfs(os.path.expanduser('~'));free=disk.f_bavail*disk.f_frsize/1e9
if free<20:print(f'only {free:.0f} GB of disk left there, nothing started',flush=True);sys.exit(28)
now=time.time()
files=[open(f'{folder}/{i}','w') for i in range(slots)];told=False;held=None
while held is None:
    for f in files:
        try:fcntl.flock(f,fcntl.LOCK_EX|fcntl.LOCK_NB);held=f;break
        except OSError:pass
    else:
        if not told:print('waiting for a free slot',flush=True);told=True
        time.sleep(3)
while spare()<.25:
    if time.time()-now>1800:print('memory stayed short, nothing started',flush=True);sys.exit(12)
    print('waiting for memory',flush=True);time.sleep(20)
work=subprocess.Popen(['nice','-n','10','bash','-c',body],stdin=subprocess.DEVNULL,start_new_session=True)
parent,end=os.getppid(),time.time()+limit
def stop(*_):
    try:os.killpg(work.pid,signal.SIGTERM);time.sleep(2);os.killpg(work.pid,signal.SIGKILL)
    except OSError:pass
for s in (signal.SIGTERM,signal.SIGHUP,signal.SIGINT):signal.signal(s,lambda *_:(stop(),sys.exit(143)))
while work.poll() is None:
    time.sleep(.4)
    if os.getppid()!=parent:stop();sys.exit(143)
    if time.time()>end:print(f'stopped after {limit:.0f} s',flush=True);stop();sys.exit(124)
sys.exit(work.returncode)
"""


def work(conf, body, limit):
    text = PREFACE.format(**conf)+body
    return script(conf, f"""H=$(mktemp); cat > $H <<'HOLDER_END'
{HOLDER}
HOLDER_END
python3 $H {int(conf['slots'])} {float(limit)} <<'BODY_END'
{text}
BODY_END
c=$?; rm -f $H; exit $c
""", stream=True)


def fetch(conf, paths):
    for name in paths:
        if name.startswith("/") or ".." in Path(name).parts:
            sys.exit(f"--get takes a path inside the checkout: {name}")
    far = subprocess.Popen(shell(conf, f"cd {conf['root']}/{conf['name']} && tar -czf - {shlex.join(paths)}"), stdout=subprocess.PIPE)
    count = 0
    with tarfile.open(fileobj=far.stdout, mode="r|gz") as tar:
        for item in tar:
            # Only what was asked for, and nothing but plain files.
            if item.isfile() and any(item.name == p.rstrip("/") or item.name.startswith(p.rstrip("/")+"/") for p in paths):
                target = ROOT/item.name
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(tar.extractfile(item).read())
                count += 1
    if far.wait():
        sys.exit("fetching failed")
    print(f"fetched {count} files")


def main():
    cli = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    cli.add_argument("what", choices=["sync", "test", "build", "run", "bake", "godot", "clean", "status"])
    cli.add_argument("--get", action="append", default=[], metavar="PATH", help="bring this file or folder back")
    cli.add_argument("--timeout", type=float, default=1500., help="seconds, the wait for a slot not counted")
    argv = sys.argv[1:]
    cut = argv.index("--") if "--" in argv else len(argv)
    args, rest = cli.parse_known_args(argv[:cut])
    rest += argv[cut+1:]
    conf = settings()
    if args.what == "clean":
        print(script(conf, f"cd ~/{conf['root']} && du -sh {conf['name']} && rm -rf {conf['name']} && echo removed"), end="")
        return 0
    if args.what == "status":
        print(script(conf, f"uptime; df -h ~ | tail -1; memory_pressure -Q 2>/dev/null || free -g; du -sh ~/{conf['root']}/* 2>/dev/null; true"), end="")
        return 0
    conf["city"] = subprocess.run(["git", "rev-parse", "HEAD:data/city"], cwd=ROOT, capture_output=True, text=True,
                                  check=True).stdout.strip()[:12]
    sync(conf)
    if args.what == "sync":
        return 0
    # One argument with spaces is a line of shell, several are one command.
    words = rest[0] if len(rest) == 1 and " " in rest[0] else shlex.join(rest)
    body = {
        "test": CONFIGURE.format(targets="")+f"ctest --test-dir build -j $JOBS --timeout 900 --output-on-failure {words} > ctest.log 2>&1; c=$?\n"
                "grep -E 'tests passed|\\((Failed|Timeout|Not Run)\\)|Total Test time' ctest.log; [ $c = 0 ] || grep -vE 'Passed|Start ' ctest.log | tail -60; exit $c",
        "build": CONFIGURE.format(targets=words),
        "run": words,
        "bake": f"node tools/bake.mjs {words}",
        "godot": NATIVE+f'HOME=$PWD/home "$GODOT" --path native --audio-driver Dummy --position 40,40 {words}',
    }[args.what]
    code = work(conf, body, args.timeout)
    wanted = args.get+(["native/generated"] if args.what == "bake" and not args.get and code == 0 else [])
    if wanted:
        fetch(conf, wanted)
    return code


if __name__ == "__main__":
    sys.exit(main())
