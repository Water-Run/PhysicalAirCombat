// SPDX-License-Identifier: GPL-3.0-or-later
// Hinged rear hoods on the single-seat Fulcrum, F-5A and F-20. Positions
// are body metres. The cockpit subtracts its own eye only at installation.
import * as T from "three";
import {bulb,color,group,line,mesh,quad,rod,sectionPoint,smooth,station,surface,type Paint,type Station,type V} from "./geometry";
import {smoothLoft} from "./sections";

export function crownProfile(profile:Station[]){
  const glass=smoothLoft(profile,7);
  const end=profile.at(-1)!;
  const joint=profile[5][0],aft=end[0]-.061;
  const hinge:V=[0,station(glass,aft)[3]+.004,aft+.012];
  const slice=(start:number,stop:number)=>[station(glass,start),
      ...glass.filter(row=>row[0]>start&&row[0]<stop),station(glass,stop)];
  const hood=slice(joint+.021,aft);
  return {glass,joint,hinge,hood,slice};
}

export function crownGlazing(parent:T.Group,frame:T.Group,profile:ReturnType<typeof crownProfile>,
                             clear:Paint,rim:Paint,steel:Paint,railStart=-Infinity){
  const {glass,joint,hinge,hood,slice}=profile;
  const nose=slice(glass[0][0],joint-.016);
  const black=color("#222629",.84,.093);
  const halfAngle=1.515;
  // The bottom corner starts to move at right angles to its radius from the
  // hinge. A split less inclined than that would catch the windscreen. The
  // margin equals the running clearance of the two flat hoods.
  const low=station(glass,joint),depth=low[3]-low[2];
  const steep=(hinge[1]-low[2])/(hinge[2]-joint)-.034;
  const curl=Math.max(0,steep-.326)/(2*depth);
  const point=(r:Station,t:number,lift=0):V=>{
    // Rake both faces of the split together. The bottom corners have
    // to pass the windscreen as they sweep forward and up.
    const [z,w,base,top]=r;
    const pt=sectionPoint([z,w+lift,2*base-top-lift,top+lift,0,.927],t);
    pt[2]+=((.326+curl*(top-pt[1]))*(top-pt[1])-.028)*smooth(1-Math.abs(z-joint)/.67);
    return pt;
  };
  const ring=(row:Station,k=0):V[]=>Array.from({length:49},(_,i)=>point(row,(i/24-1)*halfAngle,k));
  function panel(anchor:T.Group,mat:Paint,rows:Station[],lift:number|((r:Station)=>number)=0){
    const vertices:number[]=[],uv:number[]=[],indices:number[]=[];
    for(const [j,r] of rows.entries()){
      const hoop=ring(r,typeof lift==="number"?lift:lift(r));
      for(const [i,v] of hoop.entries()){
        vertices.push(...v);uv.push(j/(rows.length-1),1-i/48);
        if(i&&j){
          const n=j*hoop.length+i,b=n-hoop.length;
          indices.push(b-1,n-1,n,b-1,n,b);
        }
      }
    }
    return mesh(anchor,surface(vertices,uv,indices),mat);
  }
  const front=group(parent,"windscreen surround");
  const opening=group(frame,"moving bow");
  panel(front,clear,nose).renderOrder=5;
  panel(opening,clear,hood).renderOrder=6;
  // Return the pressure strip behind both adjacent pieces of glass.
  // A pair of circular gaskets alone leaves a slit along the crown.
  const fold=[joint-.044,joint-.029,joint-.012,joint+.009,joint+.046].map(z=>station(glass,z));
  panel(front,black,fold,r=>.007-.042*smooth((r[0]-joint+.044)/.032));
  for(const [anchor,a,b] of [[front,joint-.066,joint-.008],
                             [opening,joint+.012,joint+.035],
                             [opening,hood.at(-1)![0]-.063,hood.at(-1)![0]]] as const){
    const start=station(glass,a),end=station(glass,b);
    panel(anchor,rim,slice(a,b),.007);
    line(anchor,black,ring(start,.003),.006,8,1);
    line(anchor,black,ring(end,.004),.006,8,1);
    const centre=station(glass,(a+b)*.5);
    for(let i=-6;i<=6;++i)bulb(anchor,steel,point(centre,i*.231,.014),[.004,.004,.005],6);
  }
  // A pressure frame closes the spine under the trunnions. Its front
  // face retreats from the moving rim down to the shoulder on both sides.
  const bulkhead=group(parent,"rear pressure frame");
  const end=hood.at(-1)!;
  const fixed=ring(end).map(([x,y,z]):V=>[x*.983,y-.009,z+.033]);
  // A recessed return closes the full perimeter behind the removable
  // bow. The standing lip terminates inside the moving rim at lock.
  const forward=ring(end,-.026).map(([x,y,z]):V=>[x,y-.012,z-.014]);
  const sealReturn=black.clone();
  sealReturn.side=T.DoubleSide;
  for(let i=1;i<fixed.length;++i){
    quad(bulkhead,sealReturn,[forward[i-1],fixed[i-1],fixed[i],forward[i]]);
  }
  line(bulkhead,black,forward,.006,8,1);
  line(bulkhead,rim,fixed,.013,10,1);
  for(let i=1;i<fixed.length;++i){
    const a=fixed[i-1],b=fixed[i];
    quad(bulkhead,black,[a,b,[b[0],end[2]-.065,b[2]],[a[0],end[2]-.065,a[2]]]);
  }
  for(const side of [-1,1]){
    const stud=(x:number,y=0,z=0):V=>[side*x,hinge[1]+y,hinge[2]+z];
    rod(bulkhead,rim,stud(.051,-.037,.065),stud(.05,0),.016,.012,16);
    rod(bulkhead,steel,stud(.042),stud(.059),.011,.011,16);
    rod(frame,rim,stud(.012),stud(.041),.012,.012,16);

    const bottom=(r:Station,x:number,y:number):V=>{
      const p=point(r,side*halfAngle);
      return [p[0]+side*x,p[1]+y,p[2]];
    };
    // A rail that starts under the nose skin begins where it comes clear.
    const track=glass.filter(r=>r[0]>=railStart).map(([z,w,y]):V=>[side*w,y-.011,z]);
    line(parent,rim,track,.021,9,1);
    // Offset the gasket square to the rail. Straight sideways, it sank
    // into the rail where that swings in towards the nose.
    line(parent,black,track.map(([x,y,z],i):V=>{
      const a=track[Math.max(0,i-1)],b=track[Math.min(track.length-1,i+1)];
      const dx=b[0]-a[0],dz=b[2]-a[2],n=.014/Math.hypot(dx,dz);
      return [x+side*dz*n,y+.008,z-side*dx*n];
    }),.008,7,1);
    // The lower flange is a return on the inside of the fixed sill.
    // Leave running clearance on the outside and overlap the moving
    // skirt in side view, including at the highest part of the crown.
    const channel=slice(joint-.052,end[0]+.019);
    const lip=(r:Station,y:number):V=>[side*(r[1]-.019),r[2]+y,r[0]];
    for(let i=1;i<channel.length;i++){
      const a=channel[i-1],b=channel[i];
      const edge:[V,V,V,V]=[lip(a,-.018),lip(b,-.018),lip(b,.041),lip(a,.041)];
      if(side>0)edge.reverse();
      quad(parent,black,edge);
    }
    line(parent,black,channel.map(r=>lip(r,.041)),.0045,7,1);
    line(frame,black,hood.map(row=>bottom(row,.006,.007)),.009,8,1);
    for(let i=1;i<hood.length;++i){
      const a=hood[i-1],b=hood[i];
      const skirt:[V,V,V,V]=[bottom(a,.012,.004),bottom(b,.012,.004),
        bottom(b,.011,.043),bottom(a,.011,.043)];
      if(side>0)skirt.reverse();
      quad(frame,rim,skirt);
      if(i%4===0)bulb(frame,steel,bottom(a,.014,.022),[.004,.005,.005],6);
    }
  }
}
