// SPDX-License-Identifier: GPL-3.0-or-later
// 新 AI 机外模共用建模工具。坐标：右 / 上 / 后，米，原点在参考质心；角度一律弧度。
// makeParts(root, names?)  按 PART_NAMES（30 个，下标即部件号）建部件组并登记；组都留在原点。
// buildWing(parts, paint, plan, layout, options?)  按 plan.ribs 切段建左右机翼与舵面。
//   layout.{leading,flaps,ailerons} 是 |x| 展向区间（米），越界端点夹到肋栈内，空区间报错；
//   同一段被两个前缘或两个后缘面板覆盖即抛错。面板组名 "leading edge"/"flap"/"aileron" 不能改。
//   翼面网格留在部件 3–6 且不带 followsWing；plan 只读不改。capTip:false 时最外段端面开口。
//   plan 来自 data/fleet.json，需写成 {...spec.plan, ribs: spec.plan.ribs as Rib[]}。
// wingCarrier(parts, side, x)  该 |x| 站位所属承载组（翼根 3/4 或机翼 5/6）；须先调用 buildWing。
// onWing(carrier, name, pos)  承载组下建 followsWing 子组；翼刀、襟翼滑轨整流罩、翼尖挂架等附件必须走这里。
// finWithRudder(base, material, rudderMaterial, rows, hinge, y0, y1)  封装 verticalHinge，返回方向舵组。
//   hinge 是弦向比例，y0..y1 是舵面高度区间（米）；base 属于部件 11/12 时自动取左/右。
// stabilator(part, material, rows, side, pivot, dihedral?)  "stabilator" 组，axis=[1,-side*tan(dihedral),0]。
// variableNozzle(parent, paint, spec)  "jet pipe" > "variable nozzle" + "exhaust" 芯盘 + "hot ring" + "plume" 组。
//   parent 须是发动机部件组（7/8/16–23）：喷管原点与 extension 由 rig.gd 读取；afterburner:false 时无加力。
//   返回 Animate；JetPose 只有两台发动机，额外发动机在烘焙姿态下按怠速处理。
// storeStation(part, paint, slot, pos, options?)  挂点，节点与 userData 同 mechanics.stores()。
//   slot 是 0–5 的挂点号（偶数左、奇数右，与 data/fleet.json 的 stations 同序）；返回外层 "station" 组，
//   内层 "store" 组是 station.children[0]。options.pylon 给 {length, width, height} 时建挂架：
//   height 是 pos 到翼下表面的高度，sway（缺省 true）控制防摇撑杆。
// 常见陷阱：
// - 面板、挂点、喷管位置都相对部件组原点，部件组必须留在原点（makeParts 已保证）。
// - 铰链线是弦向比例（0–1），dihedral 是弧度，不要传角度数。
// - 翼面附件直接 group() 挂到承载组会与弯曲的蒙皮错位，必须 onWing()。
// - 不要给翼面网格另加 userData.hinge / followsWing：rig.gd 与着色器按父链继承。
// - 建模完成后照旧 batch(root)，并在 pose() 里驱动返回的 Animate。
import * as T from "three";
import {box, clamp, color, disc, foil, group, lerp, quad, ring, rod, tau, verticalHinge, type Rib, type V} from "../geometry";
import {socket,tongue} from "../travel";
import type {Paints, ExteriorId} from "../livery";
import type {Animate} from "../mechanics";

const EPS = 1e-6;
/** Part index of every group made by makeParts, so later calls can mirror rig.gd's part-driven lookups. */
const partOf = new WeakMap<T.Object3D, number>();
/** Root seam of every wing built by buildWing, for wingCarrier. */
const seams = new WeakMap<T.Group[], number>();

export const PART_NAMES: readonly string[] = [
  "keel", "forward", "tailcone",
  "left root", "right root", "left wing", "right wing",
  "left engine", "right engine",
  "left stabilator", "right stabilator",
  "left fin", "right fin",
  "nose strut", "left strut", "right strut",
  "engine 3", "engine 4", "engine 5", "engine 6", "engine 7", "engine 8", "engine 9", "engine 10",
  "pylon 1", "pylon 2", "pylon 3", "pylon 4", "pylon 5", "pylon 6",
];

