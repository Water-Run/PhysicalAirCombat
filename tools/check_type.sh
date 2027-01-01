#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Every geometry check of a baked and imported type, in the order they need.
#
#   GODOT=/path/to/godot PYTHON=/path/to/python tools/check_type.sh KEY...
#
# Run it after the bake, the import and a build of the native library.
# movement.gd and shell_leaks.gd need a window. The logs are in local/audit.
# Each type gives one line of exit codes, all 0 when it passes. Then follow
# the closed-skin figures against data/skin-limits.json, the tanks, the units, the struts,
# the control surfaces at both stops against data/traits/surface_fit.json,
# the crews of all baked types against their cockpits, and the area that shows through with the gear up, the gear down and the
# airbrake out. Do not bake while it runs: the poses name nodes by number.
set -u
cd "$(dirname "$0")/.." || exit 1
G=${GODOT:?set GODOT}; P=${PYTHON:-python3}; O=local/audit; mkdir -p $O
[ $# -gt 0 ] || { echo "usage: $0 KEY..."; exit 1; }
export PYTHONDONTWRITEBYTECODE=1
quiet() { nice "$G" --headless --audio-driver Dummy --path native "$@"; }
for k in "$@"; do
  nice "$G" --path native --audio-driver Dummy -s res://tests/movement.gd -- "$k" > "$O/$k-move.log" 2>&1 || echo "$k movement failed"
done
one() {
  k=$1; r=$k
  note() { r="$r $1:$2"; }
  quiet -s res://tests/gear_sweep.gd -- --articulation "$k" > "$O/$k-sweep.log" 2>&1; note sweep $?
  quiet -s res://tests/gear_sweep.gd -- "$k" > "$O/$k-stand.log" 2>&1; note stand $?
  quiet -s res://tests/gear_transit.gd -- "$k" > "$O/$k-transit.log" 2>&1; note transit $?
  for s in articulation sweep transit straight; do
    nice "$P" tools/crossing.py "$k" $s > "$O/$k-cross-$s.log" 2>&1; note cross-$s $?
  done
  nice "$P" tools/transit_contacts.py report "$k" > "$O/$k-contacts.log" 2>&1; note contacts $?
  nice "$P" tools/model_guard.py "$k" > "$O/$k-guard.log" 2>&1; note guard $?
  nice "$P" tools/clearance.py "$k" > "$O/$k-clear.log" 2>&1; note clear $?
  nice "$P" tools/shell_audit.py "$k" --res 360 --strict > "$O/$k-shell.log" 2>&1; note shell $?
  nice "$P" tools/equipment_skin.py check "$k" > "$O/$k-skin.log" 2>&1; note skin $?
  echo "$r"
}
for k in "$@"; do one "$k"; done
"$P" tools/skin_audit.py --check "$@"
"$P" tools/tank_bays.py check "$@"
"$P" tools/unit_bays.py --check "$@"
"$P" tools/unit_cuts.py --check "$@"
"$P" tools/strut_fit.py "$@"
"$P" tools/surface_fit.py --check "$@"
"$P" tools/crew_guard.py
case " $* " in *" F-15C "*)
  if [ -x build/brake_panel ]; then "$P" tools/brake_contact.py build/brake_panel; else echo "F-15C speed brake not compared: build brake_panel first"; fi
esac
for m in clean down brake; do
  flag=(); [ $m = clean ] || flag=("--$m")
  nice "$G" --path native --audio-driver Dummy --resolution 640x400 -s res://tests/shell_leaks.gd -- "check-$m" ${flag[@]+"${flag[@]}"} "$@" > "$O/leak-$m.log" 2>&1
  echo "leaks $m"; "$P" tools/shell_leaks.py "build/pictures/leaks/check-$m"
done
