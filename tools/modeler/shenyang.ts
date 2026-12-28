// SPDX-License-Identifier: GPL-3.0-or-later
// Independent Shenyang J-8I service airframe. Body coordinates are metres
// right / up / aft from the FDM reference. The low probe is included in
// overall length but the main inlet stops at the annular lip.
import * as T from "three";
import {batch,box,bulb,clamp,disc,foil,group,hoop,lerp,line,loft,quad,ring,rod,
        sectionPoint,smooth,station,verticalHinge,type Rib,type Station,type V} from "./geometry";
import {contourPanel,handed,openWell,stationBottomY,wingBottomY} from "./bays";
import {smoothLoft} from "./sections";
import type {Animate,JetPose} from "./mechanics";
import {ShenyangFinish,BODY_RANGE,FIN_RANGE} from "./shenyang_finish";
import {shenyangInlet,shenyangInterior} from "./shenyang_interior";
import {shenyangGear} from "./shenyang_gear";
import {finbackCanopy,exteriorCockpit} from "./shenyang_cockpit";
import shell from "../../data/shells/J-8I.json";
import truck from "../../data/gear/J-8I.json";
import fleet from "../../data/fleet.json";

const spec=fleet["J-8I"],plan=spec.plan;
const wing=plan.ribs as Rib[];
const bayEdge=truck.legs[2].door.hinge[0];
const outline=(shell.barrel as Station[]).filter(r=>r[0]<=6.484);
const skin=smoothLoft(outline,4);
const names=["centre barrel","forward body","aft fuselage","left root","right root","left wing",
  "right wing","port WP-7","starboard WP-7","left tailplane","right tailplane","fin","reserve fin",
  "nose strut","port strut","starboard strut"];

function glove(x:number,z:number,y:number){
  // The tyre turns up into the fuselage. Only the folded oleo, lamp
  // and trunnion need relief under the wing. Blend a rounded envelope
  // into the foil on all four sides, including across the door seams.
  const u=Math.abs(x),v=z-1.203;
  const fade=smooth((u-.77)/.42)*smooth((2.67-u)/.59)*smooth((1.26-Math.abs(v))/.42);
  const relief=.083*Math.exp(-1.18*(u-1.61)**2-5.42*v*v);
  return y-fade*relief;
}
function lower(x:number,z:number){
  const body=stationBottomY(skin,x,z);
  const y=wingBottomY(wing,Math.abs(x),z);
  if(y===null){
    if(body===null)throw Error("J-8I: missing lower skin at "+x+", "+z);
    return body;
  }
  return Math.min(body??Infinity,glove(x,z,y));
}

export class Shenyang {
  readonly root=new T.Group();
  readonly parts=names.map(name=>group(this.root,name));
  readonly eye:V=[0,spec.eye_m[2],spec.eye_m[0]];
  readonly finish=new ShenyangFinish();
  private readonly actions:Animate[]=[];

  constructor(){
    this.root.name="J-8I";
    this.barrel();
    this.tail();
    for(const [i,side] of [-1,1].entries())this.panel(i,side);
    shenyangInlet(this.parts[1],this.finish);
    shenyangInterior(this.parts,this.finish,skin);
    for(let i=0;i<3;i++)this.actions.push(shenyangGear(this.parts[13+i],this.finish,i,lower));
    this.actions.push(finbackCanopy(this.parts[1],this.finish,false));
    exteriorCockpit(this.parts[1],this.finish);
    batch(this.root);
  }
  pose(state:JetPose){for(const fn of this.actions)fn(state);}

