// SPDX-License-Identifier: GPL-3.0-or-later
// Exterior-visible glazing and furnishings only. Door positions and the
// changing cabin window belt follow A340-300 side views. The 2-4-2 layout,
// window blanks, seats and flight deck fittings are representative fits.
import type * as T from "three";
import {box, bulb, clamp, color, group, hoop, line, loft, rod, sectionPoint, station, tau,
  type Station, type V} from "../geometry";
import {openWell} from "../bays";
import {harness} from "../harness";
import {glaze, type Window} from "../glazing";
import type {LinerMarks, Paints} from "../livery";

type Paint = Paints<"A340-313">;
const floor = (z: number) => .155 + .0075 * (z + 22);

function flightDeck(part: T.Group, p: Paint) {
  const deck = group(part, "flight deck");
  const fabric = color("#354354", .82, .04), uniform = color("#dadddf", .8, .02);
  const face = color("#a67552", .75, .02), headset = color("#23282d", .47, .12);
  box(deck, p.frame, [0, .095, -25.82], [1.72, .09, 2.97]);
  box(deck, p.frame, [0, 1.12, -24.55], [2.65, 2.02, .07]);
  box(deck, p.black, [0, .994, -26.7], [1.74, .108, .51], .027);
  box(deck, p.darkMetal, [0, .793, -26.61], [1.52, .34, .13]).rotation.x = -.2;
  box(deck, p.frame, [0, .506, -25.996], [.33, .628, 1.16]);
  for (const side of [-1, 1]) {
    const x = .53 * side, z = -25.98;
    const chair = group(deck, "crew seat", [x, 0, z]);
    box(chair, fabric, [0, .54, 0], [.49, .13, .48], .037);
    box(chair, fabric, [0, .98, .191], [.49, .87, .117], .036).rotation.x = .13;
    box(chair, fabric, [0, 1.40, .246], [.298, .23, .139], .044);
    const crew = group(deck, "crew member", [x, 1.357, z - .052]);
    const trunk = bulb(crew, uniform, [0, -.43, .043], [.199, .337, .139], 10);
    bulb(crew, face, [0, -.05, -.044], [.102, .143, .122], 12);
    bulb(crew, headset, [0, .007, -.019], [.105, .106, .119], 12);
    rod(crew, fabric, [-.043, -.191, -.084], [.017, -.486, -.101], .012, .031, 7);
    for (const s of [-1, 1]) {
      bulb(crew, headset, [.1 * s, -.048, -.029], [.026, .048, .047], 9);
      rod(crew, uniform, [s * .15, -.251, .032], [s * .211, -.48, -.049], .072, .055, 8);
      bulb(crew, uniform, [s * .15, -.251, .032], [.072, .072, .072], 10);
      bulb(crew, face, [s * .211, -.48, -.049], [.05, .05, .05], 10);
      rod(crew, face, [s * .211, -.48, -.049], [s * .20, -.542, -.312], .042, .03, 8);
    }
    harness(crew, trunk, [], {webbing: p.black, metal: p.darkMetal}, {back: .184, pan: -.752, half: .014});
    rod(crew, headset, [side * .118, -.05, -.05], [side * .056, -.109, -.192], .005, .005, 7);
    rod(deck, p.black, [side * .822, .635, -26.35], [side * .811, .89, -26.34], .032, .022, 9);
  }
}

