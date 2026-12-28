// SPDX-License-Identifier: GPL-3.0-or-later
import {bake} from "./export";
import {parked} from "./mechanics";
import {Tupolev} from "./tupolev";
const aircraft=new Tupolev();
const pose=parked();
pose.compression=[0,0,0];
aircraft.pose(pose);
bake("Tu-154",aircraft.root,aircraft.parts,aircraft.eye);
