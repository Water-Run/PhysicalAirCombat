// SPDX-License-Identifier: GPL-3.0-or-later
// Airbus A340-313 AI exterior from the A340-300 three-view drawing and public
// Airbus figures: length 63.69 m, span 60.30 m, height 17.0 m, four CFM56-5C4
// nacelles, wingtip fences, two flap panels and two ailerons per wing, five
// spoilers per wing, nose / wing-bogie / centreline landing gear.
// Coordinates: right / up / aft, origin near 5 % MAC; y = h - 4.72 m.
import * as T from "three";
import {backed, handed, loftSection, openSlot, openWell, sectionY, stationBottomY, wingBottomY} from "../bays";
import {batch, box, bulb, clamp, clearEnds, color, cove, disc, foil, group, hoop, lerp, line, loft, mesh, quad, rod,
  roundNose, sectionPoint, smooth, station, surface, tau, type Paint, type Rib, type Station, type V} from "../geometry";
import {Paints, type FleetMarks} from "../livery";
import {smoothLoft} from "../sections";
import {buildGear, gearPose, type GearSet} from "./gear";
import {buildWing, finWithRudder, makeParts, onWing, wingCarrier} from "./kit";
import {parked, type Animate, type JetPose} from "../mechanics";
import {ELEVATOR, RUDDER, slatEnd, trackFairing} from "../travel";
import {buildCabin} from "./A340-313.cabin";
import {fairingFinish, fairingUV, wellFinish} from "./A340-313.finish";
import gearData from "../../../data/gear/A340-313.json";
import fleet from "../../../data/fleet.json";
import rolls from "../../../data/ailerons.json";
import spoilers from "../../../data/spoilers.json";
import airframe from "../../../data/shells/A340-313.json";

const spec = fleet["A340-313"];
const plan = spec.plan.ribs as Rib[];
const GROUND = spec.contact_m[0];

// Fuselage stations [z, half width, bottom y, top y]; z = x_nose - 28.96 m.
const fuselage = airframe.barrel as Station[];
const hull = smoothLoft(fuselage, 3);
const limits: [number, number] = [fuselage[0][0], fuselage.at(-1)![0]];
// Return both ends of the belly fairing into the pressure shell. Ending the
// loft below the hull leaves an axial line of sight to the centre wheel well.
const fairing: Station[] = [
  [-9.76,.08,-2.08,-1.85,0,.97],[-8.6,.54,-2.42,-1.96,0,.85],[-7.6,2.1,-2.66,-1.75,0,.8],[-6.0,3.15,-2.84,-1.35,0,.7],
  [-4.0,3.62,-2.90,-1.02,0,.6],[-1.0,3.70,-2.90,-.86,0,.5],[4.0,3.70,-2.90,-.86,0,.5],
  [7.0,3.55,-2.86,-1.0,0,.6],[9.0,3.0,-2.72,-1.35,0,.75],[10.3,2.0,-2.5,-1.66,0,.85],[10.9,.8,-2.3,-1.65,0,.9],
  [12.14,.08,-1.79,-1.57,0,.97],
];
const belly = smoothLoft(fairing, 4);
// The wing skin continues inboard of the first registered rib so the root
// reaches the fuselage side; the registered plan itself is not changed.
const rootRib: Rib = [2.3, -5.627, 5.31, -.922, 1.374];
const wingRibs: Rib[] = [rootRib, ...plan];
const profile = (u: number) => 1.49 * Math.sqrt(u) - .63 * u - 1.758 * u * u + 1.421 * u ** 3 - .5075 * u ** 4;
function ribAt(x: number): Rib {
  let j = 0;
  while (j < wingRibs.length - 2 && wingRibs[j + 1][0] < x) ++j;
  const a = wingRibs[j], b = wingRibs[j + 1], u = clamp((x - a[0]) / (b[0] - a[0]));
  return a.map((v, k) => lerp(v, b[k], u)) as Rib;
}
const wingTopY = (x: number, z: number) => {
  const r = ribAt(Math.abs(x));
  return r[3] + r[4] * (profile(clamp((z - r[1]) / (r[2] - r[1]))) + .012);
};
const under = (x: number, z: number) => wingBottomY(wingRibs, Math.abs(x), z) ?? 1e9;
const fairBottom = (x: number, z: number) => stationBottomY(belly, x, z) ?? -2.9;
const hullBottom = (x: number, z: number) => stationBottomY(hull, x, z) ?? station(hull, z)[2];
type P2 = [number, number];
// The fairing skin and its liner share one facet count, so door rows can sit
// exactly on the skin facets.
const FAIR_STEPS = 96;
const fairCy = (z: number) => { const [, , lo, hi] = station(belly, z); return (lo + hi) / 2; };
/** Height of the fairing shoulder at |x|. */
const fairUp = (x: number, z: number) => {
  const [, w, lo, hi, , k] = station(belly, z);
  const u = Math.pow(Math.min(1, Math.abs(x) / w), 1 / k);
  return (lo + hi) / 2 + (hi - lo) / 2 * Math.pow(Math.sqrt(Math.max(0, 1 - u * u)), k);
};
/** Where the wing's lower surface meets the fairing shoulder. */
const junction = (z: number) => {
  let a = 2.6, b = 3.7;
  for (let i = 0; i < 40; ++i) { const m = (a + b) / 2; if (under(m, z) - fairUp(m, z) > 0) b = m; else a = m; }
  return (a + b) / 2;
};
/** The leg bay's slot starts 4 mm inside the bogie bay's slot. Both cuts meet on
 *  the junction curve, and a shared boundary leaves zero-width needles along it. */
const slotEdge = (z: number) => -junction(z) + .004;
/** Height of the big door's inner face over the fairing's lower surface. The bay
 *  walls stop above it, so a closed door does not swallow their lower edges. */
const overFair = (x: number, z: number) => {
  const slope = (fairBottom(x + .02, z) - fairBottom(x - .02, z)) / .04;
  return fairBottom(x, z) + .018 * Math.hypot(1, slope) + .01;
};
/** Height of the nose doors' inner faces over the fuselage's lower surface. The well
 *  walls stop above it, so a closed door does not swallow their lower edges. */
const overHull = (x: number, z: number) => {
  const slope = (hullBottom(x + .02, z) - hullBottom(x - .02, z)) / .04;
  const skin = sectionY(loftSection(hull,48,z,1),Math.abs(x),false);
  return skin + .018 * Math.hypot(1, slope) + .012;
};

/** Fold the nose opening back to the well liner. The small clearance
 *  either side of the moving panel then meets the actual skin flange. */
function noseSill(parent: T.Group, paint: Paint, side: number) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = [];
  const n = 48;
  for (let i = 0; i <= n; ++i) {
    const z = lerp(-25.65,-21.60,i/n);
    const y = sectionY(loftSection(hull,48,z,1),.85,false);
    // The lower lip joins the cut skin, then the web rises above the
    // thickness of the panel before folding in to the liner at x=.82.
    const row = [[.851,y], [.849,y+.029], [.844,y+.035], [.819,overHull(.819,z)]];
    for (let j = 0; j < row.length; ++j) {
      pos.push(side*row[j][0],row[j][1],z);
      uv.push(j/3,i/n);
      const k = i*4+j;
      if (i && j) {
        if (side>0) idx.push(k-5,k-1,k,k-5,k,k-4);
        else idx.push(k-5,k,k-1,k-5,k-4,k);
      }
    }
  }
  mesh(parent, surface(pos,uv,idx), paint);
}

// The exposed edges of the keel and wing cutouts fold back over the
// inner face of the door. A narrow rebate seats the closed panel without
// bridging across the volume swept by the tyres.
function doorStop(parent: T.Group, paint: Paint, row: (u: number) => [V,V], n = 18) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = [];
  for (let i=0; i<=n; ++i) {
    const [a,b] = row(i/n);
    pos.push(...a,...b); uv.push(i/n,0,i/n,1);
    const k = 2*i;
    if (i) {
      const ny = (pos[3*k+2]-pos[3*k-4])*(pos[3*k-3]-pos[3*k-6]) -
        (pos[3*k]-pos[3*k-6])*(pos[3*k-1]-pos[3*k-4]);
      if (ny<0) idx.push(k-2,k,k-1,k-1,k,k+1);
      else idx.push(k-2,k-1,k,k-1,k+1,k);
    }
  }
  mesh(parent,surface(pos,uv,idx),paint);
}
/** Half width of the fuselage at height y. */
const hullHalf = (y: number, z: number) => {
  const [, w, lo, hi] = station(hull, z);
  const cy = (lo + hi) / 2, ry = (hi - lo) / 2;
  return w * Math.sqrt(Math.max(0, 1 - ((y - cy) / ry) ** 2));
};
/** Height of the fuselage's lower side at half width |x|. */
const hullSideY = (x: number, z: number) => {
  const [, w, lo, hi] = station(hull, z);
  return (lo + hi) / 2 - (hi - lo) / 2 * Math.sqrt(Math.max(0, 1 - (Math.abs(x) / w) ** 2));
};
/** Where the wing root's upper surface leaves the fuselage side. */
const bodyJunction = (z: number) => {
  let a = 2.3, b = 2.9;
  for (let i = 0; i < 40; ++i) { const m = (a + b) / 2; if (m - hullHalf(wingTopY(m, z), z) > 0) b = m; else a = m; }
  return (a + b) / 2;
};
/** Top edge of the bogie bay in the fuselage side: as high as the wing root's upper
 *  surface allows, so the tyres and the torque links clear the skin edge while the leg
 *  swings in, without exposing the side above the root. The skin's own facets stand up to
 *  8 mm under the smooth section at the root, so the edge sits 12 mm below it: the
 *  fuselage skin then ends inside the wing box, behind the wing's own skin. */
const bayTop = (z: number) => Math.min(-.6, wingTopY(bodyJunction(z), z) - .012);
/** The inboard rear tyre's shoulder swings up to 21 mm outside the fuselage side line
 *  where the wing root's upper surface meets it (leg between 75 and 82 deg), and its
 *  tread passes 26 mm outboard of the wing skin's own inboard edge. The bay opening
 *  steps up over the tyre and the wing skin's edge steps outboard to the step wall, so
 *  the tyre swings through a real opening instead of through the skins. */
