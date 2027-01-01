// SPDX-License-Identifier: GPL-3.0-or-later
// A local right-handed arm frame. Both blade endpoints and the clearing
// annulus are derived from the same three points on the windscreen.
import * as T from "three";
import {box,bulb,color,group,rod,type V,vec} from "./geometry";
const steel=color("#474c50",.361,.71),strip=color("#121719",.896,.058);

export function wiper(parent:T.Group,side:number,pivot:V,end:V,raised:V,angle:number){
  const origin=vec(pivot),axis=vec(end).sub(origin);
  const length=axis.length();
  axis.normalize();
  const normal=new T.Vector3().crossVectors(axis,vec(raised).sub(origin)).normalize();
  const across=new T.Vector3().crossVectors(normal,axis);
  const arm=group(parent,"windshield wiper",pivot);
  arm.quaternion.setFromRotationMatrix(new T.Matrix4().makeBasis(axis,across,normal));
  arm.userData.side=side;
  arm.userData.motion={swing:angle,min_radius:length*.197,max_radius:length};
  const front=side<0?1:-1;
  bulb(parent,steel,pivot,[.027,.027,.027],14);
  rod(arm,steel,[0,0,0],[.546*length,.016,front*.019],.012,.008,12);
  rod(arm,strip,[.545*length,.016,front*.019],[.626*length,0,front*.012],.011,.009,10);
  // The yoke runs along the back of the blade and holds it at both ends.
  for(const target of [.334,.813]){
    rod(arm,steel,[.625*length,.0,front*.012],[length*target,0,front*.0105],.005,.004,9);
    bulb(arm,steel,[length*target,0,front*.006],[.009,.01,.009],10);
  }
  box(arm,strip,[.5985*length,0,0],[length*.803,.014,.011],.003);
}
