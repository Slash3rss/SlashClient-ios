// Makes what games from before 1.13 need, into mods/: node tools/lwjgl2.mjs. They know only LWJGL 2, so lwjgl2.jar offers it on top of
// LWJGL 3: classes of ours, and those of LWJGL 3 with what only LWJGL 2 had added at their end. applet.jar: for games before 1.6.
import fs from 'node:fs'; import path from 'node:path'; import { execFileSync } from 'node:child_process';
const bin = `${process.env.JAVA_HOME}/bin/`, L2 = 'build/lwjgl2', out = 'mods', jars = ['lwjgl', 'lwjgl-glfw', 'lwjgl-opengl', 'lwjgl-openal'];
const run = (c, ...a) => execFileSync(bin + c, a, { stdio: ['ignore', 'inherit', 'inherit'] });
const get = async (file, url) => { const r = await fetch(`https://repo1.maven.org/maven2/${url}`); if (!r.ok) throw new Error(`${r.status} ${url}`); fs.writeFileSync(`${L2}/${file}`, Buffer.from(await r.arrayBuffer())); };
fs.rmSync(L2, { recursive: true, force: true }); fs.mkdirSync(`${L2}/classes`, { recursive: true }); fs.mkdirSync(`${L2}/desktop`); fs.mkdirSync(out, { recursive: true });
for (const m of jars) await get(`${m}.jar`, `org/lwjgl/${m}/3.3.3/${m}-3.3.3.jar`);
await get('jsr305.jar', 'com/google/code/findbugs/jsr305/3.0.2/jsr305-3.0.2.jar');
const sources = [];
for (const [m, names] of [['opengl', ['GL11', 'GL15', 'GL20', 'GL21', 'ARBShaderObjects', 'ARBOcclusionQuery']], ['openal', ['AL', 'AL10']]]) {
  await get(`${m}-sources.jar`, `org/lwjgl/lwjgl-${m}/3.3.3/lwjgl-${m}-3.3.3-sources.jar`);
  for (const n of names) {
    const p = `org/lwjgl/${m}/${n}.java`;
    run('jar', '--extract', '--file', `${L2}/${m}-sources.jar`, '--dir', L2, p);
    const s = fs.readFileSync(`${L2}/${p}`, 'utf8').replace(/ {4}static void destroy\(\) \{[^}]*\}/, '');
    fs.writeFileSync(`${L2}/${p}`, `${s.slice(0, s.lastIndexOf('}'))}\n    // ---- of SlashClient, not of LWJGL\n\n${fs.readFileSync(`lwjgl2/more/${n}.java`, 'utf8')}}\n`);
    sources.push(`${L2}/${p}`);
  }
}
for (const f of fs.readdirSync('lwjgl2/new', { recursive: true })) if (f.endsWith('.java')) sources.push(path.join('lwjgl2/new', f));
run('javac', '--release', '8', '-Xlint:-options', '-nowarn', '-encoding', 'UTF-8', '-cp', [...jars, 'jsr305'].map((j) => `${L2}/${j}.jar`).join(path.delimiter), '-d', `${L2}/classes`, ...sources);
run('jar', 'cf', `${out}/lwjgl2.jar`, '-C', `${L2}/classes`, '.');
run('javac', '-nowarn', '-Xlint:-removal', '--patch-module', 'java.desktop=lwjgl2/desktop', '-d', `${L2}/desktop`, 'lwjgl2/desktop/java/applet/Applet.java');
run('jar', 'cf', `${out}/applet.jar`, '-C', `${L2}/desktop`, '.');