const TYRE_Z: [number, number] = [3.81, 4.36];
const TYRE_TOP = -.645, TYRE_LINER_TOP = -.62, TYRE_EDGE = 2.479;
// At 86 degrees the lower inside corner of the door still projects
// inboard. Size both keel openings from the same registered width as
// the moving leaves, allowing the full hub cap to pass at mid-travel.
const centerDoor = gearData.legs[3].door;
const centreHalf = centerDoor.width;
const centreFront = centerDoor.hinge[2] - .5 * centerDoor.length - .002;
const centreBack = centerDoor.hinge[2] + .5 * centerDoor.length + .002;
/** Outward normal of a polyline segment, chosen to point away from the section centre. */
const segNormal = (a: P2, b: P2, cy: number): P2 => {
  const tx = b[0] - a[0], ty = b[1] - a[1], n = Math.hypot(tx, ty) || 1;
  let nx = ty / n, ny = -tx / n;
  if (nx * (a[0] + b[0]) + ny * (a[1] + b[1] - 2 * cy) < 0) { nx = -nx; ny = -ny; }
  return [nx, ny];
};
/** Outward normal of the wing's lower surface in the section plane. */
const underNormal = (x: number, z: number): P2 => {
  const dx = (under(x + .02, z) - under(x - .02, z)) / .04, n = Math.hypot(dx, 1);
  return [dx / n, -1 / n];
};
// Selective bakes of other aircraft must not allocate this liner's atlases.
function makeCoats(){
  const shade=wellFinish(false), inward=shade.clone();
  inward.side=T.FrontSide;
  return {shade,inward,fairingPaint:fairingFinish(),doorLiner:wellFinish(true)};
}
let coatings:ReturnType<typeof makeCoats>|undefined;
function coats(){return coatings??=makeCoats();}

/** Turn a closed skin into an inward-facing liner. */
function flip(m: T.Mesh) {
  const g = m.geometry, idx = g.index!.array;
  for (let i = 0; i + 2 < idx.length; i += 3) { const t = idx[i + 1]; idx[i + 1] = idx[i + 2]; idx[i + 2] = t; }
  g.index!.needsUpdate = true;
  g.computeVertexNormals();
  return m;
}
/** Give the rib ends and the thin leading and trailing edge webs their
 *  own vertices. The curved skin must not inherit the normals of its
 *  end caps. Use each section's chord to orient the narrow closing faces. */
function skinNormals(skin: T.Mesh, vertical = false) {
  const g = skin.geometry, ix = g.index;
  if (!ix || g.type !== "BufferGeometry") return;
  const p = g.attributes.position, t = g.attributes.uv, src = ix.array;
  const pos = Array.from(p.array as ArrayLike<number>), uv = Array.from(t.array as ArrayLike<number>), idx: number[] = [];
  const caps = new Map<number, number>(), webs = new Map<number, number>();
  // foil() builds every rib at exactly one station. A steeply swept leading
  // edge or a winglet can also be almost normal to the span, but is skin.
  const span = (k: number) => vertical ? p.getY(k) : p.getX(k);
  const chord = new Map<number,P2>();
  for (let i = 0; i < p.count; ++i) {
    const at = span(i), z = p.getZ(i), range = chord.get(at);
    if (range) { range[0] = Math.min(range[0],z); range[1] = Math.max(range[1],z); }
    else chord.set(at,[z,z]);
  }
  for (let i = 0; i + 2 < src.length; i += 3) {
    const end = span(src[i]) === span(src[i + 1]) && span(src[i]) === span(src[i + 2]);
    let web = false, reverse = false;
    if (!end) for (let j = 0; j < 3; ++j) {
      const a = src[i+j], b = src[i+(j+1)%3], c = src[i+(j+2)%3];
      if (span(a) !== span(b) || p.getZ(a) !== p.getZ(b)) continue;
      const [le,te] = chord.get(span(a))!;
      const nz = (p.getX(b)-p.getX(a))*(p.getY(c)-p.getY(a)) - (p.getY(b)-p.getY(a))*(p.getX(c)-p.getX(a));
      web = true;
      reverse = nz*(p.getZ(a) - .5*(le+te)) < 0;
      break;
    }
    const copy = end ? caps : webs;
    for (let q = 0; q < 3; ++q) {
      const v = src[i + (reverse && q ? 3-q : q)];
      if (!end && !web) { idx.push(v); continue; }
      let k = copy.get(v);
      if (k === undefined) {
        k = pos.length / 3; copy.set(v, k);
        pos.push(p.getX(v), p.getY(v), p.getZ(v)); uv.push(t.getX(v), t.getY(v));
      }
      idx.push(k);
    }
  }
  const geo = new T.BufferGeometry();
  geo.setAttribute("position", new T.Float32BufferAttribute(pos, 3));
  geo.setAttribute("uv", new T.Float32BufferAttribute(uv, 2));
  geo.setIndex(idx);
  geo.computeVertexNormals();
  skin.geometry = geo;
  g.dispose();
}
/** Height of the wing's own skin as the built mesh has it, read from the skin's own
 *  triangles: upper for the roof of a well, lower for the floor of the wing box. Whatever
 *  hangs under the skin follows the kit's triangulation instead of a second copy of it:
 *  the smooth section stands up to a centimetre above the long facets, and a well's roof
 *  has to clear the facets, not the section. NaN where the skin has been cut away.
 *  Where two sheets overlap it gives the lower one, or with `over` the upper one: the lip
 *  of the wing over the nose of the flap. */
function skinSampler(part: T.Object3D, paint: T.Material, upper = true, over = false) {
  part.updateMatrixWorld(true);
  const up: number[][] = [];
  const v = [new T.Vector3(), new T.Vector3(), new T.Vector3()];
  part.traverse((o) => {
    if (!(o instanceof T.Mesh) || o.material !== paint) return;
    const g = o.geometry, p = g.attributes.position, ix = g.index, n = ix ? ix.count : p.count;
    for (let t = 0; t + 2 < n; t += 3) {
      for (let q = 0; q < 3; ++q) v[q].fromBufferAttribute(p, ix ? ix.getX(t + q) : t + q).applyMatrix4(o.matrixWorld);
      const [a, b, c] = v;
      const nx = (b.y - a.y) * (c.z - a.z) - (b.z - a.z) * (c.y - a.y);
      const ny = (b.z - a.z) * (c.x - a.x) - (b.x - a.x) * (c.z - a.z);
      const nz = (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x);
      if (Math.abs(ny) < .5 * Math.hypot(nx, ny, nz)) continue;
      // The upper skin lies above the rib's reference height, the lower skin below it.
      if (((a.y + b.y + c.y) / 3 < ribAt(Math.abs((a.x + b.x + c.x) / 3))[3]) === upper) continue;
      up.push([a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z]);
    }
  });
  return (x: number, z: number) => {
    let low = over ? -Infinity : Infinity;
    for (const t of up) {
      const [x0, y0, z0, x1, y1, z1, x2, y2, z2] = t;
      const d = (z1 - z2) * (x0 - x2) + (x2 - x1) * (z0 - z2);
      if (Math.abs(d) < 1e-12) continue;
      const w0 = ((z1 - z2) * (x - x2) + (x2 - x1) * (z - z2)) / d;
      const w1 = ((z2 - z0) * (x - x2) + (x0 - x2) * (z - z2)) / d;
      const w2 = 1 - w0 - w1;
      if (w0 < -1e-9 || w1 < -1e-9 || w2 < -1e-9) continue;
      low = (over ? Math.max : Math.min)(low, w0 * y0 + w1 * y1 + w2 * y2);
    }
    return Number.isFinite(low) ? low : NaN;
  };
}

/** The inboard rear tyre sweeps outside the intersection of the bare wing
 *  and barrel. Continue the exterior over the relief cut as a radiused
 *  wing-root fairing. Its width and run-out are fits, not Airbus dimensions.
 *  The inner lip returns into the hull and the outer lip into the actual
 *  wing facets. The open wheel well and the tyre remain below this skin. */
function rootFairing(part: T.Group, paint: Paint, side: number, upper: (x: number, z: number) => number) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = [];
  const nu = 12, nz = 40;
  const front = TYRE_Z[0] - .66, aft = TYRE_Z[1] + .62;
  for (let j = 0; j <= nz; ++j) {
    const z = lerp(front, aft, j / nz);
    const radius = smooth((z - front) / (TYRE_Z[0] - front)) * smooth((aft - z) / (aft - TYRE_Z[1]));
    const x = bodyJunction(z) - .008 * (1 - radius);
    const x0 = x + .086 * radius, x1 = x + .24 * radius;
    const y0 = hullSideY(x0, z) + .018, y1 = upper(side * x1, z) - .009;
    if (!Number.isFinite(y1)) throw new Error(`A340-313: unsupported root fairing at z ${z}`);
    const yc = wingTopY(x, z) + .023 * radius;
    for (let i = 0; i <= nu; ++i) {
      const t = i / nu, v = 1 - t;
      pos.push(side * (x0 * v * v + 2 * x * t * v + x1 * t * t), y0 * v * v + 2 * yc * t * v + y1 * t * t, z);
      // Follow the wing sheet across the span and chord so the curved
      // blend carries the same panel finish up to the fuselage.
      uv.push(lerp(x0, x1, t) / 28.6, .5 - z / 6);
      const k = j * (nu + 1) + i;
      if (i && j) {
        if (side > 0) idx.push(k - nu - 2, k - 1, k, k - nu - 2, k, k - nu - 1);
        else idx.push(k - nu - 2, k, k - 1, k - nu - 2, k - nu - 1, k);
      }
    }
  }
  mesh(group(part, "wing root fairing"), surface(pos, uv, idx), paint);
}
/** Clip only the rib ends to the bay box. Use their span station so the cut
 *  is independent of shading normals and leaves the swept skin intact. */
function openRibs(skin: T.Mesh, lo: V, hi: V) {
  skin.updateMatrix();
  const old = skin.geometry, geo = old.index ? old.toNonIndexed() : old.clone();
  geo.applyMatrix4(skin.matrix);
  geo.computeBoundingBox();
  const bb = geo.boundingBox!;
  if (bb.max.x < lo[0] || bb.min.x > hi[0] || bb.max.y < lo[1] || bb.min.y > hi[1] || bb.max.z < lo[2] || bb.min.z > hi[2]) { geo.dispose(); return; }
  const p = geo.attributes.position, nr = geo.attributes.normal, tx = geo.attributes.uv;
  const xyz: number[] = [], normal: number[] = [], uv: number[] = [];
  type P = number[];
  const vert = (i: number): P => [p.getX(i), p.getY(i), p.getZ(i), nr.getX(i), nr.getY(i), nr.getZ(i), tx.getX(i), tx.getY(i)];
  const add = (a: P, b: P, c: P) => {
    const ux = b[0] - a[0], uy = b[1] - a[1], uz = b[2] - a[2], vx = c[0] - a[0], vy = c[1] - a[1], vz = c[2] - a[2];
    if ((uy * vz - uz * vy) ** 2 + (uz * vx - ux * vz) ** 2 + (ux * vy - uy * vx) ** 2 < 1e-18) return;
    for (const o of [a, b, c]) { xyz.push(o[0], o[1], o[2]); normal.push(o[3], o[4], o[5]); uv.push(o[6], o[7]); }
  };
  const split = (poly: P[], axis: number, edge: number, dir: number) => {
    const inside: P[] = [], outside: P[] = [];
    for (let i = 0; i < poly.length; ++i) {
      const a = poly[i], b = poly[(i + 1) % poly.length], l = (a[axis] - edge) * dir, r = (b[axis] - edge) * dir;
      if (l >= 0) inside.push(a);
      if (l <= 0) outside.push(a);
      if ((l < 0 && r > 0) || (l > 0 && r < 0)) {
        const q = a.map((x, k) => x + (b[k] - x) * l / (l - r));
        q[axis] = edge; inside.push(q); outside.push(q);
      }
    }
    return { inside, outside };
  };
  for (let j = 0; j < p.count; j += 3) {
    let poly = [vert(j), vert(j + 1), vert(j + 2)];
    const a = poly[0], b = poly[1], c = poly[2];
    if (a[0] !== b[0] || a[0] !== c[0]) { add(a, b, c); continue; }
    for (let k = 0; k < 6 && poly.length > 2; ++k) {
      const dim = k >> 1, { outside, inside } = split(poly, dim, k & 1 ? hi[dim] : lo[dim], k & 1 ? -1 : 1);
      for (let i = 2; i < outside.length; ++i) add(outside[0], outside[i - 1], outside[i]);
      poly = inside;
    }
  }
  const result = new T.BufferGeometry();
  result.setAttribute("position", new T.Float32BufferAttribute(xyz, 3));
  result.setAttribute("normal", new T.Float32BufferAttribute(normal, 3));
  result.setAttribute("uv", new T.Float32BufferAttribute(uv, 2));
  result.normalizeNormals();
  result.applyMatrix4(skin.matrix.clone().invert());
  skin.geometry = result;
  geo.dispose();
}
/** openWell for an opening whose top edge follows a curve: the box cut is limited to
 *  y >= topAt(z), so a bay's upper edge can run just under the wing root. */
