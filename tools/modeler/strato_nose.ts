// SPDX-License-Identifier: GPL-3.0-or-later
// B-52H upper deck. Cut the actual pressure shell, then join each
// opening to its own plane. Identical stations are used at both seats.
import * as T from "three";
import {box,bulb,disc,group,hoop,lerp,line,loft,mesh,quad,rod,sectionPoint,station,surface,tau,vec,
  type Station,type V} from "./geometry";
import {glaze,type Window} from "./glazing";
import {stationBottomY} from "./bays";
import {smoothLoft} from "./sections";
import {wiper} from "./wipers";
import {bodyUV,type StratofortressFinish} from "./strato_finish";

type Paint=StratofortressFinish;
type Point=[number,number];
const openings:Point[][]=[
  // Forward transparency, forward side, triangular corner light.
  [[-18.376,.022],[-17.806,.022],[-17.664,.548],[-18.114,.672]],
  [[-18.067,.724],[-17.618,.604],[-17.204,.782],[-17.536,1.135]],
  [[-17.444,1.169],[-17.137,.817],[-17.047,.826],[-16.823,1.251]],
  // The trailing pane returns to the pressure shell on a rounded edge.
  [[-16.742,1.257],[-16.967,.831],[-16.568,.879],[-16.359,1.265]],
  [[-16.284,1.27],[-16.49,.892],[-16.254,.927],[-16.142,.961],
   [-16.032,1.027],[-15.979,1.119],[-15.987,1.191],[-16.046,1.244],[-16.131,1.268]],
  // Skylights, one above each pilot.
  [[-17.591,.16],[-17.321,.207],[-17.268,.613],[-17.509,.496]]
];

function glazingPanel(shell:T.Mesh,frame:T.Group,hull:Station[],p:Paint,inside:boolean,
                      side:number,index:number,glass:T.Material){
  const outline=openings[index].map(([z,u]):Point=>[z,u*side]);
  const pieces=new T.Group();
  glaze(shell,pieces,bodyUV,[{outline,rim:0}],glass,p.edge);
  const cut=(pieces.children[0] as T.Mesh).geometry;
  const {position,uv}=cut.attributes;
  const corners=outline.map(([z,a])=>vec(sectionPoint(station(hull,z),a)));
  const centre=corners.reduce((sum,q)=>sum.add(q),new T.Vector3()).divideScalar(corners.length);
  const normal=new T.Vector3();
  const next=(i:number)=>(i+1)%corners.length;
  for(let j=0;j<corners.length;j++)
    normal.add(corners[j].clone().sub(centre).cross(corners[next(j)].clone().sub(centre)));
  normal.normalize();
  if(normal.dot(new T.Vector3(side,1.,-1.))<0)normal.negate();
  const project=(point:T.Vector3,ratio:number,depth:number)=>{
    const v=point.clone().sub(centre);
    return v.addScaledVector(normal,-v.dot(normal)).multiplyScalar(ratio)
      .add(centre).addScaledVector(normal,depth);
  };
  const rim=corners.map(q=>project(q,.954,-.003));
  const opening=corners.map(q=>project(q,index===5?.858:.891,-.011));
  const at=(i:number):Point=>[lerp(bodyUV[0],bodyUV[1],uv.getX(i)),Math.PI*(1.-2.*uv.getY(i))];
  const tri:number[]=[],xyz:number[]=[],coords:number[]=[];
  // Each clipped boundary segment, including subdivisions of the
  // original skin, is matched to the same fraction of the straight post.
  for(let i=0;i<position.count;i+=3){
    for(let j=0;j<3;j++){
      const start=i+j,end=i+(j+1)%3;
      const a=at(start),b=at(end);
      if(Math.hypot(a[0]-b[0],a[1]-b[1])<.00001)continue;
      for(let k=0;k<outline.length;k++){
        const [z,u]=outline[k],dz=outline[next(k)][0]-z,du=outline[next(k)][1]-u;
        const distance=([q,v]:Point)=>Math.abs((q-z)*du-(v-u)*dz)/Math.hypot(dz,du);
        if(distance(a)>.00002||distance(b)>.00002)continue;
        const fraction=([q,v]:Point)=>((q-z)*dz+(v-u)*du)/(dz*dz+du*du);
        const edge=(pts:T.Vector3[],point:Point):V=>pts[k].clone().lerp(pts[next(k)],fraction(point)).toArray();
        quad(frame,inside?p.pit:p.bare,[edge(corners,a),edge(corners,b),edge(rim,b),edge(rim,a)]);
        break;
      }
    }
  }
  for(let i=0;i<corners.length;i++){
    const a=rim[i],b=rim[next(i)],c=opening[next(i)],d=opening[i];
    quad(frame,p.stain,[a.toArray(),b.toArray(),c.toArray(),d.toArray()]);
    rod(frame,p.dark,d.toArray(),c.toArray(),.005,.005,10);
    if(i>1)tri.push(0,i-1,i);
    xyz.push(...d.toArray());coords.push(...outline[i]);
    const count=Math.floor(a.distanceTo(b)/.123);
    for(let k=1;k<=count;k++){
      const q=a.clone().lerp(b,k/(count+1)).addScaledVector(normal,.0015);
      bulb(frame,p.rim,q.toArray(),[.0036,.0036,.0036],7);
    }
  }
  mesh(frame,surface(xyz,coords,tri),glass);
  cut.dispose();
  if(index===0){
    const spot=(u:number,v:number):V=>opening[0].clone().lerp(opening[3],u)
      .lerp(opening[1].clone().lerp(opening[2],u),v).addScaledVector(normal,.014).toArray();
    wiper(frame,side,spot(.117,.049),spot(.88,.107),spot(.117,.795),.827);
  }
}

