# SPDX-License-Identifier: GPL-3.0-or-later
"""Air volumes above the pressure floor or inside fitted crew compartments."""
import json
import math

import fuel_tanks


def install(data, profiles):
    records=json.loads((data/"pressure-zones.json").read_text("utf8"))["aircraft"]
    for key,zone in records.items():
        spec=profiles[key]
        source=zone["from"]
        if source=="profile":
            if spec["pressure_volume_m3"]<=0.:
                raise ValueError(key+": empty pressure zone")
            continue
        shape=json.loads((data/"shells"/(key+".json")).read_text("utf8"))
        rows=[row[:4] for row in zone.get("glass",shape.get(source,()))]
        lo,hi=zone.get("limits",[rows[0][0],rows[-1][0]])
        if not rows[0][0]<=lo<spec["eye_m"][0]<hi<=rows[-1][0]:
            raise ValueError(key+": pilot seat outside pressure frames")
        def area(z):
            _,w,b,t=fuel_tanks.between(rows,z)
            if source=="barrel":
                return math.pi*.5*w*(t-b)*zone["free"]
            # Elliptical canopy crown above the sills. Effective depth
            # below them discounts the seat, pilot and consoles.
            crown=.5*(t-b) if zone.get("full_section") else t-b
            return math.pi*.5*w*crown+2.*w*zone["depth"]
        cuts=[lo, *(row[0] for row in rows if lo<row[0]<hi), hi]
        volume=sum((b-a)*(area(a)+4*area(.5*(a+b))+area(b))/6. for a,b in zip(cuts,cuts[1:]))
        if not volume>0. or any(y<=x for x,y in zip(cuts,cuts[1:])):
            raise ValueError(key+": invalid cabin")
        spec["pressure_volume_m3"]=round(volume,4)
