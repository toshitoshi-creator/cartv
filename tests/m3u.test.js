import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseM3U, groupChannels } from '../web/js/m3u.js';

const sample = `#EXTM3U x-tvg-url="http://epg.example/guide.xml"
#EXTINF:-1 tvg-id="news.jp" tvg-name="News" tvg-logo="http://x/logo.png" group-title="ニュース",News, Japan
http://example.com/news/index.m3u8
#EXTINF:-1 group-title="Sports" tvg-name="Sports One",
#EXTVLCOPT:http-user-agent=MyAgent/1.0
#EXTVLCOPT:http-referrer=http://ref.example/
https://example.com/sports.m3u8

#EXTINF:120,Movie Clip
#EXTGRP:Movies
https://example.com/movies/clip.mp4
https://example.com/live/raw_stream.m3u8
`;

test('parses header attributes', () => {
  const r = parseM3U(sample);
  assert.equal(r.attributes['x-tvg-url'], 'http://epg.example/guide.xml');
});

test('parses channels with attributes and titles containing commas', () => {
  const { channels } = parseM3U(sample);
  assert.equal(channels.length, 4);
  assert.deepEqual(
    { name: channels[0].name, logo: channels[0].logo, group: channels[0].group, tvgId: channels[0].tvgId },
    { name: 'News, Japan', logo: 'http://x/logo.png', group: 'ニュース', tvgId: 'news.jp' },
  );
});

test('falls back to tvg-name and reads VLC options', () => {
  const ch = parseM3U(sample).channels[1];
  assert.equal(ch.name, 'Sports One');
  assert.equal(ch.userAgent, 'MyAgent/1.0');
  assert.equal(ch.referrer, 'http://ref.example/');
});

test('EXTGRP, duration and bare URLs', () => {
  const { channels } = parseM3U(sample);
  assert.equal(channels[2].group, 'Movies');
  assert.equal(channels[2].duration, 120);
  assert.equal(channels[3].name, 'raw_stream');
  assert.equal(channels[3].group, '未分類');
  assert.equal(channels[3].userAgent, undefined);
});

test('handles BOM and CRLF, groups in order', () => {
  const r = parseM3U('﻿#EXTM3U\r\n#EXTINF:-1 group-title="B",b\r\nhttp://b\r\n#EXTINF:-1 group-title="A",a\r\nhttp://a\r\n#EXTINF:-1 group-title="B",b2\r\nhttp://b2\r\n');
  assert.deepEqual([...groupChannels(r.channels).keys()], ['B', 'A']);
  assert.equal(r.channels.length, 3);
});
