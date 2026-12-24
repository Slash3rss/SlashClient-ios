// Made by tools/wiki.mjs from the SlashClient repository: do not edit here.
(() => {
  // tools/wiki-phone.js
  var ENGLISH = {
    "Na wiki nie ma takiej strony.": "The wiki has no such page.",
    "Wiki zwróciła błąd: {0}": "The wiki answered with an error: {0}",
    "Nie udało się odczytać spisu wiki SkyUp.pl.": "The list of the SkyUp.pl wiki could not be read.",
    "Nie udało się wczytać wiki SkyUp.pl.": "The SkyUp.pl wiki could not be loaded.",
    "Strona {0} zwróciła błąd {1}.": "{0} answered with an error {1}."
  };
  var t = (pl, ...args) => core.t(pl, ENGLISH[pl] ?? pl).replace(/\{(\d)\}/g, (_, i) => args[i]);
  var httpMessage = (status, url) => t("Strona {0} zwróciła błąd {1}.", new URL(url).hostname, status);
  async function netFetch(url, init) {
    const { status, text } = await core.http({ url, headers: init?.headers ?? {} });
    return { ok: status >= 200 && status < 300, status, text: async () => text, json: async () => JSON.parse(text) };
  }
  async function fetchJson(url) {
    const res = await netFetch(url, { headers: { Accept: "application/json" } });
    if (!res.ok) throw new Error(httpMessage(res.status, url));
    return res.json();
  }
  var pictures = /* @__PURE__ */ new Map();
  function rememberGamePictures(more) {
    for (const [id, url] of Object.entries(more)) {
      pictures.delete(id);
      pictures.set(id, url);
    }
    while (pictures.size > 5e3) pictures.delete(pictures.keys().next().value);
  }
  var pictureOf = (id) => pictures.get(id) ?? "";
  function digest(text, seed) {
    let a = 3735928559 ^ seed, b = 1103547991 ^ seed;
    for (const ch of text) {
      const c = ch.codePointAt(0);
      a = Math.imul(a ^ c, 2654435761);
      b = Math.imul(b ^ c, 1597334677);
    }
    a = Math.imul(a ^ a >>> 16, 2246822507) ^ Math.imul(b ^ b >>> 13, 3266489909);
    b = Math.imul(b ^ b >>> 16, 2246822507) ^ Math.imul(a ^ a >>> 13, 3266489909);
    return [a, b].map((n) => (n >>> 0).toString(16).padStart(8, "0")).join("");
  }
  var createHash = () => ({ update: (text) => ({ digest: () => digest(text, 1) + digest(text, 2) }) });
  var no = () => Promise.reject(new Error("no files here"));
  var path = { join: (...parts) => parts.join("/") };
  var paths = { root: "" };
  var wiki_phone_default = { readFile: no, writeFile: no, mkdir: no, ...path };
  var AbortSignal = { timeout: () => void 0 };
  var escaped = (s) => s.replace(/[^\x21-\x7e]+|["<>`{}]/g, encodeURIComponent);
  var URL = class _URL {
    constructor(href, base) {
      const text = String(href).trim().replace(/[\t\n\r]/g, ""), scheme = /^([a-z][a-z0-9+.-]*):/i.exec(text)?.[1].toLowerCase();
      if (scheme && !/^https?$/.test(scheme)) {
        Object.assign(this, { protocol: `${scheme}:`, origin: "null", host: "", hostname: "", pathname: text.slice(scheme.length + 1), search: "", hash: "" });
        return;
      }
      const [, front, query2 = "", hash = ""] = /^([^?#]*)(\?[^#]*)?(#[^]*)?$/.exec(text), from = scheme || base === void 0 ? void 0 : new _URL(base), way = front.replace(/\\/g, "/");
      const whole = /^(?:(https?):)?\/\/([^/]*)(.*)$/i.exec(way);
      if (!whole && !from) throw new TypeError("Invalid URL");
      this.protocol = whole ? whole[1] ? `${whole[1].toLowerCase()}:` : from.protocol : from.protocol;
      this.host = whole ? whole[2].toLowerCase().replace(this.protocol === "https:" ? /:443$/ : /:80$/, "") : from.host;
      if (!/^[a-z0-9.-]+(:\d{1,5})?$/.test(this.host)) throw new TypeError("Invalid URL");
      this.hostname = this.host.split(":")[0];
      this.origin = `${this.protocol}//${this.host}`;
      const place = whole ? whole[3] || "/" : !way ? from.pathname : way.startsWith("/") ? way : from.pathname.replace(/[^/]*$/, "") + way, parts = [];
      place.split("/").forEach((p, i, all) => {
        const dots = p.replace(/%2e/gi, ".");
        if (dots === "..") {
          if (parts.length > 1) parts.pop();
        } else if (dots !== ".") return parts.push(p);
        if (i === all.length - 1) parts.push("");
      });
      this.pathname = escaped(parts.join("/")) || "/";
      this.search = query2.length > 1 ? escaped(query2) : !way && !whole && !query2 && from ? from.search : "";
      this.hash = hash.length > 1 ? escaped(hash) : "";
      this.searchParams = new URLSearchParams(this.search, (s) => {
        this.search = s && `?${s}`;
      });
    }
    get href() {
      return this.toString();
    }
    toString() {
      return this.origin === "null" ? this.protocol + this.pathname : this.origin + this.pathname + this.search + this.hash;
    }
  };
  var URLSearchParams = class {
    constructor(from = "", changed = () => {
    }) {
      const plain = (s) => {
        const spaces = s.replace(/\+/g, " ");
        try {
          return decodeURIComponent(spaces);
        } catch {
          return spaces;
        }
      };
      this.list = typeof from === "string" ? from.replace(/^\?/, "").split("&").filter(Boolean).map((p) => {
        const at = p.indexOf("=");
        return at < 0 ? [plain(p), ""] : [plain(p.slice(0, at)), plain(p.slice(at + 1))];
      }) : Object.entries(from).map(([k, v]) => [k, String(v)]);
      this.changed = changed;
    }
    get(name) {
      return this.list.find(([k]) => k === name)?.[1] ?? null;
    }
    has(name) {
      return this.list.some(([k]) => k === name);
    }
    set(name, value) {
      const at = this.list.findIndex(([k]) => k === name);
      this.list = this.list.filter(([k], i) => k !== name || i === at);
      if (at < 0) this.list.push([name, String(value)]);
      else this.list[at] = [name, String(value)];
      this.changed(this.toString());
    }
    toString() {
      const web = (s) => encodeURIComponent(s).replace(/%20/g, "+").replace(/[!'()~]/g, (c) => `%${c.charCodeAt(0).toString(16).toUpperCase()}`);
      return this.list.map(([k, v]) => `${web(k)}=${web(v)}`).join("&");
    }
  };

  // ../../../../SlashClient/src/shared/wikiHtml.ts
  var WIKI_ORIGIN = "https://minecraft.wiki";
  var ALLOWED = /* @__PURE__ */ new Set([
    "a",
    "abbr",
    "b",
    "bdi",
    "blockquote",
    "br",
    "caption",
    "code",
    "dd",
    "del",
    "div",
    "dl",
    "dt",
    "em",
    "figcaption",
    "figure",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "hr",
    "i",
    "img",
    "ins",
    "kbd",
    "li",
    "ol",
    "p",
    "pre",
    "s",
    "small",
    "span",
    "strong",
    "sub",
    "sup",
    "table",
    "tbody",
    "td",
    "tfoot",
    "th",
    "thead",
    "tr",
    "u",
    "ul"
  ]);
  var DROP_WITH_CONTENT = /* @__PURE__ */ new Set([
    "script",
    "style",
    "noscript",
    "iframe",
    "object",
    "embed",
    "form",
    "input",
    "button",
    "textarea",
    "select",
    "option",
    "svg",
    "math",
    "template",
    "audio",
    "video",
    "canvas",
    "link",
    "meta",
    "head",
    "title",
    "frame",
    "frameset",
    "applet",
    "base"
  ]);
  var VOID = /* @__PURE__ */ new Set(["br", "hr", "img", "wbr", "col", "area", "source", "track", "input", "link", "meta", "base", "embed", "param"]);
  var DROP_CLASSES = /* @__PURE__ */ new Set([
    "mw-editsection",
    "navbox",
    "navbox-wrapper",
    "reference",
    "mw-references-wrap",
    "references",
    "noprint",
    "toc",
    "mw-empty-elt",
    "printfooter",
    "catlinks",
    "mw-cite-backlink",
    "hidden-alt-text",
    "msgbox",
    // a template's "v t e" links (view, talk, edit) in a table's title
    "navbox-navbar",
    "navbar-mini",
    "navbar",
    // the infobox's data for the wiki's history tool (a <pre> of JSON the wiki hides with its styles)
    "history-json",
    // the same for the loot tables' chances in chests (a JSON line after each percentage)
    "chest-json"
  ]);
  var KEEP_ATTRS = {
    td: ["colspan", "rowspan"],
    th: ["colspan", "rowspan"],
    img: ["alt", "width", "height"]
  };
  function decodeEntities(s) {
    return s.replace(/&(#x[0-9a-f]+|#\d+|amp|lt|gt|quot|apos|#39|nbsp);/gi, (m, e) => {
      const lower = e.toLowerCase();
      if (lower === "amp") return "&";
      if (lower === "lt") return "<";
      if (lower === "gt") return ">";
      if (lower === "quot") return '"';
      if (lower === "apos") return "'";
      if (lower === "nbsp") return " ";
      const code = lower.startsWith("#x") ? parseInt(lower.slice(2), 16) : parseInt(lower.slice(1), 10);
      return Number.isFinite(code) && code > 0 && code <= 1114111 ? String.fromCodePoint(code) : m;
    });
  }
  var escapeHtml = (s) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
  var escapeText = (s) => s.replace(/&(?!(#x[0-9a-f]+|#\d+|[a-z][a-z0-9]*);)/gi, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
  function parseAttrs(src) {
    const attrs = {};
    for (const m of src.matchAll(/([^\s"'=<>\/]+)(?:\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?/g)) {
      const name = m[1].toLowerCase();
      if (!(name in attrs)) attrs[name] = decodeEntities(m[2] ?? m[3] ?? m[4] ?? "");
    }
    return attrs;
  }
  function wikiLink(href, origin = WIKI_ORIGIN, articlePath = "/w/") {
    let url;
    try {
      url = new URL(href, origin);
    } catch {
      return void 0;
    }
    if (url.origin !== origin || !url.pathname.startsWith(articlePath)) return void 0;
    let title;
    try {
      title = decodeURIComponent(url.pathname.slice(articlePath.length)).replace(/_/g, " ");
    } catch {
      return void 0;
    }
    if (!title || /^[\p{L} ]+:/u.test(title)) return void 0;
    const anchor = url.hash.length > 1 ? decodeHref(url.hash.slice(1)) : void 0;
    return anchor ? { page: title, anchor } : { page: title };
  }
  var articleFromHref = (href, origin = WIKI_ORIGIN, articlePath = "/w/") => wikiLink(href, origin, articlePath)?.page;
  function externalHref(href, base = WIKI_ORIGIN) {
    if (href.startsWith("#")) return void 0;
    try {
      const url = new URL(href, base);
      return url.protocol === "https:" ? url.toString() : void 0;
    } catch {
      return void 0;
    }
  }
  function imageSrc(src, origin = WIKI_ORIGIN, imagePath = "/images/") {
    try {
      const url = new URL(src, origin);
      return url.origin === origin && url.pathname.startsWith(imagePath) ? url.toString() : void 0;
    } catch {
      return void 0;
    }
  }
  var MINECRAFT_WIKI = {
    origin: WIKI_ORIGIN,
    page: (href) => {
      const page = articleFromHref(href);
      return page ? { page } : void 0;
    },
    image: imageSrc
  };
  var safeAnchor = (s) => /^[^\s"'<>&`]{1,120}$/u.test(s) ? s : void 0;
  function decodeHref(s) {
    try {
      return decodeURIComponent(s);
    } catch {
      return s;
    }
  }
  function sizeFromStyle(style, prop) {
    return new RegExp(`(?:^|;)\\s*${prop}\\s*:\\s*(\\d{1,4})px\\b`, "i").exec(style)?.[1];
  }
  var safeClass = (cls) => cls.split(/\s+/).filter((c) => /^[A-Za-z0-9_-]+$/.test(c)).map((c) => `w-${c}`).join(" ");
  function sanitizeTag(name, attrs, site, outName, extraClass) {
    const out = [];
    const cls = [extraClass, attrs.class ? safeClass(attrs.class) : ""].filter(Boolean).join(" ");
    if (cls) out.push(`class="${escapeHtml(cls)}"`);
    if (name === "img" && site.styleSize && attrs.style) {
      for (const a of ["width", "height"]) {
        const px = sizeFromStyle(attrs.style, a);
        if (px && attrs[a] === void 0) attrs[a] = px;
      }
    }
    for (const a of KEEP_ATTRS[name] ?? []) {
      const v = attrs[a];
      if (v === void 0) continue;
      if ((a === "width" || a === "height" || a === "colspan" || a === "rowspan") && !/^\d{1,4}$/.test(v)) continue;
      out.push(`${a}="${escapeHtml(v)}"`);
    }
    if (attrs.title && name !== "img") out.push(`title="${escapeHtml(attrs.title)}"`);
    if (name === "img") {
      const src = site.image(attrs.src ?? "") ?? (attrs["data-src"] ? site.image(attrs["data-src"]) : void 0);
      if (!src) return void 0;
      out.push(`src="${escapeHtml(src)}"`, 'loading="lazy"');
    }
    const headline = name === "span" && /(^|\s)mw-headline(\s|$)/.test(attrs.class ?? "");
    if (site.anchors && (/^h[1-6]$/.test(name) || headline) && attrs.id) {
      const anchor = safeAnchor(attrs.id);
      if (anchor) out.push(`data-anchor="${escapeHtml(anchor)}"`);
    }
    if (name === "a") {
      const href = attrs.href ?? "";
      const target = site.page(href);
      const local = site.anchors && href.startsWith("#") ? safeAnchor(decodeHref(href.slice(1))) : void 0;
      if (target) {
        out.push('href="#"', `data-wiki="${escapeHtml(target.page)}"`);
        const anchor = target.anchor && safeAnchor(target.anchor);
        if (anchor) out.push(`data-anchor="${escapeHtml(anchor)}"`);
      } else if (local) out.push('href="#"', `data-anchor="${escapeHtml(local)}"`);
      else if (href) {
        const ext = externalHref(href, site.origin);
        if (ext) out.push(`href="${escapeHtml(ext)}"`, 'data-external="1"');
      }
    }
    if (attrs["data-title"] && name === "div") out.push(`data-title="${escapeHtml(attrs["data-title"])}"`);
    return `<${outName}${out.length ? ` ${out.join(" ")}` : ""}>`;
  }
  function sanitizeWikiHtml(html, site = MINECRAFT_WIKI) {
    const out = [];
    const stack = [];
    let skip;
    const re = /<!--[\s\S]*?(?:-->|$)|<!\[CDATA\[[\s\S]*?(?:\]\]>|$)|<!?\/?([A-Za-z][A-Za-z0-9-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>|([^<]+)|</g;
    let m;
    while (m = re.exec(html)) {
      const [token, rawName, rawAttrs, text] = m;
      if (text !== void 0 || token === "<") {
        if (!skip) out.push(escapeText(text ?? token));
        continue;
      }
      if (!rawName || token.startsWith("<!")) continue;
      const name = rawName.toLowerCase();
      const closing = token.startsWith("</");
      const selfClosing = VOID.has(name) || /\/\s*$/.test(rawAttrs ?? "");
      if (skip) {
        if (name === skip.name && !selfClosing) {
          if (closing) skip.depth--;
          else skip.depth++;
          if (skip.depth === 0) skip = void 0;
        }
        continue;
      }
      if (closing) {
        const i = stack.map((s) => s.name).lastIndexOf(name);
        if (i < 0) continue;
        while (stack.length > i) {
          const top = stack.pop();
          if (top.out) out.push(`</${top.out}>`);
        }
        continue;
      }
      const attrs = parseAttrs(rawAttrs ?? "");
      const classes = (attrs.class ?? "").split(/\s+/);
      const dropByClass = classes.some((c) => DROP_CLASSES.has(c)) || /display\s*:\s*none/i.test(attrs.style ?? "");
      const parent = stack[stack.length - 1];
      const laterFrame = parent?.frames && parent.frames++ > 1;
      if (DROP_WITH_CONTENT.has(name) || dropByClass || laterFrame) {
        if (!selfClosing) skip = { name, depth: 1 };
        continue;
      }
      const renamed = site.rename?.[name];
      const outName = renamed?.tag ?? name;
      const tag = ALLOWED.has(outName) ? sanitizeTag(name, attrs, site, outName, renamed?.className) : void 0;
      if (tag) out.push(tag);
      if (!selfClosing) {
        const imageArea = classes.includes("infobox-imagearea") || !!parent?.imageArea;
        const frames = site.stillFrames && (classes.includes("animated") || imageArea && classes.includes("tabber")) ? 1 : void 0;
        stack.push({ name, out: tag ? outName : void 0, ...frames ? { frames } : {}, ...imageArea ? { imageArea } : {} });
      }
    }
    while (stack.length) {
      const top = stack.pop();
      if (top.out) out.push(`</${top.out}>`);
    }
    return out.join("");
  }
  function snippetText(html) {
    return decodeEntities(html.replace(/<[^>]*>/g, "")).replace(/\s+/g, " ").trim();
  }

  // ../../../../SlashClient/src/main/wiki.ts
  var API = `${WIKI_ORIGIN}/api.php`;
  var TTL = 3 * 24 * 60 * 60 * 1e3;
  var MEMORY_ENTRIES = 200;
  var cacheDir = () => wiki_phone_default.join(paths.root, "cache", "wiki");
  var memory = /* @__PURE__ */ new Map();
  var CACHE_VERSION = 3;
  var keyFile = (key) => wiki_phone_default.join(cacheDir(), `${createHash("sha1").update(`${CACHE_VERSION}:${key}`).digest("hex")}.json`);
  async function cached(key, load) {
    const now = Date.now();
    const mem = memory.get(key);
    if (mem && now - mem.at < TTL) return mem.value;
    const disk = await wiki_phone_default.readFile(keyFile(key), "utf8").then((s) => JSON.parse(s), () => void 0);
    if (disk && now - disk.at < TTL) {
      remember(key, disk.at, disk.value);
      return disk.value;
    }
    try {
      const value = await load();
      remember(key, now, value);
      await wiki_phone_default.mkdir(cacheDir(), { recursive: true }).then(() => wiki_phone_default.writeFile(keyFile(key), JSON.stringify({ at: now, value }))).catch(() => {
      });
      return value;
    } catch (err) {
      if (disk) return disk.value;
      throw err;
    }
  }
  function remember(key, at, value) {
    memory.delete(key);
    memory.set(key, { at, value });
    while (memory.size > MEMORY_ENTRIES) memory.delete(memory.keys().next().value);
  }
  var wikiApi = (params, endpoint = API) => fetchJson(`${endpoint}?${new URLSearchParams({ format: "json", formatversion: "2", ...params })}`, {
    signal: AbortSignal.timeout(15e3)
  });
  var normalize = (s) => s.trim().replace(/\s+/g, " ").slice(0, 200);
  var failed = (res) => {
    if (res.error?.code === "missingtitle") throw new Error(t("Na wiki nie ma takiej strony."));
    if (res.error || !res.parse) throw new Error(t("Wiki zwróciła błąd: {0}", res.error?.info ?? "?"));
  };

  // ../../../../SlashClient/src/shared/mcWikiGame.ts
  var FANDOM = "https://minecraft.fandom.com";
  var FANDOM_PL = "/pl/wiki/";
  var gameLink = (origin, articlePath) => (href) => {
    if (/[?&]action=/.test(href)) return void 0;
    const link = wikiLink(href, origin, articlePath);
    if (!link) return void 0;
    const anchor = link.anchor && safeAnchor(link.anchor);
    return anchor ? { page: link.page, anchor } : { page: link.page };
  };
  function fandomImage(src) {
    const ok = imageSrc(src, "https://static.wikia.nocookie.net", "/minecraft_pl_gamepedia/images/");
    if (!ok) return void 0;
    const url = new URL(ok);
    url.searchParams.set("format", "original");
    return url.toString();
  }
  var pageUrl = (base) => (title) => `${base}${encodeURIComponent(title.replace(/ /g, "_"))}`;
  var MC_WIKIS = {
    en: {
      lang: "en",
      api: `${WIKI_ORIGIN}/api.php`,
      url: pageUrl(`${WIKI_ORIGIN}/w/`),
      site: { ...MINECRAFT_WIKI, page: gameLink(WIKI_ORIGIN, "/w/"), anchors: true, stillFrames: true }
    },
    pl: {
      lang: "pl",
      api: `${FANDOM}/pl/api.php`,
      url: pageUrl(`${FANDOM}${FANDOM_PL}`),
      site: {
        origin: FANDOM,
        page: gameLink(FANDOM, FANDOM_PL),
        image: fandomImage,
        anchors: true,
        stillFrames: true
      }
    }
  };
  var mcWikiLang = (lang) => lang === "pl" ? "pl" : "en";
  function withoutEmptySections(blocks) {
    const out = [];
    for (let i = blocks.length - 1; i >= 0; i--) {
      const b = blocks[i];
      const next = out[out.length - 1];
      if (b.k === "h" && (!next || next.k === "h" && next.level <= b.level)) continue;
      out.push(b);
    }
    return out.reverse();
  }
  function titleFromId(id) {
    const m = /^(?:[a-z0-9_.-]{1,64}:)?([a-z0-9_./-]{1,100})$/.exec(String(id ?? "").trim());
    if (!m) return void 0;
    const words = m[1].split("/").pop().split(/[_.-]+/).filter(Boolean);
    return words.length ? words.map((w) => w[0].toUpperCase() + w.slice(1)).join(" ") : void 0;
  }

  // ../../../../SlashClient/src/shared/skyupWikiGame.ts
  var pictureId = (url) => createHash("sha1").update(url).digest("hex").slice(0, 20);
  function underCells(rows, down) {
    const left = [];
    const out = [];
    for (const row of rows) {
      const line = [];
      let col = 0;
      const keep = () => {
        while (left[col]?.n > 0) {
          const above = left[col];
          above.n--;
          const width = above.cell.cols ?? 1;
          const place = { spans: [], under: 1 };
          if (above.cell.head) place.head = 1;
          if (width > 1) place.cols = width;
          line.push(place);
          col += width;
        }
      };
      for (const c of row) {
        keep();
        line.push(c);
        const width = c.cols ?? 1;
        const n = down.get(c);
        if (n) for (let i = 0; i < width; i++) left[col + i] = i ? { n: 0, cell: c } : { n: n - 1, cell: c };
        col += width;
      }
      while (col < left.length) {
        if (left[col]?.n > 0) keep();
        else if (left.slice(col).some((l) => l?.n > 0)) {
          line.push({ spans: [] });
          col++;
        } else break;
      }
      out.push(line);
    }
    return out;
  }
  var BLOCK = /* @__PURE__ */ new Set(["p", "div", "h2", "h3", "h4", "h5", "h6", "ul", "ol", "li", "table", "blockquote", "pre", "hr", "figure", "figcaption", "dl", "dt", "dd", "caption"]);
  var STYLE = { b: "b", strong: "b", i: "i", em: "i", u: "u", ins: "u", s: "s", del: "s", code: "code", kbd: "code", pre: "code" };
  function attrsOf(s) {
    const out = {};
    for (const m of s.matchAll(/([\w-]+)="([^"]*)"/g)) out[m[1]] = decodeEntities(m[2]);
    return out;
  }
  function gameArticle(html) {
    const blocks = [];
    const pictures2 = {};
    const styles = {};
    const links = [];
    const lists = [];
    let item;
    let spans = [];
    let center = 0;
    const divs = [];
    let quote = 0;
    let heading;
    let table;
    let tableDepth = 0;
    let cell;
    const down = /* @__PURE__ */ new Map();
    const target = () => cell ? cell.spans : spans;
    function add(span) {
      const to = target();
      const last = to[to.length - 1];
      if (span.t !== void 0 && last && last.t !== void 0 && !last.img && !last.br && JSON.stringify({ ...last, t: "" }) === JSON.stringify({ ...span, t: "" })) {
        last.t += span.t;
        return;
      }
      to.push(span);
    }
    function styled() {
      const s = {};
      for (const [k, n] of Object.entries(styles)) if (n) s[k] = 1;
      const link = links[links.length - 1];
      if (link) Object.assign(s, link);
      return s;
    }
    function tidy(list) {
      const out = list.filter((s) => s.img || s.br || (s.t ?? "") !== "");
      const blank = (s) => !s.img && (s.br || !(s.t ?? "").trim());
      while (out.length && blank(out[0])) out.shift();
      while (out.length && blank(out[out.length - 1])) out.pop();
      if (out[0]?.t !== void 0) out[0].t = out[0].t.replace(/^\s+/, "");
      const last = out[out.length - 1];
      if (last?.t !== void 0) last.t = last.t.replace(/\s+$/, "");
      return out.filter((s) => s.img || s.br || (s.t ?? "") !== "");
    }
    function flush() {
      if (table) return;
      const list = tidy(spans);
      spans = [];
      if (!list.length) return;
      if (list.length === 1 && list[0].img && !item) {
        blocks.push(center ? { k: "img", img: list[0].img, center: 1 } : { k: "img", img: list[0].img });
        return;
      }
      if (item) {
        blocks.push({ k: "li", spans: list, depth: item.depth, mark: item.mark });
        item = { ...item, mark: "" };
        return;
      }
      const p = { k: "p", spans: list };
      if (center) p.center = 1;
      if (quote) p.indent = quote;
      blocks.push(p);
    }
    for (const m of html.matchAll(/<(\/?)([a-z0-9]+)([^>]*)>|([^<]+)/gi)) {
      if (m[4] !== void 0) {
        const text = decodeEntities(m[4]).replace(/[\u200b-\u200d\u2060\ufeff\u00ad]/g, "").replace(/\s+/g, " ");
        if (heading) heading.text += text;
        else if (text) add({ ...styled(), t: text });
        continue;
      }
      const close = m[1] === "/";
      const tag = m[2].toLowerCase();
      const attrs = close ? {} : attrsOf(m[3]);
      if (tag === "span" && heading && !heading.anchor && attrs["data-anchor"]) heading.anchor = attrs["data-anchor"];
      if (STYLE[tag]) {
        if (tag === "pre") flush();
        styles[STYLE[tag]] = (styles[STYLE[tag]] ?? 0) + (close ? -1 : 1);
        if (tag === "pre" && close) flush();
        continue;
      }
      if (tag === "a") {
        if (close) links.pop();
        else links.push(attrs["data-wiki"] ? { wiki: attrs["data-wiki"], ...attrs["data-anchor"] ? { anchor: attrs["data-anchor"] } : {} } : attrs["data-anchor"] ? { anchor: attrs["data-anchor"] } : attrs["data-external"] && attrs.href ? { url: attrs.href } : {});
        continue;
      }
      if (tag === "img") {
        if (!attrs.src) continue;
        const id = pictureId(attrs.src);
        pictures2[id] = attrs.src;
        const img = { id, w: Number(attrs.width) || 0, h: Number(attrs.height) || 0 };
        if (heading) continue;
        add({ img });
        continue;
      }
      if (tag === "br") {
        if (heading) heading.text += " ";
        else add({ br: 1 });
        continue;
      }
      if (/^h[2-6]$/.test(tag)) {
        if (table) continue;
        if (!close) {
          flush();
          const level = Math.min(3, Number(tag[1]) - 1);
          heading = { level, text: "", ...attrs["data-anchor"] ? { anchor: attrs["data-anchor"] } : {} };
        } else if (heading) {
          const text = heading.text.replace(/\s+/g, " ").trim();
          if (text) blocks.push({ k: "h", level: heading.level, text, ...heading.anchor ? { anchor: heading.anchor } : {} });
          heading = void 0;
        }
        continue;
      }
      if (tag === "table") {
        if (!close) {
          tableDepth++;
          if (tableDepth === 1) {
            flush();
            table = { rows: [], depth: 1 };
          }
        } else if (--tableDepth === 0 && table) {
          const rows = underCells(table.rows, down).map((r) => r.map((c) => ({ ...c, spans: tidy(c.spans) }))).filter((r) => r.some((c) => c.spans.length));
          table = void 0;
          cell = void 0;
          if (rows.length) blocks.push({ k: "table", rows });
        }
        continue;
      }
      if (table) {
        if (tableDepth > 1) {
          if (!close && (tag === "tr" || tag === "p" || tag === "div" || tag === "li") && cell?.spans.length) add({ br: 1 });
          continue;
        }
        if (tag === "tr" && !close) table.rows.push([]);
        else if ((tag === "td" || tag === "th") && !close) {
          if (!table.rows.length) table.rows.push([]);
          cell = { spans: [] };
          if (tag === "th") cell.head = 1;
          const cols = Number(attrs.colspan);
          if (cols > 1) cell.cols = Math.min(cols, 12);
          const rowsDown = Number(attrs.rowspan);
          if (rowsDown > 1) down.set(cell, Math.min(rowsDown, 50));
          table.rows[table.rows.length - 1].push(cell);
        } else if ((tag === "td" || tag === "th") && close) cell = void 0;
        else if (cell && !close && (tag === "p" || tag === "div" || tag === "li" || tag === "ul" || tag === "ol") && cell.spans.length) add({ br: 1 });
        continue;
      }
      if (tag === "hr") {
        flush();
        blocks.push({ k: "hr" });
        continue;
      }
      if (tag === "ul" || tag === "ol") {
        flush();
        if (!close) lists.push({ ordered: tag === "ol", n: 0 });
        else {
          lists.pop();
          item = void 0;
        }
        continue;
      }
      if (tag === "li") {
        flush();
        if (!close) {
          const list = lists[lists.length - 1];
          const depth = Math.max(1, lists.length);
          if (list) list.n++;
          item = { depth, mark: list?.ordered ? `${list.n}.` : "•" };
        } else item = void 0;
        continue;
      }
      if (BLOCK.has(tag)) {
        flush();
        if (tag === "div" && !close) {
          const centered = /(^|\s)w-center(\s|$)/.test(attrs.class ?? "");
          divs.push(centered);
          if (centered) center++;
        }
        if (tag === "div" && close && divs.pop()) center--;
        if (tag === "blockquote") quote = Math.max(0, quote + (close ? -1 : 1));
        continue;
      }
    }
    flush();
    return { blocks, pictures: pictures2 };
  }

  // ../../../../SlashClient/src/main/mcWiki.ts
  var titleText = (s) => normalize(String(s ?? "").replace(/[|#<>[\]{}_]/g, " "));
  async function mcWikiSearch(lang, query2) {
    const wiki = MC_WIKIS[lang];
    const q = normalize(String(query2 ?? ""));
    if (!q) return [];
    return cached(`mc:${lang}:search:${q.toLowerCase()}`, async () => {
      const res = await wikiApi(
        { action: "query", list: "search", srsearch: q, srnamespace: "0", srlimit: "20", srprop: "snippet" },
        wiki.api
      );
      return (res.query?.search ?? []).map((s) => ({ title: s.title, snippet: snippetText(s.snippet ?? "") }));
    });
  }
  async function mcWikiArticle(lang, title) {
    const wiki = MC_WIKIS[lang];
    const page = normalize(String(title ?? ""));
    if (!page) throw new Error(t("Na wiki nie ma takiej strony."));
    const a = await cached(`mc:${lang}:game-page:${page}`, async () => {
      const res = await wikiApi({ action: "parse", page, redirects: "1", prop: "text", disableeditsection: "1", disablelimitreport: "1", disabletoc: "1" }, wiki.api);
      failed(res);
      const real = res.parse.title;
      const { blocks, pictures: pictures2 } = gameArticle(sanitizeWikiHtml(res.parse.text ?? "", wiki.site));
      return { title: real, url: wiki.url(real), lang, blocks: withoutEmptySections(blocks), pictures: pictures2 };
    });
    rememberGamePictures(a.pictures);
    return { title: a.title, url: a.url, lang: a.lang, blocks: a.blocks };
  }
  async function firstPage(wiki, titles, langlinks) {
    const asked = [...new Set(titles.filter(Boolean))];
    if (!asked.length) return void 0;
    const res = await wikiApi({
      action: "query",
      titles: asked.join("|"),
      redirects: "1",
      ...langlinks ? { prop: "langlinks", lllang: langlinks } : {}
    }, wiki.api);
    const step = (list, s) => list?.find((x) => x.from === s)?.to ?? s;
    for (const title of asked) {
      const real = step(res.query?.redirects, step(res.query?.normalized, title));
      const page = res.query?.pages?.find((p) => p.title === real && !p.missing && !p.invalid);
      if (page) return { title: page.title, other: page.langlinks?.find((l) => l.lang === langlinks)?.title };
    }
    return void 0;
  }
  async function mcWikiLookup(lang, id, name) {
    const english = titleFromId(id);
    const named = titleText(name);
    if (!english && !named) return null;
    return cached(`mc:${lang}:lookup:${id}:${named.toLowerCase()}`, async () => {
      if (lang === "pl") {
        const pl = await firstPage(MC_WIKIS.pl, [named, english ?? ""]);
        if (pl) return { title: pl.title, lang: "pl" };
        if (!english) return null;
        const en2 = await firstPage(MC_WIKIS.en, [english], "pl");
        const linked = en2?.other ? await firstPage(MC_WIKIS.pl, [en2.other]) : void 0;
        if (linked) return { title: linked.title, lang: "pl" };
        if (en2) return { title: en2.title, lang: "en" };
        const hit2 = (await mcWikiSearch("en", english))[0];
        return hit2 ? { title: hit2.title, lang: "en" } : null;
      }
      const en = await firstPage(MC_WIKIS.en, [english ?? "", named]);
      if (en) return { title: en.title, lang: "en" };
      const hit = (await mcWikiSearch("en", named || english))[0];
      return hit ? { title: hit.title, lang: "en" } : null;
    });
  }

  // ../../../../SlashClient/src/shared/skyupWiki.ts
  var SKYUP_ORIGIN = "https://skyup.pl";
  var SKYUP_WIKI = `${SKYUP_ORIGIN}/wiki`;
  var SKYUP_IMAGE_HOSTS = ["skyup.pl", "i.imgur.com", "img.ssrv.it", "s.namemc.com", "static.wikia.nocookie.net", "minecraft.wiki", "minewiki.pl"];
  var isSkyupSlug = (s) => typeof s === "string" && /^[a-z0-9][a-z0-9-]{0,79}$/.test(s);
  function skyupQueryUrl(query2) {
    return `${SKYUP_WIKI}/query/${encodeURIComponent(JSON.stringify(query2))}`;
  }
  function skyupPage(href) {
    let url;
    try {
      url = new URL(href, SKYUP_ORIGIN);
    } catch {
      return void 0;
    }
    if (url.hostname !== "skyup.pl" && url.hostname !== "wiki.skyup.pl") return void 0;
    const m = /^\/wiki\/([^/]+)\/?$/.exec(url.pathname);
    const slug = m && decodeHref(m[1]).toLowerCase();
    if (!isSkyupSlug(slug)) return void 0;
    const anchor = url.hash.length > 1 ? safeAnchor(decodeHref(url.hash.slice(1))) : void 0;
    return anchor ? { page: slug, anchor } : { page: slug };
  }
  function skyupImage(src) {
    let url;
    try {
      url = new URL(src, SKYUP_ORIGIN);
    } catch {
      return void 0;
    }
    if (url.protocol === "http:" && url.hostname === "skyup.pl") url.protocol = "https:";
    if (url.hostname === "imgur.com" && /^\/[A-Za-z0-9]+\.(png|jpe?g|gif|webp)$/i.test(url.pathname)) url.hostname = "i.imgur.com";
    if (url.protocol !== "https:" || url.port || url.username || !SKYUP_IMAGE_HOSTS.includes(url.hostname)) return void 0;
    return url.toString();
  }
  var SKYUP_SITE = {
    origin: SKYUP_ORIGIN,
    page: skyupPage,
    image: skyupImage,
    // the sections' titles are h1 on the website; the article's own title is the panel's h2
    rename: { h1: { tag: "h2" }, h2: { tag: "h3" }, h3: { tag: "h4" }, center: { tag: "div", className: "w-center" } },
    anchors: true,
    styleSize: true
  };
  var HIGHLIGHT = /<span\s+style\s*=\s*"background-color:\s*yellow;?\s*">([\s\S]*?)<\/span>/gi;
  var HIGHLIGHT_ESCAPED = /&lt;span style=&quot;background-color:\s*yellow;?\s*&quot;&gt;|&lt;\/span&gt;/gi;
  function stripHighlights(html) {
    return html.replace(HIGHLIGHT, "$1").replace(/(=\s*")([^"]*)"/g, (_m, pre, value) => `${pre}${value.replace(HIGHLIGHT_ESCAPED, "")}"`);
  }
  function parseSkyupToc(page) {
    const start = page.indexOf('id="wiki-toc"');
    if (start < 0) return [];
    const end = page.indexOf("</div>", start);
    const toc = page.slice(start, end < 0 ? void 0 : end);
    const out = [];
    const seen2 = /* @__PURE__ */ new Set();
    for (const m of toc.matchAll(/<i>([\s\S]*?)<\/i>|<a\s[^>]*href="([^"]*)"[^>]*>([\s\S]*?)<\/a>/g)) {
      if (m[1] !== void 0) {
        out.push({ name: snippetText(m[1]), articles: [] });
        continue;
      }
      const target = skyupPage(decodeEntities(m[2]));
      const title = snippetText(m[3]);
      if (!target || !title || seen2.has(target.page)) continue;
      seen2.add(target.page);
      if (!out.length) out.push({ name: "", articles: [] });
      out[out.length - 1].articles.push({ slug: target.page, title });
    }
    return out.filter((c) => c.articles.length);
  }
  function splitSkyupSections(html) {
    const out = [];
    const re = /<h1\b[^>]*\bid="([^"]*)"[^>]*>([\s\S]*?)<\/h1>/gi;
    const heads = [...html.matchAll(re)];
    heads.forEach((m, i) => {
      const anchor = safeAnchor(decodeEntities(m[1]));
      if (!anchor) return;
      const from = m.index + m[0].length;
      const to = i + 1 < heads.length ? heads[i + 1].index : html.length;
      out.push({ anchor, title: snippetText(m[2]), html: html.slice(from, to) });
    });
    return out;
  }
  function skyupSections(html) {
    return splitSkyupSections(html).map(({ anchor, title }) => ({ anchor, title }));
  }
  function skyupArticleHtml(html) {
    return sanitizeWikiHtml(stripHighlights(html), SKYUP_SITE);
  }
  function snippetAround(text, query2, size = 160) {
    const i = text.toLocaleLowerCase("pl").indexOf(query2.toLocaleLowerCase("pl"));
    if (i < 0 || text.length <= size) return text.length <= size ? text : `${text.slice(0, size).trimEnd()}…`;
    const from = Math.max(0, i - Math.floor(size / 3));
    const to = Math.min(text.length, from + size);
    return `${from > 0 ? "…" : ""}${text.slice(from, to).trim()}${to < text.length ? "…" : ""}`;
  }
  function parseSkyupSearch(html, query2, where) {
    const clean = stripHighlights(html);
    return splitSkyupSections(clean).filter((s) => !/^wyszukiwanie:/i.test(s.anchor)).map((s) => {
      const text = snippetText(s.html.replace(/<(br|\/p|\/li|\/tr|\/h\d)\b[^>]*>/gi, " $&"));
      const ref = where(s.anchor);
      return { anchor: s.anchor, title: s.title, snippet: snippetAround(text, query2), ...ref ? { slug: ref.slug, article: ref.title } : {} };
    });
  }

  // ../../../../SlashClient/src/main/skyupWiki.ts
  var SKYUP_MIN_SEARCH = 3;
  async function fetchText(url) {
    const res = await netFetch(url, { signal: AbortSignal.timeout(15e3), headers: { Accept: "text/html" } });
    if (!res.ok) {
      console.error(`HTTP ${res.status} ${url}`);
      throw new Error(httpMessage(res.status, url));
    }
    return res.text();
  }
  var query = (q) => fetchText(skyupQueryUrl(q));
  function skyupIndex() {
    return cached("skyup:index", async () => {
      const categories = parseSkyupToc(await fetchText(SKYUP_WIKI));
      if (!categories.length) throw new Error(t("Nie udało się odczytać spisu wiki SkyUp.pl."));
      return categories;
    });
  }
  var articles = async () => (await skyupIndex()).flatMap((c) => c.articles);
  async function skyupArticle(slug) {
    const id = String(slug ?? "").toLowerCase();
    if (!isSkyupSlug(id)) throw new Error(t("Na wiki nie ma takiej strony."));
    return cached(`skyup:page:${id}`, async () => {
      const [raw, list] = await Promise.all([query({ type: "open-page", part: "content", identifier: id }), articles().catch(() => [])]);
      const sections = skyupSections(raw);
      if (!sections.length && !raw.trim()) throw new Error(t("Na wiki nie ma takiej strony."));
      const title = list.find((a) => a.slug === id)?.title ?? sections[0]?.title ?? id;
      return { slug: id, title, url: `${SKYUP_WIKI}/${id}`, html: skyupArticleHtml(raw), sections };
    });
  }
  function sectionIndex() {
    return cached("skyup:sections", async () => {
      const list = await articles();
      const index = {};
      let next = 0;
      let failures = 0;
      const worker = async () => {
        while (next < list.length) {
          const a = list[next++];
          try {
            const toc = await query({ type: "open-page", part: "toc", identifier: a.slug });
            for (const m of toc.matchAll(/href="#([^"]+)"/g)) index[decodeEntities(m[1])] ??= a;
          } catch {
            failures++;
          }
        }
      };
      await Promise.all(Array.from({ length: 4 }, worker));
      if (failures > list.length / 2) throw new Error(t("Nie udało się wczytać wiki SkyUp.pl."));
      return index;
    });
  }
  async function skyupSearch(text) {
    const q = String(text ?? "").trim().replace(/\s+/g, " ").slice(0, 100);
    if (q.length < SKYUP_MIN_SEARCH) return [];
    return cached(`skyup:search:${q.toLocaleLowerCase("pl")}`, async () => {
      const [html, index] = await Promise.all([
        query({ type: "search", part: "content", search: q }),
        sectionIndex().catch(() => ({}))
      ]);
      return parseSkyupSearch(html, q, (anchor) => index[anchor]).slice(0, 40);
    });
  }
  async function skyupGameArticle(slug) {
    const a = await skyupArticle(slug);
    const { blocks, pictures: pictures2 } = gameArticle(a.html);
    rememberGamePictures(pictures2);
    return { slug: a.slug, title: a.title, url: a.url, sections: a.sections, blocks };
  }

  // ../../../../SlashClient/src/shared/slashWiki.ts
  var SLUG = /^[a-z0-9](?:[a-z0-9-]{0,62}[a-z0-9])?$/;
  var isSlashWikiSlug = (s) => typeof s === "string" && SLUG.test(s);
  var ICON = /^fa-[a-z0-9-]{1,60}$/;
  var str = (v, max = 300) => typeof v === "string" ? v.slice(0, max) : "";
  var icon = (v) => typeof v === "string" && ICON.test(v) ? v : "fa-file-lines";
  function serverBase(socialUrl) {
    try {
      const u = new URL(socialUrl.trim());
      return u.protocol === "https:" || u.protocol === "http:" ? u.origin : void 0;
    } catch {
      return void 0;
    }
  }
  function slashWikiLink(href, base, origins = []) {
    let url;
    try {
      url = new URL(href, base);
    } catch {
      return void 0;
    }
    if (url.origin !== new URL(base).origin && !origins.includes(url.origin)) return void 0;
    const m = /^\/(?:en\/)?wiki\/([a-z0-9-]{1,64})\/?$/.exec(url.pathname);
    if (!m || !isSlashWikiSlug(m[1])) return void 0;
    const anchor = url.hash.length > 1 ? decodeHref(url.hash.slice(1)) : void 0;
    return anchor ? { page: m[1], anchor } : { page: m[1] };
  }
  function slashWikiImage(src, base) {
    try {
      const u = new URL(src, base);
      const m = /^\/wiki\/img\/([a-z0-9][a-z0-9_-]{0,80}\.(?:webp|png|jpg))$/.exec(u.pathname);
      return m ? `${base}/wiki/img/${m[1]}` : void 0;
    } catch {
      return void 0;
    }
  }
  function slashWikiSite(base, origins = []) {
    return {
      origin: base,
      page: (href) => slashWikiLink(href, base, origins),
      image: (src) => slashWikiImage(src, base),
      anchors: true
    };
  }
  function cleanIndex(raw) {
    const r = raw && typeof raw === "object" ? raw : {};
    const sections = Array.isArray(r.sections) ? r.sections : [];
    return {
      url: str(r.url, 500),
      sections: sections.slice(0, 50).map((s) => {
        const x = s ?? {};
        return {
          id: str(x.id, 30),
          title: str(x.title, 100),
          icon: icon(x.icon),
          pages: (Array.isArray(x.pages) ? x.pages : []).slice(0, 500).flatMap((p) => {
            const y = p ?? {};
            if (!isSlashWikiSlug(y.slug)) return [];
            return [{
              slug: y.slug,
              title: str(y.title, 200) || y.slug,
              description: str(y.description),
              icon: icon(y.icon),
              order: Number(y.order) || 0,
              headings: (Array.isArray(y.headings) ? y.headings : []).slice(0, 100).map((h) => str(h, 200)).filter(Boolean)
            }];
          })
        };
      }).filter((s) => s.pages.length)
    };
  }
  function cleanArticle(raw, base) {
    const r = raw && typeof raw === "object" ? raw : {};
    if (!isSlashWikiSlug(r.slug)) throw new Error("bad page");
    const ref = (v) => {
      const x = v ?? {};
      return v && isSlashWikiSlug(x.slug) ? { slug: x.slug, title: str(x.title, 200) || x.slug } : null;
    };
    let origins = [];
    try {
      origins = [new URL(str(r.url, 500)).origin];
    } catch {
    }
    const sec = r.section ?? {};
    const html = str(r.html, 2e6).replace(/<section id="([\w-]{1,60})"><h2>/g, '<section><h2 id="$1">');
    return {
      slug: r.slug,
      title: str(r.title, 200) || r.slug,
      description: str(r.description),
      icon: icon(r.icon),
      section: { id: str(sec.id, 30), title: str(sec.title, 100) },
      url: str(r.url, 500),
      html: sanitizeWikiHtml(html, slashWikiSite(base, origins)),
      toc: (Array.isArray(r.toc) ? r.toc : []).slice(0, 100).flatMap((e) => {
        const x = e ?? {};
        return typeof x.id === "string" && /^[\w-]{1,60}$/.test(x.id) ? [{ anchor: x.id, title: str(x.text, 200) }] : [];
      }),
      prev: ref(r.prev),
      next: ref(r.next)
    };
  }
  var foldText = (s) => s.toLocaleLowerCase("pl").replace(/ł/g, "l").normalize("NFD").replace(/[̀-ͯ]/g, "");
  function searchSlashWiki(index, q) {
    const words = foldText(q).split(/\s+/).filter(Boolean).slice(0, 8);
    if (!words.length) return [];
    return index.sections.flatMap((s) => s.pages).map((p) => {
      const title = foldText(p.title);
      const desc = foldText(p.description);
      const heads = foldText(p.headings.join(" "));
      let score = 0;
      for (const w of words) {
        const one = (title.includes(w) ? 10 : 0) + (desc.includes(w) ? 4 : 0) + (heads.includes(w) ? 2 : 0) + (p.slug.includes(w) ? 1 : 0);
        if (!one) return { p, score: 0 };
        score += one;
      }
      return { p, score };
    }).filter((x) => x.score > 0).sort((a, b) => b.score - a.score).map((x) => x.p);
  }

  // ../../../../SlashClient/src/main/slashWiki.ts
  var TTL2 = 5 * 60 * 1e3;
  var MAX_PICTURE = 4 * 1024 * 1024;
  var memory2 = /* @__PURE__ */ new Map();
  var NoWikiError = class extends Error {
  };
  async function getJson(url) {
    const res = await netFetch(url, { signal: AbortSignal.timeout(15e3), headers: { Accept: "application/json" } });
    if (res.status === 404 || res.status === 503) {
      const body = await res.json().catch(() => ({}));
      if (res.status === 503 && body.error !== "feature_disabled") throw new Error(httpMessage(res.status, url));
      throw new NoWikiError(res.status === 404 ? "not_found" : "feature_disabled");
    }
    if (!res.ok) throw new Error(httpMessage(res.status, url));
    return res.json();
  }
  async function cached2(key, load) {
    const kept = memory2.get(key);
    if (kept && Date.now() - kept.at < TTL2) return kept.value;
    try {
      const value = await load();
      memory2.set(key, { at: Date.now(), value });
      if (memory2.size > 200) memory2.delete(memory2.keys().next().value);
      return value;
    } catch (err) {
      if (kept && !(err instanceof NoWikiError)) return kept.value;
      throw err;
    }
  }
  var langOf = (lang) => lang === "en" ? "en" : "pl";
  async function slashWikiIndex(socialUrl, lang) {
    const base = serverBase(socialUrl);
    if (!base) return null;
    const l = langOf(lang);
    try {
      return await cached2(`index:${base}:${l}`, async () => cleanIndex(await getJson(`${base}/v1/wiki?lang=${l}`)));
    } catch (err) {
      if (err instanceof NoWikiError) return null;
      throw err;
    }
  }

  // <stdin>
  async function slashArticle(server, slug, lang) {
    const base = serverBase(server);
    if (!base || !isSlashWikiSlug(slug)) throw new Error(core.t("Na wiki nie ma takiej strony.", "The wiki has no such page."));
    const a = cleanArticle(await fetchJson(base + "/v1/wiki/" + slug + "?lang=" + (lang === "en" ? "en" : "pl")), base), { blocks, pictures: pictures2 } = gameArticle(a.html);
    rememberGamePictures(pictures2);
    return { title: a.title, url: a.url, blocks };
  }
  var seen = (o) => Array.isArray(o) ? o.filter((x) => !(x?.img && /\.svg(\/revision\/latest)?(\?|$)/i.test(pictureOf(x.img.id)))).map(seen) : o && typeof o === "object" ? Object.fromEntries(Object.entries(o).map(([k, v]) => [k, seen(v)])) : o;
  core.more({
    mcSearch: (lang, q) => mcWikiSearch(mcWikiLang(lang), q),
    mcArticle: async (lang, title) => seen(await mcWikiArticle(mcWikiLang(lang), title)),
    mcLookup: (lang, id, name) => mcWikiLookup(mcWikiLang(lang), id, name),
    skyupIndex,
    skyupSearch,
    skyupArticle: async (slug) => seen(await skyupGameArticle(slug)),
    slashIndex: async (server, lang) => (await slashWikiIndex(server, lang))?.sections ?? [],
    slashSearch: async (server, lang, q) => {
      const index = await slashWikiIndex(server, lang);
      return index ? searchSlashWiki(index, q) : [];
    },
    slashArticle: async (...a) => seen(await slashArticle(...a)),
    wikiPicture: async (id) => pictureOf(id)
  });
})();
