// SPDX-License-Identifier: GPL-3.0-or-later
// Shared attachment plates and missing hardware. Authored assemblies such
// as a moving scanner keep their own geometry. A fastener belongs to the
// physical unit and the carrier that react its load.
import * as T from "three";
import {readFileSync} from "node:fs";
import {batch,box,color,disc,group,line,ring,rod,runsBeside,tau,vec,type V} from "./geometry";
import installed from "../../data/installations.json";

type Item=[string,number,V,V];
type Mount={feet:V[];axis:number;side:number;bolt_m:number;engines:number[];probe_m?:number;
  sockets?:V[];union?:V;sump?:V};
const fasteners=JSON.parse(readFileSync("data/installation-mounts.json","utf8")) as Record<string,Record<string,Mount>>;
const alloy=color("#a4b2b5",.43,.63),black=color("#182126",.75,.09),green=color("#586452",.64,.21);
const cable=color("#2f3735",.85,.12),supply=color("#985737",.61,.32),steel=color("#70848c",.35,.64);
const brass=color("#b9945a",.43,.56),seal=color("#3b4347",.67,.16);

function alternator(unit:T.Group,half:V){
  const [w,h,d]=half,r=.92*Math.min(w,h);
  rod(unit,steel,[0,0,-.65*d],[0,0,.82*d],r,r*.97,28);
  rod(unit,alloy,[0,0,-.86*d],[0,0,-.65*d],r*.64,r,28);
  rod(unit,black,[0,0,-d],[0,0,-.85*d],r*.42,r*.42,20);
  rod(unit,seal,[0,0,.81*d],[0,0,d],r*.83,r*.72,26);
  for(const z of [-.63,.03,.79])ring(unit,alloy,[0,0,z*d],r,.052*r,24);
  for(let k=0;k<18;k++){
    const t=k*tau/18,x=r*Math.sin(t),y=r*Math.cos(t);
    rod(unit,k%3?steel:alloy,[x*.992,y*.992,-d*.59],[x*.985,y*.985,d*.76],r*.032,r*.034,6);
    // Cooling openings in the end shield. The exposed shaft runs
    // inside the annular drive flange, with six studs on the face.
    const slot=box(unit,black,[.604*x,.604*y,d*.992],[r*.09,r*.123,d*.019],d*.006);
    slot.rotation.z=-t;
    if(k%3===0)rod(unit,brass,[x*.54,y*.54,-.838*d],[x*.54,y*.54,-.919*d],r*.048,r*.048,6);
  }
  ring(unit,steel,[0,0,-.868*d],r*.619,r*.053,28);
  rod(unit,steel,[0,0,-.995*d],[0,0,-.92*d],.31*r,.33*r,20);
  disc(unit,brass,[0,0,-.998*d],.219*r,18).rotation.y=Math.PI;
  box(unit,black,[0,.78*h,.25*d],[1.1*w,.37*h,.64*d],r*.05);
  for(const s of [-1,1]){
    rod(unit,brass,[.5*w*s,.834*h,.34*d],[.65*w*s,.834*h,.34*d],r*.119,r*.112,8);
    line(unit,s<0?cable:supply,[[.61*w*s,.834*h,.34*d],[.749*w*s,.801*h,.42*d],
      [.79*w*s,.61*h,.72*d],[.56*w*s,.42*h,.88*d]],r*.062,7,4);
    for(const z of [.061,.441])rod(unit,alloy,[.405*w*s,.946*h,z*d],[.405*w*s,.996*h,z*d],.05*r,.05*r,6);
  }
}

function accumulator(unit:T.Group,half:V,number:number){
  const [w,h,d]=half, radius=Math.min(.49*w,.84*h);
  const x=-w*.26;
  rod(unit,steel,[x,0,-.79*d],[x,0,.83*d],radius,radius,18);
  for(const s of [-1,1]){
    rod(unit,alloy,[x,0,s*d*.77],[x,0,s*d*.94],radius*.95,radius*.68,18);
    rod(unit,brass,[x,0,s*d*.91],[x,0,s*d],radius*.28,radius*.28,6);
  }
  box(unit,green,[w*.57,0,0],[w*.51,h*1.21,d*1.15],radius*.11);
  for(const s of [-1,1]){
    const y=h*.49*s;
    line(unit,alloy,[[x,y,-.59*d],[.48*w,y,-.78*d],[.68*w,y,-.57*d],[.68*w,y,.52*d],
      [.52*w,y,.79*d],[x,y,.6*d]],Math.min(w,h)*.103,6,10);
    ring(unit,number===1?supply:black,[x,0,.59*d*s],radius,.082*radius,18);
  }
}

