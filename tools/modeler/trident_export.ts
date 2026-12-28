// SPDX-License-Identifier: GPL-3.0-or-later
import {bake} from "./export";
import {parked} from "./mechanics";
import {Trident} from "./trident";
const aircraft=new Trident();
const pose=parked();
pose.compression=[0,0,0];
aircraft.pose(pose);
bake("Trident-1E",aircraft.root,aircraft.parts,aircraft.eye);