function openBay(skin: T.Mesh, lo: V, hi: V, topAt: (z: number) => number, lowerOnly = false) {
  skin.updateMatrix();
  const old = skin.geometry, geo = old.index ? old.toNonIndexed() : old.clone();
  geo.applyMatrix4(skin.matrix);
  const { position: v, normal: n, uv: t } = geo.attributes;
  const xyz: number[] = [], normal: number[] = [], uv: number[] = [];
  type Vertex = number[];
  const vertex = (i: number): Vertex => [v.getX(i), v.getY(i), v.getZ(i), n.getX(i), n.getY(i), n.getZ(i), t.getX(i), t.getY(i)];
  const add = (a: Vertex, b: Vertex, c: Vertex) => {
    const ab = new T.Vector3(b[0] - a[0], b[1] - a[1], b[2] - a[2]);
    const ac = new T.Vector3(c[0] - a[0], c[1] - a[1], c[2] - a[2]);
    if (ab.cross(ac).lengthSq() < 1e-18) return;
    for (const o of [a, b, c]) { xyz.push(o[0], o[1], o[2]); normal.push(o[3], o[4], o[5]); uv.push(o[6], o[7]); }
  };
  const split = (polygon: Vertex[], axis: number, edge: number, dir: number) => {
    const outside: Vertex[] = [], inside: Vertex[] = [];
    for (let i = 0; i < polygon.length; ++i) {
      const a = polygon[i], b = polygon[(i + 1) % polygon.length];
      const l = (a[axis] - edge) * dir, r = (b[axis] - edge) * dir;
      if (l >= 0) inside.push(a);
      if (l <= 0) outside.push(a);
      if ((l < 0 && r > 0) || (l > 0 && r < 0)) {
        const point = a.map((x, k) => x + (b[k] - x) * l / (l - r));
        point[axis] = edge; inside.push(point); outside.push(point);
      }
    }
    return { inside, outside };
  };
  /** Keep the part of a polygon where g >= 0. The sign change along an edge is
   *  bracketed by s and t. */
  const keepAbove = (polygon: Vertex[], g: (p: Vertex) => number) => {
    const keep: Vertex[] = [];
    for (let i = 0; i < polygon.length; ++i) {
      const a = polygon[i], b = polygon[(i + 1) % polygon.length];
      const la = g(a), lb = g(b);
      if (la >= 0) keep.push(a);
      if ((la < 0 && lb > 0) || (la > 0 && lb < 0)) {
        let s = 0, t = 1;
        for (let n = 0; n < 44; ++n) {
          const m = (s + t) / 2;
          if ((g(a.map((x, k) => x + (b[k] - x) * m)) < 0) === (la < 0)) s = m; else t = m;
        }
        keep.push(a.map((x, k) => x + (b[k] - x) * (s + t) / 2));
      }
    }
    return keep;
  };
  const above = (p: Vertex) => p[1] - topAt(p[2]);
  for (let j = 0; j < v.count; j += 3) {
    let poly = [vertex(j), vertex(j + 1), vertex(j + 2)];
    if (lowerOnly && (poly[0][4] + poly[1][4] + poly[2][4]) > .3) { add(poly[0], poly[1], poly[2]); continue; }
    if (lo.some((a, k) => poly.every((p) => p[k] <= a) || poly.every((p) => p[k] >= hi[k]))) { add(poly[0], poly[1], poly[2]); continue; }
    for (let k = 0; k < 6 && poly.length > 2; ++k) {
      const dim = k >> 1, { outside, inside } = split(poly, dim, k & 1 ? hi[dim] : lo[dim], k & 1 ? -1 : 1);
      for (let i = 2; i < outside.length; ++i) add(outside[0], outside[i - 1], outside[i]);
      poly = inside;
    }
    if (poly.length < 3) continue;
    const keep = keepAbove(poly, above);
    for (let i = 2; i < keep.length; ++i) add(keep[0], keep[i - 1], keep[i]);
  }
  const result = new T.BufferGeometry();
  result.setAttribute("position", new T.Float32BufferAttribute(xyz, 3));
  result.setAttribute("normal", new T.Float32BufferAttribute(normal, 3));
  result.setAttribute("uv", new T.Float32BufferAttribute(uv, 2));
  result.normalizeNormals();
  result.applyMatrix4(skin.matrix.clone().invert());
  skin.geometry = result;
  geo.dispose();
}
/** Vertical dark wall from the skin height y0 up to y1 along a plan line. */
function curtain(parent: T.Object3D, x0: number, z0: number, x1: number, z1: number,
  y0: (x: number, z: number) => number, y1: (x: number, z: number) => number, n = 10) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = [];
  for (let i = 0; i <= n; ++i) {
    const u = i / n, x = lerp(x0, x1, u), z = lerp(z0, z1, u);
    pos.push(x, y0(x, z), z, x, y1(x, z), z); uv.push(u, 0, u, 1);
    if (i) { const a = 2 * i; idx.push(a - 2, a, a - 1, a - 1, a, a + 1); }
  }
  mesh(parent, surface(pos, uv, idx), coats().shade);
}
/** A skin point with its outward normal and its step index along the section. */
type ArcPoint = [number, number, number, number, number];
/** A door row: outer skin points from the hinge edge to the free edge. */
interface DoorRow { z: number; pts: P2[]; nrm: P2[]; step: number[] }
interface DoorPanel { rows: DoorRow[]; paint: Paint; uv: (x: number, z: number, step: number) => P2; thickness?: number | number[]; gap?: number | number[] }
interface DoorSpec {
  leg: number; part: T.Group; leaf?: boolean; tau: number; flip?: boolean; side?: number;
  panels: DoorPanel[];
}
interface DoorNode { node: T.Group; leg: number; tau: number; leaf: boolean }

/** Skin facets of one half of a lofted section between two |x| stations, hinge side
 *  first. Points sit on the facets, so a closed panel lies a fixed gap outside the
 *  skin that openWell() actually cuts. */
function arcBetween(rows: Station[], steps: number, z: number, side: number, upper: boolean, xa: number, xb: number): ArcPoint[] {
  const poly = loftSection(rows, steps, z, side), mid = (poly.length - 1) >> 1, from = upper ? 0 : mid;
  const [, , lo, hi] = station(rows, z), cy = (lo + hi) / 2;
  const seg: P2[] = [];
  for (let i = 0; i + 1 < poly.length; ++i) seg.push(segNormal(poly[i], poly[i + 1], cy));
  const at = (f: number): ArcPoint => {
    const i = Math.min(Math.floor(f + 1e-9), poly.length - 2), t = f - i;
    let nx = seg[i][0], ny = seg[i][1];
    if (t <= 1e-9 && i > 0) { nx += seg[i - 1][0]; ny += seg[i - 1][1]; const n = Math.hypot(nx, ny) || 1; nx /= n; ny /= n; }
    return [lerp(poly[i][0], poly[i + 1][0], t), lerp(poly[i][1], poly[i + 1][1], t), nx, ny, f];
  };
  // The lower half runs inboard from the widest line and the upper half outboard
  // from the crown, so the bracket has to follow the direction of |x|. An x
  // beyond the widest half width then ends the run on the widest line.
  const solve = (x: number) => {
    let a = 0, b = mid;
    for (let k = 0; k < 44; ++k) { const m = (a + b) / 2; if ((Math.abs(at(from + m)[0]) > x) !== upper) a = m; else b = m; }
    return (a + b) / 2;
  };
  const fa = from + solve(xa), fb = from + solve(xb), dir = fa < fb ? 1 : -1;
  const out: ArcPoint[] = [at(fa)];
  for (let f = dir > 0 ? Math.floor(fa + 1e-9) + 1 : Math.ceil(fa - 1e-9) - 1; dir > 0 ? f < fb - 1e-9 : f > fb + 1e-9; f += dir) out.push(at(f));
  out.push(at(fb));
  return out;
}
/** Pad shorter runs with extra points inside their hinge segment, so every row
 *  carries the same point count and the hinge edge stays where it was. */
const padRuns = (runs: ArcPoint[][]): ArcPoint[][] => {
  const count = Math.max(...runs.map((run) => run.length));
  return runs.map((run) => {
    const extra = count - run.length;
    if (!extra) return run;
    const a = run[0], b = run[1], fill: ArcPoint[] = [];
    for (let i = 1; i <= extra; ++i) {
      const t = i / (extra + 1);
      fill.push([lerp(a[0], b[0], t), lerp(a[1], b[1], t), lerp(a[2], b[2], t), lerp(a[3], b[3], t), lerp(a[4], b[4], t)]);
    }
    return [a, ...fill, ...run.slice(1)];
  });
};
const toRows = (zs: number[], runs: ArcPoint[][]): DoorRow[] =>
  zs.map((z, j) => ({z, pts: runs[j].map((p) => [p[0], p[1]] as P2), nrm: runs[j].map((p) => [p[2], p[3]] as P2), step: runs[j].map((p) => p[4])}));

/** Door panel through section contours, expressed relative to the hinge midpoint.
 *  The outer face sits gap outside the skin, the inner face thickness inside it,
 *  and all four edges are closed. */