// A plane set into a compound curve needs a straight rebate. Move the
// actual cut edge to its post and taper the change into nearby skin.
// Offsets vanish at the corners, including where two posts share a pin.
function windowReturns(shell:T.Mesh,hull:Station[]){
  const edges=openings.flatMap(pane=>pane.map(([z,a],i)=>{
    const [u,b]=pane[(i+1)%pane.length],dz=u-z,da=b-a;
    const first=vec(sectionPoint(station(hull,z),a));
    const last=vec(sectionPoint(station(hull,u),b));
    return {z,a,dz,da,first,last,norm:dz*dz+1.69*da*da};
  }));
  const {uv,position:pos}=shell.geometry.attributes;
  for(let i=0;i<pos.count;i++){
    const z=lerp(bodyUV[0],bodyUV[1],uv.getX(i));
    const q=Math.PI*(1.-2.*uv.getY(i)),a=Math.abs(q);
    if(z< -18.5||z> -15.8||a>1.42)continue;
    let limit=.11**2;
    const v=new T.Vector3(Math.abs(pos.getX(i)),pos.getY(i),pos.getZ(i));
    let next=v;
    for(const edge of edges){
      const dx=z-edge.z,dy=a-edge.a;
      const t=(dx*edge.dz+1.69*dy*edge.da)/edge.norm;
      if(t<-.00001||t>1.00001)continue;
      const d=(dx-t*edge.dz)**2+1.69*(dy-t*edge.da)**2;
      if(d>limit)continue;
      limit=d;
      const target=edge.first.clone().lerp(edge.last,t);
      if(d<1.e-9)next=target;
      else{
        const at=edge.z+t*edge.dz;
        const nominal=vec(sectionPoint(station(hull,at),edge.a+t*edge.da));
        next=v.clone().addScaledVector(target.sub(nominal),1.-T.MathUtils.smoothstep(Math.sqrt(d),0,.11));
      }
    }
    if(next!==v)pos.setXYZ(i,next.x*Math.sign(q),next.y,next.z);
  }
}

function roofPanel(shell:T.Mesh,nose:T.Group,hull:Station[],p:Paint,inside:boolean){
  // The old rotation about the aircraft origin carried the panel through
  // both crew decks. The release guide is attached to the local roof.
  const pivot=sectionPoint(station(hull,-16.651),-.375);
  const hatch=group(nose,"canopy hinge",pivot);
  const frame=group(hatch,"roof section",[-pivot[0],-pivot[1],-pivot[2]]);
  hatch.userData.motion={release_guide:[-.154,.763,.135],tilt:-.194};
  const curve:Point[]=[[-17.133,-.087],[-16.151,-.087],[-16.151,-.664],[-17.133,-.68]];
  const patch:Window={outline:curve,rim:0.};
  glaze(shell,frame,bodyUV,[patch],inside?p.wall:p.body,p.edge);
  const plate=(frame.children[0] as T.Mesh).geometry.attributes;
  for(let i=0;i<plate.position.count;i++){
    const vertex=plate.position,n=plate.normal;
    vertex.setXYZ(i,lerp(pivot[0],vertex.getX(i),.977)+n.getX(i)*.002,
      vertex.getY(i)+n.getY(i)*.002,lerp(pivot[2],vertex.getZ(i),.981));
  }
  // Fixed recessed seal below the release frame. The second panel
  // retains its own stationary surround on the opposite side.
  for(const sign of [-1,1]){
    const moving=sign<0?frame:nose;
    for(let k=0;k<curve.length;k++){
      const [z,a]=curve[k],[u,b]=curve[(k+1)%curve.length];
      const run:V[]=[];
      const seal:V[]=[];
      for(let i=0;i<=14;i++){
        const t=i/14,at=lerp(z,u,t),theta=-sign*lerp(a,b,t);
        const [x,y]=sectionPoint(station(hull,at),theta);
        const x0=sign*Math.abs(pivot[0]);
        const relief=inside?.938:.973;
        run.push([lerp(x0,x,relief),y+(inside?-.026:.004),lerp(pivot[2],at,relief)]);
        seal.push([x,y-(inside?.064:.038),at]);
      }
      line(moving,inside?p.pit:p.stain,run,inside?.018:.0045,9,1);
      line(nose,p.dark,seal,.019,10,1);
    }
  }
}