export function makeParts(root: T.Group, names: readonly string[] = PART_NAMES): T.Group[] {
  return names.map((name, index) => {
    const part = group(root, name);
    partOf.set(part, index);
    return part;
  });
}

export interface SpanRange { from: number; to: number }
export interface WingLayout {
  leading?: SpanRange[];
  flaps?: SpanRange[];
  ailerons?: SpanRange[];
  leadingHinge?: number;
  hinge?: number;
}
export interface WingOptions {
  uvScale?: number;
  material?: (side: number) => T.Material;
  capTip?: boolean;
  /** Type id in tools/modeler/travel.ts. Gives every panel a round nose in a cove. Without it both sides are cut flat. */
  travel?: string;
}
interface Panel extends SpanRange { label: "leading edge" | "flap" | "aileron" }

/** Rib linearly interpolated at span station x; an original rib is returned unchanged. */
function ribAt(stack: Rib[], x: number): Rib {
  const i = stack.findIndex((rib) => rib[0] >= x - EPS);
  if (i < 0) return stack[stack.length - 1];
  if (i === 0) return stack[0];
  const a = stack[i - 1], b = stack[i];
  if (Math.abs(b[0] - x) <= EPS) return b;
  const u = (x - a[0]) / (b[0] - a[0]);
  return a.map((value, k) => lerp(value, b[k], u)) as Rib;
}

/** Drop the closing faces on the outermost rib so a winglet or tip pod can continue the skin. */
function openTip(skin: T.Mesh) {
  const index = skin.geometry.index;
  if (!index) return;
  const position = skin.geometry.attributes.position;
  let tip = 0;
  for (let i = 0; i < position.count; ++i) tip = Math.max(tip, Math.abs(position.getX(i)));
  const onTip = (i: number) => Math.abs(Math.abs(position.getX(i)) - tip) < 1e-7;
  const source = index.array, kept: number[] = [];
  for (let i = 0; i + 2 < source.length; i += 3)
    if (!(onTip(source[i]) && onTip(source[i + 1]) && onTip(source[i + 2]))) kept.push(source[i], source[i + 1], source[i + 2]);
  skin.geometry.setIndex(kept);
  skin.geometry.computeVertexNormals();
}

