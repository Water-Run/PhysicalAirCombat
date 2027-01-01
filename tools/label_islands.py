# SPDX-License-Identifier: GPL-3.0-or-later
"""Add names of mapped islands, island groups and missing counties.

Run after transport_chart.py. Inputs from © OpenStreetMap contributors,
ODbL 1.0. Polygons are used only to place text, never as map boundaries.
For archipelagos, keep the label inside the chart and near their members.
"""
from collections import Counter,defaultdict
import argparse
import json
from math import cos,radians,hypot
from pathlib import Path
import re

import osmium
import shapely as sp

from map_edges import PROVINCES,WEST,SOUTH,EAST,NORTH
from strait_pages import ROOT,CITY,verify_source

LANGS=("en","fr","de","es","ru","ja","ko","zh-Hans","zh-Hant")
BAD=re.compile(r"^(?:无名|無名|未命名|未定名|不明|Unnamed|Unknown|[._\d\-\s]+$|[A-Z]\d{1,4}$)",re.I)
ISLAND=re.compile(r"(?:岛|島|嶼|屿|嶝|礁|岩|Islet|Island|Rock)$",re.I)
GROUP=re.compile(r"(?:群岛|群島|列島|列岛|諸島|诸岛|Islands|Archipelago)$",re.I)
COUNTY=re.compile(r"(?:县|縣)$")
SUBREGIONS={"九龍","九龙","新界","香港島","香港岛"}
# Already supplied as wide-view region labels by chart_overlays.gd.
WIDE={"臺灣","台湾","澎湖群島","金門群島","馬祖列島","八重山諸島"}
INVENTORY=re.compile(r"(?:[-－]\d{1,3}|[（(]\d+[）)]|\d+[号號][楼樓]|Chamber)$",re.I)
# Two utility/building tags and a prefectural outline with most of its
# area outside the chart are not islands or in-map county seats.
EXCLUDE={"w129530077","w596760583","r3795635"}
# Kinmen's extract contains a county and town seats rather than two
# distinct main-island polygons. The two land anchors are illustration
# points inside that county, checked against the terrain, not surveyed
# geographic centres. The township office confirms both public names.
KINMEN_SOURCE="https://lieyu.kinmen.gov.tw/cp.aspx?Create=1&n=286CA93BF7AB1C6F"
KINMEN=[
    [3,24.466,118.391,"金門本島",{"en":"Kinmen Island","zh-Hans":"金门本岛"},"island","r3339695"],
    [4,24.445,118.240,"烈嶼（小金門）",{"en":"Lieyu (Little Kinmen)","zh-Hans":"烈屿（小金门）"},"island","r3339695"],
]


def properties(tags):
    if tags.get("military") or tags.get("access") in ("private","no") or tags.get("landuse")=="military":return
    name=tags.get("name")
    label=tags.get("name:zh") or name or tags.get("name:en")
    if not label or len(label)>48 or BAD.match(label) or not label.strip():return
    place=tags.get("place","")
    region=tags.get("boundary")=="administrative"
    coast=tags.get("natural") in ("coastline","rock","bare_rock","reef")
    if (place=="county" or region) and COUNTY.search(label):kind="county"
    elif label in SUBREGIONS and place in ("state","region","district","suburb","island"):kind="district"
    elif place=="archipelago" or (place or coast) and GROUP.search(label):kind="archipelago"
    elif place in ("island","islet"):kind=place
    elif coast and ISLAND.search(label):kind="islet"
    else:return
    variants={}
    for lang in LANGS:
        value=tags.get("name:"+lang)
        if lang=="en" and not value:
            value=tags.get("int_name") or tags.get("name:zh-Latn-pinyin")
        if value and value!=label and len(value)<80:variants[lang]=value
    if name and name!=label:variants["local"]=name
    return kind,label,variants


def label_point(p):
    poly=max((a for a in sp.get_parts(p) if a.geom_type=="Polygon"),key=lambda a:a.area,default=None)
    if poly is None or poly.is_empty:return None
    center=poly.centroid
    if not poly.contains(center):center=poly.representative_point()
    return center.x,center.y