export function buildCabin(parts: T.Group[], p: Paint, skins: T.Mesh[], hull: Station[],
  marks: LinerMarks, ground: number) {
  const windows: Window[] = [];
  const [keel, fore, tail] = parts, front = hull[36][0], aft = hull[45][0];
  const parent = (z: number) => z < front ? fore : z > aft ? tail : keel;
  const angle = (z: number, y: number) => {
    const r = station(hull, z);
    return Math.acos(clamp((2 * y - r[2] - r[3]) / (r[3] - r[2]), -1, 1));
  };
  const at = (z: number, y: number, s: number) => sectionPoint(station(hull,z), s * angle(z, y));
  const point = (distance: number) => marks.limits[0] + distance;
  const trim = color("#99a8b2", .42, .32);
  const cabinTrim = color("#677380", .42, .36);
  hoop(fore, trim, station(hull, point(1.035)), .009, -Math.PI, Math.PI, 48);
  for (const s of [-1,1]) {
    // Cut six separate panes in the actual loft. Keep a metal centre post
    // between the front windows, even at the nearly vertical crown.
    const pane = (outline: [number,number][]) => {
      windows.push({rim:.019, outline: outline.map(([d,h]) => {
        const z = point(d);
        return [z, s * (h > 0 ? angle(z, h - ground) : .032)];
      })});
    };
    pane([[1.19,0], [1.81,0], [2.21,6.37], [1.88,5.80]]);
    pane([[1.985,5.80], [2.345,6.37], [2.755,6.37], [2.815,5.80]]);
    pane([[2.94,5.80], [2.875,6.37], [3.245,6.35], [3.475,6.17], [3.475,5.80]]);
    const wiper = group(fore, "windshield wiper");
    const outside = (d: number, a: number): V => {
      const z = point(d), r = station(hull, z);
      return sectionPoint([z, r[1] + .012, r[2] - .012, r[3] + .012], s * a);
    };
    const joint = outside(1.113, .201);
    bulb(wiper, p.steel, joint, [.037,.03,.03], 10);
    rod(wiper, p.black, joint, outside(1.534,.457), .018, .012, 8);
    line(wiper, p.rubber, [outside(1.281,.126),outside(1.534,.457),outside(1.825,.779)], .013, 7, 4);
    const probes = group(fore, "air data probes");
    for (const [d,h] of [[2.16,.34], [2.61,-.05]]) {
      const seat = at(point(d), h, s);
      const elbow: V = [seat[0]+s*.133,h-.012,seat[2]-.035];
      bulb(probes,trim,seat,[.023,.042,.073],9);
      rod(probes,p.steel,seat,elbow,.025,.016,9);
      rod(probes,p.chrome,elbow,[elbow[0],h-.012,elbow[2]-.16],.015,.007,9);
    }
    const aperture = (z: number, y: number, w: number, h: number) => {
      const outline: [number,number][] = [];
      const rounded = (n: number) => Math.sign(n) * Math.pow(Math.abs(n), .71);
      for (let i = 0; i < 12; ++i) {
        const a = tau * i / 12, u = z + w * rounded(Math.cos(a));
        outline.push([u, s * angle(u, y + h * rounded(Math.sin(a)))]);
      }
      windows.push({outline, rim:w > .10 ? .011 : .008});
    };
    // Fitted spacing with blanks at service stations. Do not wrap the
    // cabin windows around the taper of the tail cone.
    for (const [a,b,n] of [[-22.06,front + .175,14], [-12.96,-12.36,2], [-10.25,3.11,25],
                          [3.65,5.81,5], [8.04,13.04,10], [14.06,19.0,10]]) {
      for (let i = 0; i < n; ++i) {
        const z = a + (b-a)*i/(n-1);
        aperture(z, floor(z) + 1.30, .118, .181);
      }
    }
    for (const [z0,z1,y0,y1] of marks.doors) {
      const z = (z0+z1)/2, y = (y0+y1)/2;
      const surround = group(parent(z), "door fittings");
      aperture(z, y + .182, .073, .081);
      const handle = at(z, y - .086, s);
      bulb(surround, p.frame, handle, [.022,.043,.101], 10);
      rod(surround, p.chrome, at(z-.12,y-.08,s), at(z+.048,y-.08,s), .012, .012, 9);
      const sill: V[] = [];
      for (let i = 0; i <= 6; ++i) sill.push(at(z0+(z1-z0)*i/6,y0+.016,s));
      line(surround, trim, sill, .015, 7, 2);
    }
  }
  for (const skin of skins) glaze(skin, group(skin.parent!, "window frames"), marks.limits, windows, p.glass, cabinTrim);
  // A second, thinner pane and a matte headliner keep the fuselage
  // paint and panel markings off the inside of the flight deck.
  const surround = group(fore, "flight deck lining");
  const shell = hull.filter(r => r[0] >= point(.79) && r[0] <= -24.28)
    .map(([z,w,lo,hi]) => [z,w-.032,lo+.032,hi-.032] as Station);
  const liner = loft(surround,p.frame,shell,48,[-Math.PI,Math.PI],[0,0,0],marks.limits);
  openWell(liner,[[-2.7,-2.7,-28.6],[2.7,.132,-24.0]]);
  const inner = p.glass.clone();
  inner.opacity = .24;
  inner.color.set("#2e4656");
  glaze(liner, surround, marks.limits, windows.filter(w=>w.outline[0][0] < -25), inner, p.frame);
  flightDeck(fore, p);
  // Keep the floor clear of the wheel box. Bins, seat rows and the central
  // aisle sections are attached to the fuselage segment they occupy.
  const fabric = color("#394d66", .86, .04);
  for (const [a,b] of [[-24.43,front], [front,aft], [aft,21.4]]) {
    const z = (a+b)*.5, owner = group(parent(z), "passenger cabin");
    // At the tapered ends, width at the section centre overestimates both
    // the space below the floor and clearance at the outboard bin corners.
    const halfWidth = (h: number) => Math.min(...[a,b].map(u => {
      const [,w,bottom,top] = station(hull,u);
      const v = (2*(floor(u)+h)-bottom-top)/(top-bottom);
      return w*Math.sqrt(Math.max(0,1-v*v))-.055;
    }));
    const width = halfWidth(-.08), top = Math.min(1.78,halfWidth(2.162));
    box(owner, p.frame, [0,floor(z)-.04,z], [2*width,.075,b-a]).rotation.x = -.0075;
    box(owner, p.strut, [0,floor(z)+2.12,z], [top*2,.081,b-a]).rotation.x = -.0075;
    for (const s of [-1,1])
      box(owner, p.strut, [s*(top-.19),floor(z)+1.985,z], [.38,.29,b-a], .022).rotation.x = -.0075;
    for (let i = 0; i < 52; ++i) {
      const row = -21.93 + i*.8;
      if (row < a || row >= b || marks.doors.some(([lo,hi]) => row > lo-.39 && row < hi+.39)) continue;
      const outer = Math.min(2.23,station(hull,row)[1]-.48);
      for (const s of [-1,1]) for (const x of [.242,.719,outer-.482,outer]) {
        box(owner, fabric, [s*x,floor(row)+.845,row+.172], [.436,.886,.111]).rotation.x = .112;
        box(owner, p.strut, [s*x,floor(row)+1.26,row+.21], [.329,.162,.12]);
        box(owner, fabric, [s*x,floor(row)+.446,row-.075], [.428,.097,.442]);
      }
    }
  }
}
