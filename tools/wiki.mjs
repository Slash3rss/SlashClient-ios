// Makes core/wiki.js: the wikis of the launcher for a PC (SlashClient repository, src/main and src/shared), for iOS's own JavaScript
// engine. Run it after they change there: node tools/wiki.mjs <SlashClient>
import { createRequire } from 'node:module';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const pc = resolve(process.argv[2]), here = dirname(fileURLToPath(import.meta.url)), phone = join(here, 'wiki-phone.js');
const { build } = createRequire(join(pc, 'package.json'))('esbuild');

const entry = `
import { mcWikiSearch, mcWikiArticle, mcWikiLookup } from './src/main/mcWiki';
import { skyupIndex, skyupGameArticle, skyupSearch } from './src/main/skyupWiki';
import { slashWikiIndex } from './src/main/slashWiki';
import { cleanArticle, isSlashWikiSlug, searchSlashWiki, serverBase } from './src/shared/slashWiki';
import { mcWikiLang } from './src/shared/mcWikiGame';
import { gameArticle } from './src/shared/skyupWikiGame';
import { fetchJson, pictureOf, rememberGamePictures } from './src/main/gamePictures';

/** The server's own wiki as the same blocks. */
async function slashArticle(server, slug, lang) {
  const base = serverBase(server);
  if (!base || !isSlashWikiSlug(slug)) throw new Error(core.t('Na wiki nie ma takiej strony.', 'The wiki has no such page.'));
  const a = cleanArticle(await fetchJson(base + '/v1/wiki/' + slug + '?lang=' + (lang === 'en' ? 'en' : 'pl')), base), { blocks, pictures } = gameArticle(a.html);
  rememberGamePictures(pictures);
  return { title: a.title, url: a.url, blocks };
}

/** Without drawings that iOS cannot read (SVG), as on Android. */
const seen = (o) => Array.isArray(o) ? o.filter((x) => !(x?.img && /\\.svg(\\/revision\\/latest)?(\\?|$)/i.test(pictureOf(x.img.id)))).map(seen)
  : o && typeof o === 'object' ? Object.fromEntries(Object.entries(o).map(([k, v]) => [k, seen(v)])) : o;

core.more({
  mcSearch: (lang, q) => mcWikiSearch(mcWikiLang(lang), q),
  mcArticle: async (lang, title) => seen(await mcWikiArticle(mcWikiLang(lang), title)),
  mcLookup: (lang, id, name) => mcWikiLookup(mcWikiLang(lang), id, name),
  skyupIndex, skyupSearch, skyupArticle: async (slug) => seen(await skyupGameArticle(slug)),
  slashIndex: async (server, lang) => (await slashWikiIndex(server, lang))?.sections ?? [],
  slashSearch: async (server, lang, q) => { const index = await slashWikiIndex(server, lang); return index ? searchSlashWiki(index, q) : []; },
  slashArticle: async (...a) => seen(await slashArticle(...a)),
  wikiPicture: async (id) => pictureOf(id),
});`;

await build({
  stdin: { contents: entry, resolveDir: pc, loader: 'ts' },
  bundle: true, format: 'iife', target: 'es2022', charset: 'utf8', legalComments: 'none', outfile: join(here, '../core/wiki.js'),
  banner: { js: '// Made by tools/wiki.mjs from the SlashClient repository: do not edit here.' },
  // the classes this engine does not have
  inject: [phone],
  plugins: [{
    name: 'phone',
    setup(b) { b.onResolve({ filter: /^(node:.*|\.\/(download|gamePictures|paths)|\.\.\/shared\/i18n|\.\/src\/main\/gamePictures)$/ }, () => ({ path: phone })); },
  }],
});