function skinPanel(parent: T.Object3D, outer: Paint, inner: Paint, pivot: V, rows: DoorRow[],
  uvAt: (x: number, z: number, step: number) => P2, thickness: number | number[] = .018, gap: number | number[] = .002) {
  const cols = rows[0].pts.length, nz = rows.length - 1;
  const per = (v: number | number[], i: number) => Array.isArray(v) ? v[i] : v;
  const oPos: number[] = [], oUv: number[] = [], oIdx: number[] = [];
  const iPos: number[] = [], iUv: number[] = [], iIdx: number[] = [];
  const gridO: V[][] = [], gridI: V[][] = [];
  for (let j = 0; j <= nz; ++j) {
    const r = rows[j], rowO: V[] = [], rowI: V[] = [];
    for (let i = 0; i < cols; ++i) {
      const [x, y] = r.pts[i], [nx, ny] = r.nrm[i], g = per(gap, i);
      // Recess the inner webs between the reinforced rim and pressed ribs.
      // Even the tallest rib stays inside the original door clearance.
      const rim = !i || i===cols-1 || !j || j===nz;
      const web = i===Math.round((cols-1)*.5) || j===Math.round(nz/3) || j===Math.round(nz*2/3);
      const t = per(thickness,i) * (rim||web||typeof thickness!=="number" ? 1 : .58);
      const po: V = [x + nx * g - pivot[0], y + ny * g - pivot[1], r.z - pivot[2]];
      // A bevel at both ends gives the inner rim space to turn about
      // a pitched shaft. Keep the outside lip on the full cutout.
      const bevel = (j === 0 ? 1 : j === nz ? -1 : 0) * t * .53;
      const pi: V = [x - nx * t - pivot[0], y - ny * t - pivot[1], r.z + bevel - pivot[2]];
      rowO.push(po); rowI.push(pi);
      oPos.push(...po); oUv.push(...uvAt(x, r.z, r.step[i]));
      iPos.push(...pi); iUv.push(i / (cols - 1), j / nz);
    }
    gridO.push(rowO); gridI.push(rowI);
  }
  // The outer face must look along its normal: t x z has to agree with n.
  let forward = true;
  for (let i = 0; i + 1 < cols; ++i) {
    const a = rows[0].pts[i], b = rows[0].pts[i + 1], n = rows[0].nrm[i];
    const tx = b[0] - a[0], ty = b[1] - a[1];
    if (tx * tx + ty * ty > 1e-12) { forward = (ty * n[0] - tx * n[1]) * (rows[1].z - rows[0].z) > 0; break; }
  }
  for (let j = 0; j < nz; ++j) for (let i = 0; i < cols - 1; ++i) {
    const a = j * cols + i, b = a + 1, c = a + cols + 1, d = a + cols;
    if (forward) { oIdx.push(a, b, c, a, c, d); iIdx.push(a, c, b, a, d, c); }
    else { oIdx.push(a, c, b, a, d, c); iIdx.push(a, b, c, a, c, d); }
  }
  const skirt = (a0: V, a1: V, b1: V, b0: V) => {
    const k = iPos.length / 3;
    iPos.push(...a0, ...a1, ...b1, ...b0);
    iUv.push(0, 0, 1, 0, 1, 1, 0, 1);
    // Share no vertices with the two faces. Opposite triangles on the
    // same skirt would cancel the normal at every rim vertex.
    if (forward) iIdx.push(k, k + 2, k + 1, k, k + 3, k + 2);
    else iIdx.push(k, k + 1, k + 2, k, k + 2, k + 3);
  };
  for (let i = 0; i < cols - 1; ++i) {
    skirt(gridO[0][i], gridO[0][i + 1], gridI[0][i + 1], gridI[0][i]);
    skirt(gridO[nz][i + 1], gridO[nz][i], gridI[nz][i], gridI[nz][i + 1]);
  }
  for (let j = 0; j < nz; ++j) {
    skirt(gridO[j + 1][0], gridO[j][0], gridI[j][0], gridI[j + 1][0]);
    skirt(gridO[j][cols - 1], gridO[j + 1][cols - 1], gridI[j + 1][cols - 1], gridI[j][cols - 1]);
  }
  mesh(parent, surface(oPos, oUv, oIdx), outer);
  mesh(parent, surface(iPos, iUv, iIdx), inner);
}
/** Inward-facing bay ceiling that follows the wing's upper surface. */
function ceiling(parent: T.Object3D, at: (x: number, z: number) => V, x0: number, x1: number, z0: number, z1: number, nu: number, nv: number) {
  const pos: number[] = [], uv: number[] = [], idx: number[] = [];
  for (let j = 0; j <= nv; ++j) for (let i = 0; i <= nu; ++i) {
    const q = at(lerp(x0, x1, i / nu), lerp(z0, z1, j / nv));
    pos.push(...q); uv.push(i / nu, j / nv);
  }
  const starboard = at(x1, 0)[0] > at(x0, 0)[0];
  for (let j = 0; j < nv; ++j) for (let i = 0; i < nu; ++i) {
    const k = j * (nu + 1) + i;
    if (starboard) idx.push(k, k + 1, k + nu + 2, k, k + nu + 2, k + nu + 1);
    else idx.push(k, k + nu + 2, k + 1, k, k + nu + 1, k + nu + 2);
  }
  mesh(parent, surface(pos, uv, idx), coats().inward);
}

/** Bogie bay door on the fairing's lower surface: hinged near the keel, free edge on the widest line. */
const bigRows = (side: number): DoorRow[] => {
  const zs = [1.302, 1.6, 2.0, 2.4, 2.8, 3.2, 3.6, 4.0, 4.4, 4.798];
  const runs = padRuns(zs.map((z) => {
    const run = arcBetween(belly, FAIR_STEPS, z, side, false, 1.052, 1e3);
    run[run.length - 1][1] = fairCy(z) - .002;
    return run;
  }));
  return toRows(zs, runs);
};
const TAB_Z = [2.404, 2.6, 2.8, 3.0, 3.2, 3.4, 3.6, 3.8, 4.0, 4.194];
// Stations of the wing strip, as fractions of the way from the junction to the leg door's edge.
const TAB_X = [0, .12, .32, .56, .8, .94, 1];
const TAB_EDGE = 3.708;
const tabWingAt = (z: number) => { const x0 = junction(z); return TAB_X.map((f) => lerp(x0, TAB_EDGE, f)); };
/** Shoulder tab of the bogie door: the fairing's side from the widest line up to the
 *  junction, where the leg swings in. The tab thins to nothing at the junction, and one
 *  more point carries its outer face down to the wing strip's, so the two panels close. */
const tabRows = (side: number): DoorRow[] => {
  const runs = TAB_Z.map((z) => {
    const run = arcBetween(belly, FAIR_STEPS, z, side, true, junction(z), 1e3).reverse();
    const a = run[run.length - 1], b = run[run.length - 2];
    // Where the fairing facet, offset by the tab's gap, meets the wing strip's outer face.
    const nx = Math.abs(a[2]), ny = a[3], px = Math.abs(a[0]) + .004 * nx, py = a[1] + .004 * ny;
    const len = Math.hypot(Math.abs(a[0]) - Math.abs(b[0]), a[1] - b[1]);
    const dx = (Math.abs(a[0]) - Math.abs(b[0])) / len, dy = (a[1] - b[1]) / len;
    const xs = tabWingAt(z), n0 = underNormal(xs[0], z), n1 = underNormal(xs[1], z);
    const ex = xs[1] + .002 * n1[0] - xs[0] - .002 * n0[0], ey = under(xs[1], z) + .002 * n1[1] - under(xs[0], z) - .002 * n0[1];
    const wx = px - xs[0] - .002 * n0[0], wy = py - under(xs[0], z) - .002 * n0[1];
    const s = clamp((wx * ey - wy * ex) / (dx * ey - dy * ex), 0, .05);
    return [...run, [side * (px - dx * s - .004 * nx), py - dy * s - .004 * ny, a[2], a[3], a[4]] as ArcPoint];
  });
  return toRows(TAB_Z, padRuns(runs));
};
/** Wing strip of the shoulder tab: the wing's lower surface from the junction out to the
 *  leg door's edge, which the leg swings down through. The strip's edge is joggled
 *  5 mm down: the leg door's hinge is far outboard, so the strip's edge closes on the
 *  door's free edge at about 1.4 m/rad while the two drop at nearly the same rate,
 *  and the lip has to start below the door's outer face to pass under it. */
const TAB_DROP = .005;
const tabWingRows = (side: number): DoorRow[] => TAB_Z.map((z) => {
  const xs = tabWingAt(z), n = xs.length;
  return {
    z,
    pts: xs.map((x, i) => [side * x, under(x, z) - (i >= n - 2 ? TAB_DROP : 0)] as P2),
    nrm: xs.map((x) => { const m = underNormal(x, z); return [side * m[0], m[1]] as P2; }),
    step: xs.map(() => 0),
  };
});
const tabEdge = (rows: DoorRow[]) => {
  const n = rows[0].pts.length;
  return {
    thickness: rows[0].pts.map((_, i) => i === n - 1 ? 0 : i === n - 2 ? .003 : i === n - 3 ? .01 : .018),
    gap: rows[0].pts.map((_, i) => i >= n - 2 ? .004 : .002),
  };
};
/** The strip's last two stations are a 2 mm lip whose inner face lies 1 mm below the
 *  leg door's outer face, so the door's free edge passes over it. */
const tabWingEdge = (rows: DoorRow[]) => {
  const n = rows[0].pts.length;
  return {
    thickness: rows[0].pts.map((_, i) => i >= n - 2 ? .002 : i === n - 3 ? .008 : .018),
    gap: rows[0].pts.map((_, i) => i >= n - 2 ? 0 : .002),
  };
};
/** Centreline gear doors on the flat keel of the fairing. */
const centreRows = (side: number): DoorRow[] => {
  const zs = Array.from({length:9}, (_, i) => lerp(centreFront+.002, centreBack-.002, i/8));
  return toRows(zs, padRuns(zs.map((z) => arcBetween(belly, FAIR_STEPS, z, side, false, centreHalf-.003, .002))));
};
/** Nose gear doors on the fuselage belly. */
const noseRows = (side: number, z0: number, z1: number): DoorRow[] => {
  const zs = [0, .2, .4, .6, .8, 1].map((t) => lerp(z0, z1, t));
  return toRows(zs, padRuns(zs.map((z) => arcBetween(hull, 48, z, side, false, .847, .002))));
};
const LEG_Z = [2.402, 2.6, 2.8, 3.0, 3.2, 3.4, 3.6, 3.8, 4.0, 4.198];
// The registered leg door is 2.42 m wide: from the hinge in to the fairing's side.
const LEG_X = [6.117, 5.9, 5.7, 5.5, 5.3, 5.1, 4.9, 4.7, 4.5, 4.3, 4.1, 3.9, 3.7];
/** Leg door: the wing's lower surface from the hinge in to the fairing's side. The door
 *  stops there so that it swings clear of the fairing; the shoulder stays skin. */
const legRows = (side: number): DoorRow[] => LEG_Z.map((z) => ({
  z,
  pts: LEG_X.map((x) => [side * x, under(x, z)] as P2),
  nrm: LEG_X.map((x) => { const n = underNormal(x, z); return [side * n[0], n[1]] as P2; }),
  step: LEG_X.map(() => 0),
}));

export const marks: FleetMarks = {
  swatch: "liner", body: "Lufthansa", fin: "D-AIGO", sub: "Airbus A340-300",
  liner: {
    limits,
    profile: fuselage.map(([z, , b, t]) => [z, (b + t) / 2, (t - b) / 2] as [number, number, number]),
    band: [-27.4, 33, .62, .86],
    doors: [[-23.94, -22.67, .01, 2.21], [-11.8, -10.55, .01, 2.21], [6.58, 7.44, .03, 2.34], [19.77, 21.04, .03, 2.34]],
    windows: [], // Real apertures and glazing replace painted windows.
    title: [-18.18, 2.12, 49],
  },
};

