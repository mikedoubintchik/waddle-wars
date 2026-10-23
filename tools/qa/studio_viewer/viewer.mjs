import * as THREE from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { OrbitControls } from 'three/addons/controls/OrbitControls.js';

// Keep playback behavior testable without a renderer or fabricated model motion.
export class ClipPlayback {
  constructor(object, clips) { this.mixer = new THREE.AnimationMixer(object); this.clips = clips; this.action = null; this.playing = false; }
  select(index) {
    this.mixer.stopAllAction(); this.playing = false;
    this.action = this.clips[index] ? this.mixer.clipAction(this.clips[index]).reset().play() : null;
    this.mixer.update(0); return this.action?.getClip().duration || 0;
  }
  advance(seconds) { if (this.playing && this.action) this.mixer.update(Math.max(0, Math.min(seconds, .1))); }
  seek(seconds) {
    if (!this.action) return;
    this.action.time = Math.max(0, Math.min(seconds, this.action.getClip().duration)); this.mixer.update(0);
  }
  dispose() { this.mixer.stopAllAction(); this.mixer.uncacheRoot(this.mixer.getRoot()); this.action = null; this.playing = false; }
}

function disposeModel(model) {
  const geometries = new Set(), materials = new Set(), textures = new Set();
  model.traverse(node => {
    if (node.geometry) geometries.add(node.geometry);
    for (const material of Array.isArray(node.material) ? node.material : [node.material]) if (material) materials.add(material);
  });
  for (const material of materials) for (const value of Object.values(material)) if (value?.isTexture) textures.add(value);
  for (const texture of textures) { texture.source?.data?.close?.(); texture.dispose(); }
  for (const material of materials) material.dispose();
  for (const geometry of geometries) geometry.dispose();
}