export function stratoGlazing(shell:T.Mesh,nose:T.Group,hull:Station[],p:Paint,inside:boolean){
  const frames=group(nose,"glazing");
  const glass=p.glass.clone();
  glass.opacity=inside?.052:.553;
  glass.color.set(inside?"#acbec7":"#354757");
  for(const side of [-1,1])for(let i=0;i<openings.length;i++)
    glazingPanel(shell,frames,hull,p,inside,side,i,glass);
  windowReturns(shell,hull);
  roofPanel(shell,nose,hull,p,inside);
}

export function noseFit(nose:T.Group,hull:Station[],p:Paint){
  const pole=hull[0];
  const cap=disc(nose,p.blank,[0,.5*(pole[2]+pole[3]),pole[0]],1.,32);
  cap.scale.set(pole[1],(pole[3]-pole[2])*.5,1.);
  cap.rotation.y=Math.PI;
  const seam=-18.425;
  hoop(nose,p.edge,station(hull,seam),.004,-Math.PI,Math.PI,96);
  // The contour strips and the side covers follow the nose stations,
  // retaining their projection when the radome profile is changed.
  for(const s of [-1,1]){
    for(const a of [.855,1.526,2.296]){
      const points=hull.filter(r=>r[0]>-20.326&&r[0]<seam-.041)
        .map(r=>sectionPoint(r,s*a));
      line(nose,p.silver,points,.0048,8,1);
    }
    const cheek=group(nose,"side fairing");
    const outside=(z:number,y:number)=>{
      const [,w,b,t,,k]=station(hull,z);
      const d=Math.abs((2*y-t-b)/(t-b));
      return w*Math.pow(Math.max(0,1.-Math.pow(d,2/k)),k*.5);
    };
    const profile=smoothLoft([[-18.343,.008],[-18.291,.057],[-18.153,.098],[-17.96,.114],
      [-17.61,.104],[-17.22,.063],[-16.967,.025],[-16.89,.008]].map(([z,r])=>{
      const h=-.102-(z+18.34)*.046;
      return [z,r*1.24,h-r,h+r,s*(outside(z,h)-.008),.896] as Station;
    }),4);
    loft(cheek,p.bare,profile,34);
    hoop(cheek,p.edge,station(profile,-17.791),.0036,-Math.PI,Math.PI,32);
    const wall=(z:number,y:number,offset=.0):V=>[s*(outside(z,y)+offset),y,z];
    quad(cheek,p.stain,[wall(-18.652,.187,.008),wall(-18.361,.153,.008),
      wall(-18.361,-.236,.008),wall(-18.652,-.254,.008)]);
    for(const y of [-.059,-.135]){
      const tip=wall(-18.678,y,.107);
      rod(cheek,p.rim,wall(-18.388,y,-.012),tip,.016,.011,10);
      bulb(cheek,p.steel,tip,[.013,.012,.02],9);
    }
    // A pair of blended chin housings instead of two detached rows of
    // globes. Each is faired into several metres of the lower shell.
    const pod=group(nose,"chin fairing");
    const rows=smoothLoft([[-18.731,.046,.012],[-18.644,.135,.076],[-18.422,.247,.197],
        [-18.073,.312,.312],[-17.744,.34,.349],[-17.234,.353,.323],
        [-16.932,.343,.262],[-16.374,.29,.144],[-15.936,.197,.052],[-15.717,.084,.009]].map(([z,w,d])=>{
      const x=lerp(.628,.714,(z+18.731)/3.014);
      const host=stationBottomY(hull,x,z)!;
      return [z,w,host-d,host+.32*w+.019,s*x,.857] as Station;
    }),4);
    loft(pod,p.bare,rows,48);
    for(const z of [-18.373,-17.676,-16.697])hoop(pod,p.edge,station(rows,z),.005,-Math.PI,Math.PI,48);
    const front=station(rows,-18.052);
    const optic:V=[front[4],front[2]+.052,-18.049];
    bulb(pod,p.stain,optic,[.166,.143,.207],20);
    const lens:V=[optic[0],optic[1]-.018,optic[2]-.179];
    bulb(pod,p.dark,lens,[.122,.086,.049],18);
    const loop=Array.from({length:35},(_,i):V=>[lens[0]+.128*Math.cos(i*tau/34),lens[1]+.087*Math.sin(i*tau/34),lens[2]-.014]);
    line(pod,p.edge,loop,.008,8,1);
    const tab=wall(-16.432,-.452);
    box(cheek,p.stain,tab,[.052,.061,.124],.009);
    rod(cheek,p.rim,tab,[tab[0]+s*.165,tab[1]-.113,tab[2]-.094],.016,.012,12);
  }
}