export class Model {
  readonly root = new T.Group();
  readonly eye: V = [0, spec.eye_m[2], spec.eye_m[0]];
  readonly parts: T.Group[];
  readonly paint = new Paints("A340-313", "strait", marks);
  readonly animate: Animate[] = [];
  readonly doors: DoorNode[] = [];
  readonly spoilers: T.Group[] = [];
  readonly fans: T.Group[] = [];
  readonly rudders: T.Group[] = [];
  readonly elevators: {node: T.Group; axis: T.Vector3}[] = [];
  constructor() {
    this.root.name = "A340-313";
    this.parts = makeParts(this.root);
    this.parts[35] = group(this.root, "center strut");
    this.fuselage();
    this.wings();
    this.engines();
    this.empennage();
    this.wells();
    this.gear();
    this.internals();
    batch(this.root);
    this.pose(bakePose());
  }
  pose(s: JetPose) {
    for (const f of this.animate) f(s);
    for (const d of this.doors) {
      const k = gearPose(gearData as unknown as GearSet, d.leg, s.gear);
      d.node.rotation.z = d.leaf ? d.tau * k.leaves : k.door;
    }
    for (const g of this.spoilers) g.rotation.x = -.935 * s.speedBrake;
    this.fans.forEach((fan, i) => { fan.rotation.z = s.time * s.power[Math.min(i, s.power.length - 1)] * 87; });
    for (const r of this.rudders) r.setRotationFromAxisAngle(new T.Vector3(...r.userData.axis), .35 * s.yaw);
    for (const e of this.elevators) e.node.setRotationFromAxisAngle(e.axis, -.3 * s.pitch);
  }

  fuselage() {
    const p = this.paint, [keel, fore, tail] = this.parts;
    const arc: [number, number] = [-Math.PI, Math.PI];
    const [front, rear] = airframe.seams.map(z => hull.findIndex(row => row[0] === z));
    if (front < 1 || rear <= front) throw new Error("A340-313 shell seam not on a hull station");
    const nose = loft(fore, p.body, hull.slice(0, front + 1), 48, arc, [0, 0, 0], limits);
    const mid = loft(keel, p.body, hull.slice(front, rear + 1), 48, arc, [0, 0, 0], limits);
    const aft = loft(tail, p.body, hull.slice(rear), 48, arc, [0, 0, 0], limits);
    openWell(nose, [[-.85, -2.6, -25.65], [.85, -.5, -21.6]], true);
    const sill = group(fore,"nose door sill");
    for (const side of [-1,1]) noseSill(sill,p.frame,side);
    // The bogie bay reaches as high as the wing root's upper surface allows, so the
    // tyres and the torque links clear the skin edge while the leg swings in.
    openBay(mid, [-3.45, -2.4, 1.3], [3.45, -.55, 4.8], bayTop, true);
    openWell(mid, [[-2.62, -.75, TYRE_Z[0]], [2.62, TYRE_TOP, TYRE_Z[1]]]);
    openWell(mid, [[-centreHalf, -2.4, 4.8], [centreHalf, -.8, centreBack]], true);
    const skin = loft(keel, coats().fairingPaint, belly, FAIR_STEPS, arc, [0, 0, 0], limits);
    for (const side of [-1, 1]) {
      // Bogie bay: the whole lower half up to the widest line, and the shoulder that hides inside the wing root.
      openWell(skin, handed(side, [1.05, -3, 1.3], [3.75, -1.88, 4.8]), true);
      openSlot(skin, handed(side, [.986, -1.89, 1.3], [3.75, -.6, 4.8]), side, junction);
      // The upper cut reaches inside the shoulder of the wider paired tyres.
      // Keep the external door line farther out on the lower fairing.
      openSlot(skin, handed(side, [3, -1.89, 2.4], [3.75, -.95, 4.2]), -side, slotEdge);
    }
    openWell(skin, [[-centreHalf, -3, centreFront], [centreHalf, -.2, centreBack]], true);
    // Use one projection for the fixed fairing, the belly doors and the
    // portions cut into the sides so the painted service seams meet.
    const pos = skin.geometry.attributes.position, uv = skin.geometry.attributes.uv;
    for(let k=0;k<pos.count;k++)uv.setXY(k,...fairingUV(pos.getX(k),pos.getZ(k)));
    const stops = group(keel,"keel door stops");
    const seal = (x: number,z: number): V => [x, fairBottom(x,z)+.022, z];
    for (const s of [-1,1]) {
      doorStop(stops,p.rubber,t => {
        const z = lerp(centreFront-.007,centreBack+.007,t);
        return [seal(s*(centreHalf-.023),z),seal(s*(centreHalf+.008),z)];
      });
      for (const z of [1.3,4.8]) {
        const run = arcBetween(belly,FAIR_STEPS,z,s,false,1.05,1e3);
        doorStop(stops,p.rubber,t => {
          const [x,y,nx,ny] = run[Math.round(t*(run.length-1))];
          return [[x-.025*nx,y-.025*ny,z-.016],[x-.025*nx,y-.025*ny,z+.016]];
        },run.length-1);
      }
    }
    for (const z of [centreFront,centreBack]) doorStop(stops,p.rubber,t => {
      const x = lerp(-centreHalf,centreHalf,t);
      return [seal(x,z-.02),seal(x,z+.02)];
    });
    rod(tail, p.darkMetal, [0, 3.355, 34.2], [0, 3.355, 34.32], .09, .07, 16);
    disc(tail, p.cavity, [0, 3.355, 34.325], .06, 16);
    buildCabin(this.parts, p, [nose, mid, aft], hull, marks.liner!, GROUND);
  }

  wings() {
    const p = this.paint;
    // Interrupt the slats over both fixed pylons. The other breaks are read
    // off Airbus figure 2-2-0-991-007-A01, to 0.1 m.
    const [inner, outer] = [spec.engines[0],spec.engines[2]].map(e => Math.abs(e.point[1]));
    const leading = [[spec.plan.slat_start_m, inner - .32], [inner + .32, 16.11], [16.128, outer - .32],
      [outer + .32, 22.57], [22.588, 25.73], [25.748, slatEnd("A340-313")]].map(([from,to]) => ({from,to}));
    buildWing(this.parts, p, {...spec.plan, ribs: plan}, {
      leading, leadingHinge: .14,
      // The two flaps meet at 9.22 m. All panels stand 0.1 m apart.
      flaps: [{from: spec.plan.flap_start_m, to: 9.17}, {from: 9.27, to: spec.plan.flap_end_m}],
      ailerons: rolls.types["A340-313"].segments.map(({span: [from, to]}, i) => ({from: i ? from + .1 : from, to})),
    }, {capTip: false, uvScale: 28.6, travel: "A340-313"});
    const tipRib = plan.at(-1)!;
    for (const side of [-1, 1]) {
      const root = this.parts[side < 0 ? 3 : 4], tip = this.parts[side < 0 ? 5 : 6];
      foil(root, p.wings[side < 0 ? 0 : 1], [rootRib, plan[0]], side, {uvScale: 28.6});
      for (const part of [root, tip]) for (const child of [...part.children]) {
        // The panels hang in hinge groups of their own; their rib faces blend the same way.
        if (child instanceof T.Group) { for (const m of child.children) if (m instanceof T.Mesh) skinNormals(m); continue; }
        if (!(child instanceof T.Mesh)) continue;
        skinNormals(child);
        // Bogie bay: the wing root's lower surface opens into the fairing, never past its shoulder.
        openWell(child, handed(side, [2.29, -2.2, 1.3], [2.75, -.3, 4.8]), true);
        // Leg bay under the leg door and its shoulder tab, from the hinge in to the wing root.
        openWell(child, handed(side, [2.75, -1.6, 2.4], [6.12, 1, 4.2]), true);
        // The retracted tyres stand a little above the root's upper surface, still inside the fuselage.
        // The skin's inboard edge stays 16 mm inside the fuselage's side line: the 48-sided skin
        // stands up to 6 mm inside its section, so the edge is always behind it and the two skins
        // never part into a slot.
        openSlot(child, handed(side, [2.3, -.83, 1.3], [2.6, 0, 4.8]), side, (z) => Math.min(2.47, bodyJunction(z) - .016));
        // Continue the opening past the rear tyre shoulder and the inner liner.
        openWell(child, handed(side, [2.3, -.83, TYRE_Z[0]], [TYRE_EDGE, 0, TYRE_Z[1]]));
        // The rib faces that close the wing segments stand inside the leg bay.
        const [ribLo, ribHi] = handed(side, [4.4, -2.2, 2.2], [4.7, 1.2, 4.2]);
        openRibs(child, ribLo, ribHi);
        // So do the ribs at the wing root, which the retracted leg and its tyres pass through.
        const [joinLo, joinHi] = handed(side, [2.8, -2.2, 2.2], [2.84, 1.2, 4.2]);
        openRibs(child, joinLo, joinHi);
        const [rootLo, rootHi] = handed(side, [2.28, -2.2, 1.3], [2.34, 1.2, 4.8]);
        openRibs(child, rootLo, rootHi);
      }
      const upper = skinSampler(root, p.wings[side < 0 ? 0 : 1]);
      rootFairing(root, p.wings[side < 0 ? 0 : 1].clone(), side, upper);
      doorStop(group(root,"strut door stop"),p.rubber,t => {
        const z = lerp(2.39,4.21,t);
        return [[side*6.101,under(6.101,z)+.024,z],[side*6.13,under(6.13,z)+.024,z]];
      });
      // Spoilers rotate about a straight hinge in a wing-mounted frame. They lie on the
      // outermost skin, over the lip as well.
      const outer = skinSampler(root, p.wings[side < 0 ? 0 : 1], true, true);
      for (const {span: [from, to], chord: [front]} of spoilers.types["A340-313"].panels) {
        const a = from + .01, b = to - .01;
        const at = (x: number, f: number): V => {
          const r = ribAt(x), z = lerp(r[1], r[2], f);
          const y = outer(side * x, z);
          if (!Number.isFinite(y)) throw new Error(`A340-313: unsupported spoiler at x ${x}, z ${z}`);
          return [side * x, y + (a < 13 ? .005 : .006), z];
        };
        const P0 = at(a, front), P1 = at(b, front);
        const nu = 10, nv = 4, pos: number[] = [], uv: number[] = [], idx: number[] = [];
        let rise = 0;
        for (let i = 1; i < nu; ++i) {
          const u = i / nu;
          rise = Math.max(rise, at(lerp(a, b, u), front)[1] - lerp(P0[1], P1[1], u));
        }
        P0[1] += rise; P1[1] += rise;
        // rig.gd writes rotation.x on the panel, so it sits under a static frame along the hinge line.
        const ex = new T.Vector3(P1[0] - P0[0], P1[1] - P0[1], P1[2] - P0[2]).normalize();
        if (ex.x < 0) ex.negate();
        const ez = new T.Vector3().crossVectors(ex, new T.Vector3(0, 1, 0)).normalize();
        const ey = new T.Vector3().crossVectors(ez, ex).normalize();
        const basis = new T.Matrix4().makeBasis(ex, ey, ez);
        const frame = onWing(wingCarrier(this.parts, side, (a + b) / 2), "spoiler frame", P0);
        frame.quaternion.setFromRotationMatrix(basis);
        const g = group(frame, "dorsal brake");
        // Both frames have a positive X axis. rig.gd multiplies deflection by
        // side, so a part-derived negative sign would drive the port panel down.
        g.userData.side = 1;
        const inv = basis.clone().transpose();
        for (let j = 0; j <= nv; ++j) for (let i = 0; i <= nu; ++i) {
          const x = lerp(a, b, i / nu), q = at(x, lerp(front, .775, j / nv));
          if (!j) { q[1] = lerp(P0[1], P1[1], i / nu); q[2] = lerp(P0[2], P1[2], i / nu); }
          const v = new T.Vector3(q[0] - P0[0], q[1] - P0[1], q[2] - P0[2]).applyMatrix4(inv);
          pos.push(v.x, v.y, v.z); uv.push(i / nu, j / nv);
        }
        for (let j = 0; j < nv; ++j) for (let i = 0; i < nu; ++i) {
          const k = j * (nu + 1) + i;
          if (side < 0) idx.push(k, k + 1, k + nu + 2, k, k + nu + 2, k + nu + 1);
          else idx.push(k, k + nu + 2, k + 1, k, k + nu + 1, k + nu + 2);
        }
        // The trailing edge lies on the flap, so the panel tapers to a wedge.
        // The outer tank reaches up to the skin there and leaves the outer
        // panels no more than a thin plate.
        const reach = new T.Vector3(...at(a, .775)).sub(new T.Vector3(...P0)).applyMatrix4(inv).z;
        backed(mesh(g, surface(pos, uv, idx), p.plain), p.frame, v => a < 13 ? lerp(.012, .003, clamp(1.6 * v.z / reach)) : .002);
        this.spoilers.push(g);
      }
      // Flap track fairings: long canoes whose tails reach well past the trailing edge.
      // The figure gives the first four. It has the fifth at 19.63 m, half of it under the
      // fixed wing beyond the flap. The one drawn turns with the flap and keeps inside its end.
      for (const fx of [7.46, 10.88, 14.25, 17.65, spec.plan.flap_end_m - .25]) {
        const r = ribAt(fx), z = lerp(r[1], r[2], spec.plan.hinge), at: V = [side * fx, under(fx, z), z];
        const carrier = wingCarrier(this.parts, side, fx);
        const holder = onWing(carrier, "flap actuator", at), aft = group(carrier, "flap", at);
        aft.userData.hinge = spec.plan.hinge; aft.userData.side = side;
        trackFairing(holder, aft, [p.belly, p.belly], {id: "A340-313", ribs: plan, hinge: spec.plan.hinge, side, at,
          skins: carrier.children.filter((c): c is T.Mesh => c instanceof T.Mesh),
          front: lerp(r[1], r[2], spec.plan.hinge) - lerp(r[1], r[2], .52), tail: 1.25, depth: .36, width: .24});
      }
      // Wingtip fence: one blade through the tip, the upper half canted outboard to the full span.
      const pos: V = [side * tipRib[0], tipRib[3], 0];
      const fence = onWing(tip, "tip", pos);
      const tipWidth = .06, tipCentre = 30.15 - tipWidth * (profile(.3) + .012);
      const blade = foil(fence, p.stripe, [[tipRib[3] - .62, 11.35, 13.25, 29.12, tipWidth], [tipRib[3], tipRib[1], tipRib[2], 28.48, tipRib[4]],
        [tipRib[3] + 1.354, 12.99, 13.87, tipCentre, tipWidth]], side, {vertical: true, pivot: pos, uvScale: 2.5});
      skinNormals(blade, true);
      bulb(fence, side < 0 ? p.port : p.starboard, [side * .15, .02, 10.5], [.07, .06, .14], 10).userData.live = true;
    }
  }

