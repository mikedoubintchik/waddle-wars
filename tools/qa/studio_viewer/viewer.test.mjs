import test from 'node:test';
import assert from 'node:assert/strict';
import { Object3D, AnimationClip, NumberKeyframeTrack } from 'three';
import { ClipPlayback } from './viewer.mjs';

function fixture() {
  const model = new Object3D();
  const clips = [new AnimationClip('waddle', 1, [new NumberKeyframeTrack('.position[x]', [0, 1], [0, 10])]),
    new AnimationClip('jump', 2, [new NumberKeyframeTrack('.position[y]', [0, 2], [0, 20])])];
  return { model, player: new ClipPlayback(model, clips) };
}
test('saved clip stays paused until play and advances original authored track', () => {
  const { model, player } = fixture(); assert.equal(player.select(0), 1);
  player.advance(.05); assert.equal(model.position.x, 0);
  player.playing = true; player.advance(.05); assert.equal(model.position.x, .5);
  player.playing = false; player.advance(.05); assert.equal(model.position.x, .5);
});
test('switching clips restores prior channels and starts selected authored clip paused', () => {
  const { model, player } = fixture(); player.select(0); player.playing = true; player.advance(.1);
  assert.equal(model.position.x, 1); assert.equal(player.select(1), 2);
  assert.equal(model.position.x, 0); assert.equal(model.position.y, 0); assert.equal(player.playing, false);
  player.seek(.5); assert.equal(model.position.y, 5); player.seek(0); assert.equal(model.position.y, 0);
});
test('static model creates no animation and disposal stops playback', () => {
  const model = new Object3D(), empty = new ClipPlayback(model, []);
  assert.equal(empty.select(0), 0); empty.playing = true; empty.advance(.1); assert.deepEqual(model.position.toArray(), [0, 0, 0]);
  const { player } = fixture(); player.select(0); player.playing = true; player.dispose();
  assert.equal(player.action, null); assert.equal(player.playing, false);
});
