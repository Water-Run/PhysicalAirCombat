// SPDX-License-Identifier: GPL-3.0-or-later
// Fitted internal airframe, inlet liners and rotating machinery. The
// installations share their axes with the flight and material tables.
import * as T from "three";
import fleet from "../../data/fleet.json";
import equipment from "../../data/installations.json";
import shape from "../../data/shells/H-6N.json";
import {box,bulb,disc,group,hoop,lerp,line,loft,quad,ring,rod,sectionPoint,station,tau,
  type Rib,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";
import type {BadgerPaint} from "./badger_finish";

const installed=fleet["H-6N"].engines;
function fan(owner:T.Group,p:BadgerPaint,index:number,z:number,r:number,count:number){
  const hub=group(owner,"front fan",[0,0,z]);
  hub.userData.engine=index;hub.userData.side=installed[index].sense;
  const polar=(a:number,t:number,d:number):V=>[r*t*Math.cos(a),r*t*Math.sin(a),d*r];
  const pitch=tau/count;
  for(let i=0;i<count;i++){
    const a=i*pitch;
    quad(hub,p.steel,[polar(a,.26,-.043),polar(a+pitch*.78,.26,.026),
      polar(a+pitch*1.17,.57,.059),polar(a+pitch*.27,.57,-.037)]);
    quad(hub,i%2?p.rim:p.trim,[polar(a+pitch*.27,.57,-.037),polar(a+pitch*1.17,.57,.059),
      polar(a+pitch*2.133,.981,.055),polar(a+pitch*1.217,.979,-.064)]);
  }
  rod(hub,p.bare,[0,0,.022],[0,0,-r*.266],r*.319,r*.218,30);
  rod(hub,p.rim,[0,0,-r*.266],[0,0,-r*.443],r*.218,r*.051,30);
  ring(hub,p.trim,[0,0,0],r*.978,.009,48);
  disc(owner,p.cavity,[0,0,z+.082],r*1.048,60).rotation.y=Math.PI;
}
function machine(owner:T.Group,p:BadgerPaint,index:number){
  const core=group(owner,"internal frames");
  core.userData.internals=true;
  const rings:Station[]=[
    [-4.312,.683,-.683,.683],[-3.646,.709,-.709,.709],[-3.125,.625,-.625,.625],
    [-2.248,.56,-.56,.56],[-1.116,.437,-.437,.437],[-.267,.4,-.4,.4],
    [.514,.626,-.626,.626],[1.261,.659,-.659,.659],[1.985,.524,-.524,.524],[2.613,.502,-.502,.502]
  ];
  for(let i=1;i<rings.length;i++){
    const q=rings[i],r=rings[i-1];
    loft(core,i===6?p.bare:i%2?p.wall:p.steel,[r,q],38);
    hoop(core,p.trim,q,.021);
    if(i===1||i===3||i===7)fan(core,p,index,q[0]-.081,q[1]*.761,24);
  }
  for(let i=0;i<15;i++){
    const t=i*tau/15;
    line(core,i%2?p.brass:p.alloy,rings.map(([z,r])=>
      [(r+.046)*Math.cos(t),(r+.046)*Math.sin(t),z] as V),.008,6,1);
    rod(core,p.steel,[.507*Math.cos(t),.507*Math.sin(t),.369],
      [.718*Math.cos(t),.718*Math.sin(t),.713],.028,.032,10);
  }
}

export function badgerPower(parts:T.Group[],p:BadgerPaint){
  for(const [index,unit] of installed.entries()){
    const [z,x,y]=unit.point,side=Math.sign(x);
    const body=group(parts[7+index],"engine fairing",[x,y,z]);
    const shell=smoothLoft([...shape.fan,...shape.fanTail] as Station[],5);
    // The lip closes on the inner duct, with no fan-shaped solid bulkhead
    // in front of the rotating stage.
    loft(body,p.silver,shell.slice(0,7),68);
    loft(body,p.engines,shell.slice(6,51),68);
    loft(body,p.rim,shell.slice(50,56),68);
    loft(body,p.steel,shell.slice(55),68);
    for(const i of [5,11,28,35,42,50,55,61,66])hoop(body,p.trim,shell[i],.008,-Math.PI,Math.PI,48);
    const mouth=group(body,"intake duct");
    const rows:Station[]=[shell[0],[-5.873,.766,-.888,.827,0,.836],[-5.583,.744,-.828,.797,0,.867],
      [-5.056,.731,-.772,.754,0,.921],[-4.718,.725,-.732,.732],[-4.413,.721,-.721,.721]];
    loft(mouth,p.silver,[rows[1],rows[0]],68);
    loft(mouth,p.wall,rows.slice(1).reverse(),68);
    fan(mouth,p,index,-4.45,.716,34);
    machine(body,p,index);
    const pipe=group(body,"jet pipe",[0,-.1075,0]);
    const edge=shell.at(-1)!;
    // The pipe ends 2 mm behind the cowl, so that the lip between them faces aft.
    const stations:Station[]=[[edge[0]+.002,.6495,-.651,.651],[5.203,.609,-.608,.608],
      [4.594,.617,-.616,.616],[3.628,.581,-.58,.58],[2.791,.567,-.567,.567]];
    loft(pipe,p.trim,stations.slice(0,2),68);
    // The flat lip of the nozzle joins the pipe to the last ring of the cowl.
    loft(pipe,p.trim,[[edge[0],edge[1],edge[2]+.1075,edge[3]+.1075,edge[4]??0,edge[5]??1],stations[0]],68);
    loft(pipe,p.cavity,stations.slice(1),68);
    for(const row of stations.slice(1))hoop(pipe,p.steel,row,.009);
    disc(pipe,p.black,[0,0,2.801],.574,52);
    rod(pipe,p.rim,[0,0,2.843],[0,0,3.945],.228,.029,32);
    for(let j=0;j<12;j++){
      const angle=j*tau/12;
      rod(pipe,p.wall,[.186*Math.sin(angle),.186*Math.cos(angle),3.01],
        [.573*Math.sin(angle),.573*Math.cos(angle),3.18],.016,.011,11);
    }
    // Inboard fillets merge the separate pods with the pressure barrel.
    const fillet=group(parts[0],"intake shoulder",[side*1.386,0,0]);
    loft(fillet,p.grey,[[-5.965,.104,-.466,.415],[-5.55,.146,-.796,.67],
      [-4.252,.147,-.885,.878],[-1.14,.15,-.896,.946],[1.458,.176,-.963,.98],
      [3.476,.211,-.895,.811],[5.973,.086,-.381,.461],[6.488,.041,-.184,.156]],42);
    const light=group(body,"landing fixture",[side*.099,-1.103,-5.477]);
    bulb(light,p.wall,[0,-.038,.031],[.157,.133,.18]);
    const glass=disc(light,p.glass,[0,-.066,-.133],.103,26);
    glass.rotation.y=Math.PI;
    ring(light,p.silver,[0,-.066,-.133],.112,.009,26);
    for(const sign of [-1,1]){
      const arm=group(body,"aft access panel",[side*.772,sign*.285,3.75]);
      box(arm,p.rim,[0,0,0],[.047,.136,.472],.017).rotation.y=-side*.167;
    }
  }
}

export function badgerInterior(parts:T.Group[],p:BadgerPaint,hull:Station[],wing:Rib[],division:number){
  const frames=new Map<number,T.Group>();
  const inside=(id:number)=>{
    if(!frames.has(id)){
      const carrier=group(parts[id],"internal frames");
      carrier.userData.internals=true;
      frames.set(id,carrier);
    }
    return frames.get(id)!;
  };
  const [a,b]=shape.seams;
  for(const [id,first,last] of [[1,-10.615,a],[0,a,b],[2,b,17.306]]){
    const body=inside(id);
    const count=Math.ceil((last-first)/.592);
    const rows:Station[]=Array.from({length:count+1},(_,k)=>{
      const [z,r,low,high,c,v]=station(hull,lerp(first,last,k/count));
      return [z,r-.106,low+.144,high-.115,c,v] as Station;
    });
    for(const r of rows){
      const limit=id===1?2.489:Math.PI;
      hoop(body,p.steel,r,.023,-limit,limit,36);
    }
    for(let k=0;k<16;k++){
      const t=tau*k/16;
      if(id===1&&Math.cos(t)<-.689)continue;
      line(body,k%2?p.gear:p.alloy,rows.map(r=>sectionPoint(r,t)),.013,6,1);
    }
    for(const sign of [-1,1]){
      const rails=rows.map(([z,w,lo,hi])=>[sign*w*.736,lerp(lo,hi,.314),z] as V);
      line(body,p.brass,rails,.019,7,1);
    }
  }
  for(const [idx,side] of [-1,1].entries()){
    const at=(q:Rib,t:number):V=>[side*q[0],q[3],lerp(q[1],q[2],t)];
    for(let k=1;k<wing.length-1;k++){
      const a=wing[k-1],b=wing[k],root=inside((k<=division?3:5)+idx);
      if(a[0]<3.5)continue;
      const wheel=a[0]<5.824&&b[0]>3.951;
      for(const t of [.174,.352,.622]){
        if(wheel&&t>.36)continue;
        rod(root,p.steel,at(a,t),at(b,t),Math.min(.049,a[4]*.113),Math.min(.049,b[4]*.103),12);
      }
      for(let m=0;m<4;m++){
        const rib=a.map((x,i)=>lerp(x,b[i],m/4)) as Rib;
        // The fixed web terminates at the rear spar. The flap behind
        // it rotates independently around the exposed hinge line.
        rod(root,p.wall,at(rib,.157),at(rib,wheel?.334:.681),.019,.016,8);
      }
    }
    const horizontal=inside(9+idx);
    const tail=shape.tailplane as Rib[];
    for(let k=1;k<tail.length-1;k++){
      for(const t of [.268,.591])rod(horizontal,p.trim,at(tail[k-1],t),at(tail[k],t),.031,.026,10);
    }
  }
  const fin=inside(11);
  rod(fin,p.steel,[0,.981,10.348],[0,6.417,15.712],.112,.059,20);
  // The rear post stands ahead of the cove of the rudder.
  rod(fin,p.wall,[0,1.091,13.176],[0,6.359,16.483],.089,.051,16);
  for(const [name,id,point,half] of equipment["H-6N"]){
    const v=half as V,key=String(name);
    if(key.startsWith("tank"))continue;
    const carrier=group(inside(Number(id)),key,point as V);
    if(key==="radar"){
      // A generic powered scanner in the game equipment volume. The
      // display represents its mounting, not a particular production set.
      const scanner=group(carrier,"antenna");
      const r=Math.min(...v)*.81;
      rod(scanner,p.wall,[0,0,.019],[0,0,-.034],r,r,38);
      disc(scanner,p.brass,[0,0,-.035],r*.96,36).rotation.y=Math.PI;
      ring(scanner,p.rim,[0,0,-.038],r,.011,36);
      for(let k=-6;k<=6;k++){
        const y=k*r/7;
        box(scanner,p.trim,[0,y,-.038],[1.84*Math.sqrt(r*r-y*y),.008,.004]);
      }
      rod(carrier,p.steel,[0,-v[1],0],[0,-r,0],.045,.04,18);
      rod(carrier,p.steel,[0,r,0],[0,v[1],0],.041,.04,18);
      continue;
    }
    box(carrier,key.includes("hydraulic")?p.brass:p.steel,
      [0,0,0],v.map(x=>2*x) as V,.026);
    for(const sign of [-1,1]){
      box(carrier,p.wall,[sign*.713*v[0],0,0],[.017,2*v[1]+.013,2*v[2]+.011],.005);
    }
  }
}