  engines() {
    const p = this.paint;
    const pods = [this.parts[7], this.parts[8], this.parts[16], this.parts[17]];
    // CFM56-5C: 72.3 in fan, 36 mid-span shrouded blades, single mixed
    // exhaust (NIST publication 822001, CFM56-5C basic engine training).
    // Cowl, duct, spinner and lobe contours are fitted to photographs.
    const fanRadius = 72.3 * .0254 / 2;
    const titanium = color("#747e89", .33, .69), graphite = color("#222a35", .42, .45);
    const cowl = [...airframe.fan, ...airframe.fanTail] as [number, number, number, number][];
    spec.engines.forEach((engine, i) => {
      const [z0, x, y0] = engine.point;
      const r = ribAt(Math.abs(x)), zA = z0 + 1.0, zB = z0 + 5.4;
      // Put the bearing halfway along the pylon's actual overlap with
      // the wing, not at the intake ahead of the leading edge. Rigid
      // motion comes from the rails; local damage still belongs to this
      // engine's own structural part and travels with the suspension.
      const zMount = (Math.max(zA,r[1]) + Math.min(zB,r[2])) / 2;
      const yMount = under(x,zMount);
      const carrier = onWing(pods[i],"engine suspension",[x,yMount,zMount]);
      const pod = group(carrier,"nacelle datum",[-x,-yMount,-zMount]);
      const rows = (list: [number, number, number, number][]) => list.map(([dz, w, b, t]) => [z0 + dz, w, y0 + b, y0 + t, x] as Station);
      const shell = rows(cowl), profile = smoothLoft(shell, 3);
      const casing = group(pod, "fan cowl");
      loft(casing, p.chrome, profile.slice(0,10), 64);
      loft(casing, p.plain, profile.slice(9,-3), 64);
      loft(casing, p.heat, profile.slice(-4), 64);
      const inlet = rows([cowl[0], [-1.91,.987,-.994,.991], [-1.845,.964,-.972,.969],
        [-1.74,.951,-.956,.953], [-1.51,.935,-.936,.935], [-1.16,.93,-.93,.93], [-.674,.93,-.93,.93]]);
      flip(loft(casing, p.chrome, inlet.slice(0,4), 64));
      flip(loft(casing, graphite, inlet.slice(3), 64));
      disc(casing, p.cavity, [x,y0,z0-.677], .932, 64).rotation.y = Math.PI;
      for (const dz of [-1.71, -.7, .84, 1.61, 3.62])
        hoop(casing, titanium, station(profile,z0+dz), .006, -Math.PI, Math.PI, 64);
      for (const a of [1.54, 3.03, 4.74])
        line(casing,titanium,profile.slice(9,-3).map(r=>sectionPoint(r,a)),.005,5,1);
      for (const s of [-1,1]) for (const dz of [-.61, -.21, .19, .59])
        bulb(casing,p.steel,sectionPoint(station(profile,z0+dz),s*2.29),[.034,.025,.076],8);
      const fan = group(pod, "front fan", [x, y0, z0 - .9]);
      fan.userData.engine = i; fan.userData.side = 1;
      const cone = smoothLoft([[-.556,.01,-.01,.01], [-.51,.102,-.102,.102], [-.35,.21,-.21,.21],
        [-.13,.284,-.284,.284], [0,.309,-.309,.309], [.12,.312,-.312,.312]],3);
      loft(fan, graphite, cone, 48);
      rod(fan, titanium, [0,0,.08], [0,0,.19], .312,.313,48);
      line(fan,p.strut,Array.from({length:52},(_,k)=>sectionPoint(station(cone,-.552+.47*k/51),tau*k/40)),.01,6,1);
      for (let k = 0; k < 36; ++k) {
        const vertices: number[] = [], uv: number[] = [], idx: number[] = [], edge: V[] = [];
        for (let j = 0; j <= 8; ++j) for (let col = 0; col <= 4; ++col) {
          const t = j/8, u = col/4, r = lerp(.289, fanRadius, t);
          const a = tau*k/36 + .123*t - .157*t*t + (.153+.038*t)*(u-.5) + .021*Math.sin(Math.PI*u);
          const q: V = [Math.cos(a)*r,Math.sin(a)*r,(u-.5)*(.255-.132*t)+.028*t*t-.021*Math.sin(Math.PI*u)];
          vertices.push(...q); uv.push(u,t);
          if (!col) edge.push(q);
          const v = 5*j + col;
          if (j && col) idx.push(v-6,v-5,v,v-6,v,v-1);
        }
        mesh(fan, surface(vertices,uv,idx), titanium);
        line(fan, p.chrome, edge, .003, 5, 1);
      }
      rod(fan, graphite, [0,0,-.024],[0,0,.017],.608,.609,72,true);
      this.fans.push(fan);
      // The bypass stream and core meet inside the nozzle. Close the
      // annulus at the lip and keep the centrebody inside the cowl.
      const pipe = group(pod, "mixed exhaust");
      const throat = rows([[2.10,.764,-.764,.764],[2.75,.774,-.774,.774],
        [3.69,.779,-.779,.779],[3.745,.791,-.79,.787],cowl.at(-1)!]);
      flip(loft(pipe, p.heat, throat, 64));
      disc(pipe, p.cavity, [x, y0, z0+2.11], .77, 64);
      const mix: number[] = [], st: number[] = [], tr: number[] = [];
      for (let j = 0; j <= 4; ++j) for (let k = 0; k <= 96; ++k) {
        const a = tau*k/96, t = j/4, r = .494 + .069*t*t*Math.cos(12*a);
        mix.push(x + r*Math.cos(a), y0 + r*Math.sin(a), z0+2.10+.83*t);
        st.push(k/96,t);
        const v = j*97+k;
        if (j && k) tr.push(v-98,v-97,v,v-98,v,v-1);
      }
      mesh(pipe, surface(mix,st,tr), titanium);
      rod(pipe, graphite, [x,y0,z0+2.109],[x,y0,z0+2.733],.32,.263,40,true);
      rod(pipe, p.heat, [x,y0,z0+2.733],[x,y0,z0+3.344],.263,.034,40);
      // Pylon: a thin slab from the nacelle crown up into the wing's lower surface.
      const topAt = (z: number) => z >= r[1] ? under(x, z) + .05 : lerp(y0 + 1.07, under(x, r[1] + .02) + .03, (z - zA) / (r[1] - zA));
      const slab: Station[] = [];
      for (let k = 0; k <= 10; ++k) {
        const z = lerp(zA, zB, k / 10), dz = z - z0;
        // Keep the foot in the structural annulus. The cowl is only a
        // few centimetres deep over the common outlet at the aft end.
        const crown = Math.max(station(profile,z)[3]-.058, station(throat.slice(0,-1),z)[3]+.014);
        const t = topAt(z), b = dz <= 3.7 ? crown : lerp(crown, t - .04, (dz - 3.7) / 1.7);
        slab.push([z, .22 * (k === 0 || k === 10 ? .5 : 1), b, t, x, .5]);
      }
      loft(pod, p.plain, slab, 12);
      const core = group(pod, "engine core");
      core.userData.internals = true;
      // The turbine case terminates ahead of the mixer bulkhead. Only
      // its smaller shaft continues into the exhaust centrebody.
      rod(core, p.frame, [x, y0, z0 - .6], [x, y0, z0 + 2.07], .5, .42, 18);
      rod(core, p.heat, [x, y0, z0 + 2.07], [x, y0, z0 + 2.73], .29, .25, 18);
    });
  }

