// Our mod for every game it was built for, ready for the app: node tools/hud.mjs <folder with slashclient-hud-*.jar> <where to put hud.zip and hud.json>
// The builds differ in few files, so each one is in hud.zip once, under its hash; hud.json says what each build is made of (App/OurMod.swift).
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';

const [mods, out] = process.argv.slice(2).map((p) => path.resolve(p)), work = fs.mkdtempSync(path.join(os.tmpdir(), 'hud-')), all = path.join(work, 'all');
const jar = process.env.JAVA_HOME ? path.join(process.env.JAVA_HOME, 'bin/jar') : 'jar';
fs.mkdirSync(all);

/** "[26.2,26.3)" of a mods.toml as the app reads versions: ">=26.2 <26.3" */
function range(text) {
  const one = /^\[([\d.]+)\]$/.exec(text), two = /^\[([\d.]+),([\d.]*)([)\]])$/.exec(text);
  if (one) return `~${one[1]}`;
  if (!two) throw new Error(`versions of the game "${text}"`);
  return `>=${two[1]}` + (two[2] ? ` ${two[3] === ']' ? '<=' : '<'}${two[2]}` : '');
}
/** NeoForge's numbers follow the game: "[21.7.25-beta,21.9)" is 1.21.7 up to 1.21.9, "[26.1.0.19-beta,26.2)" is 26.1 up to 26.2 */
function neoGame(text) {
  const [, from, to] = /^\[([\d.]+)(?:-\w+)?,([\d.]+)\)$/.exec(text) ?? [];
  if (!from) throw new Error(`versions of NeoForge "${text}"`);
  const game = (v) => { const [a, b, c = '0'] = v.split('.'); return (+a < 26 ? `1.${a}.${b}` : `${a}.${b}.${c}`).replace(/\.0$/, ''); };
  return `[${game(from)},${game(to)})`;
}

// every "<hash> <path>" there is; a build lists their numbers
const builds = {}, files = new Map();
const number = (line) => files.get(line) ?? files.set(line, files.size).get(line);
for (const f of fs.readdirSync(mods).sort()) {
  const [, , loader = 'fabric', version] = /^slashclient-hud-((neoforge|forge)-)?([\d.]+)\.jar$/.exec(f) ?? [];
  if (!version) continue;
  const dir = path.join(work, f);
  fs.mkdirSync(dir);
  execFileSync(jar, ['xf', path.join(mods, f)], { cwd: dir });
  const read = (name) => fs.readFileSync(path.join(dir, name), 'utf8');
  const parts = fs.readdirSync(dir, { recursive: true, withFileTypes: true }).filter((e) => e.isFile()).map((e) => {
    const file = path.join(e.parentPath, e.name), sha = crypto.createHash('sha1').update(fs.readFileSync(file)).digest('hex');
    if (!fs.existsSync(path.join(all, sha))) fs.copyFileSync(file, path.join(all, sha));
    return `${sha} ${path.relative(dir, file).replaceAll('\\', '/')}`;
  });
  // Java looks for the manifest only at the start of a jar
  parts.sort((a, b) => b.endsWith(' META-INF/MANIFEST.MF') - a.endsWith(' META-INF/MANIFEST.MF'));
  let about;
  if (loader === 'fabric') {
    const { depends } = JSON.parse(read('fabric.mod.json'));
    // it says 1.21.9 too, but Fabric API for that one has no WorldRenderEvents and the game stops at the start
    about = { game: depends.minecraft.replace('>=1.21.9 ', '>=1.21.10 '), loader: depends.fabricloader.replace(/^>=/, '') };
  } else {
    const toml = read(['META-INF/neoforge.mods.toml', 'META-INF/mods.toml'].find((n) => fs.existsSync(path.join(dir, n))));
    const asks = (id) => toml.split('[[').filter((b) => b.startsWith('dependencies.')).find((b) => new RegExp(`modId\\s*=\\s*"${id}"`).test(b))?.match(/versionRange\s*=\s*"([^"]+)"/)[1];
    about = { game: range(asks('minecraft') ?? neoGame(asks('neoforge'))), loader: /^\[([^,)\]]+)/.exec(asks(loader))[1] };
  }
  (builds[loader] ??= {})[version] = { ...about, parts: parts.map(number) };
  console.log(loader, version, about.game, 'from', about.loader, parts.length, 'files');
}
if (!builds.fabric) throw new Error(`no slashclient-hud-<version>.jar in ${mods}`);
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'hud.json'), JSON.stringify({ files: [...files.keys()], builds }));
execFileSync(jar, ['cfM', path.join(out, 'hud.zip'), '-C', all, '.']);
console.log('hud.zip', (fs.statSync(path.join(out, 'hud.zip')).size / 2 ** 20).toFixed(1), 'MB');
fs.rmSync(work, { recursive: true });