  private barrel(){
    const p=this.finish,[centre,front,aft]=this.parts;
    const [a,b]=shell.seams;
    const coating=(parent:T.Group,start:number,end:number)=>loft(parent,p.body,
      skin.filter(row=>row[0]>=start&&row[0]<=end),96,undefined,undefined,BODY_RANGE);
    const fore=coating(front,outline[0][0],a);
    const mid=coating(centre,a,b);
    coating(aft,b,outline.at(-1)![0]);
    openWell(fore,[[-.204,-.832,-8.123],[.204,-.104,-5.725]],true);
    openWell(fore,[[-.326,.455,-7.234],[.326,.86,-5.513]]);
    for(const s of [-1,1]){
      openWell(mid,handed(s,[.279,-.905,.631],[bayEdge,-.097,1.775]),true);
      // A carry-through passage, inside the wing, connects the wheel
      // pocket with the trunnion. The old lip crossed the folded shock.
      openWell(mid,handed(s,[.747,-.249,1.082],[1.122,-.029,1.324]));
      this.brake(centre,mid,s);
      // The shoulder port is ahead of the leading edge. Keep a return
      // lip and a real recess between the auxiliary flap and its liner.
      const sideCut=handed(s,[.711,-.097,-4.016],[.956,.276,-3.724]);
      openWell(mid,sideCut);
      const lining=group(centre,"intake port returns");
      const outer=(z:number,y:number):V=>{
        const [,w,bottom,top,,power]=station(skin,z);
        const h=Math.abs((y-(bottom+top)*.5)/((top-bottom)*.5));
        return [s*w*(1-h**(2/power))**(power*.5),y,z];
      };
      const seat=(z:number,y:number):V=>[.647*s,y,z];
      for(const z of [-4.016,-3.724]){
        for(let k=0;k<15;k++){
          const y0=-.097+.373*k/15,y1=y0+.373/15;
          const edge=[seat(z,y0),outer(z,y0),outer(z,y1),seat(z,y1)];
          if((z< -4)===(s<0))edge.reverse();
          quad(lining,p.blueSteel,edge as [V,V,V,V]);
        }
      }
      for(const y of [-.097,.276]){
        const edge=[seat(-4.016,y),outer(-4.016,y),outer(-3.724,y),seat(-3.724,y)];
        if((y>0)===(s<0))edge.reverse();
        quad(lining,p.blueSteel,edge as [V,V,V,V]);
      }
      const port=group(centre,"auxiliary air intake",[.765*s,.089,-3.87]);
      box(port,p.cavity,[-.116*s,0,0],[.014,.391,.307],.011);
      for(const q of [-1,1]){
        box(port,p.blueSteel,[.003*s,.177*q,0],[.069,.025,.293],.006);
        box(port,p.blueSteel,[.001*s,0,.139*q],[.071,.362,.026],.005);
      }
      const flap=group(port,"inlet cowl",[s*.014,.151,0]);
      flap.userData.engine=s<0?0:1;
      flap.userData.axis=[0,0,1];
      flap.userData.side=s;
      flap.userData.extension=.411;
      box(flap,p.plain,[0,-.155,-.003],[.016,.282,.207],.007);
      rod(port,p.steel,[s*.014,.151,-.125],[s*.014,.151,.125],.011);
      const fairing=group(front,"forward service fairing");
      bulb(fairing,p.belly,[s*.353,-.596,-5.776],[.079,.058,.465],22);
      const pick=sectionPoint(station(skin,-8.132),s*1.852);
      bulb(front,p.steel,pick,[.021,.031,.05]);
      rod(front,p.steel,pick,[pick[0]+s*.057,pick[1]-.015,pick[2]-.063],.012,.007);
      const cool=group(aft,"cooling scoop",[0,0,0]);
      const row=station(skin,5.637);
      const q=sectionPoint(row,s*.766);
      bulb(cool,p.plain,q,[.076,.063,.298]);
      disc(cool,p.cavity,[q[0],q[1]+.019,q[2]-.258],.034).rotation.y=Math.PI;
      for(let j=0;j<3;j++){
        const pos=sectionPoint(station(skin,4.648+j*.159),s*1.792);
        bulb(aft,p.blueSteel,pos,[.016,.061,.032],12);
      }
    }
    const backbone=smoothLoft(shell.spine as Station[],5);
    for(const [part,min,max] of [[front,-5.294,a],[centre,a,b],[aft,b,5.173]] as const){
      const strip=backbone.filter(q=>q[0]>=min&&q[0]<=max);
      loft(part,p.plain,strip,44);
      for(const s of [-1,1])line(part,p.cover,strip.map(row=>sectionPoint(row,s*1.004)),.004,6,1);
    }
    for(const z of [-4.68,-3.471,-2.234,-1.001,.337,1.72,2.829])
      hoop(centre,p.steel,station(backbone,z),.0034,-1.08,1.08,22);
    // Slender swept aerial behind the canopy, on the fixed spine.
    foil(centre,p.plain,[[.921,-4.981,-4.848,0,.039],[1.425,-4.578,-4.514,0,.019],
      [1.486,-4.518,-4.498,0,.012]],1,{vertical:true,uvScale:1.5});
    for(const z of [a,b,6.455])hoop(z<0?front:aft,p.blueSteel,station(skin,z),.0043);
    const beacon=group(centre,"beacon",[0,.924,1.826]);
    bulb(beacon,p.steel,[0,0,0],[.051,.023,.078]);
    bulb(beacon,p.port,[0,.026,0],[.029,.018,.039]).userData.live=true;
  }

