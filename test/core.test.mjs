// node --test   (LIVE=1: also asks Mojang and Fabric, and downloads the plan's files to check their hashes)
import test from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import vm from 'node:vm';

const [source, wiki] = ['core', 'wiki'].map((f) => fs.readFileSync(new URL(`../core/${f}.js`, import.meta.url), 'utf8'));

/** The core in a bare engine, as on an iPhone: no fetch, URL or timers. `answer(request)` plays the internet. */
function load(answer) {
  const context = vm.createContext({
    hostHttp: (request, done) => Promise.resolve(answer(JSON.parse(request))).then(({ status = 200, body = '' }) => done(status, typeof body === 'string' ? body : JSON.stringify(body))),
  });
  vm.runInContext(source, context);
  vm.runInContext(wiki, context);
  return (name, ...args) => new Promise((ok, fail) => context.core.run(name, args, (r) => ok(JSON.parse(r)), (m) => fail(new Error(m))));
}

const SHA = 'a'.repeat(40);
const internet = (change = {}) => ({ url }) => {
  const pages = {
    'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json': { versions: [{ id: '26.3', url: 'https://x/26.3.json' }] },
    'https://x/26.3.json': {
      downloads: { client: { url: 'https://x/client.jar', sha1: SHA, size: 1 } }, assetIndex: { id: '34', url: 'https://x/34.json', sha1: SHA, size: 2 },
      libraries: [
        ['org.lwjgl:lwjgl:3.4.3'], ['org.lwjgl:lwjgl:3.4.3:natives-macos-arm64', 'osx'], ['io.netty:kqueue:4:osx-aarch_64', 'osx'],
        ['ca.weblite:java-objc-bridge:1.1', 'osx'], ['com.example:only-windows:1', 'windows'], ['org.ow2.asm:asm:1'],
      ].map(([name, os]) => ({ name, rules: os && [{ action: 'allow', os: { name: os } }], downloads: { artifact: { path: `${name.replaceAll(':', '/')}.jar`, url: 'https://x/l.jar', sha1: SHA, size: 3 } } })),
    },
    'https://meta.fabricmc.net/v2/versions/loader/26.3/0.20.1/profile/json': {
      mainClass: 'Knot',
      libraries: [{ name: 'org.ow2.asm:asm:9.10.1', url: 'https://maven.fabricmc.net/', sha1: SHA, size: 4 }, { name: 'net.fabricmc:fabric-loader:0.20.1', url: 'https://maven.fabricmc.net/' }],
    },
    ...change,
  };
  return url.endsWith('.sha1') ? { body: `${'b'.repeat(40)}\n` } : pages[url] ? { body: pages[url] } : { status: 404 };
};