export function buildWing(parts: T.Group[], paint: Paints<ExteriorId>,
  plan: {division: number; hinge: number; ribs: Rib[]}, layout: WingLayout, options: WingOptions = {}): void {
  // Work on copies: the C++ model and the skin shader read the same rib table.
  const stack = plan.ribs.map((rib) => [...rib] as Rib);
  const division = plan.division;
  if (parts.length < 7) throw new Error("buildWing: parts must come from makeParts");
  if (stack.length < 3 || !Number.isInteger(division) || division < 1 || division >= stack.length - 1)
    throw new Error(`buildWing: division ${division} is not an inner rib of a ${stack.length} rib stack`);
  for (let i = 0; i < stack.length; ++i) {
    const rib = stack[i];
    if (rib.length !== 5 || !rib.every(Number.isFinite) || rib[0] < 0 || rib[1] >= rib[2] || rib[4] < 0)
      throw new Error(`buildWing: invalid rib ${i}`);
    if (i > 0 && rib[0] - stack[i - 1][0] <= EPS)
      throw new Error(`buildWing: rib ${i} does not lie outboard of rib ${i - 1}`);
  }
  const lo = stack[0][0], hi = stack[stack.length - 1][0], seam = stack[division][0];
  const leadingHinge = layout.leadingHinge ?? 0.12, hinge = layout.hinge ?? plan.hinge;
  const uvScale = options.uvScale ?? hi, capTip = options.capTip !== false;
  const panels: Panel[] = [];
  const add = (label: Panel["label"], ranges: SpanRange[] | undefined) => {
    for (const range of ranges ?? []) {
      const from = clamp(range.from, lo, hi), to = clamp(range.to, lo, hi);
      if (!Number.isFinite(range.from) || !Number.isFinite(range.to) || !(to - from > EPS))
        throw new Error(`buildWing: ${label} range ${range.from}..${range.to} is empty or outside the rib stack ${lo}..${hi}`);
      panels.push({label, from, to});
    }
  };
  add("leading edge", layout.leading);
  add("flap", layout.flaps);
  add("aileron", layout.ailerons);
  const hasLeading = panels.some((panel) => panel.label === "leading edge");
  const hasTrailing = panels.some((panel) => panel.label !== "leading edge");
  if (hasLeading && !(leadingHinge > 0.002 && leadingHinge < 1))
    throw new Error(`buildWing: leadingHinge ${leadingHinge} must lie between 0.002 and 1`);
  if (hasTrailing && !(hinge > 0.002 && hinge < 1))
    throw new Error(`buildWing: hinge ${hinge} must lie between 0.002 and 1`);
  if (hasLeading && hasTrailing && !(leadingHinge < hinge - 0.002))
    throw new Error(`buildWing: leadingHinge ${leadingHinge} leaves no fixed skin ahead of hinge ${hinge}`);
  if (!Number.isFinite(uvScale) || !(uvScale > 0)) throw new Error(`buildWing: uvScale ${uvScale} must be positive`);
  const cuts = stack.map((rib) => rib[0]);
  for (const panel of panels) for (const x of [panel.from, panel.to])
    if (!cuts.some((cut) => Math.abs(cut - x) <= EPS)) cuts.push(x);
  cuts.sort((a, b) => a - b);
  seams.set(parts, seam);
  for (const side of [-1, 1]) {
    const material = options.material ? options.material(side) : side < 0 ? paint.wings[0] : paint.wings[1];
    for (let i = 0; i + 1 < cuts.length; ++i) {
      const a = ribAt(stack, cuts[i]), b = ribAt(stack, cuts[i + 1]);
      const carrier = parts[(side < 0 ? 3 : 4) + (b[0] <= seam + EPS ? 0 : 2)];
      const covering = (leading: boolean) => panels.filter((panel) =>
        (panel.label === "leading edge") === leading && panel.from <= a[0] + EPS && panel.to >= b[0] - EPS);
      const lead = covering(true), trail = covering(false);
      if (lead.length > 1 || trail.length > 1)
        throw new Error(`buildWing: ${side < 0 ? "left" : "right"} segment ${a[0]}..${b[0]} is covered by ` +
          `${Math.max(lead.length, trail.length)} ${lead.length > 1 ? "leading edge" : "trailing edge"} panels`);
      // The hinge seam is 0.2% of local chord.
      const skin = foil(carrier, material, [a, b], side,
        {...(options.travel
          ? {front: lead.length ? leadingHinge : 0, rear: trail.length ? hinge - 0.002 : 1, ...(lead.length ? socket(options.travel, "leading edge", leadingHinge) : {}),
            ...(trail.length ? socket(options.travel, trail[0].label, hinge) : {})}
          : {front: lead.length ? leadingHinge : 0, rear: trail.length ? hinge - 0.002 : 1}), uvScale});
      const open = !capTip && b[0] >= hi - EPS;
      if (open) openTip(skin);
      const panel = (range: Panel, fraction: number, front: number, rear: number) => {
        const label = range.label;
        const pivot: V = [side * a[0], a[3], lerp(a[1], a[2], fraction)];
        const outer: V = [side * b[0], b[3], lerp(b[1], b[2], fraction)];
        const hingeGroup = group(carrier, label, pivot);
        hingeGroup.userData.hinge = fraction;
        hingeGroup.userData.axis = new T.Vector3(...outer).sub(new T.Vector3(...pivot)).normalize().toArray();
        const surface = foil(hingeGroup, material, [a, b], side, {...(options.travel
          ? {...tongue(options.travel, label, fraction), free: [range.from === a[0], range.to === b[0]]} : {front, rear}), pivot, uvScale});
        if (open) openTip(surface);
      };
      if (lead.length) panel(lead[0], leadingHinge, 0, leadingHinge - 0.002);
      if (trail.length) panel(trail[0], hinge, hinge, 1);
    }
  }
}

export function wingCarrier(parts: T.Group[], side: number, x: number): T.Group {
  const seam = seams.get(parts);
  if (seam === undefined) throw new Error("wingCarrier: buildWing(parts, …) must run first");
  if (Math.abs(side) !== 1 || !Number.isFinite(x)) throw new Error("wingCarrier: invalid side or span station");
  const root = side < 0 ? 3 : 4;
  return parts[Math.abs(x) <= seam + EPS ? root : root + 2];
}

