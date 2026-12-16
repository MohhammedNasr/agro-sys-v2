import assert from 'node:assert/strict';
import test from 'node:test';
import { FaceChallenge, identify } from '../../web/kiosk/recognition.js';

function vector(value) {
  return Array(128).fill(value);
}

function observation(offset, descriptor = vector(0)) {
  // Synthetic landmark coordinates exercise the state machine independently of a camera.
  const positions = Array.from({ length: 68 }, () => ({ x: 0, y: 0 }));
  positions[36].x = 10;
  positions[45].x = 20;
  positions[30].x = 15 + offset * 10;
  return { landmarks: { positions }, descriptor };
}

test('reject unknown and ambiguous matches', () => {
  const one = { worker: { id: 'one' }, descriptors: [vector(0)] };
  const similar = { worker: { id: 'two' }, descriptors: [vector(.001)] };
  assert.equal(identify(vector(1), [one]), null);
  assert.equal(identify(vector(0), [one, similar]), null);
  assert.equal(identify(vector(0), [one]).id, 'one');
});

test('a still face never completes the movement challenge', () => {
  const challenge = new FaceChallenge();
  for (let t = 0; t <= 30000; t += 100) {
    assert.equal(challenge.step(observation(0), t), null);
  }
});

test('an uninterrupted challenge requires the same person across its three stages', () => {
  const challenge = new FaceChallenge();
  assert.equal(challenge.step(observation(0), 100), null);
  assert.equal(challenge.step(observation(.25 * challenge.direction), 500), null);
  assert.equal(challenge.step(observation(0), 800).length, 2);
  assert.equal(challenge.step(observation(0), 1000), null);
  assert.equal(challenge.step(observation(.25 * challenge.direction), 1400), null);
  assert.equal(challenge.step(observation(0, vector(1)), 1700), null);
});

test('expired movement is discarded', () => {
  const challenge = new FaceChallenge();
  challenge.step(observation(0), 100);
  challenge.step(observation(.25 * challenge.direction), 200);
  assert.equal(challenge.step(observation(0), 15000), null);
});
