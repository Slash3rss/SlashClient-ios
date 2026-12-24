// What the wiki code of the launcher for a PC takes from Node and Electron, for the bare JavaScript engine of iOS (see wiki.mjs).

const ENGLISH = {
  'Na wiki nie ma takiej strony.': 'The wiki has no such page.',
  'Wiki zwróciła błąd: {0}': 'The wiki answered with an error: {0}',
  'Nie udało się odczytać spisu wiki SkyUp.pl.': 'The list of the SkyUp.pl wiki could not be read.',
  'Nie udało się wczytać wiki SkyUp.pl.': 'The SkyUp.pl wiki could not be loaded.',
  'Strona {0} zwróciła błąd {1}.': '{0} answered with an error {1}.',
};
export const t = (pl, ...args) => core.t(pl, ENGLISH[pl] ?? pl).replace(/\{(\d)\}/g, (_, i) => args[i]);

// ---- ./download

export const httpMessage = (status, url) => t('Strona {0} zwróciła błąd {1}.', new URL(url).hostname, status);
export async function netFetch(url, init) {
  const { status, text } = await core.http({ url, headers: init?.headers ?? {} });
  return { ok: status >= 200 && status < 300, status, text: async () => text, json: async () => JSON.parse(text) };
}
export async function fetchJson(url) {
  const res = await netFetch(url, { headers: { Accept: 'application/json' } });
  if (!res.ok) throw new Error(httpMessage(res.status, url));
  return res.json();
}

// ---- ./gamePictures: the game names a picture only by its id, so it can load no other address than one from a page it opened

const pictures = new Map();
export function rememberGamePictures(more) {
  for (const [id, url] of Object.entries(more)) { pictures.delete(id); pictures.set(id, url); }
  while (pictures.size > 5000) pictures.delete(pictures.keys().next().value);
}
export const pictureOf = (id) => pictures.get(id) ?? '';

// ---- node:crypto, only to name pictures and the cache's files: the same text always gives the same name, and nothing secret

function digest(text, seed) {
  let a = 0xdeadbeef ^ seed, b = 0x41c6ce57 ^ seed;
  for (const ch of text) { const c = ch.codePointAt(0); a = Math.imul(a ^ c, 2654435761); b = Math.imul(b ^ c, 1597334677); }
  a = Math.imul(a ^ (a >>> 16), 2246822507) ^ Math.imul(b ^ (b >>> 13), 3266489909);
  b = Math.imul(b ^ (b >>> 16), 2246822507) ^ Math.imul(a ^ (a >>> 13), 3266489909);
  return [a, b].map((n) => (n >>> 0).toString(16).padStart(8, '0')).join('');
}
export const createHash = () => ({ update: (text) => ({ digest: () => digest(text, 1) + digest(text, 2) }) });

// ---- node:fs, node:path and ./paths. shortcut: pages stay only in memory, so without the internet nothing opens; keep them on disk when players ask

const no = () => Promise.reject(new Error('no files here'));
export const path = { join: (...parts) => parts.join('/') };
export const paths = { root: '' };
export default { readFile: no, writeFile: no, mkdir: no, ...path };

// ---- what browsers and Node have, and this engine does not

export const AbortSignal = { timeout: () => undefined };

const escaped = (s) => s.replace(/[^\x21-\x7e]+|["<>`{}]/g, encodeURIComponent);

/** Only as much of the real one as the wikis need: https and http addresses, whole or relative to one; others only say their protocol. */
export class URL {
  constructor(href, base) {
    const text = String(href).trim().replace(/[\t\n\r]/g, ''), scheme = /^([a-z][a-z0-9+.-]*):/i.exec(text)?.[1].toLowerCase();
    if (scheme && !/^https?$/.test(scheme)) {
      Object.assign(this, { protocol: `${scheme}:`, origin: 'null', host: '', hostname: '', pathname: text.slice(scheme.length + 1), search: '', hash: '' });
      return;
    }
    const [, front, query = '', hash = ''] = /^([^?#]*)(\?[^#]*)?(#[^]*)?$/.exec(text), from = scheme || base === undefined ? undefined : new URL(base), way = front.replace(/\\/g, '/');
    const whole = /^(?:(https?):)?\/\/([^/]*)(.*)$/i.exec(way);
    if (!whole && !from) throw new TypeError('Invalid URL');
    this.protocol = whole ? (whole[1] ? `${whole[1].toLowerCase()}:` : from.protocol) : from.protocol;
    this.host = whole ? whole[2].toLowerCase().replace(this.protocol === 'https:' ? /:443$/ : /:80$/, '') : from.host;
    // an address with a name and a password, or letters outside a–z, is not one the wikis use
    if (!/^[a-z0-9.-]+(:\d{1,5})?$/.test(this.host)) throw new TypeError('Invalid URL');
    this.hostname = this.host.split(':')[0];
    this.origin = `${this.protocol}//${this.host}`;
    const place = whole ? whole[3] || '/' : !way ? from.pathname : way.startsWith('/') ? way : from.pathname.replace(/[^/]*$/, '') + way, parts = [];
    place.split('/').forEach((p, i, all) => {
      const dots = p.replace(/%2e/gi, '.');
      if (dots === '..') { if (parts.length > 1) parts.pop(); } else if (dots !== '.') return parts.push(p);
      if (i === all.length - 1) parts.push('');
    });
    this.pathname = escaped(parts.join('/')) || '/';
    this.search = query.length > 1 ? escaped(query) : !way && !whole && !query && from ? from.search : '';
    this.hash = hash.length > 1 ? escaped(hash) : '';
    this.searchParams = new URLSearchParams(this.search, (s) => { this.search = s && `?${s}`; });
  }
  get href() { return this.toString(); }
  toString() { return this.origin === 'null' ? this.protocol + this.pathname : this.origin + this.pathname + this.search + this.hash; }
}

export class URLSearchParams {
  constructor(from = '', changed = () => {}) {
    const plain = (s) => { const spaces = s.replace(/\+/g, ' '); try { return decodeURIComponent(spaces); } catch { return spaces; } };
    this.list = typeof from === 'string'
      ? from.replace(/^\?/, '').split('&').filter(Boolean).map((p) => { const at = p.indexOf('='); return at < 0 ? [plain(p), ''] : [plain(p.slice(0, at)), plain(p.slice(at + 1))]; })
      : Object.entries(from).map(([k, v]) => [k, String(v)]);
    this.changed = changed;
  }
  get(name) { return this.list.find(([k]) => k === name)?.[1] ?? null; }
  has(name) { return this.list.some(([k]) => k === name); }
  set(name, value) {
    const at = this.list.findIndex(([k]) => k === name);
    this.list = this.list.filter(([k], i) => k !== name || i === at);
    if (at < 0) this.list.push([name, String(value)]); else this.list[at] = [name, String(value)];
    this.changed(this.toString());
  }
  toString() {
    const web = (s) => encodeURIComponent(s).replace(/%20/g, '+').replace(/[!'()~]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
    return this.list.map(([k, v]) => `${web(k)}=${web(v)}`).join('&');
  }
}