def extract(cache):
    items={}
    bounds=sp.box(WEST+.00001,SOUTH+.00001,EAST-.00001,NORTH-.00001)
    geo=osmium.geom.GeoJSONFactory()
    for area in PROVINCES:
        source=cache/(area+"-261225.osm.pbf")
        verify_source(source)
        chain=osmium.FileProcessor(str(source)).with_locations().with_areas(
            osmium.filter.KeyFilter("place","boundary","natural"))
        for obj in chain.with_filter(osmium.filter.KeyFilter("place","boundary","natural")):
            if not obj.is_area() and not obj.is_node():continue
            item=properties(obj.tags)
            if item is None:continue
            kind,name,variants=item
            if obj.is_node():
                key="n"+str(obj.id)
                if not obj.location.valid():continue
                x,y=obj.location.lon,obj.location.lat
                extent=0.
                bbox=[x,y,x,y]
            else:
                key=("w" if obj.from_way() else "r")+str(obj.orig_id())
                if key in items:continue
                try:p=sp.from_geojson(geo.create_multipolygon(obj))
                except (RuntimeError,ValueError,sp.errors.GEOSException):continue
                if p.is_empty:continue
                if not p.is_valid:p=sp.make_valid(p)
                bbox=p.bounds
                if not bounds.intersects(p):continue
                p=sp.intersection(p,bounds)
                point=label_point(p)
                if not point:continue
                x,y=point
                extent=p.area*111.32*110.79*cos(radians(y))
            if not(WEST<=x<EAST and SOUTH<=y<NORTH):continue
            if key not in items:
                items[key]=[name,round(y,6),round(x,6),variants,kind,round(extent,6),
                            [round(v,6) for v in bbox]]
        print(source.name,len(items),flush=True)
    return items


def rank(kind,size):
    if kind=="archipelago" and 0.<size<.01:return 6
    if kind in ("county","district","archipelago") or size>78.:return 3
    if size>1.6:return 4
    if size>.053 or (size==0 and kind=="island"):return 5
    return 6


def supplement(base,items):
    known=defaultdict(list)
    for k,y,x,label in base:
        if k<=4:known[label].append((x,y))
    out=[]
    used=set()
    # Real area first, then nodes. Bound the duplicate test spatially so a
    # coincidentally named islet in another county keeps its own translations.
    def priority(key):
        _,_,_,variants,kind,size,_=items[key]
        # For an administration, an explicit label node generally lies
        # on its inhabited main island. A boundary centroid can be at sea.
        if kind=="county":return (0,not key.startswith("n"),-len(variants),-size,key)
        return (1,-size,not bool(re.search("[一-鿿]",items[key][0])),-len(variants),key)
    for key in sorted(items,key=priority):
        name,y,x,variants,kind,size,bbox=items[key]
        if BAD.match(name) or INVENTORY.search(name) or name in WIDE or key in EXCLUDE:continue
        if re.fullmatch(r"[A-Z](?:岛|島|嶼|屿)",name):continue
        if kind=="archipelago" and size>0.:
            # Using the largest member's anchor twice would suppress its
            # own label. The centre of the group may be between islands.
            x=round((max(WEST,bbox[0])+min(EAST,bbox[2]))*.5,6)
            y=round((max(SOUTH,bbox[1])+min(NORTH,bbox[3]))*.5,6)
        if (x,y) in used:continue
        duplicate=False
        for label in {name,variants.get("zh-Hant",name),variants.get("zh-Hans",name)}:
            for lon,lat in known[label]:
                gap=hypot(lon-x,lat-y)
                # Do not merge Lienchiang on Matsu with Lianjiang on the
                # coast merely because a simplified spelling is shared.
                county_near=2.1 if label==name else .025
                near={"county":county_near,"archipelago":.14,"district":.14,"island":.008}.get(kind,.006)
                if gap<near or (bbox[0]-.0002<=lon<=bbox[2]+.0002 and
                               bbox[1]-.0002<=lat<=bbox[3]+.0002):
                    duplicate=True
        if duplicate:continue
        known[name].append((x,y))
        used.add((x,y))
        out.append([rank(kind,size),y,x,name,variants,kind,key])
    if "r3339695" in items:
        for value in KINMEN:
            if not known[value[3]]:out.append(value)
    out.sort(key=lambda v:(v[0],v[1],v[2],v[-1]))
    return {"format":1,"credit":"© OpenStreetMap contributors · ODbL 1.0",
            "assisted_names":{"r3339695":KINMEN_SOURCE},"entries":out}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache",type=Path,default=ROOT/"local/cache")
    parser.add_argument("--city",type=Path,default=CITY)
    parser.add_argument("--save",type=Path,help="Save extracted records for further offline checks")
    parser.add_argument("--from-records",type=Path)
    parser.add_argument("--check",action="store_true")
    args=parser.parse_args()
    if args.from_records:data=json.loads(args.from_records.read_text("utf8"))
    else:data=extract(args.cache)
    if args.save:args.save.write_text(json.dumps(data,ensure_ascii=False),"utf8")
    result=supplement(json.loads((args.city/"place-names.json").read_text("utf8")),data)
    encoded=json.dumps(result,ensure_ascii=False,separators=(",",":"))+"\n"
    target=args.city/"place-supplement.json"
    if args.check:
        if encoded!=target.read_text("utf8"):raise ValueError("Stale island supplement")
    else:target.write_text(encoded,"utf8",newline="\n")
    print(len(result["entries"]),Counter(row[5]for row in result["entries"]),flush=True)


if __name__=="__main__":main()
