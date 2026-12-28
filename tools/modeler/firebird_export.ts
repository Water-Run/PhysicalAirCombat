// SPDX-License-Identifier: GPL-3.0-or-later
// Isolated reference export; the client registry remains a separate step.
import {bake} from "./export";
import {Firebird} from "./firebird";
import {FirebirdCockpit} from "./firebird_cockpit";
import {parked} from "./mechanics";

const machine=new Firebird();
const neutral=parked();
neutral.compression=[0,0,0];
machine.pose(neutral);
bake("J-10A",machine.root,machine.parts,machine.eye);
const cabin=new FirebirdCockpit(machine.finish);
bake("J-10A.pit",cabin.root,[],[0,0,0]);