export function createModelViewer(pane, models) {
  const $ = id => pane.querySelector(`#${id}`), canvas = $('model-canvas');
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: true, alpha: false });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 1;
  const scene = new THREE.Scene(); scene.background = new THREE.Color('#cad7df');
  scene.add(new THREE.HemisphereLight(0xffffff, 0x667080, 2.5));
  const key = new THREE.DirectionalLight(0xffffff, 3); key.position.set(3, 5, 4); scene.add(key);
  const fill = new THREE.DirectionalLight(0xcfe5ff, 1.5); fill.position.set(-3, 2, -4); scene.add(fill);
  const camera = new THREE.PerspectiveCamera(35, 1, .01, 1000);
  const orbit = new OrbitControls(camera, canvas); orbit.enableDamping = true;
  let active = false, wantedActive = false, object = null, playback = null, request = 0, abort = null, disposed = false;
  let center = new THREE.Vector3(), radius = 1, previousTime = 0;
  const status = message => { $('model-status').textContent = message; };
  const sync = () => {
    $('model-play').textContent = playback?.playing ? 'Pause' : 'Play';
    $('model-play').setAttribute('aria-pressed', String(Boolean(playback?.playing)));
    $('model-play').disabled = $('model-restart').disabled = $('model-position').disabled = !playback?.action;
    $('model-clip').disabled = !playback?.clips.length;
  };
  const render = () => { if (active && !disposed) renderer.render(scene, camera); };
  const resize = () => {
    const width = Math.max(1, canvas.clientWidth), height = Math.max(1, canvas.clientHeight);
    renderer.setSize(width, height, false); camera.aspect = width / height; camera.updateProjectionMatrix(); render();
  };
  const view = (axis = 'rear') => {
    // Preserved builder records declare forward = glTF -Z.
    const direction = { rear: [0, .12, 1], front: [0, .12, -1], side: [1, .12, 0] }[axis];
    const distance = radius / Math.sin(THREE.MathUtils.degToRad(camera.fov / 2)) * 1.3;
    camera.position.copy(center).add(new THREE.Vector3(...direction).normalize().multiplyScalar(distance));
    camera.near = Math.max(.001, radius / 100); camera.far = Math.max(100, radius * 100);
    camera.updateProjectionMatrix(); orbit.target.copy(center); orbit.minDistance = radius * .5; orbit.maxDistance = distance * 5;
    orbit.update(); render();
  };
  const unload = () => {
    playback?.dispose(); playback = null;
    if (object) { scene.remove(object); disposeModel(object); object = null; }
  };
  const chooseClip = () => {
    const duration = playback?.select(Number($('model-clip').value)) || 0;
    $('model-position').max = String(duration); $('model-position').value = '0';
    $('model-time').textContent = duration ? `0.00 / ${duration.toFixed(2)} seconds` : 'Static model';
    sync(); render();
  };
  async function loadModel(index) {
    const token = ++request, row = models[index]; abort?.abort(); abort = new AbortController();
    unload(); $('model-clip').replaceChildren(); sync(); render();
    if (!row) { status('No saved models available.'); return; }
    status('Loading verified saved model…');
    $('model-download').href = row.url; $('model-hash').textContent = `Original SHA-256: ${row.sha256}`;
    try {
      const url = new URL(row.url, window.location.href);
      if (url.origin !== window.location.origin) throw Error('Model must be part of this local archive');
      const response = await fetch(url, { signal: abort.signal }); if (!response.ok) throw Error('Saved model unavailable');
      const bytes = await response.arrayBuffer();
      const digest = [...new Uint8Array(await crypto.subtle.digest('SHA-256', bytes))].map(b => b.toString(16).padStart(2, '0')).join('');
      if (digest !== row.sha256) throw Error('Saved model hash does not match its archive inventory');
      const manager = new THREE.LoadingManager();
      manager.setURLModifier(value => {
        if (!value.startsWith('blob:') && !value.startsWith('data:') && new URL(value, url).origin !== url.origin) throw Error('External model dependency rejected');
        return value;
      });
      const saved = await new GLTFLoader(manager).parseAsync(bytes, new URL('.', url).href);
      if (disposed || token !== request) { disposeModel(saved.scene); return; }
      object = saved.scene; scene.add(object); object.updateMatrixWorld(true);
      const bounds = new THREE.Box3().setFromObject(object); center = bounds.getCenter(new THREE.Vector3());
      radius = Math.max(bounds.getSize(new THREE.Vector3()).length() / 2, .01);
      playback = new ClipPlayback(object, saved.animations);
      saved.animations.forEach((clip, i) => { const option = document.createElement('option'); option.value = String(i); option.textContent = `${clip.name || `Clip ${i + 1}`} · ${clip.duration.toFixed(2)}s`; $('model-clip').append(option); });
      chooseClip(); view('rear'); resize();
      status(`Verified original model · ${saved.animations.length} authored animation clips. Neutral Studio lighting; not a game capture or new acceptance.`);
    } catch (error) { if (token === request && !disposed && error.name !== 'AbortError') status(`Model could not load: ${error.message}`); }
  }
  models.forEach((row, i) => { const option = document.createElement('option'); option.value = String(i); option.textContent = row.title; $('model-choice').append(option); });
  $('model-choice').addEventListener('change', () => loadModel(Number($('model-choice').value)));
  $('model-clip').addEventListener('change', chooseClip);
  $('model-play').addEventListener('click', () => { if (playback?.action) playback.playing = !playback.playing; sync(); });
  $('model-restart').addEventListener('click', () => { playback?.seek(0); $('model-position').value = '0'; render(); });
  $('model-position').addEventListener('input', () => { if (playback) playback.playing = false; playback?.seek(Number($('model-position').value)); sync(); render(); });
  pane.querySelectorAll('[data-model-view]').forEach(button => button.addEventListener('click', () => view(button.dataset.modelView)));
  const observer = new ResizeObserver(resize); observer.observe(canvas);
  const setActive = value => {
    wantedActive = value; active = value && !document.hidden; if (playback) playback.playing = false; sync(); previousTime = 0;
    renderer.setAnimationLoop(active ? time => {
      if (previousTime) playback?.advance((time - previousTime) / 1000); previousTime = time;
      if (playback?.action) { const position = playback.action.time, duration = playback.action.getClip().duration;
        $('model-position').value = String(position); $('model-time').textContent = `${position.toFixed(2)} / ${duration.toFixed(2)} seconds`; }
      orbit.update(); render();
    } : null);
    if (active) resize();
  };
  const visibility = () => setActive(wantedActive);
  document.addEventListener('visibilitychange', visibility);
  loadModel(0); sync();
  return { setActive, dispose() { disposed = true; request++; abort?.abort(); renderer.setAnimationLoop(null); observer.disconnect();
    document.removeEventListener('visibilitychange', visibility); unload(); orbit.dispose(); renderer.dispose(); renderer.forceContextLoss(); } };
}
