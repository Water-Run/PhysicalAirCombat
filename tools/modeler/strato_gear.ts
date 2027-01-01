// SPDX-License-Identifier: GPL-3.0-or-later
// Four paired main gears plus the two folding wing outriggers.
// Physical leg order is shared with the native contact solver.
import * as T from "three";
import {box,disc,group,lerp,line,mesh,quad,ring,rod,sectionPoint,station, type Station,type Rib,type V} from "./geometry";
import {glaze} from "./glazing";
import {openWell,wingBottomY} from "./bays";
import {tyreRow} from "./liner_parts";
import {gearPose,type GearSet} from "./fleet/gear";
import type {Animate} from "./mechanics";
import {StratofortressFinish,bodyUV} from "./strato_finish";
import data from "../../data/gear/B-52H.json";

type Paint=StratofortressFinish;
const fit=data as unknown as GearSet;
const legPart=(n:number)=>n<3?n+13:n+32;
function join(parent:T.Group,label:string,leg:number,point:V=[0,0,0]){
  const g=group(parent,label,point);
  g.userData.leg=leg;
  g.userData.side=Math.sign(data.legs[leg].pivot[0]);
  return g;
}

// Keep each wheel on its actual axle. The fore and aft trucks have the
// same journal but fold in opposite fore-aft directions. The swing motion
// is independent of tyre roll, steering and compression.
function support(part:T.Group,p:Paint,n:number,actions:Animate[]){
  const leg=data.legs[n],outboard=n>=4;
  const sign=Math.sign(leg.axle[0]);
  const pivot=leg.pivot as V;
  const dx=leg.axle[0]-pivot[0],dz=leg.axle[2]-pivot[2],len=pivot[1]-leg.axle[1];
  const swing=join(part,"gear swing",n,pivot);
  const oleo=join(swing,"oleo",n,[dx,-len,dz]);
  const wheel=join(oleo,"wheel",n);
  oleo.userData.extension=len;
  tyreRow(wheel,p,leg.wheel);
  const fat=outboard?.047:.112;
  const land:V=[dx,-len*.406,dz];
  rod(swing,p.gear,[0,0,0],land,fat*1.16,fat*1.11,18);
  rod(swing,p.gear,land,[dx,-len*.536,dz],fat*1.12,fat,20);
  for(const u of [.4,.51]){
    const y=-len*u;
    rod(swing,p.rim,[dx,y,dz],[dx,y-.038,dz],fat*1.18,fat*1.18,16);
  }
  const ankle=outboard?.437:.249;
  rod(oleo,p.piston,[0,ankle,0],[0,len*.612,0],fat*.62,fat*.65,16);
  rod(oleo,p.wall,[0,ankle-.029,0],[0,ankle+.036,0],fat*.91,fat*.94,16);
  if(outboard){
    // A fork passes around the tyre. It folds with the swivel and
    // only its transverse journal intersects the hub.
    for(const dir of [-1,1]){
      const a:V=[dir*.131,0,0];
      rod(oleo,p.gear,a,[dir*.131,.32,0],.024,.022,12);
      rod(oleo,p.gear,[dir*.131,.32,0],[0,ankle,0],.022,.032,12);
      ring(oleo,p.bare,a,.042,.008,18).rotation.y=Math.PI/2;
    }
    rod(oleo,p.trim,[-.164,0,0],[.164,0,0],.034,.034,16);
    rod(swing,p.bare,[-.123,0,0],[.123,0,0],.059,.059,16);
  }else{
    rod(oleo,p.gear,[0,.006,0],[0,ankle,0],.109,.088,18);
    rod(oleo,p.wall,[-.426,0,0],[.426,0,0],.113,.113,18);
    for(const side of [-1,1]){
      const x=side*.125;
      rod(oleo,p.wall,[x,0,0],[0,.198,0],.061,.062,16);
      // A sleeve integral to the upper strut and two forked drag stays.
      const at:V=[side*.22,-.01,0];
      rod(swing,p.gear,at,[dx*.75,-len*.299,dz],.049,.051,16);
      ring(swing,p.rim,at,.088,.017,18).rotation.y=Math.PI/2;
      line(swing,p.dark,[[side*.199,0,-.031],[dx*.578+side*.107,-len*.187,-.083],
        [dx+side*.086,-len*.413,-.086],[dx+side*.067,-len*.52,-.096]],.012,7,3);
    }
    rod(swing,p.steel,[-.263,0,0],[.263,0,0],fat*.733,fat*.733,20);
    for(const i of [-1,1]){
      const reach:V=[i*.102,0,.021];
      rod(oleo,p.gear,[0,.136,.027],reach,.029,.032,12);
      rod(oleo,p.gear,[i*.21,0,0],[i*.21,.071,0],.041,.036,12);
    }
    if(n===0||n===3){
      const lamp=join(swing,"runway lens",n,[dx-sign*.082,-len*.392,-.131]);
      disc(lamp,p.lamp,[0,0,-.013],.054,26).rotation.y=Math.PI;
      ring(lamp,p.bare,[0,0,-.012],.056,.005,22);
    }
  }
  actions.push(s=>{
    const k=gearPose(fit,n,s.gear);
    swing.rotation.order="XYZ";
    swing.rotation.set(k.pitch,0,k.roll);
    oleo.position.y=-len+k.shorten+(s.compression[n]??0);
    oleo.rotation.y=k.swivel;
  });
}