  empennage() {
    const p = this.paint, fin = this.parts[11];
    const rows = airframe.fin as Rib[];
    this.rudders.push(finWithRudder(fin, p.fins[0], p.fins[0], rows, airframe.rudder[0], airframe.rudder[1], airframe.rudder[2], RUDDER));
    foil(fin, p.fins[0], [[3.70, 21.60, 27.0, 0, .10], [4.10, 22.90, 27.0, 0, .14], [4.60, 24.00, 27.0, 0, .18],
      [5.30, 24.78, 27.0, 0, .22]], 1, {vertical: true, uvScale: 2.5});
    // Map both sides of the moving rudder and fixed fin in metres
    // across one continuous registration chart, including the root fillet.
    fin.updateMatrixWorld(true);
    const inverse=fin.matrixWorld.clone().invert();
    fin.traverse(node=>{
      if(!(node instanceof T.Mesh)||node.material!==p.fins[0])return;
      const local=inverse.clone().multiply(node.matrixWorld);
      const pts=node.geometry.getAttribute("position"),uv=node.geometry.getAttribute("uv"),q=new T.Vector3();
      for(let i=0;i<pts.count;i++){
        q.fromBufferAttribute(pts,i).applyMatrix4(local);
        uv.setXY(i,(q.z-21)/15.,(q.y-3)/10.);
      }
    });
    // Anti-collision beacons live on the fin part so the rig binds them as beacons.
    bulb(fin, p.port, [0, 3.66, 6], [.08, .09, .14], 10).userData.live = true;
    bulb(fin, p.port, [0, -2.93, -2], [.08, .09, .14], 10).userData.live = true;
    const tail = airframe.tailplane as Rib[];
    const [x0, y0, z0] = airframe.tailPin;
    // The shaft is given in metres, so the fraction itself is not used.
    const ELEVATOR_LINE = .7;
    const hinge = (r: Rib): V => [y0 + (r[0] - x0) * airframe.tailSlope, r[0], z0 + (r[0] - x0) * airframe.elevatorSweep];
    for (const side of [-1, 1]) {
      const part = this.parts[side < 0 ? 9 : 10];
      const a = hinge(tail[0]), b = hinge(tail[2]), pivot: V = [side * a[1], a[0], a[2]];
      foil(part, p.tail, tail, side, {axis: [a, b], rearJoint: cove(ELEVATOR_LINE, ELEVATOR, ELEVATOR), uvScale: 9.53});
      const stab = group(part, "stabilator", pivot);
      foil(stab, p.tail, clearEnds(tail), side, {axis: [a, b], moving: true, frontJoint: roundNose(ELEVATOR_LINE, ELEVATOR), pivot, uvScale: 9.53});
      // The rig turns both elevators about an axis whose x component is positive.
      const axis = new T.Vector3(side * (b[1] - a[1]), b[0] - a[0], b[2] - a[2]).normalize();
      if (axis.x < 0) axis.negate();
      stab.userData.axis = axis.toArray();
      // The fixed skin and elevator share the same flexible carrier.
      const shaft = group(part, "elevator journal");
      rod(shaft, p.frame, pivot, [side * b[1], b[0], b[2]], .029, .022, 14);
      this.elevators.push({node: stab, axis});
    }
    // The rib faces at the ends of the tail's foils blend into the skin normals the same way.
    for (const index of [9, 10]) this.parts[index].traverse((o) => { if (o instanceof T.Mesh && o.material === p.tail) skinNormals(o); });
    this.parts[11].traverse((o) => { if (o instanceof T.Mesh && o.material === p.fins[0]) skinNormals(o, true); });
  }

  wells() {
    const {shade,inward}=coats();
    const g = group(this.parts[0], "wheel wells");
    // Roof of the wing box: 5 mm under the wing's own upper skin, each side read from its own.
    const skins = [-1, 1].map((s) => skinSampler(this.parts[s < 0 ? 3 : 4], this.paint.wings[s < 0 ? 0 : 1]));
    const floors = [-1, 1].map((s) => skinSampler(this.parts[s < 0 ? 3 : 4], this.paint.wings[s < 0 ? 0 : 1], false));
    const top = (x: number, z: number) => {
      const y = skins[x < 0 ? 0 : 1](x, z);
      if (!Number.isFinite(y)) throw new Error(`A340-313: no upper wing skin under x ${x}, z ${z}`);
      return y - .005;
    };
    /** Floor of the wing box: the wing's own lower skin, or the smooth section where the skin
     *  is cut away. A wall that stands on the floor stays inside the box, above the skin. */
    const floor = (x: number, z: number) => {
      const y = floors[x < 0 ? 0 : 1](x, z);
      return Number.isFinite(y) ? y : under(Math.abs(x), z) + .02;
    };
    const over = (x: number, z: number) => under(x, z) + .02;
    // Inward-facing liners of both skins, opened exactly where the skins are.
    const hullIn = flip(loft(g, inward, hull.filter((r) => r[0] >= 1 && r[0] <= 7.8)
      .map((r) => [r[0], r[1] - .012, r[2] + .012, r[3] - .012] as Station), 48));
    openWell(hullIn, [[-3, .1, .9], [3, 4.1, 8]]);
    openBay(hullIn, [-3.45, -2.4, 1.3], [3.45, -.55, 4.8], bayTop);
    openWell(hullIn, [[-2.62, -.75, TYRE_Z[0]], [2.62, TYRE_LINER_TOP, TYRE_Z[1]]]);
    openWell(hullIn, [[-centreHalf, -2.4, 4.8], [centreHalf, -.8, centreBack]]);
    const fairIn = flip(loft(g, inward, belly.filter((r) => r[0] >= 0 && r[0] <= 5.5)
      .map((r) => [r[0], r[1] - .015, r[2] + .015, r[3] - .015, r[4] ?? 0, r[5] ?? 1] as Station), FAIR_STEPS));
    for (const side of [-1, 1]) {
      openWell(fairIn, handed(side, [1.05, -3, 1.3], [3.75, -1.88, 4.8]));
      openSlot(fairIn, handed(side, [.986, -1.89, 1.3], [3.75, -.6, 4.8]), side, junction);
      openSlot(fairIn, handed(side, [3, -1.89, 2.4], [3.75, -.95, 4.2]), -side, slotEdge);
    }
    openWell(fairIn, [[-centreHalf, -3, centreFront], [centreHalf, -.2, centreBack]]);
    // Centreline bay.
    // The doors' rims overlap these walls, so the walls stop above the closed doors.
    const wall = centreHalf - .03, lip = centreFront+.03, rear = centreBack-.03;
    for (const s of [-1, 1]) curtain(g, s * wall, lip, s * wall, rear, overFair, () => -1);
    for (const z of [lip,rear]) curtain(g, -wall, z, wall, z, overFair, () => -1, 6);
    quad(g, shade, [[-wall, -1, lip], [wall, -1, lip], [wall, -1, rear], [-wall, -1, rear]]);
    // Centre leg roof members and fixed supply lines. The folded tyre crown
    // stops 0.30 m below the roof. Keep the plumbing inside that envelope.
    const rack=group(g,"centre gear well frames");
    const centerPin=gearData.legs[3].pivot;
    const rail=color("#9ba497",.53,.24), saddle=color("#647484",.47,.41);
    const frames=[lip+.18,lip+.88,lip+1.55,lip+2.29,rear-.18];
    for(const z of frames){
      box(rack,rail,[0,-1.036,z],[2*wall-.012,.072,.046],.007);
      box(rack,saddle,[0,-1.074,z],[2*wall-.014,.012,.092],.004);
    }
    for(const s of [-1,1]){
      const along=(lip+rear)/2;
      box(rack,rail,[s*.49,-1.046,along],[.057,.092,rear-lip-.018],.009);
      for(const x of [.615,.703]){
        rod(rack,this.paint.steel,[s*x,-1.11,lip+.036],[s*x,-1.11,rear-.036],.014,.014,12);
        for(const z of frames)box(rack,saddle,[s*x,-1.097,z],[.052,.058,.033],.005);
      }
      const y=centerPin[1],z=centerPin[2],x=s*.236;
      // This clevis stays with the keel after the moving leg separates.
      for(const dz of [-.31,.31])rod(rack,rail,[s*.46,-1.068,z+dz],[x,y+.047,z],.055,.043,12);
      rod(rack,saddle,[s*.196,y,z],[s*.276,y,z],.115,.115,20);
      rod(rack,this.paint.steel,[s*.272,y,z],[s*.29,y,z],.07,.065,16);
    }
    for (const s of [-1, 1]) {
      // The wing box's share of the bogie bay and the whole leg bay are wing structure.
      // They live in the wing part, so the rig bends them with the skin they hang from;
      // left in the fuselage part, the ceiling shows through the drooping upper surface.
      const wing = this.parts[s < 0 ? 3 : 4];
      // Bogie bay: the fuselage lobe up to the wing root, then the wing box under the upper surface.
      curtain(g, s * .95, 1.33, s * .95, 4.77, fairBottom, () => .1);
      for (const z of [1.33, 4.77]) {
        // Aft of z ≈ 3.3 the fuselage side is inboard of x = 2.48 at the root's upper
        // surface. The end wall ends at the side there, and only its part under the skin runs on.
        // It stops 10 mm inside the side line, so the fuselage skin covers its top corner.
        const xb = Math.min(2.48, bodyJunction(z) - .010);
        // Below the root the fuselage side leans in under the fairing's shoulder line. Inboard
        // of where the two meet the wall runs full height; outboard of it the wall keeps to
        // the fairing's volume below and to the fuselage side above, and leaves the wedge
        // between them, which is open to the outside, alone. The 48-sided skin stands up to
        // 8 mm inside the section, so the foot keeps 10 mm.
        let lo = .95, hi = xb;
        for (let i = 0; i < 40; ++i) { const m = (lo + hi) / 2; if (hullSideY(m + .01, z) - fairUp(m, z) > 0) hi = m; else lo = m; }
        const x0 = (lo + hi) / 2;
        curtain(g, s * .95, z, s * x0, z, overFair, () => .1, 12);
        curtain(g, s * x0, z, s * xb, z, overFair, (x, zz) => fairUp(x, zz) - .004, 4);
        curtain(g, s * x0, z, s * xb, z, (x, zz) => hullSideY(Math.abs(x) + .01, zz), () => .1, 4);
        if (xb < 2.48) curtain(g, s * xb, z, s * 2.48, z, overFair, top, 2);
        // The fairing shoulder is skin everywhere outboard of the junction, so the end walls run
        // straight up. Aft, where the junction has moved inboard of x = 3.4, the wing's lower
        // surface stands clear of the shoulder and the groove between them is open to the outside:
        // the wall keeps to the fairing below the shoulder and to the wing box above the floor.
        const xj = junction(z);
        if (xj >= 3.4) curtain(wing, s * 2.48, z, s * 3.4, z, overFair, top, 8);
        else {
          curtain(wing, s * 2.48, z, s * (xj - .002), z, overFair, top, 2);
          curtain(wing, s * (xj - .002), z, s * 3.4, z, overFair, (x, zz) => fairUp(Math.abs(x), zz) - .004, 6);
          curtain(wing, s * (xj - .002), z, s * 3.4, z, floor, top, 6);
        }
      }
      quad(g, shade, [[s * .95, .1, 1.33], [s * 2.48, .1, 1.33], [s * 2.48, .1, 4.77], [s * .95, .1, 4.77]]);
      // Step between the lobe's roof and the wing box's. It only exists where the fuselage
      // side is outboard of it, so aft of z ≈ 3.3 it starts where the side reaches x = 2.48.
      curtain(g, s * 2.48, 1.33, s * 2.48, 4.77, (x, z) => Math.max(top(x, z), hullSideY(2.492, z)), () => .1, 24);
      ceiling(wing, (x, z) => [s * x, top(s * x, z), z], 2.48, 3.4, 1.33, 4.77, 8, 12);
      // The bogie's forward wheels swing in under this wall, 0.4 m above the closed
      // door's inner face; below the wall the opening is the big door's own.
      curtain(wing, s * 3.4, 1.33, s * 3.4, 2.43, (x, z) => Math.max(overFair(x, z), -2.2), top, 6);
      // Aft of the leg bay the shoulder has dropped below the wing's lower surface at x = 3.4:
      // the wall keeps to the fairing and to the wing box, and leaves the groove alone.
      curtain(wing, s * 3.4, 4.2, s * 3.4, 4.77, overFair, (x, zz) => fairUp(Math.abs(x), zz) - .004, 6);
      curtain(wing, s * 3.4, 4.205, s * 3.4, 4.77, floor, top, 6);
      // Leg bay under the wing. Its walls stop above the doors' inner faces.
      for (const z of [2.43, 4.17]) curtain(wing, s * 3.4, z, s * 6.09, z, over, top, 12);
      curtain(wing, s * 6.09, 2.43, s * 6.09, 4.17, over, top, 8);
      ceiling(wing, (x, z) => [s * x, top(s * x, z), z], 3.4, 6.09, 2.43, 4.17, 12, 8);
    }
    const nw = group(this.parts[13], "nose wheel well");
    // Inward-facing liner of the nose skin, opened exactly where the skin is. A door's
    // hinge edge swings under the skin while it opens, and the liner hides that edge.
    const noseIn = flip(loft(nw, inward, hull.filter((r) => r[0] >= -25.9 && r[0] <= -21.3)
      .map((r) => [r[0], r[1] - .012, r[2] + .012, r[3] - .012] as Station), 48));
    openWell(noseIn, [[-3, -.5, -26], [3, 4.1, -21]]);
    openWell(noseIn, [[-.85, -2.6, -25.65], [.85, -.5, -21.6]]);
    for (const s of [-1, 1]) curtain(nw, s * .82, -25.62, s * .82, -21.63, overHull, () => -.5, 14);
    curtain(nw, -.82, -25.62, .82, -25.62, overHull, () => -.5, 6);
    curtain(nw, -.82, -21.63, .82, -21.63, overHull, () => -.5, 6);
    quad(nw, shade, [[-.85, -.5, -25.62], [.85, -.5, -25.62], [.85, -.5, -21.63], [-.85, -.5, -21.63]]);
  }

