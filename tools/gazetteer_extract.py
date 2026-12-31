"""One pass over an OSM extract. Keeps named bridges, landmarks, coast features, main roads and boundaries."""
import sys,json,math,pickle
import osmium
from shapely import wkb
src,out=sys.argv[1:3]
W,S,E,N=109.75,20.,125.,30.
ROAD={'motorway','trunk','primary','secondary','tertiary','motorway_link','trunk_link','primary_link','unclassified','residential','service','pedestrian','footway','cycleway','busway'}
def dist(a,b):return math.hypot((a[0]-b[0])*111320*math.cos(math.radians((a[1]+b[1])/2)),(a[1]-b[1])*110790)
def inside(x,y):return W<=x<=E and S<=y<=N
def height(t):
    try:h=float(t.get('height','0').replace('m','').strip() or 0)
    except ValueError:h=0
    try:l=float(t.get('building:levels','0') or 0)
    except ValueError:l=0
    return h,l
TOUR={'attraction','museum','viewpoint','theme_park','zoo','aquarium','gallery'}
def landmark(t):
    if not any(k in t for k in('name','name:zh')):return None
    known='wikidata' in t or 'wikipedia' in t
    if t.get('boundary')=='administrative' or 'place' in t or 'highway' in t and t['highway']!='pedestrian' or 'waterway' in t or 'route' in t.get('type',''):return None
    h,l=height(t)
    if ('building' in t or 'building:part' in t) and (h>=150 or l>=40):return 'tower'
    if t.get('man_made') in('tower','lighthouse','obelisk','telescope','windmill','monument'):return t['man_made'] if known or t['man_made']=='lighthouse' else None
    if t.get('leisure')=='stadium':return 'stadium'
    if t.get('historic') and known:return 'historic'
    if t.get('historic') in('castle','fort','city_gate','pagoda','monument','ruins','archaeological_site','temple','citywalls'):return 'historic'
    if t.get('tourism') in TOUR and (known or t['tourism'] in('theme_park','museum')):return t['tourism']
    if t.get('amenity') in('theatre','arts_centre','place_of_worship','university','exhibition_centre','conference_centre','library','marketplace') and known:return t['amenity']
    if t.get('railway')=='station' and known and t.get('train')!='no' and t.get('station') not in('subway','light_rail','monorail'):return 'station'
    if t.get('building') and known:return 'building'
    if t.get('natural')=='peak' and known:return 'peak'
    if t.get('waterway')=='dam' or t.get('man_made')=='dam' :return 'dam' if known else None
    if t.get('power')=='plant' and known:return 'power_plant'
    if t.get('leisure') in('park','nature_reserve') and known:return 'park'
    if t.get('boundary') in('national_park','protected_area') and known:return 'scenic_area'
    return None
def coast(t):
    if not any(k in t for k in('name','name:zh')):return None
    if t.get('place') in('island','islet','archipelago'):return t['place']
    if t.get('natural') in('cape','bay','strait','reef','beach','shoal','peninsula','tidalflat','mud'):return t['natural']
    if t.get('landuse') in('harbour','port') or t.get('harbour') in('yes','harbour') or t.get('industrial')=='port' or t.get('seamark:type')=='harbour':return 'harbour'
    if t.get('man_made') in('breakwater','groyne'):return 'breakwater'
    if t.get('wetland')in('tidalflat','mangrove'):return t['wetland']
    return None
KEEP=('name','name:zh','name:zh-Hans','name:zh-Hant','name:en','alt_name','wikidata','wikipedia','ref','height','building:levels','bridge:name','bridge:structure','bridge','highway','railway','man_made','start_date','tourism','historic','religion','operator','maxspan','length','oneway','lanes','layer','lit','surface','maxspeed','motorroad','service')
def slim(t):return {k:t[k] for k in KEEP if k in t}
rows=[];roads={};bounds=[];areas=[]
fab=osmium.geom.WKBFactory()
fp=osmium.FileProcessor(src).with_locations().with_areas()
for o in fp:
    if not o.tags:continue
    t=dict(o.tags)
    if o.is_node():
        if not inside(o.lon,o.lat):continue
        k=landmark(t);c=coast(t)
        if k or c:rows.append(('landmark' if k else 'coast',k or c,'n%d'%o.id,o.lon,o.lat,slim(t),{}))
        continue
    if o.is_way():
        hw=t.get('highway');rw=t.get('railway')
        br=t.get('bridge','no')!='no'
        if hw in ROAD or rw in('rail','light_rail','subway','monorail','narrow_gauge'):
            p=[(n.lon,n.lat) for n in o.nodes if n.location.valid()]
            if len(p)<2:continue
            m=p[len(p)//2]
            if not inside(*m):continue
            L=sum(dist(a,b) for a,b in zip(p,p[1:]))
            if br:rows.append(('bridge',hw or rw,'w%d'%o.id,m[0],m[1],slim(t),{'len':L,'ends':[p[0],p[-1]]}))
            if hw in('motorway','trunk','primary'):
                key=(hw,t.get('ref',''),'' if t.get('ref') else t.get('name',''))
                q=roads.setdefault(key,{'len':0.,'box':[180,90,-180,-90],'names':{},'pts':[],'lanes':{},'oneway':0.,'bridge':0.,'lit':0.})
                q['len']+=L;b=q['box'];b[0]=min(b[0],m[0]);b[1]=min(b[1],m[1]);b[2]=max(b[2],m[0]);b[3]=max(b[3],m[1])
                n=t.get('name','');q['names'][n]=q['names'].get(n,0)+L
                l=t.get('lanes','');q['lanes'][l]=q['lanes'].get(l,0)+L
                if t.get('oneway')=='yes':q['oneway']+=L
                if br:q['bridge']+=L
                if t.get('lit')=='yes':q['lit']+=L
                q['pts'].append((round(m[0],4),round(m[1],4),round(L)))
        elif t.get('man_made') in('breakwater','groyne','pier') and not o.is_closed():
            k=coast(t)
            if k:
                p=[(n.lon,n.lat) for n in o.nodes if n.location.valid()]
                if p and inside(*p[len(p)//2]):rows.append(('coast',k,'w%d'%o.id,*p[len(p)//2],slim(t),{}))
        continue
    if o.is_area():
        ident=('w%d' if o.from_way() else 'r%d')%o.orig_id()
        adm=t.get('boundary')=='administrative' and t.get('admin_level') in('3','4','5','6','7','8')
        k=landmark(t);c=coast(t);mb=t.get('man_made')=='bridge'
        if not(adm or k or c or mb):continue
        try:g=wkb.loads(fab.create_multipolygon(o),hex=True)
        except Exception as e:print('geometry',ident,e,file=sys.stderr);continue
        if g.is_empty:continue
        if adm:bounds.append((int(t['admin_level']),t.get('name',''),t.get('name:zh',''),t.get('name:en',''),ident,wkb.dumps(g.simplify(.0002))));continue
        q=g.representative_point()
        if not inside(q.x,q.y):continue
        x0,y0,x1,y1=g.bounds
        extra={'box':[round(v,6) for v in(x0,y0,x1,y1)],'area':g.area*111320*110790*math.cos(math.radians(q.y))}
        rows.append(('bridge_area' if mb else 'landmark' if k else 'coast','bridge' if mb else k or c,ident,q.x,q.y,slim(t),extra))
pickle.dump({'rows':rows,'roads':roads,'bounds':bounds},open(out,'wb'))
from collections import Counter
print(src.split('/')[-1],Counter(r[0] for r in rows),len(roads),Counter(b[0] for b in bounds))