// The two 737 receivers stand upright on the forward wheel-bay bulkhead.
// The removable straps span the case, with a sight tube and two fittings
// on the service side. The bulkhead, not a wing panel, takes the load.
function wellReservoir(unit:T.Group,half:V,number:number){
  const [w,h,d]=half,x=-.09*w,r=Math.min(.75*w,.793*d);
  box(unit,green,[0,0,-d*.954],[1.78*w,1.7*h,d*.089],.004);
  rod(unit,steel,[x,-.67*h,0],[x,.67*h,0],r,r,30);
  for(const s of [-1,1]){
    rod(unit,alloy,[x,.67*s*h,0],[x,.84*s*h,0],r,r*.67,30);
    rod(unit,brass,[x,.84*s*h,0],[x,.96*s*h,0],r*.213,r*.213,6);
    rod(unit,seal,[x,.435*s*h,0],[x,.531*s*h,0],r*1.035,r*1.035,30);
    box(unit,alloy,[x,.48*s*h,-.77*d],[1.44*w,.098*h,.36*d],.003);
    line(unit,steel,[[x,.89*s*h,0],[.78*w,.89*s*h,0],[.833*w,.71*s*h,.19*d],
                    [.833*w,.31*s*h,.19*d]],.009,8,6);
  }
  const z=r+.009;
  rod(unit,black,[x,-.42*h,z],[x,.42*h,z],.021,.021,8);
  rod(unit,number===1?supply:alloy,[x,-.38*h,z+.016],[x,.32*h,z+.016],.009,.009,10);
  for(let i=-3;i<=3;i++)box(unit,brass,[x+.032,i*h*.103,z+.009],[.021,.003,.003]);
}

function electronics(unit:T.Group,half:V,battery:boolean){
  const [w,h,d]=half,r=Math.min(w,h,d);
  box(unit,battery?green:seal,[0,-.08*h,0],[1.88*w,h*1.61,d*1.86],r*.09);
  box(unit,battery?black:steel,[0,.737*h,0],[1.96*w,h*.13,d*1.94],r*.027);
  for(const s of [-1,1]){
    const x=.63*w*s;
    rod(unit,brass,[x,.74*h,-.6*d],[x,.935*h,-.6*d],.104*r,.104*r,8);
    line(unit,s<0?black:supply,[[x,.922*h,-.6*d],[x,.94*h,.08*d],[x*.76,.9*h,.71*d]],.055*r,6,6);
    box(unit,alloy,[0,-.01*h,d*.515*s],[1.955*w,1.79*h,.065*r],r*.011);
  }
  if(battery)for(let j=0;j<5;j++)rod(unit,seal,[(j-2)*.225*w,.802*h,0],[(j-2)*.225*w,.881*h,0],r*.081,r*.084,12);
  else for(let j=-3;j<=3;j++)
    box(unit,alloy,[j*.22*w,.0,-.935*d],[.05*r,1.17*h,.055*r]);
}

function transferUnit(unit:T.Group,r:number,top:number){
  // The strainer, wet motor, float tube and retaining socket fit the
  // uninterrupted liquid column found by chamber_fit. No vertical tube
  // is allowed to pierce a dry inlet or an adjacent bladder.
  const layer=(a:number,b:number,lo:number,hi:number,paint:T.Material)=>
    rod(unit,paint,[0,a*r,0],[0,b*r,0],lo*r,hi*r,20);
  layer(-.935,-.84,.916,.916,steel);
  layer(-.84,-.49,.745,.702,black);
  layer(-.49,-.364,.774,.777,brass);
  layer(-.364,.493,.672,.672,alloy);
  layer(.493,.66,.672,.46,steel);
  layer(.66,.86,.46,.31,brass);
  for(let i=0;i<14;++i){
    const q=i*tau/14,x=Math.cos(q)*r,z=Math.sin(q)*r;
    rod(unit,steel,[.75*x,-.844*r,.75*z],[.71*x,-.49*r,.71*z],.035*r,.035*r,5);
  }
  if(top>1.16*r){
    rod(unit,alloy,[0,r*.86,0],[0,top,0],.284*r,.284*r,12);
    rod(unit,seal,[0,top-.22*r,0],[0,top,0],.486*r,.507*r,12);
    for(const q of [.24,.55,.84]){
      const y=r+(top-1.15*r)*q;
      rod(unit,brass,[0,y,0],[0,y+.042*r,0],.32*r,.32*r,12);
    }
    line(unit,cable,[[.56*r,.24*r,0],[.61*r,r,0],[.39*r,top-.34*r,0],[.29*r,top-.16*r,0]],.048*r,5,2);
  }
}

