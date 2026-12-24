// The friends server for the tests: the real one from the SlashClient repository, whose GitHub, Google, Discord and Microsoft
// are made up here, so nothing goes to them; `code` in the browser's way back is who signs in.
// node tools/social.mjs <SlashClient>/server <folder for its data> [port] [seed]; `seed` puts in Notch with a friend, a clan and a
// community, to have something on the pictures.
import { mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [server, data, port = '8811', seed] = process.argv.slice(2);
const { createApp } = await import(pathToFileURL(resolve(server, 'src/app.ts')).href);
mkdirSync(data, { recursive: true });

const claims = (c) => ({ id_token: `x.${Buffer.from(JSON.stringify(c)).toString('base64url')}.y` });
const asked = new Map();
const fetchImpl = async (input, init) => {
  const to = String(input), form = new URLSearchParams(String(init?.body ?? ''));
  if (to.endsWith('/devicecode')) return Response.json({ device_code: `d${asked.size}`, user_code: `CODE${asked.size}`, verification_uri: 'https://www.microsoft.com/link', interval: 0, expires_in: 900 });
  if (to.includes('microsoftonline.com')) {
    // the code is typed after a few questions
    const n = (asked.get(form.get('device_code')) ?? 0) + 1;
    asked.set(form.get('device_code'), n);
    return n < 4 ? Response.json({ error: 'authorization_pending' }, { status: 400 }) : Response.json(claims({ sub: 'ms-1', name: 'Jan Kowalski' }));
  }
  if (to === 'https://oauth2.googleapis.com/token') return Response.json(claims({ sub: form.get('code'), name: form.get('code') }));
  if (to === 'https://github.com/login/oauth/access_token') return Response.json({ access_token: form.get('code') });
  if (to === 'https://api.github.com/user') {
    const who = init.headers.Authorization.slice(7);
    return Response.json({ id: who, login: who });
  }
  throw new Error(`not made up: ${to}`);
};
const both = { clientId: 'id', clientSecret: 'secret' };
const app = createApp({
  dbFile: join(data, 'social.db'), publicUrl: `http://localhost:${port}`, allowDevLogin: true, loginsPerMinute: 1000, webDir: resolve(server, 'web'),
  oauth: { discord: both, microsoft: both, google: both, github: both }, fetchImpl,
});
await new Promise((ok) => app.server.listen(Number(port), ok));
if (seed) {
  const sign = async (name) => {
    const send = async (token, path, body = {}) => {
      const res = await fetch(`http://localhost:${port}${path}`, { method: 'POST', headers: { 'Content-Type': 'application/json', ...(token && { Authorization: `Bearer ${token}` }) }, body: JSON.stringify(body) });
      const j = await res.json();
      if (!res.ok) throw new Error(`${path}: ${j.error}`);
      return j;
    };
    const { token, user } = await send('', '/v1/auth/dev', { name });
    return { id: user.id, call: (path, body) => send(token, path, body) };
  };
  const notch = await sign('Notch'), ola = await sign('Ola'), kuba = await sign('Kuba');
  for (const one of [ola, kuba]) await one.call('/v1/friends/requests', { handle: 'Notch' });
  await notch.call(`/v1/friends/requests/${ola.id}/accept`);
  await ola.call(`/v1/messages/${notch.id}`, { text: 'Hej! Gramy dziś na SkyUp?' });
  await notch.call(`/v1/messages/${ola.id}`, { text: 'Jasne, za godzinę' });
  await ola.call('/v1/waypoints', { to: [notch.id], name: 'Baza', x: 120, y: 64, z: -340, dimension: 'minecraft:overworld', world: 'server:skyup.pl' });
  await ola.call('/v1/me/popular', {
    content: [['modrinth', 'AANobbMI'], ['modrinth', 'mOgUt4GM'], ['curseforge', '238222']].map(([source, id]) => ({ source, id, type: 'mod', loader: 'fabric', gameVersion: '26.3' })),
    servers: [{ address: 'skyup.pl', at: Date.now() }],
  });
  await notch.call('/v1/clans', { tag: 'TEST', name: 'Klan testowy' });
  const { community } = await notch.call('/v1/communities', { name: 'Testowa', tag: '', description: 'Do zrzutów', visibility: 'public', joinMode: 'open' });
  const { link } = await notch.call(`/v1/communities/${community.id}/links`, { minutes: 1440, uses: 5 });
  await ola.call(`/v1/communities/links/${link.url.split('/').pop()}/join`);
  const mine = await (await fetch(`http://localhost:${port}/v1/communities/mine`, { headers: { Authorization: `Bearer ${(await (await fetch(`http://localhost:${port}/v1/auth/dev`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: '{"name":"Ola"}' })).json()).token}` } })).json();
  const room = `/v1/communities/${community.id}/channels/${mine.communities[0].channels.find((c) => c.canPost).id}/messages`;
  const { message } = await ola.call(room, { text: 'Cześć wszystkim!' });
  await notch.call(`${room}/${message.id}/reactions`, { emoji: '🔥', on: true });
}
console.log(`http://localhost:${port}`);
