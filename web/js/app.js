import { parseM3U, groupChannels, hash } from './m3u.js';
import { idbGet, idbSet, idbClear, prefGet, prefSet, prefClear } from './store.js';

const $ = (sel) => document.querySelector(sel);
const el = (tag, props = {}, ...children) => {
  const node = Object.assign(document.createElement(tag), props);
  for (const c of children) if (c != null) node.append(c);
  return node;
};

const DEMO_PLAYLIST = `#EXTM3U
#EXTINF:-1 tvg-name="Apple Bipbop (fMP4)" group-title="デモ",Apple HLS テスト (fMP4)
https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8
#EXTINF:-1 group-title="デモ",Apple HLS テスト (TS)
https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_16x9/bipbop_16x9_variant.m3u8
#EXTINF:-1 group-title="デモ",Mux テストストリーム
https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8
#EXTINF:-1 group-title="映画",Big Buck Bunny (MP4)
https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/BigBuckBunny.mp4
#EXTINF:-1 group-title="映画",Sintel (MP4)
https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/Sintel.mp4
#EXTINF:-1 group-title="映画",Tears of Steel (MP4)
https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/TearsOfSteel.mp4
`;

const DEFAULT_BOOKMARKS = [
  { name: 'Google', url: 'https://www.google.com/webhp?igu=1', color: '#4285f4' },
  { name: 'Wikipedia', url: 'https://ja.m.wikipedia.org/', color: '#555' },
  { name: 'Bing', url: 'https://www.bing.com/', color: '#008373' },
  { name: 'DuckDuckGo', url: 'https://duckduckgo.com/', color: '#de5833' },
  { name: 'OpenStreetMap', url: 'https://www.openstreetmap.org/export/embed.html', color: '#7ebc6f' },
];

const state = {
  playlists: [], // {id, name, url?, channels, updatedAt}
  currentPlaylistId: prefGet('currentPlaylist', null),
  group: '★ お気に入り',
  query: '',
  favorites: new Set(prefGet('favorites', [])),
  recent: prefGet('recent', []), // channel ids
  videoHistory: prefGet('videoHistory', []),
  playing: null, // { list, index }
  hls: null,
};

const FAV = '★ お気に入り';
const RECENT = '🕘 最近';
const ALL = 'すべて';

/* ---------------- Toast ---------------- */
let toastTimer;
function toast(msg, ms = 2600) {
  const t = $('#toast');
  t.textContent = msg;
  t.hidden = false;
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => (t.hidden = true), ms);
}

/* ---------------- Navigation ---------------- */
function showView(name) {
  document.querySelectorAll('.nav-btn').forEach((b) => b.classList.toggle('active', b.dataset.view === name));
  document.querySelectorAll('.view').forEach((v) => v.classList.toggle('active', v.id === 'view-' + name));
  prefSet('view', name);
  if (name === 'settings') renderPlaylistList();
}
document.querySelectorAll('.nav-btn').forEach((b) => b.addEventListener('click', () => showView(b.dataset.view)));

/* ---------------- Playlists ---------------- */
async function savePlaylists() {
  await idbSet('playlists', state.playlists);
}

function currentPlaylist() {
  return state.playlists.find((p) => p.id === state.currentPlaylistId) || state.playlists[0] || null;
}

function allChannels() {
  const map = new Map();
  for (const p of state.playlists) for (const c of p.channels) map.set(c.id, c);
  return map;
}

async function fetchText(url) {
  const res = await fetch(url, { cache: 'no-store' });
  if (!res.ok) throw new Error(`HTTP ${res.status}`);
  return res.text();
}

async function addPlaylist({ name, url, text }) {
  if (!text && url) text = await fetchText(url);
  const parsed = parseM3U(text || '');
  if (!parsed.channels.length) throw new Error('チャンネルが見つかりませんでした');
  const id = hash((url || '') + (name || '') + Date.now());
  const pl = { id, name: name || guessPlaylistName(url) || 'プレイリスト', url: url || '', channels: parsed.channels, updatedAt: Date.now() };
  state.playlists.push(pl);
  state.currentPlaylistId = id;
  prefSet('currentPlaylist', id);
  await savePlaylists();
  state.group = ALL;
  renderTV();
  toast(`${pl.name}: ${pl.channels.length} チャンネルを読み込みました`);
  return pl;
}