// Each skin cut is used directly for its moving door so that the
// superelliptic shoulder of the hull remains continuous when shut.
function mainBay(body:T.Group,skin:T.Mesh,hull:Station[],part:T.Group,p:Paint,n:number,actions:Animate[]){
  const leg=data.legs[n],side=Math.sign(leg.pivot[0]);
  const forward=n===0||n===3;
  const jamb=group(body,"main wheel well");
  const leaves=[leg.door,leg.leaves![0]];
  for(const [j,row] of leaves.entries()){
    const z=row.hinge[2];
    const centre=station(hull,z);
    // Leave a narrow fixed keel web between the inboard door pins.
    // At full extension the two leaves turn slightly past vertical.
    const step=Math.PI/48;
    const a0=Math.PI-step*.064/sectionPoint(centre,Math.PI-step)[0],edge=1.679,split=Math.PI-.26;
    for(const outer of [false,true]){
      const a=(outer?edge:split)*side;
      const b=(outer?split:a0)*side;
      // The cut edge is a straight interpolation across the loft's
      // last triangle. The analytic superellipse has a steep derivative
      // at the keel and put the pin outboard of that actual edge.
      const angle_=outer?edge:a0;
      const first=Math.floor(angle_/step)*step;
      const left=sectionPoint(centre,side*first),right=sectionPoint(centre,side*(first+step));
      const hinge=left.map((v,i)=>lerp(v,right[i],(angle_-first)/step)) as V;
      const gate=join(part,j?"forward leaf":"hinged door",n,hinge);
      const sense=outer?1:-1;
      gate.userData.side=side*sense;
      gate.userData.motion={curved:true,door_sign:-sense};
      const sheet=group(gate,"curved undercarriage door",[-hinge[0],-hinge[1],-hinge[2]]);
      const f=z-row.length/2,r=z+row.length/2;
      glaze(skin,sheet,bodyUV,[{outline:[[f,a],[r,a],[r,b],[f,b]],rim:0.}],p.body,p.wall);
      // Set the closed aluminium panels slightly proud of the cut.
      // Both halves meet in Z. The outboard leaf and inboard leaf have
      // distinct lip depths, so a closed door does not bury a seal tube
      // through its neighbour.
      for(const child of sheet.children)if(child instanceof T.Mesh && child.material===p.body){
        const pos=child.geometry.attributes.position;
        const normal=child.geometry.attributes.normal;
        for(let k=0;k<pos.count;k++){
          const clearance=outer?.00068:.00039;
          const x=pos.getX(k),tip=outer?0.:.005*Math.max(0,1.-Math.abs(x)/.072);
          const t=(pos.getZ(k)-z)/row.length;
          // Both leaves turn about fore-and-aft pins, so the line between them
          // stays as it is and needs 1 mm a side. The far ends keep 4 mm.
          const trim=t*(leaves[1-j].hinge[2]-z)>0?.002:.008;
          pos.setXYZ(k,x+side*tip+normal.getX(k)*clearance,pos.getY(k)+normal.getY(k)*clearance,
            pos.getZ(k)-t*trim);
        }
      }
      for(const u of [-.33,0,.33]){
        const zz=z+row.length*u;
        const rail:V[]=[];
        for(let k=0;k<=9;k++){
          const q=sectionPoint(station(hull,zz),lerp(a,b,.12+.74*k/9));
          rail.push([q[0]*.986,q[1]+.019,q[2]]);
        }
        line(sheet,p.trim,rail,.012,6,1);
      }
      actions.push(s=>{
        const q=gearPose(fit,n,s.gear);
        gate.rotation.z=j?side*sense*q.leaves:-sense*q.door;
      });
    }
  }
  // The leaves stop 4 mm short of each transverse edge. A rubber strip
  // closes that line from the inside, or the bay shows all the way across
  // the belly. They sit at the two ends only: the wheel passes through
  // the line between the leaves.
  const seal=group(body,"door seal"),ends:number[]=[];
  for(const row of leaves)for(const e of [-.5,.5]){
    const at=row.hinge[2]+e*row.length;
    if(!ends.some(v=>Math.abs(v-at)<.05))ends.push(at);
  }
  for(const at of [Math.min(...ends),Math.max(...ends)]){
    const strip=(k:number,v:number):V=>{
      const row=station(hull,at),q=sectionPoint(row,side*lerp(1.66,Math.PI-.03,k/40));
      const dy=q[1]-.5*(row[2]+row[3]),f=1-.03/Math.hypot(q[0],dy);
      return [q[0]*f,q[1]+dy*(f-1),at+v];
    };
    for(let k=0;k<40;k++){
      const four:[V,V,V,V]=[strip(k,-.016),strip(k+1,-.016),strip(k+1,.016),strip(k,.016)];
      if(side<0)four.reverse();
      quad(seal,p.dark,four);
    }
  }
  // The pin line beside the keel web. The leaf drops away from this strip.
  const keelStrip=(x:number,zz:number):V=>{
    const row=station(hull,zz);
    let lo=Math.PI*.75,hi=Math.PI;
    for(let i=0;i<30;i++){const m=.5*(lo+hi);if(sectionPoint(row,m)[0]>x)lo=m;else hi=m;}
    return [side*x,sectionPoint(row,hi)[1]+.02,zz];
  };
  const from=Math.min(...ends),to=Math.max(...ends);
  for(let k=0;k<40;k++){
    const a=lerp(from,to,k/40),b=lerp(from,to,(k+1)/40);
    const four:[V,V,V,V]=[keelStrip(.036,a),keelStrip(.092,a),keelStrip(.092,b),keelStrip(.036,b)];
    if(side<0)four.reverse();
    quad(seal,p.dark,four);
  }
  const z0=Math.min(...leaves.map(l=>l.hinge[2]-.5*l.length));
  const z1=Math.max(...leaves.map(l=>l.hinge[2]+.5*l.length));
  const z=.5*(z0+z1);
  box(jamb,p.cavity,[side*.779,.436,z],[1.456,.033,z1-z0],.009);
  box(jamb,p.wall,[side*.022,-.476,z],[.034,1.781,z1-z0],.007);
  for(const end of [z0-.021,z1+.021]){
    box(jamb,p.trim,[side*.716,-.423,end],[1.257,1.603,.035],.009);
    for(let k=0;k<5;k++)box(jamb,p.rim,[side*(.154+.249*k),-.41,end],[.027,1.55,.048],.007);
  }
  for(let k=0;k<9;k++){
    const zz=z0+.3+k*(z1-z0-.6)/8;
    box(jamb,p.wall,[side*.768,.395,zz],[1.323,.058,.044],.008);
  }
  for(let k=0;k<3;k++){
    const x=side*(.34+k*.178);
    rod(jamb,k===0?p.brass:p.gear,[x,.331,z0+.041],[x,.331,z1-.041],.014,.014,10);
  }
  box(jamb,p.dark,[side*.776,.36,leg.pivot[2]+(forward?-.015:.015)],[.53,.041,.296],.02);
}

