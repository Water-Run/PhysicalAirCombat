// SPDX-License-Identifier: GPL-3.0-or-later
// AV-90 propellers. The two hubs share a gearbox, not a six- or
// eight-bladed fan texture. The native renderer supplies phase and pitch.
import * as T from "three";
import fit from "../../data/av90.json";
import shape from "../../data/shells/An-22.json";
import fleet from "../../data/fleet.json";
import {box,deg,disc,group,hoop,line,loft,mesh,ring,rod,
  sectionPoint,station,surface,tau,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import {AnteiFinish,fanUV} from "./antei_finish";

const spec=fleet["An-22"];
const circle=(a:number,r:number,z:number):V=>[r*Math.cos(a),r*Math.sin(a),z];
const part=(i:number)=>i<2?i+7:i+14;

// Sections perpendicular to the actual pitch axis. The trailing edge is
// narrow, the root is almost round and the tip has physical thickness.
function blade(g:T.Group,p:AnteiFinish,direction:number){
  const camber=[0,.018,.062,.14,.266,.423,.606,.762,.89,.969,1];
  const point=(row:number[],u:number,face:number):V=>{
    const [r,c,t,twist,sweep]=row;
    const a=direction*twist*deg;
    const y=direction*((u-.5)*c+sweep);
    const profile=5*(.2969*Math.sqrt(u)-.126*u-.3516*u*u+.2843*u**3-.1015*u**4);
    const z=c*(face*t*(profile+.008)-.073*u*(1-u));
    return [r*.5*fit.diameter_m,y*Math.cos(a)-z*Math.sin(a),z*Math.cos(a)+y*Math.sin(a)];
  };
  const rows=fit.stations;
  const pos:number[]=[],uv:number[]=[],tri:number[]=[];
  const tones:number[]=[];
  const emit=(a:V,b:V,c:V,d:V,tone:T.MeshStandardMaterial,reverse:boolean)=>{
    const k=pos.length/3;
    for(const pt of [a,b,c,d]){
      pos.push(...pt);uv.push(0,0);tones.push(...tone.color.toArray());
    }
    if(reverse)tri.push(k,k+2,k+1,k,k+3,k+2);
    else tri.push(k,k+1,k+2,k,k+2,k+3);
  };
  for(let j=1;j<rows.length;j++){
    const a=rows[j-1],b=rows[j];
    for(const face of [-1,1])for(let i=1;i<camber.length;i++){
      const u=camber[i-1],v=camber[i];
      const m=a[0]>.942?p.yellow:i===1?p.rim:j===1?p.trim:p.prop;
      emit(point(a,u,face),point(b,u,face),point(b,v,face),point(a,v,face),m,direction!==face);
    }
    for(const e of [0,1]){
      emit(point(a,e,-1),point(b,e,-1),point(b,e,1),point(a,e,1),a[0]>.942?p.yellow:p.rim,
        direction===(e===0?-1:1));
    }
  }
  for(const row of [rows[0],rows.at(-1)!]){
    const tip=row===rows.at(-1);
    for(let i=1;i<camber.length;i++){
      const a=camber[i-1],b=camber[i];
      emit(point(row,a,-1),point(row,b,-1),point(row,b,1),point(row,a,1),tip?p.yellow:p.trim,
        tip?direction<0:direction>0);
    }
  }
  const geo=surface(pos,uv,tri);
  geo.setAttribute("color",new T.Float32BufferAttribute(tones,3));
  // Average face normals at a common station without bleeding paint
  // across the exposed metal leading edge or the yellow warning band.
  const normal=geo.attributes.normal;
  const sums=new Map<string,T.Vector3>();
  const key=(i:number)=>pos.slice(3*i,3*i+3).map(x=>Math.round(x*1e5)).join("/");
  for(let i=0;i<normal.count;i++){
    const k=key(i),n=sums.get(k)??new T.Vector3();
    sums.set(k,n.add(new T.Vector3().fromBufferAttribute(normal,i)));
  }
  for(let i=0;i<normal.count;i++){
    const n=sums.get(key(i))!.normalize();
    normal.setXYZ(i,n.x,n.y,n.z);
  }
  mesh(g,geo,new T.MeshStandardMaterial({vertexColors:true,roughness:.438,metalness:.287,side:T.DoubleSide}));
}

function propellers(nacelle:T.Group,p:AnteiFinish,i:number){
  for(const row of [0,1]){
    const direction=row?-1:1;
    const hub=group(nacelle,"propeller",[0,0,-direction*.5*fit.axial_gap_m]);
    hub.userData.engine=i;hub.userData.slot=row;
    const profile:Station[]=row?
      [[-.282,.447,-.447,.447],[-.176,.479,-.479,.479],[.018,.507,-.507,.507],
        [.192,.521,-.521,.521],[.308,.526,-.526,.526]]:
      [[-1.075,.029,-.029,.029],[-1.022,.183,-.183,.183],[-.884,.301,-.301,.301],
        [-.69,.392,-.392,.392],[-.434,.447,-.447,.447],[-.148,.471,-.471,.471],
        [.099,.464,-.464,.464],[.346,.444,-.444,.444]];
    loft(hub,p.offwhite,smoothLoft(profile,4),44);
    if(!row){
      disc(hub,p.rim,[0,0,-1.075],.029,20).rotation.y=Math.PI;
      hoop(hub,p.rim,profile[3],.0045);
    }
    // The rear hub stops 2.5 mm ahead of the fixed gearbox ring.
    rod(hub,p.wall,[0,0,profile.at(-1)![0]-.006],[0,0,profile.at(-1)![0]+(row?.0015:.08)],row?.518:.443,row?.52:.443,44);
    for(let k=0;k<fit.row_blades;k++){
      const theta=tau*k/fit.row_blades;
      const cuff=group(hub,"pitch bearing");cuff.rotation.z=theta;
      rod(cuff,p.bare,[.419,0,0],[.544,0,0],.149,.112,20);
      rod(cuff,p.trim,[.535,0,0],[.556,0,0],.113,.106,20);
      for(let k=0;k<8;k++){
        const a=tau*k/8;
        const y=.124*Math.cos(a),z=.124*Math.sin(a);
        rod(cuff,p.steel,[.502,y,z],[.521,y,z],.008,.008,6);
      }
      const vane=group(cuff,"blade pitch");
      vane.userData.engine=i;vane.userData.slot=row;
      vane.userData.motion={blade:row*fit.row_blades+k};
      blade(vane,p,direction);
      vane.rotation.x=direction*8*deg;
    }
    // This indexing offset is retained at rest and on rewind.
    hub.rotation.z=row*Math.PI*.25;
  }
}

function induction(nacelle:T.Group,p:AnteiFinish){
  const lip=group(nacelle,"intake duct");
  const rim:Station[]=[[.701,.648,-.713,.651],[.722,.694,-.745,.697],[.756,.756,-.781,.756]];
  loft(lip,p.bare,rim,56);
  loft(lip,p.rim,[[.792,.619,-.674,.624],[.743,.615,-.681,.625],rim[0]],56);
  loft(lip,p.trim,[[1.198,.653,-.711,.653],[.792,.619,-.674,.624]],56);
  rod(lip,p.steel,[0,0,.657],[0,0,1.139],.528,.564,52);
  disc(lip,p.cavity,[0,-.028,1.122],.692,48).rotation.y=Math.PI;
  for(let k=0;k<24;k++){
    const a=tau*k/24;
    rod(lip,k%3?p.trim:p.rim,circle(a,.539,.906),circle(a,.689,.953),.009,.012,7);
  }
  const scoop=group(nacelle,"oil cooler duct",[0,-.924,1.71]);
  const mouth:Station[]=[[-.264,.226,-.122,.131],[-.136,.331,-.162,.198],
    [.253,.373,-.169,.234],[1.079,.294,-.106,.302],[1.55,.117,.051,.244]];
  loft(scoop,p.offwhite,smoothLoft(mouth,3),28);
  loft(scoop,p.rim,[[.132,.196,-.093,.1],[-.229,.197,-.086,.096],mouth[0]],28);
  const bore=disc(scoop,p.dark,[0,0,.109],.213,28);bore.rotation.y=Math.PI;bore.scale.y=.474;
  for(let k=-2;k<=2;k++)rod(scoop,p.steel,[-.162,k*.029,-.127],[.162,k*.029,-.127],.006,.006,7);
}

function exhaust(nacelle:T.Group,p:AnteiFinish){
  const pipe=group(nacelle,"turbine exhaust");
  const rows=shape.fanTail as Station[];
  const tail=rows.at(-1)!;
  const y=.5*(tail[2]+tail[3]);
  loft(pipe,p.heat,smoothLoft(rows,4),44);
  loft(pipe,p.rim,[tail,[6.431,.57,y-.57,y+.57]],44);
  loft(pipe,p.cavity,[[6.431,.57,y-.57,y+.57],[5.991,.547,y-.55,y+.55],[5.17,.431,y-.427,y+.432]],44);
  disc(pipe,p.dark,[0,y,5.18],.46,40);
  rod(pipe,p.heat,[0,y,5.195],[0,y,5.985],.207,.059,26);
  for(let k=0;k<11;k++){
    const a=tau*k/11;
    const near=circle(a,.159,5.329),far=circle(a+.054,.47,5.434);
    near[1]+=y;far[1]+=y;
    rod(pipe,p.wall,near,far,.012,.009,8);
  }
  for(const r of rows)hoop(pipe,p.trim,r,.011,-Math.PI,Math.PI,40);
}

function machine(nacelle:T.Group,p:AnteiFinish){
  const core=group(nacelle,"power section");
  core.userData.internals=true;
  const nose=group(core,"differential gearbox");
  for(const [a,b,t] of [[.617,.327,.133],[.804,.367,.141],[1.01,.411,.218]]){
    rod(nose,p.bare,[0,0,a],[0,0,a+t],b,b,24);
    ring(nose,p.brass,[0,0,a],b,.013,28);
  }
  const stages=group(core,"compressor stages");
  for(let j=0;j<14;j++){
    const z=1.259+.104*j,r=.583-.015*j;
    rod(stages,j%2?p.wall:p.rim,[0,0,z],[0,0,z+.092],r,r-.014,22);
  }
  const burner=group(core,"annular chamber");
  rod(burner,p.heat,[0,0,2.723],[0,0,3.787],.414,.526,28);
  for(let k=0;k<10;k++){
    const a=tau*k/10;
    line(burner,p.brass,[circle(a,.433,2.736),circle(a,.553,2.986),circle(a,.589,3.47),circle(a,.54,3.775)],.022,7,2);
  }
  for(let j=0;j<5;j++){
    const z=3.793+.244*j;
    rod(core,j%2?p.steel:p.heat,[0,.051*j,z],[0,.051*(j+1),z+.212],.494,.483,22);
  }
  for(const s of [-1,1]){
    line(core,p.zinc,[[s*.49,.125,1.314],[s*.57,.018,2.625],[s*.608,.261,3.32],[s*.498,.485,3.821]],.032,8,2);
    rod(core,p.steel,[s*.48,.197,3.887],[s*.597,.899,4.222],.074,.059,12);
  }
  box(core,p.zinc,[0,-.528,1.928],[.529,.228,.77],.04);
}

export function powerGroup(parts:T.Group[],p:AnteiFinish){
  for(const [i,unit] of spec.engines.entries()){
    if(unit.diameter!==fit.diameter_m || unit.blades!==fit.row_blades*2)throw Error("AV-90 station mismatch");
    const [z,x,y]=unit.point;
    const groupNode=group(parts[part(i)],"NK-12MA",[x,y,z]);
    groupNode.userData.engine=i;groupNode.userData.side=Math.sign(x);
    groupNode.userData.followsWing=true;groupNode.userData.motion={wing_pin:[x,y,z]};
    const barrel=smoothLoft([...shape.fan.slice(4),shape.fanTail[0]] as Station[],6);
    loft(groupNode,p.nacelle,barrel,56,[-Math.PI,Math.PI],[0,0,0],fanUV);
    for(const dz of [1.147,2.614,3.483])hoop(groupNode,p.bare,station(barrel,dz),.005);
    for(const s of [-1,1]){
      const dot=sectionPoint(station(barrel,2.243),s*1.449);
      rod(groupNode,p.dark,dot,[dot[0]+s*.009,dot[1],dot[2]],.071,.073,22);
      ring(groupNode,p.steel,dot,.077,.009,24).rotation.y=Math.PI*.5;
      line(groupNode,p.bare,barrel.slice(3,19).map(r=>sectionPoint(r,s*2.307)),.005,6,1);
    }
    propellers(groupNode,p,i);induction(groupNode,p);exhaust(groupNode,p);machine(groupNode,p);
    const fair=group(groupNode,"wing saddle");
    // The front lip starts inside the nacelle's skin.
    loft(fair,p.bare,smoothLoft([[3.013,.332,.644,.941],[3.946,.818,.428,1.261],
      [4.77,.779,.279,1.375],[5.352,.741,.393,1.212],[6.861,.583,.59,1.181],
      [7.453,.193,.768,1.047]],4),36);
  }
}