function guessPlaylistName(url) {
  try {
    return decodeURIComponent(new URL(url).pathname.split('/').pop() || '').replace(/\.m3u8?$/i, '');
  } catch {
    return '';
  }
}

async function refreshPlaylist(pl) {
  if (!pl.url) return;
  const parsed = parseM3U(await fetchText(pl.url));
  pl.channels = parsed.channels;
  pl.updatedAt = Date.now();
  await savePlaylists();
  renderTV();
  renderPlaylistList();
  toast(`${pl.name} を更新しました (${pl.channels.length})`);
}

async function removePlaylist(pl) {
  state.playlists = state.playlists.filter((p) => p !== pl);
  if (state.currentPlaylistId === pl.id) state.currentPlaylistId = state.playlists[0]?.id ?? null;
  prefSet('currentPlaylist', state.currentPlaylistId);
  await savePlaylists();
  renderTV();
  renderPlaylistList();
}

/* ---------------- TV view ---------------- */
function visibleChannels() {
  const pl = currentPlaylist();
  let list;
  if (state.group === FAV) {
    const all = allChannels();
    list = [...state.favorites].map((id) => all.get(id)).filter(Boolean);
  } else if (state.group === RECENT) {
    const all = allChannels();
    list = state.recent.map((id) => all.get(id)).filter(Boolean);
  } else {
    list = pl ? pl.channels : [];
    if (state.group !== ALL) list = list.filter((c) => c.group === state.group);
  }
  const q = state.query.trim().toLowerCase();
  if (q) list = list.filter((c) => c.name.toLowerCase().includes(q) || c.group.toLowerCase().includes(q));
  return list;
}

function renderTV() {
  const pl = currentPlaylist();
  const sel = $('#playlist-select');
  sel.replaceChildren(...state.playlists.map((p) => el('option', { value: p.id, textContent: `${p.name} (${p.channels.length})`, selected: p === pl })));
  sel.hidden = !state.playlists.length;

  $('#tv-empty').hidden = state.playlists.length > 0;

  const groups = pl ? [...groupChannels(pl.channels).keys()] : [];
  const chipNames = [FAV, RECENT, ALL, ...groups];
  if (!chipNames.includes(state.group)) state.group = ALL;
  if (state.group === FAV && !state.favorites.size) state.group = ALL;
  $('#group-chips').replaceChildren(
    ...(state.playlists.length ? chipNames : []).map((g) => {
      const b = el('button', { className: 'chip' + (g === state.group ? ' active' : ''), textContent: g, role: 'tab' });
      b.addEventListener('click', () => {
        state.group = g;
        renderTV();
      });
      return b;
    }),
  );

  const list = visibleChannels();
  const grid = $('#channel-grid');
  const MAX = 600; // keep DOM light on car head units
  grid.replaceChildren(
    ...list.slice(0, MAX).map((ch, i) => channelCard(ch, list, i)),
    ...(list.length > MAX ? [el('p', { className: 'muted', textContent: `他 ${list.length - MAX} 件 — 検索で絞り込んでください` })] : []),
  );
  if (state.playlists.length && !list.length) grid.append(el('p', { className: 'muted', textContent: '該当するチャンネルがありません' }));
}

function channelCard(ch, list, index) {
  const logo = el('div', { className: 'logo' });
  if (ch.logo) {
    const img = el('img', { src: ch.logo, alt: '', loading: 'lazy', referrerPolicy: 'no-referrer' });
    img.onerror = () => logo.replaceChildren(initials(ch.name));
    logo.append(img);
  } else logo.append(initials(ch.name));
  const card = el(
    'button',
    { className: 'card' + (state.playing?.list[state.playing.index]?.id === ch.id ? ' playing' : '') },
    logo,
    el('div', { className: 'name', textContent: ch.name }),
    el('div', { className: 'group', textContent: ch.group }),
    state.favorites.has(ch.id) ? el('span', { className: 'fav', textContent: '★' }) : null,
  );
  card.addEventListener('click', () => playList(list, index));
  return card;
}

