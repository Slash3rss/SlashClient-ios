// The friends server for the tests: the real one from the SlashClient repository, whose GitHub, Google, Discord and Microsoft
// are made up here, so nothing goes to them; `code` in the browser's way back is who signs in.
// node tools/social.mjs <SlashClient>/server <folder for its data> [port]
import { mkdirSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [server, data, port = '8811'] = process.argv.slice(2);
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
app.server.listen(Number(port), () => console.log(`http://localhost:${port}`));