function scanner(unit:T.Group,half:V,weather:boolean){
  const [w,h,d]=half,r=Math.min(w,h)*.85;
  box(unit,black,[0,0,d*.74],[1.3*w,1.18*h,d*.32],r*.03);
  const antenna=group(unit,weather?"weather dish":"antenna");
  rod(antenna,alloy,[0,0,-.29*d],[0,0,.58*d],.46*r,.21*r,18);
  rod(antenna,steel,[0,0,-.4*d],[0,0,-.23*d],r,r*.84,38);
  disc(antenna,brass,[0,0,-.411*d],.93*r,40).rotation.y=Math.PI;
  for(let j=-7;j<=7;j++){
    const y=r*j/8.6,x=Math.sqrt(.84*r*r-y*y);
    rod(antenna,alloy,[-x,y,-.43*d],[x,y,-.43*d],r*.011,r*.011,5);
  }
  ring(antenna,black,[0,0,-.426*d],r*.976,r*.028,40);
  batch(antenna);
}

function fittings(unit:T.Group,m:Mount){
  const g=group(unit,"installation rails");
  const axis=new T.Vector3().setComponent(m.axis,m.side);
  const r=m.bolt_m*.5;
  unit.updateWorldMatrix(true,true);
  const inv=unit.matrixWorld.clone().invert();
  // Use the absolute unposed coordinates, also for equipment under the
  // intake jack or a nacelle mounted with its own local datum.
  const feet=m.feet.map(p=>vec(p).applyMatrix4(inv));
  const up=axis.clone().transformDirection(inv);
  const centre=feet.reduce((a,p)=>a.add(p),new T.Vector3()).multiplyScalar(.25);
  // Locate the fixed casing beneath the backing plate, before the
  // rails themselves exist. The support can be on any of the six faces.
  const hardware:T.Mesh[]=[];
  for(const child of unit.children)if(child!==g)child.traverse(node=>{
    if(node instanceof T.Mesh)hardware.push(node);
  });
  // A common backing pad transmits the shank reactions. Keep the rails
  // and plate in the same coordinate system as their attachment nodes.
  const ax=feet[1].clone().sub(feet[0]),az=feet[3].clone().sub(feet[0]);
  const normal=ax.clone().cross(az).normalize();
  const tray=box(g,steel,centre.clone().addScaledVector(up,-r*.51).toArray() as V,
    [ax.length()+3.5*r,az.length()+3.5*r,r*1.02],.25*r);
  tray.quaternion.setFromRotationMatrix(new T.Matrix4().makeBasis(ax.normalize(),az.normalize(),normal));
  for(let i=0;i<4;i++){
    const at=feet[i];
    const offset=(s:number):V=>at.clone().addScaledVector(up,s*r).toArray() as V;
    group(g,"installation foot "+i,at.toArray() as V);
    if(m.sockets){
      const wall=vec(m.sockets[i]).applyMatrix4(inv);
      const length=wall.distanceTo(at);
      group(g,"sump socket "+i,wall.toArray() as V);
      if(length>1.e-5){
        rod(g,steel,at.toArray() as V,wall.toArray() as V,1.02*r,1.24*r,8);
        const cap=wall.clone().lerp(at,Math.min(.7,2.1*r/length));
        rod(g,alloy,wall.toArray() as V,cap.toArray() as V,2.25*r,1.93*r,8);
        if(length>8*r){
          const y=wall.clone().lerp(at,.52);
          const other=feet[i%2===0?i+1:i-1].clone().lerp(at,.18);
          rod(g,steel,y.toArray() as V,other.toArray() as V,.62*r,.62*r,6);
        }
      }
    }else{
      // A flat pad only touches the crown of a cylindrical generator;
      // miss the cooling fins and carry its bolts on recessed saddles.
      let joined=false;
      for(const fraction of [.17,.39,.66,.87,1.]){
        const from=at.clone().lerp(centre,fraction);
        const world=from.clone().applyMatrix4(unit.matrixWorld);
        const ray=new T.Raycaster(world.clone().addScaledVector(axis,.06),axis.clone().negate());
        const hit=ray.intersectObjects(hardware,false)[0];
        if(!hit)continue;
        const into=hit.point.clone().applyMatrix4(inv);
        group(g,"case seat "+i,into.toArray() as V);
        if(into.distanceTo(from)>r*.4)
          rod(g,steel,from.toArray() as V,into.toArray() as V,2.32*r,1.96*r,8);
        joined=true;
        break;
      }
      if(!joined){
        // On a fork or annular backplate the normal may pass through
        // the opening. Carry the bracket to the nearest real triangle.
        const triangle=new T.Triangle(),q=new T.Vector3(),best=new T.Vector3();
        let distance=Infinity;
        for(const obj of hardware){
          const geometry=obj.geometry,index=geometry.index,points=geometry.getAttribute("position");
          const matrix=inv.clone().multiply(obj.matrixWorld);
          const point=(v:T.Vector3,j:number)=>v.fromBufferAttribute(points,index?index.getX(j):j).applyMatrix4(matrix);
          for(let j=0;j<(index?.count??points.count);j+=3){
            point(triangle.a,j);point(triangle.b,j+1);point(triangle.c,j+2);
            triangle.closestPointToPoint(at,q);
            const d=at.distanceTo(q);
            if(d<distance){distance=d;best.copy(q);}
          }
        }
        if(!Number.isFinite(distance))throw Error(unit.name+": unsupported mounting foot");
        group(g,"case seat "+i,best.toArray() as V);
        if(distance>r*.4)rod(g,steel,at.toArray() as V,best.toArray() as V,1.72*r,1.9*r,8);
      }
    }
    rod(g,alloy,offset(-1.3),offset(.95),1.83*r,1.83*r,10);
    rod(g,brass,offset(.95),offset(2.1),1.32*r,1.32*r,6);
    if(i%2===0)rod(g,steel,at.toArray() as V,feet[i+1].toArray() as V,1.36*r,1.36*r,6);
  }
  if(m.union){
    const top=vec(m.union).applyMatrix4(inv);
    const base=top.clone();
    const leg=Math.max(0.,m.probe_m??0.);
    base.y=leg>0.?leg:0.;
    group(g,"outlet union",top.toArray() as V);
    if(top.y>base.y+.0001){
      const collar=top.clone().lerp(base,Math.min(.65,2.2*r/(top.y-base.y)));
      rod(g,alloy,base.toArray() as V,top.toArray() as V,1.62*r,1.62*r,12);
      rod(g,brass,collar.toArray() as V,top.toArray() as V,2.65*r,2.78*r,8);
    }
  }
  batch(g,false);
}