  private brake(parent:T.Group,skinMesh:T.Mesh,side:number){
    const p=this.finish,fore=-3.455,aft=-2.498,inside=.207,outside=.623;
    const cut=handed(side,[inside,-.926,fore],[outside,-.285,aft]);
    openWell(skinMesh,cut,true);
    const a=inside*side,b=outside*side;
    const pin:V=[a,lower(a,fore)-.007,fore];
    const panel=group(parent,"airbrake",pin);
    const housing=group(parent,"airbrake well");
    const ledge=(x:number,z:number)=>lower(x,z)+.086;
    contourPanel(housing,p.cover,p.cover,[0,0,0],a,b,fore,aft,ledge,.016,18,20);
    for(const z of [fore,aft])for(let k=0;k<20;k++){
      const u=lerp(a,b,k/20),v=lerp(a,b,(k+1)/20);
      quad(housing,p.steel,[[u,lower(u,z),z],[v,lower(v,z),z],[v,ledge(v,z),z],[u,ledge(u,z),z]]);
    }
    for(const x of [a,b])quad(housing,p.cover,[[x,lower(x,fore),fore],[x,lower(x,aft),aft],
      [x,ledge(x,aft),aft],[x,ledge(x,fore),fore]]);
    contourPanel(panel,p.body,p.cover,pin,a+side*.005,b-side*.005,fore+.006,aft-.012,lower,.015,22,37,
      undefined,(x,z)=>[(z-BODY_RANGE[0])/(BODY_RANGE[1]-BODY_RANGE[0]),
        (side<0?1:0)+side*Math.asin(clamp(Math.abs(x)/station(skin,z)[1]))/(2*Math.PI)]);
    for(const t of [.157,.475,.832]){
      const x=lerp(a,b,t);
      const points:V[]=Array.from({length:14},(_,k)=>{
        const z=lerp(fore+.049,aft-.064,k/13);
        return [x-pin[0],lower(x,z)-pin[1]+.027,z-pin[2]];
      });
      line(panel,p.strut,points,.012,8,1);
    }
    this.actions.push(state=>{panel.rotation.x=state.speedBrake*.91;});
  }

