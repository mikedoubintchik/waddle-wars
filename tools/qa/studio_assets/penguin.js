const $ = id => document.getElementById(id);
let data, tab = 'motion', rows = [], selected = '';
let modelViewer = null, modelModule = null;
const link = (text, url, download = false) => {
  const item = document.createElement('a'); item.textContent = text; item.href = url;
  if (download) item.download = ''; else { item.target = '_blank'; item.rel = 'noopener'; }
  return item;
};
function releaseMedia() {
  const video = $('motion'); video.pause(); video.removeAttribute('src'); video.load(); video.hidden = true;
  $('still').removeAttribute('src'); $('still').hidden = true;
}
function describe(values) {
  $('provenance').replaceChildren();
  for (const [label, value] of values) {
    const dt = document.createElement('dt'), dd = document.createElement('dd');
    dt.textContent = label; dd.textContent = value || 'Unknown'; $('provenance').append(dt, dd);
  }
}
function show() {
  releaseMedia(); const row = rows.find(value => value.id === $('item').value) || rows[0];
  $('media-links').replaceChildren();
  if (!row) { $('title').textContent = 'No matching preserved images'; $('description').textContent = ''; $('date').textContent = ''; describe([]); return; }
  selected = row.id; $('title').textContent = row.title; $('description').textContent = row.description;
  if (tab === 'motion') { $('motion').src = row.url; $('motion').hidden = false; }
  else { $('still').src = row.url; $('still').alt = row.title; $('still').hidden = false; }
  $('date').textContent = row.date_label;
  $('media-links').append(link(tab === 'motion' ? 'Original MP4' : 'Open original image', row.url));
  if (row.gif_url) $('media-links').append(link('Original GIF', row.gif_url));
  if (row.reference_url) $('media-links').append(link('Source pose sheet', row.reference_url));
  if (row.receipt_url) $('media-links').append(link('Original receipt', row.receipt_url));
  describe([['Evidence', row.evidence], ['Original path', row.original_path], ['SHA-256', row.sha256], ['Date basis', row.date_basis]]);
}
function populate() {
  const search = $('filter').value.trim().toLowerCase();
  rows = data[tab].filter(row => tab !== 'recovered' || `${row.title} ${row.original_path}`.toLowerCase().includes(search));
  $('item').replaceChildren();
  for (const row of rows) { const option = document.createElement('option'); option.value = row.id; option.textContent = row.title; $('item').append(option); }
  if (rows.some(row => row.id === selected)) $('item').value = selected;
  $('count').textContent = `${rows.length} preserved ${tab === 'motion' ? 'reference animatics' : 'images'}`;
  show();
}
function choose(next) {
  tab = next; selected = ''; releaseMedia();
  modelViewer?.setActive(false);
  document.querySelectorAll('[data-tab]').forEach(button => button.setAttribute('aria-pressed', String(button.dataset.tab === tab)));
  $('models-pane').hidden = tab !== 'models'; $('media-pane').hidden = tab === 'models';
  $('filter').hidden = $('filter-label').hidden = tab !== 'recovered';
  if (tab !== 'models') populate();
  else startModelViewer();
}
async function startModelViewer() {
  try {
    modelModule ||= import('./penguin-model.js');
    const { createModelViewer } = await modelModule;
    modelViewer ||= createModelViewer($('models-pane'), data.models);
    modelViewer.setActive(tab === 'models');
  } catch (error) { $('model-status').textContent = `Model viewer unavailable: ${error.message}. Original GLBs remain in the collection inventory.`; }
}
try {
  const response = await fetch('studio-data.json'); if (!response.ok) throw Error('Collection inventory unavailable'); data = await response.json();
  for (const row of data.sources) $('source-links').append(link(row.title, row.url, true));
  document.querySelectorAll('[data-tab]').forEach(button => button.addEventListener('click', () => choose(button.dataset.tab)));
  $('item').addEventListener('change', show); $('filter').addEventListener('input', populate);
  window.addEventListener('pagehide', () => { releaseMedia(); modelViewer?.dispose(); });
  choose('motion');
} catch (error) { $('error').textContent = `Collection could not load: ${error.message}`; $('error').hidden = false; }