export function onWing(carrier: T.Group, name: string, pos: V): T.Group {
  // The skin shader turns these along with the flexing wing. A rigid follower would stay behind.
  if (name === "flap" || name === "aileron" || name === "leading edge") throw new Error(`onWing: ${name} must be a plain group`);
  const holder = group(carrier, name, pos);
  holder.userData.followsWing = true;
  return holder;
}

/** rig.gd reads the fin side from the owning part: 11 is the port fin, everything else is starboard. */
function finSide(base: T.Object3D, rows: Rib[]): number {
  for (let node: T.Object3D | null = base; node; node = node.parent) {
    const part = partOf.get(node);
    if (part !== undefined) return part === 11 ? -1 : 1;
  }
  return rows[rows.length - 1][3] < 0 ? -1 : 1;
}

export function finWithRudder(base: T.Group, material: T.Material, rudderMaterial: T.Material,
  rows: Rib[], hinge: number, y0: number, y1: number, travel = 0): T.Group {
  if (rows.length < 2) throw new Error("finWithRudder: needs at least two rows");
  if (!(hinge > 0 && hinge < 1 && y0 >= rows[0][0] && y1 <= rows[rows.length - 1][0] && y1 - y0 > .024))
    throw new Error(`finWithRudder: invalid hinge ${hinge} or rudder span ${y0}..${y1}`);
  const rudder = verticalHinge(base, material, material, rows, finSide(base, rows), hinge, y0, y1, undefined, rows, travel);
  const skin = rudder.children[0];
  if (skin instanceof T.Mesh && rudderMaterial !== material) skin.material = rudderMaterial;
  return rudder;
}

export function stabilator(part: T.Group, material: T.Material, rows: Rib[], side: number,
  pivot: V, dihedral = 0): T.Group {
  if (rows.length < 2) throw new Error("stabilator: needs at least two rows");
  if (side !== -1 && side !== 1) throw new Error(`stabilator: side ${side} must be -1 or 1`);
  const movable = group(part, "stabilator", pivot);
  movable.userData.axis = [1, -side * Math.tan(dihedral), 0];
  foil(movable, material, rows, side, {pivot, uvScale: rows[rows.length - 1][0]});
  return movable;
}

export interface NozzleSpec { radius: number; depth: number; petals?: number; pos: V; afterburner?: boolean }

/** rig.gd derives the engine index from the owning part: 8 is engine 1, 16–23 are engines 2–9. */
function engineOf(parent: T.Object3D, pos: V): number {
  for (let node: T.Object3D | null = parent; node; node = node.parent) {
    const part = partOf.get(node);
    if (part !== undefined) return part === 8 ? 1 : part >= 16 && part < 24 ? 2 + part - 16 : 0;
  }
  return pos[0] < 0 ? 0 : 1;
}