function initials(name) {
  return (name || '?').replace(/[^\p{L}\p{N}]/gu, '').slice(0, 2).toUpperCase() || '?';
}

$('#playlist-select').addEventListener('change', (e) => {
  state.currentPlaylistId = e.target.value;
  prefSet('currentPlaylist', state.currentPlaylistId);
  state.group = ALL;
  renderTV();
});
$('#search').addEventListener('input', (e) => {
  state.query = e.target.value;
  renderTV();
});
$('#load-demo-btn').addEventListener('click', () => addPlaylist({ name: 'デモ', text: DEMO_PLAYLIST }).catch((e) => toast(e.message)));

/* ---------------- Add playlist dialog ---------------- */
const dialog = $('#add-dialog');
$('#add-playlist-btn').addEventListener('click', () => {
  $('#add-form').reset();
  $('#add-error').hidden = true;
  dialog.showModal();
});
$('#add-form').addEventListener('submit', async (e) => {
  if (e.submitter?.value !== 'ok') return;
  e.preventDefault();
  const f = new FormData(e.target);
  const file = f.get('file');
  const btn = $('#add-submit');
  btn.disabled = true;
  btn.textContent = '読み込み中…';
  try {
    let text = String(f.get('text') || '').trim();
    if (!text && file && file.size) text = await file.text();
    const url = String(f.get('url') || '').trim();
    if (!text && !url) throw new Error('URL・ファイル・テキストのいずれかを指定してください');
    await addPlaylist({ name: String(f.get('name') || '').trim() || (file?.name ? file.name.replace(/\.m3u8?$/i, '') : ''), url, text });
    dialog.close();
  } catch (err) {
    const msg = err instanceof TypeError ? '取得できませんでした(CORS制限の可能性)。ファイルかテキストで読み込んでください。' : err.message;
    $('#add-error').textContent = msg;
    $('#add-error').hidden = false;
  } finally {
    btn.disabled = false;
    btn.textContent = '読み込む';
  }
});

/* ---------------- Player ---------------- */
const video = $('#video');
const player = $('#player');

function playList(list, index) {
  state.playing = { list, index };
  const ch = list[index];
  play(ch.url, ch.name, ch.logo);
  state.recent = [ch.id, ...state.recent.filter((id) => id !== ch.id)].slice(0, 30);
  prefSet('recent', state.recent);
  prefSet('lastChannel', ch.id);
  updateFavButton();
  $('#pl-prev').hidden = $('#pl-next').hidden = list.length < 2;
}