function tipBay(tip:T.Group,panel:T.Mesh,plan:Rib[],part:T.Group,p:Paint,n:number,actions:Animate[]){
  const leg=data.legs[n],side=Math.sign(leg.pivot[0]),x=leg.pivot[0];
  part.userData.followsWing=true;
  part.userData.motion={wing_pin:leg.pivot};
  const z=leg.door.hinge[2],lo=z-leg.door.length/2,hi=z+leg.door.length/2;
  const low=x-.395,high=x+.395;
  const xyz:number[]=[],normal:number[]=[],uv:number[]=[];
  openWell(panel,[[low,-1.,lo],[high,.434,hi]],true,undefined,tri=>{
    for(const v of tri){
      xyz.push(v[0],v[1],v[2]);normal.push(v[3],v[4],v[5]);uv.push(v[6],v[7]);
    }
  });
  const support=group(tip,"wheel door stops");
  support.userData.followsWing=true;
  support.userData.motion={wing_pin:leg.pivot};
  const below=(wx:number,wz:number)=>wingBottomY(plan,Math.abs(wx),wz)??.254;
  const lip=x+side*.395;
  const lowStop=Math.min(...Array.from({length:20},(_,k)=>below(lip,lerp(lo,hi,k/19))));
  const hinge:V=[lip,lowStop-.037,z];
  const gate=join(part,"hinged door",n,hinge);
  // The curved tip panel withdraws from the lower skin on a short
  // offset link. The guide clears the inboard lip before rotation.
  gate.userData.motion={unseat_m:.064,closed_y:hinge[1],open_rad:Math.abs(leg.door.angle_deg)*Math.PI/180};
  const cover=new T.BufferGeometry();
  cover.setAttribute("position",new T.Float32BufferAttribute(xyz,3));
  cover.setAttribute("normal",new T.Float32BufferAttribute(normal,3));
  cover.setAttribute("uv",new T.Float32BufferAttribute(uv,2));
  cover.normalizeNormals();
  cover.translate(-hinge[0],-hinge[1]-.00043,-hinge[2]);
  mesh(gate,cover,p.wing[n-4]);
  for(let i=0;i<6;i++){
    const zz=lo+.215+i*(hi-lo-.43)/5;
    const cross:V[]=[];
    for(let k=0;k<=7;k++){
      const t=lerp(low+.063,high-.063,k/7);
      cross.push([t-hinge[0],below(t,zz)+.014-hinge[1],zz-hinge[2]]);
    }
    line(gate,p.rim,cross,.006,6,1);
  }
  for(const sx of [low-.058,high+.058]){
    box(support,p.wall,[sx,.428,z],[.023,.113,hi-lo-.043],.004);
    for(let k=0;k<6;k++)box(support,p.rim,[sx,.445,lo+.164+k*.61],[.031,.067,.032],.004);
  }
  actions.push(s=>{
    const movement=gate.userData.motion;
    const fraction=Math.abs(gearPose(fit,n,s.gear).door)/movement.open_rad;
    gate.position.y=hinge[1]-movement.unseat_m*Math.min(1,fraction/.14);
    gate.rotation.z=side*movement.open_rad*Math.max(0,(fraction-.14)/.86);
  });
}

export function stratofortressUndercarriage(parts:T.Group[],skin:T.Mesh,hull:Station[],outer:T.Mesh[],plan:Rib[],p:Paint,actions:Animate[]){
  for(let n=0;n<data.legs.length;n++){
    const part=parts[legPart(n)];
    if(n<4)mainBay(parts[0],skin,hull,part,p,n,actions);
    else tipBay(parts[n===4?5:6],outer[n-4],plan,part,p,n,actions);
    support(part,p,n,actions);
  }
}