  gear() {
    const {fairingPaint,doorLiner}=coats();
    const p = this.paint, set = gearData as unknown as GearSet;
    const shaped = {id: set.id, legs: set.legs.map((g, i) => g && ({
      wheel: g.wheel, pivot: g.pivot, axle: g.axle, retract: g.retract, bogie: g.bogie, oleo: g.oleo,
      // The nose leg's folding links reach 0.48 * stay aft of the trunnion: 1.3 keeps
      // their heads in front of the well's aft wall.
      stay: i === 0 ? 1.3 : i < 3 ? 1.6 : 1.5, links: i === 1 || i === 2 ? .6 : undefined,
      lineSide: i === 1 ? -1 : 1, braceTop: i === 1 || i === 2 ? -.02 : undefined,
    }))} as unknown as GearSet;
    buildGear(this.parts, p, shaped, this.animate, {lamp: true, auxParent: this.parts[35]});
    const fairUv = (x: number, z: number): P2 => fairingUV(x,z);
    const bodyUv = (x: number, z: number, step: number): P2 => [(z - limits[0]) / (limits[1] - limits[0]), .5 - Math.sign(x) * step / 48];
    const wingUv = (x: number, z: number): P2 => [Math.abs(x) / 28.6, .5 - z / 6];
    const add = (d: DoorSpec) => {
      const rows = d.panels[0].rows, first = rows[0], last = rows[rows.length - 1];
      const mid: V = [first.pts[0][0], (first.pts[0][1] + last.pts[0][1]) / 2, (first.z + last.z) / 2];
      // Offset the straight hinge below the deepest point on its curved
      // door edge. Running through the endpoints alone makes intermediate
      // rows swing back through the fixed fuselage, especially at the nose.
      const ez = new T.Vector3(0, last.pts[0][1] - first.pts[0][1], last.z - first.z).normalize();
      const slope = ez.y / ez.z;
      const lugRadius = .0085, bearingStandOff = lugRadius + .0075;
      mid[1] = Math.min(...rows.map(r => r.pts[0][1] - slope * (r.z-mid[2]))) - bearingStandOff;
      const ey = new T.Vector3(0, 1, 0).addScaledVector(ez, -ez.y).normalize();
      const ex = new T.Vector3().crossVectors(ey, ez);
      if (d.flip) { ez.negate(); ex.negate(); }
      const basis = new T.Matrix4().makeBasis(ex, ey, ez);
      const node = group(d.part, d.leaf ? "inner leaf" : "hinged door", mid);
      // rig.gd writes rotation.z, so the baked basis must decompose to z = 0 in YXZ order.
      node.rotation.order = "YXZ";
      node.quaternion.setFromRotationMatrix(basis);
      const back = basis.clone().invert();
      for (const panel of d.panels) skinPanel(node, panel.paint, doorLiner, mid, panel.rows, panel.uv, panel.thickness, panel.gap);
      for (const m of node.children) if (m instanceof T.Mesh) m.geometry.applyMatrix4(back);
      // Two bearing pairs carry the curved panel from the straight hinge.
      // The fixed brackets sit on the sill and the clevises rotate with it.
      const fixed = group(d.part,"door bearings"), moving = group(node,"door clevises");
      const direction = Math.sign(first.pts.at(-1)![0] - mid[0]);
      for (const u of [.23,.77]) {
        const row = rows[Math.round(u*(rows.length-1))], z = row.z;
        const y = mid[1] + slope*(z-mid[2]);
        const loc = (x: number, h: number) => new T.Vector3(x-mid[0],h-mid[1],z-mid[2]).applyMatrix4(back).toArray() as V;
        const bearing = (dz: number): V => [mid[0],y+slope*dz,z+dz];
        rod(fixed,p.steel,bearing(-.054),bearing(.054),.0045,.0045,10);
        for (const dz of [-.041,.041])
          rod(fixed,p.darkMetal,bearing(dz),[mid[0]-direction*.032,row.pts[0][1]+.016+slope*dz,z+dz],.007,.009,8);
        // The pin lies under the skin line, so the clevis is a strap on the
        // outer face. Driven into the edge it cut through the door skin.
        const q = row.pts, k = row.nrm, run = (i: number) => Math.hypot(q[i][0]-q[0][0],q[i][1]-q[0][1]);
        const at = Math.max(1, q.findIndex((_, i) => run(i) > .045));
        const f = Math.min(1, (.045-run(at-1))/(run(at)-run(at-1)));
        const [px,py] = [0,1].map(i => lerp(q[at-1][i],q[at][i],f)), [nx,ny] = [0,1].map(i => lerp(k[at-1][i],k[at][i],f));
        rod(moving,p.steel,loc(mid[0],y),loc(px+nx*.0082,py+ny*.0082),lugRadius,.005,10);
      }
      if (d.leaf && d.side !== undefined) node.userData.side = d.side;
      if (d.leg > 2) node.userData.leg = d.leg;
      this.doors.push({node, leg: d.leg, tau: d.tau, leaf: !!d.leaf});
    };
    for (const s of [-1, 1]) {
      const nose = this.parts[13], main = this.parts[s < 0 ? 14 : 15], leg = s < 0 ? 1 : 2;
      // The two bevels meet along the same transverse weather seal. The
      // forward pair peels away as it rotates about its steeper hinge.
      const noseJoint = -23.45;
      add({leg: 0, part: nose, tau: 1, flip: s > 0, panels: [{rows: noseRows(s, noseJoint+.002, -21.602), paint: p.body, uv: bodyUv}]});
      add({leg: 0, part: nose, tau: s, leaf: true, side: -s, panels: [{rows: noseRows(s, -25.643, noseJoint-.002), paint: p.body, uv: bodyUv}]});
      add({leg, part: main, tau: 1, panels: [{rows: legRows(s), paint: p.wings[s < 0 ? 0 : 1], uv: wingUv}]});
      const tab = tabRows(s), strip = tabWingRows(s);
      add({leg, part: main, tau: -s, leaf: true, panels: [
        {rows: bigRows(s), paint: fairingPaint, uv: fairUv},
        {rows: tab, paint: fairingPaint, uv: fairUv, ...tabEdge(tab)},
        {rows: strip, paint: p.wings[s < 0 ? 0 : 1], uv: wingUv, ...tabWingEdge(strip)},
      ]});
      add({leg: 3, part: this.parts[35], tau: 1, flip: s < 0, panels: [{rows: centreRows(s), paint: fairingPaint, uv: fairUv}]});
    }
  }

  internals() {
    const p = this.paint;
    const frames = (index: number) => { const g = group(this.parts[index], "airframe frames"); g.userData.internals = true; return g; };
    const [keel, fore, tail] = [frames(0), frames(1), frames(2)];
    fuselage.forEach((r, k) => {
      if (k === 0 || k === fuselage.length - 1 || (r[0] > .5 && r[0] < 5.6)) return;
      // A tenth of the width is less than the tube near the nose and the tail
      // cone. Keep the whole ring under the narrowest skin over its own depth.
      const narrow = Math.min(...[-.045, 0, .045].map(d => station(hull, r[0] + d)[1]));
      hoop(r[0] < -14.96 ? fore : r[0] > 15.04 ? tail : keel, p.steel, [r[0], Math.min(r[1] * .88, narrow - .055), r[2] + .16, r[3] - .16], .04, -Math.PI, Math.PI, 20);
    });
  }
}

/** Rest state for the bake: gear down and locked, struts at full extension. */
export function bakePose(): JetPose {
  const s = parked();
  s.compression = [0, 0, 0];
  return s;
}