function isHls(url) {
  return /\.m3u8(\?|#|$)/i.test(url) || /\/hls\//i.test(url) || /format=m3u8/i.test(url);
}

function play(url, title, logo = '') {
  maybeWarn();
  stopPlayback();
  player.hidden = false;
  $('#pl-error').hidden = true;
  $('#pl-name').textContent = title || url;
  $('#pl-logo').hidden = !logo;
  if (logo) $('#pl-logo').src = logo;

  const Hls = window.Hls;
  const nativeHls = video.canPlayType('application/vnd.apple.mpegurl');
  if (isHls(url) && Hls && Hls.isSupported() && !nativeHls) {
    const hls = new Hls({ enableWorker: true, lowLatencyMode: true, backBufferLength: 30 });
    state.hls = hls;
    hls.on(Hls.Events.ERROR, (_e, data) => {
      if (!data.fatal) return;
      if (data.type === Hls.ErrorTypes.NETWORK_ERROR) {
        showPlayerError('ネットワークエラー。再接続しています…');
        hls.startLoad();
      } else if (data.type === Hls.ErrorTypes.MEDIA_ERROR) {
        hls.recoverMediaError();
      } else {
        showPlayerError('再生できませんでした: ' + data.details);
      }
    });
    hls.loadSource(url);
    hls.attachMedia(video);
  } else {
    video.src = url;
  }
  video.play().catch(() => {
    /* autoplay may need a user gesture; controls are visible */
  });
  revealBar();
}

function showPlayerError(msg) {
  const e = $('#pl-error');
  e.textContent = msg;
  e.hidden = false;
}

video.addEventListener('error', () => {
  if (!state.hls) showPlayerError('再生できませんでした。URL や形式を確認してください。');
});
video.addEventListener('playing', () => ($('#pl-error').hidden = true));

function stopPlayback() {
  if (state.hls) {
    state.hls.destroy();
    state.hls = null;
  }
  video.pause();
  video.removeAttribute('src');
  video.load();
}

function closePlayer() {
  stopPlayback();
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  player.hidden = true;
  renderTV();
}

function step(delta) {
  if (!state.playing) return;
  const { list } = state.playing;
  playList(list, (state.playing.index + delta + list.length) % list.length);
}

function updateFavButton() {
  const ch = state.playing?.list[state.playing.index];
  const b = $('#pl-fav');
  b.hidden = !ch?.id;
  b.textContent = ch && state.favorites.has(ch.id) ? '★' : '☆';
}

function toggleFav() {
  const ch = state.playing?.list[state.playing.index];
  if (!ch?.id) return;
  if (state.favorites.has(ch.id)) state.favorites.delete(ch.id);
  else state.favorites.add(ch.id);
  prefSet('favorites', [...state.favorites]);
  updateFavButton();
  toast(state.favorites.has(ch.id) ? 'お気に入りに追加しました' : 'お気に入りから削除しました');
}

function toggleFullscreen() {
  const target = player;
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  else if (target.requestFullscreen) target.requestFullscreen().catch(() => {});
  else if (video.webkitEnterFullscreen) video.webkitEnterFullscreen();
}

let barTimer;
function revealBar() {
  const bar = $('#player-bar');
  bar.classList.remove('hide');
  clearTimeout(barTimer);
  barTimer = setTimeout(() => !video.paused && bar.classList.add('hide'), 3500);
}
player.addEventListener('pointermove', revealBar);
player.addEventListener('pointerdown', revealBar);

$('#pl-close').addEventListener('click', closePlayer);
$('#pl-prev').addEventListener('click', () => step(-1));
$('#pl-next').addEventListener('click', () => step(1));
$('#pl-fav').addEventListener('click', toggleFav);
$('#pl-fs').addEventListener('click', toggleFullscreen);

document.addEventListener('keydown', (e) => {
  if (player.hidden) return;
  if (e.key === 'Escape') closePlayer();
  if (e.key === 'ArrowUp' || e.key === 'PageUp') step(-1);
  if (e.key === 'ArrowDown' || e.key === 'PageDown') step(1);
  if (e.key === 'f') toggleFullscreen();
});

let warned = false;
function maybeWarn() {
  if (warned || !prefGet('warn', true)) return;
  warned = true;
  toast('⚠️ 運転中は画面を注視しないでください。停車中にご利用ください。', 5000);
}

/* ---------------- Video view ---------------- */
function addVideoHistory(url) {
  state.videoHistory = [url, ...state.videoHistory.filter((u) => u !== url)].slice(0, 20);
  prefSet('videoHistory', state.videoHistory);
  renderVideoHistory();
}

function renderVideoHistory() {
  const ul = $('#video-history');
  if (!state.videoHistory.length) {
    ul.replaceChildren(el('li', {}, el('span', { className: 'muted', textContent: '履歴はまだありません' })));
    return;
  }
  ul.replaceChildren(
    ...state.videoHistory.map((url) => {
      const label = el('span', { className: 'grow', textContent: url });
      label.addEventListener('click', () => playUrl(url));
      const del = el('button', { className: 'btn icon', textContent: '✕', ariaLabel: '削除' });
      del.addEventListener('click', () => {
        state.videoHistory = state.videoHistory.filter((u) => u !== url);
        prefSet('videoHistory', state.videoHistory);
        renderVideoHistory();
      });
      return el('li', {}, el('span', { textContent: '▶' }), label, del);
    }),
  );
}

function playUrl(url) {
  state.playing = { list: [{ id: '', name: url, url, logo: '' }], index: 0 };
  play(url, guessPlaylistName(url) || url);
  updateFavButton();
  $('#pl-prev').hidden = $('#pl-next').hidden = true;
}

$('#video-play-btn').addEventListener('click', () => {
  const url = $('#video-url').value.trim();
  if (!url) return toast('URLを入力してください');
  if (/\.m3u$/i.test(url) || /type=m3u(?!8)/i.test(url)) {
    addPlaylist({ url }).then(() => showView('tv')).catch((e) => toast(e.message));
    return;
  }
  addVideoHistory(url);
  playUrl(url);
});
$('#video-url').addEventListener('keydown', (e) => e.key === 'Enter' && $('#video-play-btn').click());
$('#video-file').addEventListener('change', (e) => {
  const file = e.target.files[0];
  if (!file) return;
  state.playing = { list: [{ id: '', name: file.name, url: '', logo: '' }], index: 0 };
  play(URL.createObjectURL(file), file.name);
  updateFavButton();
  $('#pl-prev').hidden = $('#pl-next').hidden = true;
});

/* ---------------- Browser view ---------------- */
const frame = $('#br-frame');
const browserHistory = [];

function normalizeUrl(input) {
  const s = input.trim();
  if (!s) return '';
  if (/^https?:\/\//i.test(s)) return s;
  if (/^[\w-]+(\.[\w-]+)+(:\d+)?(\/.*)?$/.test(s)) return 'https://' + s;
  return 'https://www.google.com/search?igu=1&q=' + encodeURIComponent(s);
}

function navigate(input, push = true) {
  const url = normalizeUrl(input);
  if (!url) return;
  if (push) browserHistory.push(url);
  $('#br-url').value = url;
  $('#br-homepage').hidden = true;
  frame.hidden = false;
  frame.src = url;
  prefSet('lastUrl', url);
}

function browserHome() {
  frame.hidden = true;
  frame.src = 'about:blank';
  $('#br-homepage').hidden = false;
  $('#br-url').value = '';
}

function renderBookmarks() {
  const bms = prefGet('bookmarks', DEFAULT_BOOKMARKS);
  $('#bookmarks').replaceChildren(
    ...bms.map((b) => {
      const n = el('button', { className: 'bookmark' }, el('span', { className: 'bm-ico', textContent: b.name[0], style: `background:${b.color || '#444'}` }), el('span', { textContent: b.name }));
      n.addEventListener('click', () => navigate(b.url));
      return n;
    }),
  );
}

$('#br-go').addEventListener('click', () => navigate($('#br-url').value));
$('#br-url').addEventListener('keydown', (e) => e.key === 'Enter' && navigate($('#br-url').value));
$('#br-home').addEventListener('click', browserHome);
$('#br-back').addEventListener('click', () => {
  browserHistory.pop();
  const prev = browserHistory[browserHistory.length - 1];
  if (prev) navigate(prev, false);
  else browserHome();
});
$('#br-external').addEventListener('click', () => {
  const url = normalizeUrl($('#br-url').value);
  if (url) window.open(url, '_blank', 'noopener');
});

/* ---------------- Mirror view ---------------- */
function defaultMirrorHost() {
  // When this page is served by the CarTV iPhone app, the phone is the page's host.
  if (location.port === '8080' && location.hostname) return location.hostname;
  return prefGet('mirrorHost', '172.20.10.1');
}

function connectMirror() {
  const host = $('#mirror-host').value.trim();
  if (!host) return toast('IPアドレスを入力してください');
  prefSet('mirrorHost', host);
  const img = $('#mirror-img');
  const status = $('#mirror-status');
  status.textContent = `${host} に接続中…`;
  img.onload = () => {
    $('#mirror-help').hidden = true;
    img.hidden = false;
  };
  img.onerror = () => {
    img.hidden = true;
    $('#mirror-help').hidden = false;
    status.textContent = '接続できませんでした。スマホでブロードキャストが開始されているか、同じネットワークにいるか確認してください。';
  };
  const base = /:\d+$/.test(host) ? host : host + ':8081';
  img.src = `http://${base}/stream.mjpg?t=${Date.now()}`;
}

$('#mirror-connect').addEventListener('click', connectMirror);
$('#mirror-full').addEventListener('click', () => {
  const stage = $('#mirror-stage');
  if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  else stage.requestFullscreen?.().catch(() => {});
});

/* ---------------- Settings ---------------- */
function renderPlaylistList() {
  const ul = $('#playlist-list');
  if (!state.playlists.length) {
    ul.replaceChildren(el('li', {}, el('span', { className: 'muted', textContent: 'プレイリストはありません' })));
    return;
  }
  ul.replaceChildren(
    ...state.playlists.map((pl) => {
      const info = el(
        'div',
        { className: 'grow' },
        el('div', { textContent: pl.name }),
        el('div', { className: 'sub', textContent: `${pl.channels.length} チャンネル・${new Date(pl.updatedAt).toLocaleString('ja-JP')}${pl.url ? '・' + pl.url : ''}` }),
      );
      const refresh = el('button', { className: 'btn', textContent: '更新', disabled: !pl.url });
      refresh.addEventListener('click', () => refreshPlaylist(pl).catch((e) => toast('更新失敗: ' + e.message)));
      const del = el('button', { className: 'btn danger', textContent: '削除' });
      del.addEventListener('click', () => confirm(`「${pl.name}」を削除しますか?`) && removePlaylist(pl));
      return el('li', {}, info, refresh, del);
    }),
  );
}

$('#opt-resume').checked = prefGet('resume', false);
$('#opt-resume').addEventListener('change', (e) => prefSet('resume', e.target.checked));
$('#opt-warn').checked = prefGet('warn', true);
$('#opt-warn').addEventListener('change', (e) => prefSet('warn', e.target.checked));

async function syncFromPhone(silent = false) {
  try {
    const res = await fetch('/api/playlists', { cache: 'no-store' });
    if (!res.ok) throw new Error('HTTP ' + res.status);
    const remote = await res.json(); // [{id, name, url, text}]
    let added = 0;
    for (const r of remote) {
      const id = 'phone-' + r.id;
      const parsed = parseM3U(r.text || '');
      const existing = state.playlists.find((p) => p.id === id);
      const pl = { id, name: r.name, url: r.url || '', channels: parsed.channels, updatedAt: Date.now() };
      if (existing) Object.assign(existing, pl);
      else {
        state.playlists.push(pl);
        added++;
      }
    }
    await savePlaylists();
    if (!state.currentPlaylistId && state.playlists[0]) state.currentPlaylistId = state.playlists[0].id;
    renderTV();
    renderPlaylistList();
    if (!silent || added) toast(`スマホから ${remote.length} 件のプレイリストを同期しました`);
  } catch {
    if (!silent) toast('スマホに接続できませんでした(CarTV アプリから配信中のときのみ利用できます)');
  }
}
$('#sync-phone').addEventListener('click', () => syncFromPhone(false));

$('#reset-all').addEventListener('click', async () => {
  if (!confirm('プレイリスト・お気に入り・履歴をすべて削除しますか?')) return;
  await idbClear();
  prefClear();
  location.reload();
});

/* ---------------- Boot ---------------- */
async function boot() {
  state.playlists = (await idbGet('playlists')) || [];
  renderTV();
  renderVideoHistory();
  renderBookmarks();
  $('#mirror-host').value = defaultMirrorHost();
  showView(prefGet('view', 'tv'));

  if (location.port === '8080') syncFromPhone(true);

  if (prefGet('resume', false)) {
    const last = allChannels().get(prefGet('lastChannel', ''));
    if (last) {
      const pl = state.playlists.find((p) => p.channels.includes(last));
      playList(pl.channels, pl.channels.indexOf(last));
    }
  }

  if ('serviceWorker' in navigator && location.protocol === 'https:') {
    navigator.serviceWorker.register('sw.js').catch(() => {});
  }
}
boot();