// Ribs and ring frames are built around an installed case: the web stops short
// of it and the case is carried on its own rails. Spars and longerons run on,
// so a case that meets one of those has to move instead.
export function openRuns(key:string,path:V[],r:number):V[][]{
  const cases=(installed as unknown as Record<string,Item[]>)[key]
    .filter(([tag])=>!tag.startsWith("tank")&&!tag.startsWith("transfer"));
  return runsBeside(path,r+.008,cases.map(([,,at,half])=>[at,half]));
}

export function installHardware(key:string,parts:T.Group[]){
  const layout=fasteners[key];
  if(!layout)return;
  for(const [tag,carrier,at,half] of (installed as unknown as Record<string,Item[]>)[key]){
    const m=layout[tag];
    if(!m || !parts[carrier])throw Error(key+" missing installation "+tag);
    let unit=parts[carrier].getObjectByName(tag) as T.Group|undefined;
    if(unit && /^(battery|power|generator|hydraulic|transfer)/.test(tag)){
      // These slots used to be represented by a generic radio case.
      unit.removeFromParent();
      unit=undefined;
    }
    if(!unit){
      let parent=parts[carrier];
      if(key==="J-7G" && tag==="radar")parent=parent.getObjectByName("intake cone") as T.Group;
      if(key==="Lightning-F6" && tag==="radar")parent=parent.getObjectByName("central fairing") as T.Group;
      if(key==="B-52H" && tag.startsWith("generator"))parent=parent.getObjectByName("TF33 nacelle") as T.Group;
      parent.updateWorldMatrix(true,false);
      unit=group(parent,tag,parent.worldToLocal(vec(at)).toArray() as V);
      unit.userData.internals=true;
      if(tag.endsWith("radar"))scanner(unit,half,tag==="weather_radar");
      else if(tag.startsWith("transfer"))transferUnit(unit,half[0],m.probe_m!);
      else if(tag.startsWith("generator"))alternator(unit,half);
      else if(tag.startsWith("hydraulic")){
        const builder=key==="B737-800"?wellReservoir:accumulator;
        builder(unit,half,Number(tag.at(-1)));
      }
      else if(tag==="power" || tag.startsWith("battery"))electronics(unit,half,tag!=="power");
      else throw Error(key+" has no assembly for "+tag);
      batch(unit,false);
    }
    fittings(unit,m);
  }
}