export function variableNozzle(parent: T.Group, paint: Paints<ExteriorId>, spec: NozzleSpec): Animate {
  const {radius: r, depth, pos, petals = 18, afterburner = true} = spec;
  if (!(r > 0 && depth > 0)) throw new Error(`variableNozzle: radius ${r} and depth ${depth} must be positive`);
  if (!Number.isInteger(petals) || petals < 6) throw new Error(`variableNozzle: ${petals} petals is too few`);
  const engine = engineOf(parent, pos);
  const base = group(parent, "jet pipe", pos);
  const outside = group(base, "variable nozzle");
  outside.userData.extension = depth;
  rod(base, paint.darkMetal, [0, 0, -depth * .22], [0, 0, depth * .155], r * 1.034, r, 40, true);
  rod(base, paint.cavity, [0, 0, -depth * .19], [0, 0, depth * .165], r * .89, r * .84, 40, true);
  rod(outside, paint.cavity, [0, 0, depth * .185], [0, 0, depth * .969], r * .814, r * .771, 40, true);
  for (let j = 0; j < 5; ++j) ring(base, paint.darkMetal, [0, 0, j * depth * .075 - depth * .17], r * (.845 - j * .005), .011);
  // Circumferentially interleaved petals and a darker inner liner.
  const pt = (a: number, rad: number, z: number): V => [Math.cos(a) * r * rad, Math.sin(a) * r * rad, z * depth];
  for (let j = 0; j < petals; ++j) {
    const a = tau * j / petals, d = tau / petals;
    quad(outside, j % 3 ? paint.steel : paint.heat, [pt(a, .997, .18), pt(a + d * .956, .997, .18), pt(a + d * .88, .923, 1), pt(a + d * .07, .923, 1)]);
    quad(outside, paint.darkMetal, [pt(a, .94, .25), pt(a + d, .94, .25), pt(a + d, .87, 1), pt(a, .87, 1)]);
    rod(outside, paint.darkMetal, pt(a + d * .46, 1.008, .34), pt(a + d * .46, .989, .64), .0065, .005, 5);
    quad(base, paint.heat, [pt(a, .03, -.045), pt(a + .3, .74, -.038), pt(a + .35, .745, .033), pt(a + d, .06, -.05)]);
  }
  ring(outside, paint.darkMetal, [0, 0, depth * .992], r * .9, .014);
  const core = color("#211f1d", .65, .38);
  core.userData.dynamic = true;
  core.name = "exhaust";
  disc(base, core, [0, 0, -depth * .091], r * .886);
  for (const q of [.411, .623, .78]) ring(base, paint.darkMetal, [0, 0, depth * .03], r * q, .009);
  for (let j = 0; j < 9; j++) {
    const a = tau * j / 9;
    rod(base, paint.darkMetal, pt(a, .091, .04), pt(a, .853, .04), .009, .011, 6);
  }
  // rig.gd builds the flame volume itself; only its frame is exported.
  group(base, "plume", [0, 0, depth * .84]);
  const glow = color("#35251a", .51, .7);
  glow.userData.dynamic = true;
  glow.name = "hot ring";
  ring(base, glow, [0, 0, depth * .16], .68 * r, .018);
  rod(base, paint.steel, [0, 0, 0], [0, 0, depth * .224], .13 * r, .025 * r);
  // No baked petal scale: rig.gd resets the node scale and moves the outlet in the shader.
  return s => {
    const live = engine < s.power.length && engine < s.burner.length && engine < s.nozzle.length;
    const hot = live ? clamp(s.power[engine]) : 0, wet = live && afterburner ? clamp(s.burner[engine]) : 0;
    core.color.setRGB(.016 + hot * .135 + wet * 1.3, .009 + hot * .022 + wet * .485, .004 + wet * .158);
    glow.emissive.setRGB(hot * hot * .92 + wet, .095 * hot * hot + wet * .62, .002 * hot * hot + wet * .12);
  };
}

export interface StationOptions { pylon?: {length: number; width: number; height: number}; sway?: boolean }

export function storeStation(part: T.Group, paint: Paints<ExteriorId>, slot: number, pos: V, options: StationOptions = {}): T.Group {
  if (!Number.isInteger(slot) || slot < 0 || slot > 5) throw new Error(`storeStation: slot ${slot} is outside 0..5`);
  const station = group(part, "station", pos);
  station.userData.pylon = slot;
  // "station" is not an actuator label in rig.gd; followsWing is what registers the node.
  station.userData.followsWing = true;
  group(station, "store").userData.slot = slot;
  const pylon = options.pylon;
  if (pylon) {
    // Same layout as mechanics.stores(): the store hangs 0.115 m below the reference point.
    const bottom = .115, {length, width, height} = pylon;
    if (!(length > 0 && width > 0 && height > bottom))
      throw new Error(`storeStation: pylon ${length} x ${width} x ${height} must be positive and taller than ${bottom} m`);
    const half = width / 2, front = -length / 2, back = length / 2, rake = Math.min(.24, length * .18);
    for (const s of [-1, 1]) {
      const x = s * half;
      quad(station, paint.plain, [[x, height, front + rake], [x, height, back], [x, bottom, back - rake * .6], [x, bottom, front]]);
      box(station, paint.steel, [s * (half + .009), bottom + .011, 0], [.019, .025, length * .8], .006);
      if (options.sway !== false) for (const z of [front + length * .3, back - length * .3])
        rod(station, paint.darkMetal, [x, bottom + .04, z], [s * (half + .014), bottom + .04, z], .017, .017, 8);
    }
    quad(station, paint.plain, [[-half, height, front + rake], [half, height, front + rake], [half, bottom, front], [-half, bottom, front]]);
    quad(station, paint.plain, [[-half, height, back], [half, height, back], [half, bottom, back - rake * .6], [-half, bottom, back - rake * .6]]);
    box(station, paint.darkMetal, [0, bottom + .007, 0], [width + .002, .035, length * .9], .009);
  }
  return station;
}
