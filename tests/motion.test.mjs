// SPDX-License-Identifier: GPL-3.0-or-later
import test from 'node:test';
import assert from 'node:assert/strict';
import { screenAttitude } from '../web/motion.mjs';

const rad = Math.PI / 180;

function checkPose(sample, roll, pitch) {
  assert.ok(sample);
  assert.ok(Math.abs(sample.roll - roll * rad) < 1e-10);
  assert.ok(Math.abs(sample.pitch - pitch * rad) < 1e-10);
}

test('both landscape grips map the same bank and pull to the same angles', () => {
  for (const [angle, sign] of [[90, 1], [270, -1], [-90, -1]]) {
    checkPose(screenAttitude(0, -40 * sign, angle), 0, 40);
    checkPose(screenAttitude(15 * sign, -55 * sign, angle), 15, 55);
    checkPose(screenAttitude(-10 * sign, -30 * sign, angle), -10, 30);
  }
});

test('portrait and inverted portrait preserve right-bank and pull directions', () => {
  for (const [angle, sign] of [[0, 1], [180, -1]]) {
    checkPose(screenAttitude(35 * sign, 0, angle), 0, 35);
    checkPose(screenAttitude(50 * sign, 0, angle), 0, 50);
    // With a tilted screen gamma is not itself the bank angle.
    const right = screenAttitude(45 * sign, 20 * sign, angle);
    const left = screenAttitude(45 * sign, -20 * sign, angle);
    assert.ok(right.roll > 13 * rad && right.roll < 15 * rad);
    assert.equal(right.roll, -left.roll);
    assert.equal(right.pitch, left.pitch);
  }
});

test('near-vertical right axis drops out without rejecting upright use', () => {
  assert.equal(screenAttitude(0, -89, 0), null);
  assert.equal(screenAttitude(90, 0, 90), null);
  assert.equal(screenAttitude(-90, 0, 270), null);
  checkPose(screenAttitude(90, 0, 0), 0, 90);
  checkPose(screenAttitude(0, -89, 90), 0, 89);
});

test('reject missing, non-finite and out-of-range readings', () => {
  for (const args of [[null, 0, 0], [0, null, 0], [0, 0], [NaN, 0, 0],
    [0, Infinity, 0], [181, 0, 0], [0, -91, 90], [0, 0, 45], [0, 0, '0']]) {
    assert.equal(screenAttitude(...args), null);
  }
});