  private panel(index:number,s:number){
    const p=this.finish,division=plan.division;
    const root=this.parts[3+index],tip=this.parts[5+index],color=p.wing[index];
    for(const [owner,rows] of [[root,wing.slice(0,division+1)],[tip,wing.slice(division)]] as const){
      const inner=owner===root,hinge=plan.hinge;
      const fixed=foil(owner,color,rows,s,{uvScale:4.672,depthUV:8.5,rear:hinge-.0013,underside:inner?glove:undefined});
      if(inner){
        openWell(fixed,handed(s,[.279,-.905,.631],[bayEdge,-.114,1.775]),true);
        openWell(fixed,handed(s,[.691,-.187,1.084],[.89,-.029,1.322]));
      }
      // Close the fuselage fillet separately. Only the exposed portion
      // aft of the spar travels with the hydraulic ram.
      const fixedEnd=inner?rows.findIndex(r=>r[0]===plan.flap_start_m):0;
      if(fixedEnd<0)throw Error("J-8I: flap start is not a rib");
      if(inner){
        // Trim the buried root skin inside the engine compartment.
        openWell(fixed,handed(s,[.671,-.279,1.803],[.979,.213,3.714]));
        const fillet=rows.slice(0,fixedEnd+1).map(r=>r.slice() as Rib);
        fillet.at(-1)![0]-=.004;
        const fair=foil(owner,color,fillet,s,{front:hinge-.0013,uvScale:4.672,depthUV:8.5});
        openWell(fair,handed(s,[.671,-.279,1.803],[.979,.213,4.625]));
      }
      const moving=rows.slice(fixedEnd);
      const web=moving.map(q=>[q[0],q[1],q[2],q[3],q[4]*.64] as Rib);
      foil(owner,p.blueSteel,web,s,{front:hinge-.0013,rear:hinge+.00047,uvScale:4.672});
      const first=moving[0],last=moving.at(-1)!;
      const start:V=[s*first[0],first[3],lerp(first[1],first[2],hinge)];
      const axis=new T.Vector3(last[0]-first[0],s*(last[3]-first[3]),
        s*(lerp(last[1],last[2],hinge)-start[2])).normalize();
      const panel=group(owner,inner?"flap":"aileron",start);
      panel.userData.hinge=hinge;panel.userData.side=s;panel.userData.axis=axis.toArray();
      foil(panel,color,moving,s,{uvScale:4.672,depthUV:8.5,front:hinge+.0013,pivot:start});
      const spars=group(owner,"wing ribs");spars.userData.internals=true;
      for(const q of rows){
        if(q[0]<2.15)continue;
        const y=q[3],x=(q[0]-.024)*s;
        rod(spars,p.cover,[x,y,lerp(q[1],q[2],.126)],[x,y,lerp(q[1],q[2],.789)],
          q[4]*.114,q[4]*.069,9);
      }
    }
    // A short chordwise fence and tip blister on the original delta.
    // Their roots are carried by the same outboard rib as the skin.
    const pad=group(tip,"wing fence");
    const fence=plan.fence_m;
    const first=wing[6],second=wing[7];
    const blend=(fence-first[0])/(second[0]-first[0]);
    const lead=lerp(first[1],second[1],blend),h=lerp(first[3],second[3],blend);
    foil(pad,p.plain,[[h+.01,lead+.018,lead+1.482,fence,.017],
      [h+.079,lead+.092,lead+1.371,fence,.018],[h+.135,lead+.213,lead+1.201,fence,.009]],
      s,{vertical:true,uvScale:1.});
    // The small cap and light share the outboard elastic carrier.
    const end=wing.at(-1)!;
    const cap=group(tip,"tip",[s*end[0],end[3],(end[1]+end[2])*.5]);
    cap.userData.followsWing=true;
    bulb(cap,p.belly,[-s*.009,0,-.039],[.012,.021,.182],22);
    const beacon=group(cap,"lamp");
    bulb(beacon,index?p.starboard:p.port,[-s*.005,.003,-.143],[.012,.015,.051]).userData.live=true;
    // Only the two physical pairs are modelled. The legacy third pair
    // of storage indices has no visible fitting or installed load.
    for(const k of [index,index+2]){
      const pos=spec.stations[k] as V;
      const owner=group(k<2?root:tip,"station",pos);
      owner.userData.pylon=k;owner.userData.followsWing=true;
      const y=wingBottomY(wing,Math.abs(pos[0]),pos[2])!;
      const height=y-pos[1];
      box(owner,p.plain,[0,height*.5+.051,0],[.073,height-.06,.811],.018);
      box(owner,p.cover,[0,.055,.003],[.091,.047,1.044],.013);
      for(const j of [-1,1])rod(owner,p.steel,[-.061,.082,j*.225],[.061,.082,j*.225],.017,.015);
      const mount=group(owner,"store");mount.userData.slot=k;
    }
    const pin:V=[s*shell.tailPin[0],shell.tailPin[1],shell.tailPin[2]];
    const joint=group(this.parts[9+index],"stabilator",pin);
    const axis=new T.Vector3(1,s*shell.tailSlope,0).normalize();
    joint.userData.axis=axis.toArray();joint.userData.side=s;
    foil(joint,p.plain,shell.tailplane as Rib[],s,{pivot:pin,uvScale:3.23,chordUV:true});
    const tail=this.parts[2];
    // The stabilator is carried on the outboard side of the exhaust
    // shoulder. No root chord or journal reaches through the hot liner.
    const socket=group(tail,"tail bearing");
    rod(socket,p.blueSteel,[s*.996,-.22,pin[2]],[s*1.135,-.229,pin[2]],.071,.059,34);
    rod(socket,p.steel,[s*1.059,-.224,pin[2]],[s*1.087,-.226,pin[2]],.086,.084,34);
    foil(socket,p.belly,[[.919,4.261,7.17,-.204,.163],[1.015,4.492,7.328,-.21,.195],
      [1.073,4.814,7.418,-.222,.164],[1.093,5.034,7.372,-.226,.134]],s,{uvScale:1.11});
    for(const q of [-1,1]){
      const z=6.621+.412*q;
      rod(socket,p.cover,[s*1.022,-.227,z],[s*1.086,-.229,z],.025,.021,16);
    }
    this.actions.push(state=>{joint.setRotationFromAxisAngle(axis,state.pitch*.343);});
  }