test('plan: libraries for macOS without native parts, one copy of each, every file with a hash', async () => {
  const { index, files, launch } = await load(internet())('plan', '26.3');
  assert.equal(index, 'assets/indexes/34.json');
  assert.deepEqual(files.map((f) => f.path), [
    'versions/26.3/client.jar', 'assets/indexes/34.json', 'libraries/org.lwjgl/lwjgl/3.4.3.jar',
    'libraries/org/ow2/asm/asm/9.10.1/asm-9.10.1.jar', 'libraries/net/fabricmc/fabric-loader/0.20.1/fabric-loader-0.20.1.jar', 'mods/fabric-api-0.170.0+26.3.jar',
  ]);
  assert.ok(files.every((f) => /^[ab]{40}$/.test(f.sha1)));
  assert.equal(launch.main, 'Knot');
  assert.equal(launch.assets, '34');
  assert.deepEqual(launch.classpath, files.map((f) => f.path).filter((p) => /^(versions|libraries)\//.test(p)));
});

test('versions: all of them, snapshots too; each with its own Fabric API, or none, or no Fabric at all', async () => {
  const list = (...ids) => ({ versions: ids.map((id) => ({ id, url: `https://x/${id}.json` })) }), manifest = 'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json';
  const game = (lwjgl, java = 25) => ({ mainClass: 'Main', javaVersion: { majorVersion: java }, downloads: { client: { url: 'https://x/c.jar', sha1: SHA, size: 1 } }, assetIndex: { id: '34', url: 'https://x/34.json', sha1: SHA, size: 2 },
    libraries: [{ name: `org.lwjgl:lwjgl:${lwjgl}`, downloads: { artifact: { path: 'l.jar', url: 'https://x/l.jar', sha1: SHA, size: 3 } } }] });
  const fabric = { mainClass: 'Knot', libraries: [] }, at = (v) => `https://meta.fabricmc.net/v2/versions/loader/${v}/0.20.1/profile/json`;
  const api = (v) => `https://api.modrinth.com/v2/project/P7dR8mSH/version?game_versions=${encodeURIComponent(JSON.stringify([v]))}&loaders=${encodeURIComponent('["fabric"]')}`;
  const web = internet({ [manifest]: list('27.1-snapshot-1', '26.4-pre-3', '26.4-rc-2', '26.3', '26.3-snapshot-10', '26.3-snapshot-9', '26.2'), 'https://x/27.1-snapshot-1.json': game('3.5.0'),
    'https://x/26.4-pre-3.json': game('3.4.3-mojang'), 'https://x/26.4-rc-2.json': game('3.4.3'), [at('26.4-pre-3')]: fabric, [at('26.4-rc-2')]: fabric, [at('27.1-snapshot-1')]: fabric,
    [api('26.4-pre-3')]: [{ version_number: '0.168.1+26.4', files: [{ primary: true, url: 'https://x/api.jar', hashes: { sha1: SHA }, size: 9 }] }], [api('26.4-rc-2')]: [], [api('27.1-snapshot-1')]: [] });
  const run = load(web), mods = async (...a) => (await run('plan', ...a)).files.map((f) => f.path).filter((p) => p.startsWith('mods/'));
  assert.deepEqual(await run('versions'), ['27.1-snapshot-1', '26.4-pre-3', '26.4-rc-2', '26.3', '26.3-snapshot-10', '26.3-snapshot-9', '26.2']);
  assert.deepEqual(await mods('26.4-pre-3'), ['mods/fabric-api-0.168.1+26.4.jar']);
  assert.deepEqual(await mods('26.4-rc-2'), []);
  const plain = await run('plan', '26.4-pre-3', 'plain');
  assert.deepEqual([plain.launch.main, plain.launch.classpath], ['Main', ['versions/26.4-pre-3/client.jar', 'libraries/l.jar']]);
  await assert.rejects(run('plan', '27.1-snapshot-1'), /nowszej wersji tej aplikacji/);
  // without a connection: the list from the last time
  assert.deepEqual(await load(() => ({ status: 0 }))('versions', '["26.5"]'), ['26.5']);
  // a profile without mods is a pack without a loader; one for Forge is not that
  const { index } = await run('savedPack', 'x', '26.3', '[]', 'plain');
  assert.equal((await run('pack', index)).loader, 'plain');
  const forge = await run('pack', JSON.stringify({ manifestType: 'minecraftModpack', minecraft: { version: '26.3', modLoaders: [{ id: 'neoforge-26.3.0.7', primary: true }] }, files: [] }));
  assert.deepEqual([forge.loader, forge.loaderVersion], ['neoforge', '26.3.0.7']);
  const mod = JSON.stringify([{ file: 'a.jar', own: '{"id":"a","version":"1","depends":{"minecraft":">=26.4-beta.2"}}', inside: [] }]);
  assert.deepEqual([(await run('modcheck', mod, '26.4-pre-3')).length, (await run('modcheck', mod, '26.4-pre-1')).length], [0, 1]);
});

test('older games: libraries that work here, their own way to start, and the log that cannot run foreign code', async () => {
  const manifest = 'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json', lib = (name) => ({ name, downloads: { artifact: { path: `${name.replaceAll(':', '/')}.jar`, url: 'https://x/l.jar', sha1: SHA, size: 3 } } });
  const game = (libraries, more) => ({ mainClass: 'Main', downloads: { client: { url: 'https://x/c.jar', sha1: SHA, size: 1 } }, assetIndex: { id: 'a', url: 'https://x/a.json', sha1: SHA, size: 2 }, libraries: libraries.map(lib), ...more });
  const ids = ['26.2', '1.20.1', '1.16.5', '1.8.9', '15w14a', '1.0'];
  const run = load(internet({ [manifest]: { versions: ids.map((id) => ({ id, url: `https://x/${id}.json` })) },
    'https://x/26.2.json': game(['org.lwjgl:lwjgl:3.4.1', 'org.lwjgl:lwjgl-glfw:3.4.1', 'org.lwjgl:lwjgl-vulkan:3.4.1']),
    'https://x/1.16.5.json': game(['org.lwjgl:lwjgl:3.2.2', 'org.lwjgl:lwjgl-glfw:3.2.2', 'net.java.dev.jna:jna:4.4.0', 'org.apache.logging.log4j:log4j-core:2.8.1'], { logging: { client: { file: { id: 'log.xml', url: 'https://x/log.xml', sha1: SHA, size: 4 } } } }),
    'https://x/1.0.json': game(['org.lwjgl.lwjgl:lwjgl:2.9.0'], { mainClass: 'net.minecraft.launchwrapper.Launch', assetIndex: { id: 'pre-1.6', url: 'https://x/a.json', sha1: SHA, size: 2 }, minecraftArguments: '${auth_player_name} ${auth_session}' }) }));
  const latest = await run('plan', '26.2', 'plain');
  assert.deepEqual([latest.launch.natives, latest.launch.glfw, latest.launch.game], ['341', true, ['--graphicsBackend', 'vulkan']]);
  const middle = await run('plan', '1.16.5', 'plain'), has = (p, name) => p.launch.classpath.some((f) => f.endsWith(name));
  assert.deepEqual([middle.launch.natives, middle.launch.log, middle.launch.game], ['333', 'assets/log_configs/log.xml', []]);
  for (const name of ['lwjgl-3.3.3.jar', 'lwjgl-glfw-3.3.3.jar', 'jna-5.17.0.jar', 'jna-platform-5.17.0.jar']) assert.ok(has(middle, name), name);
  assert.ok(!has(middle, '3.2.2.jar') && !has(middle, '4.4.0.jar'));
  const first = await run('plan', '1.0');
  assert.deepEqual([first.launch.main, first.launch.lwjgl2, first.launch.named, first.launch.session], ['pl.slashclient.boot.AppletGame', true, 'resources', true]);
  assert.ok(!has(first, 'lwjgl-2.9.0.jar') && has(first, 'lwjgl-opengl-3.3.3.jar') && !first.files.some((f) => f.path.startsWith('mods/')));
  await assert.rejects(run('installer', '1.16.5', 'forge-'), /Forge nie działa z Minecraftem 1\.16\.5/);
});

test('NeoForge: its files, the steps of its installer and its options for Java', async () => {
  const path = (name) => { const [g, a, v] = name.split(':'); return `${g.replaceAll('.', '/')}/${a}/${v}/${a}-${v}.jar`; };
  const lib = (name, url = `https://n/${path(name)}`) => ({ name, downloads: { artifact: { path: path(name), url, sha1: SHA, size: 3 } } });
  const run = load(internet({ 'https://x/26.3.json': { downloads: { client: { url: 'https://x/c.jar', sha1: SHA, size: 1 } }, assetIndex: { id: 'a', url: 'https://x/a.json', sha1: SHA, size: 2 }, libraries: [lib('org.ow2.asm:asm:9.8')] },
    'https://maven.neoforged.net/api/maven/versions/releases/net/neoforged/neoforge': { versions: ['21.4.1', '26.3.0.7', '26.3.0.10', '26.3.0.11-beta'] } }));
  assert.deepEqual(await run('loaders', '26.3', 'neoforge-'), ['26.3.0.11-beta', '26.3.0.10', '26.3.0.7']);
  const made = await run('installer', '26.3', 'neoforge-');
  assert.deepEqual([made.number, made.path], ['26.3.0.10', 'loaders/neoforge-26.3-26.3.0.10.jar']);
  const about = { mainClass: 'Boot', libraries: [lib('org.ow2.asm:asm:9.9'), lib('net.neoforged:neoforge:1', '')], arguments: { game: ['--fml.x', '1'], jvm: ['-DignoreList=a,${version_name}.jar', '-p', '${library_directory}/a.jar${classpath_separator}${library_directory}/b.jar', '--add-opens', 'java.base/x=y', '-Dn=${natives_directory}'] } };
  const steps = { libraries: [lib('t:tool:1')], data: { OUT: { client: '[a.b:c:1:client]' }, BIN: { client: '/data/client.lzma' }, SHA: { client: "'abc'" } },
    processors: [{ jar: 't:tool:1', classpath: ['org.ow2.asm:asm:9.9'], args: ['--in', '{MINECRAFT_JAR}', '--out', '{OUT}', '--with', '{BIN}', '--zip', '[z:z:1@zip]', '{SHA}'] }, { jar: 't:tool:1', classpath: [], args: [], sides: ['server'] }] };
  const { launch, files } = await run('plan', '26.3', 'neoforge-26.3.0.10', JSON.stringify(about), JSON.stringify(steps));
  assert.equal(launch.main, 'Boot');
  assert.deepEqual(launch.steps, [['${slash}/libraries/t/tool/1/tool-1.jar:${slash}/libraries/org/ow2/asm/asm/9.9/asm-9.9.jar', '--in', '${slash}/versions/26.3/client.jar', '--out', '${slash}/libraries/a/b/c/1/c-1-client.jar',
    '--with', '${slash}/loaders/neoforge-26.3-26.3.0.10/data/client.lzma', '--zip', '${slash}/libraries/z/z/1/z-1.zip', 'abc']]);
  assert.deepEqual(launch.unpack.map((u) => u.name), ['maven/net/neoforged/neoforge/1/neoforge-1.jar', 'data/client.lzma']);
  assert.deepEqual(launch.java.slice(0, 3), ['-DignoreList=a,client.jar,boot.jar', '--module-path=${slash}/libraries/a.jar:${slash}/libraries/b.jar', '--add-opens=java.base/x=y']);
  assert.ok(!launch.java.some((w) => w.includes('natives_directory')));
  assert.ok(launch.game.includes('--fml.x') && files.some((f) => f.path.endsWith('tool-1.jar')));
  // the loader's own library wins over the game's
  assert.deepEqual(launch.classpath.filter((p) => p.includes('/asm/')), ['libraries/org/ow2/asm/asm/9.9/asm-9.9.jar']);
});

test('options: the first start gets ours, later the player\'s stay and only the graphics are put right', async () => {
  const run = load(internet());
  const first = await run('options', '');
  assert.match(first, /^onboardAccessibility:false$/m);
  assert.match(first, /^lang:pl_pl$/m);
  const later = await run('options', 'version:4900\r\nmaxFps:120\r\npreferredGraphicsBackend:"opengl"\r\nkey_key.attack:key.mouse.left\r\n');
  assert.equal(later, 'version:4900\nmaxFps:120\nkey_key.attack:key.mouse.left\nrenderDistance:8\nonboardAccessibility:false\ntutorialStep:none\nlang:pl_pl\npreferredGraphicsBackend:"vulkan"\nstartedCleanly:true\n');
});

test('weak: a mode for slower phones, and the player\'s own settings back after it', async () => {
  const run = load(() => ({})), mine = 'renderDistance:14\nkey_key.attack:key.mouse.left\n';
  const off = await run('weak', mine, '', '');
  assert.equal(off.text, mine);
  const light = await run('weak', mine, '', 'light');
  assert.match(light.text, /^renderDistance:8$/m);
  assert.match(light.text, /^key_key.attack:key.mouse.left$/m);
  // changed in the game afterwards: stays while the mode does
  const changed = light.text.replace('renderDistance:8', 'renderDistance:10');
  assert.deepEqual(await run('weak', changed, light.state, 'light'), { text: changed, state: light.state });
  const lighter = await run('weak', changed, light.state, 'lighter');
  assert.match(lighter.text, /^renderDistance:6$/m);
  assert.equal((await run('weak', lighter.text, lighter.state, '')).text, mine);
  const lent = await run('weak', mine, '', 'benchmark');
  assert.match(lent.text, /^maxFps:260$/m);
  assert.equal((await run('weak', lent.text, lent.state, '')).text, mine);
});

test('move: which mods get a file for another version', async () => {
  const v = (id, games, name = `${id}.jar`) => ({ id, project_id: id, version_type: 'release', game_versions: games, files: [{ filename: name, url: `https://x/${name}`, primary: true, hashes: { sha1: SHA } }] });
  const run = load(({ url, body }) => {
    const b = JSON.parse(body);
    if (url.endsWith('/version_files')) return { body: { a: v('A', ['26.3']), b: v('B', ['26.3', '26.4.1']), c: v('C', ['26.3']), d: v('D', ['26.3']) } };
    return { body: b.version_types.length === 1 ? { a: v('A2', ['26.4.1']) } : { c: v('C2', ['26.4.1']) } };
  });
  const m = await run('move', JSON.stringify(['a', 'b', 'c', 'd', 'e']), '26.4.1');
  assert.deepEqual(m.ready.map((r) => [r.replaces, r.project]), [['a', 'A2'], ['c', 'C2']]);
  assert.deepEqual([m.fine, m.missing, m.unknown], [['b'], ['d'], ['e']]);
});

test('a chosen Fabric: its files, and why a too old one does not start', async () => {
  const old = 'https://meta.fabricmc.net/v2/versions/loader/26.3';
  const run = load(internet({ [old]: [{ loader: { version: '0.20.1' } }, { loader: { version: '../x' } }, { loader: { version: '0.19.0' } }],
    [`${old}/0.19.0/profile/json`]: { mainClass: 'Old', libraries: [{ name: 'net.fabricmc:fabric-loader:0.19.0', url: 'https://maven.fabricmc.net/' }] } }));
  assert.deepEqual(await run('loaders', '26.3'), ['0.20.1', '0.19.0']);
  assert.equal((await run('plan', '26.3', '0.19.0')).launch.main, 'Old');
  const log = "\t - Mod 'Lithium' (lithium) 0.26.6+mc26.3 requires version 0.19.5 or later of mod 'Fabric Loader' (fabricloader), but only the wrong version is present: 0.19.0!\nException in thread \"main\"";
  assert.match(await run('ended', log), /Lithium/);
  assert.match(await run('ended', log, '0.19.0'), /Domyślna|Default/);
});

test('Quilt: its own list, the newest finished version, and words when a game has none', async () => {
  const at = 'https://meta.quiltmc.org/v3/versions/loader/', one = (v) => ({ loader: { version: v } }), list = ['0.20.0-beta.9', '0.30.1', '0.31.0-beta.2', '0.30.2', '0.20.0'].map(one);
  const quilt = { mainClass: 'Quilt', libraries: [{ name: 'org.quiltmc:quilt-loader:0.30.2', url: 'https://maven.quiltmc.org/repository/release/' }] };
  const known = internet({ [`${at}26.3`]: list, [`${at}26.3/0.30.2/profile/json`]: quilt });
  const run = load((rq) => (rq.url.includes('/0.30.1/profile') ? { status: 404 } : known(rq)));
  assert.deepEqual(await run('loaders', '26.3', 'quilt-'), ['0.31.0-beta.2', '0.30.2', '0.30.1', '0.20.0', '0.20.0-beta.9']);
  const { launch, files } = await run('plan', '26.3', 'quilt-');
  assert.equal(launch.main, 'Quilt');
  assert.ok(launch.classpath.some((p) => p.endsWith('quilt-loader-0.30.2.jar')) && !launch.classpath.some((p) => p.includes('fabric-loader')));
  assert.ok(files.some((f) => f.path.startsWith('mods/fabric-api-')));
  await assert.rejects(run('plan', '26.3', 'quilt-0.30.1'), /Quilt nie ma/);
  const log = 'Mod x requires version 0.19.3 or later of fabricloader, but only wrong versions are present\nException in thread';
  assert.match(await run('ended', log, 'quilt-0.20.0'), /nowszego Quilta/);
  const { index } = await run('savedPack', 'x', '26.3', '[]', 'quilt-');
  assert.equal(JSON.parse(index).dependencies['quilt-loader'], '0.30.2');
  assert.equal((await run('pack', index)).loader, 'quilt');
});

test('modcheck: versions with something after a dash', async () => {
  const run = load(() => ({}));
  const works = async (have, range) => !(await run('modcheck', JSON.stringify([
    { file: 'a.jar', own: JSON.stringify({ id: 'a', version: '1', depends: { b: range } }), inside: [] },
    { file: 'b.jar', own: JSON.stringify({ id: 'b', version: have }), inside: [] }]), '26.3')).length;
  for (const [have, range, yes] of [['26.3-6.9.1', '<=26.3-6.8.6', false], ['26.3-6.10.0', '>26.3-6.9.1', true], ['1.0-rc1', '<1.0-rc2', true], ['26.1-rc1', '>=26.1', false], ['26.1-rc1', '>=26.1-', true]]) assert.equal(await works(have, range), yes, `${have} ${range}`);
});

test('modcheck: missing, double and unfit mods, and silence where nothing is wrong', async () => {
  const run = load(() => ({}));
  const jar = (file, own, inside = []) => ({ file, own: JSON.stringify(own), inside: inside.map((i) => JSON.stringify(i)) });
  const check = (...mods) => run('modcheck', JSON.stringify(mods), '26.3');
  const sodium = jar('sodium.jar', { id: 'sodium', name: 'Sodium', version: '0.9.4+mc26.3', depends: { minecraft: ['>=26.3 <26.4'], 'fabric-rendering-v1': '*', fabricloader: '>=0.20' } }, [{ id: 'packed', version: '1.2' }]);
  assert.deepEqual(await check(sodium, jar('a.jar', { id: 'a', version: '1', depends: { packed: '~1.2', sodium: '0.9.x' } })), []);
  const bad = await check(sodium, jar('b.jar', { id: 'b', name: 'B', version: '1', depends: { minecraft: '~1.21.1', lib: '*', sodium: '>=1.0' }, breaks: { sodium: '<1' } }), jar('c.jar', { id: 'c', version: '1', depends: { lib: '*' } }), jar('c2.jar', { id: 'c', version: '2' }));
  assert.deepEqual(bad.map((o) => o.missing).filter(Boolean), ['lib']);
  assert.deepEqual(bad.map((o) => o.stops), [true, true, true, true, false]);
  for (const words of ['dwa razy: c.jar, c2.jar', 'Minecraftem 26.3', 'razem z „Sodium”', 'w wersji >=1.0']) assert.ok(bad.some((o) => o.text.includes(words)), words);
  const [off] = await run('modcheck', JSON.stringify([{ file: 'a.jar', own: '{"id":"a","version":"1","depends":{"b":"*"}}', inside: [] }]), '26.3', '["b"]');
  assert.equal(off.missing, 'b');
  assert.match(off.text, /wyłączony|switched off/);
  assert.deepEqual(await run('modcheck', JSON.stringify([{ file: 'x.jar', own: '{ "id": broken', inside: [] }]), '26.3'), []);
});

test('hud: modules leave the camera, what the player moved stays, a broken file is left to the mod', async () => {
  const run = load(internet());
  const first = JSON.parse(await run('hud', '', '38')).modules;
  assert.deepEqual(first.fps, { scale: 1, enabled: true, ax: 0, ay: 0, dx: 40, dy: 2 });
  assert.equal(first.keystrokes.enabled, false);
  const later = JSON.parse(await run('hud', JSON.stringify({ theme: 'x', modules: { fps: { enabled: true, ax: 0.5, ay: 0, dx: 0, dy: 9 }, coords: { enabled: true, ax: 0, ay: 0, dx: 2, dy: 47, scale: 2 } } }), '38'));
  assert.equal(later.theme, 'x');
  assert.equal(later.modules.fps.dx, 0);
  assert.deepEqual([later.modules.coords.dx, later.modules.coords.scale], [40, 2]);
  assert.equal(await run('hud', '{"modules": {', '38'), '{"modules": {');
});

test('ended: why the game closed, and nothing when the player closed it', async () => {
  const ended = (log) => load(internet())('ended', log);
  assert.equal(await ended('Setting user\nStopping!\n'), '');
  assert.match(await ended("Stopping!\n---- Minecraft Crash Report ----\njava.lang.OutOfMemoryError: Java heap space"), /zabrakło pamięci/);
  assert.match(await ended('the player leaves the app\nback in the app\nthe player leaves the app\n'), /w tle/);
  assert.match(await ended('the player leaves the app\nback in the app\n'), /nagle/);
  const fabric = "\t - Mod 'Sodium Extra' (sodium-extra) 0.6 requires version 0.6.0 or later of mod 'Sodium' (sodium), but only the wrong version is present: 0.5.1!\n"
    + "\t - Mod 'Iris' (iris) 1.8 requires any version of sodium, which is missing!\n\t - Mod 'Old' (old) 1 requires version 26.1 of mod 'Minecraft' (minecraft), but only the wrong version is present: 26.3!\n";
  const said = (await ended(fabric)).split('\n\n');
  assert.equal(said.length, 3);
  assert.match(said[0], /„Sodium Extra” potrzebuje innej wersji moda „Sodium” \(version 0.6.0 or later; masz 0.5.1\)/);
  assert.match(said[1], /„Iris” potrzebuje moda „sodium”/);
  assert.match(said[2], /„Old” jest do innej wersji Minecrafta/);
  assert.match(await ended("Could not execute entrypoint stage 'main' due to errors, provided by 'badmod'"), /„badmod”/);
});

test('refresh: a good token stays, an old one is exchanged, no internet keeps the old one', async () => {
  const account = (expiresAt) => JSON.stringify({ name: 'A', uuid: 'u', token: 'old', refresh: 'r', expiresAt });
  const none = () => assert.fail('asked the internet');
  assert.equal((await load(none)('refresh', account(Date.now() + 1e6))).token, 'old');
  assert.equal((await load(() => ({ status: 0 }))('refresh', account(1))).token, 'old');
  await assert.rejects(load(() => ({ status: 400, body: { error: 'invalid_grant' } }))('refresh', account(1)), /wygasło/);
  const pages = {
    'https://login.microsoftonline.com/consumers/oauth2/v2.0/token': { access_token: 'ms', refresh_token: 'r2' },
    'https://user.auth.xboxlive.com/user/authenticate': { Token: 'x' },
    'https://xsts.auth.xboxlive.com/xsts/authorize': { Token: 'y', DisplayClaims: { xui: [{ uhs: 'h' }] } },
    'https://api.minecraftservices.com/authentication/login_with_xbox': { access_token: 'new', expires_in: 86400 },
    'https://api.minecraftservices.com/minecraft/profile': { name: 'A', id: 'a'.repeat(32) },
  };
  const fresh = await load(({ url }) => ({ body: pages[url] }))('refresh', account(1));
  assert.deepEqual([fresh.token, fresh.refresh], ['new', 'r2']);
});

test('plan: a name that leads outside the game folder is refused', async () => {
  const bad = { downloads: { client: { url: 'https://x/c', sha1: SHA, size: 1 } }, assetIndex: { id: '../../x', url: 'https://x/i', sha1: SHA, size: 1 }, libraries: [] };
  await assert.rejects(load(internet({ 'https://x/26.3.json': bad }))('plan', '26.3'), /bad path/);
});

test('plan: an unknown version and no connection are said in words', async () => {
  await assert.rejects(load(internet())('plan', '1.8.9'), /jeszcze nie działa na iPhonie/);
  await assert.rejects(load(() => ({ status: 0 }))('plan', '26.3'), /Brak połączenia/);
});

test('objects: each sound once, under its hash', async () => {
  const files = await load(internet())('objects', JSON.stringify({ objects: { a: { hash: SHA, size: 5 }, b: { hash: SHA, size: 5 } } }));
  assert.deepEqual(files, [{ path: `assets/objects/aa/${SHA}`, url: `https://resources.download.minecraft.net/aa/${SHA}`, sha1: SHA, size: 5 }]);
});

const signIn = (change = {}) => ({ url }) => ({
  'https://login.microsoftonline.com/consumers/oauth2/v2.0/token': { body: { access_token: 'ms', refresh_token: 'r' } },
  'https://user.auth.xboxlive.com/user/authenticate': { body: { Token: 'xbl' } },
  'https://xsts.auth.xboxlive.com/xsts/authorize': { body: { Token: 'xsts', DisplayClaims: { xui: [{ uhs: 'h' }] } } },
  'https://api.minecraftservices.com/authentication/login_with_xbox': { body: { access_token: 'mc', expires_in: 86400 } },
  'https://api.minecraftservices.com/minecraft/profile': { body: { name: 'Gracz', id: '00112233445566778899aabbccddeeff' } },
  ...change,
}[url]);
const TOKEN = 'https://login.microsoftonline.com/consumers/oauth2/v2.0/token';

test('poll: the account, waiting, and the reasons it can fail', async () => {
  const { account } = await load(signIn())('poll', 'code');
  assert.equal(account.name, 'Gracz');
  assert.equal(account.uuid, '00112233-4455-6677-8899-aabbccddeeff');
  assert.equal(account.refresh, 'r');
  assert.ok(account.expiresAt > Date.now() + 80_000_000);
  assert.deepEqual(await load(signIn({ [TOKEN]: { status: 400, body: { error: 'authorization_pending' } } }))('poll', 'code'), { account: null });
  assert.deepEqual(await load(() => ({ status: 0 }))('poll', 'code'), { account: null }); // the connection broke while the player was in the browser
  await assert.rejects(load(signIn({ [TOKEN]: { status: 400, body: { error: 'expired_token' } } }))('poll', 'code'), /Kod wygasł/);
  await assert.rejects(load(signIn({ 'https://xsts.auth.xboxlive.com/xsts/authorize': { status: 401, body: { XErr: 2148916233 } } }))('poll', 'code'), /nie ma profilu Xbox/);
  await assert.rejects(load(signIn({ 'https://api.minecraftservices.com/minecraft/profile': { status: 404 } }))('poll', 'code'), /nie ma Minecraft/);
});

test('Modrinth: a mod comes with what it needs and the player lacks, and a release is not updated to a beta', async () => {
  const v = (id, project, needs = [], type = 'release') => ({
    id, project_id: project, version_type: type, dependencies: needs.map((n) => ({ dependency_type: 'required', project_id: n })),
    files: [{ filename: `${project}-src.zip`, url: 'https://x/s', hashes: { sha1: SHA } }, { filename: `${project}.jar`, primary: true, url: `https://x/${id}.jar`, hashes: { sha1: SHA } }],
  });
  const asked = [];
  const core = load(({ url, body }) => {
    asked.push(body ? JSON.parse(body) : url);
    if (url.endsWith('/version_files')) return { body: { a: v('1', 'one'), b: v('2', 'two', [], 'beta') } };
    if (url.endsWith('/update')) return { body: { a: v('1', 'one'), b: v('3', 'two') } };
    const id = /project\/(\w+)\//.exec(url)[1];
    return { body: id === 'none' ? [] : [v(`${id}1`, id, { main: ['P7dR8mSH', 'lib', 'had'], lib: ['main'] }[id])] };
  });
  assert.deepEqual((await core('pick', 'main', 'mods', '26.3', '["had"]')).map((f) => f.name), ['main.jar', 'lib.jar']);
  await assert.rejects(core('pick', 'none', 'mods', '26.3', '[]'), /nie ma wersji/);
  asked.length = 0;
  assert.deepEqual((await core('updates', '["a","b","unknown"]', 'mods', '26.3')).map((f) => [f.replaces, f.url]), [['b', 'https://x/3.jar']]);
  assert.deepEqual(asked.slice(1).map((q) => q.version_types), [['release'], ['release', 'beta']]);
  await assert.rejects(load(() => ({ status: 500 }))('search', 'x', 'mods', '26.3', '0'), /Modrinth nie odpowiada/);
});

test('Modrinth: a chosen version, and a modpack for the newest game that runs here', async () => {
  const file = (n, end) => ({ project_id: 'p', id: n, version_number: n, dependencies: [], files: [{ filename: n + end, url: `https://x/${n}`, primary: true, hashes: { sha1: 'a'.repeat(40) } }] });
  const packs = [{ ...file('old-game', '.mrpack'), version_type: 'release', game_versions: ['26.3'] }, { ...file('beta', '.mrpack'), version_type: 'beta', game_versions: ['26.4.1'] }, { ...file('good', '.mrpack'), version_type: 'release', game_versions: ['26.4.1', '1.0'] }];
  const mods = ['2', '1'].map((n) => ({ ...file(n, '.jar'), game_versions: ['26.3'] }));
  const core = load(({ url }) => ({ status: 200, body: JSON.stringify(url.includes('mrpack') || url.includes('26.4.1') ? packs : mods) }));
  assert.deepEqual((await core('pick', 'p', 'mods', '26.3', '[]')).map((f) => f.name), ['2.jar']);
  assert.deepEqual((await core('pick', 'p', 'mods', '26.3', '["p"]', '1')).map((f) => f.name), ['1.jar']);
  assert.deepEqual((await core('pick', 'p', 'modpacks', '26.3', '[]')).map((f) => f.name), ['good.mrpack']);
  assert.deepEqual((await core('versionsOf', 'p', 'modpacks', '26.3')).map((v) => [v.name, v.type, v.games]), [['old-game', 'release', ['26.3']], ['beta', 'beta', ['26.4.1']], ['good', 'release', ['26.4.1']]]);
});

test('pack: what to download, and why a pack cannot be used', async () => {
  const core = load(() => ({ status: 500 })), sha1 = 'A'.repeat(40), cdn = 'https://cdn.modrinth.com/data/';
  const one = (path, url, more) => ({ path, downloads: ['http://x/a', url], hashes: { sha1 }, fileSize: 5, ...more });
  const index = (more) => JSON.stringify({ name: ' Paczka ', dependencies: { minecraft: '26.3', 'fabric-loader': '0.20.1' }, files: [], ...more });
  assert.deepEqual(await core('pack', index({ files: [one('mods\\a.jar', cdn + 'AbC/versions/1/a.jar'), one('mods/api.jar', cdn + 'P7dR8mSH/versions/1/b.jar'), one('mods/s.jar', 'https://x/s', { env: { client: 'unsupported' } }), one('config/c', 'https://x/c'), one('profile.json', 'https://x/p')] })),
    { version: '26.3', loader: '', loaderVersion: '', name: 'Paczka', files: [{ path: 'mods/a.jar', url: cdn + 'AbC/versions/1/a.jar', sha1: 'a'.repeat(40), project: 'AbC', size: 5 }, { path: 'config/c', url: 'https://x/c', sha1: 'a'.repeat(40), project: '', size: 5 }], hands: [], parts: ['overrides/', 'client-overrides/'] });
  await assert.rejects(core('pack', index({ files: [one('../a', 'https://x/a')] })), /bad file/);
  await assert.rejects(core('pack', 'x'), /To nie jest paczka/);
  await assert.rejects(core('pack', index({ dependencies: { minecraft: '1.21.1', 'fabric-loader': '1' } })), /dla Minecrafta 1\.21\.1/);
  assert.equal((await core('pack', index({ dependencies: { minecraft: '26.3', neoforge: '1' } }))).loader, 'neoforge');
});

test('a saved profile: links to what Modrinth has, and it opens again', async () => {
  const a = 'a'.repeat(40), b = 'b'.repeat(40), url = 'https://cdn.modrinth.com/data/AbC/versions/1/a.jar';
  const files = JSON.stringify([{ path: 'mods/a.jar', sha1: a, sha512: 'x', size: 5 }, { path: 'mods/b.jar', sha1: b, sha512: 'y', size: 6 }]);
  const core = load(({ body }) => (assert.deepEqual(JSON.parse(body).hashes, [a, b]), { body: { [a]: { files: [{ url, hashes: { sha1: a } }] } } }));
  const { linked, index } = await core('savedPack', 'Mój', '26.3', files);
  assert.deepEqual(linked, ['mods/a.jar']);
  assert.deepEqual(await core('pack', index), { version: '26.3', loader: '', loaderVersion: '', name: 'Mój', files: [{ path: 'mods/a.jar', url, sha1: a, project: 'AbC', size: 5 }], hands: [], parts: ['overrides/', 'client-overrides/'] });
  assert.deepEqual((await load(() => ({ status: 500 }))('savedPack', 'x', '26.3', files)).linked, []);
});

test('CurseForge: files as Modrinth has them, those to get by hand, a pack, and its newer versions', async () => {
  const file = (id, modId, more) => ({ id, modId, fileName: `m${modId}.jar`, displayName: `v${id}`, releaseType: 1, fileDate: `2026-01-0${id}`, gameVersions: ['26.3', 'Fabric'], hashes: [{ algo: 1, value: 'A'.repeat(39) + id }], downloadUrl: `https://f/${id}`, fileLength: 5, dependencies: [], ...more });
  const mods = { 1: { id: 1, name: 'One', slug: 'one', classId: 6, summary: 's', logo: { thumbnailUrl: 'https://evil/x.png' }, downloadCount: 2.5 }, 2: { id: 2, name: 'Two', slug: 'two', classId: 6 }, 3: { id: 3, name: 'Tex', slug: 'tex', classId: 12 } };
  const files = [file(1, 1, { dependencies: [{ modId: 2, relationType: 3 }, { modId: 306612, relationType: 3 }, { modId: 9, relationType: 2 }] }), file(2, 2, { downloadUrl: null }), file(3, 3), file(4, 1, { releaseType: 2 }), file(5, 1)];
  const run = load(({ url, body }) => {
    const path = url.split('/v1/curseforge')[1], b = body && JSON.parse(body), one = /^\/mods\/(\d+)(\/files)?/.exec(path ?? '');
    if (path === '/mods/files') return { body: { data: files.filter((f) => b.fileIds.includes(f.id)) } };
    if (path === '/mods') return { body: { data: b.modIds.map((i) => mods[i]) } };
    if (path?.startsWith('/mods/search')) return { body: { data: [mods[1], { id: 306612, name: 'Fabric API' }] } };
    if (one) return { body: { data: one[2] ? files.filter((f) => f.modId === Number(one[1])) : mods[one[1]] } };
    if (url.includes('/projects?ids=')) return { body: [{ id: 'AANobbMI', title: 'Sodium', description: 'Fast', icon_url: null, downloads: 7 }] };
    return { body: {} }; // Modrinth knows none
  });
  assert.deepEqual(await run('search', 'x', 'mods', '26.3', '0', 'curse'), [{ project: 'cf:1', title: 'One', text: 's', author: '', icon: '', downloads: 3 }]);
  assert.deepEqual((await run('named', '["cf:2","AANobbMI","cf:99","gone1234"]')).map((f) => [f.project, f.title]), [['cf:2', 'Two'], ['AANobbMI', 'Sodium']]);
  const got = await run('pick', 'cf:1', 'mods', '26.3', '[]', '1');
  assert.deepEqual(got.map((f) => [f.project, f.url]), [['cf:1', 'https://f/1'], ['cf:2', '']]);
  assert.equal(got[1].page, 'https://www.curseforge.com/minecraft/mc-mods/two/download/2');
  const h = 'a'.repeat(39);
  assert.deepEqual((await run('updates', `["${h}1"]`, 'mods', '26.3', `{"${h}1":"cf:1"}`)).map((f) => [f.build, f.replaces]), [['5', `${h}1`]]);
  const moved = await run('move', `["${h}1","${h}2","x"]`, '26.3', `{"${h}1":"cf:1","${h}2":"cf:2"}`);
  assert.deepEqual([moved.fine, moved.unknown], [[`${h}1`, `${h}2`], ['x']]);
  const manifest = (more) => JSON.stringify({ manifestType: 'minecraftModpack', name: 'P', overrides: 'o', minecraft: { version: '26.3', modLoaders: [{ id: 'fabric-0.20.1', primary: true }] }, files: [1, 2, 3].map((i) => ({ projectID: i, fileID: i, required: true })), ...more });
  const p = await run('pack', manifest());
  assert.deepEqual([p.files.map((f) => f.path), p.hands.map((x) => `${x.folder}/${x.name}`), p.parts], [['mods/m1.jar', 'resourcepacks/m3.jar'], ['mods/m2.jar'], ['o/']]);
  await assert.rejects(run('pack', manifest({ files: [{ projectID: 1, fileID: 99 }] })), /nie zna już pliku/);
  await assert.rejects(run('pack', manifest({ minecraft: { version: '1.20.1', modLoaders: [] } })), /dla Minecrafta 1\.20\.1/);
  assert.deepEqual((await run('packUpdates', 'cf:1', '1', '2026-01-01', '26.3')).map((v) => v.id), ['5']);
  assert.deepEqual(await run('packUpdates', 'cf:1', '5', '2026-01-05', '26.3'), []);
  await assert.rejects(load(() => ({ status: 503 }))('search', '', 'mods', '26.3', '0', 'curse'), /CurseForge jest teraz niedostępny/);
});

test('java: words that would stop the game are left out', async () => {
  const run = load(() => ({}));
  const good = await run('javaArgs', '-XX:+UseZGC  --add-opens java.base/x=ALL "-Da=b c" -Xmx3g -Xms2g', '2048');
  assert.deepEqual(good, { args: ['-XX:+IgnoreUnrecognizedVMOptions', '-XX:+UseZGC', '--add-opens=java.base/x=ALL', '-Da=b c', '-Xmx3g', '-Xms2g'], wrong: [] });
  assert.deepEqual((await run('javaArgs', '-Xmx100m -jar x -Dslash.main=a -XX:+UseG1GC -XX:+UseZGC -XX:ReservedCodeCacheSize=1g -Xss100m', '2048')), { args: ['-XX:+IgnoreUnrecognizedVMOptions', '-XX:+UseG1GC'], wrong: ['-Xmx100m', '-jar', 'x', '-Dslash.main=a', '-XX:+UseZGC', '-XX:ReservedCodeCacheSize=1g', '-Xss100m'] });
  assert.deepEqual((await run('javaArgs', '-Xms3g', '2048')).wrong, ['-Xms3g']);
  assert.deepEqual(await run('javaArgs', ' ', '2048'), { args: [], wrong: [] });
});

test('keys: clashes, names and free keys; other lines stay to the letter', async () => {
  const run = load(() => ({}));
  const text = 'fov:0.5\r\nkey_key.modx.map:key.keyboard.k\r\nkey_key.slashclient-hud.zoom:key.keyboard.k\r\nkey_key.jump:key.keyboard.k:NONE\r\nkey_key.sneak:key.keyboard.left.shift\r\nkey_key.debug.x:key.keyboard.j\r\nkey_a:key.keyboard.unknown\r\nkey_b:key.keyboard.unknown\r\n';
  const k = await run('keys', text);
  assert.equal(k.count, 7);
  assert.deepEqual(k.clashes.map((c) => [c.key, c.actions.map((a) => [a.name, a.mod, a.toName])]), [['K', [['Skok', false, ''], ['slashclient-hud: zoom', true, ''], ['modx: map', true, 'J']]]]);
  assert.deepEqual(k.fixes, { 'key.modx.map': 'key.keyboard.j' });
  const moved = await run('moveKeys', text, JSON.stringify(k.fixes));
  assert.equal(moved, text.replace('modx.map:key.keyboard.k', 'modx.map:key.keyboard.j'));
  assert.deepEqual((await run('keys', moved)).clashes, []);
  // C as it is in a real pack: the button on the screen presses it for our zoom, so only the other mod's moves
  const c = 'key_key.saveToolbarActivator:key.keyboard.c\nkey_key.slashclient-hud.zoom:key.keyboard.c\n';
  assert.deepEqual((await run('keys', c)).clashes, []);
  assert.deepEqual(Object.keys((await run('keys', `${c}key_zoomify.key.zoom:key.keyboard.c\n`)).fixes), ['zoomify.key.zoom']);
  assert.equal(await run('moveKeys', 'key_a:key.keyboard.k:SHIFT', '{"a":"key.keyboard.j"}'), 'key_a:key.keyboard.j:NONE');
});

test('files of settings: where they do not parse', async () => {
  const run = load(() => ({})), say = async (path, text) => (await run('configProblem', path, text)).problem;
  assert.equal(await say('a.json', '{"a": [1, 2.5e3, true, null, "\\u00e9"]} // x'), '');
  assert.match(await say('a.json', '{\n  "a": 1,\n}'), /^Linia 2, kolumna \d+|^Linia 3, kolumna 1: Zbędny przecinek/);
  assert.equal(await say('a.json5', "{a: 'x', b: [1,],}"), '');
  assert.equal(await say('x/a.toml', '# x\n[a]\nb = 1\nc = ["x", 2]\n[[d]]\ne = { f = "g" }\n[[d]]\ne = 1\n'), '');
  assert.match(await say('a.toml', 'a = 1\na = 2\n'), /^Linia 2, kolumna 1: Klucz „a” jest już/);
  assert.deepEqual(await run('configProblem', 'a.cfg', '{{{'), { checked: false, problem: '' });
});

test('joined: servers from the log, with the time in each', async () => {
  const log = ['[23:59:50] [Render thread/INFO]: Connecting to skyup.pl, 25565', '[00:00:10] [Render thread/INFO]: [CHAT] Connecting to zly.pl, 1', '[00:00:20] [Render thread/INFO]: Connecting to b.pl, 25570', '[00:01:20] [Render thread/INFO]: Connecting to skyup.pl, 25565', 'at x', '[00:01:25] [x]: Stopping!'];
  assert.deepEqual(await load(() => ({}))('joined', log.join('\n')), [{ name: 'skyup.pl', ms: 35000 }, { name: 'b.pl:25570', ms: 60000 }]);
  assert.deepEqual(await load(() => ({}))('joined', ''), []);
});

test('servers: only real addresses, and a page with averages', async () => {
  const now = Date.now(), at = (h) => new Date(now - h * 36e5).toISOString();
  const core = load(({ url }) => ({ status: url.endsWith('/reviews') ? 500 : 200, body: JSON.stringify(
    url.endsWith('/servers') ? [{ id: 'a', ip: 'play.x.pl:25566', customName: 'X', online: true, playersOnline: 3, website: 'javascript:1', hasIcon: true }, { id: 'b', ip: '--evil x' }, { id: 'a', ip: 'x.pl' }, { ip: 'y.pl' }]
      : url.endsWith('/history') ? [{ timestamp: at(0.1), playersOnline: 10 }, { timestamp: at(0.2), playersOnline: 20 }, { timestamp: at(900), playersOnline: 99 }] : { views: 7, createdAt: '2026-01-02T00:00:00Z' }) }));
  const all = await core('servers');
  assert.deepEqual(all.map((s) => [s.name, s.ip, s.players, s.website, s.icon]), [['X', 'play.x.pl:25566', 3, '', 'https://api.slash3rss.dev/servers/a/icon']]);
  const more = await core('server', 'a');
  assert.deepEqual([more.views, more.since, more.reviews, more.bars[1].at(-1), Math.max(...more.bars[30])], [7, '2026-01-02', [], 15, 15]);
  await assert.rejects(core('server', '../x'), /bad server/);
});

test('live: every file of every version is there and matches its hash', { skip: !process.env.LIVE }, async () => {
  const run = load(async ({ url, method, headers, body }) => {
    const r = await fetch(url, { method, headers, body });
    return { status: r.status, body: await r.text() };
  });
  // shows a code that nobody confirms: Microsoft answers and accepts the app's id
  const code = await run('startCode');
  assert.match(code.page, /^https:\/\/(www\.)?microsoft\.com\//);
  assert.deepEqual(await run('poll', code.device), { account: null });
  const all = await run('versions');
  // shortcut: of the hundreds of versions one for every kind of start, and the newest snapshots
  const some = [...all.slice(0, 6), '26.3', '26.2', '26.1.2', '1.21.11', '1.21.1', '1.20.6', '1.20.1', '1.18.2', '1.16.5', '25w14craftmine', '20w14infinite', '1.14.4', '1.13.2', '1.12.2', '1.8.9', '1.7.10', '1.6.4', '1.5.2', '1.2.5', '1.0'];
  await Promise.all([...new Set(some)].map(async (version) => {
    const { index, files } = await run('plan', version);
    // games from before 1.13 draw with it
    if (['1.0', '1.5.2', '1.7.10', '1.12.2'].includes(version)) assert.ok(files.some((f) => f.path.includes('/lwjgl_util/')), version);
    // the files of the newest game and the oldest finished one; of the rest only the list
    if (version !== all[0] && version !== '26.3') return;
    const sounds = await run('objects', await (await fetch(files.find((f) => f.path === index).url)).text());
    // a handful of the thousands of sounds is enough: they all come from one place
    await Promise.all([...files, ...sounds.slice(0, 5)].map(async (f) => {
      const r = await fetch(f.url), data = Buffer.from(await r.arrayBuffer());
      assert.equal(crypto.createHash('sha1').update(data).digest('hex'), f.sha1, `${r.status} ${f.url}`);
      if (f.size) assert.equal(data.length, f.size, f.url);
    }));
    console.log(version, files.length, 'files,', sounds.length, 'sounds,', Math.round([...files, ...sounds].reduce((s, f) => s + (f.size ?? 0), 0) / 2 ** 20), 'MB');
  }));
});

test('wiki: addresses as browsers read them', async () => {
  const phone = await import('../tools/wiki-phone.js');
  const bases = ['https://minecraft.wiki', 'https://skyup.pl/wiki/a?x=1'];
  for (const href of ['/w/Oak_Planks#Crafting', '/w/Dąb?action=edit', '//i.imgur.com/a.png', 'https://Skyup.pl:443/a/../b/./c', 'https://skyup.pl', '?q=ż ółw', '#Zażółć', '', 'a b/ć', '..', '/w/A%20B/%2e%2e/C',
    'mailto:a@b.pl', 'javascript:alert(1)', 'http://x.pl:8080/?a=1&b', '\\\\evil.pl\\x', '/images/a.png?format=x&b=2#c']) {
    for (const base of bases) {
      const real = new URL(href, base), mine = new phone.URL(href, base);
      for (const part of ['protocol', 'origin', 'pathname', 'search', 'hash', 'hostname']) assert.equal(mine[part], real[part], `${part} of ${href} at ${base}`);
      assert.equal(mine.toString(), real.toString());
    }
  }
  for (const bad of ['/w/A', 'https://', 'https://a b.pl/']) assert.throws(() => new phone.URL(bad));
  const real = new URL('https://x.pl/a.png?cb=1&format=webp'), mine = new phone.URL(real.toString());
  for (const u of [real, mine]) { u.searchParams.set('format', 'original'); u.searchParams.set('ż', 'a b+c'); }
  assert.equal(mine.toString(), real.toString());
  const params = { format: 'json', titles: "Dąb|Oak's (x)!~*", q: 'a+b c' };
  assert.equal(new phone.URLSearchParams(params).toString(), new URLSearchParams(params).toString());
});

test('wiki: an article as blocks for the game, a search and the thing in the hand', async () => {
  const asked = [];
  const run = load(({ url }) => {
    asked.push(url);
    const q = new URL(url).searchParams, polish = url.startsWith('https://minecraft.fandom.com/pl/api.php');
    if (q.get('action') === 'parse') return q.get('page') === 'Nic' ? { body: { error: { code: 'missingtitle', info: 'x' } } } : { body: { parse: { title: 'Dąb', text: `<h2><span class="mw-headline" id="Opis">Opis</span></h2><script>x()</script>
      <p>To <b>drzewo</b> i <a href="/pl/wiki/Drewno#Typy">drewno</a>. <a href="https://example.com/">x</a></p><ul><li>a</li></ul>
      <table><tr><th>A</th><td>1</td></tr></table><img src="https://static.wikia.nocookie.net/minecraft_pl_gamepedia/images/a/ab/D%C4%85b.png/revision/latest?cb=1" width="16" height="16"><h2><span id="Film">Film</span></h2>` } } };
    if (q.get('list') === 'search') return { body: { query: { search: [{ title: 'Oak', snippet: 'an <span class="searchmatch">oak</span>' }] } } };
    return { body: { query: { pages: polish ? [{ title: 'Dębowe deski', missing: true }] : [{ title: 'Oak Planks' }] } } };
  });
  const a = await run('mcArticle', 'pl', 'Dąb');
  assert.equal(a.url, 'https://minecraft.fandom.com/pl/wiki/D%C4%85b');
  assert.deepEqual(a.blocks.map((b) => b.k), ['h', 'p', 'li', 'table', 'img']);
  assert.deepEqual(a.blocks[1].spans.map((s) => [s.t, s.b, s.wiki, s.anchor, s.url]), [['To ', undefined, undefined, undefined, undefined], ['drzewo', 1, undefined, undefined, undefined], [' i ', undefined, undefined, undefined, undefined], ['drewno', undefined, 'Drewno', 'Typy', undefined], ['. ', undefined, undefined, undefined, undefined], ['x', undefined, undefined, undefined, 'https://example.com/']]);
  const { id } = a.blocks[4].img;
  assert.match(id, /^[0-9a-f]{20}$/);
  assert.equal(await run('wikiPicture', id), 'https://static.wikia.nocookie.net/minecraft_pl_gamepedia/images/a/ab/D%C4%85b.png/revision/latest?cb=1&format=original');
  assert.equal(await run('wikiPicture', 'f'.repeat(20)), '');
  assert.deepEqual(await run('mcSearch', 'en', 'oak'), [{ title: 'Oak', snippet: 'an oak' }]);
  // not on the Polish wiki: the English one
  assert.deepEqual(await run('mcLookup', 'pl', 'minecraft:oak_planks', 'Dębowe deski'), { title: 'Oak Planks', lang: 'en' });
  await assert.rejects(run('mcArticle', 'pl', 'Nic'), /^Error: Na wiki nie ma takiej strony\.$/);
  const n = asked.length;
  await run('mcArticle', 'pl', 'Dąb');
  assert.equal(asked.length, n, 'the second time from memory');
});

test('wiki: the internet', { skip: !process.env.LIVE }, async () => {
  const run = load(async ({ url, headers }) => { const r = await fetch(url, { headers }); return { status: r.status, body: await r.text() }; });
  const index = await run('skyupIndex'), first = index[0].articles[0];
  assert.ok((await run('skyupArticle', first.slug)).blocks.length > 0);
  const ours = await run('slashIndex', 'https://slashclient.pl', 'pl');
  assert.ok((await run('slashArticle', 'https://slashclient.pl', ours[0].pages[0].slug, 'pl')).blocks.length > 0);
  assert.ok((await run('mcArticle', 'en', 'Creeper')).blocks.length > 10);
  // its note at the top has a drawing that iOS cannot read
  const ids = [...JSON.stringify(await run('mcArticle', 'en', 'Oak Planks')).matchAll(/"id":"([0-9a-f]{20})"/g)], pictures = await Promise.all(ids.map((m) => run('wikiPicture', m[1])));
  assert.ok(pictures.length > 3);
  assert.deepEqual(pictures.filter((p) => !p || p.includes('.svg')), []);
});

test('the page of a project and its pictures, on both sites', async () => {
  const asked = [], run = load(({ url }) => {
    asked.push(url);
    if (url.includes('/project/')) return { body: { project_type: 'resourcepack', slug: 'faithful', gallery: [
      { url: 'https://c/2.webp', raw_url: 'https://c/2.png', ordering: 2, title: null, description: 'Two' }, { url: 'http://c/bad.png', ordering: 0 }, { url: 'https://c/1.webp', ordering: 1, title: 'One' }, { url: 'https://c/3.webp', ordering: 9, featured: true }] } };
    return { body: { data: { links: { websiteUrl: 'https://evil/x' }, screenshots: [{ title: 'S', description: 'D', thumbnailUrl: 'https://f/s.png', url: 'https://f/b.png' }, { url: 'ftp://f' }] } } };
  });
  assert.deepEqual(await run('about', 'AbC_1'), { page: 'https://modrinth.com/resourcepack/faithful', pictures: [
    { small: 'https://c/3.webp', full: 'https://c/3.webp', title: '', text: '' }, { small: 'https://c/1.webp', full: 'https://c/1.webp', title: 'One', text: '' }, { small: 'https://c/2.webp', full: 'https://c/2.png', title: '', text: 'Two' }] });
  assert.deepEqual(await run('about', 'cf:12'), { page: '', pictures: [{ small: 'https://f/s.png', full: 'https://f/b.png', title: 'S', text: 'D' }] });
  await assert.rejects(run('about', 'cf:1/../x'));
  await assert.rejects(run('about', '../x'));
  assert.equal(asked.length, 2);
});
