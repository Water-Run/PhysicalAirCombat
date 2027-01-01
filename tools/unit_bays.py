# SPDX-License-Identifier: GPL-3.0-or-later
"""Survey installed cases, support pads and liquid in the native gear-up airframe.

The moving cone is a real radome and a pod-driven generator sits inside its
cowling. Do not reject those installations for being within the inlet/cowl
outline. Check their own centrebody or the local rotor section instead.
"""
import argparse
import json
from pathlib import Path
import re

import numpy as np
from scipy.spatial import cKDTree

import cove
import fuel_tanks
import equipment_mounts
import tank_bays as tb

ROOT = Path(__file__).resolve().parents[1]
# Sections measured from the modelers in chengdu, lightning and shenyang_interior.
PLUG = {
    "Lightning-F6":[[-7.394,.004],[-7.091,.155],[-6.828,.269],[-6.733,.301],[-6.58,.327],[-6.397,.351]],
    "J-8I":[[-9.675,.003],[-9.495,.076],[-9.342,.158],[-9.206,.242],[-9.107,.291],[-8.946,.320],
            [-8.806,.327],[-8.725,.329],[-8.318,.337]],
    "J-7G":[[-6.72,.004],[-6.50,.082],[-6.26,.146],[-6.04,.181],[-5.83,.196],[-5.53,.19]],
}
CORE = re.compile(r"^(?:front fan|compressor|combustor|turbine|engine core|afterburner|jet pipe)$")


def grid(name, half, n=9):
    x,y,z = np.meshgrid(*[np.linspace(-.98*h,.98*h,n) for h in half], indexing="ij")
    points = np.column_stack([a.ravel() for a in (x,y,z)])
    if name.endswith("radar") or name.startswith("generator"):
        points = points[np.linalg.norm(points[:,:2]/np.array(half[:2]), axis=1) <= .99]
    if name=="irst":
        points = points[np.linalg.norm(points/(np.array(half)*[1.,1.,.74]),axis=1)<=1.]
    return points


def rotors(folder, key, spec):
    """Cored areas from the local rotor meshes. A full fan disc at the
    front station never sets the core radius further downstream."""
    nodes = json.loads((folder/(key+".json")).read_text("utf8"))["nodes"]
    result = []
    with (folder/(key+".bin")).open("rb") as stream:
        for node in nodes:
            part = node["part"]
            if part not in (7,8,*range(16,24)) or "mesh" not in node:
                continue
            idx = part-7 if part<16 else part-14
            if idx >= spec["engine_count"]:
                continue
            _,x,y = spec["engines"][idx]["point"]
            parent = node["parent"]
            while parent >= 0 and not CORE.match(nodes[parent]["name"]):
                parent = nodes[parent]["parent"]
            if parent<0:
                continue
            offset, count, _, _ = node["mesh"]
            stream.seek(offset)
            local = np.frombuffer(stream.read(count*44), "<f4").reshape(count,11)[:,:3]
            t = np.asarray(node["absolute"]).reshape(4,3)
            p = local@t[:3]+t[3]
            # Profile at axial stations. Include the hub and the blade path.
            radius = np.linalg.norm(p[:,:2]-[x,y], axis=1)
            zs, inv = np.unique(np.round(p[:,2],2),return_inverse=True)
            rs = np.zeros_like(zs)
            np.maximum.at(rs,inv.ravel(),radius)
            if rs.max()>.055:
                result.append((x,y,zs,rs))
    return result


