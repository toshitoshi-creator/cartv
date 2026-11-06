// M3U / M3U8 (IPTV) playlist parser.
// Supports #EXTM3U header attributes, #EXTINF with key="value" attributes
// (tvg-id, tvg-name, tvg-logo, group-title ...), #EXTGRP, and #EXTVLCOPT
// http-user-agent / http-referrer options.

const ATTR_RE = /([a-zA-Z0-9_-]+)\s*=\s*"([^"]*)"/g;

function parseAttributes(text) {
  const attrs = {};
  let m;
  ATTR_RE.lastIndex = 0;
  while ((m = ATTR_RE.exec(text)) !== null) {
    attrs[m[1].toLowerCase()] = m[2];
  }
  return attrs;
}

// Find the comma that separates attributes from the title, ignoring commas inside quotes.
function splitExtinf(body) {
  let inQuote = false;
  for (let i = 0; i < body.length; i++) {
    const c = body[i];
    if (c === '"') inQuote = !inQuote;
    else if (c === ',' && !inQuote) return [body.slice(0, i), body.slice(i + 1)];
  }
  return [body, ''];
}

/**
 * @param {string} text playlist contents
 * @returns {{ attributes: Record<string,string>, channels: Array<{id:string,name:string,url:string,logo:string,group:string,tvgId:string,duration:number,userAgent?:string,referrer?:string}> }}
 */
export function parseM3U(text) {
  const lines = String(text).replace(/^﻿/, '').split(/\r?\n/);
  const result = { attributes: {}, channels: [] };
  let pending = null;
  let pendingGroup = '';
  let opts = {};

  for (const raw of lines) {
    const line = raw.trim();
    if (!line) continue;

    if (line.startsWith('#EXTM3U')) {
      result.attributes = parseAttributes(line);
      continue;
    }
    if (line.startsWith('#EXTINF:')) {
      const [left, title] = splitExtinf(line.slice(8));
      const attrs = parseAttributes(left);
      const duration = parseFloat(left);
      pending = {
        name: (title || attrs['tvg-name'] || '').trim(),
        logo: attrs['tvg-logo'] || '',
        group: attrs['group-title'] || '',
        tvgId: attrs['tvg-id'] || '',
        duration: Number.isFinite(duration) ? duration : -1,
      };
      continue;
    }
    if (line.startsWith('#EXTGRP:')) {
      pendingGroup = line.slice(8).trim();
      continue;
    }
    if (line.startsWith('#EXTVLCOPT:')) {
      const opt = line.slice(11);
      const eq = opt.indexOf('=');
      if (eq > 0) {
        const key = opt.slice(0, eq).trim().toLowerCase();
        const val = opt.slice(eq + 1).trim();
        if (key === 'http-user-agent') opts.userAgent = val;
        if (key === 'http-referrer' || key === 'http-referer') opts.referrer = val;
      }
      continue;
    }
    if (line.startsWith('#')) continue;

    // A URL line.
    const ch = pending || { name: '', logo: '', group: '', tvgId: '', duration: -1 };
    if (!ch.group && pendingGroup) ch.group = pendingGroup;
    if (!ch.name) ch.name = guessName(line);
    result.channels.push({
      id: hash(line + '|' + ch.name),
      ...ch,
      group: ch.group || '未分類',
      url: line,
      ...opts,
    });
    pending = null;
    pendingGroup = '';
    opts = {};
  }
  return result;
}

function guessName(url) {
  try {
    const u = new URL(url);
    const last = u.pathname.split('/').filter(Boolean).pop() || u.hostname;
    return decodeURIComponent(last).replace(/\.(m3u8?|ts|mp4)$/i, '');
  } catch {
    return url;
  }
}

export function hash(str) {
  let h = 2166136261;
  for (let i = 0; i < str.length; i++) {
    h ^= str.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0).toString(36);
}

/** Group channels preserving first-seen order. */
export function groupChannels(channels) {
  const map = new Map();
  for (const ch of channels) {
    if (!map.has(ch.group)) map.set(ch.group, []);
    map.get(ch.group).push(ch);
  }
  return map;
}
