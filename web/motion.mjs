// SPDX-License-Identifier: GPL-3.0-or-later
const rad = Math.PI / 180;

/**
 * Convert deviceorientation beta/gamma and screen.orientation.angle (degrees)
 * to screen tilt (radians). Lower the right edge to bank right. Pull the top
 * edge toward you to pitch up. Calibrate at a comfortable 30–60° incline.
 * Drop null readings and request a new neutral pose on screen rotation.
 */
export function screenAttitude(beta, gamma, screenAngle) {
  if (!Number.isFinite(beta) || Math.abs(beta) > 180 ||
      !Number.isFinite(gamma) || Math.abs(gamma) > 90) return null;

  // World up in device axes is the last row of the Z-X-Y rotation matrix.
  // Heading cancels. https://www.w3.org/TR/orientation-event/#worked-example
  const b = beta * rad;
  const g = gamma * rad;
  const x = -Math.cos(b) * Math.sin(g);
  const y = Math.sin(b);
  const z = Math.cos(b) * Math.cos(g);

  // Natural device axes stay fixed when the display rotates counterclockwise.
  // https://www.w3.org/TR/screen-orientation/#concepts
  let right, top;
  switch (screenAngle) {
    case 0: [right, top] = [x, y]; break;
    case 90: [right, top] = [-y, x]; break;
    case -180:
    case 180: [right, top] = [-x, -y]; break;
    case -90:
    case 270: [right, top] = [y, -x]; break;
    default: return null;
  }

  // With the screen's right axis within 5° of vertical, pitch is unstable.
  const span = Math.hypot(top, z);
  if (span < Math.sin(5 * rad)) return null;
  return { roll: Math.atan2(-right, span), pitch: Math.atan2(top, z) };
}
