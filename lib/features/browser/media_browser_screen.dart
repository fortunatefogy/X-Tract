import 'package:hugeicons/hugeicons.dart';
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../../models/media_item.dart';
import '../../services/adblock_service.dart';
import '../../services/bookmarks_service.dart';
import '../../services/browser_session_service.dart';
import '../../services/challenge_hosts.dart';
import '../../services/dash_downloader.dart';
import '../../services/device_resources.dart';
import '../../services/download_service.dart';
import '../../services/hls_downloader.dart';
import '../../services/history_service.dart';
import '../../services/media_downloader.dart';
import '../../services/library_folders.dart';
import '../../services/media_extractor.dart';
import '../../services/notification_service.dart';
import '../../services/platform_extractor.dart';
import '../../services/settings_service.dart';
import '../../services/storage_service.dart';
import '../../services/suggestions_service.dart';
import '../../services/tiktok_resolver.dart';
import '../../services/detection_log_service.dart';
import '../../services/vpn_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/media_thumbnail.dart';
import '../bookmarks/bookmarks_screen.dart';
import '../downloads/downloads_screen.dart';
import 'browser_home_page.dart';
import '../downloads/remote_preview_screen.dart';
import '../history/history_screen.dart';
import '../library/folder_picker.dart';
import '../settings/settings_screen.dart';

class MediaBrowserScreen extends StatefulWidget {
  const MediaBrowserScreen({required this.initialUrl, super.key});

  final String initialUrl;

  @override
  State<MediaBrowserScreen> createState() => _MediaBrowserScreenState();
}