  private tail(){
    const p=this.finish,base=this.parts[11],aft=this.parts[2];
    const [fraction,bottom,top]=shell.rudder;
    const rudder=verticalHinge(base,p.fin,p.steel,shell.fin as Rib[],1,fraction,bottom,top,FIN_RANGE);
    const axis=new T.Vector3(...rudder.userData.axis as V).normalize();
    this.actions.push(state=>{rudder.setRotationFromAxisAngle(axis,state.yaw*.331);});
    const chute:Station[]=[[3.371,.106,.689,.973],[4.317,.146,.653,1.091],
      [5.03,.176,.629,1.158],[6.803,.186,.582,1.174],[7.624,.153,.672,1.157],
      [7.953,.138,.834,1.107],[8.068,.116,.851,1.079],[8.169,.057,.904,1.022]];
    loft(base,p.plain,smoothLoft(chute,4),42);
    for(const z of [5.021,6.841,7.91])hoop(base,p.cover,station(chute,z),.0047);
    disc(base,p.blueSteel,[0,.963,8.17],.062,24);
    const topStrip=group(base,"fin tip");
    box(topStrip,p.belly,[0,3.459,8.929],[.069,.133,1.341],.028);
    for(const z of [8.861,9.102,9.249])rod(topStrip,p.steel,[0,3.502,z],[0,3.581,z+.024],.005,.004);
    const tailLight=bulb(topStrip,p.white,[0,3.464,9.586],[.032,.037,.029]);
    tailLight.userData.live=true;
    // Two stationary, outward-canted keels. The single folding fin
    // associated with the side-intake family is absent on this version.
    for(const s of [-1,1]){
      const blade=group(aft,"ventral fin");
      const keel=foil(blade,p.keel,shell.ventral as Rib[],s,{vertical:true,uvScale:1.33});
      const {position,uv}=keel.geometry.attributes;
      for(let j=0;j<position.count;j++)uv.setXY(j,(position.getZ(j)-3.03)/4.61,1-(position.getY(j)+1.37)/1.1);
    }
    const fair=group(aft,"tail pen nib");
    const topLip:Station[]=[[6.419,.385,.393,.578],[6.931,.41,.401,.513],
      [7.428,.347,.421,.478],[7.816,.192,.437,.471],[8.119,.016,.444,.457]];
    loft(fair,p.oxide,smoothLoft(topLip,5),30);
    const low:Station[]=[[6.474,.387,-.532,-.361],[6.981,.417,-.479,-.343],
      [7.385,.335,-.457,-.302],[7.721,.207,-.424,-.354],[7.867,.014,-.393,-.376]];
    loft(fair,p.blueSteel,smoothLoft(low,5),32);
    loft(fair,p.dark,smoothLoft([[6.794,.088,-.4,.454],[7.31,.11,-.371,.419],
      [7.53,.079,-.292,.36],[7.811,.028,-.021,.359],[8.054,.009,.373,.441]],5),30);
    for(const s of [-1,1]){
      const cheek=group(aft,"nozzle shoulder");
      const r=station(skin,6.453);
      const start=sectionPoint(r,s*.97);
      bulb(cheek,p.steel,start,[.039,.044,.127],16);
      ring(cheek,p.dark,[s*.54,.017,6.925],.473,.0034,56);
    }
  }
}
