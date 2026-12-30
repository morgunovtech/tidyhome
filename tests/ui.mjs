// The screen in a real browser: node tests/ui.mjs [/path/to/www] [--pictures docs/images]
// Without a folder: the stand-in page of demo/. CHROME names the browser if it is not found.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const args = process.argv.slice(2);
const at = args.indexOf("--pictures");
const pictures = at >= 0 ? args.splice(at, 2)[1] : "";
const www = args[0];
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const chrome = [process.env.CHROME, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/usr/bin/google-chrome", "/usr/bin/chromium"].find((f) => f && fs.existsSync(f));
const profile = fs.mkdtempSync(path.join(os.tmpdir(), "tidyhome-"));
let bad = 0;
process.setMaxListeners(0);
// The longest check waits for a sign-in to run out and then for a sign-out to be seen: up to 85 seconds.
setTimeout(() => (console.log("FAIL  it hangs"), browser.kill(), process.exit(1)), 120000).unref();
const ok = (good, what, more = "") => (console.log(`${good ? "ok   " : "FAIL "} ${what}${good ? "" : ` ${JSON.stringify(more)}`}`), good || (bad = 1));

async function server(env) {
  const p = spawn(process.execPath, ["demo/serve.mjs", ...(www ? [www] : [])], { env: { ...process.env, PORT: 0, ...env }, stdio: ["ignore", "pipe", "inherit"] });
  const url = String(await new Promise((r) => p.stdout.once("data", r))).trim();
  process.on("exit", () => p.kill());
  return { url, stop: () => p.kill() };
}
const browser = spawn(chrome, ["--headless=new", "--disable-gpu", "--no-first-run", "--no-sandbox", "--disable-renderer-backgrounding", "--disable-background-timer-throttling", "--disable-backgrounding-occluded-windows", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const debug = await new Promise((r) => browser.stderr.on("data", (d) => /ws:\/\/127\.0\.0\.1:(\d+)/.test(d) && r(RegExp.$1)));

async function tab(url, { width = 1280, height = 720, scale = 1.5, mobile = false, init = "" } = {}) {
  const t = await (await fetch(`http://127.0.0.1:${debug}/json/new?about:blank`, { method: "PUT" })).json();
  const ws = new WebSocket(t.webSocketDebuggerUrl);
  await new Promise((r) => (ws.onopen = r));
  const waiting = {};
  const errors = [];
  let id = 0;
  ws.onmessage = (m) => {
    const d = JSON.parse(m.data);
    if (d.id) waiting[d.id](d.result || d);
    // Only what our own script throws: the page of ZimaOS throws for the answers the demo server does not have.
    if (d.method === "Runtime.exceptionThrown" && !/\/assets\//.test(JSON.stringify(d.params))) errors.push(d.params.exceptionDetails.exception?.description);
  };
  const c = (method, params = {}) => new Promise((r) => ((waiting[++id] = r), ws.send(JSON.stringify({ id, method, params }))));
  await c("Runtime.enable");
  await c("Page.enable");
  // Several tabs at once: without this only one of them counts as looked at, and ours rests while nobody looks.
  await c("Emulation.setFocusEmulationEnabled", { enabled: true });
  await c("Emulation.setDeviceMetricsOverride", { width, height, deviceScaleFactor: scale, mobile });
  if (mobile) await c("Emulation.setTouchEmulationEnabled", { enabled: true });
  if (init) await c("Page.addScriptToEvaluateOnNewDocument", { source: init });
  await c("Page.navigate", { url });
  const js = async (e) => (await c("Runtime.evaluate", { expression: e, returnByValue: true, awaitPromise: true })).result?.value;
  const until = async (e, ms = 12000) => {
    for (const end = Date.now() + ms; Date.now() < end; await wait(100)) if (await js(e)) return true;
    return false;
  };
  const mouse = (type, x, y) => c("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1 });
  const shot = async (name) => pictures && fs.writeFileSync(`${pictures}/${name}.png`, Buffer.from((await c("Page.captureScreenshot", { format: "png" })).data, "base64"));
  const close = () => {
    void c("Page.close"); // the socket goes with it
  };
  return { c, js, until, mouse, shot, errors, close };
}
const TILES = `[...document.querySelectorAll("[data-gs-tile]")].map(e=>e.dataset.gsTile).sort().join()`;
const DRAWN = `document.querySelectorAll("[data-gs-tile]").length>5`;
const centre = (s) => `(()=>{const r=document.querySelector('${s}').getBoundingClientRect();return [r.left+r.width/2,r.top+r.height/2]})()`;

async function desktop() {
  const s = await server({});
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "widgets are drawn");
  const tiles = await t.js(TILES);
  ok(/backup.*cpu.*disk.*net.*now.*raid.*ram.*sys.*ups.*usb/.test(tiles), "a widget for each figure", tiles);
  // The first answers have no "now" yet: a word of safety needs two looks.
  const now = (n) => `document.querySelectorAll('[data-gs-tile="now"] .gs-line')[${n}]`;
  ok(await t.until(`${now(0)}?.querySelector(".gs-ok") && ${now(1)}?.querySelector(".gs-ok")`), "nothing in the way of a restart, safe to unplug", await t.js(`document.querySelector('[data-gs-tile="now"]').outerHTML`));
  ok(await t.until(`/\\d:\\d\\d/.test(document.querySelector(".clock-state")?.textContent || document.body.textContent)`), "the clock is there");
  await wait(2500);
  await t.shot("after");
  ok(!(await t.js(`!!document.querySelector('[data-gs-tile="backup"] .gs-ring')`)), "a backup at rest: no ring");
  const [x, y] = await t.js(centre('[data-gs-tile="net"]'));
  const [a, b] = await t.js(centre('[data-gs-tile="ups"]'));
  let n = 0;
  const frame = () => t.shot(`frame-${String(++n).padStart(2, "0")}`);
  await frame();
  await t.mouse("mousePressed", x, y);
  for (let i = 1; i <= 14; i++) {
    const at = i / 14, ease = at * at * (3 - 2 * at);
    await t.mouse("mouseMoved", x + (a - x) * ease, y + (b - y) * ease);
    await wait(40);
    await frame();
  }
  ok(await t.js(`document.documentElement.classList.contains("gs-drag")`), "a widget can be dragged");
  await t.shot("drag");
  await t.mouse("mouseReleased", a, b);
  for (let i = 0; i < 6; i++) await frame(), await wait(60);
  await wait(800);
  const kept = await t.js(`fetch("/v1/users/current/custom/tidyhome", { headers: { Authorization: localStorage.getItem("access_token") } }).then(r=>r.json()).then(d=>JSON.stringify(d.data))`);
  ok(kept && kept !== "null", "the new place is kept in the profile", kept);
  await t.js(`document.querySelector(".gs-gear").click()`);
  ok(await t.until(`!!document.querySelector(".gs-window .gs-about")`), "the settings open");
  await wait(400);
  await t.shot("settings");
  ok(!t.errors.length, "no errors of ours", t.errors);
  t.close(), s.stop();
}
async function copying() {
  const s = await server({ DEMO: JSON.stringify({ backup: { at: Math.floor(Date.now() / 1000) - 86000, hours: 36, pct: 64 } }) });
  const t = await tab(s.url);
  ok(await t.until(`/64/.test(document.querySelector('[data-gs-tile="backup"] .gs-ring')?.textContent)`), "a backup under way: a ring with its progress");
  t.close(), s.stop();
}
// "Restart": green only when all that was asked has answered and nothing speaks against it.
const NOW = `(()=>{const t=document.querySelector('[data-gs-tile="now"]');const rows=[...t.querySelectorAll(".gs-line")].map(l=>[...l.children].map(c=>c.getAttribute("aria-label")||c.textContent).join(": "));return JSON.stringify({head:t.querySelector(".gs-side")?.textContent||"",rows,all:t.title,green:!![...t.querySelectorAll(".gs-line")].find(l=>/^Restart/.test(l.textContent))?.querySelector(".gs-ok")})})()`;
const ago = (s) => Math.floor(Date.now() / 1000) - s;
const RAID = { kind: "raid", name: "Family", used: 58, free: 3e12, silent: false, state: "ok", health: "ok", temp: 38 };
const VERDICTS = [
  ["a backup at 0 %", { backup: { at: ago(86000), hours: 36, pct: 0, stuck: null } }, "not now", ["Backup: 0 %"]],
  ["a backup at 99 % that writes little", { backup: { at: ago(86000), hours: 36, pct: 99, stuck: null }, now: { moving: 1e6 } }, "not now", ["Backup: 99 %"]],
  ["a backup that went silent", { backup: { at: ago(86000), hours: 36, pct: null, stuck: 64 } }, "Not checked", ["Backup: stuck at 64 %"]],
  ["no backup set up", { backup: null }, "Nothing in the way", []],
  ["files moving", { now: { moving: 2e7 } }, "not now", ["Files moving: 20.0 MB/s"]],
  ["on battery, and somebody watches", { ups: { status: "OB DISCHRG", charge: 80, load: 12, volt: 0, since: ago(720) }, watching: 1 }, "not now", ["On battery: since", "Jellyfin: 1 watching"]],
  ["a rebuild, and no answer about the update", { now: { jobs: [{ k: "rebuild", at: 0, pct: 40 }], ota: "unknown" } }, "not now", ["RAID rebuild: 40 %", "ZimaOS update: not checked"]],
  ["Samba cannot be asked", { now: { macs: null } }, "Not checked", ["Time Machine: not checked"]],
  ["an array cannot be asked", { now: { lost: true } }, "Not checked", ["RAID: not checked"]],
  ["an array without a disk", { disks: [{ ...RAID, state: "degraded" }] }, "Take care", ["Family: disk missing"]],
  ["a failing disk", { disks: [{ ...RAID, health: "failing" }] }, "Take care", ["Family: disk is failing"]],
  ["the last look is old", { now: { at: (Date.now() - 60000) * 1000 } }, "checking", []],
];
async function verdicts() {
  const left = [...VERDICTS];
  const some = async () => {
    for (let v; (v = left.shift()); ) await verdict(...v);
  };
  await Promise.all([some(), some(), some(), some()]);
}
async function verdict(what, demo, word, why) {
  const s = await server({ DEMO: JSON.stringify(demo) });
  const t = await tab(s.url);
  await t.until(`document.querySelectorAll('[data-gs-tile="now"] .gs-line').length>0`);
  const now = JSON.parse((await t.js(NOW)) || "{}");
  const rows = now.rows || [];
  const good = rows.includes(`Restart: ${word}`) && now.green === (word === "Nothing in the way") && why.every((w, i) => rows[i]?.startsWith(w)) && (word === "Nothing in the way") === (now.head === "nothing in the way");
  ok(good, `restart, ${what}: ${word}`, now);
  if (!demo.backup && demo.backup === null) ok(/no backup is set up/.test(now.all), "what was not looked at is told", now.all);
  t.close(), s.stop();
}
async function phone() {
  const s = await server({});
  const t = await tab(s.url, { width: 390, height: 844, scale: 2, mobile: true });
  ok(await t.until(DRAWN), "phone: widgets are drawn");
  await wait(1500);
  ok((await t.js(`document.documentElement.scrollWidth<=innerWidth`)) === true, "phone: nothing sticks out at the side");
  await t.shot("phone");
  ok(!t.errors.length, "phone: no errors of ours", t.errors);
  t.close(), s.stop();
}
const NATIVE = `(()=>{const w=[...document.querySelectorAll(".min-w-68.flex-col > *")];return !document.querySelector(".gs-box")&&w.length>2&&w[1].offsetHeight>0&&document.querySelector("#tidyhome").disabled})()`;
async function fallback() {
  const s = await server({ DEMO_DEAD: "1" });
  const t = await tab(s.url);
  ok(await t.until(NATIVE, 15000), "no figures: the server's own page");
  await wait(6000);
  await t.shot("before");
  const n = await tab(`${s.url}?native`);
  ok(await n.until(NATIVE), "?native: the server's own page");
  t.close(), n.close(), s.stop();
}
async function stranger() {
  const s = await server({});
  const ask = (token) => fetch(`${s.url}v1/users/current/custom/tidyhome-now`, { headers: { Authorization: token } }).then((r) => r.status);
  ok((await ask("")) === 401, "the demo asks for a sign-in, as ZimaOS does");
  // Signed out in another tab, or the sign-in ran out: no figures, so the server's own page.
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "signed in: widgets are drawn");
  await t.js(`localStorage.removeItem("access_token")`);
  ok(await t.until(NATIVE, 40000), "signed out: the figures go within half a minute");
  t.close(), s.stop();
}
async function longOpen() {
  const s = await server({ DEMO_SIGN_IN: 9000 });
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "a page left open: widgets are drawn");
  await t.js(`window.asked = 0; { const f = window.fetch; window.fetch = (u, o) => (String(u).endsWith("/refresh") && window.asked++, f(u, o)); }`);
  const stored = `localStorage.getItem("access_token")`;
  const before = await t.js(stored);
  ok(!(await t.until(NATIVE, 45000)) && (await t.js(DRAWN)), "the sign-in ran out: the widgets stay");
  ok((await t.js("window.asked")) === 1, "it was renewed once", await t.js("window.asked"));
  ok((await t.js(stored)) === before, "what ZimaOS keeps about the sign-in is not touched");
  await t.js(`localStorage.removeItem("access_token")`);
  ok(await t.until(NATIVE, 40000), "signed out after that: the renewed one is not used any more");
  t.close(), s.stop();
}
async function lacking() {
  // A server without a UPS and a backup, with a disk that fails: what is absent is offered nowhere.
  const bare = { ups: null, backup: null, disks: [{ kind: "sys", name: "Built-in", used: 93, free: 2e9, silent: false, state: "", health: "failing", temp: 51 }] };
  const s = await server({ DEMO: JSON.stringify(bare) });
  const t = await tab(s.url);
  ok(await t.until(`document.querySelectorAll("[data-gs-tile]").length>4`), "a plain server: widgets are drawn");
  const tiles = await t.js(TILES);
  ok(!/ups|backup|raid|usb/.test(tiles), "a plain server: no widget without figures", tiles);
  await t.js(`document.querySelector(".gs-gear").click()`);
  await t.until(`!!document.querySelector(".gs-window .gs-about")`);
  ok(await t.js(`!/UPS|Backup/.test(document.querySelector(".gs-window").textContent)`), "a plain server: not offered in the settings");
  ok(await t.js(`/failing/i.test(document.querySelector('[data-gs-tile="sys"]').outerHTML)`), "a failing disk is told", await t.js(`document.querySelector('[data-gs-tile="sys"]').outerHTML`));
  ok(!t.errors.length, "a plain server: no errors of ours", t.errors);
  t.close(), s.stop();
}
await Promise.all([desktop(), copying(), verdicts(), phone(), fallback(), stranger(), longOpen(), lacking()].map((p) => p.catch((e) => ok(false, "a check broke off", e.stack))));
browser.kill();
await wait(500);
fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
process.exit(bad);