class Space:
    def __init__(self, key, spec, rows):
        self.key, self.rows, self.spec = key, rows, spec
        folder = ROOT/"local/bake"
        self.craft = tb.Airframe(ROOT,folder,key,spec,rows)
        self.rotors = rotors(folder,key,spec)
        self.gear = cKDTree(self.craft.gear)
        layout = fuel_tanks.layout(key,spec)
        self.wing = layout["wing"]+layout["root"]
        self.chambers = []
        for c in layout["chambers"]:
            pts,ids = np.array(c["points"],np.float32),np.array(c["faces"],np.int32)
            a,b,d = np.moveaxis(pts[ids],1,0)
            self.chambers.append((pts.min(0),pts.max(0),tb.cast(pts,ids),np.cross(b-a,d-a)))

    def in_fuel(self,p):
        wet = np.zeros(len(p),bool)
        ray = np.array([.85711,.20397,.46612],np.float32)
        for lo,hi,scene,normals in self.chambers:
            indices = np.flatnonzero(((p>=lo)&(p<=hi)).all(1))
            if not len(indices):continue
            hit = scene.run(np.ascontiguousarray(p[indices],np.float32),np.tile(ray,(len(indices),1)))
            wet[indices] |= (hit>=0)&(normals[np.maximum(0,hit)]@ray>0.)
        x = np.abs(p[:,0])
        ribs = np.asarray(self.spec["plan"]["ribs"])
        lead,trail,y,thick = (np.interp(x,ribs[:,0],ribs[:,k]) for k in range(1,5))
        u = (p[:,2]-lead)/(trail-lead)
        for bay in self.wing:
            edge = (x>=bay["inner_m"])&(x<=bay["outer_m"])&(u>=bay["front"])&(u<=bay["back"])
            d = bay["depth_fraction"]/fuel_tanks.fullness(bay["front"],bay["back"])
            wet |= edge & (np.abs(p[:,1]-y) < .5*thick*d*fuel_tanks.profile(u.clip(0.,1.)))
        return wet

    def in_cove(self, p):
        """Points past the wall of the cove in which the flap and the aileron
        turn. The rule is that of the rear wall of the wing tanks."""
        plan = self.spec["plan"]
        ribs, hinge = plan["ribs"], plan["hinge"]
        x = np.abs(p[:,0])
        reach = np.linspace(ribs[0][0],ribs[-1][0],240)
        wall = np.interp(x,reach,[cove.cove_limit(ribs,hinge,v) for v in reach])
        rows = np.asarray([r[:3] for r in ribs])
        lead,trail = (np.interp(x,rows[:,0],rows[:,k]) for k in (1,2))
        return (x>=plan.get("flap_start_m",ribs[0][0]))&(x<=ribs[-1][0])&(p[:,2]>lead+wall*(trail-lead))

    def in_slat(self, p):
        """Points ahead of the hinge of a leading edge that turns. The line is
        the one that the wing tanks keep behind, see fuel_tanks.clear_hinges."""
        ribs = np.asarray([r[:3] for r in self.spec["plan"]["ribs"]])
        x = np.abs(p[:,0])
        lead,trail = (np.interp(x,ribs[:,0],ribs[:,k]) for k in (1,2))
        u = (p[:,2]-lead)/(trail-lead)
        out = np.zeros(len(p),bool)
        for inner,outer,hinge in self.craft.edges:
            out |= (x>=inner)&(x<=outer)&(u<hinge+fuel_tanks.HINGE_CLEARANCE)
        return out

    def in_bay(self, p):
        """Points in the room of a wheel bay, which may be open below: in four
        or more of the six axial directions the next wall turns its face here.
        Some linings are wound right on one side only, so the mirror image of
        a point counts as well. Wheel bays are symmetric."""
        faces = self.craft.group["well"]
        if not len(faces):
            return np.zeros(len(p),bool)
        q = np.ascontiguousarray(np.vstack((p,p*[-1.,1.,1.])),np.float32)
        seen = np.zeros(len(q),int)
        for way in np.vstack((np.eye(3),-np.eye(3))).astype(np.float32):
            hit = np.asarray(self.craft.scene["well"].run(q,np.tile(way,(len(q),1))))
            a,b,c = np.moveaxis(self.craft.xyz[faces[np.maximum(0,hit)]],1,0)
            seen += (hit>=0)&(np.cross(b-a,c-a)@way<0.)
        return (seen>=4).reshape(2,-1).any(0)

    def obstacles(self, name, part, p):
        other = np.zeros(len(p),bool)
        for tag,_,at,half in self.rows:
            if tag!=name and not tag.startswith(("tank","transfer")):
                other |= (np.abs(p-at)<half).all(1)
        shaft = np.zeros(len(p),bool)
        for x,y,zs,rs in self.rotors:
            near = (p[:,2]>=zs[0]) & (p[:,2]<=zs[-1])
            if near.any():
                shaft[near] |= np.hypot(p[near,0]-x,p[near,1]-y)<np.interp(p[near,2],zs,rs)
        if name=="radar" and self.key in PLUG:
            shape = np.asarray(PLUG[self.key])
            y = {"J-7G":.015,"J-8I":.002,"Lightning-F6":-.008}[self.key]
            radius = np.interp(p[:,2],shape[:,0],shape[:,1],left=0.,right=0.)
            beyond = np.hypot(p[:,0],p[:,1]-y)>radius
        else:
            # The IRST ball is deliberately proud of the windscreen. Only
            # its attachment pad needs to be in the deck below it.
            beyond = (tb.outside(self.craft,p) if name!="irst"
                      else (p[:,1]<self.rows_by_name[name][2][1]-.75*self.rows_by_name[name][3][1]) &
                      tb.outside(self.craft,p))
            shaft |= tb.in_voids(self.craft,p)
            if not (name.startswith("generator") and part in (7,8,*range(16,24))):
                shaft |= tb.enclosed(self.craft,"engine",p)
        well = tb.enclosed(self.craft,"well",p)
        if (self.key,name) in equipment_mounts.WELL_MOUNTS:
            # A reservoir on the wall of the unpressurised well must be
            # INSIDE this compartment. Its support and swept tyres are
            # checked independently, including the full retraction path.
            well = ~well
        else:
            well = well|self.in_bay(p)
        nook = self.in_cove(p) if part in (3,4,5,6) else np.zeros(len(p),bool)
        slat = self.in_slat(p) if part in (3,4,5,6) else np.zeros(len(p),bool)
        return dict(outer=beyond, cove=nook, slat=slat, rotor_or_duct=shaft, cabin=tb.enclosed(self.craft,"cabin",p),
                    well=well, gear=self.gear.query(p,distance_upper_bound=.02)[0]<.02,
                    fuel=self.in_fuel(p), adjacent=other)

    def pierced(self, name, at, half, n=13):
        """Share of the lines through a unit that cross the wall of a wheel well
        or of the cabin. A point test misses a case whose end stands in such a
        wall: a thin double wall encloses next to no points."""
        at,h = np.asarray(at,float),np.asarray(half,float)*.99
        turned = name.endswith("radar") or name.startswith("generator") or name=="irst"
        origins,ways,far = [],[],[]
        for ax in range(3):
            u,v = (i for i in range(3) if i!=ax)
            a,b = (q.ravel() for q in np.meshgrid(*[np.linspace(-1.,1.,n)]*2))
            o = np.zeros((len(a),3))
            o[:,u],o[:,v] = a*h[u],b*h[v]
            reach = np.full(len(o),h[ax])
            if turned:
                o = o[np.hypot(o[:,0]/h[0],o[:,1]/h[1])<=.99]
                reach = (np.full(len(o),h[2]) if ax==2 else
                         h[ax]*np.sqrt(np.maximum(0.,1.-(o[:,1-ax]/h[1-ax])**2)))
            o[:,ax] = -reach
            way = np.zeros_like(o)
            way[:,ax] = 1.
            origins.append(o+at);ways.append(way);far.append(2.*reach)
        origins,ways = (np.ascontiguousarray(np.concatenate(q),np.float32) for q in (origins,ways))
        far,crossed = np.concatenate(far),np.zeros(len(origins),bool)
        for kind in ("well","cabin"):
            if kind=="well" and (self.key,name) in equipment_mounts.WELL_MOUNTS or not len(self.craft.group[kind]):
                continue
            crossed |= np.asarray(self.craft.scene[kind].run(origins,ways,query="DISTANCE"))<far
        return float(crossed.mean())

    def survey(self, mounts):
        out = {}
        for name,part,at,half in self.rows:
            if name.startswith(("tank","transfer")):
                continue
            points = np.vstack((grid(name,half)+at, np.array(mounts[name]["feet"])))
            risks = self.obstacles(name,part,points)
            if (self.key,name) in equipment_mounts.WELL_MOUNTS:
                faces = self.craft.group["well"]
                n = np.array([0.,0.,-1.], np.float32)
                pads = np.asarray(mounts[name]["feet"],np.float32)
                hits = self.craft.scene["well"].run(pads,np.tile(n,(len(pads),1)))
                tris = self.craft.xyz[faces[np.maximum(0,hits)]]
                a,b,c = np.moveaxis(tris,1,0)
                normals = np.cross(b-a,c-a)
                gap = np.sum(normals*(a-pads),axis=1)/(normals@n+1.e-12)
                risks["unsupported"] = (hits<0)|(gap<0.)|(gap>.012)
            faults = {k:round(float(v.mean()),4) for k,v in risks.items() if v.any()}
            wall = self.pierced(name,at,half)
            if wall:faults["wall"] = round(wall,4)
            if faults:out[name] = faults
        return out

    @property
    def rows_by_name(self):
        return {r[0]:r for r in self.rows}

    def possibilities(self, row, half):
        """Nearby stations in the same compartment. Do not move a
        published service-panel station or swap left and right branches."""
        name,part,at,_ = row
        sign = np.sign(at[0])
        length = self.spec["length_m"]
        big = self.spec["role"] in ("liner","transport","bomber")
        radius = min(2.4, max(.42, length*.034))
        extent = radius*np.array([.86,.93,1.65])
        if name.startswith("generator"):
            extent[2] = min(1.35, extent[2])
        if part in (3,4):
            extent[:] = [radius*1.5,radius*.36,radius*1.9]
        elif name.endswith("radar"):
            extent[:] = [0,min(.37,radius*.7),radius]
        elif name.startswith("hydraulic") and self.key=="A340-313":
            extent[2] = 0
        # Use a deterministic low-discrepancy cloud in addition to the
        # axis-aligned moves, then rank by distance from the original unit.
        from scipy.stats.qmc import Halton
        delta = np.concatenate((Halton(3,scramble=False).random(16384)*2.-1.,
            np.vstack([np.linspace(-v,v,61) for v in np.eye(3)])))
        candidates = np.round(at+delta*extent,3)
        candidates = candidates[(np.sign(candidates[:,0])==sign)]
        if part in (3,4):
            ribs = np.asarray(self.spec["plan"]["ribs"])
            near = np.abs(candidates[:,0])
            candidates[:,1] = np.interp(near,ribs[:,0],ribs[:,3]).round(3)
            ok = np.ones(len(candidates),bool)
            for end in (-1,1):
                x = near+half[0]*end
                ok &= (x>=ribs[0,0]) & (x<ribs[self.spec["plan"]["division"],0])
                nose,aft,y,t = [np.interp(x,ribs[:,0],ribs[:,k]) for k in range(1,5)]
                for s in (-1,1):
                    q = (candidates[:,2]+half[2]*s-nose)/(aft-nose)
                    ok &= (q>.025) & (q<self.spec["plan"]["hinge"]-.005)
                    ok &= abs(candidates[:,1]-y)+half[1]+.002 < 2*q*(1.-q)*t
            candidates = candidates[ok]
        elif part in (0,1,2) and self.craft.barrel and not (self.key in PLUG and name=="radar"):
            rows = np.asarray([a[:4] for a in self.craft.barrel])
            ok = np.ones(len(candidates),bool)
            for s in (-1,1):
                z = candidates[:,2]+half[2]*s
                w,lo,hi = [np.interp(z,rows[:,0],rows[:,k]) for k in range(1,4)]
                h = .5*(hi-lo)
                dx = abs(candidates[:,0])
                dy = abs(candidates[:,1]-.5*(lo+hi))
                ok &= (z>rows[0,0]) & (z<rows[-1,0])
                for a,b in (((1,0),(0,1)) if name=="radar" else ((1,1),)):
                    ok &= np.hypot((dx+a*half[0])/np.maximum(w,.001),
                                   (dy+b*half[1])/np.maximum(h,.001)) < .993
            candidates = candidates[ok]
        for tag,_,center,h in self.rows:
            if tag!=name:
                candidates = candidates[(abs(candidates-center)>=half+h+.004).any(1)]
        cost = np.linalg.norm((candidates-at)*[1.,1.,.67 if big else .8],axis=1)
        return candidates[cost.argsort()]

    def suggest(self, mounts):
        """Offer a nearest clear station for review. There is no automatic
        adoption or reduction of the size of an installed case."""
        faults = self.survey(mounts)
        fitted = {}
        for name in faults:
            row = self.rows_by_name[name]
            _,part,at,h = row
            half = np.array(h)
            pad = mounts[name]
            feet = np.array(pad["feet"])-at
            candidates = self.possibilities(row,half)
            found = False
            for start in range(0,len(candidates),1536):
                nearby = candidates[start:start+1536]
                for checks in (np.zeros((1,3)), grid(name,half+.003,3),
                               np.vstack([grid(name,half,5),feet]),grid(name,half,9)):
                    if not len(nearby):
                        break
                    valid = []
                    count = max(1,18000//len(checks))
                    for offset in range(0,len(nearby),count):
                        region = nearby[offset:offset+count]
                        p = (region[:,None]+checks).reshape(-1,3)
                        bad = np.logical_or.reduce(list(self.obstacles(name,part,p).values()))
                        valid.append(region[~bad.reshape(len(region),-1).any(1)])
                        if len(checks)>140 and len(valid[-1]):
                            break
                    nearby = np.concatenate(valid)
                for point in nearby:
                    if self.pierced(name,point,half+.003):
                        continue
                    proposal = [name,part,point.tolist(),half.tolist()]
                    mount = equipment_mounts.mount(self.spec,proposal,pad["engines"],pad["bus"],self.key)
                    if any(b.any() for b in self.obstacles(name,part,np.array(mount["feet"])).values()):
                        continue
                    fitted[name] = proposal
                    row[2] = proposal[2]
                    found = True
                    break
                if found:break
            if not found:fitted[name] = None
        return fitted


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("keys",nargs="*")
    p.add_argument("--out",type=Path)
    p.add_argument("--check",action="store_true")
    p.add_argument("--suggest",action="store_true")
    args=p.parse_args()
    fleet,rows = tb.rows_of(ROOT)
    mounts=json.loads((ROOT/"data/installation-mounts.json").read_text("utf8"))
    report={}
    for k in args.keys or sorted(k for k in rows if (ROOT/"local/bake"/(k+".json")).exists()):
        space=Space(k,fleet[k],rows[k])
        pads=mounts.get(k)
        if pads is None:
            # No component model, so no registered supports. The case still needs its room.
            drives=equipment_mounts.drive_map(k,fleet[k])
            pads={r[0]:equipment_mounts.mount(fleet[k],r,*drives.get(r[0],([],-1)),model=k) for r in rows[k]}
        result=space.suggest(pads) if args.suggest else space.survey(pads)
        print(k,result,flush=True)
        report[k]=result
    if args.out:args.out.write_text(json.dumps(report,indent=2),encoding="utf8")
    return int(args.check and any(report.values()))


if __name__=="__main__":
    raise SystemExit(main())
