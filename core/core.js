// What the launcher knows and decides: signing in and the list of files a game version needs. It runs in iOS's own JavaScript engine
// (App/Core.swift) and, for tests, in Node. That engine has no fetch, URL or timers: the app gives `hostHttp`, and nothing else is used.
var core = (() => {
  'use strict';

  // The first version whose window (SDL), graphics (Vulkan) and libraries are the ones the app has for iOS. Older ones want GLFW and OpenGL.
  const OLDEST = '26.3-snapshot-10', LWJGL = '3.4.3', JAVA = 25;
  const APIS = { '26.4.1': '0.170.0+26.4.1', '26.3': '0.170.0+26.3' }; // the Fabric API our mod was tested with; for others the newest
  const MANIFEST = 'https://piston-meta.mojang.com/mc/game/version_manifest_v2.json';
  /** Every version that runs here, from the newest, snapshots too; before Mojang's list comes, those known when the app was made. */
  let known = ['26.4.1', '26.4', '26.3'];
  const releases = () => known.filter((v) => /^[\d.]+$/.test(v));
  const LOADER = '0.20.1';
  // public, approved by Mojang for Minecraft sign-in; the same as in the launchers for PC and Android
  const CLIENT_ID = '956312be-af3a-4279-bdbd-1e91128b7e73';
  const MS = 'https://login.microsoftonline.com/consumers/oauth2/v2.0', SCOPE = 'XboxLive.signin offline_access';

  let polish = true;
  const t = (pl, en) => (polish ? pl : en);
  /** A problem the player should read about, in words for them. */
  class Problem extends Error {}

  // ---- requests

  const http = (request) => new Promise((done, fail) => hostHttp(JSON.stringify(request), (status, text) =>
    status ? done({ status, text }) : fail(new Problem(t('Brak połączenia z internetem.', 'No internet connection.')))));

  async function json(request) {
    const { status, text } = await http({ ...request, headers: { Accept: 'application/json', ...request.headers } });
    let body = {};
    try { body = JSON.parse(text); } catch { /* an error page instead of an answer: the status says enough */ }
    return { status, body };
  }

  async function get(url) {
    // a phone's connection often drops for a moment, and asking again changes nothing on the other side
    const { status, body } = await json({ url }).catch(() => json({ url }));
    if (status !== 200) throw new Error(`${status} ${url}`);
    return body;
  }

  const form = (url, fields) => json({
    url, method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: Object.entries(fields).map(([k, v]) => `${k}=${encodeURIComponent(v)}`).join('&'),
  });
  const post = (url, body) => json({ url, method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });

  // ---- Microsoft sign-in

  async function startCode() {
    const { body } = await form(`${MS}/devicecode`, { client_id: CLIENT_ID, scope: SCOPE });
    if (!body.device_code) throw new Problem(t('Microsoft nie odpowiada, spróbuj za chwilę.', 'Microsoft does not answer, try again in a moment.'));
    return { device: body.device_code, user: body.user_code, page: body.verification_uri, interval: body.interval ?? 5 };
  }

  /** The account once the player confirmed the code in the browser; null while they have not. */
  async function poll(device) {
    // iOS may cut the connection while the player is in the browser with the code: that is waiting too
    const answer = await form(`${MS}/token`, { grant_type: 'urn:ietf:params:oauth:grant-type:device_code', client_id: CLIENT_ID, device_code: device }).catch(() => null);
    if (!answer) return { account: null };
    const { status, body } = answer;
    if (status === 200) return { account: await minecraft(body) };
    if (body.error === 'authorization_pending' || body.error === 'slow_down') return { account: null };
    if (body.error === 'expired_token') throw new Problem(t('Kod wygasł. Spróbuj ponownie.', 'The code expired. Try again.'));
    throw new Problem(t('Logowanie przerwane.', 'Sign-in was cancelled.'));
  }

  /** The same account with a new token when the old one is about to end. Without internet it stays as it is: the game then plays without servers. */
  async function refresh(account) {
    const old = JSON.parse(account);
    if (old.expiresAt > Date.now()) return old;
    const answer = await form(`${MS}/token`, { grant_type: 'refresh_token', client_id: CLIENT_ID, refresh_token: old.refresh, scope: SCOPE }).catch(() => null);
    if (!answer) return old;
    if (answer.status !== 200) throw new Problem(t('Logowanie wygasło. Wyloguj się i zaloguj jeszcze raz.', 'The sign-in has expired. Sign out and sign in again.'));
    return minecraft(answer.body);
  }

  /** Microsoft's answer -> Xbox Live -> XSTS -> Minecraft. */
  async function minecraft(ms) {
    const xbl = await post('https://user.auth.xboxlive.com/user/authenticate', {
      RelyingParty: 'http://auth.xboxlive.com', TokenType: 'JWT',
      Properties: { AuthMethod: 'RPS', SiteName: 'user.auth.xboxlive.com', RpsTicket: `d=${ms.access_token}` },
    });
    if (xbl.status !== 200) throw new Error(`Xbox ${xbl.status}`);
    const xsts = await post('https://xsts.auth.xboxlive.com/xsts/authorize', {
      RelyingParty: 'rp://api.minecraftservices.com/', TokenType: 'JWT', Properties: { SandboxId: 'RETAIL', UserTokens: [xbl.body.Token] },
    });
    if (xsts.status !== 200) throw xstsProblem(xsts.body.XErr, xsts.status);
    const mc = await post('https://api.minecraftservices.com/authentication/login_with_xbox', {
      identityToken: `XBL3.0 x=${xsts.body.DisplayClaims.xui[0].uhs};${xsts.body.Token}`,
    });
    if (mc.status !== 200) throw new Error(`Minecraft ${mc.status}`);
    const token = mc.body.access_token;
    const profile = await json({ url: 'https://api.minecraftservices.com/minecraft/profile', headers: { Authorization: `Bearer ${token}` } });
    if (profile.status === 404) throw new Problem(t('To konto nie ma Minecraft: Java Edition.', 'This account does not own Minecraft: Java Edition.'));
    if (profile.status !== 200) throw new Error(`profile ${profile.status}`);
    return {
      name: profile.body.name, uuid: profile.body.id.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, '$1-$2-$3-$4-$5'), token, refresh: ms.refresh_token,
      // a few minutes early, so it never ends while the game starts
      expiresAt: Date.now() + (mc.body.expires_in - 300) * 1000,
    };
  }

  const xstsProblem = (code, status) => new Problem({
    2148916233: t('To konto Microsoft nie ma profilu Xbox. Zaloguj się raz na minecraft.net, żeby go utworzyć.', 'This Microsoft account has no Xbox profile. Sign in once at minecraft.net to create it.'),
    2148916235: t('Xbox Live jest niedostępny w Twoim kraju.', 'Xbox Live is not available in your country.'),
    2148916236: t('Konto wymaga potwierdzenia wieku na xbox.com.', 'The account needs its age confirmed at xbox.com.'),
    2148916237: t('Konto wymaga potwierdzenia wieku na xbox.com.', 'The account needs its age confirmed at xbox.com.'),
    2148916238: t('Konto dziecka musi dodać do rodziny osoba dorosła.', "An adult has to add this child's account to a family."),
  }[code] ?? t(`Xbox odmówił logowania (${code}, ${status}).`, `Xbox refused the sign-in (${code}, ${status}).`));

  // ---- the game's files

  // names from the internet become paths on the phone, so none may lead outside the game's folder
  function file(path, url, sha1, size) {
    if (!/^[\w.+-]+(\/[\w.+-]+)*$/.test(path) || path.split('/').includes('..')) throw new Error(`bad path ${path}`);
    if (!url.startsWith('https://')) throw new Error(`bad address ${url}`);
    if (!/^[0-9a-f]{40}$/.test(sha1)) throw new Error(`no hash ${path}`);
    return { path, url, sha1, size: size ?? null };
  }

  function mavenPath(name) {
    const [group, artifact, version] = name.split(':');
    return `${group.replaceAll('.', '/')}/${artifact}/${version}/${artifact}-${version}.jar`;
  }

  async function sha1Of(url) {
    const { status, text } = await http({ url: `${url}.sha1` });
    if (status !== 200) throw new Error(`${status} ${url}.sha1`);
    return text.trim().slice(0, 40);
  }

  /** Mojang's libraries that Java on an iPhone can use: those for macOS, without their native parts, which iOS does not load. For the bridge to a Mac's menus see boot/. */
  const wanted = (l) => !/:(natives-|osx-|linux-)/.test(l.name) && !l.name.startsWith('ca.weblite:java-objc-bridge:') && (!l.rules || l.rules.some((r) => r.action === 'allow' && (!r.os || r.os.name === 'osx')));

  // what loads the mods: Fabric's version, '' for the launcher's own, and for Quilt 'quilt-' with its version or without one for the newest
  const ofQuilt = (loader) => loader.startsWith('quilt-'), numberOf = (loader) => loader.replace(/^quilt-/, '');
  const metaOf = (loader) => (ofQuilt(loader) ? 'https://meta.quiltmc.org/v3/versions/loader' : 'https://meta.fabricmc.net/v2/versions/loader');

  /** The versions of Fabric or Quilt for a version of the game, the newest first. */
  async function loaders(version, loader = '') {
    const all = (await get(`${metaOf(loader)}/${version}`)).map((l) => l.loader.version).filter((v) => /^[\w.+-]+$/.test(v));
    // Quilt lists them in no order
    if (ofQuilt(loader)) all.sort((a, b) => order(numbers(b), numbers(a)));
    return all.slice(0, 40);
  }

  /** Quilt's newest finished version. The older ones do not start our mod, so when this one is not ready for a new game yet, none is. */
  async function newestQuilt(version) {
    const all = await loaders(version, 'quilt-');
    return all.find((v) => !v.includes('-')) ?? all[0];
  }

  /** What Fabric or Quilt adds to a version of the game. */
  async function modLoader(version, loader) {
    if (!ofQuilt(loader)) return get(`${metaOf(loader)}/${version}/${loader || LOADER}/profile/json`);
    try { return await get(`${metaOf(loader)}/${version}/${numberOf(loader) || await newestQuilt(version)}/profile/json`); } catch (e) {
      if (!e.message.startsWith('404 ')) throw e;
      throw new Problem(t(`Quilt nie ma jeszcze takiej wersji dla Minecrafta ${version}. W ustawieniach profilu wybierz Fabric albo inną wersję gry.`, `Quilt has no such version for Minecraft ${version} yet. In the profile's settings choose Fabric or another version of the game.`));
    }
  }

  function runnable(manifest) {
    const last = manifest.versions.findIndex((v) => v.id === OLDEST), all = last < 0 ? manifest.versions : manifest.versions.slice(0, last + 1);
    // they become names of folders
    return all.map((v) => v.id).filter((id) => /^[\w.+-]+$/.test(id));
  }

  /** What runs here now. `saved` is the answer from the last time (JSON), for a phone without a connection. */
  async function versions(saved = '') {
    try { known = runnable(await get(MANIFEST)); } catch { if (saved) known = JSON.parse(saved); }
    return known;
  }

  /** The Fabric API for a version, or nothing: a few snapshots have none, and the game starts without it. */
  async function fabricApi(version) {
    const api = APIS[version];
    if (api) {
      const url = `https://maven.fabricmc.net/net/fabricmc/fabric-api/fabric-api/${api}/fabric-api-${api}.jar`;
      return [file(`mods/fabric-api-${api}.jar`, url, await sha1Of(url))];
    }
    const [v] = await builds(FABRIC_API, 'mods', version);
    if (!v) return [];
    const f = v.files.find((one) => one.primary) ?? v.files[0];
    return [file(`mods/fabric-api-${v.version_number}.jar`, f.url, f.hashes.sha1, f.size)];
  }

  /** Every file of a version except its sounds and languages, which are listed in the file at `index` (see `objects`). */
  async function plan(version, loader = '') {
    const manifest = await get(MANIFEST);
    if (!runnable(manifest).includes(version)) throw new Problem(t(`Minecraft ${version} jeszcze nie działa na iPhonie.`, `Minecraft ${version} does not work on an iPhone yet.`));
    const plain = loader === 'plain';
    const [game, fabric, api] = await Promise.all([
      get(manifest.versions.find((v) => v.id === version).url),
      plain ? { libraries: [] } : modLoader(version, loader),
      plain ? [] : fabricApi(version),
    ]);
    // a game made later can want more than this app carries
    const lwjgl = game.libraries.find((l) => l.name.startsWith('org.lwjgl:lwjgl:'))?.name.split(':')[2] ?? LWJGL;
    if ((game.javaVersion?.majorVersion ?? JAVA) > JAVA || !lwjgl.startsWith(LWJGL)) throw new Problem(t(`Minecraft ${version} potrzebuje nowszej wersji tej aplikacji.`, `Minecraft ${version} needs a newer version of this app.`));
    const client = game.downloads.client, index = `assets/indexes/${game.assetIndex.id}.json`;
    // Fabric does not start with two copies of a library, so of those that both list only its own stays
    const base = (name) => name.split(':').slice(0, 2).join(':'), own = new Set(fabric.libraries.map((l) => base(l.name)));
    const files = [
      file(`versions/${version}/client.jar`, client.url, client.sha1, client.size),
      file(index, game.assetIndex.url, game.assetIndex.sha1, game.assetIndex.size),
      ...game.libraries.filter((l) => wanted(l) && !own.has(base(l.name))).map(({ downloads: { artifact: a } }) => file(`libraries/${a.path}`, a.url, a.sha1, a.size)),
      ...await Promise.all(fabric.libraries.map(async (l) => {
        const path = mavenPath(l.name), url = l.url + path;
        return file(`libraries/${path}`, url, l.sha1 ?? await sha1Of(url), l.size);
      })),
      ...api,
    ];
    const classpath = files.map((f) => f.path).filter((p) => p.endsWith('.jar') && !p.startsWith('mods/'));
    return { index, files, launch: { main: fabric.mainClass ?? game.mainClass, classpath, assets: game.assetIndex.id } };
  }

  /** The files in Mojang's index, which names each by its hash. */
  function objects(index) {
    const all = new Map(Object.values(JSON.parse(index).objects).map((o) => [o.hash, o.size]));
    return [...all].map(([hash, size]) => {
      const place = `${hash.slice(0, 2)}/${hash}`;
      return file(`assets/objects/${place}`, `https://resources.download.minecraft.net/${place}`, hash, size);
    });
  }

  /** The game's options.txt before a start, `name:value` lines. What the player set stays, except what would stop the game on a phone. */
  function options(text) {
    const lines = text.split(/\r?\n/).filter(Boolean), name = (l) => l.split(':')[0], has = new Set(lines.map(name));
    const first = { maxFps: '60', renderDistance: '8', onboardAccessibility: 'false', tutorialStep: 'none', lang: polish ? 'pl_pl' : 'en_us' };
    // after an unclean end the game would switch itself to OpenGL, which iOS does not have
    const always = { preferredGraphicsBackend: '"vulkan"', startedCleanly: 'true' };
    return [
      ...lines.filter((l) => !(name(l) in always)),
      ...Object.entries({ ...first, ...always }).filter(([k]) => k in always || !has.has(k)).map(([k, v]) => `${k}:${v}`),
    ].join('\n') + '\n';
  }

  // the launcher for a PC has the same presets
  const LIGHT = { renderDistance: '8', simulationDistance: '6', graphicsMode: '0', renderClouds: '"fast"', particles: '1', entityShadows: 'false', biomeBlendRadius: '1', mipmapLevels: '2' };
  const LIGHTER = {
    renderDistance: '6', simulationDistance: '5', graphicsMode: '0', renderClouds: '"false"', particles: '2', entityShadows: 'false', ao: 'false',
    biomeBlendRadius: '0', mipmapLevels: '0', entityDistanceScaling: '0.75', maxFps: '60',
  };

  /**
   * options.txt with the settings of a mode for slower phones ('light', 'lighter' or '' for none) or for a 'benchmark'. `state` remembers the mode and
   * the player's own settings under it, which come back when it goes. The same mode again changes nothing.
   */
  function weak(text, state, mode) {
    let was = {};
    try { was = JSON.parse(state || '{}'); } catch { /* cut short: as if there was none */ }
    if ((was.preset ?? '') === mode) return { text, state };
    const now = new Map(text.split(/\r?\n/).filter(Boolean).map((l) => [l.split(':')[0], l.slice(l.indexOf(':') + 1)]));
    for (const [k, v] of Object.entries(was.before ?? {})) if (v === null) now.delete(k); else now.set(k, v);
    // the game's own set of graphics settings would write over ours at every start
    const values = { '': {}, light: { ...LIGHT, graphicsPreset: '"custom"' }, lighter: { ...LIGHTER, graphicsPreset: '"custom"' }, benchmark: { maxFps: '260', enableVsync: 'false', pauseOnLostFocus: 'false' } }[mode];
    const before = Object.fromEntries(Object.keys(values).map((k) => [k, now.get(k) ?? null]));
    for (const [k, v] of Object.entries(values)) now.set(k, v);
    return { text: [...now].map(([k, v]) => `${k}:${v}\n`).join(''), state: JSON.stringify({ preset: mode, before }) };
  }

  /**
   * The mod's settings with its modules placed for a phone: `side` is how much of the screen's side the camera takes, in the game's
   * own pixels. Modules the player has already moved or switched stay as they are.
   */
  function hud(text, side) {
    let saved = {};
    // a file cut short is the mod's to keep aside and replace
    try { saved = JSON.parse(text || '{}'); } catch { return text; }
    const at = (enabled, ax, ay, dx, dy) => ({ enabled, ax, ay, dx, dy }), s = Number(side);
    // module: where the mod puts it, where a phone has room; the ping shows only on servers, so it is last
    const places = {
      fps: [at(true, 0, 0, 2, 2), at(true, 0, 0, s + 2, 2)],
      coords: [at(true, 0, 0, 2, 47), at(true, 0, 0, s + 2, 17)],
      ping: [at(true, 0, 0, 2, 17), at(true, 0, 0, s + 2, 44)],
      cps: [at(true, 0, 0, 2, 32), at(false, 0, 0, s + 2, 74)],
      effects: [at(true, 1, 0, -2, 47), at(true, 0.25, 0, s, 2)],
      armor: [at(true, 1, 0.5, -2, 20), at(false, 1, 0.5, -s - 2, 20)],
      items: [at(true, 1, 1, -2, -2), at(false, 1, 1, -s - 2, -2)],
      keystrokes: [at(true, 0, 0.5, 2, 20), at(false, 0, 0.5, s + 2, 20)],
    };
    const modules = saved.modules ??= {};
    for (const [id, [was, phone]] of Object.entries(places)) {
      const now = modules[id] ?? was;
      if (Object.keys(was).every((k) => now[k] === was[k])) modules[id] = { scale: 1, ...now, ...phone };
    }
    return JSON.stringify(saved);
  }

  /** Why the game stopped, in words for the player, read from its log; empty when the player closed it. Nothing leaves the phone. */
  function ended(log, pinned = '') {
    const why = explain(log, pinned);
    if (/Crash Report ----|fatal error has been detected|Exception in thread "main"/.test(log)) return why || t('Gra się zawiesiła i zamknęła. Szczegóły są w pliku java.log w aplikacji Pliki.', 'The game crashed. The details are in the file java.log in the Files app.');
    if (/Stopping!/.test(log)) return '';
    if (log.lastIndexOf('the player leaves the app') > log.lastIndexOf('back in the app')) return t('Gra była w tle i została zamknięta: przez iOS, żeby odzyskać pamięć, albo ręcznie.', 'The game was in the background and was closed: by iOS, to get memory back, or by hand.');
    return why || t('Gra zamknęła się nagle. Najczęściej brakuje wtedy pamięci: zmniejsz zasięg renderowania.', 'The game closed suddenly. Most often memory runs out: lower the render distance.');
  }

  // Fabric Loader's own sentences about mods that do not fit; {name} is as "mod 'Sodium' (sodium)", or only an id for a mod that is not here
  const MOD = "mod '([^'\\n]+)' \\([\\w-]+\\) \\S+", OTHER = "(?:mod )?(?:'([^'\\n]+)' \\(([\\w-]+)\\)|([\\w-]+))";
  const NEEDS = new RegExp(`${MOD} requires ([^\\n]+?) of ${OTHER}, (which is missing|but only the wrong versions? (?:is|are) present: ([^\\n]+?)!)`, 'gi');
  const BREAKS = new RegExp(`${MOD} is incompatible with [^\\n]+? of ${OTHER}, yet`, 'gi');

  function explain(log, pinned) {
    // Quilt says it in its own way
    const old = /requires version [^\n]+ of (?:fabricloader|quilt_loader), but only wrong versions? /.test(log) || [...log.matchAll(NEEDS)].some((m) => ['fabricloader', 'fabric-loader'].includes(m[4] ?? m[5]));
    if (numberOf(pinned) && old) {
      const name = ofQuilt(pinned) ? 'Quilt' : 'Fabric', of = `${name}a`;
      return t(`Mody potrzebują nowszego ${of} niż ten, który masz wybrany. Wejdź w Profile, otwórz ustawienia tego profilu i ustaw jego wersję na „Domyślna”.`, `The mods need a newer ${name} than the one you chose. Go to Profiles, open the settings of this profile and set its version to “Default”.`);
    }
    const mods = [...new Set([
      ...[...log.matchAll(NEEDS)].map(missing),
      ...[...log.matchAll(BREAKS)].map(([, mod, name, , bare]) => t(`Mody „${mod}” i „${name ?? bare}” nie działają razem. Usuń jeden z nich.`, `The mods “${mod}” and “${name ?? bare}” do not work together. Delete one of them.`)),
    ])];
    if (mods.length) return mods.slice(0, 4).join('\n\n') + (mods.length > 4 ? t(`\n\nI jeszcze ${mods.length - 4}, są w pliku java.log.`, `\n\nAnd ${mods.length - 4} more, see the file java.log.`) : '');
    if (log.includes('OutOfMemoryError')) return t('Grze zabrakło pamięci. Zmniejsz zasięg renderowania, usuń część modów albo daj grze więcej pamięci.', 'The game ran out of memory. Lower the render distance, delete some mods, or give the game more memory.');
    const start = /Could not execute entrypoint stage '[^']*' due to errors, provided by '([\w-]+)'/.exec(log);
    const mixin = /Mixin (?:apply|transformation|prepare)[^\n]*? for mod ([\w-]+) failed|(?:InjectionError|InvalidInjectionException|MixinApplyError|MixinTransformerError)[^\n]* from mod ([\w-]+)/.exec(log);
    const bad = start?.[1] ?? mixin?.[1] ?? mixin?.[2];
    if (bad) return t(`Mod „${bad}” nie działa z tą wersją gry albo na telefonie. Zaktualizuj go lub usuń.`, `The mod “${bad}” does not work with this version of the game or on a phone. Update it or delete it.`);
    if (/duplicate mods? found|found duplicate mod/i.test(log)) return t('Ten sam mod jest dodany dwa razy. Usuń starszą kopię.', 'The same mod is there twice. Delete the older copy.');
    if (/zip END header not found|ZipException|Invalid or corrupt jarfile/.test(log)) return t('Plik jednego z modów jest uszkodzony. Usuń ostatnio dodany mod i dodaj go jeszcze raz.', 'The file of one of the mods is damaged. Delete the mod you added last and add it again.');
    if (/No space left on device|ENOSPC/.test(log)) return t('W telefonie zabrakło miejsca.', 'The phone ran out of space.');
    if (/VK_ERROR_DEVICE_LOST|ErrorDeviceLost/.test(log)) return t('Układ graficzny telefonu przestał odpowiadać. Zmniejsz zasięg renderowania.', "The phone's graphics chip stopped answering. Lower the render distance.");
    return '';
  }

  function missing([, mod, version, name, id, bare, kind, present]) {
    const other = name ?? bare, key = id ?? bare;
    if (key === 'minecraft') return t(`Mod „${mod}” jest do innej wersji Minecrafta. Poszukaj jego wersji dla tej, w którą grasz, albo go usuń.`, `The mod “${mod}” is for another version of Minecraft. Look for one made for the version you play, or delete it.`);
    if (['fabricloader', 'fabric-loader', 'java'].includes(key)) return t(`Mod „${mod}” potrzebuje nowszego Fabrica, niż ma ta wersja aplikacji. Usuń go albo użyj starszej wersji moda.`, `The mod “${mod}” needs a newer Fabric than this version of the app has. Delete it or use an older version of the mod.`);
    if (kind === 'which is missing') return t(`Mod „${mod}” potrzebuje moda „${other}”, którego nie masz.`, `The mod “${mod}” needs the mod “${other}”, which you do not have.`);
    return t(`Mod „${mod}” potrzebuje innej wersji moda „${other}” (${version}; masz ${present}). Zaktualizuj oba.`, `The mod “${mod}” needs another version of the mod “${other}” (${version}; you have ${present}). Update both.`);
  }

  // ---- Modrinth

  // what the app calls it -> its type and loaders there, and how its files end
  // shortcut: a Quilt profile is offered Fabric's mods only, and nearly every mod for Quilt is also one; ask for both when somebody misses one
  const KINDS = { mods: ['mod', ['fabric'], '.jar'], packs: ['resourcepack', ['minecraft'], '.zip'], shaders: ['shader', ['iris'], '.zip'], datapacks: ['datapack', ['datapack'], '.zip'], modpacks: ['modpack', ['fabric', 'quilt'], '.mrpack'] };
  const FABRIC_API = 'P7dR8mSH', MODRINTH = 'https://api.modrinth.com/v2', asked = (list) => encodeURIComponent(JSON.stringify(list));

  async function modrinth(path, body) {
    const answer = await (body ? post(MODRINTH + path, body) : json({ url: MODRINTH + path }));
    if (answer.status !== 200) throw new Problem(t(`Modrinth nie odpowiada (${answer.status}). Spróbuj za chwilę.`, `Modrinth does not answer (${answer.status}). Try again in a moment.`));
    return answer.body;
  }

  // a modpack brings its own version of the game, so any that runs here will do
  const games = (kind, version) => (kind === 'modpacks' ? releases() : [version]);

  async function search(query, kind, version, offset, site = '') {
    if (site === 'curse') return curseSearch(query, kind, version, offset);
    const [type, those] = KINDS[kind], facets = [[`project_type:${type}`], games(kind, version).map((g) => `versions:${g}`)];
    if (kind === 'mods' || kind === 'modpacks') facets.push(those.map((l) => `categories:${l}`));
    const { hits } = await modrinth(`/search?query=${encodeURIComponent(query)}&facets=${asked(facets)}&limit=20&offset=${Number(offset)}&index=${query.trim() ? 'relevance' : 'downloads'}`);
    return hits.filter((h) => h.project_id !== FABRIC_API).map((h) => ({ project: h.project_id, title: h.title, text: h.description ?? '', author: h.author ?? '', icon: h.icon_url ?? '', downloads: h.downloads ?? 0 }));
  }

  /** The main file of a version, as the app downloads it. */
  function extra(v, kind) {
    const about = { project: v.project_id, build: v.id, number: v.version_number, at: v.date_published ?? '' };
    // its author lets players take it only from CurseForge's page
    if (byHand(v)) return { ...about, name: v.name, url: '', sha1: v.sha1 };
    // a modpack from CurseForge is a .zip
    const end = kind === 'modpacks' && isCurse(v.project_id) ? '.zip' : KINDS[kind][2], files = v.files.filter((f) => f.filename.endsWith(end)), f = files.find((f) => f.primary) ?? files[0];
    if (!f) throw new Problem(t(`Ta wersja nie ma pliku ${end}.`, `This version has no ${end} file.`));
    if (!f.url.startsWith('https://') || !/^[0-9a-f]{40}$/.test(f.hashes.sha1)) throw new Error(`bad file ${f.filename}`);
    return { ...about, name: f.filename, url: f.url, sha1: f.hashes.sha1, size: f.size ?? null };
  }

  /** Every version of a project that works here, the newest first. */
  function builds(project, kind, version) {
    if (isCurse(project)) return curseBuilds(project, kind, games(kind, version));
    if (!/^[\w-]+$/.test(project)) throw new Error(`bad project ${project}`);
    return modrinth(`/project/${project}/version?game_versions=${asked(games(kind, version))}&loaders=${asked(KINDS[kind][1])}`);
  }

  const versionsOf = async (project, kind, version) => (await builds(project, kind, version)).map((v) => shown(v, games(kind, version)));
  // as a second argument of map() the place in the list comes here too
  const shown = (v, only) => ({ id: v.id, name: v.version_number, type: v.version_type ?? 'release', date: (v.date_published ?? '').slice(0, 10), games: v.game_versions.filter((g) => (Array.isArray(only) ? only : releases()).includes(g)) });

  /** Authors also update their packs for older games, so the newest file is not always for the newest game; and a finished one goes before a beta. */
  function newest(all, kind, version) {
    if (kind !== 'modpacks') return all[0];
    for (const these of [all.filter((v) => v.version_type === 'release'), all]) {
      for (const g of games(kind, version)) {
        const v = these.find((one) => one.game_versions.includes(g));
        if (v) return v;
      }
    }
  }

  /** The newest fitting file of a project (or its version `chosen` by the player) and of every mod it needs, except those in `have` (JSON): the player has them. */
  async function pick(project, kind, version, have, chosen = '') {
    const done = new Set([FABRIC_API, CURSE_FABRIC_API, ...JSON.parse(have)]), queue = [project], out = [];
    done.delete(project);
    while (queue.length) {
      const id = queue.shift();
      if (done.has(id)) continue;
      done.add(id);
      const all = await builds(id, kind, version), v = id === project && chosen ? all.find((one) => one.id === chosen) : newest(all, kind, version);
      if (!v) throw new Problem(t(`Potrzebny plik nie ma wersji dla Minecrafta ${games(kind, version).join(', ')}.`, `A file this needs has no version for Minecraft ${games(kind, version).join(', ')}.`));
      out.push(byHand(v) ? await curseHand(v, kind) : extra(v, kind));
      if (kind === 'mods') queue.push(...v.dependencies.filter((d) => d.dependency_type === 'required' && d.project_id).map((d) => d.project_id));
    }
    return out;
  }

  /** Newer versions of the files with these hashes (JSON); `replaces` says of which. */
  async function updates(hashes, kind, version, from = '{}') {
    const all = JSON.parse(hashes), now = await modrinth('/version_files', { hashes: all, algorithm: 'sha1' }), out = [];
    // a finished release is never "updated" to a beta: each file gets only versions at least as finished as it is
    const steps = ['release', 'beta', 'alpha'];
    for (const [i, step] of steps.entries()) {
      const these = all.filter((h) => now[h] && (now[h].version_type ?? 'release') === step);
      if (!these.length) continue;
      const fresh = await modrinth('/version_files/update', { hashes: these, algorithm: 'sha1', loaders: KINDS[kind][1], game_versions: [version], version_types: steps.slice(0, i + 1) });
      for (const h of these) if (fresh[h] && fresh[h].id !== now[h].id) out.push({ ...extra(fresh[h], kind), replaces: h });
    }
    // those Modrinth does not know, which came from CurseForge: `from` is hash -> project there
    for (const [h, project] of Object.entries(JSON.parse(from))) {
      if (now[h]) continue;
      const list = await builds(project, kind, version), at = list.findIndex((v) => v.sha1 === h), step = at < 0 ? 0 : steps.indexOf(list[at].version_type);
      // one so old that it is not among them gets the newest release
      const v = (at < 0 ? list : list.slice(0, at)).find((one) => steps.indexOf(one.version_type) <= step && !byHand(one));
      if (v) out.push({ ...extra(v, kind), replaces: h });
    }
    return out;
  }

  // ---- CurseForge, through our server, which keeps the key it needs. What it says is turned into what Modrinth would say.

  const CURSE = 'https://slashclient.pl/v1/curseforge', CURSE_FABRIC_API = 'cf:306612', PAGES = 'https://www.curseforge.com/';
  // its sections, with their names in its addresses
  const SECTIONS = { mods: 6, packs: 12, shaders: 6552, modpacks: 4471, datapacks: 6945 }, NAMED = { 6: 'mc-mods', 12: 'texture-packs', 6552: 'shaders', 4471: 'modpacks', 6945: 'data-packs' };
  const isCurse = (project) => project.startsWith('cf:'), byHand = (v) => isCurse(v.project_id) && !v.files.length;

  async function curse(path, body) {
    const answer = await (body ? post(CURSE + path, body) : json({ url: CURSE + path }));
    if (answer.status === 503 || answer.status === 404 && path.startsWith('/mods/search')) throw new Problem(t('CurseForge jest teraz niedostępny w SlashClient. Modrinth działa normalnie.', 'CurseForge is not available in SlashClient now. Modrinth works as usual.'));
    if (answer.status === 429) throw new Problem(t('Za dużo pytań do CurseForge naraz. Spróbuj za minutę.', 'Too many questions to CurseForge at once. Try again in a minute.'));
    if (answer.status !== 200) throw new Problem(t(`CurseForge nie odpowiada (${answer.status}). Spróbuj za chwilę.`, `CurseForge does not answer (${answer.status}). Try again in a moment.`));
    return answer.body.data;
  }

  /** Many at once, in portions the server takes. */
  async function curseBulk(path, name, ids) {
    const all = [...new Set(ids)], out = [];
    for (let i = 0; i < all.length; i += 500) out.push(...await curse(path, { [name]: all.slice(i, i + 500) }));
    return out;
  }

  /** `slug` asks for the one project with this name in its address. */
  async function curseSearch(query, kind, version, offset, slug = '') {
    const q = query.trim(), one = games(kind, version);
    const found = await curse(`/mods/search?classId=${SECTIONS[kind]}&sortField=${q ? 2 : 6}&sortOrder=desc&pageSize=20&index=${Number(offset)}${q ? `&searchFilter=${encodeURIComponent(q.slice(0, 100))}` : ''}`
      + `${one.length === 1 ? `&gameVersion=${encodeURIComponent(one[0])}` : ''}${kind === 'mods' ? '&modLoaderType=4' : ''}${slug ? `&slug=${encodeURIComponent(slug)}` : ''}`);
    return found.map(curseFound).filter((f) => f.project !== CURSE_FABRIC_API);
  }

  function curseFound(m) {
    const icon = m.logo?.thumbnailUrl || m.logo?.url || '';
    return { project: `cf:${m.id}`, title: m.name, text: m.summary ?? '', author: m.authors?.[0]?.name ?? '', icon: icon.startsWith('https://media.forgecdn.net/') ? icon : '', downloads: Math.round(m.downloadCount ?? 0) };
  }

  /** These projects as a search shows them, in the same order, without those that are gone. */
  async function named(projects) {
    const all = JSON.parse(projects), curseIds = all.filter(isCurse).map((p) => Number(p.slice(3))), ids = all.filter((p) => !isCurse(p));
    // without one of the sites there is still what the other has
    const [ours, theirs] = await Promise.all([ids.length ? modrinth(`/projects?ids=${asked(ids)}`).catch(() => []) : [], curseBulk('/mods', 'modIds', curseIds).catch(() => [])]);
    const found = [...ours.map((p) => ({ project: p.id, title: p.title, text: p.description ?? '', author: '', icon: p.icon_url ?? '', downloads: p.downloads ?? 0 })), ...theirs.filter(Boolean).map(curseFound)];
    return all.flatMap((p) => found.find((f) => f.project === p) ?? []);
  }

  /** A project's page and the pictures its author put there: the chosen one first, then in the author's order. */
  async function about(project) {
    const https = (...all) => all.find((u) => typeof u === 'string' && u.startsWith('https://')) ?? '';
    const pictures = (all) => all.filter((p) => p.small).map((p) => ({ ...p, title: p.title ?? '', text: p.text ?? '' }));
    if (isCurse(project)) {
      if (!/^cf:\d{1,10}$/.test(project)) throw new Error(`bad project ${project}`);
      const m = await curse(`/mods/${project.slice(3)}`), page = m.links?.websiteUrl ?? '';
      return { page: page.startsWith(PAGES) ? page : '', pictures: pictures((m.screenshots ?? []).map((g) => ({ small: https(g.thumbnailUrl, g.url), full: https(g.url, g.thumbnailUrl), title: g.title, text: g.description }))) };
    }
    if (!/^[\w-]+$/.test(project)) throw new Error(`bad project ${project}`);
    const p = await modrinth(`/project/${project}`), all = (p.gallery ?? []).sort((a, b) => !!b.featured - !!a.featured || (a.ordering ?? 0) - (b.ordering ?? 0));
    return { page: `https://modrinth.com/${p.project_type ?? 'mod'}/${p.slug}`, pictures: pictures(all.map((g) => ({ small: https(g.url, g.raw_url), full: https(g.raw_url, g.url), title: g.title, text: g.description }))) };
  }

  /** A file as Modrinth describes a version; one without an address has no files. */
  function curseBuild(f) {
    const sha1 = String((f.hashes ?? []).find((h) => h.algo === 1)?.value ?? '').toLowerCase(), url = f.downloadUrl ?? '', name = f.fileName.split(/[\\/]/).pop();
    return {
      id: String(f.id), project_id: `cf:${f.modId}`, version_number: f.displayName || name, version_type: ['', 'release', 'beta', 'alpha'][f.releaseType] || 'release', date_published: f.fileDate ?? '',
      // games and loaders are in one list there
      game_versions: (f.gameVersions ?? []).filter((g) => /^\d/.test(g)), sha1, name,
      files: url.startsWith('https://') && sha1 ? [{ url, filename: name, primary: true, size: f.fileLength ?? 0, hashes: { sha1 } }] : [],
      dependencies: (f.dependencies ?? []).filter((d) => d.relationType === 3).map((d) => ({ project_id: `cf:${d.modId}`, dependency_type: 'required' })),
    };
  }

  async function curseBuilds(project, kind, wanted) {
    if (!/^cf:\d{1,10}$/.test(project)) throw new Error(`bad project ${project}`);
    const all = await curse(`/mods/${project.slice(3)}/files?pageSize=50${wanted.length === 1 ? `&gameVersion=${encodeURIComponent(wanted[0])}` : ''}${kind === 'mods' ? '&modLoaderType=4' : ''}`);
    return all.filter((f) => f.isAvailable !== false).map(curseBuild).filter((v) => v.game_versions.some((g) => wanted.includes(g))).sort((a, b) => (a.date_published < b.date_published ? 1 : -1));
  }

  /** What the player gets alone, and the page it is on. */
  function handOf(mod, v, folder) {
    const link = mod.links?.websiteUrl ?? '', page = link.startsWith(PAGES) ? link : NAMED[mod.classId] && mod.slug ? `${PAGES}minecraft/${NAMED[mod.classId]}/${mod.slug}` : `${PAGES}projects/${mod.id}`;
    return { project: v.project_id, title: mod.name || v.name, name: v.name, page: `${page.replace(/\/$/, '')}/download/${v.id}`, folder, sha1: v.sha1 };
  }
  const FOLDERS = { mods: 'mods', packs: 'resourcepacks', shaders: 'shaderpacks', datapacks: 'datapacks' };
  const curseHand = async (v, kind) => ({ url: '', ...handOf(await curse(`/mods/${v.project_id.slice(3)}`), v, FOLDERS[kind] ?? '') });

  /** A pack from CurseForge (its manifest.json) written like Modrinth's index of a pack, and the files the player has to get alone. */
  async function cursePack(m) {
    const wanted = (m.files ?? []).filter((f) => f.required !== false), loader = (m.minecraft.modLoaders ?? []).find((l) => l.primary) ?? m.minecraft.modLoaders?.[0];
    const index = { name: m.name, dependencies: { minecraft: m.minecraft.version, ...(loader?.id ? { [loader.id.replace(/-.*/, /^(fabric|quilt)-/.test(loader.id) ? '-loader' : '')]: loader.id.replace(/^\w+-/, '') } : {}) }, files: [] }, hands = [];
    // before anything is asked of CurseForge
    runs(index.dependencies);
    if (!wanted.length) return { index, hands };
    const [files, mods] = await Promise.all([curseBulk('/mods/files', 'fileIds', wanted.map((f) => f.fileID)), curseBulk('/mods', 'modIds', wanted.map((f) => f.projectID))]);
    for (const w of wanted) {
      const f = files.find((x) => x.id === w.fileID);
      if (!f) throw new Problem(t(`CurseForge nie zna już pliku z tej paczki (numer ${w.fileID}).`, `CurseForge no longer knows a file of this pack (number ${w.fileID}).`));
      const v = curseBuild(f), mod = mods.find((x) => x.id === w.projectID) ?? { id: w.projectID }, kind = Object.keys(SECTIONS).find((k) => SECTIONS[k] === mod.classId), folder = FOLDERS[kind] ?? 'mods';
      if (byHand(v)) hands.push(handOf(mod, v, folder));
      else index.files.push({ path: `${folder}/${v.name}`, project: v.project_id, hashes: { sha1: v.sha1 }, fileSize: v.files[0].size, downloads: [v.files[0].url] });
    }
    return { index, hands };
  }

  /** Newer versions of the pack a profile is from: for the game it has now, and for a newer game when there is one. */
  async function packUpdates(project, id, at, game) {
    let all = (await builds(project, 'modpacks', '')).filter((v) => v.id !== id && (v.date_published ?? '') > at && !byHand(v));
    if (all.some((v) => v.version_type === 'release')) all = all.filter((v) => v.version_type === 'release');
    const order = releases(), out = [];
    for (const some of [[game], order.slice(0, Math.max(0, order.indexOf(game)))]) {
      const v = some.map((g) => all.find((one) => one.game_versions.includes(g))).find(Boolean);
      if (v && !out.includes(v)) out.push(v);
    }
    return out.map(shown);
  }

  /** The pack a file from the phone is (by its hash), when it is one from Modrinth. */
  async function packOf(sha1) {
    const v = (await modrinth('/version_files', { hashes: [sha1], algorithm: 'sha1' }))[sha1];
    if (!v) return { project: '', title: '', id: '', number: '', at: '', files: [] };
    return { project: v.project_id, title: (await modrinth(`/project/${v.project_id}`)).title ?? '', id: v.id, number: v.version_number, at: v.date_published ?? '', files: [] };
  }

  /** What the mods with these hashes (JSON) need in the version `to`: a file each, nothing, or what cannot be had. */
  async function move(hashes, to, from = '{}') {
    const all = JSON.parse(hashes), now = await modrinth('/version_files', { hashes: all, algorithm: 'sha1' });
    const known = all.filter((h) => now[h]), fine = known.filter((h) => now[h].game_versions.includes(to)), ready = [];
    // a beta only for what has no finished version yet
    for (const types of [['release'], ['release', 'beta', 'alpha']]) {
      const left = known.filter((h) => !fine.includes(h) && !ready.some((r) => r.replaces === h));
      if (!left.length) break;
      const fresh = await modrinth('/version_files/update', { hashes: left, algorithm: 'sha1', loaders: KINDS.mods[1], game_versions: [to], version_types: types });
      for (const h of left) if (fresh[h]) ready.push({ ...extra(fresh[h], 'mods'), replaces: h });
    }
    const missing = known.filter((h) => !fine.includes(h) && !ready.some((r) => r.replaces === h)), curses = JSON.parse(from);
    for (const h of all.filter((one) => !now[one] && curses[one])) {
      const list = await builds(curses[h], 'mods', to), free = list.filter((v) => !byHand(v)), v = free.find((one) => one.version_type === 'release') ?? free[0];
      if (list.some((one) => one.sha1 === h)) fine.push(h); else if (v) ready.push({ ...extra(v, 'mods'), replaces: h }); else missing.push(h);
    }
    return { ready, fine, missing, unknown: all.filter((h) => !now[h] && !curses[h]) };
  }

  // ---- whether the mods of a profile fit each other, before the game is started (modcheck.ts of the launcher for a PC)

  // the game, the loader and what the launcher adds by itself; Fabric API is a few dozen mods called fabric-something
  const BUILT_IN = /^(minecraft|java|fabricloader|fabric-loader|mixinextras|fabric|fabric-api|slashclient[-_]hud|fabric-[\w-]+-v\d+|fabric-api-base|quilt_\w+|quilted_fabric_api|qsl|)$/;

  /** `list` (JSON): each jar's name, its own fabric.mod.json and those of the mods packed inside it. `missing` is the id of a mod to add; `off` (JSON): ids of those the player has switched off. */
  function modcheck(list, version, off = '[]') {
    // what Fabric calls a snapshot when it compares versions
    const game = version.replace('-snapshot-', '-alpha.').replace('-pre-', '-beta.').replace('-rc-', '-rc.');
    const read = (text) => { try { return JSON.parse(text); } catch { return null; } };
    const mods = JSON.parse(list).flatMap(({ file, own, inside }) => {
      const j = read(own);
      if (typeof j?.id !== 'string') return [];
      const versions = new Map();
      for (const one of [j, ...inside.map(read)]) {
        if (typeof one?.id !== 'string') continue;
        for (const id of [one.id, ...(Array.isArray(one.provides) ? one.provides : [])]) if (!versions.has(id)) versions.set(id, String(one.version ?? ''));
      }
      const needs = (o) => Object.entries(o && typeof o === 'object' ? o : {}).map(([id, r]) => ({ id, ranges: Array.isArray(r) ? r.map(String) : typeof r === 'string' ? [r] : ['*'] }));
      return [{ file, id: j.id, name: String(j.name ?? j.id), version: String(j.version ?? ''), versions, needs: needs(j.depends), breaks: needs(j.breaks) }];
    });
    const asleep = new Set(JSON.parse(off)), out = [], say = (text, stops, id = '') => out.push({ text, stops, missing: id });
    for (const id of new Set(mods.map((m) => m.id))) {
      const same = mods.filter((m) => m.id === id), files = same.map((m) => m.file).join(', ');
      if (same.length > 1) say(t(`${same[0].name} jest dwa razy: ${files}.`, `${same[0].name} is there twice: ${files}.`), true);
    }
    // a mod itself comes before copies of it packed in other mods
    const versions = new Map([...mods.flatMap((m) => [...m.versions]).reverse(), ...mods.map((m) => [m.id, m.version])]), names = new Map(mods.map((m) => [m.id, m.name]));
    for (const m of mods) {
      for (const n of m.needs) {
        const wants = n.ranges.filter((r) => r && r !== '*').join(t(' lub ', ' or ')), name = names.get(n.id) ?? n.id;
        if (n.id === 'minecraft') {
          if (fits(game, n.ranges) === false) say(t(`${m.name} nie działa z Minecraftem ${game} (potrzebuje ${wants}).`, `${m.name} does not work with Minecraft ${game} (it needs ${wants}).`), true);
        } else if (!BUILT_IN.test(n.id)) {
          const have = versions.get(n.id);
          if (have === undefined && asleep.has(n.id)) say(t(`${m.name} potrzebuje moda „${n.id}”, który jest wyłączony.`, `${m.name} needs the mod “${n.id}”, which is switched off.`), true, n.id);
          else if (have === undefined) say(t(`${m.name} potrzebuje moda „${n.id}”, którego brakuje.`, `${m.name} needs the mod “${n.id}”, which is missing.`), true, n.id);
          else if (have && fits(have, n.ranges) === false) say(t(`${m.name} potrzebuje „${name}” w wersji ${wants}, a jest ${have}.`, `${m.name} needs “${name}” in version ${wants}, and there is ${have}.`), false);
        }
      }
      for (const n of m.breaks) {
        const have = versions.get(n.id);
        if (BUILT_IN.test(n.id) || m.versions.has(n.id) || have === undefined) continue;
        if (!have || fits(have, n.ranges) !== false) say(t(`${m.name} nie działa razem z „${names.get(n.id) ?? n.id}”.`, `${m.name} does not work together with “${names.get(n.id) ?? n.id}”.`), true);
      }
    }
    // one line for a missing mod is enough, however many need it
    const seen = new Set();
    return out.filter((o) => { const k = o.missing ? `missing:${o.missing}` : o.text; return !seen.has(k) && seen.add(k); }).sort((a, b) => b.stops - a.stops);
  }

  /** "1.21.4", "0.9.2+mc1.21" and "26.1-rc1"; null for anything else. */
  function numbers(v) {
    const m = /^(\d+(?:\.\d+)*)(-.+)?$/.exec(v.trim().replace(/^v/, '').split('+')[0]);
    return m && { parts: m[1].split('.').map(Number), early: m[2]?.slice(1) ?? '' };
  }
  function order(a, b) {
    for (let i = 0; i < Math.max(a.parts.length, b.parts.length); i++) { const d = (a.parts[i] ?? 0) - (b.parts[i] ?? 0); if (d) return d; }
    // what follows the dash, "6.8.6" and "6.9.1" or "rc1" and "rc2", piece by piece with numbers before words; without it a version is newer
    if (!a.early || !b.early) return b.early.length - a.early.length;
    const x = a.early.split('.'), y = b.early.split('.'), whole = (s) => /^\d+$/.test(s);
    for (let i = 0; i < Math.min(x.length, y.length); i++) {
      if (x[i] === y[i]) continue;
      if (whole(x[i]) && whole(y[i])) return x[i] - y[i] || 0;
      return whole(x[i]) ? -1 : whole(y[i]) || x[i] > y[i] ? 1 : -1;
    }
    return x.length - y.length;
  }

  /** Whether a version is in one of `ranges`; null when that cannot be told, and then nobody is warned. */
  function fits(version, ranges) {
    const all = ranges.map((r) => inRange(version, r));
    return all.includes(true) ? true : !all.length || all.includes(null) ? null : false;
  }

  /** ">=1.21 <1.22", "~1.21.1", "1.21.x" or "*". */
  function inRange(version, range) {
    const have = numbers(version);
    let unsure = false;
    for (const one of range.trim().split(/\s+/).filter((r) => r && !/^[*xX]$/.test(r))) {
      const [, op, rest] = /^(>=|<=|>|<|=|~|\^)?(.*)$/.exec(one);
      // "1.21.2-" also takes what came before the finished 1.21.2
      const before = rest.endsWith('-'), target = before ? rest.slice(0, -1) : rest, open = /^(.*?)\.[xX*](\..*)?$/.exec(target), to = numbers(open?.[1] ?? target);
      if (!have || !to) { unsure = true; continue; }
      const c = order(have, to), same = have.parts.join('.') === to.parts.join('.'), below = (...parts) => order(have, { parts, early: '' }) < 0;
      const ok = open ? to.parts.every((n, i) => (have.parts[i] ?? 0) === n)
        : op === '>=' ? c >= 0 || before && same : op === '<=' ? c <= 0 : op === '>' ? c > 0 : op === '<' ? c < 0 && !(before && same)
        : op === '~' ? c >= 0 && below(to.parts[0], (to.parts[1] ?? 0) + 1) : op === '^' ? c >= 0 && below(to.parts[0] + 1) : c === 0;
      if (!ok) return false;
    }
    return unsure ? null : true;
  }

  /** The Modrinth project of the mod called `id` that has a version for this game; empty when there is none. */
  async function projectOf(id, version) {
    const alias = {
      cloth_config: 'cloth-config', architectury: 'architectury-api', yet_another_config_lib_v3: 'yacl', puzzleslib: 'puzzles-lib', forgeconfigapiport: 'forge-config-api-port',
      owo: 'owo-lib', 'cardinal-components-base': 'cardinal-components-api', resourcefullib: 'resourceful-lib', resourcefulconfig: 'resourceful-config', bookshelf: 'bookshelf-lib',
    }[id];
    for (const name of new Set([alias, id, id.replace(/_/g, '-')])) {
      if (!name || !/^[\w-]+$/.test(name)) continue;
      try { const all = await builds(name, 'mods', version); if (all.length) return all[0].project_id; } catch { /* the next name */ }
      try { const [one] = await curseSearch('', 'mods', version, 0, name); if (one) return one.project; } catch { /* the next name */ }
    }
    return '';
  }

  /** Stops at a pack this phone cannot play. */
  function runs(needs) {
    const version = needs.minecraft;
    if (!known.includes(version)) throw new Problem(t(`Ta paczka jest dla Minecrafta ${version}. Na iPhonie działają: ${releases().join(', ')}.`, `This pack is for Minecraft ${version}. An iPhone runs: ${releases().join(', ')}.`));
    if (Object.keys(needs).some((k) => k.includes('forge'))) throw new Problem(t('Na iPhonie działają na razie tylko paczki dla Fabrica i Quilta.', 'Only packs for Fabric and Quilt work on an iPhone for now.'));
  }

  // ---- the player's own options for Java

  const SIZE = /^-X(mx|ms|mn|ss)(\d+)([kmg]?)$/i;
  // those Java takes when it is started from an app and not from a command line
  const JAVA_KNOWN = /^(-D[^=\s]+(=.*)?|-XX:.+|-X(int|comp|mixed)|-X(log|share)(:.*)?|-(ea|da|esa|dsa)(:.*)?|-verbose(:.*)?|--(add-opens|add-exports|add-reads|add-modules|enable-native-access)=.+|--enable-preview)$/;
  // what the launcher itself says to Java; the size of the place for JIT is what iOS was asked for
  const JAVA_OURS = /^(-Djava\.(class\.path|ext\.dirs|home|library\.path|io\.tmpdir)|-Dslash|-Dorg\.lwjgl|-Djna|-Duser\.home|-XX:(Flags|VMOptionsFile|ReservedCodeCacheSize|InitialCodeCacheSize|StackShadowPages)=|-XX:[+-]SegmentedCodeCache)/;

  /** `args` for a start, without what would stop the game, which is in `wrong`. `memory`: what the launcher gives the game, in MB; the player's own -Xmx wins over it. */
  function javaArgs(text, memory) {
    const words = [];
    for (const [w] of text.matchAll(/(?:[^\s"]+|"[^"]*")+/g)) {
      const word = w.replace(/"/g, ''), last = words.at(-1);
      // `--add-opens a=b` is two on a command line and one here
      if (last && !word.startsWith('-') && last.startsWith('--') && !last.includes('=') && last !== '--enable-preview') words[words.length - 1] += `=${word}`; else words.push(word);
    }
    const size = (w) => { const m = SIZE.exec(w); return Number(m[2]) * { k: 1 / 1024, m: 1, g: 1024 }[m[3].toLowerCase()] || Number(m[2]) / 1048576; };
    const own = words.filter((w) => SIZE.test(w) && w.startsWith('-Xmx')).at(-1), most = own ? size(own) : Number(memory);
    // Java takes one of its garbage collectors, never two
    const collectors = [...new Set(words.filter((w) => /^-XX:\+Use\w+GC$/.test(w)))].slice(1);
    const wrong = words.filter((w) => {
      const m = SIZE.exec(w);
      if (!m) return !JAVA_KNOWN.test(w) || JAVA_OURS.test(w) || collectors.includes(w);
      return m[1] === 'mx' ? size(w) < 512 : m[1] === 'ss' ? size(w) < 0.5 || size(w) > 64 : size(w) > most || size(w) < 1;
    });
    const args = words.filter((w) => !wrong.includes(w));
    // one this Java does not know is skipped, not a reason to stop
    return { args: args.length ? ['-XX:+IgnoreUnrecognizedVMOptions', ...args] : [], wrong };
  }

  // ---- two actions on one key (keybinds.ts of the launcher for a PC)

  const ACTIONS = {
    attack: ['Atak / niszczenie', 'Attack/Destroy'], use: ['Użycie przedmiotu / stawianie bloku', 'Use Item/Place Block'], forward: ['Do przodu', 'Walk Forwards'], left: ['W lewo', 'Strafe Left'],
    back: ['Do tyłu', 'Walk Backwards'], right: ['W prawo', 'Strafe Right'], jump: ['Skok', 'Jump'], sneak: ['Skradanie', 'Sneak'], sprint: ['Sprint', 'Sprint'],
    drop: ['Upuszczenie przedmiotu', 'Drop Selected Item'], inventory: ['Ekwipunek', 'Open/Close Inventory'], chat: ['Czat', 'Open Chat'], playerlist: ['Lista graczy', 'List Players'],
    pickItem: ['Wybór bloku', 'Pick Block'], command: ['Polecenie', 'Open Command'], socialInteractions: ['Interakcje społeczne', 'Social Interactions Screen'], screenshot: ['Zrzut ekranu', 'Screenshot'],
    togglePerspective: ['Zmiana perspektywy', 'Toggle Perspective'], smoothCamera: ['Kamera filmowa', 'Toggle Cinematic Camera'], fullscreen: ['Pełny ekran', 'Full screen'],
    spectatorOutlines: ['Podświetlanie graczy (obserwator)', 'Highlight Players (Spectators)'], spectatorHotbar: ['Pasek obserwatora', 'Spectator Hotbar'],
    swapOffhand: ['Zamiana przedmiotu z drugą ręką', 'Swap Item With Offhand'], saveToolbarActivator: ['Zapis paska narzędzi', 'Save Hotbar Activator'],
    loadToolbarActivator: ['Wczytanie paska narzędzi', 'Load Hotbar Activator'], advancements: ['Postępy', 'Advancements'], quickActions: ['Szybkie akcje', 'Quick Actions'],
    toggleGui: ['Ukrycie interfejsu', 'Hide GUI'], toggleSpectatorShaderEffects: ['Efekty obserwatora', 'Spectator Shader Effects'], friends: ['Znajomi', 'Friends'],
    'debug.overlay': ['Ekran debugowania (F3)', 'Debug Screen (F3)'], 'debug.modifier': ['Klawisz kombinacji debugowania', 'Debug Modifier'],
  };
  const KEYS = {
    'left.shift': ['Lewy Shift', 'Left Shift'], 'right.shift': ['Prawy Shift', 'Right Shift'], 'left.control': ['Lewy Ctrl', 'Left Ctrl'], 'right.control': ['Prawy Ctrl', 'Right Ctrl'],
    'left.alt': ['Lewy Alt', 'Left Alt'], 'right.alt': ['Prawy Alt', 'Right Alt'], 'left.win': ['Lewy Win', 'Left Win'], 'right.win': ['Prawy Win', 'Right Win'], space: ['Spacja', 'Space'], tab: 'Tab',
    enter: 'Enter', escape: 'Esc', backspace: 'Backspace', 'caps.lock': 'Caps Lock', slash: '/', backslash: '\\', comma: ',', period: '.', semicolon: ';', apostrophe: '\'', minus: '-', equal: '=',
    'left.bracket': '[', 'right.bracket': ']', 'grave.accent': '`', insert: 'Insert', delete: 'Delete', home: 'Home', end: 'End', 'page.up': 'Page Up', 'page.down': 'Page Down',
    up: ['Strzałka w górę', 'Up arrow'], down: ['Strzałka w dół', 'Down arrow'], left: ['Strzałka w lewo', 'Left arrow'], right: ['Strzałka w prawo', 'Right arrow'], menu: 'Menu',
  };
  const actionOf = (action) => action.startsWith('key.') ? ACTIONS[action.slice(4)] ?? (/^key\.hotbar\.\d$/.test(action) ? [`Pasek szybkiego dostępu ${action.at(-1)}`, `Hotbar Slot ${action.at(-1)}`] : null) : null;
  const isGames = (action) => !!actionOf(action) || action.startsWith('key.debug.');
  // only matter while watching, and Mojang itself put them on the keys of others
  const WATCHING = ['key.spectatorHotbar', 'key.spectatorOutlines', 'key.toggleSpectatorShaderEffects'];
  // pressed together with F3, so they are in nobody's way; F3 itself is
  const withF3 = (action) => action.startsWith('key.debug.') && action !== 'key.debug.overlay';
  const FREE = [...'kjhuiyzvbnmrgoxcplf', ...[6, 7, 8, 9, 10, 12].map((n) => `f${n}`), ...Array.from({ length: 10 }, (_, i) => `keypad.${i}`),
    'left.bracket', 'right.bracket', 'semicolon', 'apostrophe', 'comma', 'period', 'minus', 'equal', 'grave.accent', 'insert', 'home', 'page.up', 'page.down', 'end'].map((k) => `key.keyboard.${k}`);

  function keyName(key, modifier = '') {
    const k = key.replace(/^key\.(keyboard|mouse)\./, ''), pad = k.startsWith('keypad.') ? k.slice(7) : '', named = (n) => (Array.isArray(KEYS[n]) ? t(...KEYS[n]) : KEYS[n]);
    const mouse = { left: ['Lewy przycisk myszy', 'Left mouse button'], right: ['Prawy przycisk myszy', 'Right mouse button'], middle: ['Środkowy przycisk myszy', 'Middle mouse button'] }[k] ?? [`Przycisk myszy ${k}`, `Mouse button ${k}`];
    const name = key.startsWith('key.mouse.') ? t(...mouse) : pad ? `Num ${named(pad) ?? pad.toUpperCase()}` : named(k) ?? (k.length <= 3 ? k.toUpperCase() : k.replace(/\./g, ' '));
    return (modifier ? `${{ SHIFT: 'Shift', CONTROL: 'Ctrl', ALT: 'Alt' }[modifier] ?? modifier} + ` : '') + name;
  }

  /** The actions of options.txt that share a key. Those of the game and of our mod stay, or else the first one; `to` is a free key for the others; `fixes` are for all at once. `mod` ones may have a better name in their mod's file. */
  function keys(text) {
    const all = [...text.matchAll(/^key_([^:\r\n]+):([^:\s]+)(:\w*)?[ \t]*\r?$/gm)].map((m) => ({ action: m[1], key: m[2], modifier: m[3] && m[3] !== ':NONE' ? m[3].slice(1) : '' })), groups = new Map();
    for (const b of all) if (b.key !== 'key.keyboard.unknown' && !withF3(b.action)) groups.set(`${b.key}|${b.modifier}`, [...groups.get(`${b.key}|${b.modifier}`) ?? [], b]);
    const used = new Set(all.filter((b) => !withF3(b.action)).map((b) => b.key)), free = FREE.filter((k) => !used.has(k)), clashes = [], fixes = {};
    let next = 0;
    // the buttons on the screen press the usual keys of the game and of our mod, so those two stay where they are; they share a few keys on purpose, like C
    const rank = (a) => (isGames(a) ? 0 : a.startsWith('key.slashclient-hud.') ? 1 : 2);
    for (const list of groups.values()) {
      let actions = list.map((b) => b.action);
      if (actions.every(isGames)) actions = actions.filter((a) => !WATCHING.includes(a));
      if (actions.length < 2 || actions.every((a) => rank(a) < 2)) continue;
      actions.sort((a, b) => rank(a) - rank(b));
      const stay = Math.max(1, actions.filter((a) => rank(a) < 2).length);
      for (const a of actions.slice(stay)) if (next < free.length) fixes[a] = free[next++];
      clashes.push({ key: keyName(list[0].key, list[0].modifier), actions: actions.map((a, i) => {
        const parts = a.replace(/^key\./, '').split('.'), to = i >= stay && free[i - stay] || '';
        return { action: a, name: actionOf(a) ? t(...actionOf(a)) : parts.length < 2 ? parts[0] : `${parts[0]}: ${parts.slice(1).join(' ').replace(/[_-]/g, ' ')}`, mod: !isGames(a), to, toName: to && keyName(to) };
      }) });
    }
    return { count: all.length, clashes, fixes };
  }

  /** options.txt with these actions (JSON: action -> key) on new keys; every other line stays to the letter. */
  function moveKeys(text, to) {
    const keys = JSON.parse(to);
    return text.replace(/^key_([^:\r\n]+):([^:\s]+)(:\w*)?[ \t]*$/gm, (line, action, _, modifier) => (Object.hasOwn(keys, action) ? `key_${action}:${keys[action]}${modifier === undefined ? '' : ':NONE'}` : line));
  }

  /** Servers joined, from the game's log, with the time in each: until the next one, or the end of the log. */
  function joined(log) {
    const clock = (line) => { const m = /^\[(\d\d):(\d\d):(\d\d)\]/.exec(line); return m ? m[1] * 3600 + m[2] * 60 + Number(m[3]) : null; };
    const lines = log.split('\n'), joins = [], sum = new Map();
    let last = null;
    for (const line of lines) {
      const at = clock(line), m = /^\[[\d:]{8}\] \[[^\]]*\]: Connecting to ([^,\s]+), (\d+)\r?$/.exec(line);
      if (at !== null) last = at;
      if (m && at !== null) joins.push([m[1] + (m[2] === '25565' ? '' : `:${m[2]}`), at]);
    }
    joins.forEach(([name, at], i) => sum.set(name, (sum.get(name) ?? 0) + (((joins[i + 1]?.[1] ?? last) - at + 86400) % 86400) * 1000));
    return [...sum].map(([name, ms]) => ({ name, ms }));
  }

  // ---- whether a file of settings can be read (configFormats.ts of the launcher for a PC)

  function position(text, index) {
    const before = text.slice(0, index);
    const line = before.split("\n").length;
    return { line, column: index - before.lastIndexOf("\n") };
  }
  class ParseError extends Error {
    constructor(message, index) {
      super(message);
      this.index = index;
    }
    index;
  }
  function checkJson(text, json5) {
    let i = text.charCodeAt(0) === 65279 ? 1 : 0;
    const fail = (message, at = i) => {
      throw new ParseError(message, at);
    };
    const space = () => {
      for (; ; ) {
        const c = text[i];
        if (c === " " || c === "	" || c === "\n" || c === "\r" || json5 && (c === "\v" || c === "\f" || c === " " || c === "\uFEFF")) i++;
        else if (c === "/" && text[i + 1] === "/") {
          while (i < text.length && text[i] !== "\n") i++;
        } else if (c === "/" && text[i + 1] === "*") {
          const end = text.indexOf("*/", i + 2);
          if (end < 0) fail(t("Niezamknięty komentarz", "Unclosed comment"));
          i = end + 2;
        } else return;
      }
    };
    const string = () => {
      const quote = text[i];
      const start = i++;
      while (i < text.length && text[i] !== quote) {
        const c = text[i];
        if (c === "\n" || !json5 && c === "\r") fail(t("Niezamknięty tekst", "Unclosed string"), start);
        if (c === "\\") {
          i++;
          if (json5 && (text[i] === "\n" || text[i] === "\r")) {
            i += text[i] === "\r" && text[i + 1] === "\n" ? 2 : 1;
            continue;
          }
          if (!json5 && !/["\\/bfnrtu]/.test(text[i] ?? "")) fail(t("Nieprawidłowy znak po \\", "Invalid character after \\"));
          if (text[i] === "u" && !/^[\da-fA-F]{4}$/.test(text.slice(i + 1, i + 5))) fail(t("Nieprawidłowy znak po \\", "Invalid character after \\"));
        }
        i++;
      }
      if (i >= text.length) fail(t("Niezamknięty tekst", "Unclosed string"), start);
      i++;
    };
    const number = () => {
      const re = json5 ? /[+-]?(?:Infinity|NaN|0[xX][\da-fA-F]+|(?:\d+\.?\d*|\.\d+)(?:[eE][+-]?\d+)?)/y : /-?(?:0|[1-9]\d*)(?:\.\d+)?(?:[eE][+-]?\d+)?/y;
      re.lastIndex = i;
      const m = re.exec(text);
      if (!m) fail(t(`Nieoczekiwany znak „${text[i]}”`, `Unexpected character “${text[i]}”`));
      i += m[0].length;
      if (/[\w.]/.test(text[i] ?? "")) fail(t(`Nieoczekiwany znak „${text[i]}”`, `Unexpected character “${text[i]}”`));
    };
    const word = (w) => {
      if (text.startsWith(w, i) && !/[\w$]/.test(text[i + w.length] ?? "")) {
        i += w.length;
        return true;
      }
      return false;
    };
    const key = () => {
      if (text[i] === '"' || json5 && text[i] === "'") return string();
      if (json5) {
        const m = /[A-Za-z_$][\w$]*/y;
        m.lastIndex = i;
        const found = m.exec(text);
        if (found) {
          i += found[0].length;
          return;
        }
      }
      fail(json5 ? t("Oczekiwano nazwy klucza", "Expected a key name") : t("Oczekiwano nazwy klucza w cudzysłowie", "Expected a key name in double quotes"));
    };
    const list = (close, item) => {
      i++;
      space();
      if (text[i] === close) {
        i++;
        return;
      }
      for (; ; ) {
        item();
        space();
        if (text[i] === ",") {
          i++;
          space();
          if (text[i] === close) {
            if (!json5) fail(t(`Zbędny przecinek przed „${close}”`, `Trailing comma before “${close}”`));
            i++;
            return;
          }
          continue;
        }
        if (text[i] === close) {
          i++;
          return;
        }
        if (i >= text.length) fail(t(`Plik kończy się przed „${close}”`, `The file ends before “${close}”`));
        fail(t(`Oczekiwano „,” albo „${close}”`, `Expected “,” or “${close}”`));
      }
    };
    const value = () => {
      space();
      const c = text[i];
      if (c === void 0) fail(t("Nieoczekiwany koniec pliku", "Unexpected end of file"));
      if (c === "{") {
        return list("}", () => {
          key();
          space();
          if (text[i] !== ":") fail(t("Oczekiwano „:”", "Expected “:”"));
          i++;
          value();
        });
      }
      if (c === "[") return list("]", value);
      if (c === '"' || json5 && c === "'") return string();
      if (word("true") || word("false") || word("null")) return;
      if (/[\d.+-]/.test(c) || json5 && (text.startsWith("Infinity", i) || text.startsWith("NaN", i))) return number();
      fail(t(`Nieoczekiwany znak „${c}”`, `Unexpected character “${c}”`));
    };
    try {
      space();
      if (i >= text.length) return void 0;
      value();
      space();
      if (i < text.length) fail(t(`Nieoczekiwany znak „${text[i]}” po końcu danych`, `Unexpected character “${text[i]}” after the end of the data`));
      return void 0;
    } catch (err) {
      if (!(err instanceof ParseError)) throw err;
      return { ...position(text, Math.min(err.index, text.length)), message: err.message };
    }
  }
  function checkToml(text) {
    let i = 0;
    const fail = (message, at = i) => {
      throw new ParseError(message, at);
    };
    const BARE = /[A-Za-z0-9_-]+/y;
    const hspace = () => {
      while (text[i] === " " || text[i] === "	") i++;
    };
    const comment = () => {
      if (text[i] === "#") while (i < text.length && text[i] !== "\n") i++;
    };
    const anySpace = () => {
      for (; ; ) {
        hspace();
        comment();
        if (text[i] === "\n" || text[i] === "\r") i++;
        else return;
      }
    };
    const endOfLine = () => {
      hspace();
      comment();
      if (text[i] === "\r") i++;
      if (i < text.length && text[i] !== "\n") fail(t("Oczekiwano końca linii", "Expected the end of the line"));
      i++;
    };
    const stringAt = () => {
      const start = i;
      for (const q2 of ['"""', "'''"]) {
        if (text.startsWith(q2, i)) {
          const end = text.indexOf(q2, i + 3);
          if (end < 0) fail(t("Niezamknięty tekst", "Unclosed string"), start);
          i = end + 3;
          while (text[i] === q2[0]) i++;
          return text.slice(start + 3, end);
        }
      }
      const q = text[i++];
      while (i < text.length && text[i] !== q) {
        if (text[i] === "\n") fail(t("Niezamknięty tekst", "Unclosed string"), start);
        if (q === '"' && text[i] === "\\") {
          i++;
          if (!/[btnfr"\\uUe]/.test(text[i] ?? "")) fail(t("Nieprawidłowy znak po \\", "Invalid character after \\"));
        }
        i++;
      }
      if (i >= text.length) fail(t("Niezamknięty tekst", "Unclosed string"), start);
      i++;
      return text.slice(start + 1, i - 1);
    };
    const keyPart = () => {
      if (text[i] === '"' || text[i] === "'") {
        if (text.startsWith('"""', i) || text.startsWith("'''", i)) fail(t("Oczekiwano nazwy klucza", "Expected a key name"));
        return stringAt();
      }
      BARE.lastIndex = i;
      const m = BARE.exec(text);
      if (!m) fail(t("Oczekiwano nazwy klucza", "Expected a key name"));
      i += m[0].length;
      return m[0];
    };
    const dottedKey = () => {
      const parts = [keyPart()];
      for (; ; ) {
        hspace();
        if (text[i] !== ".") return parts;
        i++;
        hspace();
        parts.push(keyPart());
      }
    };
    const value = () => {
      const c = text[i];
      if (c === '"' || c === "'") {
        stringAt();
        return;
      }
      if (c === "[") {
        i++;
        anySpace();
        while (text[i] !== "]") {
          if (i >= text.length) fail(t(`Plik kończy się przed „${"]"}”`, `The file ends before “${"]"}”`));
          value();
          anySpace();
          if (text[i] === ",") {
            i++;
            anySpace();
          } else if (text[i] !== "]") fail(t(`Oczekiwano „,” albo „${"]"}”`, `Expected “,” or “${"]"}”`));
        }
        i++;
        return;
      }
      if (c === "{") {
        i++;
        hspace();
        const seen = /* @__PURE__ */ new Set();
        if (text[i] === "}") {
          i++;
          return;
        }
        for (; ; ) {
          const at = i;
          const k = dottedKey().join(".");
          if (seen.has(k)) fail(t(`Klucz „${k}” jest już zdefiniowany`, `The key “${k}” is already defined`), at);
          seen.add(k);
          hspace();
          if (text[i] !== "=") fail(t("Oczekiwano „=”", "Expected “=”"));
          i++;
          hspace();
          value();
          hspace();
          if (text[i] === ",") {
            i++;
            hspace();
            continue;
          }
          if (text[i] === "}") {
            i++;
            return;
          }
          fail(t(`Oczekiwano „,” albo „${"}"}”`, `Expected “,” or “${"}"}”`));
        }
      }
      const m = /[^\s,\]}#]+(?: \d{2}:\d{2}[^\s,\]}#]*)?/y;
      m.lastIndex = i;
      const found = m.exec(text)?.[0];
      if (!found) fail(t("Oczekiwano wartości", "Expected a value"));
      const ok = /^(?:true|false|[+-]?(?:inf|nan)|[+-]?(?:0x[\da-fA-F](?:_?[\da-fA-F])*|0o[0-7](?:_?[0-7])*|0b[01](?:_?[01])*|(?:0|[1-9](?:_?\d)*)(?:\.\d(?:_?\d)*)?(?:[eE][+-]?\d(?:_?\d)*)?)|\d{4}-\d{2}-\d{2}(?:[Tt ]\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:[Zz]|[+-]\d{2}:\d{2})?)?|\d{2}:\d{2}(?::\d{2}(?:\.\d+)?)?)$/.test(found);
      if (!ok) fail(t(`Nieprawidłowa wartość „${found}” (tekst musi być w cudzysłowie)`, `Invalid value “${found}” (text must be in quotes)`));
      i += found.length;
    };
    const tables = /* @__PURE__ */ new Set();
    const keys = /* @__PURE__ */ new Set();
    let table = "";
    try {
      if (text.charCodeAt(0) === 65279) i = 1;
      while (i < text.length) {
        hspace();
        if (text[i] === "#" || text[i] === "\n" || text[i] === "\r") {
          endOfLine();
          continue;
        }
        if (i >= text.length) break;
        const at = i;
        if (text[i] === "[") {
          const array = text[i + 1] === "[";
          i += array ? 2 : 1;
          hspace();
          const name2 = dottedKey().join(".");
          hspace();
          if (!text.startsWith(array ? "]]" : "]", i)) fail(t(`Oczekiwano „${array ? "]]" : "]"}”`, `Expected “${array ? "]]" : "]"}”`));
          i += array ? 2 : 1;
          if (!array) {
            if (tables.has(name2) || keys.has(name2)) fail(t(`Tabela „${name2}” jest już zdefiniowana`, `The table “${name2}” is already defined`), at);
            tables.add(name2);
          }
          if (array) {
            for (const k of [...keys]) if (k.startsWith(`${name2}.`)) keys.delete(k);
          }
          table = name2;
          endOfLine();
          continue;
        }
        const name = [table, ...dottedKey()].filter(Boolean).join(".");
        if (keys.has(name) || tables.has(name)) fail(t(`Klucz „${name}” jest już zdefiniowany`, `The key “${name}” is already defined`), at);
        keys.add(name);
        hspace();
        if (text[i] !== "=") fail(t("Oczekiwano „=”", "Expected “=”"));
        i++;
        hspace();
        value();
        endOfLine();
      }
      return void 0;
    } catch (err) {
      if (!(err instanceof ParseError)) throw err;
      return { ...position(text, Math.min(err.index, text.length)), message: err.message };
    }
  }

  /** Where a file of this name does not parse, in words for the player; empty when it does, or when nobody can tell (`checked` is false then). */
  function configProblem(path, text) {
    const end = path.toLowerCase().split('.').at(-1), json = { json: false, mcmeta: false, json5: true, jsonc: true }[end];
    const p = json !== undefined ? checkJson(text, json) : end === 'toml' ? checkToml(text) : undefined;
    return { checked: json !== undefined || end === 'toml', problem: p ? t(`Linia ${p.line}, kolumna ${p.column}: `, `Line ${p.line}, column ${p.column}: `) + p.message : '' };
  }

  /** What a modpack (its modrinth.index.json) wants: the version of the game and the files to download. */
  async function pack(text) {
    const notOne = () => new Problem(t('To nie jest paczka modów z Modrinth (.mrpack) ani z CurseForge (.zip).', 'This is not a modpack from Modrinth (.mrpack) or CurseForge (.zip).'));
    let index, hands = [], parts = ['overrides/', 'client-overrides/'];
    try { index = JSON.parse(text); } catch { throw notOne(); }
    if (index?.manifestType === 'minecraftModpack' && index.minecraft?.version) {
      parts = [`${String(index.overrides ?? '').replace(/^\/+|\/+$/g, '') || 'overrides'}/`];
      ({ index, hands } = await cursePack(index));
    }
    if (!index?.dependencies?.minecraft || !Array.isArray(index.files)) throw notOne();
    runs(index.dependencies);
    const version = index.dependencies.minecraft;
    const files = [];
    for (const f of index.files) {
      if (f.env?.client === 'unsupported') continue;
      const path = f.path.replace(/\\/g, '/'), url = f.downloads.find((u) => u.startsWith('https://')), sha1 = f.hashes.sha1.toLowerCase();
      if (!url || !/^[0-9a-f]{40}$/.test(sha1) || path.split('/').some((p) => ['', '.', '..'].includes(p))) throw new Error(`bad file ${path}`);
      const project = f.project ?? url.match(/^https:\/\/cdn\.modrinth\.com\/data\/([A-Za-z0-9]+)\//)?.[1] ?? '';
      // the launcher's own, and what it keeps in a profile itself
      if ([FABRIC_API, CURSE_FABRIC_API].includes(project) || ['profile.json', 'modrinth.json', 'modpack.json', 'manual.json'].includes(path)) continue;
      files.push({ path, url, sha1, project, size: f.fileSize ?? 0 });
    }
    return { version, loader: index.dependencies['fabric-loader'] ? '' : index.dependencies['quilt-loader'] ? 'quilt' : 'plain', name: String(index.name ?? '').trim().slice(0, 40), files, hands, parts };
  }

  /** The list for a profile saved to a file: what Modrinth has goes in as links, and the rest the app packs whole. */
  async function savedPack(name, version, list, loader = '') {
    const files = JSON.parse(list);
    let known = {};
    // without a connection the pack just carries everything
    try { if (files.length) known = await modrinth('/version_files', { hashes: files.map((f) => f.sha1), algorithm: 'sha1' }); } catch { /* as above */ }
    const links = files.flatMap((f) => {
      const url = known[f.sha1]?.files?.find((x) => x.hashes?.sha1 === f.sha1)?.url;
      return url?.startsWith('https://') ? [{ path: f.path, hashes: { sha1: f.sha1, sha512: f.sha512 }, env: { client: 'required', server: 'required' }, downloads: [url], fileSize: f.size }] : [];
    });
    return {
      linked: links.map((l) => l.path),
      index: JSON.stringify({ formatVersion: 1, game: 'minecraft', versionId: '1.0.0', name, summary: t('Profil wyeksportowany z SlashClient', 'Profile exported from SlashClient'), files: links, dependencies: { minecraft: version, ...(loader === 'plain' ? {} : ofQuilt(loader) ? { 'quilt-loader': numberOf(loader) || await newestQuilt(version) } : { 'fabric-loader': loader || LOADER }) } }, null, 2),
    };
  }

  // ---- servers, from the owner's list (api.slash3rss.dev)

  const LIST = 'https://api.slash3rss.dev';
  const text = (v) => (typeof v === 'string' ? v.trim() : ''), number = (v) => (Number.isFinite(v) ? Math.max(0, Math.round(v)) : 0), words = (v) => (Array.isArray(v) ? v.filter((x) => typeof x === 'string') : []);
  const web = (v) => (/^https:\/\/[^\s"<>\\]+$/.test(text(v)) ? text(v) : '');

  function server(j) {
    const id = text(j.id) || text(j._id), ip = text(j.ip);
    // its address goes to the game as it is, so it must be one
    if (!/^[\w.:-]{1,100}$/.test(id) || !/^[\p{L}\p{N}][\p{L}\p{N}._-]{0,252}(:\d{1,5})?$/u.test(ip)) return null;
    return {
      id, ip, name: text(j.customName) || text(j.name) || ip, description: text(j.customDescription) || text(j.description), motd: words(j.motdClean).map((l) => l.trim()).filter(Boolean).join('\n'),
      modes: words(j.modes), versions: words(j.versions), votes: number(j.votes), players: number(j.playersOnline), most: number(j.playersMax), online: j.online === true, promoted: j.promoted === true,
      icon: j.hasIcon ? `${LIST}/servers/${id}/icon` : '', banner: j.hasBanner ? `${LIST}/servers/${id}/banner` : '', website: web(j.website), discord: web(j.discord),
    };
  }

  async function servers() {
    const seen = new Set();
    return (await get(`${LIST}/servers`)).map(server).filter((s) => s && !seen.has(s.id) && seen.add(s.id));
  }

  /** What only a server's own page says; `bars` are players on average in equal parts of the last days, 0 where the list knows nothing. */
  async function serverMore(id) {
    if (!/^[\w.:-]{1,100}$/.test(id)) throw new Error(`bad server ${id}`);
    const at = `${LIST}/servers/${id}`, [page, history, reviews] = await Promise.all([get(at), get(`${at}/history`).catch(() => []), get(`${at}/reviews`).catch(() => [])]);
    const now = Date.now(), bars = {};
    for (const [days, parts] of [[1, 24], [7, 42], [30, 30]]) {
      const span = days * 864e5, sums = Array.from({ length: parts }, () => [0, 0]);
      for (const h of history) {
        const i = Math.floor(((Date.parse(h.timestamp) - now + span) * parts) / span);
        if (i >= 0 && i < parts) { sums[i][0] += number(h.playersOnline); sums[i][1]++; }
      }
      bars[days] = sums.map(([sum, n]) => (n ? sum / n : 0));
    }
    return {
      views: number(page.views), record: number(page.peakPlayersRecord), since: text(page.createdAt).slice(0, 10), bars,
      reviews: reviews.slice(0, 50).map((r) => {
        const who = r.user ?? r, face = /^\d{5,25}$/.test(who.discordId) && /^(a_)?[0-9a-f]{32}$/.test(who.avatar);
        return { user: (text(who.username) || '?').slice(0, 40), picture: face ? `https://cdn.discordapp.com/avatars/${who.discordId}/${who.avatar}.png?size=64` : '', rating: Math.min(5, number(r.rating)), text: text(r.content).slice(0, 2000), date: text(r.createdAt).slice(0, 10) };
      }),
    };
  }

  const api = { servers, server: serverMore, search, named, about, versionsOf, pick, pack, savedPack, updates, move, modcheck, projectOf, packUpdates, packOf, javaArgs, loaders, keys, moveKeys, joined, configProblem, weak, ended, versions, startCode, poll, refresh, plan, objects, options, hud };

  return {
    setPolish(yes) { polish = yes; },
    // for core/wiki.js, which adds its own to what the app can call
    t, http,
    more(all) {
      for (const [name, f] of Object.entries(all)) api[name] = (...args) => f(...args).catch((e) => { throw e.constructor === Error ? new Problem(e.message) : e; });
    },
    /** Called by the app: `args` are texts, the answer goes to `ok` as JSON, or to `fail` as words for the player. */
    run(name, args, ok, fail) {
      Promise.resolve().then(() => api[name](...args)).then((r) => ok(JSON.stringify(r)), (e) => fail(e instanceof Problem ? e.message : `${t('Coś poszło nie tak', 'Something went wrong')}: ${e.message}`));
    },
  };
})();
