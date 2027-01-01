// SPDX-License-Identifier: GPL-3.0-or-later
// Independent double wheels. Damping and steering come from the seven
// support records. None of the six main axles is a rigid bogie beam.
import * as T from "three";
import data from "../../data/gear/An-22.json";
import shape from "../../data/shells/An-22.json";
import {box,bulb,disc,group,hoop,line,loft,ring,rod,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {stationBottomY} from "./bays";
import {cutDoor,doorBrace,jamb} from "./airframe_gear";
import {gearPose,type GearSet} from "./fleet/gear";
import {tyreRow} from "./liner_parts";
import type {Animate} from "./mechanics";
import {AnteiFinish,podUV} from "./antei_finish";

const set=data as unknown as GearSet;
const component=(k:number)=>k<3?13+k:32+k;
type Path=[number,number][];
function link(owner:T.Group,name:string,k:number,where:V=[0,0,0]){
  const obj=group(owner,name,where);
  obj.userData.leg=k;obj.userData.side=Math.sign(data.legs[k].axle[0])||1;
  return obj;
}

// Remove the shared zero-thickness edge between panels. Each moving
// leaf retains the original skin curvature and its own compressed seal.
function clearance(gate:T.Group,x:number,z0:number,z1:number,nose:boolean){
  for(const obj of gate.children){
    if(!(obj instanceof T.Mesh))continue;
    const v=obj.geometry.attributes.position;
    for(let k=0;k<v.count;k++){
      const p=v.getX(k)+gate.position.x,q=v.getZ(k)+gate.position.z;
      if(nose && Math.abs(p)<.001)v.setX(k,v.getX(k)+Math.sign(x)*.0012);
      if(nose && Math.abs(p-x)<.0001)v.setX(k,v.getX(k)-Math.sign(x)*.0019);
      if(!nose && Math.abs(p-x)>1.086)v.setX(k,v.getX(k)-Math.sign(p-x)*.0021);
      if(Math.abs(q-z0)<.0001)v.setZ(k,v.getZ(k)+.0016);
      if(Math.abs(q-z1)<.0001)v.setZ(k,v.getZ(k)-.0016);
    }
  }
}

function support(part:T.Group,p:AnteiFinish,k:number,actions:Animate[]){
  const leg=data.legs[k],nose=k===0;
  const [x,y,z]=leg.pivot,dz=leg.axle[2]-z,h=y-leg.axle[1],w=leg.wheel;
  const swing=link(part,"gear swing",k,[x,y,z]);
  const fork=link(swing,"oleo",k,[0,-h,dz]);fork.userData.extension=h;
  const wheel=link(fork,"wheel",k);
  tyreRow(wheel,p,w);
  const shell=nose?1.531:1.248;
  // Hanging with no load, the piston still stands 16 cm inside the cylinder.
  const piston=h-shell+.16;
  const tube=nose?.112:.144;
  rod(swing,p.steel,[-.296,0,0],[.296,0,0],tube,tube,22);
  rod(swing,p.gear,[0,-.015,dz],[0,-shell,dz],tube,tube*.988,26);
  rod(swing,p.wall,[0,-.009,0],[0,-.233,dz],tube*.79,tube,18);
  for(const y of [-.211,-shell*.469,-shell+.168,-shell+.027]){
    rod(swing,p.bare,[0,y+.028,dz],[0,y-.028,dz],tube+.013,tube+.015,22);
  }
  rod(fork,p.piston,[0,.124,0],[0,piston,0],tube*.711,tube*.711,22);
  rod(fork,p.gear,[0,.041,0],[0,.322,0],tube*1.084,tube*.884,20);
  rod(fork,p.trim,[-w.spacing*.322,0,0],[w.spacing*.322,0,0],.111,.111,22);
  for(const d of [-1,1]){
    const mount:V=[d*.205,0,0];
    rod(swing,p.gear,mount,[d*.073,-.486,dz],.051,.064,14);
    ring(swing,p.rim,mount,.143,.018,20).rotation.y=Math.PI*.5;
    // Ball joints, hydraulic service tubes and brake manifolds.
    const a=d*(nose?.142:.178);
    line(swing,p.dark,[[a,0,-.031],[d*.136,-.223,-.012],[a,-.463,dz-.024],
      [a,-shell*.811,dz-.013],[d*tube,-shell+.087,dz]],.011,7,2);
    rod(swing,p.brass,[a,-shell*.645,dz],[a,-shell*.624,dz],.024,.024,9);
    rod(fork,p.gear,[d*.139,0,0],[0,.267,0],.058,.065,15);
    rod(fork,p.wall,[d*.127,.183,0],[d*.147,.041,.122],.036,.043,13);
    line(fork,p.dark,[[d*.107,.302,.063],[a,.197,.103],[a,.07,.123],[a,.014,.071]],.012,7,3);
    // Shallow light-coloured fairing on the outside of each hub.
    const lateral=d*w.spacing*.5;
    const face=lateral+d*w.width*.55;
    rod(wheel,p.bare,[face-.005*d,0,0],[face+.006*d,0,0],w.radius*.461,w.radius*.421,34);
    rod(wheel,p.silver,[face+.006*d,0,0],[face+.012*d,0,0],w.radius*.421,w.radius*.396,34);
    for(let j=0;j<8;j++){
      const t=tau*j/8;
      bulb(wheel,p.rim,[face+d*.014,w.radius*.369*Math.sin(t),w.radius*.369*Math.cos(t)],[.005,.009,.009],6);
    }
  }
  if(nose){
    const glass=link(swing,"runway lens",k,[0,-1.099,dz-.178]);
    rod(swing,p.rim,[0,-1.099,dz-.176],[0,-1.099,dz-.04],.114,.088,22);
    disc(glass,p.lamp,[0,0,-.016],.098,28).rotation.y=Math.PI;
    ring(glass,p.bare,[0,0,-.015],.103,.013,26);
  }
  actions.push(s=>{
    const q=gearPose(set,k,s.gear);
    swing.rotation.x=q.pitch;
    fork.position.y=-h+q.shorten+(s.compression[k]??0);
    fork.rotation.y=nose?-(s.noseSteer??0):0;
    wheel.rotation.x=-(s.wheel[k]??0);
  });
}

function doors(parts:T.Group[],owner:T.Group,skin:T.Mesh[],rows:Station[],p:AnteiFinish,
               index:number[],actions:Animate[],nose:boolean){
  const floor=(x:number,z:number)=>stationBottomY(rows,x,z)??-3.178;
  const top=nose?-.226:-.578;
  const start=data.legs[index[0]],end=data.legs[index.at(-1)!];
  const span=start.door.width,cx=start.axle[0];
  const z0=start.door.hinge[2]-.5*start.door.length;
  const z1=end.door.hinge[2]+.5*end.door.length;
  for(const k of index){
    const body=parts[component(k)],source=data.legs[k];
    const z=source.door.hinge[2],length=source.door.length;
    const lo=z-length/2,hi=z+length/2;
    if(!nose){
      // Lift the leaves off the seal and nest them on separate fore/aft
      // guides inside the fairing. The passage serves three axles.
      const slides=source.door.slides_m!;
      for(const [j,stroke] of slides.entries()){
        const a=lo+j*length/slides.length,b=a+length/slides.length;
        const path:Path=[[cx-span,a],[cx+span,a],[cx+span,b],[cx-span,b]];
        const pivot:V=[cx,floor(cx,z),(a+b)*.5];
        const gate=cutDoor(set,k,body,skin,p.pod,p,path,pivot,[0,0,1],1,0,[]);
        const angle=Math.abs(source.door.angle_deg)*Math.PI/180,drop=slides.length===2?-.254:-.121;
        gate.name="sliding door";
        gate.userData.motion=[angle,drop,stroke];gate.userData.guide=index;
        gate.userData.side=Math.sign(cx);
        clearance(gate,cx,a,b,false);
        for(const t of [.14,.41,.59,.86]){
          const zz=a+(b-a)*t;
          doorBrace(gate,p,floor,[cx-span+.107,zz],[cx+span-.107,zz],.009);
        }
        for(const d of [-1,1]){
          const x=cx+d*span*.735;
          doorBrace(gate,p,floor,[x,a+.066],[x,b-.066],.01);
        }
      }
    }else for(const d of [-1,1]){
      const x=cx+d*span;
      const leaves=source.leaves!;
      const cut1=leaves[0].hinge[2]-leaves[0].length*.5;
      for(const [a,b] of [[lo,cut1],[cut1,hi]]){
        const half=(a+b)*.5;
        const path:Path=[[cx,a],[x,a],[x,b],[cx,b]];
        const pivot:V=[x,floor(x,half),half];
        const axis:V=[0,(floor(x,b)-floor(x,a))/(b-a),1];
        const center=a===lo;
        // Both leaves hang from the outboard wall. The inner pair
        // follows the short stroke and closes again behind the wheels.
        // Its channel is positive, opposite the main door channel.
        const drop=.071;
        const gate=cutDoor(set,k,body,skin,p.body,p,path,pivot,axis,
          center?Math.sign(source.door.angle_deg)*d:d,drop,actions,!center);
        gate.userData.side=center?d:-d;
        clearance(gate,x,a,b,true);
        if(!center)gate.name="inner leaf";
        // The barrel rides down the two cheeks of its guide before the
        // leaf turns. Keep their centres on the inclined shaft at every
        // station. The guide stays in the fuselage if the gate detaches.
        for(const t of [.155,.5,.845]){
          const along=(t-.5)*(b-a);
          const point=(offset:number):V=>[0,(along+offset)*axis[1],along+offset];
          rod(gate,p.rim,point(-.074),point(.074),.016,.016,16);
          rod(gate,p.gear,point(-.046),point(.046),.021,.021,16);
          for(const tip of [-.067,.067]){
            const [,dy,dz]=point(tip);
            const y=pivot[1]+dy,z=half+dz;
            rod(owner,p.steel,[x,y+.005,z],[x,y-drop,z],.009,.009,10);
            box(owner,p.bare,[x+d*.016,y-drop*.35,z],[.018,drop+.036,.028],.004);
          }
        }
        for(const t of [.219,.5,.781]){
          const h=a+(b-a)*t;
          doorBrace(gate,p,floor,[cx+d*.103,h],[cx+d*(span-.102),h],.009);
        }
        for(const t of [.118,.73]){
          const q=cx+d*span*t;
          doorBrace(gate,p,floor,[q,a+.066],[q,b-.066],.01);
        }
      }
    }
    support(body,p,k,actions);
  }
  const outline:Path=[[cx-span,z0],[cx+span,z0],[cx+span,z1],[cx-span,z1]];
  const ledge=(x:number,z:number)=>floor(x,z)+(nose?0.:.317);
  const frame=jamb(owner,p,outline,ledge,()=>top,.017);
  const z=.5*(z0+z1);
  box(frame,p.wall,[cx,top+.016,z],[span*2,.034,z1-z0]);
  if(!nose)for(const d of [-1,1]){
    // Long side rails outside the moving leaf edges and end pockets.
    const q=cx+d*(span+.022),bottom=ledge(q,z)-.278;
    box(frame,p.wall,[q,bottom+.136,z],[.031,.298,z1-z0]);
    for(const t of [.088,.224]){
      rod(frame,p.steel,[q,bottom+t,z0-2.26],[q,bottom+t,z1+2.26],.012,.012,9);
    }
  }
  for(const k of index){
    const [x,y,z]=data.legs[k].pivot;
    for(const d of [-1,1]){
      const anchor:V=[x+d*.408,y,z];
      rod(frame,p.gear,anchor,[x+d*.408,top-.046,z],.082,.091,14);
      rod(frame,p.alloy,anchor,[x+d*(span-.016),top-.29,z],.066,.055,12);
      ring(frame,p.steel,anchor,.149,.027,20).rotation.y=Math.PI*.5;
      rod(frame,p.steel,[x+d*.298,y,z],anchor,.136,.148,18);
    }
  }
  for(const d of [-1,1])for(const b of [.047,.109]){
    const x=cx+d*(span-.071);
    rod(frame,p.zinc,[x,top-b,z0+.081],[x,top-b,z1-.068],.017,.017,9);
  }
}

export function undercarriage(parts:T.Group[],front:T.Mesh[],hull:Station[],p:AnteiFinish,actions:Animate[]){
  for(const k of [3,4,5,6]){
    parts[component(k)]=group(parts[0].parent!,["left middle truck","right middle truck",
      "left aft truck","right aft truck"][k-3]);
  }
  doors(parts,parts[1],front,hull,p,[0],actions,true);
  for(const [i,s] of [-1,1].entries()){
    const bay=group(parts[0],"landing gear fairing");
    const x=data.legs[i+1].axle[0];
    const rows=smoothLoft(shape.sponson.map(r=>[r[0],r[1],r[2],r[3],x+s*(r[4]??0),r[5]??1]),4);
    const skin=loft(bay,p.pod,rows,116,[-Math.PI,Math.PI],[0,0,0],podUV);
    const lip=rows[0];
    const inlet=group(bay,"APU intake",[lip[4]!, .5*(lip[2]+lip[3]),lip[0]]);
    loft(inlet,p.bare,[[.002,.269,-.269,.269],[-.019,.281,-.281,.281],[0,.309,-.306,.306]],42,
      [-Math.PI,Math.PI],[0,0,0],[-.02,.002]);
    ring(inlet,p.bare,[0,0,0],.283,.026,34);
    // Interior-facing normals on the bore, matching the coaxial inlet.
    loft(inlet,p.trim,[[.378,.238,-.238,.238],[0,.269,-.269,.269]],32);
    disc(inlet,p.cavity,[0,0,.377],.253,32).rotation.y=Math.PI;
    for(const u of [-2,-1,0,1,2]){
      rod(inlet,p.steel,[-.211,u*.072,.18],[.211,u*.072,.18],.008,.008,7);
    }
    const light=group(bay,"fixed landing light",[lip[4]!,-2.684,-8.535]);
    rod(bay,p.steel,[lip[4]!,-2.684,-8.521],[lip[4]!,-2.625,-8.146],.088,.145,20);
    disc(light,p.lamp,[0,0,-.023],.074,22).rotation.y=Math.PI;
    ring(light,p.rim,[0,0,-.019],.081,.009,22);
    doors(parts,parts[0],[skin],rows,p,[1+i,3+i,5+i],actions,false);
    const tail=rows.at(-1)!;
    const cap=disc(bay,p.well,[tail[4]!, .5*(tail[2]+tail[3]),tail[0]],tail[1],22);
    cap.scale.y=(tail[3]-tail[2])/(2*tail[1]);
    for(const r of [rows[5],rows[8],rows.at(-6)!])hoop(bay,p.well,r,.007);
    const apu=group(bay,"auxiliary power unit",[-s*.417,0,0]);apu.userData.internals=true;
    rod(apu,p.steel,[x,-1.849,-7.993],[x,-1.849,-5.816],.36,.441,22);
    rod(apu,p.heat,[x,-1.849,-5.816],[x,-1.849,-4.151],.421,.247,22);
    for(const z of [-7.47,-6.78,-6.36,-5.88])ring(apu,p.brass,[x,-1.849,z],.429,.019,20);
  }
}