class _MediaBrowserScreenState extends State<MediaBrowserScreen>
    with WidgetsBindingObserver {
  static const _desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/149.0.0.0 Safari/537.36';
  static const _mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 16) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/149.0.0.0 Mobile Safari/537.36';

  static const _webrtcBlockScript = r'''(() => {
    try {
      const blocked = function () {
        throw new DOMException('WebRTC is disabled by Comet.', 'NotAllowedError');
      };
      const Stub = function () {
        this.createDataChannel = blocked;
        this.createOffer = blocked;
        this.createAnswer = blocked;
        this.setLocalDescription = blocked;
        this.setRemoteDescription = blocked;
        this.addIceCandidate = blocked;
        this.getStats = function () { return Promise.resolve(new Map()); };
        this.close = function () {};
        this.addEventListener = function () {};
        this.removeEventListener = function () {};
      };
      window.RTCPeerConnection = Stub;
      window.webkitRTCPeerConnection = Stub;
      window.mozRTCPeerConnection = Stub;
    } catch (_) {}
  })()''';

  static const _popupGuardScript = r'''(() => {
    if (window.__linkyPopupGuard) return;
    window.__linkyPopupGuard = true;
    let lastClickHref = '';
    let lastClickAt = 0;
    try {
      window.open = function (url) {
        try {
          if (!url) return null;
          const target = new URL(String(url), location.href).href;
          const recentClick = Date.now() - lastClickAt < 2000;
          const sameAsClick = lastClickHref &&
            (target === lastClickHref || new URL(lastClickHref).host === new URL(target).host);
          if (!recentClick || !sameAsClick) return null;
          try {
            window.flutter_inappwebview?.callHandler('linkyOpenTab', target);
          } catch (_) {}
        } catch (_) {}
        return null;
      };
    } catch (_) {}
    try {
      document.addEventListener('click', function (event) {
        try {
          const anchor = event.target && event.target.closest ? event.target.closest('a[href]') : null;
          if (!anchor) return;
          const resolved = new URL(anchor.href, location.href);
          const target = String(anchor.getAttribute('target') || '').toLowerCase();
          if (event.isTrusted && /^https?:/i.test(resolved.href)) {
            lastClickHref = resolved.href;
            lastClickAt = Date.now();
            try {
              window.flutter_inappwebview?.callHandler(
                'linkyClickedLink',
                JSON.stringify({url: resolved.href, ts: Date.now()})
              );
            } catch (_) {}
          }
          if (target !== '_blank' && target !== '_new') return;
          if (!event.isTrusted) {
            event.preventDefault();
            event.stopImmediatePropagation();
          }
        } catch (_) {}
      }, true);
    } catch (_) {}
  })()''';

  static const _scriptAdBlockScript = r'''(() => {
    if (window.__linkyScriptAdBlock) return;
    window.__linkyScriptAdBlock = true;
    const decisions = Object.create(null);
    let decisionCount = 0;

    const callBlock = (url, method) => {
      try {
        if (window.__linkyAdBlockEnabled !== true) return Promise.resolve(false);
        const bridge = window.flutter_inappwebview;
        if (!bridge || typeof bridge.callHandler !== 'function') {
          return Promise.resolve(false);
        }
        const key = method + ' ' + url;
        if (key in decisions) return Promise.resolve(decisions[key]);
        const pending = bridge.callHandler(
          'linkyShouldBlock',
          url,
          method,
          location.href
        );
        const timeout = new Promise((resolve) => {
          setTimeout(() => resolve(false), 1500);
        });
        return Promise.race([pending, timeout])
          .then((value) => {
            const blocked = value === true || value === 'true';
            decisions[key] = blocked;
            decisionCount += 1;
            if (decisionCount > 800) {
              for (const stored in decisions) delete decisions[stored];
              decisionCount = 0;
            }
            return blocked;
          })
          .catch(() => false);
      } catch (_) {
        return Promise.resolve(false);
      }
    };

    const resolveUrl = (value) => {
      try {
        if (!value) return '';
        const href = typeof value === 'string'
          ? value
          : String(value.url || value);
        if (!href) return '';
        const resolved = new URL(href, location.href);
        if (resolved.protocol !== 'http:' && resolved.protocol !== 'https:') {
          return '';
        }
        return resolved.href;
      } catch (_) {
        return '';
      }
    };

    try {
      const originalFetch = window.fetch;
      if (typeof originalFetch === 'function') {
        window.fetch = function (input, init) {
          const args = arguments;
          const target = resolveUrl(input);
          if (!target) return originalFetch.apply(this, args);
          const method = String(
            (init && init.method) || (input && input.method) || 'GET'
          ).toUpperCase();
          return callBlock(target, method).then((blocked) => {
            if (blocked) {
              try {
                return new Response(null, {
                  status: 204,
                  statusText: 'No Content',
                });
              } catch (_) {
                return Promise.reject(
                  new DOMException('Blocked by Comet.', 'AbortError')
                );
              }
            }
            return originalFetch.apply(this, args);
          });
        };
      }
    } catch (_) {}

    try {
      const XHR = window.XMLHttpRequest;
      if (XHR && XHR.prototype) {
        const originalOpen = XHR.prototype.open;
        const originalSend = XHR.prototype.send;
        XHR.prototype.open = function (method, url) {
          try {
            this.__linkyMethod = String(method || 'GET').toUpperCase();
            this.__linkyUrl = resolveUrl(url);
          } catch (_) {}
          return originalOpen.apply(this, arguments);
        };
        XHR.prototype.send = function () {
          const xhr = this;
          const args = arguments;
          const target = xhr.__linkyUrl;
          if (!target) return originalSend.apply(xhr, args);
          callBlock(target, xhr.__linkyMethod || 'GET').then((blocked) => {
            if (blocked) {
              try { xhr.abort(); } catch (_) {}
              try { xhr.dispatchEvent(new Event('error')); } catch (_) {}
              try { xhr.dispatchEvent(new Event('loadend')); } catch (_) {}
              return;
            }
            try { originalSend.apply(xhr, args); } catch (_) {}
          }).catch(() => {
            try { originalSend.apply(xhr, args); } catch (_) {}
          });
        };
      }
    } catch (_) {}

    try {
      if (navigator.sendBeacon) {
        const originalBeacon = navigator.sendBeacon.bind(navigator);
        navigator.sendBeacon = function (url, data) {
          const target = resolveUrl(url);
          if (!target) return originalBeacon(url, data);
          callBlock(target, 'POST').then((blocked) => {
            if (!blocked) {
              try { originalBeacon(url, data); } catch (_) {}
            }
          }).catch(() => {
            try { originalBeacon(url, data); } catch (_) {}
          });
          return true;
        };
      }
    } catch (_) {}
  })()''';

  static const _monitorHooksScript = r'''(() => {
    if (!window.__linkyMediaHooks) {
      window.__linkyMediaHooks = true;
      const report = (url, type, details) => { try { window.flutter_inappwebview?.callHandler('linkyFoundMedia', JSON.stringify({url, type, page: location.href, ...(details || {})})); } catch (_) {} };
      const mediaExtRe = /\.(m3u8|m3u|mpd|mp4|m4v|webm|mov|m4s|mp3|m4a|aac|ogg|oga|opus|wav|flac)(?:$|[?#])/i;
      const mimeForUrl = (path) => {
        const p = String(path || '').toLowerCase();
        if (p.endsWith('.m3u8') || p.endsWith('.m3u')) return 'application/vnd.apple.mpegurl';
        if (p.endsWith('.mpd')) return 'application/dash+xml';
        if (/\.(mp3|m4a|aac|ogg|oga|opus|wav|flac)$/.test(p)) return 'audio/mpeg';
        return 'video/mp4';
      };
      const reportMediaUrl = (raw, extra) => {
        try {
          if (!raw || typeof raw !== 'string' || raw.length > 4096) return;
          const clean = raw.replace(/\\u0026/gi, '&').replace(/\\\//g, '/').replace(/\\\\/g, '\\');
          const u = new URL(clean, location.href);
          if (!/^https?:$/.test(u.protocol) || !mediaExtRe.test(u.pathname)) return;
          const details = Object.assign({foundIn: 'JSON response'}, extra || {});
          if (typeof details.thumbnail === 'string') {
            try { details.thumbnail = new URL(details.thumbnail, location.href).href; } catch (_) { delete details.thumbnail; }
          }
          if (details.thumbnail) window.__linkyLastThumbnail = details.thumbnail;
          report(u.href, mimeForUrl(u.pathname), details);
        } catch (_) {}
      };
      let jsonScans = 0;
      const scanJson = (text) => {
        if (!text || typeof text !== 'string' || text.length > 524288) return;
        let nodes = 0;
        const visit = (value) => {
          if (nodes++ > 4000) return;
          if (Array.isArray(value)) {
            for (let i = 0; i < value.length && nodes < 4000; i++) visit(value[i]);
            return;
          }
          if (!value || typeof value !== 'object') return;
          const thumb = typeof value.thumbnail === 'string' ? value.thumbnail
            : typeof value.poster === 'string' ? value.poster
            : typeof value.image === 'string' ? value.image : null;
          const title = typeof value.title === 'string' ? value.title : null;
          const extra = {};
          if (thumb) extra.thumbnail = thumb;
          if (title) extra.title = title;
          for (const key of Object.keys(value)) {
            const child = value[key];
            if (typeof child === 'string') {
              if (mediaExtRe.test(child) && /^(https?:\/\/|\/)/.test(child)) {
                reportMediaUrl(child, extra);
              }
            } else if (child && typeof child === 'object') {
              visit(child);
            }
          }
        };
        try { visit(JSON.parse(text)); } catch (_) {}
      };
      const originalFetch = window.fetch;
      window.fetch = async function(...args) {
        const response = await originalFetch.apply(this, args);
        try {
          const type = response.headers.get('content-type') || '';
          if (/video|audio|image|mpegurl|dash\+xml|pdf|msword|officedocument/i.test(type)) {
            const length = Number(response.headers.get('content-length')) || 0;
            report(response.url, type, length > 0 ? {size: length} : undefined);
          }
          if (/json/i.test(type) && jsonScans < 30) {
            const length = Number(response.headers.get('content-length')) || 0;
            if (!length || length <= 524288) {
              jsonScans++;
              response.clone().text().then(scanJson).catch(function () {});
            }
          }
        } catch (_) {}
        return response;
      };
      const originalOpen = XMLHttpRequest.prototype.open;
      XMLHttpRequest.prototype.open = function(method, url, ...rest) {
        this.__linkyUrl = url;
        this.addEventListener('load', function() {
          try {
            const type = this.getResponseHeader('content-type') || '';
            if (/video|audio|image|mpegurl|dash\+xml|pdf|msword|officedocument/i.test(type)) {
              const length = Number(this.getResponseHeader('content-length')) || 0;
              report(new URL(this.responseURL || this.__linkyUrl, location.href).href, type, length > 0 ? {size: length} : undefined);
            }
            if (/json/i.test(type) && jsonScans < 30 &&
                this.responseType !== 'blob' && this.responseType !== 'arraybuffer') {
              jsonScans++;
              scanJson(this.responseText);
            }
          } catch (_) {}
        });
        return originalOpen.call(this, method, url, ...rest);
      };
      const sizeFor = (url) => {
        try {
          const entries = performance.getEntriesByName(url);
          const entry = entries[entries.length - 1];
          const bytes = entry ? Math.round(entry.encodedBodySize || entry.transferSize || 0) : 0;
          return bytes > 0 ? bytes : null;
        } catch (_) {
          return null;
        }
      };
      const posterFor = (element) => {
        try {
          if (element.poster) return new URL(element.poster, location.href).href;
          let node = element;
          for (let i = 0; i < 4 && node; i++, node = node.parentElement) {
            const img = node.querySelector ? node.querySelector('img') : null;
            const src = img && (img.currentSrc || img.src);
            if (src) return new URL(src, location.href).href;
          }
        } catch (_) {}
        return window.__linkyLastThumbnail || null;
      };
      const visibleArea = (el) => {
        try {
          const r = el.getBoundingClientRect();
          const w = Math.max(0, Math.min(r.right, window.innerWidth) - Math.max(r.left, 0));
          const h = Math.max(0, Math.min(r.bottom, window.innerHeight) - Math.max(r.top, 0));
          return w * h;
        } catch (_) { return 0; }
      };
      const isVisiblePlaying = (element) => {
        try {
          if (!element || element.paused || element.ended || element.readyState < 2) return false;
          const area = visibleArea(element);
          if (area <= 0) return false;
          let larger = 0;
          document.querySelectorAll('video').forEach(v => {
            if (v === element || v.paused || v.ended || v.readyState < 2) return;
            const a = visibleArea(v);
            if (a > larger) larger = a;
          });
          return area >= larger;
        } catch (_) { return false; }
      };
      const clipUrlFor = (element) => {
        try {
          let node = element;
          for (let i = 0; i < 10 && node; i++, node = node.parentElement) {
            if (node.tagName === 'A') {
              const href = node.getAttribute('href') || node.href || '';
              if (/\/status\/|\/reel\/|\/watch\/?\?v=|\/videos?\//.test(href)) {
                return new URL(href, location.href).href;
              }
            }
          }
        } catch (_) {}
        return null;
      };
      const reportMedia = (element) => {
        try {
          if (!element || !element.currentSrc) return;
          const kind = element.tagName === 'AUDIO' ? 'audio' : 'video';
          report(element.currentSrc, '', {
            kind,
            isPlaying: kind === 'video' && isVisiblePlaying(element),
            page: clipUrlFor(element) || location.href,
            foundIn: 'media element',
            durationSeconds: Number.isFinite(element.duration) ? element.duration : null,
            size: sizeFor(element.currentSrc),
            thumbnail: posterFor(element),
            width: Number(element.videoWidth) || null,
            height: Number(element.videoHeight) || null,
            mseId: (window.__linkyMseUrlIds && window.__linkyMseUrlIds[element.currentSrc]) || null
          });
        } catch (_) {}
      };
      try {
        const originalPlay = HTMLMediaElement.prototype.play;
        HTMLMediaElement.prototype.play = function() {
          reportMedia(this);
          return originalPlay.apply(this, arguments);
        };
      } catch (_) {}
      try {
        ['play', 'pause', 'ended', 'loadedmetadata', 'durationchange', 'loadeddata'].forEach(name => {
          document.addEventListener(name, event => {
            if (event.target instanceof HTMLMediaElement) reportMedia(event.target);
          }, true);
        });
      } catch (_) {}
      try {
        let scrollTimer = null;
        const reportVisiblePlaying = () => {
          let best = null;
          let bestArea = 0;
          document.querySelectorAll('video').forEach(v => {
            if (v.paused || v.ended || v.readyState < 2) return;
            const area = visibleArea(v);
            if (area > bestArea) { bestArea = area; best = v; }
          });
          if (best) reportMedia(best);
        };
        window.addEventListener('scroll', () => {
          if (scrollTimer) clearTimeout(scrollTimer);
          scrollTimer = setTimeout(reportVisiblePlaying, 250);
        }, true);
        if (!window.__linkyVisibleTimer) {
          window.__linkyVisibleTimer = setInterval(reportVisiblePlaying, 2500);
        }
      } catch (_) {}
      try {
        if (!window.__linkyMseHooks && window.MediaSource) {
          window.__linkyMseHooks = true;
          const mseIds = new WeakMap();
          const urlIds = Object.create(null);
          window.__linkyMseUrlIds = urlIds;
          const stopped = Object.create(null);
          const maxBytes = 256 * 1024 * 1024;
          let nextId = 1;
          let nextTrack = 1;
          const send = (handler, ...args) => {
            try {
              const bridge = window.flutter_inappwebview;
              return bridge ? bridge.callHandler(handler, ...args) : Promise.resolve();
            } catch (_) {
              return Promise.resolve();
            }
          };
          const idFor = (mediaSource) => {
            let id = mseIds.get(mediaSource);
            if (!id) {
              id = 'mse' + (nextId++);
              mseIds.set(mediaSource, id);
            }
            return id;
          };
          const hookBuffer = (mediaSource, buffer, mime) => {
            if (!mime || !/^(video|audio)\//i.test(mime)) return;
            const sessionId = idFor(mediaSource);
            const trackId = sessionId + '-' + (nextTrack++);
            const kind = /^audio\//i.test(mime) ? 'audio' : 'video';
            const state = { bytes: 0, stopped: false, queue: Promise.resolve() };
            send('linkyMseStart', JSON.stringify({ id: sessionId, trackId, kind, mime }));
            const originalAppend = buffer.appendBuffer.bind(buffer);
            buffer.appendBuffer = function(data) {
              try {
                if (!state.stopped && !stopped[sessionId] && data) {
                  const view = ArrayBuffer.isView(data)
                    ? new Uint8Array(data.buffer, data.byteOffset, data.byteLength)
                    : new Uint8Array(data);
                  if (state.bytes + view.length > maxBytes) {
                    state.stopped = true;
                    send('linkyMseEnd', trackId);
                  } else {
                    state.bytes += view.length;
                    const copy = new Uint8Array(view);
                    state.queue = state.queue.then(async () => {
                      const step = 256 * 1024;
                      for (let offset = 0; offset < copy.length; offset += step) {
                        const part = copy.subarray(offset, offset + step);
                        let binary = '';
                        for (let i = 0; i < part.length; i++) {
                          binary += String.fromCharCode(part[i]);
                        }
                        await send('linkyMseChunk', trackId, btoa(binary));
                      }
                    }).catch(() => {});
                  }
                }
              } catch (_) {}
              return originalAppend(data);
            };
          };
          const originalAdd = MediaSource.prototype.addSourceBuffer;
          MediaSource.prototype.addSourceBuffer = function(mime) {
            const buffer = originalAdd.apply(this, arguments);
            try { hookBuffer(this, buffer, String(mime || '')); } catch (_) {}
            return buffer;
          };
          const originalEnd = MediaSource.prototype.endOfStream;
          MediaSource.prototype.endOfStream = function() {
            try {
              const id = mseIds.get(this);
              if (id) {
                stopped[id] = true;
                send('linkyMseEndAll', id);
              }
            } catch (_) {}
            return originalEnd.apply(this, arguments);
          };
          const originalCreate = URL.createObjectURL;
          URL.createObjectURL = function(object) {
            const url = originalCreate.apply(this, arguments);
            try {
              if (object instanceof MediaSource) {
                const id = idFor(object);
                urlIds[url] = id;
                send('linkyMseUrl', JSON.stringify({ url, id }));
              }
            } catch (_) {}
            return url;
          };
        }
      } catch (_) {}
    }
  })()''';

  static const _monitorScanScript = r'''(() => {
    const found = new Map();
    const add = (url, kind, details = {}) => {
      if (!url || typeof url !== 'string') return;
      try {
        const resolved = new URL(url, document.baseURI).href;
        if (!/^(https?:|blob:)/i.test(resolved)) return;
        const previous = found.get(resolved) || {};
        const merged = {url: resolved, kind, ...previous, ...details};
        if (!('isPlaying' in details) && 'isPlaying' in previous) merged.isPlaying = previous.isPlaying;
        if (!('foundIn' in details) && 'foundIn' in previous) merged.foundIn = previous.foundIn;
        found.set(resolved, merged);
      } catch (_) {}
    };
    add(location.href, 'page');
    const roots = [];
    let rootBudget = 6000;
    const collectRoots = (root, depth) => {
      if (!root || depth > 3 || roots.length > 16 || rootBudget <= 0) return;
      roots.push(root);
      let nodes = [];
      try { nodes = Array.from(root.querySelectorAll('*')); } catch (_) { return; }
      for (const node of nodes) {
        if (rootBudget-- <= 0) break;
        try {
          if (node.shadowRoot) collectRoots(node.shadowRoot, depth + 1);
        } catch (_) {}
        if (node.tagName === 'IFRAME') {
          try {
            const inner = node.contentDocument;
            if (inner) collectRoots(inner, depth + 1);
          } catch (_) {}
        }
      }
    };
    collectRoots(document, 0);
    const all = selector => roots.flatMap(root => { try { return Array.from(root.querySelectorAll(selector)); } catch (_) { return []; } });
    const visibleArea = (el) => {
      try {
        const r = el.getBoundingClientRect();
        const w = Math.max(0, Math.min(r.right, window.innerWidth) - Math.max(r.left, 0));
        const h = Math.max(0, Math.min(r.bottom, window.innerHeight) - Math.max(r.top, 0));
        return w * h;
      } catch (_) { return 0; }
    };
    const pickPlayingVideo = () => {
      let best = null;
      let bestArea = 0;
      all('video').forEach(v => {
        if (v.paused || v.ended || v.readyState < 2) return;
        const area = visibleArea(v);
        if (area > bestArea) { bestArea = area; best = v; }
      });
      return best;
    };
    const playingVideo = pickPlayingVideo();
    const addSrcset = (value, kind) => {
      let best = null;
      let bestScore = -1;
      String(value || '').split(',').forEach(part => {
        const pieces = part.trim().split(/\s+/);
        if (!pieces[0]) return;
        let score = 1;
        const descriptor = (pieces[1] || '').toLowerCase();
        if (descriptor.endsWith('w')) score = parseFloat(descriptor) || 1;
        else if (descriptor.endsWith('x')) score = (parseFloat(descriptor) || 1) * 1000;
        if (score > bestScore) { bestScore = score; best = pieces[0]; }
      });
      if (best) add(best, kind);
    };
    const hasPlayingVideo = playingVideo !== null;
    const sizeByName = Object.create(null);
    try {
      performance.getEntriesByType('resource').forEach(entry => {
        const bytes = Math.round(entry.encodedBodySize || entry.transferSize || 0);
        if (bytes > 0) sizeByName[entry.name] = bytes;
      });
    } catch (_) {}
    const sizeOf = (url) => {
      try { return sizeByName[new URL(url, document.baseURI).href] || null; } catch (_) { return null; }
    };
    const posterOf = (el) => {
      try {
        if (el.poster) return new URL(el.poster, document.baseURI).href;
        let node = el;
        for (let i = 0; i < 4 && node; i++, node = node.parentElement) {
          const img = node.querySelector ? node.querySelector('img') : null;
          const src = img && (img.currentSrc || img.src);
          if (src) return new URL(src, document.baseURI).href;
        }
      } catch (_) {}
      return window.__linkyLastThumbnail || null;
    };
    all('video,audio').forEach(media => {
      const kind = media.tagName.toLowerCase();
      const playing = kind === 'video' && media === playingVideo;
      const src = media.currentSrc || media.src;
      const details = {isPlaying: playing, foundIn: kind === 'video' ? 'video element' : 'audio element'};
      if (kind === 'video') {
        const poster = posterOf(media);
        if (poster) details.thumbnail = poster;
        const vw = Number(media.videoWidth) || null;
        const vh = Number(media.videoHeight) || null;
        if (vw) details.width = vw;
        if (vh) details.height = vh;
        if (Number.isFinite(media.duration)) details.durationSeconds = media.duration;
      }
      const bytes = sizeOf(src);
      if (bytes) details.size = bytes;
      add(src, kind, details);
      const mediaKeys = ['src','data-src','data-video-src','data-hls','data-mp4','data-stream','data-url','data-video'];
      mediaKeys.forEach(attr => {
        const candidate = media.getAttribute(attr);
        if (candidate) add(candidate, kind, details);
      });
      media.querySelectorAll('source,track').forEach(source => {
        const sourceKind = source.tagName === 'TRACK' ? 'subtitle' : kind;
        const candidate = source.src || source.getAttribute('data-src') || source.getAttribute('data-lazy-src');
        if (candidate) add(candidate, sourceKind);
        addSrcset(source.srcset, sourceKind);
      });
    });
    all('img,picture source').forEach(el => {
      try {
        if (el.tagName === 'IMG') {
          const width = Number(el.naturalWidth || el.width) || 0;
          const height = Number(el.naturalHeight || el.height) || 0;
          const label = String((el.className && el.className.baseVal !== undefined ? el.className.baseVal : el.className) || '') + ' ' + String(el.id || '');
          if (el.offsetParent === null && el.getClientRects().length === 0) return;
          if (window.__linkyFilterJunk !== false) {
            if (width && height && (width < 300 || height < 300)) return;
            if (/icon|logo|avatar|emoji|sprite|badge|button/i.test(label)) return;
            if (el.closest && el.closest('header,nav,footer')) return;
            const rect = el.getBoundingClientRect();
            if (rect.width > 0 && rect.height > 0 &&
                (rect.width < 120 || rect.height < 120)) return;
          }
        }
      } catch (_) {}
      const srcKeys = ['data-src','data-lazy-src','data-original','data-original-src','data-actualsrc','data-url','data-echo','data-image','data-full','data-large','data-bg','data-background','data-background-image','data-bg-src'];
      const src = el.currentSrc || el.src || srcKeys.map(key => el.getAttribute(key)).find(Boolean);
      const details = {title: el.title || '', alt: el.alt || '', width: Number(el.naturalWidth || el.width) || null, height: Number(el.naturalHeight || el.height) || null, foundIn: el.srcset ? 'srcset' : srcKeys.some(key => el.getAttribute(key)) ? 'lazy image' : 'img'};
      const imgBytes = sizeOf(src);
      if (imgBytes) details.size = imgBytes;
      add(src, 'image', details);
      addSrcset(el.srcset || el.getAttribute('data-srcset') || el.getAttribute('data-lazy-srcset') || el.getAttribute('data-original-srcset'), 'image');
    });
    all('iframe').forEach(el => add(el.src, 'embed'));
    all('a[href],link[href]').forEach(el => add(el.href, 'link'));
    all('meta[property^="og:"],meta[name^="twitter:"],meta[itemprop]').forEach(el => {
      const prop = el.getAttribute('property') || el.getAttribute('name') || el.getAttribute('itemprop') || '';
      if (hasPlayingVideo && /image/i.test(prop)) return;
      if (/^(contenturl|thumbnailurl|embedurl)$/i.test(prop)) {
        add(el.content, /thumbnail/i.test(prop) ? 'image' : /embed/i.test(prop) ? 'embed' : 'video');
        return;
      }
      if (/image|video|audio|player/i.test(prop)) add(el.content, /image/i.test(prop) ? 'image' : /audio/i.test(prop) ? 'audio' : /video|player/i.test(prop) ? 'video' : 'metadata');
    });
    all('[style*="url("]').forEach(el => {
      const css = el.getAttribute('style') || '';
      for (const match of css.matchAll(/url\(["']?([^"')]+)["']?\)/gi)) add(match[1], 'image');
    });
    try {
      let ruleBudget = 600;
      for (const sheet of Array.from(document.styleSheets)) {
        let rules = null;
        try { rules = sheet.cssRules; } catch (_) { continue; }
        if (!rules) continue;
        for (const rule of Array.from(rules)) {
          if (ruleBudget-- <= 0) break;
          const style = rule.style;
          if (!style) continue;
          const css = String(style.backgroundImage || style.background || style.content || '');
          if (!css || css === 'none') continue;
          for (const match of css.matchAll(/url\(["']?([^"')]+)["']?\)/gi)) add(match[1], 'image');
        }
      }
    } catch (_) {}
    all('script[type="application/ld+json"]').forEach(script => {
      try {
        const walk = (value, inheritedType) => {
          if (!value) return;
          if (Array.isArray(value)) return value.forEach(entry => walk(entry, inheritedType));
          if (typeof value !== 'object') return;
          const rawType = value['@type'] || inheritedType || '';
          const nodeType = Array.isArray(rawType) ? rawType.join(' ').toLowerCase() : String(rawType).toLowerCase();
          for (const [key, child] of Object.entries(value)) {
            const name = key.toLowerCase();
            if (typeof child === 'string') {
              let kind = null;
              if (/thumbnail|image|logo/.test(name)) kind = 'image';
              else if (/embedurl/.test(name)) kind = 'embed';
              else if (name === 'video') kind = 'video';
              else if (name === 'audio') kind = 'audio';
              else if (/contenturl|^url$/.test(name)) {
                kind = nodeType.includes('image') ? 'image'
                  : nodeType.includes('audio') ? 'audio'
                  : nodeType.includes('video') ? 'video'
                  : /\.(jpe?g|png|gif|webp|avif|heic)(\?|$)/i.test(child) ? 'image' : 'video';
              }
              if (kind) add(child, kind);
            } else if (child && typeof child === 'object') {
              walk(child, nodeType);
            }
          }
        };
        walk(JSON.parse(script.textContent || 'null'), '');
      } catch (_) {}
    });
    try {
      let matches = 0;
      let scriptBudget = 2000000;
      for (const script of all('script:not([src])')) {
        if (scriptBudget <= 0 || matches >= 200) break;
        const text = script.textContent || '';
        if (!text) continue;
        scriptBudget -= text.length;
        if (text.length > 500000) continue;
        for (const match of text.matchAll(/https?:\/\/[^\s"'<>()\\]+?(?:\.m3u8|\.m3u|\.mpd|\.mp4|\.m4v|\.webm|\.mov|\.mp3|\.m4a|\.aac|\.ogg|\.opus|\.flac)(?:\?[^\s"'<>()\\]*)?/gi)) {
          if (match[0].length > 4096) continue;
          add(match[0], 'script source');
          if (++matches >= 200) break;
        }
        if (matches < 200) {
          for (const match of text.matchAll(/["'`](\/[^"'`\\\s]{1,400}\.(?:m3u8|m3u|mpd)(?:\?[^"'`\\\s]*)?)["'`]/gi)) {
            add(match[1], 'script source');
            if (++matches >= 200) break;
          }
        }
      }
    } catch (_) {}
    all('[data-src],[data-video],[data-video-src],[data-hls],[data-mp4],[data-stream],[data-url]').forEach(el => {
      ['data-src', 'data-video', 'data-video-src', 'data-hls', 'data-mp4', 'data-stream', 'data-url'].forEach(attr => {
        const value = el.getAttribute(attr);
        if (!value || !/^(https?:|\/)/.test(value)) return;
        add(value, /audio/i.test(attr) ? 'audio' : /image/i.test(attr) ? 'image' : 'video');
      });
    });
    performance.getEntriesByType('resource').forEach(entry => {
      if (/\.(mp4|m4v|webm|mov|3gp|m3u8|mpd|ts|m4s|ism|isml|flv|mkv|avi|ogv|mp3|m4a|aac|ogg|oga|opus|wav|flac|weba|vtt|srt|ttml|ass|ssa|pdf|docx?|xlsx?|pptx?|txt)(?:$|[?#])/i.test(entry.name)) {
        const bytes = Math.round(entry.encodedBodySize || entry.transferSize || 0);
        add(entry.name, entry.initiatorType || 'resource', bytes > 0 ? {size: bytes} : undefined);
      }
    });
    all('video').forEach(v => { if (v.currentSrc?.startsWith('blob:')) add(v.currentSrc, 'blob video'); });
    return Array.from(found.values());
  })()''';

  static const _quickScanScript = r'''(() => {
    const out = [];
    const add = (url, kind, details) => {
      if (!url || typeof url !== 'string') return;
      try {
        const resolved = new URL(url, document.baseURI).href;
        if (!/^(https?:|blob:)/i.test(resolved)) return;
        out.push({url: resolved, kind, ...(details || {})});
      } catch (_) {}
    };
    const sizeByName = Object.create(null);
    try {
      performance.getEntriesByType('resource').forEach(entry => {
        const bytes = Math.round(entry.encodedBodySize || entry.transferSize || 0);
        if (bytes > 0) sizeByName[entry.name] = bytes;
      });
    } catch (_) {}
    const sizeOf = (url) => {
      try { return sizeByName[new URL(url, document.baseURI).href] || undefined; } catch (_) { return undefined; }
    };
    const posterOf = (el) => {
      try {
        if (el.poster) return new URL(el.poster, document.baseURI).href;
        let node = el;
        for (let i = 0; i < 4 && node; i++, node = node.parentElement) {
          const img = node.querySelector ? node.querySelector('img') : null;
          const src = img && (img.currentSrc || img.src);
          if (src) return new URL(src, document.baseURI).href;
        }
      } catch (_) {}
      return window.__linkyLastThumbnail || null;
    };
    const visibleArea = (el) => {
      try {
        const r = el.getBoundingClientRect();
        const w = Math.max(0, Math.min(r.right, window.innerWidth) - Math.max(r.left, 0));
        const h = Math.max(0, Math.min(r.bottom, window.innerHeight) - Math.max(r.top, 0));
        return w * h;
      } catch (_) { return 0; }
    };
    let playingVideo = null;
    let playingArea = 0;
    document.querySelectorAll('video').forEach(v => {
      if (v.paused || v.ended || v.readyState < 2) return;
      const area = visibleArea(v);
      if (area > playingArea) { playingArea = area; playingVideo = v; }
    });
    try {
      document.querySelectorAll('video,audio,img').forEach(el => {
        if (el.tagName === 'IMG') {
          const src = el.currentSrc || el.src || ['data-src','data-lazy-src','data-original','data-url','data-echo','data-image','data-full','data-large','data-bg','data-background','data-bg-src'].map(key => el.getAttribute(key)).find(Boolean);
          if (window.__linkyFilterJunk !== false) {
            const w = Number(el.naturalWidth || el.width) || 0;
            const h = Number(el.naturalHeight || el.height) || 0;
            const label = String((el.className && el.className.baseVal !== undefined ? el.className.baseVal : el.className) || '') + ' ' + String(el.id || '');
            if (w && h && (w < 300 || h < 300)) return;
            if (/icon|logo|avatar|emoji|sprite|badge|button/i.test(label)) return;
            const rect = el.getBoundingClientRect();
            if (rect.width > 0 && rect.height > 0 &&
                (rect.width < 120 || rect.height < 120)) return;
          }
          add(src, 'image', {
            width: Number(el.naturalWidth || el.width) || null,
            height: Number(el.naturalHeight || el.height) || null,
            alt: el.alt || '',
            title: el.title || '',
            foundIn: 'img',
            size: sizeOf(src)
          });
        } else {
          const kind = el.tagName.toLowerCase();
          const src = el.currentSrc || el.src || ['data-src','data-video-src','data-hls','data-mp4','data-stream','data-url','data-video'].map(key => el.getAttribute(key)).find(Boolean);
          if (kind === 'video') {
            const vw = Number(el.videoWidth) || undefined;
            const vh = Number(el.videoHeight) || undefined;
            add(src, 'video', {
              isPlaying: el === playingVideo,
              foundIn: 'video element',
              size: sizeOf(src),
              thumbnail: posterOf(el),
              width: vw,
              height: vh,
              durationSeconds: Number.isFinite(el.duration) ? el.duration : undefined
            });
          } else {
            add(src, 'audio', {foundIn: 'audio element', size: sizeOf(src)});
          }
        }
      });
    } catch (_) {}
    try {
      performance.getEntriesByType('resource').forEach(entry => {
        const kind = /\.(mp4|m4v|webm|mov|m3u8|mpd|m4s|ts|ism)(?:$|[?#])/i.test(entry.name) ? 'video'
          : /\.(mp3|m4a|aac|ogg|oga|opus|wav|flac)(?:$|[?#])/i.test(entry.name) ? 'audio'
          : /\.(jpe?g|png|webp|gif|avif|heic)(?:$|[?#])/i.test(entry.name) ? 'image'
          : null;
        if (kind) {
          const bytes = Math.round(entry.encodedBodySize || entry.transferSize || 0);
          add(entry.name, kind, {foundIn: 'resource', size: bytes > 0 ? bytes : undefined});
        }
      });
    } catch (_) {}
    return out;
  })()''';

  final _addressController = TextEditingController();
  final _addressFocus = FocusNode();
  final List<_BrowserTab> _tabs = [];
  List<UrlSuggestion> _suggestions = const [];
  int _activeIndex = 0;
  bool _downloading = false;
  int _tabCounter = 0;
  bool _serviceWorkerHooked = false;
  final _mediaExtractor = MediaExtractor();
  Timer? _candidateRefreshTimer;
  bool _appForeground = true;
  bool _webViewReady = false;
  Future<void>? _sessionRestore;

  _BrowserTab get _tab => _tabs[_activeIndex];

  Map<String, MediaItem> get _candidates => _tab.candidates;
  InAppWebViewController? get _webController => _tab.controller;
  String? get _error => _tab.error;
  set _error(String? value) => _tab.error = value;

  @override
  void initState() {
    super.initState();
    _tabs.add(
      _BrowserTab(
        id: 'tab-${_tabCounter++}',
        url: widget.initialUrl,
        desktopMode: SettingsService.instance.desktopMode,
      ),
    );
    _syncMediaPlaybackPolicy(_tab, widget.initialUrl);
    _addressController.text = _tab.showHome ? '' : _tab.url;
    _addressFocus.addListener(_onAddressFocusChanged);
    WidgetsBinding.instance.addObserver(this);
    BookmarksService.instance.addListener(_onBookmarksChanged);
    if (widget.initialUrl.trim().isEmpty) {
      _sessionRestore = _restoreSession();
    }
    _deferWebViewStart();
  }

  Future<void> _restoreSession() async {
    await BrowserSessionService.instance.load();
    final saved = BrowserSessionService.instance.tabs;
    if (!mounted || saved.isEmpty) return;
    setState(() {
      _tabs
        ..clear()
        ..addAll(
          saved.map(
            (entry) => _BrowserTab(
              id: 'tab-${_tabCounter++}',
              url: entry.url,
              desktopMode: entry.desktopMode,
            )..title = entry.title,
          ),
        );
      _activeIndex = BrowserSessionService.instance.activeIndex
          .clamp(0, _tabs.length - 1)
          .toInt();
      _addressController.text = _tab.showHome ? '' : _tab.url;
    });
    for (final tab in _tabs) {
      _syncMediaPlaybackPolicy(tab, tab.url);
    }
  }

  void _persistSession() {
    var active = 0;
    final saved = <BrowserSessionTab>[];
    for (var index = 0; index < _tabs.length; index++) {
      final tab = _tabs[index];
      if (tab.url.trim().isEmpty) continue;
      if (index == _activeIndex) active = saved.length;
      saved.add(
        BrowserSessionTab(
          url: tab.url,
          title: tab.title,
          desktopMode: tab.desktopMode,
        ),
      );
    }
    BrowserSessionService.instance.saveTabs(
      tabs: saved,
      activeIndex: saved.isEmpty ? 0 : active,
    );
  }

  /// Creates the platform WebView only after the page transition finishes.
  /// Inflating it mid-slide is what makes the push stutter.
  void _deferWebViewStart() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final animation = ModalRoute.of(context)?.animation;
      if (animation == null || animation.status == AnimationStatus.completed) {
        unawaited(_activateWebView());
        return;
      }
      void onStatus(AnimationStatus status) {
        if (status != AnimationStatus.completed) return;
        animation.removeStatusListener(onStatus);
        unawaited(_activateWebView());
      }

      animation.addStatusListener(onStatus);
    });
  }

  Future<void> _activateWebView() async {
    if (!mounted || _webViewReady) return;
    final restore = _sessionRestore;
    if (restore != null) await restore;
    if (!mounted || _webViewReady) return;
    unawaited(_installServiceWorkerInterceptor());
    unawaited(_cleanupStaleMseFiles());
    setState(() => _webViewReady = true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _appForeground) return;
    _appForeground = foreground;
    final tab = _tab;
    if (foreground) {
      if (!tab.showHome && tab.url.isNotEmpty && !tab.loading) {
        _startMonitoring(tab);
      }
    } else {
      tab.monitorTimer?.cancel();
      tab.monitorTimer = null;
      _persistSession();
      unawaited(BrowserSessionService.instance.flush());
    }
  }

  void _scheduleCandidateRefresh([_BrowserTab? tab]) {
    if (tab != null && tab != _tab) return;
    if (!mounted) return;
    if (_candidateRefreshTimer != null) return;
    _candidateRefreshTimer = Timer(const Duration(milliseconds: 120), () {
      _candidateRefreshTimer = null;
      if (mounted) setState(() {});
    });
  }

  final ValueNotifier<List<_ToastItem>> _toasts =
      ValueNotifier<List<_ToastItem>>(const []);
  final Map<int, Timer> _toastTimers = {};
  OverlayEntry? _toastsEntry;
  int _toastId = 0;

  void _showTopToast(String message, {bool error = false}) {
    final text = message.trim();
    if (text.isEmpty || !mounted) return;
    final item = _ToastItem(id: ++_toastId, message: text, error: error);
    // Newest on top; drop the oldest when the stack is full.
    final next = <_ToastItem>[item, ..._toasts.value];
    while (next.length > 3) {
      final removed = next.removeLast();
      _toastTimers.remove(removed.id)?.cancel();
    }
    _toasts.value = List.unmodifiable(next);
    _ensureToastsOverlay();
    _toastTimers[item.id]?.cancel();
    _toastTimers[item.id] = Timer(
      const Duration(milliseconds: 2800),
      () => _removeToast(item.id),
    );
  }

  void _removeToast(int id) {
    _toastTimers.remove(id)?.cancel();
    final next =
        _toasts.value.where((item) => item.id != id).toList(growable: false);
    _toasts.value = List.unmodifiable(next);
    if (next.isEmpty) _removeToastsOverlay();
  }

  void _ensureToastsOverlay() {
    if (_toastsEntry != null || !mounted) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    final entry = OverlayEntry(builder: (_) => _TopToasts(toasts: _toasts));
    _toastsEntry = entry;
    overlay.insert(entry);
  }

  void _removeToastsOverlay() {
    _toastsEntry?.remove();
    _toastsEntry = null;
  }

  void _onAddressFocusChanged() {
    if (!mounted) return;
    if (_addressFocus.hasFocus) {
      _updateSuggestions();
    } else {
      setState(() => _suggestions = const []);
    }
  }

  void _updateSuggestions() {
    final suggestions =
        SuggestionsService.instance.suggest(_addressController.text);
    if (!mounted) return;
    setState(() => _suggestions = suggestions);
  }

  void _addTab([String url = '', String? openerId]) {
    final tab = _BrowserTab(
      id: 'tab-${_tabCounter++}',
      url: url,
      desktopMode: SettingsService.instance.desktopMode,
      openerId: openerId,
    );
    _syncMediaPlaybackPolicy(tab, url);
    setState(() {
      _tabs.add(tab);
      _activeIndex = _tabs.length - 1;
      _addressController.text = tab.showHome ? '' : tab.url;
    });
    _persistSession();
  }

  void _selectTab(int index) {
    if (index == _activeIndex || index < 0 || index >= _tabs.length) return;
    final previous = _tab;
    previous.monitorTimer?.cancel();
    previous.monitorTimer = null;
    setState(() {
      _activeIndex = index;
      _addressController.text = _tab.showHome ? '' : _tab.url;
    });
    _persistSession();
    final next = _tab;
    if (!next.showHome && next.url.isNotEmpty && !next.loading) {
      _startMonitoring(next);
    }
  }

  void _closeTab(int index) {
    if (index < 0 || index >= _tabs.length) return;
    final closing = _tabs[index];
    closing.monitorTimer?.cancel();
    unawaited(_abortBlobCapture(closing, 'Tab closed.'));
    unawaited(_cleanupMseTab(closing));
    setState(() {
      _tabs.removeAt(index);
      if (_tabs.isEmpty) {
        final tab = _BrowserTab(
          id: 'tab-${_tabCounter++}',
          url: '',
          desktopMode: SettingsService.instance.desktopMode,
        );
        _tabs.add(tab);
      }
      if (_activeIndex >= _tabs.length) _activeIndex = _tabs.length - 1;
      if (_activeIndex > index) _activeIndex--;
      _addressController.text = _tab.showHome ? '' : _tab.url;
    });
    _persistSession();
    final next = _tab;
    next.monitorTimer?.cancel();
    next.monitorTimer = null;
    if (!next.showHome && next.url.isNotEmpty && !next.loading) {
      _startMonitoring(next);
    }
  }

  void _onBookmarksChanged() {
    if (mounted) setState(() {});
  }

  Uri? _webUri(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.length > 8192) return null;
    final withScheme = trimmed.contains('://') ? trimmed : 'https://$trimmed';
    final uri = Uri.tryParse(withScheme);
    if (uri == null ||
        !uri.hasAuthority ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return null;
    }
    return uri;
  }

  Future<void> _navigate() async {
    final input = _addressController.text.trim();
    if (input.isEmpty) {
      setState(() => _error = 'Enter a website address or search terms.');
      return;
    }
    final looksLikeAddress = input.contains('://') ||
        (input.contains('.') && !input.contains(RegExp(r'\s')));
    final uri = looksLikeAddress ? _webUri(input) : null;
    final destination = uri ?? _searchUri(input);
    _addressController.text = destination.toString();
    _syncMediaPlaybackPolicy(_tab, destination.toString());
    _tab.allowNextNavigation = true;
    _tab.showHome = false;
    _addressFocus.unfocus();
    setState(() {
      _error = null;
      _suggestions = const [];
    });
    await _webController?.loadUrl(
      urlRequest: URLRequest(url: WebUri(destination.toString())),
    );
  }

  Uri _searchUri(String query) => SettingsService.instance.searchUri(query);

  Future<void> _navigateFromHome(String input) async {
    final value = input.trim();
    if (value.isEmpty) return;
    _addressController.text = value;
    _tab.showHome = false;
    setState(() {});
    await _navigate();
  }

  Future<void> _openUrlFromHome(String url) async {
    _addressController.text = url;
    _tab.showHome = false;
    setState(() {});
    await _navigate();
  }

  Future<void> _openUrlInNewTab(String url) async {
    _addTab(url);
    await _navigate();
  }

  void _considerUrl(_BrowserTab tab, String? rawUrl,
      {String? initiator,
      String? title,
      String? alt,
      String? thumbnail,
      bool isPlaying = false,
      Map<String, String> requestHeaders = const {},
      int? width,
      int? height,
      int? size,
      String? foundIn}) {
    if (!mounted || rawUrl == null || rawUrl.isEmpty || rawUrl.length > 8192) {
      return;
    }
    final uri = Uri.tryParse(rawUrl);
    if (uri == null) return;
    if (ChallengeHosts.isChallenge(uri)) return;
    if (AdBlockService.instance
        .shouldBlock(uri, documentUri: _webUri(tab.url))) {
      return;
    }
    final scheme = uri.scheme.toLowerCase();
    // SuperX skips blob: URLs (VideoUtils.getContentTypeByUrl fast-reject).
    // The real media request behind the blob is detected by content-type.
    if (scheme == 'blob') return;
    if (!{'http', 'https'}.contains(scheme)) return;
    final extension = _mediaExtension(uri);
    const videoExtensions = {
      'mp4',
      'm4v',
      'webm',
      'mov',
      '3gp',
      'm3u8',
      'mpd',
      'ts',
      'm4s',
      'ism',
      'isml',
      'flv',
      'mkv',
      'avi',
      'ogv',
      '3g2',
      'asf',
      'wmv',
      'mpg',
      'mpeg',
      'm2v',
      'm2ts',
      'mts',
      'vob',
      'mxf',
      'f4v',
      'rm',
      'rmvb',
      'dv',
      'ogm',
      'nut',
      'mjpeg',
      '3gpp',
      '3gp2',
      'f4p',
      'wtv',
      'dvr-ms',
      'gxf',
      'lxf',
      'pva',
      'roq',
      'smk',
      'bik',
      'viv',
      'yuv',
      'y4m',
      'h264',
      'h265',
      'hevc',
      'vc1',
      'mpegts'
    };
    const audioExtensions = {
      'mp3',
      'm4a',
      'aac',
      'ogg',
      'oga',
      'opus',
      'wav',
      'flac',
      'weba',
      'amr',
      'ac3',
      'eac3',
      'caf',
      'aiff',
      'aif',
      'wma',
      'mka',
      'm4b',
      'm4p',
      'mid',
      'midi',
      'f4a',
      'f4b',
      'aifc',
      'au',
      'snd',
      'ra',
      'ram',
      'rmi',
      'mpc',
      'ape',
      'tak',
      'tta',
      'wv',
      'spx',
      'voc',
      '8svx',
      'pls',
      'asx'
    };
    const imageExtensions = {
      'jpg',
      'jpeg',
      'png',
      'webp',
      'gif',
      'avif',
      'heic',
      'bmp',
      'svg',
      'tif',
      'tiff',
      'ico',
      'jfif',
      'jxl',
      'psd',
      'dng',
      'apng',
      'jp2',
      'j2k',
      'jpf',
      'jpx',
      'jpm',
      'mj2',
      'pcx',
      'tga',
      'wbmp',
      'xbm',
      'dib',
      'emf',
      'wmf',
      'ras',
      'icns',
      'cur',
      'fpx',
      'bpg',
      'qoi',
      'hdr',
      'exr',
      'pbm',
      'pgm',
      'ppm',
      'pam'
    };
    const subtitleExtensions = {'vtt', 'srt', 'ttml', 'ass', 'ssa'};
    const documentExtensions = {
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'rtf',
      'odt',
      'ods',
      'odp',
      'csv',
      'epub',
      'mobi'
    };
    final kind = videoExtensions.contains(extension)
        ? 'video'
        : audioExtensions.contains(extension)
            ? 'audio'
            : imageExtensions.contains(extension)
                ? 'image'
                : subtitleExtensions.contains(extension)
                    ? 'subtitle'
                    : documentExtensions.contains(extension)
                        ? 'document'
                        : (initiator == 'video' ||
                                initiator == 'audio' ||
                                initiator == 'image' ||
                                initiator == 'subtitle' ||
                                initiator == 'document' ||
                                initiator == 'embed' ||
                                initiator == 'metadata')
                            ? initiator!
                            : '';
    if (kind.isEmpty) {
      if (initiator == 'page') {
        final platformType = _platformType(uri);
        if (platformType != null) {
          _addCandidate(
              tab,
              uri.toString(),
              'platform-$platformType',
              '${platformType[0].toUpperCase()}${platformType.substring(1)} page · ${uri.host}',
              '',
              foundIn: 'supported platform link',
              downloadable: false);
        }
      }
      return;
    }
    if (kind == 'image' &&
        ((width != null && height != null && width <= 1 && height <= 1) ||
            _pixelPathPattern.hasMatch(uri.path))) {
      return;
    }

    final mime = switch (extension) {
      'webm' => 'video/webm',
      'mov' => 'video/quicktime',
      'avi' => 'video/x-msvideo',
      'mkv' => 'video/x-matroska',
      'flv' || 'f4v' => 'video/x-flv',
      '3gp' => 'video/3gpp',
      'svg' => 'image/svg+xml',
      'avif' => 'image/avif',
      'm3u8' => 'application/vnd.apple.mpegurl',
      'mpd' => 'application/dash+xml',
      'mp3' => 'audio/mpeg',
      'm4a' => 'audio/mp4',
      'aac' => 'audio/aac',
      'ogg' || 'oga' || 'opus' => 'audio/ogg',
      'wav' => 'audio/wav',
      'pls' => 'audio/x-scpls',
      'asx' => 'video/x-ms-asf',
      'flac' => 'audio/flac',
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      'vtt' => 'text/vtt',
      'srt' => 'application/x-subrip',
      'pdf' => 'application/pdf',
      'doc' => 'application/msword',
      'docx' =>
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      'xls' => 'application/vnd.ms-excel',
      'xlsx' =>
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      'ppt' => 'application/vnd.ms-powerpoint',
      'pptx' =>
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
      'txt' => 'text/plain',
      _ => kind == 'audio'
          ? 'audio/*'
          : kind == 'image'
              ? 'image/*'
              : kind == 'document'
                  ? 'application/octet-stream'
                  : 'video/mp4',
    };
    final normalizedUrl =
        uri.hasFragment ? uri.replace(fragment: '').toString() : uri.toString();
    final fallbackTitle = title?.isNotEmpty == true
        ? title!
        : (uri.pathSegments.isEmpty ? kind : uri.pathSegments.last);
    _addCandidate(
      tab,
      normalizedUrl,
      kind,
      kind == 'video'
          ? _streamTitle(tab, uri, fallback: fallbackTitle)
          : fallbackTitle,
      mime,
      alt: alt,
      width: width,
      height: height,
      size: size,
      foundIn: foundIn ?? initiator,
      thumbnail: thumbnail,
      isPlaying: isPlaying,
      requestHeaders: requestHeaders,
    );
    if (extension == 'm3u8' || extension == 'm3u' || extension == 'mpd') {
      unawaited(_expandStreamVariants(
        tab,
        uri.toString(),
        requestHeaders,
        format: extension == 'mpd' ? 'dash' : 'hls',
      ));
    }
  }

  Future<void> _expandStreamVariants(
    _BrowserTab tab,
    String url,
    Map<String, String> headers, {
    String? format,
  }) async {
    if (tab.expandedStreamUrls.length >= 25) return;
    if (!tab.expandedStreamUrls.add(url)) return;
    final generation = tab.generation;
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    final path = uri.path.toLowerCase();
    final title = tab.title.trim().isNotEmpty ? tab.title : uri.host;
    final isHls = format == 'hls' ||
        path.endsWith('.m3u8') ||
        path.endsWith('.m3u');
    final isDash = format == 'dash' || path.endsWith('.mpd');
    try {
      if (isHls) {
        final variants = await HlsDownloader(workers: 2)
            .listVariants(url: url, headers: headers);
        if (variants.length < 2) return;
        for (final variant in variants) {
          if (tab.generation != generation) return;
          _addCandidate(
            tab,
            variant.uri.toString(),
            'video',
            '$title · ${variant.label}',
            'application/vnd.apple.mpegurl',
            width: variant.width,
            height: variant.height,
            qualityLabel: variant.label,
            foundIn: 'HLS variant',
            sourcePage: tab.url,
            requestHeaders: headers,
          );
        }
      } else if (isDash) {
        final representations = await DashDownloader(workers: 2)
            .listRepresentations(url: url, headers: headers);
        final videos = representations
            .where((representation) => representation.kind == 'video')
            .toList(growable: false);
        if (videos.length < 2) return;
        for (final representation in videos) {
          if (tab.generation != generation) return;
          _addCandidate(
            tab,
            url,
            'video',
            '$title · ${representation.label}',
            'application/dash+xml',
            width: representation.width,
            height: representation.height,
            qualityLabel: representation.label,
            formatId: representation.id,
            foundIn: 'DASH representation',
            sourcePage: tab.url,
            requestHeaders: headers,
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _probeMediaRequest(
    _BrowserTab tab,
    String url,
    Map<String, String> headers,
  ) async {
    final settings = SettingsService.instance;
    if (!settings.detectVideos && !settings.detectAudio) return;
    if (url.length > 8192) return;
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
      return;
    }
    if (ChallengeHosts.isChallenge(uri)) return;
    if (AdBlockService.instance
        .shouldBlock(uri, documentUri: _webUri(tab.url))) {
      return;
    }
    // URLs with a known media extension are already detected by the extension
    // scan. Probing them again downloads/consumes the media link before the
    // user taps Download, which breaks one-time/signed URLs (HTTP 400).
    if (_mediaExtension(uri).isNotEmpty) return;
    if (_nonMediaAssetPattern.hasMatch(uri.path)) {
      return;
    }
    if (tab.probingUrls.contains(url) || tab.probingUrls.length >= 24) return;
    tab.probingUrls.add(url);
    try {
      final probe = await _mediaExtractor.probeUrl(url, headers: headers);
      if (!mounted || !probe.found) return;
      if (probe.kind == 'video' && !settings.detectVideos) return;
      if (probe.kind == 'audio' && !settings.detectAudio) return;
      if (probe.kind == 'image' && !settings.detectImages) return;
      if (probe.kind == 'document' && !settings.detectDocuments) return;
      final fallbackTitle =
          uri.pathSegments.isEmpty || uri.pathSegments.last.isEmpty
              ? probe.kind
              : Uri.decodeComponent(uri.pathSegments.last);
      final title = probe.kind == 'video'
          ? _streamTitle(tab, uri, fallback: fallbackTitle)
          : fallbackTitle;
      final probeMime = (probe.mimeType ?? '').toLowerCase();
      _addCandidate(
        tab,
        url,
        probe.kind,
        title,
        probe.mimeType ?? (probe.kind == 'video' ? 'video/mp4' : 'audio/*'),
        foundIn: 'content-type probe',
        requestHeaders: headers,
      );
      if (probe.kind == 'video' && probeMime.contains('mpegurl')) {
        unawaited(_expandStreamVariants(tab, url, headers, format: 'hls'));
      } else if (probe.kind == 'video' && probeMime.contains('dash+xml')) {
        unawaited(_expandStreamVariants(tab, url, headers, format: 'dash'));
      }
      if (probe.kind == 'video') _removeBlobCandidates(tab);
    } finally {
      tab.probingUrls.remove(url);
    }
  }

  static final RegExp _streamPathPattern = RegExp(
    r'(video|stream|media|play|live|audio|manifest|hls|dash|m3u8|mpd|playback|m4s|videoplayback)',
    caseSensitive: false,
  );
  static final RegExp _pixelPathPattern = RegExp(
    r'(?:pixel|beacon|tracker|spacer)(?:[./_-]|$)',
    caseSensitive: false,
  );
  static final RegExp _nonMediaAssetPattern = RegExp(
    r'\.(png|jpe?g|gif|webp|avif|svg|ico|bmp|css|js|woff2?|ttf|otf|eot|html?)$',
    caseSensitive: false,
  );
  static final RegExp _genericStreamTitlePattern = RegExp(
    r'^(master|index|playlist|manifest|stream|video|media|output|chunk|seg|segment)[-_]?\d*\.(m3u8|m3u|mpd|ts|m4s|mp4)$',
  );
  static final RegExp _wwwPrefix = RegExp(r'^www\.');
  static final RegExp _privateIpv4 = RegExp(r'^172\.(1[6-9]|2\d|3[01])\.');
  static final RegExp _nonAscii = RegExp(r'[^\x00-\x7F]');
  static final RegExp _percentEscape = RegExp(
    r'%(?:[0-9a-f]{2})',
    caseSensitive: false,
  );
  static final RegExp _scriptAttribute = RegExp(r'on[a-z]{1,20}\s*=');
  static final RegExp _junkImagePattern = RegExp(
    r'/icons?/|/sprites?/|/buttons?/|/arrows?/|/logos?/|/avatars?/|'
    r'rsrc\.php|thumbnail|_thumb\.|-thumb\.|_small\.|-small\.|'
    r'placeholder|spinner|loading|tracking|analytics|doubleclick|'
    r'googlesyndication|advert|banner[^/]*ad|favicon|emoji|'
    r'checkmark|/24px|/16px|/32px|\.svg$|\.ico$',
    caseSensitive: false,
  );
  static final RegExp _junkVideoPattern = RegExp(
    r'/rsrc\.php|/emoji|/sticker|/reaction|/sprites?/|/ads?/|/advert|'
    r'/preview|/placeholder|/loading|/pixel|/beacon|_thumb\.|-thumb\.',
    caseSensitive: false,
  );
  static final RegExp _vimeoPath = RegExp(r'^/\d+|^/video/');
  static final RegExp _dailymotionPath = RegExp(r'^/video/|^/embed/');
  static final RegExp _twitchPath = RegExp(r'^/videos/|^/clip/');
  static final RegExp _tiktokPath = RegExp(r'^/@[\w.-]+/video/');
  static final RegExp _socialVideoPath =
      RegExp(r'/watch/|/videos/|/reel/|/tv/|/status/');
  static final RegExp _spotifyPath = RegExp(r'/track/|/episode/|/album/');
  static final RegExp _googleDocsPath =
      RegExp(r'^/document/|^/spreadsheets/|^/presentation/|^/viewer');
  static final RegExp _googleDrivePath = RegExp(r'^/file/|^/viewer');
  static final RegExp _dropboxPath = RegExp(r'^/s/');
  static final RegExp _scribdPath = RegExp(r'^/document/|^/doc/');
  static final RegExp _boxPath = RegExp(r'^/s/|^/file/');
  static final RegExp _sharepointPath = RegExp(r'^/_layouts/|^/Documents/');
  static const Set<String> _platformVideoHosts = {
    'youtu.be',
    'youtube.com',
    'vimeo.com',
    'player.vimeo.com',
    'dailymotion.com',
    'twitch.tv',
    'clips.twitch.tv',
    'tiktok.com',
    'facebook.com',
    'instagram.com',
    'twitter.com',
    'x.com',
  };
  static const Set<String> _platformAudioHosts = {
    'spotify.com',
    'open.spotify.com',
    'soundcloud.com',
    'bandcamp.com',
    'mixcloud.com',
    'audiomack.com',
    'podcasts.apple.com',
    'anchor.fm',
  };
  static const Set<String> _platformDocumentHosts = {
    'docs.google.com',
    'drive.google.com',
    'dropbox.com',
    'scribd.com',
    'slideshare.net',
    'issuu.com',
    'box.com',
  };

  bool _looksLikeStream(Uri uri) => _streamPathPattern.hasMatch(uri.path);

  // Images are detected from the DOM (where we know their real dimensions) so
  // network interception does not flood the list with favicons, sprites and
  // other tiny UI images.
  static const _imageExtensions = {
    'jpg',
    'jpeg',
    'jpe',
    'jfif',
    'png',
    'gif',
    'webp',
    'svg',
    'bmp',
    'ico',
    'avif',
    'heic',
    'heif',
    'tif',
    'tiff',
    'apng',
    'jp2',
    'j2k',
    'jpf',
    'jpx',
    'jpm',
    'mj2',
    'pcx',
    'tga',
    'wbmp',
    'xbm',
    'dib',
    'emf',
    'wmf',
    'ras',
    'icns',
    'cur',
    'fpx',
    'bpg',
    'qoi',
    'hdr',
    'exr',
    'pbm',
    'pgm',
    'ppm',
    'pam',
    'psd',
    'dng',
    'jxl',
  };

  bool _isStreamCandidate(MediaItem item) {
    if (item.type != 'video') return false;
    final mime = item.mimeType?.toLowerCase() ?? '';
    if (mime.contains('mpegurl') || mime.contains('dash+xml')) return true;
    final path = Uri.tryParse(item.url)?.path.toLowerCase() ?? '';
    return path.endsWith('.m3u8') ||
        path.endsWith('.m3u') ||
        path.endsWith('.mpd');
  }

  bool _isGenericStreamTitle(String value) {
    final title = value.trim().toLowerCase();
    if (title.isEmpty) return true;
    if (title == 'master' ||
        title == 'index' ||
        title == 'playlist' ||
        title == 'manifest') {
      return true;
    }
    return _genericStreamTitlePattern.hasMatch(title);
  }

  String _streamTitle(_BrowserTab tab, Uri uri, {String? fallback}) {
    final candidate = fallback?.trim().isNotEmpty == true
        ? fallback!.trim()
        : (uri.pathSegments.isEmpty || uri.pathSegments.last.isEmpty
            ? 'video'
            : Uri.decodeComponent(uri.pathSegments.last));
    final pageTitle = tab.title.trim();
    if (_isGenericStreamTitle(candidate) &&
        pageTitle.isNotEmpty &&
        pageTitle != 'New tab') {
      return pageTitle;
    }
    return candidate;
  }

  void _retitleStreamCandidates(_BrowserTab tab) {
    final pageTitle = tab.title.trim();
    if (pageTitle.isEmpty || pageTitle == 'New tab') return;
    var changed = false;
    for (final entry in tab.candidates.entries.toList(growable: false)) {
      final item = entry.value;
      if (!_isStreamCandidate(item)) continue;
      if (!_isGenericStreamTitle(item.title ?? '')) continue;
      tab.candidates[entry.key] = item.withTitle(pageTitle);
      changed = true;
    }
    if (changed && tab == _tab) setState(() {});
  }

  void _removeBlobCandidates(_BrowserTab tab) {
    if (!tab.candidates.values.any((item) => item.url.startsWith('blob:'))) {
      return;
    }
    void remove() {
      tab.candidates.removeWhere((key, value) => value.url.startsWith('blob:'));
      tab.candidateKeys.removeWhere((key, value) => value.startsWith('blob:'));
    }

    remove();
    _scheduleCandidateRefresh(tab);
  }

  String _mediaExtension(Uri uri) {
    final path = uri.path.toLowerCase();
    final pathExtension =
        path.contains('.') ? path.substring(path.lastIndexOf('.') + 1) : '';
    const known = {
      'jpg',
      'jpeg',
      'jpe',
      'jfif',
      'png',
      'gif',
      'webp',
      'svg',
      'bmp',
      'ico',
      'avif',
      'heic',
      'heif',
      'tif',
      'tiff',
      'apng',
      'jp2',
      'j2k',
      'jpf',
      'jpx',
      'jpm',
      'mj2',
      'pcx',
      'tga',
      'wbmp',
      'xbm',
      'dib',
      'emf',
      'wmf',
      'ras',
      'icns',
      'cur',
      'fpx',
      'bpg',
      'qoi',
      'hdr',
      'exr',
      'pbm',
      'pgm',
      'ppm',
      'pam',
      'dng',
      'psd',
      'mp4',
      'm4v',
      'webm',
      'mkv',
      'avi',
      'mov',
      'wmv',
      'flv',
      'ogv',
      '3gp',
      '3g2',
      'mpg',
      'mpeg',
      'm3u8',
      'm3u',
      'mpd',
      'ts',
      'm4s',
      'ism',
      'isml',
      'rm',
      'rmvb',
      'mxf',
      'm2ts',
      'mts',
      'vob',
      'f4v',
      'f4p',
      'wtv',
      'dvr-ms',
      'gxf',
      'lxf',
      'pva',
      'roq',
      'smk',
      'bik',
      'viv',
      'yuv',
      'y4m',
      'h264',
      'h265',
      'hevc',
      'vc1',
      'mpegts',
      'mp3',
      'wav',
      'ogg',
      'oga',
      'flac',
      'aac',
      'm4a',
      'wma',
      'aiff',
      'aif',
      'opus',
      'weba',
      'amr',
      'ac3',
      'eac3',
      'caf',
      'mka',
      'm4b',
      'm4p',
      'mid',
      'midi',
      'f4a',
      'f4b',
      'aifc',
      'au',
      'snd',
      'ra',
      'ram',
      'rmi',
      'mpc',
      'ape',
      'tak',
      'tta',
      'wv',
      'spx',
      'voc',
      '8svx',
      'pls',
      'asx',
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'txt',
      'rtf',
      'odt',
      'ods',
      'odp',
      'csv',
      'epub',
      'mobi',
      'vtt',
      'srt',
      'ttml',
      'ass',
      'ssa',
    };
    if (known.contains(pathExtension)) return pathExtension;
    for (final key in ['format', 'f', 'type', 'output', 'fm', 'ext']) {
      final value =
          uri.queryParameters[key]?.toLowerCase().replaceFirst('.', '');
      if (value != null && known.contains(value)) return value;
    }
    return '';
  }

  String? _securityHint(Uri uri) {
    final host = uri.host.toLowerCase();
    if (uri.userInfo.isNotEmpty) {
      return 'URL contains embedded login information · check source';
    }
    if (uri.scheme == 'http') {
      return 'Unencrypted HTTP · check source before downloading';
    }
    if (host.startsWith('localhost') ||
        host.endsWith('.local') ||
        host == '::1' ||
        host.startsWith('fc') ||
        host.startsWith('fd') ||
        host.startsWith('fe80') ||
        host.startsWith('10.') ||
        host.startsWith('192.168.') ||
        host.startsWith('127.') ||
        host.startsWith('169.254.') ||
        _privateIpv4.hasMatch(host)) {
      return 'Local network address · check source before downloading';
    }
    if (host.startsWith('xn--') ||
        host.split('.').any((label) => label.startsWith('xn--'))) {
      return 'Internationalized domain · check the address';
    }
    if (_nonAscii.hasMatch(host)) {
      return 'Unicode domain · verify the spelling';
    }
    if (uri.queryParametersAll.length > 50) {
      return 'Unusually many URL parameters · check source';
    }
    const suspiciousTlds = {
      'tk',
      'ml',
      'ga',
      'cf',
      'gq',
      'xyz',
      'top',
      'club',
      'work',
      'date',
      'racing',
      'win',
      'bid',
      'stream',
      'download',
      'loan',
      'men',
      'click',
      'link',
      'trade',
      'party',
      'science',
      'review',
      'country',
      'kim',
      'cricket',
      'webcam',
      'faith',
      'accountant',
    };
    if (suspiciousTlds.contains(host.split('.').last)) {
      return 'This domain ending is often abused · check source';
    }
    final encodedUrl = uri.toString();
    if (_percentEscape.allMatches(encodedUrl).length * 3 / encodedUrl.length >
        .3) {
      return 'Heavily encoded URL · check source';
    }
    var decodedUrl = uri.toString().toLowerCase();
    try {
      decodedUrl = Uri.decodeComponent(decodedUrl);
    } catch (_) {}
    if (decodedUrl.contains('javascript:') ||
        decodedUrl.contains('<script') ||
        _scriptAttribute.hasMatch(decodedUrl)) {
      return 'URL contains script-like content · check source';
    }
    if (host == 'bit.ly' ||
        host == 'tinyurl.com' ||
        host == 't.co' ||
        host == 'goo.gl' ||
        host == 'ow.ly' ||
        host == 'is.gd') {
      return 'Shortened URL hides its destination · check source';
    }
    return null;
  }

  String? _platformType(Uri uri) {
    final host = uri.host.toLowerCase().replaceFirst(_wwwPrefix, '');
    final path = '${uri.path}${uri.hasQuery ? '?${uri.query}' : ''}';
    if (_platformVideoHosts.contains(host)) {
      if (host == 'youtube.com' &&
          !(path.startsWith('/watch?') ||
              path.startsWith('/embed/') ||
              path.startsWith('/v/'))) {
        return null;
      }
      if (host == 'vimeo.com' && !_vimeoPath.hasMatch(path)) return null;
      if (host == 'dailymotion.com' && !_dailymotionPath.hasMatch(path)) {
        return null;
      }
      if (host == 'twitch.tv' && !_twitchPath.hasMatch(path)) return null;
      if (host == 'tiktok.com' && !_tiktokPath.hasMatch(path)) return null;
      if ((host == 'facebook.com' ||
              host == 'instagram.com' ||
              host == 'twitter.com' ||
              host == 'x.com') &&
          !_socialVideoPath.hasMatch(path)) {
        return null;
      }
      return 'video';
    }
    if (_platformAudioHosts.contains(host) || host.endsWith('.bandcamp.com')) {
      if (host == 'spotify.com' && !_spotifyPath.hasMatch(path)) {
        return null;
      }
      return 'audio';
    }
    if (host == 'docs.google.com' && !_googleDocsPath.hasMatch(path)) {
      return null;
    }
    if (host == 'drive.google.com' && !_googleDrivePath.hasMatch(path)) {
      return null;
    }
    if (host == 'dropbox.com' && !_dropboxPath.hasMatch(path)) return null;
    if (host == 'scribd.com' && !_scribdPath.hasMatch(path)) return null;
    if (host == 'box.com' && !_boxPath.hasMatch(path)) return null;
    if (host.endsWith('.sharepoint.com') &&
        !_sharepointPath.hasMatch(path)) {
      return null;
    }
    if (_platformDocumentHosts.contains(host) ||
        host.endsWith('.sharepoint.com')) {
      return 'document';
    }
    return null;
  }

  bool _isFacebookPage(String rawUrl) {
    final host = Uri.tryParse(rawUrl)?.host.toLowerCase() ?? '';
    return host == 'facebook.com' ||
        host.endsWith('.facebook.com') ||
        host == 'fb.watch';
  }

  /// Reel/short-video feeds start the next clip while the user scrolls, which
  /// is not a user gesture. Those sites need gesture-free (usually muted)
  /// autoplay or the next clip never starts.
  bool _allowsGestureFreePlayback(String rawUrl) {
    if (_isFacebookPage(rawUrl)) return true;
    final host = Uri.tryParse(rawUrl)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return false;
    return host == 'x.com' ||
        host.endsWith('.x.com') ||
        host == 'twitter.com' ||
        host.endsWith('.twitter.com') ||
        host == 'instagram.com' ||
        host.endsWith('.instagram.com') ||
        host == 'tiktok.com' ||
        host.endsWith('.tiktok.com');
  }

  bool _isJunkImage(String url, int? width, int? height, String? foundIn) {
    if (foundIn == 'post images') return false;
    if ((width != null && width > 0 && width < 300) ||
        (height != null && height > 0 && height < 300)) {
      return true;
    }
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    if (host == 'static.xx.fbcdn.net' ||
        host == 'static.cdninstagram.com' ||
        host == 'fonts.gstatic.com' ||
        host == 'ssl.gstatic.com' ||
        host == 'www.gstatic.com' ||
        host == 'fonts.googleapis.com' ||
        host == 'abs.twimg.com') {
      return true;
    }
    final path = uri?.path.toLowerCase() ?? url.toLowerCase();
    return _junkImagePattern.hasMatch(path);
  }

  bool _isJunkVideo(
    String url,
    int? width,
    int? height,
    int? durationSeconds,
  ) {
    if (width != null &&
        height != null &&
        width > 0 &&
        height > 0 &&
        width < 300 &&
        height < 300) {
      return true;
    }
    if (durationSeconds != null && durationSeconds > 0 && durationSeconds < 2) {
      return true;
    }
    final uri = Uri.tryParse(url);
    final host = uri?.host.toLowerCase() ?? '';
    if (host == 'static.xx.fbcdn.net' ||
        host == 'static.cdninstagram.com' ||
        host == 'abs.twimg.com') {
      return true;
    }
    final path = uri?.path.toLowerCase() ?? url.toLowerCase();
    return _junkVideoPattern.hasMatch(path);
  }

  void _addCandidate(
      _BrowserTab tab, String url, String kind, String title, String mime,
      {String? alt,
      String? thumbnail,
      bool isPlaying = false,
      Map<String, String> requestHeaders = const {},
      int? width,
      int? height,
      int? size,
      int? durationSeconds,
      String? uploader,
      String? foundIn,
      bool downloadable = true,
      bool requiresExtractor = false,
      String? formatId,
      String? audioFormatId,
      String? audioUrl,
      String? audioMimeType,
      String? groupTitle,
      String? qualityLabel,
      String? sourcePage}) {
    if (!SettingsService.instance.isTypeEnabled(kind)) return;
    if (!SettingsService.instance.passesSizeThreshold(size)) return;
    if (kind == 'image' && SettingsService.instance.filterJunkMedia) {
      if (_isJunkImage(url, width, height, foundIn)) return;
      // No DOM dimensions (e.g. an image loaded through fetch/XHR). A known
      // payload this small is almost always an icon or sprite.
      final noDimensions =
          (width == null || width <= 0) && (height == null || height <= 0);
      if (noDimensions && size != null && size > 0 && size < 4096) return;
    }
    if (kind == 'video' &&
        SettingsService.instance.filterJunkMedia &&
        _isJunkVideo(url, width, height, durationSeconds)) {
      return;
    }
    if (kind == 'image' && _isFacebookPage(tab.url)) {
      if (foundIn == 'post images') {
        final stale = tab.candidates.entries
            .where((entry) =>
                entry.value.type == 'image' &&
                entry.value.foundIn != 'post images')
            .map((entry) => entry.value.url)
            .toList(growable: false);
        for (final staleUrl in stale) {
          tab.candidates.remove(staleUrl);
          tab.candidateKeys.removeWhere((_, value) => value == staleUrl);
        }
        if (stale.isNotEmpty && tab == _tab) setState(() {});
      } else {
        final authoritative = tab.candidates.values.any(
            (item) => item.type == 'image' && item.foundIn == 'post images');
        if (authoritative) return;
      }
    }
    var playing = isPlaying;
    if (!playing && kind == 'video' && foundIn == 'facebook embed') {
      // Facebook exposes HD/SD embed MP4s immediately. If the player is a
      // resolving blob for the same reel, promote the embed to the playing item
      // so the user gets a direct, downloadable source without waiting.
      final page = sourcePage ?? tab.url;
      final hasPlayingBlob = tab.candidates.values.any((item) =>
          item.type == 'video' &&
          item.isPlaying &&
          item.url.startsWith('blob:') &&
          _sameClipPage(item.sourcePage, page));
      if (hasPlayingBlob) playing = true;
    }
    if (playing &&
        kind == 'video' &&
        url.startsWith('blob:') &&
        _promoteDirectForBlob(tab, url, sourcePage ?? tab.url)) {
      return;
    }
    if (kind == 'video' && url.startsWith('blob:')) {
      if (tab.preferredDirectBlobs.contains(url)) return;
      final hasExtractorVideo = tab.candidates.values.any((item) =>
          item.type == 'video' && item.formatId != null && item.isDownloadable);
      final host = Uri.tryParse(tab.url.trim())?.host.toLowerCase() ?? '';
      final isYouTube = host.endsWith('youtube.com') || host == 'youtu.be';
      if (isYouTube) {
        if (tab.blobVideoPlaying != playing) {
          tab.blobVideoPlaying = playing;
          _scheduleCandidateRefresh(tab);
        }
        return;
      }
      if (hasExtractorVideo && !playing) {
        if (tab.blobVideoPlaying) {
          tab.blobVideoPlaying = false;
          _scheduleCandidateRefresh(tab);
        }
        return;
      }
      if (playing && !tab.blobVideoPlaying) {
        tab.blobVideoPlaying = true;
        _scheduleCandidateRefresh(tab);
      }
    }
    // Only one video can be "currently playing"; a new play event clears the
    // previous one so Reels scrolling always points at the visible video.
    if (kind == 'video' && playing) {
      var cleared = false;
      for (final entry in tab.candidates.entries.toList(growable: false)) {
        final item = entry.value;
        if (item.type == 'video' && item.isPlaying && item.url != url) {
          tab.candidates[entry.key] = item.withPlaying(false);
          cleared = true;
        }
      }
      if (cleared) _scheduleCandidateRefresh(tab);
    }
    final candidate = MediaItem(
      url: url,
      type: kind,
      title: title,
      mimeType: mime,
      thumbnail: thumbnail,
      isPlaying: playing,
      requestHeaders: requestHeaders,
      sourcePage: sourcePage ?? tab.url,
      alt: alt,
      width: width,
      height: height,
      size: size,
      durationSeconds: durationSeconds,
      uploader: uploader,
      foundIn: foundIn,
      isDownloadable: downloadable,
      formatId: formatId,
      audioFormatId: audioFormatId,
      audioUrl: audioUrl,
      audioMimeType: audioMimeType,
      groupTitle: groupTitle,
      qualityLabel: qualityLabel,
      requiresExtractor: requiresExtractor,
    );
    _updateHistoryThumbnail(candidate);
    final baseKey = _normalizedCandidateKey(candidate.url);
    final key =
        candidate.formatId == null ? baseKey : '$baseKey|${candidate.formatId}';
    final existingUrl = tab.candidateKeys[key];
    final existing = existingUrl == null ? null : tab.candidates[existingUrl];
    if (existing != null) {
      if (((existing.width == null || existing.width == 0) &&
              ((candidate.width ?? 0) > 0 || (candidate.height ?? 0) > 0)) ||
          (existing.thumbnail == null && candidate.thumbnail != null) ||
          (existing.requestHeaders.isEmpty &&
              candidate.requestHeaders.isNotEmpty) ||
          (existing.formatId == null && candidate.formatId != null) ||
          (existing.audioFormatId == null && candidate.audioFormatId != null) ||
          ((candidate.foundIn == 'video element' ||
                  candidate.foundIn == 'media element') &&
              existing.sourcePage != candidate.sourcePage) ||
          ((candidate.foundIn == 'video element' ||
                  candidate.foundIn == 'media element') &&
              existing.isPlaying != candidate.isPlaying)) {
        final updated = MediaItem(
          url: existing.url,
          type: existing.type,
          title: candidate.foundIn == 'yt-dlp on device'
              ? candidate.title
              : existing.title,
          mimeType: candidate.mimeType ?? existing.mimeType,
          thumbnail: existing.thumbnail ?? candidate.thumbnail,
          isPlaying: candidate.foundIn == 'video element' ||
                  candidate.foundIn == 'media element'
              ? candidate.isPlaying
              : existing.isPlaying,
          sourcePage: (candidate.foundIn == 'video element' ||
                  candidate.foundIn == 'media element')
              ? candidate.sourcePage
              : existing.sourcePage,
          size: candidate.size ?? existing.size,
          alt: candidate.alt?.isNotEmpty == true ? candidate.alt : existing.alt,
          width: candidate.width ?? existing.width,
          height: candidate.height ?? existing.height,
          durationSeconds:
              candidate.durationSeconds ?? existing.durationSeconds,
          uploader: candidate.uploader ?? existing.uploader,
          formatId: candidate.formatId ?? existing.formatId,
          audioFormatId: candidate.audioFormatId ?? existing.audioFormatId,
          audioUrl: candidate.audioUrl ?? existing.audioUrl,
          audioMimeType: candidate.audioMimeType ?? existing.audioMimeType,
          groupTitle: candidate.groupTitle ?? existing.groupTitle,
          qualityLabel: candidate.qualityLabel ?? existing.qualityLabel,
          foundIn: candidate.foundIn ?? existing.foundIn,
          requestHeaders: candidate.requestHeaders.isNotEmpty
              ? candidate.requestHeaders
              : existing.requestHeaders,
          isDownloadable: existing.isDownloadable,
          requiresExtractor:
              candidate.requiresExtractor || existing.requiresExtractor,
        );
        tab.candidates[existing.url] = updated;
        _scheduleCandidateRefresh(tab);
        if (updated.type == 'video' && updated.isPlaying) {
          _extractForClip(tab, updated.sourcePage);
        }
      }
      return;
    }
    if (tab.candidates.length >= 500) return;
    if (foundIn != 'yt-dlp on device') {
      DetectionLogService.instance.log(
        'browser',
        'found',
        candidate.url,
        detail: _logDetail(kind, foundIn, size, durationSeconds),
      );
    }
    void add() {
      tab.candidates[candidate.url] = candidate;
      tab.candidateKeys[key] = candidate.url;
    }

    add();
    if (kind == 'video' && playing && url.startsWith('blob:')) {
      // If a playable direct result represents this clip, prefer it and stop
      // re-adding the blob fragment on later scans.
      for (final other in tab.candidates.values.toList(growable: false)) {
        if (other.type != 'video' || !other.isDownloadable) continue;
        if (other.url.startsWith('blob:')) continue;
        final embedMatch = other.foundIn == 'facebook embed' &&
            _sameClipPage(other.sourcePage, candidate.sourcePage);
        if (!embedMatch && !_matchesPlaying(other, candidate)) continue;
        tab.preferredDirectBlobs.add(url);
        if (!other.isPlaying) {
          tab.candidates[other.url] = other.withPlaying(true);
        }
        tab.candidates.remove(url);
        tab.candidateKeys.removeWhere((key, value) => value == url);
        _scheduleCandidateRefresh(tab);
        return;
      }
    }
    if (kind == 'video' && playing) {
      // Reels change clips without a navigation the extractor sees, so pull
      // the direct stream for the clip that is actually on screen.
      _extractForClip(tab, candidate.sourcePage);
    }
    if (kind == 'video' && thumbnail != null && thumbnail.isNotEmpty) {
      tab.videoPoster = thumbnail;
    }
    _scheduleCandidateRefresh(tab);
  }

  String _normalizedCandidateKey(String rawUrl) {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme == 'blob') return rawUrl;
    // Byte-range parameters change on every request for the same file; only
    // Facebook's CDN signature params are also ignored, so other sites keep
    // their own distinct query keys.
    const volatile = {'bytestart', 'byteend', 'range'};
    final host = uri.host.toLowerCase();
    final facebookHost =
        host.contains('fbcdn.net') || host.endsWith('facebook.com');
    final sorted = <String, dynamic>{};
    final keys = uri.queryParametersAll.keys.toList()..sort();
    for (final key in keys) {
      final lower = key.toLowerCase();
      if (volatile.contains(lower)) continue;
      if (facebookHost && (lower == 'oh' || lower == 'oe')) continue;
      final values = uri.queryParametersAll[key]!;
      sorted[key] = values.length == 1 ? values.single : values;
    }
    return uri
        .replace(queryParameters: sorted.isEmpty ? null : sorted, fragment: '')
        .toString();
  }

  /// Whether an extracted result represents the clip currently playing in the
  /// page. Reel feeds preload the next clip, so URL/thumbnail/duration matching
  /// is used instead of assuming the first extractor result is current.
  bool _matchesPlaying(MediaItem a, MediaItem b) {
    if (a.url == b.url) return true;
    final ka = _normalizedCandidateKey(a.url);
    final kb = _normalizedCandidateKey(b.url);
    if (!ka.startsWith('blob:') && !kb.startsWith('blob:') && ka == kb) {
      return true;
    }
    final ta = _thumbnailKey(a.thumbnail);
    final tb = _thumbnailKey(b.thumbnail);
    if (ta.isNotEmpty && ta == tb) return true;
    final da = a.durationSeconds;
    final db = b.durationSeconds;
    if (da != null && db != null && da > 0 && db > 0 && (da - db).abs() <= 1) {
      if (a.width != null && b.width != null && a.width != b.width) return false;
      if (a.height != null && b.height != null && a.height != b.height) {
        return false;
      }
      return true;
    }
    return false;
  }

  String _thumbnailKey(String? url) {
    if (url == null || url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    if (uri == null) return url;
    final path = uri.path.replaceFirst(
      RegExp(r'\.(jpe?g|png|webp|gif|avif)$', caseSensitive: false),
      '',
    );
    return '${uri.host}$path';
  }

  /// Looser same-clip check used to group a playing blob with its direct
  /// formats even when the resolutions differ (e.g. a 720p player blob and a
  /// 1080p HLS result). Thumbnail/duration identify the clip; resolution does
  /// not have to match.
  bool _sameClipLoose(MediaItem a, MediaItem b) {
    if (a.url == b.url) return true;
    final ka = _normalizedCandidateKey(a.url);
    final kb = _normalizedCandidateKey(b.url);
    if (!ka.startsWith('blob:') && !kb.startsWith('blob:') && ka == kb) {
      return true;
    }
    final ta = _thumbnailKey(a.thumbnail);
    final tb = _thumbnailKey(b.thumbnail);
    if (ta.isNotEmpty && ta == tb) return true;
    final da = a.durationSeconds;
    final db = b.durationSeconds;
    return da != null &&
        db != null &&
        da > 0 &&
        db > 0 &&
        (da - db).abs() <= 1;
  }

  /// Same page path on the same host, ignoring query strings. Used to tell
  /// whether extractor results belong to the clip page we actually extracted.
  bool _sameClipPage(String? first, String? second) {
    if (first == null || second == null) return false;
    final a = Uri.tryParse(first);
    final b = Uri.tryParse(second);
    if (a == null || b == null) return false;
    if (a.host.toLowerCase() != b.host.toLowerCase()) return false;
    String path(Uri uri) {
      final trimmed = uri.path.replaceAll(RegExp(r'/+$'), '');
      return trimmed.isEmpty ? '/' : trimmed;
    }

    return path(a) == path(b);
  }

  bool _promoteDirectForBlob(
    _BrowserTab tab,
    String blobUrl,
    String sourcePage,
  ) {
    if (!blobUrl.startsWith('blob:')) return false;
    for (final other in tab.candidates.values.toList(growable: false)) {
      if (other.type != 'video' || !other.isDownloadable) continue;
      if (other.url.startsWith('blob:')) continue;
      final isEmbed = other.foundIn == 'facebook embed' &&
          _sameClipPage(other.sourcePage, sourcePage);
      if (!isEmbed) continue;
      tab.preferredDirectBlobs.add(blobUrl);
      if (!other.isPlaying) {
        tab.candidates[other.url] = other.withPlaying(true);
      }
      tab.candidates.remove(blobUrl);
      tab.candidateKeys.removeWhere((key, value) => value == blobUrl);
      _scheduleCandidateRefresh(tab);
      return true;
    }
    return false;
  }

  void _extractForClip(_BrowserTab tab, String? sourcePage) {
    final clipUrl = _extractionUrl(sourcePage ?? tab.url);
    if (clipUrl.isEmpty) return;
    if (!tab.extractedClips.add(clipUrl)) return;
    tab.resolvingUntil = DateTime.now().add(const Duration(seconds: 25));
    if (mounted && tab == _tab) setState(() {});
    unawaited(_extractPageWithYtDlp(tab, clipUrl));
  }

  bool _isResolvingClip(MediaItem item) {
    if (!item.isPlaying || !item.url.startsWith('blob:')) return false;
    final until = _tab.resolvingUntil;
    return until != null && DateTime.now().isBefore(until);
  }

  Future<int> _scanPage(_BrowserTab tab, {bool deep = true}) async {
    final controller = tab.controller;
    if (controller == null || tab.scanning) return 0;
    tab.scanning = true;
    try {
      final filterJunk = SettingsService.instance.filterJunkMedia;
      final result = await controller
          .evaluateJavascript(
            source:
                'window.__linkyFilterJunk = $filterJunk;\n${deep ? _monitorScanScript : _quickScanScript}',
          )
          .timeout(const Duration(seconds: 8), onTimeout: () => null);
      if (result is! List) return 0;
      final before = tab.candidateKeys.length;
      for (final entry in result) {
        if (entry is! Map) continue;
        _considerUrl(
          tab,
          entry['url']?.toString(),
          initiator: entry['kind']?.toString(),
          title: entry['title']?.toString(),
          alt: entry['alt']?.toString(),
          width: entry['width'] is num ? (entry['width'] as num).toInt() : null,
          height:
              entry['height'] is num ? (entry['height'] as num).toInt() : null,
          size: entry['size'] is num ? (entry['size'] as num).toInt() : null,
          foundIn: entry['foundIn']?.toString(),
          thumbnail: entry['thumbnail']?.toString(),
          isPlaying: entry['isPlaying'] == true,
        );
      }
      final added = tab.candidateKeys.length - before;
      tab.lastScanAdded = added;
      if (added > 0) {
        DetectionLogService.instance.log(
          'DOM',
          'scan',
          tab.url.trim(),
          detail: '${result.length} element(s) scanned · $added new',
        );
      }
      return added;
    } catch (_) {
      // The page can navigate or close while a scan is in flight.
    } finally {
      tab.scanning = false;
    }
    return 0;
  }

  void _onClickedLink(_BrowserTab tab, String message) {
    try {
      final data = jsonDecode(message);
      if (data is! Map) return;
      final url = data['url']?.toString();
      if (url == null) return;
      final uri = Uri.tryParse(url);
      if (uri == null ||
          !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
        return;
      }
      tab.lastClickedUrl = url;
      tab.lastClickedAt = DateTime.now();
    } catch (_) {}
  }

  String? _recentClickedUrl(_BrowserTab tab) {
    final at = tab.lastClickedAt;
    final url = tab.lastClickedUrl;
    if (at == null || url == null) return null;
    if (DateTime.now().difference(at) > const Duration(seconds: 20)) {
      return null;
    }
    return url;
  }

  void _clearClickedLink(_BrowserTab tab) {
    tab.lastClickedUrl = null;
    tab.lastClickedAt = null;
  }

  void _onScriptMedia(_BrowserTab tab, String message) {
    try {
      final data = jsonDecode(message) as Map<String, dynamic>;
      final mime = (data['type'] ?? '').toString().toLowerCase();
      final kind = mime.startsWith('audio/')
          ? 'audio'
          : mime.startsWith('image/')
              ? 'image'
              : mime.contains('mpegurl') ||
                      mime.contains('dash+xml') ||
                      mime.startsWith('video/')
                  ? 'video'
                  : 'document';
      final uri = Uri.tryParse((data['url'] ?? '').toString());
      if (uri == null) return;
      final explicitKind = (data['kind'] ?? '').toString();
      final resolvedKind = explicitKind.isNotEmpty ? explicitKind : kind;
      final isPlaying = data['isPlaying'] == true;
      final duration = (data['durationSeconds'] as num?)?.round();
      final size = (data['size'] as num?)?.toInt();
      final thumbnailRaw = (data['thumbnail'] ?? '').toString();
      final thumbnail = thumbnailRaw.isEmpty ? null : thumbnailRaw;
      final width = (data['width'] as num?)?.toInt();
      final height = (data['height'] as num?)?.toInt();
      final pageRaw = (data['page'] ?? '').toString();
      final sourcePage = pageRaw.isEmpty ? null : pageRaw;
      final titleRaw = (data['title'] ?? '').toString().trim();
      final fallbackTitle =
          uri.pathSegments.isEmpty ? resolvedKind : uri.pathSegments.last;
      final title = titleRaw.isNotEmpty ? titleRaw : fallbackTitle;
      if ({'http', 'https'}.contains(uri.scheme)) {
        _addCandidate(
          tab,
          uri.toString(),
          resolvedKind,
          title,
          mime,
          foundIn: (data['foundIn'] ?? 'fetch/XHR').toString(),
          isPlaying: isPlaying,
          durationSeconds: duration,
          size: size,
          thumbnail: thumbnail,
          width: width,
          height: height,
          sourcePage: sourcePage,
        );
      } else if (uri.scheme == 'blob' &&
          (resolvedKind == 'video' || resolvedKind == 'audio')) {
        _addCandidate(
          tab,
          uri.toString(),
          resolvedKind,
          'Browser ${resolvedKind == 'audio' ? 'audio' : 'video'}',
          mime.isEmpty ? 'video/mp4' : mime,
          foundIn: (data['foundIn'] ?? 'media element').toString(),
          isPlaying: isPlaying,
          durationSeconds: duration,
          thumbnail: thumbnail,
          width: width,
          height: height,
          sourcePage: sourcePage,
        );
      }
    } catch (_) {}
  }

  Future<void> _installServiceWorkerInterceptor() async {
    if (_serviceWorkerHooked) return;
    _serviceWorkerHooked = true;
    try {
      final controller = ServiceWorkerController.instance();
      await controller.setServiceWorkerClient(
        ServiceWorkerClient(
          shouldInterceptRequest: (request) async {
            final uri = Uri.tryParse(request.url.toString());
            if (uri == null) return null;
            if (ChallengeHosts.isChallenge(uri)) return null;
            if (AdBlockService.instance.shouldBlock(uri)) {
              return WebResourceResponse(
                contentType: 'text/plain',
                data: Uint8List(0),
              );
            }
            if (!mounted) return null;
            final isStream = _looksLikeStream(uri);
            final extension = _mediaExtension(uri);
            final isImage =
                extension.isNotEmpty && _imageExtensions.contains(extension);
            if (!isStream && (extension.isEmpty || isImage)) return null;
            final headers = request.headers ?? const <String, String>{};
            _considerUrl(
              _tab,
              uri.toString(),
              initiator: 'service worker',
              requestHeaders: headers,
            );
            if (isStream) {
              unawaited(_probeMediaRequest(_tab, uri.toString(), headers));
            }
            return null;
          },
        ),
      );
    } catch (_) {}
  }

  void _startMonitoring(_BrowserTab tab) {
    tab.monitorTimer?.cancel();
    tab.monitorTimer = null;
    if (!mounted || !_appForeground || tab != _tab || tab.showHome) return;
    unawaited(_scanPage(tab));
    tab.monitorDelay = const Duration(milliseconds: 1200);
    _scheduleMonitorTick(tab);
  }

  /// Scans quickly after activity and backs off up to 8 s when the page stops
  /// producing new media, so idle pages stop burning CPU every few seconds.
  void _scheduleMonitorTick(_BrowserTab tab) {
    tab.monitorTimer?.cancel();
    tab.monitorTimer = Timer(tab.monitorDelay, () async {
      if (!mounted || !_appForeground || tab != _tab || tab.showHome) return;
      await _scanPage(tab, deep: false);
      if (tab.lastScanAdded > 0) {
        tab.monitorDelay = const Duration(milliseconds: 1200);
      } else {
        final doubled = tab.monitorDelay * 2;
        tab.monitorDelay = doubled > const Duration(seconds: 8)
            ? const Duration(seconds: 8)
            : doubled;
      }
      _scheduleMonitorTick(tab);
    });
  }

  Future<void> _injectAdBlockStyles(
    InAppWebViewController controller,
    String url,
  ) async {
    if (!SettingsService.instance.adBlockEnabled) return;
    final script = AdBlockService.instance.cosmeticScript(Uri.tryParse(url));
    if (script.isEmpty) return;
    try {
      await controller.evaluateJavascript(source: script);
    } catch (_) {}
  }

  void _syncAdBlockState(bool enabled) {
    final source = 'window.__linkyAdBlockEnabled = $enabled;';
    for (final tab in _tabs) {
      final controller = tab.controller;
      if (controller == null) continue;
      unawaited(
        controller.evaluateJavascript(source: source).catchError((_) => null),
      );
    }
  }

  void _resetCandidates([_BrowserTab? target]) {
    final tab = target ?? _tab;
    tab.generation++;
    if (tab.candidates.isEmpty &&
        tab.candidateKeys.isEmpty &&
        !tab.blobVideoPlaying &&
        tab.preferredDirectBlobs.isEmpty &&
        tab.extractedClips.isEmpty) {
      return;
    }
    void clear() {
      tab.candidates.clear();
      tab.candidateKeys.clear();
      tab.expandedStreamUrls.clear();
      tab.preferredDirectBlobs.clear();
      tab.extractedClips.clear();
      tab.resolvingUntil = null;
      tab.blobVideoPlaying = false;
    }

    if (tab == _tab) {
      setState(clear);
    } else {
      clear();
    }
  }

  bool _sameSite(String first, String second) {
    final firstHost = Uri.tryParse(first)?.host.toLowerCase() ?? '';
    final secondHost = Uri.tryParse(second)?.host.toLowerCase() ?? '';
    if (firstHost.isEmpty || secondHost.isEmpty) return false;
    String bare(String host) => host.replaceFirst(_wwwPrefix, '');
    String base(String host) {
      final parts = host.split('.');
      return parts.length >= 2
          ? parts.sublist(parts.length - 2).join('.')
          : host;
    }

    final firstBare = bare(firstHost);
    final secondBare = bare(secondHost);
    if (firstBare == secondBare) return true;
    final firstBase = base(firstBare);
    final secondBase = base(secondBare);
    if (firstBase == secondBase) return true;
    const youtubeHosts = {'youtube.com', 'youtu.be', 'youtube-nocookie.com'};
    return youtubeHosts.contains(firstBase) &&
        youtubeHosts.contains(secondBase);
  }

  void _scheduleYtDlpRetry(_BrowserTab tab, String pageUrl) {
    if (!tab.ytDlpRetried.add(pageUrl)) return;
    Future<void>.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
      if (!_sameClipPage(_extractionUrl(tab.url.trim()), pageUrl)) return;
      _extractPageWithYtDlp(tab, pageUrl);
    });
  }

  /// X's media viewer keeps the original status in the path while the clip the
  /// user is watching is named by `currentTweet`/`currentTweetUser`. Extracting
  /// the path grabs the wrong (usually next) clip, so normalize to the status
  /// URL of the visible clip.
  String _extractionUrl(String pageUrl) {
    final uri = Uri.tryParse(pageUrl);
    if (uri == null) return pageUrl;
    final host = uri.host.toLowerCase();
    final isX = host == 'x.com' ||
        host.endsWith('.x.com') ||
        host == 'twitter.com' ||
        host.endsWith('.twitter.com');
    if (!isX) return pageUrl;
    if (!uri.path.toLowerCase().contains('mediaviewer')) return pageUrl;
    final tweet = uri.queryParameters['currentTweet'];
    final user = uri.queryParameters['currentTweetUser'];
    if (tweet == null || tweet.isEmpty || user == null || user.isEmpty) {
      return pageUrl;
    }
    return 'https://x.com/$user/status/$tweet';
  }

  Future<void> _extractPageWithYtDlp(
    _BrowserTab tab,
    String pageUrl,
  ) async {
    final uri = Uri.tryParse(pageUrl);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    final extractUrl = _extractionUrl(pageUrl);
    if (SettingsService.instance.onlySupportedSites &&
        !SettingsService.instance.isSupportedSite(extractUrl)) {
      DetectionLogService.instance.log(
        'yt-dlp',
        'skipped',
        extractUrl,
        detail: 'Site is not in the supported list.',
      );
      return;
    }
    if (tab.ytDlpInspectedUrl == pageUrl) return;
    tab.ytDlpInspectedUrl = pageUrl;
    final generation = tab.generation;
    DetectionLogService.instance.log('yt-dlp', 'start', extractUrl);
    try {
      final cookieText = await PlatformExtractor().cookieTextFor(
        extractUrl,
        webViewController: tab.controller,
      );
      var results = await PlatformExtractor().extract(
        extractUrl,
        cookieText: cookieText,
      );
      if (results.isEmpty && TiktokResolver.isTiktok(extractUrl)) {
        final item = await TiktokResolver.instance.resolve(extractUrl);
        if (item != null) results = [item];
      }
      if (!mounted ||
          generation != tab.generation ||
          !_sameSite(tab.url.trim(), pageUrl)) {
        DetectionLogService.instance
            .log('yt-dlp', 'discarded', pageUrl, detail: 'Stale page state.');
        return;
      }
      final summary = results
          .take(3)
          .map((item) => _logDetail(
                item.type,
                item.qualityLabel,
                item.size,
                item.durationSeconds,
              ))
          .join(' | ');
      DetectionLogService.instance.log(
        'yt-dlp',
        results.isEmpty ? 'empty' : 'found',
        pageUrl,
        detail: results.isEmpty
            ? '0 item(s)'
            : results.length > 3
                ? '$summary | +${results.length - 3} more'
                : summary,
      );
      if (results.isEmpty) {
        tab.ytDlpInspectedUrl = null;
        _scheduleYtDlpRetry(tab, pageUrl);
      }
      // Match the extractor result to the clip that is actually playing in the
      // page instead of assuming the first result is the current reel. On reel
      // feeds the first result is often the next video, which used to steal
      // the playing marker from the visible clip.
      MediaItem? playingCandidate;
      for (final item in tab.candidates.values) {
        if (item.type == 'video' && item.isPlaying) {
          playingCandidate = item;
          break;
        }
      }
      MediaItem? playMatch;
      if (playingCandidate != null) {
        for (final item in results) {
          if (item.type != 'video' || !item.isDownloadable) continue;
          if (_matchesPlaying(item, playingCandidate)) {
            playMatch = item;
            break;
          }
        }
        if (playMatch == null) {
          for (final item in results) {
            if (item.type != 'video' || !item.isDownloadable) continue;
            if (_sameClipLoose(item, playingCandidate)) {
              playMatch = item;
              break;
            }
          }
        }
        // We extracted the exact clip page; trust its first video result even
        // when the extractor omits matching duration/thumbnail metadata.
        if (playMatch == null &&
            _sameClipPage(playingCandidate.sourcePage, extractUrl)) {
          for (final item in results) {
            if (item.type == 'video' && item.isDownloadable) {
              playMatch = item;
              break;
            }
          }
        }
      }
      if (playMatch != null) tab.resolvingUntil = null;
      for (final item in results) {
        final markPlaying = playMatch != null && identical(item, playMatch);
        _addCandidate(
          tab,
          item.url,
          item.type,
          item.title ?? item.type,
          item.mimeType ?? (item.type == 'video' ? 'video/mp4' : 'audio/*'),
          thumbnail: item.thumbnail,
          requestHeaders: item.requestHeaders,
          width: item.width,
          height: item.height,
          size: item.size,
          durationSeconds: item.durationSeconds,
          uploader: item.uploader,
          foundIn: item.foundIn ?? 'yt-dlp on device',
          downloadable: item.isDownloadable,
          requiresExtractor: item.requiresExtractor,
          formatId: item.formatId,
          audioFormatId: item.audioFormatId,
          audioUrl: item.audioUrl,
          audioMimeType: item.audioMimeType,
          groupTitle: item.groupTitle,
          qualityLabel: item.qualityLabel,
          sourcePage: item.sourcePage ?? extractUrl,
          isPlaying: markPlaying,
        );
      }
      if (results.any((item) => item.type == 'video' && item.isDownloadable)) {
        final removedPlayingBlob = tab.candidates.values.any((value) =>
            value.type == 'video' &&
            value.url.startsWith('blob:') &&
            value.isPlaying);
        void prune() {
          if (removedPlayingBlob) tab.blobVideoPlaying = true;
          final removeKeys = <String>{};
          for (final entry in tab.candidates.entries) {
            final value = entry.value;
            if (value.type != 'video' || !value.url.startsWith('blob:')) {
              continue;
            }
            // Keep the playing blob only when no direct result represents it.
            if (playMatch == null && value.isPlaying) continue;
            removeKeys.add(entry.key);
          }
          for (final key in removeKeys) {
            tab.candidates.remove(key);
          }
          tab.candidateKeys
              .removeWhere((key, value) => removeKeys.contains(value));
        }

        if (tab == _tab) {
          setState(prune);
        } else {
          prune();
        }
      }
    } catch (error) {
      DetectionLogService.instance
          .log('yt-dlp', 'error', pageUrl, detail: '$error');
      tab.ytDlpInspectedUrl = null;
      _scheduleYtDlpRetry(tab, pageUrl);
    }
  }

  List<MediaItem> get _playingVideos {
    final playing = _candidates.values
        .where((item) => item.type == 'video' && item.isPlaying)
        .toList(growable: false);
    if (playing.isNotEmpty) return playing;
    if (!_tab.blobVideoPlaying) return const [];
    final videos = _candidates.values
        .where((item) =>
            item.type == 'video' &&
            item.isDownloadable &&
            item.formatId != null)
        .toList()
      ..sort(_compareCandidateOptions);
    return videos.isEmpty ? const [] : [videos.first];
  }

  Widget _playingVideoStrip(List<MediaItem> videos) => SizedBox(
        height: 76,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          children: videos
              .map((item) => Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Material(
                      color: AppColors.forestSurface,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _showCandidates(videosOnly: true),
                        child: Container(
                          width: 254,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: AppColors.forestBorder),
                          ),
                          child: Row(
                            children: [
                              MediaThumbnail(
                                type: 'video',
                                url: item.url,
                                poster: item.thumbnail ?? _tab.videoPoster,
                                size: 48,
                                fallback: const HugeIcon(icon: HugeIcons.strokeRoundedFilm01,
                                    color: AppColors.forestMuted),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.title ?? 'Video playing',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.body(13,
                                          weight: FontWeight.w700,
                                          color: AppColors.forestText),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _isResolvingClip(item)
                                          ? 'Resolving direct source…'
                                          : 'PLAYING · Tap for download options',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.label(11,
                                          color: _isResolvingClip(item)
                                              ? AppColors.forestMuted
                                              : AppColors.forestAccent),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ))
              .toList(),
        ),
      );

  Future<void> _toggleBookmark() async {
    final url = _addressController.text.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    final service = BookmarksService.instance;
    if (service.isBookmarked(url)) {
      await service.removeByUrl(url);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bookmark removed.')),
      );
      return;
    }
    String? title;
    try {
      title = await _webController?.getTitle();
    } catch (_) {}
    await service.add(url: url, title: title);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Bookmark added.')),
    );
  }

  Future<void> _recordVisit(
    WebUri? url,
    InAppWebViewController controller,
  ) async {
    final raw = url?.toString();
    if (raw == null || raw.isEmpty) return;
    final uri = Uri.tryParse(raw);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    String? title;
    try {
      title = await controller.getTitle();
    } catch (_) {}
    await HistoryService.instance.addVisit(
      url: raw,
      title: title,
      thumbnail: uri.host.isEmpty
          ? null
          : Uri(
              scheme: uri.scheme,
              host: uri.host,
              port: uri.hasPort ? uri.port : null,
              path: '/favicon.ico',
            ).toString(),
    );
  }

  void _updateHistoryThumbnail(MediaItem candidate) {
    final page = candidate.sourcePage ?? _addressController.text.trim();
    final uri = Uri.tryParse(page);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    String? thumbnail;
    if (candidate.thumbnail != null && candidate.thumbnail!.isNotEmpty) {
      thumbnail = candidate.thumbnail;
    } else if (candidate.type == 'image' &&
        (candidate.width ?? 0) >= 400 &&
        candidate.url.startsWith('http')) {
      thumbnail = candidate.url;
    }
    if (thumbnail == null) return;
    unawaited(HistoryService.instance.setThumbnail(page, thumbnail));
    unawaited(BookmarksService.instance.setThumbnail(page, thumbnail));
  }

  Future<void> _updateNavigationState(_BrowserTab tab) async {
    final controller = tab.controller;
    if (controller == null) return;
    final canGoBack = await controller.canGoBack();
    final canGoForward = await controller.canGoForward();
    if (!mounted) return;
    final changed =
        tab.canGoBack != canGoBack || tab.canGoForward != canGoForward;
    tab.canGoBack = canGoBack;
    tab.canGoForward = canGoForward;
    if (changed && tab == _tab) setState(() {});
  }

  Future<Map<String, String>> _headersFor(MediaItem item) async {
    final headers = <String, String>{...item.requestHeaders};
    try {
      final cookies = await CookieManager.instance().getCookies(
        url: WebUri(item.url),
        webViewController: _webController,
      );
      final cookieHeader =
          cookies.map((cookie) => '${cookie.name}=${cookie.value}').join('; ');
      if (cookieHeader.isNotEmpty &&
          !headers.keys.any((key) => key.toLowerCase() == 'cookie')) {
        headers['Cookie'] = cookieHeader;
      }
    } catch (_) {}
    final page = item.sourcePage ?? _addressController.text.trim();
    if (page.isNotEmpty &&
        !headers.keys.any((key) => key.toLowerCase() == 'referer')) {
      headers['Referer'] = page;
    }
    if (!headers.keys.any((key) => key.toLowerCase() == 'user-agent')) {
      headers['User-Agent'] =
          _tab.desktopMode ? _desktopUserAgent : _mobileUserAgent;
    }
    final pageUri = Uri.tryParse(page);
    if (pageUri != null &&
        {'http', 'https'}.contains(pageUri.scheme.toLowerCase()) &&
        !headers.keys.any((key) => key.toLowerCase() == 'origin')) {
      final port = pageUri.hasPort ? ':${pageUri.port}' : '';
      headers['Origin'] = '${pageUri.scheme}://${pageUri.host}$port';
    }
    return headers;
  }

  Future<void> _previewCandidate(MediaItem item) async {
    final uri = Uri.tryParse(item.url);
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) {
      _showTopToast('This item cannot be previewed.', error: true);
      return;
    }
    final headers = await _headersFor(item);
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RemotePreviewScreen(
          url: item.url,
          title: item.groupTitle ?? item.title ?? 'Preview',
          headers: headers,
        ),
      ),
    );
  }

  Future<void> _handleDownloadStart(
    _BrowserTab tab,
    DownloadStartRequest request,
  ) async {
    final url = request.url.toString();
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) return;
    final scheme = uri.scheme.toLowerCase();
    final mime = request.mimeType?.split(';').first.trim();
    final suggested = request.suggestedFilename?.trim();
    final pathName = uri.pathSegments.isEmpty ? '' : uri.pathSegments.last;
    final name = suggested != null && suggested.isNotEmpty
        ? suggested
        : (pathName.isNotEmpty ? pathName : 'download');
    if (scheme == 'blob') {
      await _downloadReadableBlob(
        tab,
        MediaItem(
          url: url,
          type: _downloadType(mime, name),
          title: name,
          mimeType: mime,
          sourcePage: tab.url,
        ),
      );
      return;
    }
    if (!{'http', 'https'}.contains(scheme)) {
      if (!mounted) return;
      _showTopToast('This download link is not supported.', error: true);
      return;
    }
    DetectionLogService.instance.log(
      'browser',
      'download',
      url,
      detail: 'Download started from the page',
    );
    await _downloadCandidate(
      MediaItem(
        url: url,
        type: _downloadType(mime, name),
        title: name,
        mimeType: mime,
        size: request.contentLength > 0 ? request.contentLength : null,
        sourcePage: tab.url,
        foundIn: 'page download',
        requestHeaders: {
          if (request.userAgent?.trim().isNotEmpty == true)
            'User-Agent': request.userAgent!.trim(),
        },
      ),
      tab: tab,
    );
  }

  String _downloadType(String? mime, String name) {
    final lowerMime = (mime ?? '').toLowerCase();
    if (lowerMime.startsWith('image/')) return 'image';
    if (lowerMime.startsWith('audio/')) return 'audio';
    if (lowerMime.startsWith('video/') ||
        lowerMime.contains('mpegurl') ||
        lowerMime.contains('dash+xml')) {
      return 'video';
    }
    final extension = name.toLowerCase().split('.').last;
    if (const {
      'jpg',
      'jpeg',
      'jpe',
      'png',
      'gif',
      'webp',
      'avif',
      'bmp',
      'heic',
      'heif',
      'svg',
    }.contains(extension)) {
      return 'image';
    }
    if (const {'mp4', 'm4v', 'webm', 'mov', '3gp', 'mkv', 'avi', 'flv'}
        .contains(extension)) {
      return 'video';
    }
    if (const {'mp3', 'm4a', 'aac', 'ogg', 'oga', 'opus', 'wav', 'flac'}
        .contains(extension)) {
      return 'audio';
    }
    return 'document';
  }

  Future<void> _downloadCandidate(
    MediaItem item, {
    _BrowserTab? tab,
  }) async {
    if (Uri.tryParse(item.url)?.scheme == 'blob') {
      await _downloadReadableBlob(tab ?? _tab, item);
      return;
    }
    final extension = Uri.parse(item.url).path.toLowerCase();
    final playlist = extension.endsWith('.pls') ||
        extension.endsWith('.asx') ||
        item.mimeType?.toLowerCase().contains('scpls') == true;
    if (playlist && item.formatId == null) {
      _showTopToast(
        'This playlist format is not supported yet.',
        error: true,
      );
      return;
    }
    setState(() => _downloading = true);
    try {
      final headers = await _headersFor(item);
      final record = await DownloadService.instance.enqueue(
        item,
        extraHeaders: headers,
      );
      if (!mounted) return;
      _showTopToast('Download started: ${record.filename}');
    } catch (error) {
      if (!mounted) return;
      _showTopToast('Could not start the download: $error', error: true);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<Directory> _captureDirectory() => LibraryFolders.instance.directoryFor(
        SettingsService.instance.downloadFolder,
      );

  String get _captureFolderLabel {
    final folder = SettingsService.instance.downloadFolder;
    return folder.isEmpty ? 'Library' : folder;
  }

  Future<void> _registerCaptured(File file, MediaItem item) async {
    String? taskId;
    try {
      final record = await DownloadService.instance.registerCapturedFile(
        file,
        title: item.title ?? item.groupTitle ?? file.uri.pathSegments.last,
        type: item.type == 'audio' ? 'audio' : 'video',
        sourcePage: item.sourcePage,
      );
      taskId = record.taskId;
    } catch (_) {}
    try {
      await NotificationService.downloadComplete(
        file.uri.pathSegments.last,
        taskId: taskId ?? 'capture-${DateTime.now().microsecondsSinceEpoch}',
      );
    } catch (_) {}
  }

  Future<void> _downloadReadableBlob(
    _BrowserTab tab,
    MediaItem item,
  ) async {
    final controller = tab.controller;
    if (controller == null) return;
    setState(() => _downloading = true);
    try {
      final captured = await _saveMseCapture(tab, item.url);
      if (captured != null && await captured.exists()) {
        if (await captured.length() < 32 * 1024) {
          try {
            await captured.delete();
          } catch (_) {}
          if (!mounted) return;
          setState(() => _downloading = false);
          _showTopToast(
            'The browser only exposed a tiny video fragment. Let the video play for a few seconds, then try again.',
            error: true,
          );
          return;
        }
        await _registerCaptured(captured, item);
        if (!mounted) return;
        _showTopToast(
          'Saved ${captured.uri.pathSegments.last} to $_captureFolderLabel.',
        );
        setState(() => _downloading = false);
        return;
      }
    } catch (_) {}
    final capture = Completer<File>();
    tab.blobCapture = capture;
    tab.blobBytesReceived = 0;
    try {
      final urlJson = jsonEncode(item.url);
      const maximumBytes = 512 * 1024 * 1024;
      await controller.evaluateJavascript(source: '''(async () => {
        const url = $urlJson;
        try {
          const response = await fetch(url);
          if (!response.ok) throw new Error(`Browser could not read this blob (\${response.status}).`);
          const blob = await response.blob();
          if (!blob.size) throw new Error('The browser returned an empty media blob.');
          if (blob.size > $maximumBytes) throw new Error('This media file is larger than Comet’s 512 MB capture limit.');
          const bridge = window.flutter_inappwebview;
          if (!bridge) throw new Error('The page capture bridge is unavailable.');
          await bridge.callHandler('linkyBlobStart', JSON.stringify({size: blob.size, mime: blob.type || 'video/mp4'}));
          const chunkSize = 64 * 1024;
          for (let offset = 0; offset < blob.size; offset += chunkSize) {
            const buffer = await blob.slice(offset, offset + chunkSize).arrayBuffer();
            const bytes = new Uint8Array(buffer);
            let binary = '';
            for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
            await bridge.callHandler('linkyBlobChunk', btoa(binary));
          }
          await bridge.callHandler('linkyBlobEnd', '');
        } catch (error) {
          try { await window.flutter_inappwebview?.callHandler('linkyBlobError', String(error?.message || error)); } catch (_) {}
        }
      })()''');
      final file = await capture.future.timeout(const Duration(minutes: 10));
      if (await file.length() < 32 * 1024) {
        try {
          await file.delete();
        } catch (_) {}
        if (!mounted) return;
        _showTopToast(
          'The browser only exposed a tiny video fragment. Let the video play for a few seconds, then try again.',
          error: true,
        );
        return;
      }
      if (!await _isPlayableCapture(file)) {
        try {
          await file.delete();
        } catch (_) {}
        if (!mounted) return;
        _showTopToast(
          'This stream is fragmented and cannot be saved as a video. '
          'Use the direct X/HLS format instead.',
          error: true,
        );
        return;
      }
      await _registerCaptured(file, item);
      if (!mounted) return;
      _showTopToast(
        'Saved ${file.uri.pathSegments.last} to $_captureFolderLabel.',
      );
    } catch (error) {
      await _abortBlobCapture(tab, error);
      if (!mounted) return;
      _showTopToast(
        'Could not save this browser video. Press play, let it buffer for a few seconds, then try again. ($error)',
        error: true,
      );
    } finally {
      tab.blobCapture = null;
      tab.blobSink = null;
      tab.blobFile = null;
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<bool> _startBlobCapture(
    _BrowserTab tab,
    String rawMetadata,
  ) async {
    try {
      final metadata = jsonDecode(rawMetadata) as Map<String, dynamic>;
      final size = (metadata['size'] as num?)?.toInt() ?? 0;
      if (size <= 0 || size > 512 * 1024 * 1024) {
        throw const FormatException(
            'The video size is invalid or exceeds 512 MB.');
      }
      final mime = (metadata['mime'] as String?) ?? 'video/mp4';
      if (!mime.toLowerCase().startsWith('video/')) {
        throw const FormatException('The browser blob is not a video file.');
      }
      final directory = await _captureDirectory();
      final extension = MediaDownloader.extensionForMime(mime);
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      var file = File('${directory.path}/browser-video-$timestamp.$extension');
      var duplicate = 1;
      while (await file.exists()) {
        file = File(
            '${directory.path}/browser-video-$timestamp ($duplicate).$extension');
        duplicate++;
      }
      tab.blobFile = file;
      tab.blobSink = file.openWrite();
      tab.blobBytesReceived = 0;
      return true;
    } catch (error) {
      await _abortBlobCapture(tab, error);
      return false;
    }
  }

  Future<bool> _writeBlobChunk(_BrowserTab tab, String base64Chunk) async {
    try {
      final sink = tab.blobSink;
      if (sink == null) {
        throw const FormatException('No video capture is active.');
      }
      final bytes = base64Decode(base64Chunk);
      tab.blobBytesReceived += bytes.length;
      if (tab.blobBytesReceived > 512 * 1024 * 1024) {
        throw const FormatException(
            'The video exceeded Comet’s 512 MB capture limit.');
      }
      sink.add(bytes);
      return true;
    } catch (error) {
      await _abortBlobCapture(tab, error);
      return false;
    }
  }

  Future<bool> _finishBlobCapture(_BrowserTab tab) async {
    final sink = tab.blobSink;
    final file = tab.blobFile;
    if (sink == null || file == null) {
      await _abortBlobCapture(
        tab,
        const FormatException('The video capture ended unexpectedly.'),
      );
      return false;
    }
    await sink.flush();
    await sink.close();
    tab.blobSink = null;
    final capture = tab.blobCapture;
    if (capture != null && !capture.isCompleted) capture.complete(file);
    return true;
  }

  Future<void> _abortBlobCapture(_BrowserTab tab, Object error) async {
    try {
      await tab.blobSink?.close();
    } catch (_) {}
    tab.blobSink = null;
    final file = tab.blobFile;
    if (file != null && await file.exists()) {
      try {
        await file.delete();
      } catch (_) {}
    }
    final capture = tab.blobCapture;
    if (capture != null && !capture.isCompleted) capture.completeError(error);
  }

  Future<void> _startMseTrack(_BrowserTab tab, String raw) async {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final trackId = (data['trackId'] ?? '').toString();
      final sessionId = (data['id'] ?? '').toString();
      final kind = (data['kind'] ?? 'video').toString();
      final mime = (data['mime'] ?? 'video/mp4').toString();
      if (trackId.isEmpty || sessionId.isEmpty) return;
      if (tab.mseTracks.containsKey(trackId)) return;
      final directory = await StorageService.instance.downloadDirectory();
      final extension = MediaDownloader.extensionForMime(mime);
      final timestamp = DateTime.now().microsecondsSinceEpoch;
      final safeId = trackId.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
      final file = File(
        '${directory.path}${Platform.pathSeparator}.linky-mse-'
        '$timestamp-$safeId.$extension',
      );
      final sink = file.openWrite();
      tab.mseTracks[trackId] = _MseTrack(
        trackId: trackId,
        sessionId: sessionId,
        kind: kind,
        mime: mime,
        file: file,
        sink: sink,
      );
    } catch (_) {}
  }

  Future<bool> _writeMseTrack(
    _BrowserTab tab,
    String trackId,
    String base64Chunk,
  ) async {
    final track = tab.mseTracks[trackId];
    if (track == null || track.closed) return false;
    try {
      final bytes = base64Decode(base64Chunk);
      if (track.bytes + bytes.length > 256 * 1024 * 1024) {
        await _finishMseTrack(tab, trackId);
        return false;
      }
      track.sink.add(bytes);
      track.bytes += bytes.length;
      return true;
    } catch (_) {
      await _finishMseTrack(tab, trackId);
      return false;
    }
  }

  Future<void> _finishMseTrack(_BrowserTab tab, String trackId) async {
    final track = tab.mseTracks[trackId];
    if (track == null || track.closed) return;
    track.closed = true;
    try {
      await track.sink.flush();
      await track.sink.close();
    } catch (_) {}
  }

  Future<void> _finishMseSession(_BrowserTab tab, String sessionId) async {
    final tracks = tab.mseTracks.values
        .where((track) => track.sessionId == sessionId)
        .toList(growable: false);
    for (final track in tracks) {
      await _finishMseTrack(tab, track.trackId);
    }
  }

  void _registerMseUrl(_BrowserTab tab, String raw) {
    try {
      final data = jsonDecode(raw) as Map<String, dynamic>;
      final url = (data['url'] ?? '').toString();
      final id = (data['id'] ?? '').toString();
      if (url.startsWith('blob:') && id.isNotEmpty) {
        tab.mseSessionsByUrl[url] = id;
      }
    } catch (_) {}
  }

  /// True when the captured file is a standalone playable container. MSE
  /// captures can be bare `moof/mdat` fragments with no `moov`; those are not
  /// playable and must not be reported as successful downloads.
  Future<bool> _isPlayableCapture(File file) async {
    final lower = file.path.toLowerCase();
    if (lower.endsWith('.webm') || lower.endsWith('.mkv')) {
      try {
        final head = await _readCaptureBytes(file, 0, 4);
        return head.length == 4 &&
            head[0] == 0x1A &&
            head[1] == 0x45 &&
            head[2] == 0xDF &&
            head[3] == 0xA3;
      } catch (_) {
        return false;
      }
    }
    if (!(lower.endsWith('.mp4') ||
        lower.endsWith('.m4a') ||
        lower.endsWith('.mov'))) {
      return true;
    }
    try {
      final length = await file.length();
      if (length < 4096) return false;
      const window = 2 * 1024 * 1024;
      final headLength = length < window ? length : window;
      final head = await _readCaptureBytes(file, 0, headLength);
      final tailStart = length > window ? length - window : 0;
      final tail = tailStart == 0
          ? head
          : await _readCaptureBytes(file, tailStart, length - tailStart);
      final hasFtyp = _hasMp4Atom(head, 'ftyp');
      final hasMoov = _hasMp4Atom(head, 'moov') || _hasMp4Atom(tail, 'moov');
      return hasFtyp && hasMoov;
    } catch (_) {
      return false;
    }
  }

  Future<List<int>> _readCaptureBytes(
    File file,
    int start,
    int length,
  ) async {
    if (length <= 0) return const [];
    final handle = await file.open();
    try {
      await handle.setPosition(start);
      return await handle.read(length);
    } finally {
      await handle.close();
    }
  }

  bool _hasMp4Atom(List<int> bytes, String type) {
    final code = type.codeUnits;
    for (var i = 4; i + 8 <= bytes.length; i++) {
      if (bytes[i] != code[0] ||
          bytes[i + 1] != code[1] ||
          bytes[i + 2] != code[2] ||
          bytes[i + 3] != code[3]) {
        continue;
      }
      final size = (bytes[i - 4] << 24) |
          (bytes[i - 3] << 16) |
          (bytes[i - 2] << 8) |
          bytes[i - 1];
      if (size >= 8) return true;
    }
    return false;
  }

  Future<File?> _saveMseCapture(_BrowserTab tab, String blobUrl) async {
    final sessionId = tab.mseSessionsByUrl[blobUrl];
    if (sessionId == null) return null;
    await _finishMseSession(tab, sessionId);
    final tracks = tab.mseTracks.values
        .where((track) => track.sessionId == sessionId && track.bytes > 0)
        .toList(growable: false);
    if (tracks.isEmpty) {
      await _cleanupMseSession(tab, sessionId);
      return null;
    }
    _MseTrack? video;
    _MseTrack? audio;
    for (final track in tracks) {
      if (track.kind == 'audio') {
        if (audio == null || track.bytes > audio.bytes) audio = track;
      } else {
        if (video == null || track.bytes > video.bytes) video = track;
      }
    }
    final directory = await _captureDirectory();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final base =
        '${directory.path}${Platform.pathSeparator}browser-video-$stamp';
    if (video != null && audio != null) {
      final muxed = await DeviceResources.instance.muxMedia(
        video.file.path,
        audio.file.path,
        '$base.mp4',
      );
      if (muxed != null && await File(muxed).exists()) {
        final muxedFile = File(muxed);
        if (await _isPlayableCapture(muxedFile)) {
          await _cleanupMseSession(tab, sessionId);
          return muxedFile;
        }
        try {
          await muxedFile.delete();
        } catch (_) {}
      }
    }
    final primary = video ?? audio!;
    final extension = MediaDownloader.extensionForMime(primary.mime);
    final target = File('$base.$extension');
    try {
      await primary.file.copy(target.path);
      if (!await _isPlayableCapture(target)) {
        try {
          await target.delete();
        } catch (_) {}
        await _cleanupMseSession(tab, sessionId);
        return null;
      }
      await _cleanupMseSession(tab, sessionId);
      return target;
    } catch (_) {
      return null;
    }
  }

  Future<void> _cleanupMseSession(_BrowserTab tab, String sessionId) async {
    final tracks = tab.mseTracks.values
        .where((track) => track.sessionId == sessionId)
        .toList(growable: false);
    for (final track in tracks) {
      await _finishMseTrack(tab, track.trackId);
      tab.mseTracks.remove(track.trackId);
      try {
        if (await track.file.exists()) await track.file.delete();
      } catch (_) {}
    }
    tab.mseSessionsByUrl.removeWhere((_, id) => id == sessionId);
  }

  Future<void> _cleanupStaleMseFiles() async {
    try {
      final directory = await StorageService.instance.downloadDirectory();
      final cutoff = DateTime.now().subtract(const Duration(days: 1));
      await for (final entity in directory.list()) {
        if (entity is! File) continue;
        if (!entity.uri.pathSegments.last.startsWith('.linky-mse-')) continue;
        try {
          final stat = await entity.stat();
          if (stat.modified.isBefore(cutoff)) await entity.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<void> _cleanupMseTab(_BrowserTab tab) async {
    final tracks = tab.mseTracks.values.toList(growable: false);
    tab.mseTracks.clear();
    tab.mseSessionsByUrl.clear();
    for (final track in tracks) {
      try {
        await track.sink.close();
      } catch (_) {}
      try {
        if (await track.file.exists()) await track.file.delete();
      } catch (_) {}
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  String _logDetail(String kind, String? foundIn, int? size, int? duration) {
    final parts = <String>[kind];
    if (foundIn != null && foundIn.isNotEmpty) parts.add(foundIn);
    if (size != null && size > 0) parts.add(_formatBytes(size));
    if (duration != null && duration > 0) {
      parts.add(_formatDuration(duration));
    }
    return parts.join(' · ');
  }

  String _formatDuration(int seconds) {
    final duration = Duration(seconds: seconds);
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final remaining =
        duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return duration.inHours > 0
        ? '${duration.inHours}:$minutes:$remaining'
        : '$minutes:$remaining';
  }

  int _compareCandidateOptions(MediaItem a, MediaItem b) {
    if (a.isPlaying != b.isPlaying) return a.isPlaying ? -1 : 1;
    if (a.type == 'video') {
      final height = (b.height ?? 0).compareTo(a.height ?? 0);
      if (height != 0) return height;
    }
    final size = (b.size ?? 0).compareTo(a.size ?? 0);
    if (size != 0) return size;
    return (a.qualityLabel ?? a.title ?? '')
        .compareTo(b.qualityLabel ?? b.title ?? '');
  }

  String _candidateOptionLabel(MediaItem item) {
    final label = item.qualityLabel ??
        (item.height != null ? '${item.height}p' : 'Original');
    final size = item.size;
    if (size == null || size <= 0) return label;
    if (size < 1024 * 1024) return '$label · ${(size / 1024).round()} KB';
    return '$label · ${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _showCandidates({bool videosOnly = false}) {
    const categoryOrder = [
      'video',
      'image',
      'audio',
      'document',
      'subtitle',
      'embed',
      'platform',
      'other'
    ];
    const categoryLabels = {
      'video': 'Videos',
      'image': 'Images',
      'audio': 'Audio',
      'document': 'Documents',
      'subtitle': 'Subtitles',
      'embed': 'Embedded players',
      'platform': 'Supported platform pages',
      'other': 'Other media',
    };
    var filterUnwanted = SettingsService.instance.filterJunkMedia;
    var categoryFilter = videosOnly ? 'video' : 'all';
    final picked = <String, MediaItem>{};
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppPalette.dark.card,
      builder: (sheetContext) => Theme(
        data: AppTheme.dark,
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final grouped = <String, Map<String, List<MediaItem>>>{};
            final playingVideos = _playingVideos;
            final playingRef = playingVideos.isEmpty ? null : playingVideos.first;
            final hasDirectVideo = _candidates.values.any((item) =>
                item.type == 'video' &&
                !item.url.startsWith('blob:') &&
                item.isDownloadable);
            final hasPlayingVideo = playingVideos.isNotEmpty;
            final restrictToPlaying =
                SettingsService.instance.onlyPlayingVideo && playingRef != null;
            final playingGroups = <String>{
              for (final item in playingVideos)
                if (item.groupTitle != null) item.groupTitle!,
            };
            final playingKeys = <String>{
              for (final item in playingVideos)
                _normalizedCandidateKey(item.url),
            };
            for (final item in _candidates.values) {
              if (videosOnly && item.type != 'video') continue;
              if (!SettingsService.instance.isTypeEnabled(item.type)) continue;
              if (!SettingsService.instance.passesSizeThreshold(item.size)) {
                continue;
              }
              // While a clip is playing, only offer that clip's downloadable
              // options instead of every preloaded/next video on the page.
              if (restrictToPlaying && item.type != 'video') continue;
              // Prefer a direct format for the same clip; hide the blob once a
              // playable result represents it (even if resolutions differ).
              if (item.type == 'video' && item.url.startsWith('blob:')) {
                final hasSameClipDirect = _candidates.values.any((other) =>
                    other.type == 'video' &&
                    !other.url.startsWith('blob:') &&
                    other.isDownloadable &&
                    (_sameClipLoose(other, item) ||
                        ((other.foundIn == 'yt-dlp on device' ||
                                other.foundIn == 'facebook embed') &&
                            _sameClipPage(
                                other.sourcePage, item.sourcePage))));
                if (hasSameClipDirect) continue;
                if (hasDirectVideo && !item.isPlaying) continue;
              }
              final matchesPlaying = !restrictToPlaying ||
                  item.isPlaying ||
                  playingKeys.contains(_normalizedCandidateKey(item.url)) ||
                  _sameClipLoose(item, playingRef) ||
                  (item.foundIn == 'yt-dlp on device' ||
                          item.foundIn == 'facebook embed') &&
                      _sameClipPage(item.sourcePage, playingRef.sourcePage) ||
                  (item.groupTitle != null &&
                      playingGroups.contains(item.groupTitle));
              if (!matchesPlaying) continue;
              final lowQualityImage = item.type == 'image' &&
                  _isJunkImage(item.url, item.width, item.height, item.foundIn);
              final hideImageForPlaying = hasPlayingVideo &&
                  item.type == 'image' &&
                  item.foundIn != 'post images';
              if (filterUnwanted && (lowQualityImage || hideImageForPlaying)) {
                continue;
              }
              final baseType = item.type.replaceFirst('platform-', '');
              final category = item.type.startsWith('platform-')
                  ? 'platform'
                  : categoryLabels.containsKey(baseType)
                      ? baseType
                      : 'other';
              final groupKey = item.groupTitle != null
                  ? '${item.sourcePage}|${item.type}|${item.groupTitle}'
                  : '${item.type}|${item.url}';
              grouped
                  .putIfAbsent(category, () => {})
                  .putIfAbsent(groupKey, () => [])
                  .add(item);
            }
            for (final bucket in grouped.values) {
              for (final options in bucket.values) {
                options.sort(_compareCandidateOptions);
              }
              final ordered = bucket.entries.toList()
                ..sort((a, b) {
                  final aPlaying = a.value.any((item) => item.isPlaying);
                  final bPlaying = b.value.any((item) => item.isPlaying);
                  if (aPlaying != bPlaying) return aPlaying ? -1 : 1;
                  return _compareCandidateOptions(a.value.first, b.value.first);
                });
              bucket
                ..clear()
                ..addEntries(ordered);
            }
            final counts = <String, int>{
              for (final category in categoryOrder)
                category: grouped[category]?.values.fold<int>(
                          0,
                          (sum, options) => sum + options.length,
                        ) ??
                    0,
            };
            final presentCategories = categoryOrder
                .where((category) => (counts[category] ?? 0) > 0)
                .toList(growable: false);
            final effectiveFilter =
                categoryFilter == 'all' || (counts[categoryFilter] ?? 0) > 0
                    ? categoryFilter
                    : 'all';
            final totalCount =
                counts.values.fold<int>(0, (sum, value) => sum + value);
            Widget categoryChip(String value, String label, int count) {
              final selected = effectiveFilter == value;
              final palette = sheetContext.palette;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  selected: selected,
                  showCheckmark: false,
                  selectedColor: AppColors.primary,
                  backgroundColor: palette.card,
                  side: BorderSide(
                    color: selected ? AppColors.primary : palette.border,
                  ),
                  labelStyle: AppText.body(
                    12,
                    weight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? Colors.white : palette.foreground,
                  ),
                  label: Text('$label ($count)'),
                  onSelected: (_) =>
                      setSheetState(() => categoryFilter = value),
                ),
              );
            }

            return SafeArea(
              child: SizedBox(
                height: 500,
                child: ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            videosOnly ? 'Video options' : 'Media found',
                            style: AppText.heading(20,
                                color: sheetContext.palette.foreground),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$totalCount item${totalCount == 1 ? '' : 's'} on this page',
                            style: AppText.body(12,
                                color: sheetContext.palette.mutedForeground),
                          ),
                        ],
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: FolderSelector(),
                    ),
                    SwitchListTile(
                      title:
                          const Text('Filter icons, thumbnails, and UI images'),
                      value: filterUnwanted,
                      onChanged: (value) {
                        setSheetState(() => filterUnwanted = value);
                        SettingsService.instance.setFilterJunkMedia(value);
                      },
                    ),
                    if (!videosOnly && presentCategories.length > 1)
                      SizedBox(
                        height: 44,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          children: [
                            categoryChip('all', 'All', totalCount),
                            for (final category in presentCategories)
                              categoryChip(
                                category,
                                categoryLabels[category]!,
                                counts[category] ?? 0,
                              ),
                          ],
                        ),
                      ),
                    ...categoryOrder
                        .where((category) =>
                            grouped.containsKey(category) &&
                            (effectiveFilter == 'all' ||
                                effectiveFilter == category))
                        .expand((category) => [
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 12, 16, 4),
                                child: Text(
                                  '${categoryLabels[category]} (${grouped[category]!.length})',
                                  style: Theme.of(sheetContext)
                                      .textTheme
                                      .titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                              ...grouped[category]!.entries.expand((entry) {
                                final options = entry.value;
                                final pickKey = '$category|${entry.key}';
                                final item = picked[pickKey] ?? options.first;
                                final uri = Uri.parse(item.url);
                                final hls = uri.path
                                        .toLowerCase()
                                        .endsWith('.m3u8') ||
                                    uri.path.toLowerCase().endsWith('.m3u') ||
                                    item.mimeType
                                            ?.toLowerCase()
                                            .contains('mpegurl') ==
                                        true;
                                final dash =
                                    uri.path.toLowerCase().endsWith('.mpd') ||
                                        item.mimeType
                                                ?.toLowerCase()
                                                .contains('dash+xml') ==
                                            true;
                                final dashSegmented = uri.path
                                        .toLowerCase()
                                        .endsWith('.pls') ||
                                    uri.path.toLowerCase().endsWith('.asx') ||
                                    item.mimeType
                                            ?.toLowerCase()
                                            .contains('scpls') ==
                                        true;
                                final unavailable =
                                    (dashSegmented && item.formatId == null) ||
                                        item.type == 'embed' ||
                                        item.type == 'subtitle' ||
                                        item.type.startsWith('platform-') ||
                                        !item.isDownloadable;
                                final canPreview = (item.type == 'video' ||
                                        item.type == 'audio') &&
                                    uri.scheme != 'blob' &&
                                    !dash &&
                                    !dashSegmented &&
                                    !unavailable;
                                final securityHint = _securityHint(uri);
                                final details = <String>[
                                  if (options.length == 1)
                                    _candidateOptionLabel(item),
                                  if (item.isPlaying) 'PLAYING NOW',
                                  if (item.durationSeconds != null)
                                    _formatDuration(item.durationSeconds!),
                                  if (item.uploader?.isNotEmpty == true)
                                    item.uploader!,
                                  if (item.width != null &&
                                      item.height != null &&
                                      item.width! > 0 &&
                                      item.height! > 0)
                                    '${item.width} × ${item.height}',
                                  if (item.alt?.isNotEmpty == true) item.alt!,
                                  if (item.foundIn?.isNotEmpty == true)
                                    'Found in ${item.foundIn}',
                                  if (securityHint != null) securityHint,
                                ];
                                return [
                                  ListTile(
                                    leading: item.type == 'image' ||
                                            item.type == 'video'
                                        ? MediaThumbnail(
                                            type: item.type,
                                            url: item.url,
                                            poster: item.type == 'video'
                                                ? (item.thumbnail ??
                                                    _tab.videoPoster)
                                                : item.thumbnail,
                                            size: 48,
                                            fallback: HugeIcon(icon: item.type == 'image'
                                                ? HugeIcons.strokeRoundedImage01
                                                : HugeIcons.strokeRoundedFilm01),
                                          )
                                        : HugeIcon(icon: item.type == 'audio'
                                            ? HugeIcons.strokeRoundedMusicNote01
                                            : item.type == 'document'
                                                ? HugeIcons.strokeRoundedFile02
                                                : HugeIcons.strokeRoundedFilm01),
                                    title: Text(
                                        item.groupTitle ??
                                            item.title ??
                                            categoryLabels[category]!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis),
                                    isThreeLine: details.isNotEmpty ||
                                        options.length > 1,
                                    subtitle: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(hls
                                            ? 'HLS stream · segments saved by the on-device downloader'
                                            : dash
                                                ? 'DASH stream · segments saved by the on-device downloader'
                                                : dashSegmented
                                                    ? 'Playlist stream · not supported yet'
                                                    : uri.scheme == 'blob'
                                                        ? (_isResolvingClip(item)
                                                            ? 'Resolving direct source…'
                                                            : 'Browser blob · page-side capture available if readable')
                                                        : item.type == 'embed'
                                                            ? 'Embedded player · open it to detect its media'
                                                            : item.type.startsWith(
                                                                        'platform-') ||
                                                                    !item
                                                                        .isDownloadable
                                                                ? 'Platform page detected · direct media URL not exposed'
                                                                : item.type ==
                                                                        'subtitle'
                                                                    ? 'Subtitle track'
                                                                    : uri.host),
                                        if (options.length > 1)
                                          DropdownButtonHideUnderline(
                                            child: DropdownButton<MediaItem>(
                                              value: item,
                                              isDense: true,
                                              isExpanded: true,
                                              items: options
                                                  .map((option) =>
                                                      DropdownMenuItem<
                                                          MediaItem>(
                                                        value: option,
                                                        child: Text(
                                                          _candidateOptionLabel(
                                                              option),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ))
                                                  .toList(growable: false),
                                              onChanged: (option) {
                                                if (option == null) return;
                                                setSheetState(() =>
                                                    picked[pickKey] = option);
                                              },
                                            ),
                                          ),
                                        ...details.map((line) => Text(line,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                color: securityHint != null &&
                                                        line == securityHint
                                                    ? Theme.of(sheetContext)
                                                        .colorScheme
                                                        .error
                                                    : null))),
                                      ],
                                    ),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (canPreview)
                                          IconButton(
                                            tooltip: 'Preview stream',
                                            onPressed: () =>
                                                _previewCandidate(item),
                                            icon: const HugeIcon(icon: 
                                              HugeIcons.strokeRoundedPlayCircle,
                                            ),
                                          ),
                                        IconButton(
                                          tooltip: unavailable
                                              ? 'Not directly downloadable'
                                              : 'Download ${item.type}',
                                          onPressed: unavailable || _downloading
                                              ? null
                                              : () => _downloadCandidate(item),
                                          icon: _downloading
                                              ? const SizedBox(
                                                  width: 20,
                                                  height: 20,
                                                  child:
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2))
                                              : const HugeIcon(icon: HugeIcons.strokeRoundedDownload01),
                                        ),
                                      ],
                                    ),
                                  ),
                                ];
                              }),
                            ]),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String _tabLabel(_BrowserTab tab) {
    if (tab.title.isNotEmpty && tab.title != 'New tab') return tab.title;
    if (tab.url.isEmpty) return 'New tab';
    final host = Uri.tryParse(tab.url)?.host ?? '';
    return host.isNotEmpty ? host : tab.url;
  }

  void _showTabsSheet() {
    final palette = AppPalette.dark;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: AppPalette.dark.card,
      builder: (sheetContext) => Theme(
        data: AppTheme.dark,
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) => SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 4, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                            child: Text('Tabs', style: AppText.heading(18))),
                        TextButton.icon(
                          onPressed: () => setSheetState(() => _addTab()),
                          icon: const HugeIcon(icon: HugeIcons.strokeRoundedAdd01, size: 18),
                          label: const Text('New tab'),
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < _tabs.length; i++)
                    ListTile(
                      selected: i == _activeIndex,
                      selectedTileColor: palette.accent,
                      leading: HugeIcon(icon: 
                        HugeIcons.strokeRoundedGlobe,
                        color: i == _activeIndex
                            ? AppColors.primary
                            : palette.mutedForeground,
                      ),
                      title: Text(
                        _tabLabel(_tabs[i]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(
                          14,
                          weight: i == _activeIndex
                              ? FontWeight.w700
                              : FontWeight.w500,
                        ),
                      ),
                      trailing: IconButton(
                        tooltip: 'Close tab',
                        onPressed: () => setSheetState(() {
                          _closeTab(i);
                        }),
                        icon: const HugeIcon(icon: HugeIcons.strokeRoundedCancel01, size: 18),
                      ),
                      onTap: () {
                        setSheetState(() => _selectTab(i));
                        Navigator.of(sheetContext).pop();
                      },
                    ),
                  Divider(height: 20, color: palette.border),
                  ListTile(
                    leading: HugeIcon(icon: 
                      _tab.desktopMode
                          ? HugeIcons.strokeRoundedSmartPhone01
                          : HugeIcons.strokeRoundedComputer,
                    ),
                    title: Text(
                      _tab.desktopMode
                          ? 'Switch to mobile site'
                          : 'Switch to desktop site',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _toggleDesktopMode();
                    },
                  ),
                  ListTile(
                    leading: HugeIcon(icon: 
                      BookmarksService.instance
                              .isBookmarked(_addressController.text.trim())
                          ? HugeIcons.strokeRoundedBookmark02
                          : HugeIcons.strokeRoundedBookmark01,
                    ),
                    title: Text(
                      BookmarksService.instance
                              .isBookmarked(_addressController.text.trim())
                          ? 'Remove bookmark'
                          : 'Bookmark this page',
                    ),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _toggleBookmark();
                    },
                  ),
                  ListTile(
                    leading: const HugeIcon(icon: HugeIcons.strokeRoundedSettings01),
                    title: const Text('Browser settings'),
                    onTap: () {
                      Navigator.of(sheetContext).pop();
                      _showBrowserMenu();
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _candidateRefreshTimer?.cancel();
    for (final timer in _toastTimers.values) {
      timer.cancel();
    }
    _toastTimers.clear();
    _removeToastsOverlay();
    _toasts.dispose();
    BookmarksService.instance.removeListener(_onBookmarksChanged);
    for (final tab in _tabs) {
      tab.monitorTimer?.cancel();
      unawaited(_abortBlobCapture(tab, 'Browser closed.'));
      unawaited(_cleanupMseTab(tab));
    }
    _addressFocus.dispose();
    _addressController.dispose();
    _persistSession();
    unawaited(BrowserSessionService.instance.flush());
    super.dispose();
  }

  InAppWebViewSettings _webSettings(_BrowserTab tab) =>
      tab.webSettings ??= InAppWebViewSettings(
        javaScriptEnabled: true,
        // Reel/short-video feeds (Facebook, X, Instagram, TikTok) get
        // gesture-free playback so the next clip starts while scrolling;
        // every other site keeps the default policy.
        mediaPlaybackRequiresUserGesture: !tab.mediaAutoPlay,
        allowsInlineMediaPlayback: true,
        supportMultipleWindows: true,
        useOnLoadResource: false,
        useShouldInterceptRequest: true,
        useOnDownloadStart: true,
        userAgent: tab.desktopMode ? _desktopUserAgent : _mobileUserAgent,
        useWideViewPort: tab.desktopMode,
        loadWithOverviewMode: tab.desktopMode,
        supportZoom: true,
        isTextInteractionEnabled: true,
      );

  UnmodifiableListView<UserScript> _initialUserScripts(_BrowserTab tab) =>
      tab.userScripts ??= UnmodifiableListView([
        UserScript(
          source: _webrtcBlockScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          source: _monitorHooksScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        if (SettingsService.instance.blockPopups)
          UserScript(
            source: _popupGuardScript,
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            forMainFrameOnly: false,
          ),
        UserScript(
          source:
              'window.__linkyAdBlockEnabled = ${SettingsService.instance.adBlockEnabled};',
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        UserScript(
          source: _scriptAdBlockScript,
          injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
          forMainFrameOnly: false,
        ),
        if (SettingsService.instance.adBlockEnabled)
          UserScript(
            source: AdBlockService.instance.baseCosmeticScript(),
            injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
            forMainFrameOnly: false,
          ),
      ]);

  Future<void> _toggleDesktopMode() async {
    final tab = _tab;
    final value = !tab.desktopMode;
    tab.desktopMode = value;
    tab.webSettings = null;
    await SettingsService.instance.setDesktopMode(value);
    try {
      await tab.controller?.setSettings(settings: _webSettings(tab));
    } catch (_) {}
    if (!mounted) return;
    setState(() {});
    try {
      await tab.controller?.reload();
    } catch (_) {}
  }

  void _syncMediaPlaybackPolicy(_BrowserTab tab, String url) {
    final autoPlay = _allowsGestureFreePlayback(url);
    if (tab.mediaAutoPlay == autoPlay) return;
    tab.mediaAutoPlay = autoPlay;
    tab.webSettings = null;
    final controller = tab.controller;
    if (controller == null) return;
    unawaited(
      controller.setSettings(settings: _webSettings(tab)).catchError((_) {}),
    );
  }

  Future<(bool, bool)> _confirmRedirect(
    String currentUrl,
    String targetUrl,
  ) async {
    var dontAsk = false;
    final currentHost = Uri.tryParse(currentUrl)?.host ?? currentUrl;
    final targetHost = Uri.tryParse(targetUrl)?.host ?? targetUrl;
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Leave $currentHost?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('This navigation goes to $targetHost.'),
              CheckboxListTile(
                value: dontAsk,
                onChanged: (value) =>
                    setDialogState(() => dontAsk = value ?? false),
                title: const Text("Don't ask again"),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Stay'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      ),
    );
    return (result == true, dontAsk);
  }

  Future<NavigationActionPolicy> _decideNavigation(
    _BrowserTab tab,
    NavigationAction action,
  ) async {
    final uri = action.request.url;
    if (uri == null) return NavigationActionPolicy.ALLOW;
    final target = uri.toString();
    final scheme = uri.scheme.toLowerCase();
    if (!{'http', 'https'}.contains(scheme)) {
      // App links (mailto:, tel:, intent:, etc.) are allowed only when the
      // user actually initiated them; automatic app-store redirects stay
      // blocked.
      return action.hasGesture == true
          ? NavigationActionPolicy.ALLOW
          : NavigationActionPolicy.CANCEL;
    }
    if (ChallengeHosts.isChallenge(uri)) {
      return NavigationActionPolicy.ALLOW;
    }
    if (tab.allowNextNavigation) {
      tab.allowNextNavigation = false;
      return NavigationActionPolicy.ALLOW;
    }
    if (action.isForMainFrame != true) return NavigationActionPolicy.ALLOW;

    // Only follow the destination of the link the user actually clicked.
    // A navigation to any other site while a link click is pending is a
    // redirect/pop-under attempt and is blocked.
    final clicked = _recentClickedUrl(tab);
    if (clicked != null) {
      final matches = target == clicked || _sameSite(clicked, target);
      _clearClickedLink(tab);
      if (matches) return NavigationActionPolicy.ALLOW;
      DetectionLogService.instance.log(
        'browser',
        'blocked',
        target,
        detail: 'Blocked a redirect that does not match the clicked link.',
      );
      return NavigationActionPolicy.CANCEL;
    }

    // Server-side redirect chains are part of a legitimate navigation.
    if (action.isRedirect == true) return NavigationActionPolicy.ALLOW;
    if (!SettingsService.instance.redirectPromptEnabled) {
      return NavigationActionPolicy.ALLOW;
    }
    final current = tab.url;
    if (current.isEmpty || _sameSite(current, target)) {
      return NavigationActionPolicy.ALLOW;
    }
    if (tab.redirectApproved.contains(target)) {
      return NavigationActionPolicy.ALLOW;
    }
    final decision = await _confirmRedirect(current, target);
    if (decision.$2) {
      await SettingsService.instance.setRedirectPromptEnabled(false);
    }
    if (decision.$1) {
      tab.redirectApproved.add(target);
      return NavigationActionPolicy.ALLOW;
    }
    return NavigationActionPolicy.CANCEL;
  }

  Widget _buildWebView(_BrowserTab tab) => InAppWebView(
        key: ValueKey('linky-browser-webview-${tab.id}'),
        initialUrlRequest: URLRequest(
          url: WebUri(tab.initialUrl.isEmpty ? 'about:blank' : tab.initialUrl),
        ),
        initialSettings: _webSettings(tab),
        initialUserScripts: _initialUserScripts(tab),
        onCreateWindow: (controller, action) async {
          final url = action.request.url?.toString();
          if (url == null || !url.startsWith('http')) return false;
          if (!SettingsService.instance.blockPopups) {
            _clearClickedLink(tab);
            _addTab(url, tab.id);
            return false;
          }
          // Open a new tab only when it is the link the user clicked.
          final clicked = _recentClickedUrl(tab);
          _clearClickedLink(tab);
          if (clicked == null || (url != clicked && !_sameSite(clicked, url))) {
            DetectionLogService.instance.log(
              'browser',
              'blocked',
              url,
              detail: 'Blocked a popup that is not the clicked link.',
            );
            return false;
          }
          _addTab(url, tab.id);
          return false;
        },
        onWebViewCreated: (controller) {
          tab.controller = controller;
          controller.addJavaScriptHandler(
            handlerName: 'linkyFoundMedia',
            callback: (args) {
              if (args.isNotEmpty) _onScriptMedia(tab, args.first.toString());
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyClickedLink',
            callback: (args) {
              if (args.isNotEmpty) _onClickedLink(tab, args.first.toString());
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyShouldBlock',
            callback: (args) {
              if (args.isEmpty) return false;
              final uri = Uri.tryParse(args.first.toString());
              if (uri == null) return false;
              final document =
                  args.length > 2 ? Uri.tryParse(args[2].toString()) : null;
              return AdBlockService.instance.shouldBlock(
                uri,
                documentUri: document != null && document.host.isNotEmpty
                    ? document
                    : _webUri(tab.url),
              );
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyOpenTab',
            callback: (args) {
              if (args.isEmpty) return;
              final url = args.first.toString();
              final uri = Uri.tryParse(url);
              if (uri == null ||
                  !{'http', 'https'}.contains(uri.scheme.toLowerCase())) {
                return;
              }
              final clicked = _recentClickedUrl(tab);
              if (clicked == null ||
                  (url != clicked && !_sameSite(clicked, url))) {
                return;
              }
              _clearClickedLink(tab);
              _addTab(url, tab.id);
            },
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyBlobStart',
            callback: (args) => _startBlobCapture(tab, args.first as String),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyBlobChunk',
            callback: (args) => _writeBlobChunk(tab, args.first as String),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyBlobEnd',
            callback: (_) => _finishBlobCapture(tab),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyBlobError',
            callback: (args) => _abortBlobCapture(
              tab,
              args.isEmpty ? 'Video capture failed.' : args.first.toString(),
            ),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyMseStart',
            callback: (args) => args.isEmpty
                ? null
                : _startMseTrack(tab, args.first.toString()),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyMseChunk',
            callback: (args) => args.length < 2
                ? false
                : _writeMseTrack(
                    tab,
                    args[0].toString(),
                    args[1].toString(),
                  ),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyMseEnd',
            callback: (args) => args.isEmpty
                ? null
                : _finishMseTrack(tab, args.first.toString()),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyMseEndAll',
            callback: (args) => args.isEmpty
                ? null
                : _finishMseSession(tab, args.first.toString()),
          );
          controller.addJavaScriptHandler(
            handlerName: 'linkyMseUrl',
            callback: (args) => args.isEmpty
                ? null
                : _registerMseUrl(tab, args.first.toString()),
          );
        },
        onLoadStart: (controller, url) {
          if (!mounted) return;
          tab.monitorTimer?.cancel();
          tab.monitorTimer = null;
          unawaited(_cleanupMseTab(tab));
          tab.ytDlpInspectedUrl = null;
          tab.ytDlpRetried.clear();
          tab.generation++;
          tab.candidates.clear();
          tab.candidateKeys.clear();
          tab.expandedStreamUrls.clear();
          _clearClickedLink(tab);
          tab.blobVideoPlaying = false;
          tab.loading = true;
          tab.progress = 0;
          if (url != null) {
            final loaded = url.toString();
            if (loaded == 'about:blank') {
              tab.showHome = true;
              tab.url = '';
            } else {
              tab.showHome = false;
              tab.url = loaded;
            }
          }
          _syncMediaPlaybackPolicy(tab, tab.url);
          if (tab == _tab) {
            _addressController.text = tab.showHome ? '' : tab.url;
            setState(() {});
          }
        },
        onProgressChanged: (controller, progress) {
          if (!mounted) return;
          final previous = tab.progress;
          tab.progress = progress / 100;
          tab.loading = progress < 100;
          final meaningful = previous == 0 ||
              progress >= 100 ||
              (tab.progress - previous).abs() >= 0.05;
          if (tab == _tab && meaningful) setState(() {});
        },
        onLoadStop: (controller, url) {
          if (!mounted) return;
          tab.loading = false;
          tab.progress = 1;
          if (url != null) {
            final loaded = url.toString();
            if (loaded == 'about:blank') {
              tab.showHome = true;
              tab.url = '';
            } else {
              tab.showHome = false;
              tab.url = loaded;
            }
          }
          _persistSession();
          if (tab == _tab) {
            _addressController.text = tab.showHome ? '' : tab.url;
            setState(() {});
          }
          if (tab.showHome) {
            _updateNavigationState(tab);
            return;
          }
          _recordVisit(url, controller);
          controller.getTitle().then((title) {
            if (!mounted || title == null || title.isEmpty) return;
            if (tab.title != title) {
              tab.title = title;
              _persistSession();
              setState(() {});
              _retitleStreamCandidates(tab);
            }
          });
          _startMonitoring(tab);
          _injectAdBlockStyles(controller, url?.toString() ?? tab.url);
          _extractPageWithYtDlp(tab, url?.toString() ?? tab.url);
          _updateNavigationState(tab);
        },
        onUpdateVisitedHistory: (controller, url, isReload) {
          if (url == null) return;
          final next = url.toString();
          final previous = tab.url;
          if (next == 'about:blank') {
            tab.showHome = true;
            tab.url = '';
          } else {
            tab.showHome = false;
            tab.url = next;
          }
          _syncMediaPlaybackPolicy(tab, tab.showHome ? '' : next);
          if (tab == _tab) {
            _addressController.text = tab.showHome ? '' : next;
          }
          _persistSession();
          if (next != previous && !tab.showHome) {
            tab.ytDlpInspectedUrl = null;
            tab.ytDlpRetried.clear();
            _resetCandidates(tab);
            _recordVisit(url, controller);
          }
          if (!tab.showHome) _extractPageWithYtDlp(tab, next);
          _updateNavigationState(tab);
          if (tab == _tab) setState(() {});
        },
        onLoadResource: (controller, resource) {
          _considerUrl(
            tab,
            resource.url?.toString(),
            initiator: resource.initiatorType,
          );
        },
        shouldInterceptRequest: (controller, request) async {
          final uri = request.url;
          final isMainFrame = request.isForMainFrame == true;
          if (!isMainFrame &&
              AdBlockService.instance.shouldBlock(
                uri,
                documentUri: _webUri(tab.url),
              )) {
            return WebResourceResponse(
              contentType: 'text/plain',
              data: Uint8List(0),
            );
          }
          // Inspecting every subresource (scripts, styles, fonts, API calls)
          // is the single most expensive thing this screen can do. Only look
          // at the main document and requests that can actually be media.
          final isStream = _looksLikeStream(uri);
          final extension = _mediaExtension(uri);
          final isImage =
              extension.isNotEmpty && _imageExtensions.contains(extension);
          // Images are added from the DOM scan with their real dimensions;
          // accepting raw image requests here only reintroduces tiny icons.
          if (isMainFrame || isStream || (extension.isNotEmpty && !isImage)) {
            _considerUrl(
              tab,
              uri.toString(),
              initiator: 'resource',
              requestHeaders: request.headers ?? const {},
            );
          }
          if (isStream) {
            unawaited(_probeMediaRequest(
              tab,
              uri.toString(),
              request.headers ?? const {},
            ));
          }
          return null;
        },
        shouldOverrideUrlLoading: (controller, action) =>
            _decideNavigation(tab, action),
        onDownloadStartRequest: (controller, request) {
          unawaited(_handleDownloadStart(tab, request));
        },
        onReceivedError: (controller, request, error) {
          if (request.isForMainFrame == true && mounted) {
            tab.error = 'Could not load this webpage.';
            if (tab == _tab) setState(() {});
          }
        },
      );

  void _showBrowserMenu() {
    final settings = SettingsService.instance;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: AppPalette.dark.card,
      builder: (sheetContext) => Theme(
        data: AppTheme.dark,
        child: StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            void open(Widget screen) {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => screen),
              );
            }

            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                      child: Text(
                        'Browser settings',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w700),
                      ),
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedHistory),
                      title: const Text('History'),
                      onTap: () => open(const HistoryScreen()),
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedBookmark01),
                      title: const Text('Bookmarks'),
                      onTap: () => open(const BookmarksScreen()),
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedDownload02),
                      title: const Text('Downloads'),
                      onTap: () => open(const DownloadsScreen()),
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedSlidersHorizontal),
                      title: const Text('All settings'),
                      subtitle:
                          const Text('Detection, storage, proxy, DNS and more'),
                      onTap: () => open(const SettingsScreen()),
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedClean),
                      title: const Text('Clear browsing data'),
                      subtitle:
                          const Text('Cookies, cache, site data and history'),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        _showClearBrowsingData();
                      },
                    ),
                    ListTile(
                      leading: const HugeIcon(icon: HugeIcons.strokeRoundedSearch01),
                      title:
                          Text('Search engine: ${settings.searchEngineName}'),
                      subtitle:
                          const Text('Change the start page and search engine'),
                      onTap: () => open(const SettingsScreen()),
                    ),
                    const Divider(),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedShield01),
                      value: settings.adBlockEnabled,
                      title: const Text('Ad blocker'),
                      subtitle: const Text(
                          'uBlock Origin and EasyList filters for ads, trackers and junk elements.'),
                      onChanged: (value) async {
                        await settings.setAdBlockEnabled(value);
                        _syncAdBlockState(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedBlocked),
                      value: settings.blockPopups,
                      title: const Text('Block pop-ups and redirect ads'),
                      subtitle:
                          const Text('Applies to newly opened pages and tabs.'),
                      onChanged: (value) async {
                        await settings.setBlockPopups(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedArrowUpRight01),
                      value: settings.redirectPromptEnabled,
                      title: const Text('Ask before cross-site redirects'),
                      onChanged: (value) async {
                        await settings.setRedirectPromptEnabled(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedPlayCircle),
                      value: settings.onlyPlayingVideo,
                      title: const Text('Only show the playing video'),
                      onChanged: (value) async {
                        await settings.setOnlyPlayingVideo(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedFilter),
                      value: settings.filterJunkMedia,
                      title: const Text('Filter junk media'),
                      onChanged: (value) async {
                        await settings.setFilterJunkMedia(value);
                        setSheetState(() {});
                      },
                    ),
                    SwitchListTile(
                      secondary: const HugeIcon(icon: HugeIcons.strokeRoundedComputer),
                      value: _tab.desktopMode,
                      title: const Text('Desktop site'),
                      subtitle:
                          const Text('Use a desktop user agent and viewport.'),
                      onChanged: (_) async {
                        await _toggleDesktopMode();
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Future<void> _showClearBrowsingData() async {
    var cookies = true;
    var cache = true;
    var siteData = true;
    var history = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Clear browsing data'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CheckboxListTile(
                value: cookies,
                onChanged: (value) =>
                    setDialogState(() => cookies = value ?? false),
                title: const Text('Cookies'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                value: cache,
                onChanged: (value) =>
                    setDialogState(() => cache = value ?? false),
                title: const Text('Cache'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                value: siteData,
                onChanged: (value) =>
                    setDialogState(() => siteData = value ?? false),
                title: const Text('Site data (local storage)'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
              CheckboxListTile(
                value: history,
                onChanged: (value) =>
                    setDialogState(() => history = value ?? false),
                title: const Text('History'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Clear'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true) return;
    try {
      if (cookies) await CookieManager.instance().deleteAllCookies();
      if (cache) {
        try {
          await InAppWebViewController.clearAllCache();
        } catch (_) {}
      }
      if (siteData) await WebStorageManager.instance().deleteAllData();
      if (history) await HistoryService.instance.clear();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Browsing data cleared.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not clear all browsing data: $error')),
      );
    }
  }

  Future<void> _handleBack() async {
    final tab = _tab;
    if (tab.canGoBack) {
      try {
        await _webController?.goBack();
      } catch (_) {}
      await _updateNavigationState(tab);
      return;
    }
    // A link opened in a new tab must return to the page that opened it
    // instead of dropping the whole browser.
    final openerId = tab.openerId;
    if (openerId != null) {
      final openerIndex = _tabs.indexWhere((t) => t.id == openerId);
      if (openerIndex >= 0) {
        _closeTab(_activeIndex);
        final target = _tabs.indexWhere((t) => t.id == openerId);
        if (target >= 0 && target != _activeIndex) _selectTab(target);
        return;
      }
    }
    if (_tabs.length > 1) {
      _closeTab(_activeIndex);
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  void _closeBrowser() {
    _addressFocus.unfocus();
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Widget _browserHeader(BuildContext context) {
    final tab = _tab;
    final uri = tab.showHome ? null : _webUri(tab.url);
    final security = uri == null ? null : _securityHint(uri);
    final secure = uri != null && uri.scheme.toLowerCase() == 'https';
    final List<List<dynamic>> leadingIcon;
    final Color leadingColor;
    if (uri == null) {
      leadingIcon = HugeIcons.strokeRoundedGlobe;
      leadingColor = AppColors.forestMuted;
    } else if (security != null) {
      leadingIcon = HugeIcons.strokeRoundedAlert02;
      leadingColor = AppColors.primary;
    } else if (secure) {
      leadingIcon = HugeIcons.strokeRoundedLocked;
      leadingColor = AppColors.forestAccent;
    } else {
      leadingIcon = HugeIcons.strokeRoundedGlobe;
      leadingColor = AppColors.forestMuted;
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.only(left: 14, right: 10),
                  decoration: BoxDecoration(
                    color: AppColors.forestSurface,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.forestBorder),
                  ),
                  child: Row(
                    children: [
                      Tooltip(
                        message: security ??
                            (uri == null
                                ? 'Start page'
                                : secure
                                    ? 'Secure connection'
                                    : 'Not secure'),
                        child: HugeIcon(icon: leadingIcon, size: 15, color: leadingColor),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _addressController,
                          focusNode: _addressFocus,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          onChanged: (_) => _updateSuggestions(),
                          onSubmitted: (_) => _navigate(),
                          style: AppText.body(13, color: AppColors.forestText),
                          cursorColor: AppColors.forestAccent,
                          decoration: InputDecoration(
                            isDense: true,
                            filled: false,
                            contentPadding: EdgeInsets.zero,
                            hintText: 'Search or enter address',
                            hintStyle:
                                AppText.body(13, color: AppColors.forestMuted),
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: tab.loading ? 'Stop loading' : 'Reload page',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          if (tab.loading) {
                            _webController?.stopLoading();
                          } else {
                            _webController?.reload();
                          }
                        },
                        icon: HugeIcon(icon: 
                          tab.loading
                              ? HugeIcons.strokeRoundedCancel01
                              : HugeIcons.strokeRoundedRefresh,
                          size: 17,
                          color: AppColors.forestMuted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Close browser',
                visualDensity: VisualDensity.compact,
                onPressed: _closeBrowser,
                icon: const HugeIcon(icon: 
                  HugeIcons.strokeRoundedCancel01,
                  size: 20,
                  color: AppColors.forestMuted,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child: tab.loading
              ? LinearProgressIndicator(
                  value: tab.progress == 0 ? null : tab.progress,
                  minHeight: 2,
                  color: AppColors.primary,
                  backgroundColor: AppColors.forestBorder,
                )
              : null,
        ),
      ],
    );
  }

  Widget _browserToolbar(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
          12, 8, 12, MediaQuery.viewPaddingOf(context).bottom + 8),
      child: Container(
        height: 56,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: AppColors.forestSurface,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.forestBorder),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 30,
              offset: const Offset(0, 12),
            ),
          ],
        ),
        child: Row(
          children: [
            _toolButton(
              icon: Icons.arrow_back_rounded,
              label: 'Back',
              tooltip: 'Back',
              onTap: _handleBack,
            ),
            _toolButton(
              icon: Icons.arrow_forward_rounded,
              label: 'Forward',
              tooltip: 'Forward',
              onTap: _tab.canGoForward
                  ? () async {
                      await _webController?.goForward();
                      await _updateNavigationState(_tab);
                    }
                  : null,
            ),
            _toolButton(
              icon: _tab.showHome ? Icons.home_rounded : Icons.home_outlined,
              label: 'Home',
              tooltip: 'Start page',
              highlighted: _tab.showHome,
              onTap: _goHome,
            ),
            _toolButton(
              icon: _tab.desktopMode
                  ? Icons.smartphone_rounded
                  : Icons.desktop_windows_outlined,
              label: _tab.desktopMode ? 'Mobile' : 'Desktop',
              tooltip: _tab.desktopMode
                  ? 'Switch to mobile site'
                  : 'Switch to desktop site',
              highlighted: _tab.desktopMode,
              onTap: _toggleDesktopMode,
            ),
            _toolButton(
              icon: Icons.download_outlined,
              label: 'Media',
              tooltip: 'Media found on this page',
              highlighted: _candidates.isNotEmpty,
              badge: _candidates.isEmpty ? null : '${_candidates.length}',
              onTap: _candidates.isEmpty ? null : _showCandidates,
            ),
            _vpnToolButton(),
            _toolButton(
              icon: Icons.tab_unselected,
              label: 'Tabs',
              tooltip: 'Tabs',
              badge: '${_tabs.length}',
              onTap: _showTabsSheet,
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _goHome() async {
    final tab = _tab;
    _addressFocus.unfocus();
    if (tab.showHome) return;
    tab.monitorTimer?.cancel();
    tab.monitorTimer = null;
    tab.showHome = true;
    tab.url = '';
    _addressController.text = '';
    _resetCandidates(tab);
    if (mounted) setState(() {});
    _persistSession();
    try {
      await _webController?.loadUrl(
        urlRequest: URLRequest(url: WebUri('about:blank')),
      );
    } catch (_) {}
  }

  Widget _toolButton({
    required IconData icon,
    required String label,
    required String tooltip,
    required VoidCallback? onTap,
    bool highlighted = false,
    String? badge,
    bool loading = false,
    Color? colorOverride,
  }) {
    final enabled = onTap != null;
    final accent = highlighted && enabled;
    final iconColor = colorOverride ??
        (!enabled
            ? AppColors.forestMuted.withValues(alpha: 0.6)
            : accent
                ? AppColors.forestAccent
                : AppColors.forestText);
    final labelColor = accent ? AppColors.forestAccent : AppColors.forestMuted;
    return Expanded(
      child: Center(
        child: Semantics(
          button: true,
          label: tooltip,
          child: Tooltip(
            message: tooltip,
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: onTap,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 2, horizontal: 1),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 2),
                            decoration: BoxDecoration(
                              color: accent
                                  ? AppAccent.current.accentDark
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: loading
                                ? SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: iconColor,
                                    ),
                                  )
                                : Icon(icon, size: 18, color: iconColor),
                          ),
                          if (badge != null)
                            Positioned(
                              top: -4,
                              right: -2,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 4, vertical: 1),
                                constraints: const BoxConstraints(minWidth: 15),
                                decoration: BoxDecoration(
                                  color: AppColors.primary,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  badge,
                                  style: AppText.body(10,
                                      weight: FontWeight.w800,
                                      color: Colors.white),
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.body(
                          9,
                          weight: accent ? FontWeight.w700 : FontWeight.w500,
                          color: labelColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// VPN on/off only. Server choice and details live in main Settings.
  Widget _vpnToolButton() {
    return ListenableBuilder(
      listenable: VpnService.instance,
      builder: (context, _) {
        final vpn = VpnService.instance;
        final on = vpn.isOn;
        final busy = vpn.isBusy;
        final failed = vpn.state == VpnState.error;
        return _toolButton(
          icon: on ? Icons.shield : Icons.shield_outlined,
          label: 'VPN',
          tooltip: failed
              ? (vpn.error ?? 'VPN error')
              : busy
                  ? 'VPN busy'
                  : on
                      ? 'Turn VPN off'
                      : 'Turn VPN on',
          highlighted: on && !failed,
          loading: busy,
          colorOverride: failed ? const Color(0xFFFF8A8E) : null,
          onTap: () {
            HapticFeedback.selectionClick();
            vpn.toggle();
          },
        );
      },
    );
  }

  Widget _suggestionsPanel(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.forestSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.forestBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 260),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.zero,
          children: [
            for (final suggestion in _suggestions)
              ListTile(
                dense: true,
                iconColor: AppColors.forestAccent,
                textColor: AppColors.forestText,
                leading: HugeIcon(icon: 
                  suggestion.source == 'History'
                      ? HugeIcons.strokeRoundedHistory
                      : suggestion.source == 'Bookmark'
                          ? HugeIcons.strokeRoundedBookmark02
                          : HugeIcons.strokeRoundedGlobe,
                  color: AppColors.forestAccent,
                ),
                title: Text(
                  suggestion.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(13,
                      weight: FontWeight.w600, color: AppColors.forestText),
                ),
                subtitle: Text(
                  '${suggestion.source} · ${suggestion.url}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.body(11, color: AppColors.forestMuted),
                ),
                onTap: () {
                  _addressController.text = suggestion.url;
                  _navigate();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final playingVideos = _playingVideos;
    return PopScope(
      // Always intercept so system back follows the same history rules as the
      // toolbar: page history, then the opener tab, then exit.
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        backgroundColor: AppColors.forest,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              _browserHeader(context),
              const SizedBox(height: 6),
              if (_error != null)
                MaterialBanner(
                  key: const ValueKey('linky-browser-error-banner'),
                  content: Text(_error!),
                  actions: [
                    TextButton(
                        onPressed: () => setState(() => _error = null),
                        child: const Text('Dismiss'))
                  ],
                ),
              Expanded(
                key: const ValueKey('linky-browser-webview-slot'),
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: Offstage(
                        offstage: _tab.showHome,
                        child: _webViewReady
                            ? IndexedStack(
                                index: _activeIndex,
                                children: [
                                  for (final tab in _tabs) _buildWebView(tab),
                                ],
                              )
                            : const ColoredBox(color: AppColors.forest),
                      ),
                    ),
                    if (_tab.showHome)
                      Positioned.fill(
                        child: BrowserHomePage(
                          onNavigate: _navigateFromHome,
                          onOpenUrl: _openUrlFromHome,
                          onOpenInNewTab: _openUrlInNewTab,
                        ),
                      ),
                    if (_addressFocus.hasFocus && _suggestions.isNotEmpty)
                      Positioned(
                        top: 0,
                        left: 16,
                        right: 16,
                        child: _suggestionsPanel(context),
                      ),
                    if (playingVideos.isNotEmpty)
                      Positioned(
                        key: const ValueKey('linky-browser-playing-strip'),
                        left: 0,
                        right: 0,
                        bottom: 8,
                        child: _playingVideoStrip(playingVideos),
                      ),
                  ],
                ),
              ),
              _browserToolbar(context),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrowserTab {
  _BrowserTab({
    required this.id,
    required String url,
    this.desktopMode = false,
    this.openerId,
  })  : initialUrl = url.trim(),
        url = url.trim(),
        showHome = url.trim().isEmpty;

  final String id;
  final String? openerId;
  final String initialUrl;
  String url;
  bool showHome;
  String title = 'New tab';
  bool desktopMode;
  bool allowNextNavigation = false;
  final Set<String> redirectApproved = {};
  InAppWebViewController? controller;
  InAppWebViewSettings? webSettings;
  UnmodifiableListView<UserScript>? userScripts;
  bool mediaAutoPlay = false;
  bool scanning = false;
  String? videoPoster;
  final Map<String, MediaItem> candidates = {};
  final Map<String, String> candidateKeys = {};
  Timer? monitorTimer;
  Duration monitorDelay = const Duration(milliseconds: 1200);
  int lastScanAdded = 0;
  double progress = 0;
  bool loading = false;
  bool canGoBack = false;
  bool canGoForward = false;
  String? error;
  String? ytDlpInspectedUrl;
  final Set<String> ytDlpRetried = {};
  String? lastClickedUrl;
  DateTime? lastClickedAt;
  bool blobVideoPlaying = false;
  DateTime? resolvingUntil;
  final Set<String> preferredDirectBlobs = {};
  final Set<String> extractedClips = {};
  int generation = 0;
  Completer<File>? blobCapture;
  IOSink? blobSink;
  File? blobFile;
  int blobBytesReceived = 0;
  final Set<String> probingUrls = {};
  final Set<String> expandedStreamUrls = {};
  final Map<String, _MseTrack> mseTracks = {};
  final Map<String, String> mseSessionsByUrl = {};
}

class _MseTrack {
  _MseTrack({
    required this.trackId,
    required this.sessionId,
    required this.kind,
    required this.mime,
    required this.file,
    required this.sink,
  });

  final String trackId;
  final String sessionId;
  final String kind;
  final String mime;
  final File file;
  final IOSink sink;
  int bytes = 0;
  bool closed = false;
}

class _ToastItem {
  const _ToastItem({
    required this.id,
    required this.message,
    required this.error,
  });

  final int id;
  final String message;
  final bool error;
}

class _TopToasts extends StatelessWidget {
  const _TopToasts({required this.toasts});

  final ValueListenable<List<_ToastItem>> toasts;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<_ToastItem>>(
      valueListenable: toasts,
      builder: (context, items, _) {
        if (items.isEmpty) return const SizedBox.shrink();
        return Positioned.fill(
          child: IgnorePointer(
            child: SafeArea(
              bottom: false,
              child: Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 180),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final item in items)
                          Padding(
                            key: ValueKey(item.id),
                            padding: const EdgeInsets.only(bottom: 8),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0, end: 1),
                              duration: const Duration(milliseconds: 200),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, child) => Opacity(
                                opacity: value,
                                child: Transform.translate(
                                  offset: Offset(0, -10 * (1 - value)),
                                  child: child,
                                ),
                              ),
                              child: _CapsuleToast(item: item),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _CapsuleToast extends StatelessWidget {
  const _CapsuleToast({required this.item});

  final _ToastItem item;

  @override
  Widget build(BuildContext context) {
    final background = item.error ? const Color(0xFFC62828) : AppColors.primary;
    return Container(
      constraints: const BoxConstraints(maxWidth: 560),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.35),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HugeIcon(icon: 
            item.error
                ? HugeIcons.strokeRoundedAlertCircle
                : HugeIcons.strokeRoundedDownload04,
            size: 17,
            color: Colors.white,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              item.message,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppText.body(
                12.5,
                weight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
