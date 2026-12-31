# SPDX-License-Identifier: GPL-3.0-or-later
"""The grouped projection of the structure must not change a single bit.

Runs the same flights, damage and impacts with the vector path of the current
processor and with PAC_SCALAR_BRACES=1, then compares the state digests.
"""
import os
from pathlib import Path
import subprocess
import sys

root=Path(__file__).resolve().parents[1]
runs=[]
for scalar in ("0","1"):
    env=dict(os.environ,PAC_SCALAR_BRACES=scalar,JSBSIM_DEBUG="0")
    runs.append(subprocess.Popen([sys.argv[1],str(root)],env=env,stdout=subprocess.PIPE,text=True))
texts=[run.communicate(timeout=110)[0] for run in runs]
if any(run.returncode for run in runs):sys.exit("brace_paths did not finish")
rows=[text.splitlines() for text in texts]
if len(rows[0])<12 or len(rows[0])!=len(rows[1]):sys.exit(f"unexpected output {len(rows[0])} {len(rows[1])}")
if not any(int(line.rsplit(" ",1)[1])>0 for line in rows[0]):sys.exit("no case broke a tie")
for fast,plain in zip(*rows):
    if fast!=plain:sys.exit(f"first difference\n  grouped {fast}\n  scalar  {plain}")
print(f"{len(rows[0])} states identical")
