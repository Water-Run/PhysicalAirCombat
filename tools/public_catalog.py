# SPDX-License-Identifier: GPL-3.0-or-later
"""Extract named public land uses and selected structures from area features.
The source files are the public extracts listed in data/city/source.sha256.
Intermediate geographic data remain separate from the program code.
"""
from pathlib import Path
import argparse
import json
from collections import Counter
import osmium
import shapely as sp
from shapely.geometry import shape
from strait_pages import ROOT,verify_source
from map_edges import PROVINCES,contains
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("--only",nargs="+",choices=PROVINCES)
options=parser.parse_args()

out=ROOT/"local/bake/facilities"
out.mkdir(parents=True,exist_ok=True)
for f in options.only or PROVINCES:
    source=ROOT/'local/cache'/(f+'-261225.osm.pbf')
    verify_source(source)
    objreader=osmium.FileProcessor(str(source)).with_locations().with_areas()
    factory=osmium.geom.GeoJSONFactory()
    kinds=Counter()
    with (out/('campuses-'+f+'.jsonl')).open('w',encoding='utf8')as dst:
        for obj in objreader.with_filter(osmium.filter.EntityFilter(osmium.osm.AREA)):
            t=obj.tags
            if t.get("military") or t.get("access") in ("private","no") or t.get("landuse") in ("military","construction") or t.get("building")=="construction": continue
            k=None
            if t.get("building") in ("train_station","transportation","stadium","sports_hall","grandstand","temple","pagoda","cathedral","university","mosque","museum","library","church","theatre","civic","hospital","hotel","mall","college","school","commercial","office","supermarket","tower"):k=t.get("building")
            if t.get("man_made") in ("lighthouse","obelisk","water_tower","windmill","tower"):k=t.get("man_made")
            if t.get('leisure') in ('stadium','sports_centre','track','sports_hall','arena','pitch','water_park','park','garden') and (t.get('leisure')!='pitch' or t.get("sport") in ('soccer','baseball','tennis','basketball','athletics')):k=t.get('leisure')
            if t.get('railway') in ('station','halt') and t.get('station') not in ('subway','light_rail','monorail','tram'):k='station'
            if t.get("tourism") in ("attraction","museum","theme_park","aquarium","viewpoint","hotel","artwork"):k=t.get("tourism")
            if t.get("historic") in ("monument","tower","city_gate","fort","castle","archaeological_site","memorial","ruins"):k=t.get("historic")
            if t.get("amenity") in ("cinema","theatre","arts_centre","place_of_worship","bus_station","school","hospital","library","university","college","marketplace","ferry_terminal","exhibition_centre") and (k not in ["church","pagoda","temple","mosque","cathedral"]):k=t.get("amenity")
            name=t.get('name:zh') or t.get('name') or t.get('name:en') or ''
            if not k or any(p in name for p in ('军区','军事','军事基地','军事管理','军用','军港','軍事','軍用','国防','國防','海防')):continue
            if not name and (not obj.is_area() or k not in ["park","garden","track","pitch","stadium","train_station","sports_hall","grandstand","temple","pagoda","lighthouse"]): continue
            if obj.is_area():
                try:g=shape(json.loads(factory.create_multipolygon(obj)))
                except (RuntimeError,ValueError):continue
                if g.is_empty:continue
                if not g.is_valid:g=sp.make_valid(g)
                if g.is_empty:continue
                x,y=g.centroid.x,g.centroid.y
                id_=('w' if obj.from_way() else 'r')+str(obj.orig_id())
            else:
                x,y=obj.location.lon,obj.location.lat
                g=None
                id_='n'+str(obj.id)
            if not contains(x,y):continue
            area=g.area*100500*110700 if g else 0
            if k in ('pitch','track') and area<550:continue
            entry=[k,id_,name,round(x,7),round(y,7),round(area),{s:t.get(s) for s in ['building','height','building:levels','sport','tower:type','roof:shape','roof:colour','religion','building:colour','operator'] if t.get(s)}]
            if g:entry.append(sp.to_geojson(g))
            dst.write(json.dumps(entry,ensure_ascii=False,separators=(',',':'))+'\n')
            kinds[k]+=1
    print(f,kinds,flush=True)
