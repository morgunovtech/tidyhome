// The screen in a real browser: node tests/ui.mjs [/path/to/www] [--pictures docs/images] [--only nights,news]
// --only: those groups and no others, while you work; a wrong name prints the list, which stands at the end of this file.
// Without a folder: the stand-in page of demo/. CHROME names the browser if it is not found.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const args = process.argv.slice(2);
const at = args.indexOf("--pictures");
const pictures = at >= 0 ? args.splice(at, 2)[1] : "";
const pick = args.indexOf("--only");
const only = pick >= 0 ? args.splice(pick, 2)[1]?.split(",") ?? [] : null;
const www = args[0];
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const chrome = [process.env.CHROME, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome", "/usr/bin/google-chrome", "/usr/bin/chromium"].find((f) => f && fs.existsSync(f));
const profile = fs.mkdtempSync(path.join(os.tmpdir(), "tidyhome-"));
let bad = 0;
process.setMaxListeners(0);
setTimeout(() => (console.log("FAIL  it hangs"), browser.kill(), process.exit(1)), 150000).unref();
const ok = (good, what, more = "") => (console.log(`${good ? "ok   " : "FAIL "} ${what}${good ? "" : ` ${JSON.stringify(more)}`}`), good || (bad = 1));

const servers = [];
process.on("exit", () => servers.forEach((p) => p.kill()));
async function server(env) {
  const p = spawn(process.execPath, ["demo/serve.mjs", ...(www ? [www] : [])], { env: { ...process.env, PORT: 0, ...env }, stdio: ["ignore", "pipe", "inherit"] });
  const url = String(await new Promise((r) => p.stdout.once("data", r))).trim();
  servers.push(p);
  return { url, stop: () => p.kill() };
}
const browser = spawn(chrome, ["--headless=new", "--disable-features=MacAppCodeSignClone", "--disable-gpu", "--no-first-run", "--no-sandbox", "--disable-renderer-backgrounding", "--disable-background-timer-throttling", "--disable-backgrounding-occluded-windows", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const debug = await new Promise((r) => browser.stderr.on("data", (d) => /ws:\/\/127\.0\.0\.1:(\d+)/.test(d) && r(RegExp.$1)));

// One after another: Chrome resets the connection when dozens of tabs are asked for at once.
let opened = Promise.resolve();
async function tab(url, { width = 1280, height = 720, scale = 1.5, mobile = false, init = "", locale = "" } = {}) {
  const t = await (opened = opened.then(async () => (await fetch(`http://127.0.0.1:${debug}/json/new?about:blank`, { method: "PUT" })).json()));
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
  if (locale) await c("Emulation.setLocaleOverride", { locale });
  if (init) await c("Page.addScriptToEvaluateOnNewDocument", { source: init });
  await c("Page.navigate", { url });
  // An error is no answer: by value it would come as {}, which counts as "yes".
  const js = async (e) => {
    const r = await c("Runtime.evaluate", { expression: e, returnByValue: true, awaitPromise: true });
    return r.exceptionDetails ? undefined : r.result?.value;
  };
  const until = async (e, ms = 12000) => {
    for (const end = Date.now() + ms; Date.now() < end; await wait(100)) if (await js(e)) return true;
    return false;
  };
  const mouse = (type, x, y) => c("Input.dispatchMouseEvent", { type, x, y, button: "left", buttons: type === "mouseReleased" ? 0 : 1, clickCount: 1 });
  const shot = async (name) => pictures && fs.writeFileSync(`${pictures}/${name}.png`, Buffer.from((await c("Page.captureScreenshot", { format: "png" })).data, "base64"));
  const close = () => {
    void c("Page.close"); // the socket goes with it
  };
  // Until the new page is there: the old one would still answer for a moment.
  const reload = async () => {
    await js("window.old = 1");
    await c("Page.reload");
    await until("!window.old");
  };
  return { c, js, until, mouse, shot, errors, close, reload };
}
const TILES = `[...document.querySelectorAll("[data-gs-tile]")].map(e=>e.dataset.gsTile).sort().join()`;
const DRAWN = `document.querySelectorAll("[data-gs-tile]").length>5`;
const centre = (s) => `(()=>{const r=document.querySelector('${s}').getBoundingClientRect();return [r.left+r.width/2,r.top+r.height/2]})()`;

// "Safe to restart" and "Safe to unplug USB": the answers, and the reasons under them.
const ANSWERS = `[...document.querySelectorAll('[data-gs-tile="now"] .gs-answer')].map((e) => e.textContent).join()`;
const WHY = `[...document.querySelectorAll('[data-gs-tile="now"] .gs-why')].map((e) => e.textContent).join("; ")`;

async function desktop() {
  const s = await server({});
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "widgets are drawn");
  const tiles = await t.js(TILES);
  ok(/backup.*cpu.*disk.*net.*now.*raid.*ram.*sys.*ups.*usb/.test(tiles), "a widget for each figure", tiles);
  // The first answers have no "now" yet: a word of safety needs two looks.
  ok(await t.until(`${ANSWERS} === "Yes,Yes"`), "nothing in the way of a restart, safe to unplug", await t.js(ANSWERS));
  ok(await t.until(`/\\d:\\d\\d/.test(document.querySelector(".clock-state")?.textContent || document.body.textContent)`), "the clock is there");
  await wait(2500);
  await t.shot("after");
  ok(!(await t.js(`!!document.querySelector(".gs-alerts")`)), "nothing is wrong: no line above the grid", await t.js(ALERTS));
  const scales = await t.js(`[...document.querySelectorAll("[data-gs-tile] :is(.gs-ring, .gs-bar, .gs-graph, .gs-battery)")].map((e) => e.className)`);
  ok(scales?.length > 5 && !/gs-(warn|bad|grey)/.test(scales.join()), "nothing is wrong: no scale has a colour, and 82 % with 700 GB free is not wrong", scales);
  ok(await t.js(`!document.querySelector("[data-gs-tile] .gs-ring")`), "nothing runs to an end: no ring");
  // An answer is drawn with the next tick, so it may already be kept and not yet be seen.
  ok(await t.until(`["cpu", "net"].every((id) => /L/.test(document.querySelector('[data-gs-tile="' + id + '"] .gs-trend').getAttribute("d")) || JSON.parse(sessionStorage.getItem("gs-past"))[id === "net" ? "rx" : id].length === 1)`), "the processor and the network have a line that begins when the page is opened", await t.js(`[sessionStorage.getItem("gs-past"), ...["cpu", "net"].map((id) => document.querySelector('[data-gs-tile="' + id + '"] .gs-trend')?.getAttribute("d"))]`));
  ok(await t.js(`document.querySelectorAll('[data-gs-tile="backup"] .gs-week > *').length === 7 && document.querySelectorAll('[data-gs-tile="backup"] .gs-made').length === 6`), "the backup: its last seven nights, one of them without a copy");
  ok(await t.js(`/↓[\\s\\S]*↑/.test(document.querySelector('[data-gs-tile="net"]').textContent) && getComputedStyle(document.querySelector(".gs-go"), "::after").opacity === "0"`), "at rest: the arrows wait for the pointer");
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
  ok(await t.js(`(() => { const w = document.querySelector(".gs-window"), h = [...w.querySelectorAll("h3")].map((e) => e.textContent); return w.querySelector("h2").textContent === "Home screen" && h.pop() === "Layout" })()`), "the window is called as its tile, the layout is its last section");
  await t.js(`document.querySelector(".gs-window section:last-of-type").scrollIntoView()`);
  await t.shot("settings-end");
  const layout = `fetch("/v1/users/current/custom/tidyhome", { headers: { Authorization: localStorage.getItem("access_token") } }).then(r=>r.json()).then(d=>JSON.stringify([d.data.order,d.data.join,d.data.at]))`;
  const mine = await t.js(layout);
  await press(t, "Reset layout");
  await wait(600);
  ok((await t.js(layout)) !== mine, "the layout can be reset");
  await press(t, "Undo");
  await wait(600);
  ok((await t.js(layout)) === mine, "and the reset can be undone", [mine, await t.js(layout)]);
  ok(!t.errors.length, "no errors of ours", t.errors);
  t.close(), s.stop();
}
async function copying() {
  const s = await server({ DEMO: JSON.stringify({ backup: { at: ago(86000), hours: 36, pct: 64, stuck: null } }) });
  const t = await tab(s.url);
  ok(await t.until(`/64/.test(document.querySelector('[data-gs-tile="backup"] .gs-ring')?.textContent)`), "a backup under way: a ring with its progress");
  t.close(), s.stop();
}
async function working() {
  const t0 = Date.now() * 1000;
  const s = await server({ DEMO: JSON.stringify({ watching: 2, now: { at: t0 + 60e6, jobs: [{ k: "check", at: 0, pct: 43 }], macs: 0, ota: "idle", moving: 0, usb: "busy" } }) });
  const t = await tab(s.url);
  ok(await t.until(`${ANSWERS} === "Not now,No"`), "a server at work: not now, and the disk is in use", await t.js(ANSWERS));
  const why = await t.js(WHY);
  ok(/^RAID check: 43%; Jellyfin: 2 watching; USB disk in use/.test(why), "a server at work: what it does is the reason", why);
  ok(await t.js(`!document.querySelector('[data-gs-tile="now"] :is(.gs-warn, .gs-bad)')`), "ordinary work has no colour");
  const lamp = `getComputedStyle(document.querySelector('[data-gs-tile="now"] .gs-lamp.gs-work')).animationName`;
  ok((await t.js(lamp)) === "gs-work", "a server at work: the lamp flickers as that of a disk");
  await t.c("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "reduce" }] });
  ok((await t.js(lamp)) === "none", "and stands still for whoever asks for less motion");
  await t.c("Emulation.setEmulatedMedia", { features: [] });
  // Without a pointer: a tile is opened, moved and removed by the keyboard alone.
  await t.js(`document.querySelector('[data-gs-tile="net"]').focus()`);
  await key(t, "Enter");
  ok(await t.until(`/Network[\\s\\S]*812 GB[\\s\\S]*2.5 Gbit/.test(${PANEL})`, 2000), "a tile opens by the keyboard and tells its figures", await t.js(PANEL));
  await press(t, "Separate");
  await wait(500);
  ok(await t.js(`${PROFILE}.then((d) => !d.join.includes("net"))`), "a widget is taken out of its card without dragging");
  await press(t, "Move back");
  await wait(500);
  ok(await t.js(`${PROFILE}.then((d) => d.order.indexOf("net") < d.order.indexOf("now"))`), "a widget is moved without dragging", await t.js(PROFILE));
  await key(t, "Escape");
  ok(await t.until(`!document.querySelector("dialog") && document.activeElement.dataset.gsTile === "net"`, 2000), "Escape closes the panel and the tile has the focus again");
  await key(t, "Enter");
  await wait(200);
  await press(t, "Remove");
  await wait(500);
  ok(await t.js(`!document.querySelector('[data-gs-tile="net"], dialog') && ${PROFILE}.then((d) => d.off.includes("net"))`), "a widget is removed without dragging");
  ok(!t.errors.length, "a server at work: no errors of ours", t.errors);
  t.close(), s.stop();
}
// "Restart": green only when all that was asked has answered and nothing speaks against it.
const ago = (s) => Math.floor(Date.now() / 1000) - s;
const RAID = { kind: "raid", name: "Family", used: 58, free: 3e12, silent: false, room: "", state: "ok", health: "ok", temp: 38 };
const VERDICTS = [
  ["a backup at 0 %", { backup: { at: ago(86000), hours: 36, pct: 0, stuck: null } }, "Not now", ["Backup: 0%"]],
  ["a backup at 99 % that writes little", { backup: { at: ago(86000), hours: 36, pct: 99, stuck: null }, now: { moving: 0 } }, "Not now", ["Backup: 99%"]],
  ["a backup that went silent", { backup: { at: ago(86000), hours: 36, pct: null, stuck: 64 } }, "Not checked", ["Backup: stuck at 64%"]],
  ["no backup set up", { backup: null }, "Yes", ["Nothing in the way"]],
  ["a slow copy", { now: { moving: 1.2e6 } }, "Not now", ["Files moving: 1.2 MB/s"]],
  ["files moving", { now: { moving: 2e7 } }, "Not now", ["Files moving: 20 MB/s"]],
  ["on battery, and somebody watches", { ups: { status: "OB DISCHRG", charge: 80, load: 12, volt: 0, since: ago(720) }, watching: 1 }, "Not now", ["On battery since", "Jellyfin: 1 watching"]],
  ["a rebuild, and no answer about the update", { now: { jobs: [{ k: "rebuild", at: 0, pct: 40 }], ota: "unknown" } }, "Not now", ["RAID rebuild: 40%", "ZimaOS update: not checked"]],
  ["Samba cannot be asked", { now: { macs: null } }, "Not checked", ["Time Machine"]],
  ["an array cannot be asked", { now: { lost: true } }, "Not checked", ["RAID"]],
  ["an array without a disk", { disks: [{ ...RAID, state: "degraded" }] }, "Take care", ["Family: disk missing"]],
  ["a backup that cannot be looked at", { backup: { at: ago(3600), blind: true } }, "Not checked", ["Backup"]],
  ["a backup that broke off", { backup: { at: ago(86000), lost: true, was: ago(3600) } }, "Not checked", ["Backup: broke off"]],
  ["a backup that cannot be asked", { backup: { at: null } }, "Not checked", ["Backup"]],
  ["a disk that is silent", { disks: [{ ...RAID, kind: "usb", name: "Films", used: null, silent: true, state: "", health: "unknown", asked: 0 }] }, "Not checked", ["Films"]],
  ["a failing disk in an array without a spare", { disks: [{ ...RAID, state: "degraded", health: "failing" }] }, "Take care", ["Family: disk is failing", "Family: disk missing"]],
  ["a failing disk", { disks: [{ ...RAID, health: "failing" }] }, "Take care", ["Family: disk is failing"]],
  ["a night at work that changes no app", { tidy: { at: ago(60), state: "busy", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, update: 1, first: 0, left: [], why: "" } }, "Yes", []],
  ["an app that is being updated", { tidy: { at: ago(60), state: "busy", moving: "demo3", down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, update: 1, first: 0, left: [], why: "" } }, "Not now", ["App update: Photos"]],
  ["a night that did not end well", { tidy: { at: ago(60), state: "unknown", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, first: 0, left: [], update: 1, why: "Docker did not answer" } }, "Not checked", ["App updates"]],
  ["a night that did not end well, and an app that is down", { tidy: { at: ago(60), state: "down", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, first: 0, left: [], update: 1, why: "Docker did not answer" } }, "Not checked", ["App updates"]],
  ["an app that is down after a good night", { tidy: { at: ago(60), state: "down", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, first: 0, left: [], update: 1, why: "" } }, "Yes", []],
  ["such a night, but updates are off", { tidy: { at: ago(60), state: "unknown", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, first: 0, left: [], update: 0, why: "Docker did not answer" } }, "Yes", []],
  ["no news for two days, and updates are on", { tidy: { update: 1 } }, "Not checked", ["App updates"]],
  ["no night yet", { tidy: null }, "Yes", []],
  ["the nights are switched off", { tidy: { at: ago(9e6), state: "off", moving: null, down: [], stale: [], skipped: [], freed: 0, since: ago(9e6), days: 30, first: 0, left: [], update: 1, why: "" } }, "Yes", []],
  ["the last look is old", { now: { at: (Date.now() - 60000) * 1000 } }, "Checking", []],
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
  await t.until(`${ANSWERS}.split(",")[0] === "${word}"`, 6000);
  const say = (await t.js(ANSWERS))?.split(",")[0];
  const rows = (await t.js(WHY)).split("; ");
  const green = await t.js(`!!document.querySelector('[data-gs-tile="now"] .gs-ask:first-child .gs-ok')`);
  const orange = await t.js(`[...document.querySelectorAll('[data-gs-tile="now"] .gs-ask:first-child .gs-lamp')].map((e) => e.className + getComputedStyle(e).animationName).join()`);
  ok(/gs-warn/.test(orange) === (word === "Take care") && /gs-work/.test(orange) === (word === "Not now"), `restart, ${what}: its lamp flickers only while something is at work`, orange);
  ok(say === word && green === (word === "Yes") && why.every((w, i) => rows[i]?.startsWith(w)), `restart, ${what}: ${word}`, [say, green, rows]);
  if (demo.backup?.stuck) ok(/Backup: stuck at 64%/.test(await t.js(ALERTS)), "a stuck backup is told above the grid", await t.js(ALERTS));
  if (demo.backup === null) {
    await t.js(`document.querySelector('[data-gs-tile="now"]').click()`);
    ok(await t.until(`/no backup is set up[\\s\\S]*Other apps are not asked/.test(${PANEL})`, 2000), "the panel tells what was looked at and what was not", await t.js(PANEL));
  }
  if (demo.tidy?.moving) {
    await t.js(`document.querySelector('[data-gs-tile="now"]').click()`);
    ok(await t.until(`/App update\\s+Photos[\\s\\S]*Looked at [\\s\\S]*app updates/.test(${PANEL})`, 2000), "the panel names the app that is being updated", await t.js(PANEL));
  }
  t.close(), s.stop();
}
// How old the last Time Machine copy is: on the widget Backup, and for who has none in the panel of Tidy.
async function copies() {
  for (const [what, demo, places] of [["with a backup of one's own", {}, { backup: true, tidy: false }], ["without", { backup: null }, { tidy: true }]]) {
    const s = await server({ DEMO: JSON.stringify(demo) });
    const t = await tab(s.url);
    ok(await t.until(DRAWN), `Time Machine, ${what}: widgets are drawn`);
    for (const [tile, here] of Object.entries(places)) {
      await t.js(`document.querySelector('[data-gs-tile="${tile}"]').click()`);
      await t.until(`!!document.querySelector(".gs-window.gs-details")`);
      const text = await t.js(PANEL);
      ok(text && /Time Machine, as of last night\s+\S/.test(text) === here, `Time Machine, ${what}: its age ${here ? "stands" : "does not stand"} in the panel of ${tile}`, text);
      await t.js(`document.querySelector(".gs-window .gs-close").click()`);
    }
    t.close(), s.stop();
  }
}
async function phone() {
  const s = await server({});
  const t = await tab(s.url, PHONE);
  ok(await t.until(DRAWN), "phone: widgets are drawn");
  await wait(1500);
  ok((await t.js(`document.documentElement.scrollWidth<=innerWidth`)) === true, "phone: nothing sticks out at the side");
  const tops = `["now", "cpu", "net"].map((id) => { const r = document.querySelector('[data-gs-tile="' + id + '"]').getBoundingClientRect(); return [r.top + scrollY, r.width] })`;
  const usual = await t.js(tops);
  ok(usual[0][0] < usual[1][0] && usual[0][1] > 340, "phone: the answer about a restart comes first, over the whole row", usual);
  const written = await t.js(`${PROFILE}.then((d) => Object.keys(d || {}).filter((k) => k !== "v" && k !== "told").join())`);
  ok(written === "", "phone: and nothing of the layout is written into the profile for that", written);
  await t.shot("phone");
  ok(!t.errors.length, "phone: no errors of ours", t.errors);
  // A layout that somebody made is the same everywhere.
  await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, order: ["cpu", "now", "net"], join: ["net"] }) }).then(() => 1)`);
  await t.reload();
  await t.until(DRAWN);
  await wait(500);
  const own = await t.js(tops);
  ok(own[1][0] < own[0][0], "phone: a layout of your own is left alone", own);
  ok((await t.js(OVER)) === "", "phone: a card of two lists, nothing lies on another", await t.js(OVER));
  t.close(), s.stop();
}
const NATIVE = `(()=>{const w=[...document.querySelectorAll(".min-w-68.flex-col > *")];return !document.querySelector(".gs-box")&&w.length>2&&w[1].offsetHeight>0&&document.querySelector("#tidyhome").disabled})()`;
// What a person must not be told wrongly: "twist" changes the figures on their way, "ahead" is how wrong the clock of the browser is.
const TWIST = `(() => { const real = Date.now, ask = fetch; window.ahead = 0; window.asked = 0; window.twist = null; Date.now = () => real() + window.ahead;
  window.fetch = async (u, o) => { const r = await ask(u, o); if (!String(u).includes("tidyhome-now")) return r; window.asked++; const b = await r.json();
    const d = b.data; if (d && d.disks && window.twist) window.twist(d); return Response.json(b, { status: r.status }); }; })()`;
const TILE = (id) => `(document.querySelector('[data-gs-tile="${id}"]')?.innerText || "").replace(/\\s+/g, " ")`;
async function twisted() {
  const s = await server({}), t = await tab(s.url, { init: TWIST });
  const alarms = () => t.js(ALERTS);
  ok(await t.until(DRAWN), "twisted figures: widgets are drawn");
  await t.js(`window.ahead = 3 * 864e5`);
  await wait(3500);
  ok(!/days? old/.test((await alarms()) || ""), "a browser three days ahead does not make a good backup old", await alarms());
  const before = await t.js(`window.asked`);
  await t.js(`window.ahead = -36e5`);
  await wait(6000);
  ok((await t.js(`window.asked`)) > before + 1, "the clock was set back: the figures are still asked for", [before, await t.js(`window.asked`)]);
  await t.js(`window.twist = (d) => { d.ups = { status: "OL CHRG LB", charge: 35, load: 10, volt: 230, since: 0 } }`);
  await wait(3500);
  ok(!/UPS/.test((await alarms()) || ""), "mains are back, the battery is still low: nobody is told to shut down", await alarms());
  await t.js(`window.twist = (d) => { d.ups = { status: "OB", charge: null, load: null, volt: 0, since: 0 } }`);
  await wait(3500);
  ok(/UPS: on battery/.test((await alarms()) || "") && !/0%/.test(await t.js(TILE("ups"))), "a UPS that does not tell its charge is not called empty", [await alarms(), await t.js(TILE("ups"))]);
  await t.js(`window.heat = 60; window.twist = (d) => { const k = d.disks.find((x) => x.kind !== "sys"); k.health = "hot"; k.temp = window.heat++; }`);
  await wait(3500);
  await t.js(`document.querySelector(".gs-alert").focus(); window.chip = document.activeElement`);
  await wait(6000);
  ok(await t.js(`document.activeElement === window.chip && window.chip.isConnected && !/\\d/.test(window.chip.innerText)`), "a disk that gets hotter does not write the line anew", await alarms());
  // Two disks of a kind: the panel of the first must not become the panel of the second.
  await t.js(`window.twist = (d) => { const k = d.disks.find((x) => x.kind === "usb"); d.disks = d.disks.filter((x) => x.kind !== "usb").concat([{ ...k, name: "First" }, { ...k, name: "Second" }]); }`);
  ok(await t.until(`/Second/.test(document.querySelector(".gs-box").innerText)`), "two USB disks");
  await t.js(`document.querySelector('[data-gs-tile="usb"]').click()`);
  ok(await t.until(`document.querySelector(".gs-details h2")?.textContent === "First"`), "the panel of the first");
  await t.js(`window.twist = (d) => { const k = d.disks.find((x) => x.kind === "usb"); k.name = "Second"; }`);
  ok(await t.until(`!document.querySelector(".gs-details")`, 6000), "it was pulled out: its panel goes, and is not the other's now", await t.js(`document.querySelector(".gs-details h2")?.textContent`));
  // Without dragging, by the keyboard.
  await t.js(`document.querySelector('[data-gs-tile="ram"]').click()`);
  await t.until(`!!document.querySelector(".gs-details")`);
  await press(t, "Remove");
  await wait(400);
  ok(await t.js(`!!document.activeElement.closest(".gs-tray")`), "Remove: the focus goes to the tray, not to the top of the page", await t.js(`document.activeElement.outerHTML.slice(0, 120)`));
  // Figures of a later version that this page cannot draw.
  await t.js(`window.twist = (d) => { delete d.now.jobs; }`);
  ok(await t.until(NATIVE, 12000), "figures it cannot draw: ZimaOS's own screen");
  await t.js(`window.loaded = "first"; window.twist = (d) => { delete d.now.jobs; d.page = "1"; }`);
  ok(await t.until(`window.loaded !== "first"`, 12000), "and the new page is loaded all the same");
  t.close(), s.stop();
}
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
  await t.js(`window.loaded = "first"; localStorage.removeItem("access_token")`);
  ok(await t.until(NATIVE, 40000), "signed out: the figures go within half a minute");
  ok((await t.js("window.loaded")) === "first", "signed out: not loaded again");
  t.close(), s.stop();
}
async function longOpen() {
  const s = await server({ DEMO_SIGN_IN: 7000 });
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "a page left open: widgets are drawn");
  // A window of ZimaOS is open when the sign-in runs out.
  await t.js(`window.loaded = "first"; document.body.append(Object.assign(document.createElement("dialog"), { id: "theirs", open: true }))`);
  await wait(16000);
  ok((await t.js("window.loaded")) === "first", "the sign-in ran out: not loaded again under an open window");
  await t.js(`document.getElementById("theirs").remove()`);
  ok(await t.until(`window.loaded !== "first"`, 5000), "then loaded again, so that ZimaOS renews it");
  ok(await t.until(DRAWN), "the widgets are there again");
  await t.js(`window.loaded = "second"`);
  await wait(6000);
  ok((await t.js("window.loaded")) === "second", "and only once");
  t.close(), s.stop();
}
async function lacking() {
  // A server without a UPS and a backup, with a disk that fails: what is absent is offered nowhere.
  const bare = { ups: null, backup: null, disks: [{ kind: "sys", name: "Built-in", used: 93, free: 2e9, silent: false, room: "full", state: "", health: "failing", temp: 51 }] };
  const s = await server({ DEMO: JSON.stringify(bare) });
  const t = await tab(s.url);
  ok(await t.until(`document.querySelectorAll("[data-gs-tile]").length>4`), "a plain server: widgets are drawn");
  const tiles = await t.js(TILES);
  ok(!/ups|backup|raid|usb/.test(tiles), "a plain server: no widget without figures", tiles);
  await t.js(`document.querySelector(".gs-gear").click()`);
  await t.until(`!!document.querySelector(".gs-window .gs-about")`);
  ok(await t.js(`!/UPS|Backup/.test([...document.querySelectorAll(".gs-window li")].map((e) => e.textContent))`), "a plain server: not offered in the settings");
  ok(await t.js(`/BACKUP_STAMP[\\s\\S]*BACKUP_PROGRESS/.test(document.querySelector(".gs-window").textContent) && !!document.querySelector('.gs-window a[href$="#optional-backup-limits"]')`), "a plain server: the settings tell how to connect a backup");
  ok(/^Built-in: disk is failing$/.test(await t.js(ALERTS)), "a failing disk is told above the grid", await t.js(ALERTS));
  ok(await t.js(`/failing/i.test(document.querySelector('[data-gs-tile="sys"]').outerHTML)`), "a failing disk is told", await t.js(`document.querySelector('[data-gs-tile="sys"]').outerHTML`));
  ok(!t.errors.length, "a plain server: no errors of ours", t.errors);
  t.close(), s.stop();
}
// The sets of figures of demo/serve.mjs, each in a picture: a change of the screen is looked at in trouble too, not only at rest.
async function set(name, checks, screen) {
  const s = await server({ DEMO: name });
  const t = await tab(s.url, screen);
  ok(await t.until(DRAWN.replace("5", "4")), `${name}: widgets are drawn`);
  await wait(2500);
  await t.shot(screen?.width ? `${name}-${screen.width}` : name);
  if (checks) await checks(t);
  ok(!t.errors.length, `${name}: no errors of ours`, t.errors);
  t.close(), s.stop();
}
const SMALL = { width: 320, height: 640, scale: 2, mobile: true };
const PHONE = { width: 390, height: 844, scale: 2, mobile: true };
// The least contrast of our own words with their card, if the wallpaper behind it is white. ZimaOS lets everybody choose a picture.
const CONTRAST = `(() => {
  const rgba = (c) => { const n = c.match(/[\\d.]+/g).map(Number); return [n[0], n[1], n[2], n[3] ?? 1]; };
  const over = (a, b) => [0, 1, 2].map((i) => a[i] * a[3] + b[i] * (1 - a[3]));
  const lum = (c) => c.map((v) => ((v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)).reduce((n, v, i) => n + v * [0.2126, 0.7152, 0.0722][i], 0);
  let least = [99, ""];
  const look = (e, style, text) => {
    const card = e.closest(".desktop-card-surface");
    const back = over(rgba(getComputedStyle(card, "::before").backgroundColor), [255, 255, 255]);
    const ink = rgba(style.color);
    for (let p = e; p !== card; p = p.parentElement) ink[3] *= getComputedStyle(p).opacity;
    const [a, b] = [lum(over(ink, back)), lum(back)].sort((x, y) => y - x);
    const c = (a + 0.05) / (b + 0.05);
    if (c < least[0]) least = [Math.round(c * 100) / 100, text];
  };
  for (const e of document.querySelectorAll(".gs-box [data-gs-tile] *")) if (!e.classList.contains("gs-grip") && [...e.childNodes].some((n) => n.nodeType === 3 && n.data.trim())) look(e, getComputedStyle(e), e.textContent);
  for (const e of document.querySelectorAll("[data-gs-mark] .desktop-card-surface")) look(e, getComputedStyle(e, "::after"), "the mark of an app");
  return least;
})()`;
const readable = async (t, name) => {
  const [least, text] = await t.js(CONTRAST);
  ok(least >= 4.5, `${name}: every word can be read on a white wallpaper`, [least, text]);
};
// Words that stick out of their tile, which cuts them off.
const CUT = `[...document.querySelectorAll("[data-gs-tile]")].flatMap((t) => {
  const r = t.getBoundingClientRect();
  return [...t.querySelectorAll("*")].filter((e) => !e.children.length && e.textContent.trim() && e.getClientRects().length).filter((e) => {
    // A reason of several lines ends in dots by itself (line-clamp): its box counts, not its words.
    const m = document.createRange(), box = e.matches(".gs-why"); m.selectNodeContents(e);
    const w = (box ? e : m).getBoundingClientRect(), c = getComputedStyle(e).textOverflow === "ellipsis";
    return w.bottom > r.bottom + 1 || w.top < r.top - 1 || (!c && (w.right > r.right + 1 || w.left < r.left - 1));
  }).map((e) => e.textContent);
}).join()`;
const whole = async (t, name) => ok((await t.js(CUT)) === "", `${name}: no word is cut off by its tile`, await t.js(CUT));
// The panel of a tile or an alarm: its words, a press on one of its buttons.
const PANEL = `document.querySelector("dialog.gs-details[open]")?.innerText || ""`;
const press = (t, text) => t.js(`(() => { const b = [...document.querySelectorAll("dialog[open] button, .gs-alert")].find((b) => b.textContent.startsWith("${text}")); b?.click(); return !!b })()`);
const key = async (t, name) => {
  for (const type of ["keyDown", "keyUp"]) await t.c("Input.dispatchKeyEvent", { type, key: name, code: name, windowsVirtualKeyCode: { Enter: 13, Tab: 9 }[name] || 27, text: name === "Enter" && type === "keyDown" ? "\r" : undefined });
};
const PROFILE = `fetch("/v1/users/current/custom/tidyhome", { headers: { Authorization: localStorage.getItem("access_token") } }).then((r) => r.json()).then((d) => d.data)`;
// On the first opening the page writes its own word (`told`) into the profile, with the first drawing. A layout written by a check before that is overwritten.
const NOTED = `${PROFILE}.then((d) => d?.told === true)`;
// The smallest of our letters, in pixels.
const LEAST = `Math.min(...[...document.querySelectorAll(".gs-box *, .apps-panel-app-card-item span")].filter((e) => !e.matches(".gs-grip") && e.offsetWidth && [...e.childNodes].some((n) => n.nodeType === 3 && n.data.trim())).map((e) => parseFloat(getComputedStyle(e).fontSize)))`;
const partOf = (id, part) => `document.querySelector('[data-gs-tile="${id}"] ${part}')?.className`;
const ALERTS = `[...document.querySelectorAll(".gs-alert")].map((e) => e.innerText.replace(/\\n/g, "")).join("; ")`;
const alarm = () =>
  set("alarm", async (t) => {
    const told = await t.js(ALERTS);
    ok(/^Built-in: almost full; Family: replace a disk; Backup: 70 h old; \d more$/.test(told), "alarm: a line above the grid says what is wrong, the red first", told);
    const place = centre('[data-gs-tile="net"]');
    const [before, after] = [await t.js(place), await t.js(`document.querySelector(".gs-alerts").remove(), ${place}`)];
    ok(before?.join() === after?.join(), "alarm: that line does not move the grid", [before, after]);
    const red = await t.js(`[${partOf("raid", ".gs-dot")}, ${partOf("sys", ".gs-dot")}, ${partOf("sys", ".gs-bar")}, ${partOf("raid", ".gs-bar")}]`);
    ok(red.slice(0, 3).every((c) => /gs-bad/.test(c)) && red[3] === "gs-bar", "alarm: the dot of a failing disk is as red as that of a full one; its bar tells of room alone", red);
    ok(await t.js(`/Replace a disk/.test(document.querySelector('[data-gs-tile="raid"]').title) && /Disk missing/.test(document.querySelector('[data-gs-tile="raid"]').title)`), "alarm: every fault of a disk is told, not only the worst", await t.js(`document.querySelector('[data-gs-tile="raid"]').title`));
    const [answers, why] = [await t.js(ANSWERS), await t.js(WHY)];
    ok(answers === "Not now,Yes", "alarm: no restart while on battery", answers);
    ok(/^On battery since .*; Family: disk is failing; Family: disk missing/.test(why), "alarm: and the reasons stand there, the weightiest first", why);
    await readable(t, "alarm");
    await whole(t, "alarm");
    await t.js(`document.querySelector('[data-gs-tile="raid"]').click()`);
    const said = await t.js(PANEL);
    ok(["Family", "Replace a disk\n", "Disk missing\n", "3.4 TB"].every((x, i, all) => said?.includes(x) && (!i || said.indexOf(x) > said.indexOf(all[i - 1]))), "alarm: a click tells every fault and what to do", said);
    ok(!/Replace it while/.test(said) && /Copy what you cannot lose now/.test(said), "alarm: with no spare copy the advice is to copy first, not to pull a disk out", said);
    await t.shot("panel");
    await t.js(`document.querySelector(".min-w-68.flex-col > :nth-child(4) button").addEventListener("click", () => (window.stored = true))`);
    await press(t, "Open storage");
    ok(await t.js(`window.stored === true && !document.querySelector("dialog")`), "alarm: and leads to ZimaOS's own storage");
    await t.c("Emulation.setEmulatedMedia", { features: [{ name: "forced-colors", value: "active" }] });
    ok(await t.js(`(() => { const d = getComputedStyle(document.querySelector("[data-gs-tile] .gs-dot")).backgroundColor, p = document.createElement("p"); p.style.background = "Canvas"; document.body.append(p); return d !== getComputedStyle(p).backgroundColor })()`), "alarm: the dots stay when the system forces its own colours");
    await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, off: ["backup", "disks"] }) }).then(() => 1)`);
    await t.reload();
    await t.until(`document.querySelectorAll("[data-gs-tile]").length > 3 && ${ALERTS}`);
    ok(await t.js(`!document.querySelector('[data-gs-tile="backup"],[data-gs-tile="raid"]') && /Family.*Backup/.test(${ALERTS})`), "alarm: it is told for a widget taken off the screen too", await t.js(ALERTS));
    await press(t, "Backup");
    ok(await t.js(`/70 h old\\n.+limit is 36 h/.test(${PANEL})`), "alarm: a click on it tells why", await t.js(PANEL));
    await press(t, "Put on the screen");
    await wait(500);
    ok(await t.js(`!!document.querySelector('[data-gs-tile="backup"]')`), "alarm: and brings the widget back");
  });
const alarmPhone = () =>
  set(
    "alarm",
    async (t) => {
      await whole(t, "alarm on a phone");
      await below(t, "alarm on a phone");
      ok(await t.js(`(() => { const a = document.querySelector(".gs-alerts")?.getBoundingClientRect(), g = document.querySelector('[data-gs-tile="cpu"]').getBoundingClientRect(); return a && a.height > 40 && a.top >= 0 && a.bottom <= g.top })()`), "alarm on a phone: a card above the widgets");
      ok(await t.js(`(() => { const rows = [...document.querySelectorAll(".gs-alert")]; return rows.every((e) => e.offsetHeight >= 44 && getComputedStyle(e, "::after").content.includes("›")) && /^5 more: Work, WD/.test(rows.pop().innerText) })()`), "alarm on a phone: rows for a finger, the last one names what it holds", await t.js(ALERTS));
      const [x, y] = await t.js(centre('[data-gs-tile="ups"]'));
      // Chrome makes no click of a touch in a tab that is not the front one, and here are many: so a press.
      // Both at once: on a busy machine the answer to the first comes late, and a long press lifts the widget.
      await Promise.all([t.mouse("mousePressed", x, y), t.mouse("mouseReleased", x, y)]);
      ok(await t.until(`/On battery[^\\n]*\\n.+[\\s\\S]*44%/.test(${PANEL})`), "alarm on a phone: a press tells why", await t.js(PANEL));
      await t.shot("panel-phone");
      const cards = `(() => { const at = (id) => +document.querySelector('[data-gs-tile="' + id + '"]').closest(".gs-pack, .gs-box > *").style.order; return Math.sign(at("ups") - at("cpu")) })()`;
      const inside = `[...document.querySelector('[data-gs-tile="ups"]').parentElement.querySelectorAll("[data-gs-tile]")].map((e) => e.dataset.gsTile).join()`;
      for (const [way, card, list] of [["Move forward", 1, "backup,ups"], ["Move back", 1, "ups,backup"], ["Move back", -1, "ups,backup"]]) {
        await press(t, way);
        await t.until(`${cards} === ${card} && ${inside} === "${list}"`);
        const now = [await t.js(cards), await t.js(inside)];
        ok(now.join() === [card, list].join(), `alarm on a phone: "${way}": first inside the card, past its edge the whole card`, now);
      }
      await press(t, "×");
      await press(t, "5 more");
      ok(await t.js(`/Photos: no answer/i.test(${PANEL}) && /Work: hot/i.test(${PANEL})`), "alarm on a phone: the rest is one touch away", await t.js(PANEL));
    },
    PHONE,
  );
// The narrowest screens, and the small tiles of a wide one.
const small = () =>
  set(
    "alarm",
    async (t) => {
      ok((await t.js(LEAST)) >= 12, "320 pixels: no letter is smaller than 12", await t.js(LEAST));
      await whole(t, "320 pixels");
      await below(t, "320 pixels");
      ok(await t.js(`document.documentElement.scrollWidth <= innerWidth`), "320 pixels: nothing sticks out at the side");
      const names = await t.js(`[...document.querySelectorAll('[data-gs-tile^="usb"] .gs-name')].map((e) => { const r = document.createRange(), l = e.lastElementChild || e; r.selectNodeContents(l); const a = r.getBoundingClientRect(), b = e.getBoundingClientRect(); return [e.textContent, a.right <= b.right + 1 && getComputedStyle(l).textOverflow !== "ellipsis"] })`);
      ok(names?.map((n) => n[0]).join() === "WD Elements Backup A,WD Elements Backup B" && names.every((n) => n[1]), "320 pixels: two disks with the same beginning are told apart by the end of the name", names);
    },
    SMALL,
  );
const tiny = async () => {
  const s = await server({ DEMO: "alarm" });
  const t = await tab(s.url);
  await t.until(DRAWN);
  ok(await t.until(NOTED), "small tiles: the page has written its own word first");
  await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, size: "s", at: { now: 2 } }) }).then(() => 1)`);
  await t.reload();
  ok(await t.until(`document.documentElement.dataset.gsSize === "s" && ${DRAWN}`), "small tiles: the saved size is there");
  await wait(1000);
  ok((await t.js(LEAST)) >= 12, "small tiles: no letter is smaller than 12", await t.js(LEAST));
  await whole(t, "small tiles");
  ok(await t.js(`((all) => all.length > 5 && all.every((d) => d.getBoundingClientRect().right <= d.nextSibling.getBoundingClientRect().left + 1))([...document.querySelectorAll(".gs-label > .gs-dot")])`), "small tiles: the dot stands before the name, not on it");
  ok(await t.js(`!document.querySelector(".gs-fill") && +document.querySelector('[data-gs-tile="now"]').closest(".gs-pack").style.order > 2000`), "small tiles: a widget that you put among the apps stands there, and nothing is kept free");
  // By the eye, not by the numbers: after two apps means after the second one that is seen, wherever our own cards stand in the page.
  const order = await t.js(`[...document.querySelectorAll(".apps-panel-app-card-item, .gs-pack:has([data-gs-tile=now]), [data-gs-tile=now]:not(.gs-pack *)")].map((e) => [e.matches(".apps-panel-app-card-item"), +getComputedStyle(e).order]).sort((a, b) => a[1] - b[1]).findIndex((e) => !e[0])`);
  ok(order === 2, "small tiles: and it stands after as many apps as you chose", order);
  await t.shot("small");
  t.close(), s.stop();
};
const unknown = () =>
  set("unknown", async (t) => {
    const [answers, why] = [await t.js(ANSWERS), await t.js(WHY)];
    ok(answers === "Not checked,Not checked", "unknown: no go-ahead", answers);
    ok(/^Backup; RAID; ZimaOS update; /.test(why), "unknown: the tile names what gave no answer", why);
    await below(t, "unknown");
    await readable(t, "unknown");
    await whole(t, "unknown");
    await t.js(`document.querySelector('[data-gs-tile="now"]').click()`);
    const said = await t.js(PANEL);
    ok(["Backup", "RAID", "ZimaOS update", "Time Machine", "Jellyfin", "UPS", "Films"].every((x) => said?.includes(`${x}\nnot checked`)), "unknown: what could not be checked is named, all of it", said);
  });
// A server on battery that copies, and one whose figures are old: the two states between "fine" and "trouble".
const both = (screen) =>
  set(
    "both",
    async (t) => {
      const [answers, why, told] = [await t.js(ANSWERS), await t.js(WHY), await t.js(ALERTS)];
      ok(answers === "Not now,No" && /^On battery since .*; Backup: 64%; Family: disk is failing; Family: disk missing/.test(why), "battery and a copy at once: not now, with every reason", [answers, why]);
      ok(/Backup: 52 h old/.test(told), "battery and a copy at once: a copy that is too old is told while a new one runs", told);
      ok(await t.js(`/^64%Backup52 h old$/.test(document.querySelector('[data-gs-tile="backup"]').textContent)`), "battery and a copy at once: on its tile too", await t.js(`document.querySelector('[data-gs-tile="backup"]').textContent`));
      if (!screen) {
        await readable(t, "battery and a copy at once");
        await t.js(`document.body.style.background = "#fff"`);
        await t.shot("both-white");
      }
      await t.js(`document.querySelector('[data-gs-tile="backup"]').click()`);
      ok(await t.js(`/limit is 36 h[\\s\\S]*Copying now\\n64%/.test(${PANEL})`), "battery and a copy at once: the panel has the limit and the progress", await t.js(PANEL));
    },
    screen,
  );
const stale = () =>
  set("stale", async (t) => {
    const says = (id) => t.js(`document.querySelector('[data-gs-tile="${id}"]').textContent`);
    const panel = async (id) => (await t.js(`document.querySelector('[data-gs-tile="${id}"]').click()`), t.js(PANEL));
    ok(/^Not checked,Checking$/.test(await t.js(ANSWERS)), "stale figures: no go-ahead", await t.js(ANSWERS));
    ok(/Broke off$/.test(await says("backup")) && /^Backup: broke off$/.test(await t.js(ALERTS)), "a backup that broke off: on its tile and above the grid", [await says("backup"), await t.js(ALERTS)]);
    ok(/The last run at \d\d:\d\d.* ended without the sign of success\. Look at its log/.test(await panel("backup")), "a backup that broke off: when, and what to do", await t.js(PANEL));
    ok(/Looked at \d\d:\d\d:\d\d:[\s\S]*eject the disk in ZimaOS before you pull it out/.test(await panel("now")), "stale figures: when the server was looked at, and how a USB disk is taken out", await t.js(PANEL));
    ok(!(await t.js(`!!document.querySelector('[data-gs-tile="raid"] .gs-ok')`)), "an array whose disks do not tell has no green dot");
    ok(/Health unknown/.test(await panel("raid")), "and says so in words", await t.js(PANEL));
    ok(/Health asked\n3 h ago/.test(await panel("disk")) && /Health asked\n3 days ago/.test(await panel("usb")), "a sleeping disk: how old its answer is", await t.js(PANEL));
    ok(await t.js(`/, 82% used, [\\d.]+ [GT]B free(,|$)/.test(document.querySelector('[data-gs-tile="usb"]').getAttribute("aria-label")) && /82% used/.test(document.querySelector('[data-gs-tile="usb"]').title)`), "a disk: its figure is what is free, and how much is used is said too");
  });
// What could not be asked is no "No backup yet", and what is hot or full is told by a word, not by the colour alone.
const TOLD = [
  ["a backup that could not be asked", { backup: { at: null } }, "backup", /Not checked$/, /^$/],
  ["a copy that cannot be looked at", { backup: { at: ago(3600), blind: true } }, "backup", /Not checked$/, /^$/],
  ["a late copy, and the next cannot be looked at", { backup: { at: ago(80 * 3600), blind: true } }, "backup", /3 days old$/, /Backup: 3 days old/],
  ["no copy yet", { backup: { at: 0 } }, "backup", /No backup yet$/, /Backup: no backup yet/],
  ["a copy three days old", { backup: { at: ago(80 * 3600) } }, "backup", /^\d+ [A-Z][a-z]{2}Backup3 days old$/, /Backup: 3 days old/],
  ["no way out to the internet", { net: { up: true, link: 1000, rx: 1e9, tx: 1e9, out: false } }, "net", /No internet/, /Network: no internet/],
  ["the internet was not asked", { net: { up: true, link: 1000, rx: 1e9, tx: 1e9, out: null } }, "net", /^NetworkMbit/, /^$/],
  ["a hot processor", { cpu: { busy: 20, temp: 84, watt: 9 } }, "cpu", /Hot, 84 °C$/, /^$/],
  ["a full memory", { ram: { used: 95, free: 4e8 } }, "ram", /Almost full$/, /^$/],
  ["a disk that fills up", { disks: [{ ...RAID, used: 88, free: 1e11, room: "filling", asked: ago(0) }] }, "raid", /Filling up$/, /Family: filling up/],
];
const told = async ([what, demo, id, tile, alerts]) => {
  const s = await server({ DEMO: JSON.stringify(demo) });
  const t = await tab(s.url);
  await t.until(DRAWN.replace("5", "4"));
  await wait(500);
  const said = [await t.js(`document.querySelector('[data-gs-tile="${id}"]').textContent`), await t.js(ALERTS)];
  ok(tile.test(said[0]) && alerts.test(said[1]), `${what}: told in words`, said);
  t.close(), s.stop();
};
// Things that lie on one another: tiles, the lines of a tile, the chips of the alarms, the grip and the rings, the mark of an app and what is around it.
const OVER = `(() => {
  const seen = (e) => e.getClientRects().length && getComputedStyle(e).visibility !== "hidden";
  const box = (e) => {
    const b = e.getBoundingClientRect(), r = document.createRange();
    if ((e.children.length && !e.matches(".gs-num")) || !e.textContent.trim()) return b;
    r.selectNodeContents(e);
    const a = r.getBoundingClientRect();
    return { left: Math.max(a.left, b.left), right: Math.min(a.right, b.right), top: Math.max(a.top, b.top), bottom: Math.min(a.bottom, b.bottom) };
  };
  const hit = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 1;
  const out = [];
  const pairs = (list, name) => list.filter(seen).forEach((a, i, all) => all.slice(i + 1).forEach((b) => hit(box(a), box(b)) && out.push(name + ": " + (a.textContent || a.className) + " / " + (b.textContent || b.className))));
  const all = (s, of = document) => [...of.querySelectorAll(s)];
  pairs(all(".gs-alerts, .gs-box > [data-gs-tile], .gs-pack, .gs-gear, .apps-panel-app-card-item"), "cards");
  pairs(all(".gs-alert"), "alarms");
  for (const t of all("[data-gs-tile]")) pairs(all(".gs-num, .gs-dot, .gs-name, .gs-note, .gs-answer, .gs-why, .gs-head > *:not(.gs-label), .gs-bar, .gs-graph, .gs-battery, .gs-week", t).filter((e) => !e.closest(".gs-answer") || e.matches(".gs-answer")), "in a tile");
  for (const g of all(".gs-grip")) if (getComputedStyle(g).opacity > 0) for (const e of all(".gs-ring, .gs-num, .gs-bar, .gs-graph, .gs-battery, .gs-week, .gs-name, .gs-note, .gs-answer, .gs-head > *", g.parentElement)) if (seen(e) && hit(box(g), box(e))) out.push("grip: " + e.textContent);
  for (const m of all("[data-gs-mark]")) {
    const r = m.getBoundingClientRect(), name = m.querySelector("span.truncate").getBoundingClientRect(), img = m.querySelector("img").getBoundingClientRect(), s = getComputedStyle(m, "::before"), c = m.querySelector(".desktop-card-surface");
    if (c.scrollHeight > c.clientHeight + 1 || name.bottom + 16 > r.bottom) out.push("mark: no room under " + m.textContent);
    if (m.dataset.gsMark === "No answer") {
      const top = r.top + parseFloat(s.top), left = r.left + parseFloat(s.left);
      if (top < r.top || left + 20 > r.right || Math.abs(left + 20 - img.right - 7) > 2 || Math.abs(img.top - top - 7) > 2) out.push("mark: not at the corner of the icon " + [top - img.top, left + 20 - img.right]);
    }
  }
  return out.join("; ");
})()`;
const sound = async (t, name) => {
  const seen = [await t.js(`document.documentElement.scrollWidth <= innerWidth`), await t.js(LEAST), await t.js(CUT), await t.js(OVER)];
  ok(seen[0] === true && seen[1] >= 12 && seen[2] === "" && seen[3] === "", `${name}: nothing sticks out, is under 12 pixels, is cut off or lies on another`, seen);
};
const sized = (t, size) => t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, size: "${size}" }) }).then(() => 1)`);
// The narrowest screen with that line and long names: the chips give way, not the last one.
const narrow = async () => {
  const long = (i) => ({ ...RAID, kind: "disk", name: `Seagate Expansion Portable ${i}`, state: "", health: "failing", asked: ago(0) });
  const s = await server({ DEMO: JSON.stringify({ disks: [1, 2, 3, 4, 5].map(long) }) });
  const t = await tab(s.url, { width: 660, height: 900, scale: 1 });
  await t.until(`document.querySelectorAll(".gs-alert").length === 4`);
  await wait(500);
  const chips = await t.js(`[...document.querySelectorAll(".gs-alert")].map((e) => { const r = e.getBoundingClientRect(); return [Math.round(r.top), Math.round(r.right), ...[...e.children].slice(0, 2).map((x) => x.scrollWidth <= x.clientWidth)] })`);
  const edge = await t.js(`document.querySelector(".gs-alerts").getBoundingClientRect().right`);
  ok(chips.every((c) => c[0] === chips[0][0] && c[1] <= edge + 1) && !chips[0][2] && chips[0][3] && chips[3][2], "660 pixels: long alarms stay one line, the name is cut and not what is wrong, the number of the rest is whole", [chips, edge]);
  await t.shot("narrow");
  t.close(), s.stop();
};
// Every width with every size of tile. A page made twice as large is a screen half as wide with two dots for one.
const SCREENS = [
  ["320 pixels", { width: 320, height: 640, scale: 2, mobile: true }],
  ["390 pixels", { width: 390, height: 844, scale: 2, mobile: true }],
  ["768 pixels", { width: 768, height: 1024, scale: 1, mobile: true }],
  ["1440 pixels", { width: 1440, height: 900, scale: 1 }],
  ["1440 pixels at 200%", { width: 720, height: 450, scale: 2 }],
];
const width = async ([name, screen], demo) => {
  const s = await server({ DEMO: demo });
  const t = await tab(s.url, screen);
  ok(await t.until(DRAWN.replace("5", "4")), `${demo}, ${name}: the widgets are drawn`);
  for (const size of ["m", "s", "l"]) {
    if (size !== "m") {
      await sized(t, size);
      await t.reload();
      ok(await t.until(`document.documentElement.dataset.gsSize === "${size}" && ${DRAWN.replace("5", "4")}`), `${demo}, ${name}: the size is ${size}`);
    }
    await wait(400);
    await sound(t, `${demo}, ${name}, ${size}`);
    await t.shot(`w-${demo}-${screen.width}-${size}`);
  }
  if (demo === "alarm" && screen.width > 640) {
    const chips = await t.js(`[...document.querySelectorAll(".gs-alert")].map((e) => { const r = e.getBoundingClientRect(); return [Math.round(r.top), r.right <= innerWidth, e.children[0].scrollWidth <= e.children[0].clientWidth] })`);
    ok(chips.length === 4 && chips.every((c) => c[0] === chips[0][0] && c[1]) && chips[3][2], `${name}: the alarms are one line, and "more" is seen whole`, chips);
  }
  t.close(), s.stop();
};
const WIDTHS = [...SCREENS.flatMap((x) => [[x, "alarm"], [x, "both"]]), [SCREENS[3], "unknown"], [SCREENS[1], "unknown"]];
// The Tab key goes as the eye does: the alarms, the widgets in their order, the apps, the tile of the settings.
const STOPS = `(() => { const e = document.activeElement; return !e || e === document.body ? "" : e.matches(".gs-alert") ? "alarm" : e.matches(".gs-gear") ? "gear" : e.dataset.gsTile || e.tagName })()`;
const tabs = async () => {
  const s = await server({ DEMO: "alarm" });
  const t = await tab(s.url);
  await t.until(DRAWN);
  await wait(500);
  const walk = async () => {
    await t.js(`document.activeElement?.blur(), getSelection().removeAllRanges()`);
    const stops = [];
    for (let i = 0; i < 30; i++) {
      await key(t, "Tab");
      const stop = await t.js(STOPS);
      if (stops.length && (stop === "" || (stop === stops[0] && stop !== "alarm"))) break;
      stops.push(stop);
      if (stop === "gear") break;
    }
    return stops.filter((x) => !/BUTTON|INPUT/.test(x)).join();
  };
  const first = await walk();
  ok(first === "alarm,alarm,alarm,alarm,cpu,ram,sys,raid,disk,usb,usb1,ups,backup,now,net,tidy,gear", "the Tab key goes as the eye does", first);
  // Moved while it has the focus: the order follows, the focus stays.
  await t.js(`document.querySelector('[data-gs-tile="net"]').focus()`);
  await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, order: ["clock", "net", "cpu", "ram", "own", "disks", "ups", "backup", "now"], join: ["ram"] }) }).then(() => 1)`);
  await t.js(`Object.defineProperty(document, "hidden", { value: false, configurable: true }), document.dispatchEvent(new Event("visibilitychange"))`);
  ok(await t.until(`document.querySelector(".gs-box [data-gs-tile]")?.dataset.gsTile === "net"`, 4000), "a new layout: the page has the widgets in their new order");
  ok((await t.js(STOPS)) === "net", "and the focus is where it was", await t.js(STOPS));
  // Join says with which card, and puts it there.
  await key(t, "Enter");
  await wait(200);
  ok(await press(t, "Join with CPU and RAM"), "Join names the card beside it", await t.js(PANEL));
  await wait(500);
  ok(await t.js(`document.querySelector('[data-gs-tile="net"]').parentElement === document.querySelector('[data-gs-tile="cpu"]').parentElement`), "a widget is joined without dragging");
  ok(await t.js(`!!document.querySelector("dialog.gs-details .gs-acts :focus, dialog.gs-details button:focus")`), "and the focus stays in the panel", await t.js(STOPS));
  t.close(), s.stop();
};
// Where the apps stand: the first at the left edge under all the widgets, the rest after it without a gap.
const ROWS = `(() => {
  const at = (s) => [...document.querySelectorAll(s)].map((e) => e.getBoundingClientRect()).filter((r) => r.width);
  const apps = at(".apps-panel-app-card-item"), low = Math.max(...at("[data-gs-tile], .gs-pack, .clock-state").map((r) => r.bottom)), left = Math.min(...at("[data-gs-tile], .gs-pack, .apps-panel-app-card-item").map((r) => r.left));
  const columns = [...new Set(apps.map((r) => Math.round(r.left)))].sort((a, b) => a - b);
  return apps[0].top > low - 1 && Math.abs(apps[0].left - left) < 8 && apps.every((r, i) => Math.round(r.left) === columns[i % columns.length]);
})()`;
const below = async (t, name) => ok(await t.js(ROWS), `${name}: the apps have rows of their own under the widgets`);
// Every place the first app has had since the page was opened.
const JUMPS = `window.tops = new Set(); (function look() { const a = document.querySelector(".gs-grid .apps-panel-app-card-item"); if (a && document.querySelector(".gs-box")) tops.add(Math.round(a.getBoundingClientRect().top)); requestAnimationFrame(look) })()`;
const many = () =>
  set(
    "many",
    async (t) => {
      await below(t, "many disks");
      const names = await t.js(`[...document.querySelectorAll(".gs-name span")].map((e) => e.textContent)`);
      ok(names.includes("😀архив") && names.every((x) => x.isWellFormed()), "many disks: a name in any script is cut between letters", names);
      // The icons come last, as on a slow machine: only when all is loaded does the browser look for the place on the page where it was, and it may scroll.
      await t.c("Fetch.enable", { patterns: [{ resourceType: "Image" }] });
      await t.reload();
      ok(await t.until(DRAWN), "many disks: the widgets are drawn before the icons come");
      await t.c("Fetch.disable");
      ok(await t.until(`document.readyState === "complete"`), "many disks: the page is loaded to the end, the icons too");
      await wait(1500);
      ok(await t.js(`tops.size === 1`), "many disks: the apps do not jump when the figures come", await t.js(`[...tops]`));
    },
    { init: JUMPS },
  );
// The night clean-up. One tab, whose figures change on their way as on a server from night to night.
const NIGHT = { at: ago(3 * 3600), state: "ok", moving: null, down: [], stale: [], skipped: [], freed: 1.2e9, since: ago(40 * 86400), left: [], why: "" };
const date = (s) => `${new Date(s * 1000).getDate()} ${new Date(s * 1000).toLocaleString("en", { month: "short" })}`;
const dated = (s) => `${date(s)} ${new Date(s * 1000).getFullYear()}`;
const MONTH = 30 * 86400, YOUNG = ago(2 * 86400);
const twist = (t, tidy) => t.js(`window.twist = (d) => { ${tidy === undefined ? "delete d.tidy" : `d.tidy = ${JSON.stringify(tidy)}`} }`);
const TIDY = `document.querySelector('[data-gs-tile="tidy"]')`;
const LEVEL = `(${TIDY}?.querySelector(".gs-dot")?.className.replace(/.*gs-(ok|grey|warn|bad).*/, "$1") || "no")`;
// A good night says when it was done. While it works it says at what, and has no dot: it is not "fine" yet.
const DONE = /^Tidy ?done \d\d:\d\d$/;
const WORD = `document.querySelector(".gs-word")?.innerText || ""`;
const HTML = `<img src=x onerror="window.hurt=1">`;
// The command is long and has no spaces to break at in its path: how much of the panel or the word sticks out of it, or of the screen.
const WIDER = (e) => `[...document.querySelectorAll("${e}, ${e} *")].filter((x) => x.scrollWidth > x.clientWidth + 1 && x.clientWidth || x.getBoundingClientRect().right > innerWidth).map((x) => x.className + " " + x.scrollWidth + ">" + x.clientWidth)`;
const NIGHTS = [
  ["a good night", {}, DONE, "ok", /^$/, new RegExp(`Last night[\\s\\S]*\\d\\d:\\d\\d[\\s\\S]*Freed since ${date(NIGHT.since)}[\\s\\S]*1\\.2 GB[\\s\\S]*sudo /etc/tidyhome/tidyhome tidy off`)],
  ["a good night that freed little", { freed: 34.4e6 }, DONE, "ok", /^$/, /Freed since[^\n]*\n+34 MB/],
  ["a good night with nothing to free, an hour after the 30 days", { freed: 0, since: ago(MONTH + 3600) }, DONE, "ok", /^$/, /Freed since[^\n]*\n+nothing/],
  ["the trash still waits", { since: YOUNG }, DONE, "ok", /^$/, new RegExp(`Nothing leaves the network trash before ${date(YOUNG + MONTH)}\\.`)],
  ["the trash waits longer by the settings", { since: ago(MONTH), days: 90 }, DONE, "ok", /^$/, new RegExp(`Nothing leaves the network trash before ${date(ago(MONTH) + 90 * 86400)}\\.`)],
  ["the trash waits for more than a year", { since: YOUNG, days: 400 }, DONE, "ok", /^$/, new RegExp(`Nothing leaves the network trash before ${dated(YOUNG + 400 * 86400)}\\.`)],
  ["the trash waits a month, however short the settings", { since: YOUNG, days: 7 }, DONE, "ok", /^$/, new RegExp(`Nothing leaves the network trash before ${date(YOUNG + MONTH)}\\.`)],
  ["the settings leave the trash alone", { since: YOUNG, days: 0 }, DONE, "ok", /^$/, /old Docker images, build leftovers and very large logs of apps\./],
  ["something was left alone", { left: ["Old images are left alone: a list is not clear", "The network trash is left alone"] }, /^Tidy ?2 left alone$/, "grey", /^$/, /Old images are left alone: a list is not clear\s*\n\s*The network trash is left alone/],
  ["no news", null, /^Tidy ?No news$/, "grey", /^$/, /two days\. To look at it: sudo \/etc\/tidyhome\/tidyhome tidy$/m],
  ["a word of a later version", { state: "dancing" }, /^Tidy ?No news$/, "grey", /^$/, /two days/],
  ["switched off", { state: "off", since: YOUNG }, /^Tidy ?Off$/, "grey", /^$/, /sudo \/etc\/tidyhome\/tidyhome tidy on[\s\S]*When it is on, it clears/],
  ["a night cut off", { state: "unknown", why: "The disk did not answer" }, /^Tidy ?Not finished$/, "warn", /^Tidy: not finished$/, /The disk did not answer/],
  ["a night cut off without a reason", { state: "unknown" }, /^Tidy ?Not finished$/, "warn", /^Tidy: not finished$/, /To look at it: sudo \/etc\/tidyhome\/tidyhome tidy$/m],
  ["an app that did not come back", { update: 1, state: "down", down: ["demo3"] }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down\s+Photos did not come back after an update, and neither did its former version\. Look at its log in ZimaOS\./],
  ["an app that stays behind", { update: 1, state: "stale", stale: ["demo5"] }, /^Tidy ?Music is behind$/, "warn", /^Tidy: Music is behind$/, /Music is behind\s+Music could not be updated for days\.\n/],
  ["an app with a colon in its name", { update: 1, state: "down", down: ["App: beta"] }, /^Tidy ?App: beta is down$/, "bad", /^Tidy: App beta is down$/, /App: beta is down[\s\S]*App: beta did not come back/],
  ["two apps that did not come back", { update: 1, state: "down", down: ["demo3", "demo5"] }, /^Tidy ?2 apps are down$/, "bad", /^Tidy: 2 apps are down$/, /Photos, Music: they did not come back after an update, and neither did their former versions\. Look at their logs in ZimaOS\./],
  ["at work, an hour before the 30 days", { state: "busy", since: ago(MONTH - 3600) }, /^Tidy ?at work$/, "no", /^$/, /at work[\s\S]*Nothing leaves the network trash before (tonight|\d)/],
  ["it clears the trash", { state: "busy", step: "trash" }, /^Tidy ?network trash$/, "no", /^$/, /Now\s+network trash/],
  ["a step of a later version", { state: "busy", step: "constructor" }, /^Tidy ?at work$/, "no", /^$/, /Now\s+at work/],
  ["what it did that night", { update: 1, step: "", updated: ["demo5", "demo3"], took: 3.1e8, macs: ago(7200) }, DONE, "ok", /^$/, /Updated\s+Music, Photos\s+Freed that night\s+0\.3 GB/],
  ["HTML in a name", { update: 1, state: "down", down: [HTML] }, /<img src=x.* is down$/, "bad", /<img src=x/, /<img src=x onerror="window\.hurt=1">/],
  ["HTML in a reason", { state: "unknown", why: HTML, left: [HTML] }, /Not finished$/, "warn", /not finished/, /<img src=x onerror="window\.hurt=1">[\s\S]*<img src=x onerror="window\.hurt=1">/],
];
// The same with the updates of apps, in tabs of their own: they run beside the others.
const SKIPPED = { demo10: "its data lies in a Docker volume", demo4: "it was left out on the home screen", demo6: "UPDATE_SKIP in the settings leaves it out" };
const UPDATING = { update: 1, first: 0, days: 30 };
const UPDATES = [
  ["the apps are updated", {}, DONE, "ok", /^$/, /At night it keeps your apps up to date, each at most once a week, then clears old Docker images[\s\S]*Which apps it leaves as they are, and why: settings, the tile Home screen\./],
  ["it looks at the disks too", { health: 1 }, DONE, "ok", /^$/, /then clears old Docker images[\s\S]*Before that it looks at the disks and at the Time Machine copies\. What it sees: sudo \/etc\/tidyhome\/tidyhome tidy health/],
  ["it does not look at the disks", { health: 0 }, DONE, "ok", /^$/, /^(?![\s\S]*the disks)[\s\S]*then clears old Docker images/],
  ["a version that does not say so", {}, DONE, "ok", /^$/, /^(?![\s\S]*the disks)[\s\S]*then clears old Docker images/],
  ["apps that cannot be updated", { skipped: Object.keys(SKIPPED), reasons: SKIPPED }, DONE, "ok", /^$/, /Which apps it leaves as they are/],
  ["the first updates come tonight", { first: ago(-20 * 3600) }, DONE, "ok", /^$/, /Apps will update themselves from tonight\./],
  ["the first updates come a night later", { first: ago(-30 * 3600) }, DONE, "ok", /^$/, /Apps will update themselves from tomorrow night\./],
  ["the first updates have come", { first: ago(60) }, DONE, "ok", /^$/, /At night it keeps your apps up to date(?![\s\S]*themselves)/],
  ["no updates by the settings", { update: 0 }, DONE, "ok", /^$/, /Each night it clears old[\s\S]*Apps are not updated: UPDATE=0 in \/etc\/tidyhome\/settings\.conf\./],
  ["an app is being updated", { state: "busy", moving: "demo5", step: "updates" }, /^Tidy ?Music$/, "no", /^$/, /Now\s+updating Music/],
  ["the night is at work and no app is being changed", { state: "busy", moving: null }, /^Tidy ?at work$/, "no", /^$/, /Now\s+at work/],
  ["an app is down, another is being updated", { state: "busy", moving: "demo5", down: ["demo3"] }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down[\s\S]*updating Music/],
  ["switched off, and an app is down", { state: "off", down: ["demo3"] }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down[\s\S]*Off\s+To switch it on: sudo[\s\S]*When it is on, it keeps your apps up to date, each at most once a week, then clears/],
  ["a word of a later version, and an app is down", { state: "dancing", down: ["demo3"] }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down[\s\S]*No news/],
  ["a good word, and yet an app is down", { down: ["demo3"] }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down/],
  ["an app is down, the night was cut off", { state: "down", down: ["demo3"], why: "The disk did not answer" }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down[\s\S]*Not finished\s+The disk did not answer/],
  ["an app is down, another is behind", { state: "down", down: ["demo3"], stale: ["demo5"], reasons: { demo5: "its registry was not reached" } }, /^Tidy ?Photos is down$/, "bad", /^Tidy: Photos is down$/, /Photos is down[\s\S]*Music is behind\s+Music could not be updated for days\. The last reason: its registry was not reached\./],
  ["two apps stay behind", { state: "stale", stale: ["demo5", "demo3"], reasons: { demo5: "its registry was not reached", demo3: HTML } }, /^Tidy ?2 apps are behind$/, "warn", /^Tidy: 2 apps are behind$/, /They could not be updated for days\. The last reasons:\nMusic: its registry was not reached\nPhotos: <img src=x onerror="window\.hurt=1">/],
];
const nights = async (screen, list = NIGHTS) => {
  const on = screen ? `${screen.width} pixels, ` : "";
  const s = await server({}), t = await tab(s.url, { ...screen, init: TWIST });
  await t.until(DRAWN);
  for (const [what, tidy, tile, level, alerts, panel] of list) {
    await twist(t, tidy && { ...NIGHT, ...(list === UPDATES && UPDATING), ...tidy });
    await t.until(`${tile}.test(${TILE("tidy")}) && ${LEVEL} === "${level}" && ${alerts}.test(${ALERTS})`, 6000);
    const said = [await t.js(TILE("tidy")), await t.js(LEVEL), await t.js(ALERTS)];
    await t.js(`${TIDY}?.click()`);
    const opened = await t.until(`${panel}.test(${PANEL})`, 4000), words = await t.js(PANEL);
    ok(tile.test(said[0]) && said[1] === level && alerts.test(said[2]) && opened, `${on}Tidy, ${what}: a ${level} dot, its words, its panel`, [...said, words]);
    const wider = await t.js(WIDER("dialog.gs-details[open]"));
    ok(words && !wider.length, `${on}Tidy, ${what}: the panel holds its words`, wider);
    if (screen === SMALL && what === "a good night") await t.shot("tidy-panel-320");
    if (screen !== SMALL && what === "two apps stay behind") await t.shot(`updates-stale${screen ? "-" + screen.width : ""}`);
    if (list === NIGHTS && !tidy?.update) ok(words && !/\bupdate/i.test(said.join() + words), `${on}Tidy, ${what}: nothing about updates`, words);
    if (tidy?.left?.length > 1) {
      const lines = await t.js(`[...document.querySelectorAll("dialog.gs-details .gs-hint")].filter((e) => e.textContent.includes("\\n")).map((e) => getComputedStyle(e).whiteSpace).join()`);
      ok(lines === "pre-line", `${on}Tidy, ${what}: one reason to a line`, lines);
    }
    ok((said[2].match(/:/g) || []).length <= 1, `${on}Tidy, ${what}: one colon at most in the alarm`, said[2]);
    const waits = !!tidy && tidy.state !== "off" && tidy.days !== 0 && tidy.since > ago(Math.max(tidy.days ?? 30, 30) * 86400);
    ok(/Nothing leaves/.test(words) === waits, `${on}Tidy, ${what}: ${waits ? "the panel tells from which day the trash goes" : "no day of the trash in the panel"}`, words);
    ok(/network trash/.test(words) === (tidy?.days !== 0), `${on}Tidy, ${what}: ${tidy?.days === 0 ? "not a word on the trash" : "what goes from the trash is told"}`, words);
    await t.js(`document.querySelector("dialog.gs-details")?.close()`);
    if (screen) await sound(t, `${on}Tidy, ${what}`);
  }
  ok(await t.js(`window.hurt === undefined && !document.querySelector('.gs-box img[src="x"], .gs-details img')`), `${on}Tidy: HTML stays text`);
  // An app that does not answer now stands in the line by its own name.
  await t.js(`window.twist = (d) => { delete d.tidy; d.down = ["App: beta"] }`);
  ok(await t.until(`/^App beta: no answer/.test(${ALERTS})`, 6000), `${on}an app with a colon in its name does not answer: one colon in the alarm`, await t.js(ALERTS));
  await t.js(`document.querySelector(".gs-alert")?.click()`);
  ok(await t.until(`/^App: beta/.test(${PANEL})`, 4000), `${on}and its panel has the whole name`, await t.js(PANEL));
  await t.js(`document.querySelector("dialog.gs-details")?.close()`);
  // An older service under this page tells nothing of the nights.
  await twist(t, undefined);
  ok(await t.until(`!${TIDY} && !!document.querySelector('[data-gs-tile="net"]')`, 6000), `${on}no figures of the nights: no widget`);
  await t.js(`document.querySelector(".gs-gear").click()`);
  await t.until(`!!document.querySelector(".gs-window .gs-about")`);
  ok(await t.js(`![...document.querySelectorAll(".gs-window li")].some((e) => /Tidy/.test(e.textContent))`), `${on}no figures of the nights: not offered in the settings`);
  ok(!t.errors.length, `${on}Tidy: no errors of ours`, t.errors);
  t.close(), s.stop();
};
// That apps update themselves is told once, before the first time. It has a date, so the word about the clean-up waits for it: never both.
const NEWS = { ...NIGHT, ...UPDATING, first: ago(-20 * 3600) };
const SECTION = `document.querySelector(".gs-window [data-gs-section=updates]")`;
const wordButton = (t, text) => t.js(`(() => { const b = [...document.querySelectorAll(".gs-word button")].find((b) => b.textContent === "${text}"); b?.click(); return !!b })()`);
const putProfile = (t, what) => t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: ${JSON.stringify(JSON.stringify(what))} }).then(() => 1)`);
const CLEANS = `/cleans up at night/.test(${WORD})`, COMES = `/^Apps will update themselves from tonight\\.\\s+Settings\\s+Got it$/.test(${WORD})`;
const news = async (screen) => {
  const on = screen ? `${screen.width} pixels, ` : "", kept = () => t.js(`${PROFILE}.then((d) => JSON.stringify(d))`);
  const s = await server({ DEMO: JSON.stringify({ tidy: NEWS }) }), t = await tab(s.url, { ...screen });
  await t.until(DRAWN);
  ok(await t.until(SAID, 5000) && (await t.js(COMES)), `${on}both unread: that the apps update themselves comes first`, await t.js(WORD));
  await wait(2500);
  ok((await t.js(`document.querySelectorAll(".gs-word").length`)) === 1 && (await kept()) === '{"v":1,"toldUpdates":true}', `${on}one word at a time, and the one about the clean-up is not noted as told before it is shown`, [await t.js(WORD), await kept()]);
  if (!screen) await t.shot("updates-word");
  await t.reload();
  await t.until(DRAWN);
  ok(await t.until(COMES, 5000), `${on}the updates, a reload before it was read: the word is there`, await t.js(WORD));
  // By the keyboard alone, as a person who does not want it.
  await t.js(`[...document.querySelectorAll(".gs-word button")][0].focus()`);
  await key(t, "Enter");
  ok(await t.until(`(() => { const e = ${SECTION}, w = document.querySelector(".gs-window"); if (!e) return false; const a = e.getBoundingClientRect(), b = w.getBoundingClientRect(); return a.top >= b.top - 2 && a.top < b.bottom - 100 && e.contains(document.activeElement) })()`, 5000), `${on}Settings opens the window at the updates`);
  await wait(2500);
  ok(await t.js(`!document.querySelector(".gs-word") && /Apps will update themselves from tonight\\./.test(${SECTION}.innerText)`), `${on}the word is gone, none comes behind the window, and the window tells when they begin`, await t.js(WORD));
  ok((await kept()) === '{"v":1,"toldUpdates":true}', `${on}the word about the clean-up is not noted as told while the window hides it`, await kept());
  await key(t, "Escape");
  ok(await t.until(CLEANS, 5000), `${on}the window is closed: then the word about the clean-up`, await t.js(WORD));
  const wider = await t.js(WIDER(".gs-word"));
  ok(!wider.length, `${on}the word after the other holds its words`, wider);
  ok(await t.js(`${PROFILE}.then((d) => d.v === 1 && d.told && d.toldUpdates && Object.keys(d).length === 3)`), `${on}the profile knows both, and nothing else is written`, await kept());
  const other = await tab(s.url, screen ? {} : PHONE);
  await other.until(DRAWN);
  await wait(2500);
  ok(await other.js(`!!${TIDY} && !document.querySelector(".gs-word")`), `${on}another device: neither is told again`, await other.js(WORD));
  other.close();
  await wordButton(t, "Got it");
  await t.reload();
  await t.until(DRAWN);
  await wait(2500);
  ok(await t.js(`!!${TIDY} && !document.querySelector(".gs-word")`), `${on}both were read: not told again after a reload`, await t.js(WORD));
  ok(!t.errors.length, `${on}the two words: no errors of ours`, t.errors);
  t.close(), s.stop();
};
// Who leaves the word about the clean-up unread is told of the updates all the same, and finds the former again afterwards.
const unreadFirst = async () => {
  const s = await server({}), t = await tab(s.url, { init: TWIST }), one = () => t.js(`document.querySelectorAll(".gs-word").length === 1`);
  await t.until(DRAWN);
  ok(await t.until(CLEANS, 5000), "only the clean-up has something to say: its word is there", await t.js(WORD));
  await twist(t, { ...NEWS, state: "down", down: ["demo3"] });
  ok((await t.until(COMES, 6000)) && (await one()), "it is left unread, and the updates are ahead: their word takes its place, beside an alarm, too", await t.js(WORD));
  ok(await t.js(`/is down/.test(${ALERTS})`), "the alarm stays where it is", await t.js(ALERTS));
  await twist(t, { ...NEWS, first: ago(10) });
  ok((await t.until(CLEANS, 6000)) && (await one()), "the first night of updates begins while the page is open: the one about the clean-up is there again", await t.js(WORD));
  await twist(t, NEWS);
  await t.until(COMES, 6000);
  await wordButton(t, "Got it");
  ok(await t.until(CLEANS, 5000), "the updates are read: the one about the clean-up is there again", await t.js(WORD));
  await t.reload();
  await t.until(DRAWN);
  ok(await t.until(CLEANS, 5000), "and after a reload", await t.js(WORD));
  ok(!t.errors.length, "a word left unread: no errors of ours", t.errors);
  t.close(), s.stop();
  // The server keeps one of the two and refuses the other.
  const r = await server({ DEMO: JSON.stringify({ tidy: NEWS }) }), x = await tab(r.url, { init: `(() => { const ask = fetch; window.fetch = (u, o) => (o?.method === "POST" && /toldUpdates/.test(o.body) ? Promise.resolve(new Response("{}", { status: 500 })) : ask(u, o)); })()` });
  await x.until(DRAWN);
  ok(await x.until(CLEANS, 8000), "the word about the updates cannot be kept: the other one is not held up", await x.js(WORD));
  x.close(), r.stop();
};
// Who had 1.3 has read the first word long ago.
const upgraded = async (screen) => {
  const s = await server({}), t = await tab(s.url, { ...screen, init: TWIST }), on = screen ? "320 pixels, " : "";
  await t.until(DRAWN);
  await t.until(NOTED);
  await putProfile(t, { v: 1, told: true });
  await t.js(`sessionStorage.clear()`);
  await t.reload();
  await t.until(DRAWN);
  await twist(t, { ...NEWS, first: ago(-30 * 3600) });
  ok(await t.until(`/^Apps will update themselves from tomorrow night\\./.test(${WORD})`, 6000), `${on}after an update of TidyHome: the word about the apps comes at once`, await t.js(WORD));
  const wider = await t.js(WIDER(".gs-word"));
  ok(!wider.length, `${on}the word about the updates holds its words`, wider);
  const buttons = await t.js(`[...document.querySelectorAll(".gs-word button")].map((e) => { const r = e.getBoundingClientRect(); return [r.height >= 44, r.left >= 0, r.right <= innerWidth, r.bottom <= innerHeight].every(Boolean) }).join()`);
  ok(buttons === "true,true", `${on}both its buttons are on the screen and large enough for a finger`, buttons);
  await t.shot(`updates-word-upgraded${screen ? "-320" : ""}`);
  if (!screen) {
    await twist(t, NEWS);
    ok(await t.until(`/from tonight/.test(${WORD})`, 6000), "a day later the same word says tonight");
    await twist(t, { ...NEWS, first: ago(10) });
    ok(await t.until(`!(${SAID})`, 6000), "the first night has begun: the word goes");
    for (const [what, tidy] of [["the updates are off", { ...NEWS, update: 0, first: 0 }], ["an older night service", { ...NIGHT, days: 30 }], ["the clean-up is off", { ...NEWS, state: "off", first: 0 }]]) {
      await twist(t, NEWS);
      await t.until(SAID, 6000);
      await twist(t, tidy);
      ok(await t.until(`!(${SAID})`, 6000), `${what}: no word about updates`, await t.js(WORD));
    }
  }
  ok(!t.errors.length, `${on}after an update of TidyHome: no errors of ours`, t.errors);
  t.close(), s.stop();
};
// Which apps are left as they are: in the settings, with the reason of each, and a box to leave one out.
const LONG = "The photographs of the whole family since nineteen hundred and eighty-four, volume 2: “the best”", RTL = "תמונות המשפחה 2024 (גיבוי)";
const ROW = (name) => `[...document.querySelectorAll(".gs-window [data-gs-section=updates] li")].find((e) => e.querySelector("bdi").textContent === ${JSON.stringify(name)})`;
const ROWOF = (name) => `(() => { const e = ${ROW(name)}, i = e?.querySelector("input"), n = i && document.getElementById(i.getAttribute("aria-describedby")); return e ? [i.checked, i.disabled, n?.textContent || ""].join("|") : "no row" })()`;
// What the window says of the last change, and in it the changes that were not saved.
const STATUS = `document.querySelector(".gs-window .gs-status")?.textContent`, WORDS = `(document.querySelector(".gs-window .gs-status .gs-notsaved")?.textContent ?? null)`;
const space = async (t) => {
  for (const type of ["keyDown", "keyUp"]) await t.c("Input.dispatchKeyEvent", { type, key: " ", code: "Space", windowsVirtualKeyCode: 32, text: type === "keyDown" ? " " : undefined });
};
// Enter held for a moment, then pressed once more.
const enterTwice = async (t) => {
  const key = { key: "Enter", code: "Enter", windowsVirtualKeyCode: 13 }, down = { ...key, type: "keyDown", text: "\r" };
  for (const e of [down, { ...down, autoRepeat: true }, { ...down, autoRepeat: true }, { ...key, type: "keyUp" }, down, { ...key, type: "keyUp" }]) await t.c("Input.dispatchKeyEvent", e);
};
const openUpdates = async (t) => {
  await t.js(`document.querySelector(".gs-window")?.close()`);
  await t.until(`!document.querySelector(".gs-window")`);
  await t.js(`document.querySelector(".gs-gear").click()`);
  await t.until(`!!document.querySelector(".gs-window .gs-about")`);
  await t.js(`${SECTION}?.scrollIntoView()`);
};
const choices = async (screen) => {
  const on = screen ? `${screen.width} pixels, ` : "";
  const odd = { demo7: "there is no way to tell whether it works", demo8: HTML, "no-tile": "it is switched off", constructor: "it is switched off", demo9: undefined };
  const tidy = { ...NIGHT, ...UPDATING, skipped: [...Object.keys(SKIPPED), ...Object.keys(odd)], stale: ["demo5"], down: ["demo11"], reasons: { ...SKIPPED, ...odd, demo5: "its registry was not reached", demo11: "it did not come back after an update" } };
  const s = await server({}), t = await tab(s.url, { ...screen, init: TWIST });
  await t.until(DRAWN);
  await t.until(NOTED);
  await putProfile(t, { v: 1, told: true, toldUpdates: true, size: "l" });
  await t.js(`sessionStorage.clear()`);
  await t.reload();
  await t.until(DRAWN);
  await t.js(`[["demo7", ${JSON.stringify(LONG)}], ["demo8", ${JSON.stringify(RTL)}]].forEach(([id, name]) => { const e = document.querySelector('[data-app-key$="v2app/' + id + '"]'); e.querySelector("img").alt = e.querySelector("span").textContent = name })`);
  await twist(t, tidy);
  await t.until(`GS.tidy?.skipped.length === 8`, 6000);
  await openUpdates(t);
  for (const [name, row] of [
    ["Movies", "true|true|Another user left it out of the updates."],
    ["Books", "true|true|UPDATE_SKIP in /etc/tidyhome/settings.conf leaves it out of the updates."],
    ["Passwords", "false|false|Not updated: its data lies in a Docker volume."],
    [LONG, "false|false|Not updated: there is no way to tell whether it works."],
    [RTL, `false|false|Not updated: ${HTML}.`],
    ["no-tile", "false|false|Not updated: it is switched off."],
    ["constructor", "false|false|Not updated: it is switched off."],
    ["Cameras", "false|false|Not updated. The reason is not known."],
    ["Music", "false|false|Not updated for days: its registry was not reached."],
    ["Downloads", "false|false|It did not come back after an update."],
    ["Files", "false|false|"],
  ]) ok((await t.js(ROWOF(name))) === row, `${on}updates, ${name}: ${row}`, await t.js(ROWOF(name)));
  ok(await t.js(`(() => { const all = [...${SECTION}.querySelectorAll("li")], n = all.findIndex((e) => !e.querySelector("p").textContent); return n === 10 && all.length === 14 && all.slice(n).every((e) => !e.querySelector("p").textContent) })()`), `${on}updates: who is left as it is stands first, no app is missing`, await t.js(`${SECTION}?.innerText`));
  ok(await t.js(`!/available|newer|outdated|older version/i.test(${SECTION}.innerText) && !window.hurt && !${SECTION}.querySelector("img")`), `${on}updates: no list of new versions, HTML stays text`);
  ok(await t.js(`[...${SECTION}.querySelectorAll("ul")].every((e) => e.previousElementSibling.innerText === "Do not update:") && ${SECTION}.querySelectorAll("ul").length === 2`), `${on}updates: right above the boxes stands what a tick means`, await t.js(`${SECTION}.innerText`));
  ok(await t.js(`[...${SECTION}.querySelectorAll("li")].every((e) => e.querySelector("input").getAttribute("aria-label") === "Do not update " + e.querySelector("bdi").textContent)`), `${on}updates: a screen reader hears what a box does, and of which app`);
  ok(await t.js(`/At night Tidy keeps your apps up to date, each at most once a week\\.[\\s\\S]*What other users tick shows here after the next night\\./.test(${SECTION}.innerText)`), `${on}updates: how often, and when the choices of others show`);
  const wider = await t.js(WIDER(".gs-window"));
  ok(!wider.length, `${on}updates: the window holds its words`, wider);
  const faint = await t.js(`(() => { const lum = (c) => c.match(/[\\d.]+/g).slice(0, 3).map((v) => ((v /= 255) <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4)).reduce((n, v, i) => n + v * [0.2126, 0.7152, 0.0722][i], 0), back = lum(getComputedStyle(document.querySelector(".gs-window")).backgroundColor); return [...${SECTION}.querySelectorAll("h3, p, bdi")].filter((e) => e.textContent && ((lum(getComputedStyle(e).color) + 0.05) / (back + 0.05) < 4.5 || getComputedStyle(e).opacity < 1 || parseFloat(getComputedStyle(e).fontSize) < 12)).map((e) => e.textContent) })()`);
  ok(!faint?.length, `${on}updates: every word can be read`, faint);
  await t.shot(`updates-settings${screen ? "-" + screen.width : ""}`);
  // By the keyboard: the space bar on the box of an app.
  await t.js(`${ROW("Files")}.querySelector("input").focus()`);
  await space(t);
  ok(await t.until(`${ROWOF("Files")} === "true|false|You left it out of the updates."`, 3000), `${on}updates: a box ticked by the keyboard says whose choice it is`, await t.js(ROWOF("Files")));
  ok(await t.until(`${PROFILE}.then((d) => d.skip.join() === "demo2" && d.size === "l" && !d.order && !d.join && !d.names)`, 3000), `${on}updates: it is kept in the profile as "skip", the rest stays, and the usual layout is not written down`, await t.js(PROFILE));
  ok(await t.js(`${ROW("Files")}.contains(document.activeElement)`), `${on}updates: the focus stays on the box`);
  if (!screen) {
    // The night has read it, and it is switched back on: until the next night the figures still say that it is left out.
    const read = { ...tidy, at: ago(-60), skipped: [...tidy.skipped, "demo2"], reasons: { ...tidy.reasons, demo2: SKIPPED.demo4 } };
    await t.reload();
    await t.until(DRAWN);
    await twist(t, { ...read, at: ago(60) });
    await t.until(`GS.tidy?.skipped.includes("demo2")`, 6000);
    await openUpdates(t);
    ok((await t.js(ROWOF("Files"))) === "true|false|You left it out of the updates.", "updates: after a reload it is still your choice", await t.js(ROWOF("Files")));
    await t.js(`${ROW("Files")}.querySelector("input").click()`);
    ok(await t.until(`${ROWOF("Files")} === "false|false|Your choice counts from the next night on."`, 3000), "updates: taken back, it counts from the next night", await t.js(ROWOF("Files")));
    await t.until(`${PROFILE}.then((d) => !d.skip.length)`, 3000);
    await openUpdates(t);
    ok((await t.js(ROWOF("Files"))) === "false|false|Your choice counts from the next night on.", "updates: and it is not called somebody else's when the window is opened again", await t.js(ROWOF("Files")));
    await twist(t, read);
    await t.until(`GS.tidy?.at === ${read.at}`, 6000);
    await openUpdates(t);
    ok((await t.js(ROWOF("Files"))) === "true|true|Another user left it out of the updates.", "updates: a night later it still is left out, so it is another user's choice", await t.js(ROWOF("Files")));
    // A choice that was not saved goes back, and it is said which one.
    await t.js(`window.plain = fetch; ${REFUSED("POST")}`);
    await t.js(`${ROW("Recipes")}.querySelector("input").click()`);
    ok(await t.until(`${WORDS} === "Not saved: updates of Recipes. Set it again." && ${ROWOF("Recipes")}.startsWith("false|false|")`, 5000), "updates: a choice that was not saved goes back, and it is said", [await t.js(WORDS), await t.js(ROWOF("Recipes"))]);
    await t.js(`window.fetch = plain`);
    for (const [what, change, words] of [
      ["the updates are off", { update: 0 }, /Updates are switched off: UPDATE=0 in \/etc\/tidyhome\/settings\.conf on the server\./],
      ["Tidy is off", { state: "off" }, /Tidy is switched off, so no app is updated\. To switch it on: sudo \/etc\/tidyhome\/tidyhome tidy on/],
    ]) {
      await twist(t, { ...tidy, ...change, skipped: [], reasons: undefined });
      await t.until(`GS.tidy?.skipped.length === 0`, 6000);
      await openUpdates(t);
      const said = await t.js(`${SECTION}?.innerText`);
      ok(words.test(said) && !(await t.js(`${SECTION}.querySelector("input")`)), `updates, ${what}: it is said, and there is nothing to tick`, said);
      await twist(t, tidy);
      await t.until(`GS.tidy?.skipped.length === 8`, 6000);
    }
    await twist(t, NIGHT);
    await t.until(`GS.tidy?.skipped.length === 0`, 6000);
    await openUpdates(t);
    ok(await t.js(`!${SECTION} && ![...document.querySelectorAll(".gs-window h3")].some((e) => /update/i.test(e.textContent))`), "an older night service: the settings are as they were");
    await t.js(`document.querySelector(".gs-window").close(), document.querySelector('[data-gs-tile="now"]').click()`);
    ok(await t.until(`/Looked at/.test(${PANEL}) && !/app update/i.test(${PANEL})`, 3000), "an older night service: a restart does not speak of app updates", await t.js(PANEL));
  }
  ok(!t.errors.length, `${on}updates: no errors of ours`, t.errors);
  t.close(), s.stop();
};
const ready = async (s, profile = { v: 1, told: true, toldUpdates: true }, screen) => {
  const t = await tab(s.url, { ...screen, init: TWIST });
  await t.until(DRAWN);
  await t.until(NOTED);
  await putProfile(t, profile);
  await t.js(`sessionStorage.clear()`);
  await t.reload();
  await t.until(DRAWN);
  return t;
};
// Several boxes in one go: on a slow computer an answer would come between two clicks.
const tick = (t, ...names) => t.js(names.map((x) => `${ROW(x)}.querySelector("input").click()`).join(";"));
// The same person with two windows open: neither writes down its own old list.
const windows = async () => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), a = await ready(s), b = await ready(s);
  const kept = (what, t = b) => t.until(`${PROFILE}.then((d) => ${what})`, 4000);
  await openUpdates(a), await openUpdates(b);
  await tick(a, "Photos");
  await kept(`d.skip?.join() === "demo3"`);
  await tick(b, "Music");
  ok(await kept(`d.skip.slice().sort().join() === "demo3,demo5"`), "two windows, two ticks: both are kept", await b.js(PROFILE));
  ok(await b.until(`${ROWOF("Photos")} === "true|false|You left it out of the updates."`, 3000), "the second window shows the tick of the first after its own", await b.js(ROWOF("Photos")));
  await tick(b, "Photos");
  await kept(`d.skip.join() === "demo5" && d.unskipped.demo3 > 0`);
  await tick(a, "Notes");
  ok(await kept(`d.skip.slice().sort().join() === "demo5,demo8" && d.unskipped.demo3 > 0`), "what one window took off the list, the other does not put back, and since when stays", await b.js(PROFILE));
  ok(await a.until(`${ROWOF("Photos")}.startsWith("false|false|") && ${ROWOF("Music")}.startsWith("true|false|")`, 3000), "the first window shows both choices of the second", await a.js(`${SECTION}.innerText`));
  await tick(a, "Music"), await tick(a, "Notes"), await tick(a, "Git");
  ok(await kept(`d.skip.join() === "demo12" && Object.keys(d.unskipped).sort().join() === "demo3,demo5,demo8"`), "three clicks in a row: all of them count", await b.js(PROFILE));
  ok(!a.errors.length && !b.errors.length, "two windows: no errors of ours", [...a.errors, ...b.errors]);
  a.close(), b.close(), s.stop();
};
// Two windows save at the same moment: both have read the profile before either writes, and the one that writes last knows nothing of the other.
// ZimaOS keeps what it was sent last, whole. "late": the answer to the first comes only after the second has written; "refused": the second is.
const HOLD = `(() => { const ask = fetch; window.held = 0; window.posts = 0; window.fetch = async (u, o) => { if (!/tidyhome$/.test(u) || o?.method !== "POST") return ask(u, o); posts++; if (posts > 1) return ask(u, o); held = 1; await new Promise((r) => (window.go = r)); if (window.refuse) return new Response("{}", { status: 500 }); const r = await ask(u, o); await new Promise((f) => setTimeout(f, window.slow || 0)); return r; }; })()`;
// The second look comes when the case says so, not two seconds later: else a slow computer would be late for it, or a fast one early. The clock
// of the page stands still, so that no tick grows too old meanwhile. HELD goes into the page before the first click, LOOK lets the look run.
const HELD = `(() => { const go = setTimeout, now = Date.now(); window.setTimeout = (f, ms, ...x) => (ms === 2000 ? ((window.look = f), 0) : go(f, ms, ...x)); Date.now = () => now; })()`;
const LOOK = `(() => { const f = window.look, ask = fetch; window.look = null; window.flying = window.landed = 0; window.fetch = async (...x) => { if (!/tidyhome$/.test(x[0])) return ask(...x); flying++; try { return await ask(...x); } finally { flying--; landed++; } }; f?.(); return !!f; })()`;
const looks = async (t, what) => (ok((await t.until("window.look", 6000)) && (await t.js(LOOK)), `${what}: the second look comes`), await atRest(t, what));
// It is over when all it asked was answered and nothing more is asked: a slow computer may take longer than any fixed time.
const atRest = async (t, what) => {
  for (let was = -1, now = 0; was !== now; now = await t.js("landed")) {
    was = now;
    ok(await t.until("landed && !flying", 10000), `${what}: the second look is answered`);
    await wait(400);
  }
};
const atOnce = async (how) => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), a = await ready(s), b = await ready(s), what = `two windows at the same moment${how ? `, ${how}` : ""}`;
  const kept = (is) => b.until(`${PROFILE}.then((d) => (d.skip || []).slice().sort().join() === "${is}")`, 8000);
  await openUpdates(a), await openUpdates(b);
  for (const t of [a, b]) await t.js(HELD), await t.js(HOLD);
  await a.js(`window.slow = ${how === "late" ? 1000 : 0}`), await b.js(`window.refuse = ${how === "refused"}`);
  await Promise.all([tick(a, "Photos"), tick(b, "Music")]);
  ok((await a.until("held")) && (await b.until("held")), `${what}: both have read, none has written`);
  await a.js("go()"), await kept("demo3");
  await b.js("go()");
  for (const t of [a, b]) await t.until(`!/Saving/.test(${STATUS})`);
  await looks(a, what);
  if (how !== "refused") await looks(b, what);
  ok(await kept(how === "refused" ? "demo3" : "demo3,demo5"), `${what}: no tick is lost`, await b.js(PROFILE));
  ok((await a.js("posts")) <= 2 && (await b.js("posts")) === 1, `${what}: it is put right once`, [await a.js("posts"), await b.js("posts")]);
  await says(b, what, how === "refused" ? "" : SAVED, how === "refused" ? "Not saved: updates of Music. Set it again." : "");
  ok(!a.errors.length && !b.errors.length, `${what}: no errors of ours`, [...a.errors, ...b.errors]);
  a.close(), b.close(), s.stop();
};
// The second look is for that moment only. "asleep": the page stood still right after the tick, as on a locked phone, and the look comes late;
// "set back": the clock was. "login": somebody else has signed in meanwhile. In all of them the profile stays as it was written last.
// The tick is one that the look would lay again: "do not update".
const LATER = (ms) => `(() => { const now = Date.now() + ${ms}; Date.now = () => now; })()`;
const notNow = async (how) => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), first = { v: 1, told: true, toldUpdates: true }, a = await ready(s, first), b = await ready(s, first);
  const skips = () => b.js(`${PROFILE}.then((d) => (d.skip || []).join())`), what = `a second look that is not wanted, ${how}`;
  await openUpdates(a);
  await a.js(HELD);
  await tick(a, "Photos");
  ok((await a.until(`${STATUS} === "${SAVED}"`, 6000)) && (await skips()) === "demo3", `${what}: the first choice is saved`, await a.js(STATUS));
  await putProfile(b, first);
  await a.js({ asleep: LATER(6000), "set back": LATER(-1000), login: `localStorage.setItem("access_token", localStorage.getItem("access_token") + " ")` }[how]);
  await looks(a, what);
  ok((await skips()) === "", `${what}: the later choice stays`, await skips());
  ok(!a.errors.length, `${what}: no errors of ours`, a.errors);
  a.close(), b.close(), s.stop();
};
// What another window has chosen since then stays, whether it ticked or emptied the box; what was only written over comes back.
const leftAlone = async () => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), first = { v: 1, told: true, toldUpdates: true, skip: ["demo3"], unskipped: { demo5: 1000, demo12: 1000 } }, a = await ready(s, first), b = await ready(s, first);
  const skips = () => a.js(`${PROFILE}.then((d) => (d.skip || []).slice().sort().join())`), is = (x) => a.until(`${PROFILE}.then((d) => (d.skip || []).slice().sort().join() === "${x}")`, 6000);
  const again = async () => (await a.reload(), await a.until(DRAWN), await openUpdates(a), await a.js(HELD)), what = (x) => `a later choice, ${x}`;
  await openUpdates(a), await openUpdates(b);
  await a.js(HELD), await b.js(HELD);
  await tick(a, "Photos");
  ok(await is(""), what("the first window has taken the app off"), await skips());
  // Its box still shows the tick, so it takes two clicks.
  await tick(b, "Photos", "Photos");
  ok(await is("demo3"), what("the second window has put it back"), await skips());
  await looks(a, what("put back"));
  ok((await skips()) === "demo3", what("put back: the second look leaves it"), await skips());
  // The other way round: this window ticks, the other one empties the box. Once without a note of an earlier time, once with one.
  for (const [name, id] of [["Notes", "demo8"], ["Music", "demo5"]]) {
    await tick(a, name);
    ok(await is(`demo3,${id}`), what(`${name} is ticked`), await skips());
    // Its box does not show the tick yet.
    await tick(b, name, name);
    ok(await is("demo3") && (await a.js(`${PROFILE}.then((d) => d.unskipped.${id} > 1000)`)), what(`${name} is taken off by the other window, and when`), await a.js(PROFILE));
    await looks(a, what(`${name} taken off`));
    ok((await skips()) === "demo3", what(`${name} taken off: the second look does not put it back`), await skips());
  }
  b.close();
  // Several at once, and another window wipes out all of it: only "do not update" comes back.
  await putProfile(a, first), await again();
  await tick(a, "Photos", "Music", "Notes");
  ok(await is("demo5,demo8"), "several choices at once are saved", await skips());
  await a.until(`!/Saving/.test(${STATUS})`);
  await putProfile(a, first);
  await looks(a, "wiped out");
  ok(await is("demo3,demo5,demo8"), "wiped out: every \"do not update\" comes back, and no app is taken off the list", await skips());
  ok(await a.js(`${PROFILE}.then((d) => Object.keys(d.unskipped).join() === "demo12")`), "what came back is not noted as taken off any more", await a.js(PROFILE));
  // "Update it" is lost the same way. It is not laid again, and then the box must not say that it was.
  await putProfile(a, first), await again();
  await tick(a, "Photos");
  ok((await is("")) && (await a.js(ROWOF("Photos"))).startsWith("false|"), "one app taken off is saved", await skips());
  await putProfile(a, first);
  await looks(a, "taken off, and wiped out");
  ok((await skips()) === "demo3" && (await a.until(`${ROWOF("Photos")}.startsWith("true|")`, 3000)), "taken off, and wiped out: the box shows what the profile holds", await a.js(ROWOF("Photos")));
  await putProfile(a, { ...first, skip: ["demo3", "demo5", "demo8"] });
  // On and off again in one window: the earlier of the two is not laid again, not even if the answer to the later one was lost.
  for (const turns of [[1, 1], [1, -1]]) {
    await again(), await a.js(TURNS);
    await answered(a, `ticked and emptied, ${turns}`, turns, () => tick(a, "Git", "Git"));
    await looks(a, `ticked and emptied, ${turns}`);
    ok((await skips()) === "demo3,demo5,demo8", `ticked and emptied in one window, ${turns}: it stays empty`, await skips());
  }
  ok(!a.errors.length && !b.errors.length, "a later choice: no errors of ours", [...a.errors, ...b.errors]);
  a.close(), s.stop();
};
// A window that has had no new figures for a while empties a box. The other one saw a later moment before it ticked that box, and still must not put the tick back.
const oldFigures = async () => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), a = await ready(s), b = await ready(s), what = "a later choice of a window with old figures";
  const is = (x) => a.until(`${PROFILE}.then((d) => (d.skip || []).join() === "${x}")`, 6000), noted = () => a.js(`${PROFILE}.then((d) => d.unskipped?.demo8 || 0)`);
  await openUpdates(a), await openUpdates(b);
  await b.js(`window.twist = (d) => { window.then ??= d.t; d.t = then; }`);
  ok(await b.until("window.then", 6000), `${what}: they stay as they are`);
  await wait(3000);
  await a.js(HELD);
  await tick(a, "Notes", "Notes");
  await a.until(`!/Saving/.test(${STATUS})`);
  const before = await noted();
  ok(before > (await b.js("then / 1e6")), `${what}: the first window has taken the app off after that`, before);
  await tick(a, "Notes");
  ok(await is("demo8"), `${what}: and ticks it`);
  await wait(1500);
  // Its box does not show the tick yet.
  await tick(b, "Notes", "Notes");
  ok((await is("")) && (await noted()) > before, `${what}: it is dated after all that`, [before, await noted()]);
  await looks(a, what);
  ok(await a.js(`${PROFILE}.then((d) => !(d.skip || []).length)`), `${what}: the second look leaves it`, await a.js(PROFILE));
  ok(!a.errors.length && !b.errors.length, `${what}: no errors of ours`, [...a.errors, ...b.errors]);
  a.close(), b.close(), s.stop();
};
// The settings are open while the server tells something new of an app.
const newsOfAnApp = async () => {
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING, skipped: ["demo3"], reasons: { demo3: "UPDATE_SKIP in the settings leaves it out" } } }) }), t = await ready(s);
  await t.js(`(() => { const ask = fetch; window.fetch = async (u, o) => { const r = await ask(u, o); if (!window.free || !/tidyhome-now$/.test(u)) return r; const d = await r.json(); Object.assign(d.data.tidy, { skipped: free, reasons: Object.fromEntries(free.map((x) => [x, "UPDATE_SKIP in the settings leaves it out"])) }); return new Response(JSON.stringify(d)); }; })()`);
  await openUpdates(t);
  ok((await t.js(ROWOF("Photos"))).startsWith("true|true|UPDATE_SKIP"), "left out by the settings on the server: the box is shut", await t.js(ROWOF("Photos")));
  await t.js(`window.free = [], ${ROW("Music")}.querySelector("input").focus()`);
  ok(await t.until(`${ROWOF("Photos")} === "false|false|"`, 6000), "the server leaves it out no more: the open window shows it", await t.js(ROWOF("Photos")));
  ok(await t.js(`${ROW("Music")}.contains(document.activeElement)`), "and the focus stays on the box");
  await t.js(`window.free = ["demo5"]`);
  ok(await t.until(`${ROWOF("Music")}.startsWith("true|true|UPDATE_SKIP")`, 6000), "the box under the focus is shut", await t.js(ROWOF("Music")));
  await wait(300);
  ok(await t.js(`document.activeElement === ${ROW("Music")}`), "the focus goes to its row, not to the top of the page", await t.js(`document.activeElement.outerHTML.slice(0, 200)`));
  ok(!t.errors.length, "news of an app: no errors of ours", t.errors);
  t.close(), s.stop();
};
// The server refuses some of the changes: they go back and are named until they are set again, and nothing is sent later.
const SAVED = "Saved for every device", MINE = "true|false|You left it out of the updates.";
// The boxes of a section by their words; the sizes, too.
const BOX = (section, name) => `[...[...document.querySelectorAll(".gs-window section")].find((e) => e.querySelector("h3").textContent === ${JSON.stringify(section)}).querySelectorAll("label")].find((e) => e.textContent.trim() === ${JSON.stringify(name)}).querySelector("input")`;
const click = (t, section, name) => t.js(`${BOX(section, name)}.click()`);
// The answers in turn: 1 lets a change through, 0 refuses it, 401 says that the sign-in ran out, -1 saves it and loses the answer, 503 refuses the next reading, too. A little late, so that the next click comes before.
const TURNS = `(() => { const ask = fetch; window.turns = []; window.posts = 0; window.fetch = async (u, o) => { if (!/tidyhome$/.test(u)) return ask(u, o); if (o?.method !== "POST") { const deaf = window.deaf; window.deaf = false; return deaf ? new Response("{}", { status: 503 }) : ask(u, o); } window.posts++; const go = turns.shift(); await new Promise((r) => setTimeout(r, 300)); window.deaf = go === 503; if (go < 0) { await ask(u, o); throw new TypeError("the answer was lost"); } return go === 0 || go > 1 ? new Response("{}", { status: go || 500 }) : ask(u, o); }; })()`;
// A browser tells of a closed dialog with its next picture: on a busy computer late, behind another tab only when it is looked at again.
const LATE = (ms) => `addEventListener("close", (e) => { if (!e.isTrusted) return; e.stopImmediatePropagation(); setTimeout(() => e.target.dispatchEvent(new Event("close")), ${ms}); }, true)`;
const answered = async (t, what, turns, ...clicks) => {
  const before = await t.js(`window.turns = [${turns}], posts`);
  for (const x of clicks) await x();
  ok(await t.until(`posts === ${before + turns.length} && !/Saving/.test(${STATUS})`, 6000), `${what}: an answer comes`, await t.js(STATUS));
  await wait(700);
  ok((await t.js(`posts`)) === before + turns.length, `${what}: nothing is sent again by itself`, await t.js(`posts`));
};
const says = async (t, what, saved, words) => {
  const said = await t.js(STATUS);
  ok(said === (saved || "") + (words || ""), `${what}: the window says "${saved || ""}" and "${words || ""}"`, said);
  ok((await t.js(WORDS)) === (words || null), `${what}: what was not saved is marked`, await t.js(WORDS));
};
const unsaved = async () => {
  const start = async (skip) => {
    const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), t = await ready(s, { v: 1, told: true, toldUpdates: true, ...(skip && { skip }) });
    await t.js(TURNS);
    await openUpdates(t);
    return [t, (turns, ...names) => answered(t, `unsaved, ${turns}, ${names}`, turns, () => tick(t, ...names)), () => { ok(!t.errors.length, "unsaved: no errors of ours", t.errors); t.close(), s.stop(); }];
  };
  const look = async (t, what, skip, saved, words, rows) => {
    const p = await t.js(PROFILE), seen = [];
    for (const x of Object.keys(rows)) seen.push(await t.js(ROWOF(x)));
    ok((p.skip || []).slice().sort().join() === skip, `${what}: the profile holds "${skip}"`, p);
    await says(t, what, saved, words);
    ok(seen.join() === Object.values(rows).join(), `${what}: the boxes tell the truth`, seen);
    return p;
  };
  const FREE = "false|false|";
  await Promise.all([
    (async () => {
      const [t, go, end] = await start();
      await go([0, 1], "Photos", "Music");
      await look(t, "only the first refused", "demo5", SAVED, "Not saved: updates of Photos. Set it again.", { Photos: FREE, Music: MINE });
      end();
    })(),
    (async () => {
      const [t, go, end] = await start();
      await t.js(`${ROW("Music")}.querySelector("input").focus()`);
      await go([1, 0], "Photos", "Music");
      await look(t, "only the second refused", "demo3", "", "Not saved: updates of Music. Set it again.", { Photos: MINE, Music: FREE });
      ok(await t.js(`${ROW("Music")}.contains(document.activeElement)`), "only the second refused: the focus stays on the box");
      end();
    })(),
    (async () => {
      const [t, go, end] = await start();
      await go([0, 0], "Photos", "Music");
      await look(t, "both refused", "", "", "Not saved: updates of Photos, updates of Music. Set them again.", { Photos: FREE, Music: FREE });
      await go([1], "Notes");
      await look(t, "both refused, then a third choice", "demo8", SAVED, "Not saved: updates of Photos, updates of Music. Set them again.", { Photos: FREE, Music: FREE, Notes: MINE });
      await t.shot("updates-unsaved");
      await go([1], "Photos");
      await look(t, "both refused, then one of them again", "demo3,demo8", SAVED, "Not saved: updates of Music. Set it again.", { Photos: MINE, Music: FREE, Notes: MINE });
      await openUpdates(t);
      await look(t, "both refused, the window opened again", "demo3,demo8", "", "", { Photos: MINE, Music: FREE, Notes: MINE });
      end();
    })(),
    (async () => {
      const [t, go, end] = await start();
      await go([0, 1], "Photos", "Photos");
      ok((await t.js(PROFILE)).skip.length === 0 && (await t.js(ROWOF("Photos"))).startsWith(FREE), "ticked and refused, then emptied: it is not left out", await t.js(PROFILE));
      await says(t, "ticked and refused, then emptied", SAVED);
      await go([1, 0], "Photos", "Photos");
      await look(t, "ticked, then emptied and refused", "demo3", "", "Not saved: updates of Photos. Set it again.", { Photos: MINE });
      await go([1], "Music");
      await look(t, "an emptied box that was refused does not go out later", "demo3,demo5", SAVED, "Not saved: updates of Photos. Set it again.", { Photos: MINE, Music: MINE });
      end();
    })(),
    ...[0, 900].map(async (ms) => {
      const [t, , end] = await start(), late = ms ? ", told of the closing late" : "", shut = `refused while the window was shut${late}`, out = `the sign-in ran out${late}`;
      if (ms) await t.js(LATE(ms));
      await t.js(`window.turns = [0], ${ROW("Photos")}.querySelector("input").click(), document.querySelector(".gs-window").close()`);
      await openUpdates(t);
      await look(t, shut, "", "", "Not saved: updates of Photos. Set it again.", { Photos: FREE });
      await answered(t, out, [401], () => tick(t, "Music"));
      await look(t, out, "", "", "Not saved: updates of Photos, updates of Music. Your sign-in ran out. Close this window, and the page signs in again.", { Photos: FREE, Music: FREE });
      await openUpdates(t);
      await says(t, `${out}, seen and closed`, "", "");
      end();
    }),
    (async () => {
      const [t, go, end] = await start(["demo3"]);
      await go([0, 1], "Photos", "Photos");
      const p = await look(t, "emptied and refused, then ticked", "demo3", SAVED, "", { Photos: MINE });
      ok(!p.unskipped?.demo3, "emptied and refused, then ticked: it is not noted as taken off", p);
      end();
    })(),
    (async () => {
      const [t, go, end] = await start(), all = [["App names", "Show names under the icons"], ["Tile size", "Large"], ["Widgets", "CPU"], ["Apps on the screen", "Movies"]];
      const shown = () => t.js(`[${all.map((x) => BOX(...x)).join()}].map((e) => e.checked).join()`), before = await shown();
      await answered(t, "every kind of setting refused", [0, 0, 0, 0], ...all.map((x) => () => click(t, ...x)));
      ok((await shown()) === before, "every kind of setting refused: all of them go back", [before, await shown()]);
      await says(t, "every kind of setting refused", "", "Not saved: App names, Tile size, CPU, Movies. Set them again.");
      await go([1], "Photos");
      const p = await t.js(PROFILE);
      ok(p.names !== false && p.size !== "l" && !p.off?.length && !p.hide?.length && p.skip.join() === "demo3", "every kind of setting refused: none goes out with the tick", p);
      end();
    })(),
    (async () => {
      const [t, go, end] = await start();
      await answered(t, "an app hidden and its tick, both refused", [0, 0], () => click(t, "Apps on the screen", "Photos"), () => tick(t, "Photos"));
      await says(t, "an app hidden and its tick, both refused", "", "Not saved: Photos, updates of Photos. Set them again.");
      await go([1], "Photos");
      await says(t, "an app hidden and its tick, the tick again", SAVED, "Not saved: Photos. Set it again.");
      end();
    })(),
    (async () => {
      const [t, go, end] = await start(["demo5"]);
      await go([-1], "Photos");
      await look(t, "ticked, and the answer was lost", "demo3,demo5", SAVED, "", { Photos: MINE, Music: MINE });
      await go([-1], "Music");
      await look(t, "emptied, and the answer was lost", "demo3", SAVED, "", { Photos: MINE, Music: FREE });
      await answered(t, "a size, and the answer was lost", [-1], () => click(t, "Tile size", "Large"));
      ok((await t.js(PROFILE)).size === "l" && (await t.js(`${BOX("Tile size", "Large")}.checked`)), "a size, and the answer was lost: it is there, and it shows", await t.js(PROFILE));
      await says(t, "a size, and the answer was lost", SAVED);
      end();
    })(),
    (async () => {
      const [t, , end] = await start(), at = `[document.activeElement.type, document.activeElement.textContent].join("|")`;
      await t.js(`GS.save({ place: { lat: 1, lon: 2, name: "Somewhere" } })`);
      for (const go of [0, 1]) {
        await t.until(`[...document.querySelectorAll(".gs-window button")].some((b) => b.textContent === "No weather" && !b.hidden)`);
        await t.js(`[...document.querySelectorAll(".gs-window button")].find((b) => b.textContent === "No weather").focus()`);
        await answered(t, `No weather by the keyboard, ${go}`, [go], () => space(t));
        ok((await t.js(at)) === "search|", `No weather by the keyboard, ${go}: the focus goes to the city field`, await t.js(at));
      }
      ok(!(await t.js(PROFILE)).place, "No weather by the keyboard: it is saved", await t.js(PROFILE));
      end();
    })(),
  ]);
};
// Two windows, and the server refuses a change of the first: what the second has set since then stays.
const refusedInOne = async () => {
  const both = async (go) => {
    const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), a = await ready(s), b = await ready(s);
    for (const t of [a, b]) await t.js(TURNS), await openUpdates(t);
    await go(a, b);
    ok(!a.errors.length && !b.errors.length, "refused in one window: no errors of ours", [...a.errors, ...b.errors]);
    a.close(), b.close(), s.stop();
  };
  const HIDE = "Apps on the screen", ids = (all) => (all || []).map((x) => x.split("/").pop()).sort().join();
  await Promise.all([
    both(async (a, b) => {
      await answered(a, "a size refused", [0], () => click(a, "Tile size", "Small"));
      await answered(b, "a size in the other window", [1], () => click(b, "Tile size", "Large"));
      await answered(a, "a size refused, then a tick", [1], () => tick(a, "Music"));
      const p = await a.js(PROFILE);
      ok(p.size === "l" && p.skip.join() === "demo5", "a size refused: the later one of the other window stays", p);
      ok(await a.js(`${BOX("Tile size", "Large")}.checked`), "a size refused: the window shows the one of the other window");
      await says(a, "a size refused, then a tick", SAVED, "Not saved: Tile size. Set it again.");
      await answered(b, "the other window takes another size", [1], () => click(b, "Tile size", "Medium"));
      await answered(a, "a size refused again", [0], () => click(a, "Tile size", "Small"));
      ok(await a.js(`${BOX("Tile size", "Medium")}.checked`), "a size refused: it goes back to what the profile holds now, not to what this window knew");
    }),
    both(async (a, b) => {
      await answered(a, "an app hidden and refused", [0], () => click(a, HIDE, "Photos"));
      await answered(b, "an app hidden in the other window", [1], () => click(b, HIDE, "Movies"));
      await openUpdates(a);
      await answered(a, "an app hidden and refused, then the names", [1], () => click(a, "App names", "Show names under the icons"));
      const p = await a.js(PROFILE);
      ok(ids(p.hide) === "demo4" && p.names === false, "an app hidden and refused: the one that the other window hid stays hidden", p);
      await answered(b, "two windows hide: the second", [1], () => click(b, HIDE, "Notes"));
      await answered(a, "two windows hide: the first", [1], () => click(a, HIDE, "Photos"));
      ok(ids((await a.js(PROFILE)).hide) === "demo3,demo4,demo8", "two windows hide apps: all of them are hidden", await a.js(PROFILE));
      await answered(b, "two windows show again: the second", [1], () => click(b, HIDE, "Movies"));
      await answered(a, "two windows show again: the first", [1], () => click(a, HIDE, "Photos"));
      ok(ids((await a.js(PROFILE)).hide) === "demo8", "two windows show apps again: neither hides them once more", await a.js(PROFILE));
      await answered(b, "two windows take widgets off: the second", [1], () => click(b, "Widgets", "CPU"));
      await answered(a, "two windows take widgets off: the first", [1], () => click(a, "Widgets", "RAM"));
      ok(ids((await a.js(PROFILE)).off) === "cpu,ram", "two windows take widgets off: both are off", await a.js(PROFILE));
    }),
    both(async (a, b) => {
      await answered(a, "a tick refused", [0], () => tick(a, "Photos"));
      await answered(b, "a tick made and taken back in the other window", [1, 1], () => tick(b, "Photos"), () => tick(b, "Photos"));
      await answered(a, "a tick refused, then another", [1], () => tick(a, "Notes"));
      const p = await a.js(PROFILE);
      ok(p.skip.join() === "demo8" && p.unskipped.demo3 > 0, "a tick refused: the later choice of the other window stays", p);
    }),
  ]);
};
// "Reset layout" and its Undo beside a refusal: the person's own layout is never lost.
const reset = async () => {
  const own = { order: ["clock", "tidy", "net", "cpu", "ram"], join: ["net"], at: { cpu: 2 } };
  const start = async (go) => {
    const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...UPDATING } }) }), t = await ready(s, { v: 1, told: true, toldUpdates: true, ...own });
    await t.js(TURNS);
    await openUpdates(t);
    const mine = async () => { const p = await t.js(PROFILE); return p.order?.slice(0, 5).join() === own.order.join() && p.join?.join() === "net" && p.at?.cpu === 2; };
    await go(t, mine, (what, turns, ...names) => answered(t, what, turns, ...names.map((x) => () => press(t, x))), () => t.js(`[...document.querySelectorAll(".gs-status button")].map((e) => e.textContent).join()`));
    ok(!t.errors.length, "reset: no errors of ours", t.errors);
    t.close(), s.stop();
  };
  const DONE = "Layout is reset on every deviceUndo", NOT = "Not saved: Layout. Set it again.";
  await Promise.all([
    start(async (t, mine, go, buttons) => {
      await go("a reset refused", [0], "Reset layout");
      ok((await mine()) && (await t.js(`!GS.usual()`)) && !(await buttons()), "a reset refused: the own layout stays, and there is nothing to undo", await t.js(PROFILE));
      await says(t, "a reset refused", "", NOT);
      await go("a reset refused, then again", [1], "Reset layout");
      ok(!(await mine()) && (await t.js(`GS.usual()`)), "a reset refused, then again: the layout is reset", await t.js(PROFILE));
      await says(t, "a reset refused, then again", DONE);
      await go("its Undo", [1], "Undo");
      ok(await mine(), "a reset refused, then again: Undo gives the own layout back", await t.js(PROFILE));
      await says(t, "its Undo", SAVED);
    }),
    start(async (t, mine, go) => {
      await go("a reset refused before a tick", [0], "Reset layout");
      await answered(t, "a reset refused, then a tick", [1], () => tick(t, "Photos"));
      ok((await mine()) && (await t.js(PROFILE)).skip.join() === "demo3", "a reset refused, then a tick: the own layout stays", await t.js(PROFILE));
      await says(t, "a reset refused, then a tick", SAVED, NOT);
    }),
    start(async (t, mine, go, buttons) => {
      await go("a reset", [1], "Reset layout");
      await go("an Undo refused", [0], "Undo");
      ok(!(await mine()) && (await buttons()) === "Undo the reset", "an Undo refused: it is offered once more", await t.js(STATUS));
      await answered(t, "an Undo refused, then a tick", [1], () => tick(t, "Photos"));
      await says(t, "an Undo refused, then a tick: it is still offered", SAVED, `${NOT}Undo the reset`);
      await t.shot("undo-unsaved");
      await go("an Undo refused, then a reset refused", [503], "Reset layout");
      await says(t, "an Undo refused, then a reset refused: it is still offered", "", `${NOT}Undo the reset`);
      await go("an Undo refused, then again", [1], "Undo");
      ok(await mine(), "an Undo refused, then again: the own layout is back", await t.js(PROFILE));
      await says(t, "an Undo refused, then again", SAVED);
      await go("two resets in a row", [1, 1], "Reset layout", "Reset layout");
      await go("two resets in a row, the Undo", [1], "Undo");
      ok(await mine(), "two resets in a row: Undo gives the own layout back, not the usual one", await t.js(PROFILE));
      await go("two resets, the first refused", [0, 1], "Reset layout", "Reset layout");
      await says(t, "two resets, the first refused", DONE);
      await go("two resets, the first refused, the Undo", [1], "Undo");
      ok(await mine(), "two resets, the first refused: Undo gives the own layout back", await t.js(PROFILE));
    }),
    start(async (t, mine, go) => {
      await go("a reset before the keyboard", [1], "Reset layout");
      for (const turn of [0, 1]) {
        await t.js(`document.querySelector(".gs-status button").focus()`);
        await answered(t, `Undo by the keyboard, ${turn}`, [turn], () => enterTwice(t));
        ok(await t.js(`document.activeElement.matches(".gs-status")`), `Undo by the keyboard, ${turn}: the focus goes to the sentence, where a second Enter does nothing`, await t.js(`document.activeElement.outerHTML.slice(0, 80)`));
      }
      ok(await mine(), "Undo by the keyboard: the own layout is back", await t.js(PROFILE));
    }),
  ]);
};
// While a night is at work nobody can say whether it has read a choice; at its end "skipped" is true for the time "at".
const NEXT = "Your choice counts from the next night on.";
const atWork = async () => {
  const s = await server({}), t = await ready(s, { v: 1, told: true, toldUpdates: true, skip: ["demo3", "demo6"], unskipped: { demo12: 1000 } });
  const old = { ...NIGHT, ...UPDATING, skipped: ["demo3", "demo4", "demo12"], reasons: { demo3: SKIPPED.demo4, demo4: SKIPPED.demo4, demo12: SKIPPED.demo4 } };
  const show = async (tidy) => {
    await twist(t, tidy);
    await t.until(`JSON.stringify(GS.tidy) === ${JSON.stringify(JSON.stringify(tidy))}`, 6000);
    await openUpdates(t);
  };
  const row = async (name, want, what) => ok(await t.until(`${ROWOF(name)} === ${JSON.stringify(want)}`, 2000), what, await t.js(ROWOF(name)));
  for (const [what, change] of [["an app is being updated", { state: "busy", moving: "demo5" }], ["no app is being changed", { state: "busy", moving: null }], ["the night was cut off", { state: "unknown" }], ["it was cut off, and an app is down", { state: "down", down: ["demo13"], why: "The disk did not answer" }]]) {
    await show({ ...old, ...change, at: ago(1) });
    await row("Photos", "true|false|You left it out of the updates.", `${what}: a choice of old stays yours`);
    await row("Movies", "true|true|It was left out of the updates on the home screen.", `${what}: nobody is called another user`);
    await row("Git", "true|true|It was left out of the updates on the home screen.", `${what}: a box that was emptied long ago is no fresh choice`);
    await tick(t, "Music");
    await row("Music", `true|false|${NEXT}`, `${what}: a fresh tick counts from the next night`);
    await tick(t, "Photos");
    await row("Photos", `false|false|${NEXT}`, `${what}: a box emptied just now, too`);
    await tick(t, "Music");
    await row("Music", `false|false|${NEXT}`, `${what}: ticked and emptied again, the same`);
    await tick(t, "Photos");
    await t.until(`${PROFILE}.then((d) => d.skip.includes("demo3") && !d.skip.includes("demo5"))`, 3000);
  }
  await tick(t, "Photos");
  await t.until(`${PROFILE}.then((d) => !d.skip.includes("demo3"))`, 3000);
  await show({ ...old, at: ago(3600) });
  await row("Photos", `false|false|${NEXT}`, "the night ended before the choice: it counts from the next one");
  await row("Movies", "true|true|Another user left it out of the updates.", "the night has ended: another user is called so again");
  await show({ ...old, at: ago(-60), skipped: ["demo4"], reasons: { demo4: SKIPPED.demo4 } });
  await row("Photos", "false|false|", "the night ended after the choice and has read it: the app is updated");
  ok(!t.errors.length, "a night at work: no errors of ours", t.errors);
  t.close(), s.stop();
};
// No news of the night, a profile that does not load, and what a later version keeps in it.
const rare = async () => {
  const later = { v: 1, told: true, toldUpdates: true, later: { list: [1, "two"], on: false }, "": 0, huge: "x".repeat(30000) };
  const s = await server({}), t = await ready(s, later);
  await openUpdates(t);
  await t.js(`document.querySelector(".gs-window input[type=checkbox]").click()`);
  ok(await t.until(`${PROFILE}.then((d) => d.names === false && JSON.stringify(d.later) === ${JSON.stringify(JSON.stringify(later.later))} && !("huge" in d))`, 4000), "what a later version keeps in the profile stays as it is, up to a size", await t.js(`${PROFILE}.then((d) => JSON.stringify(d).slice(0, 600))`));
  await twist(t, { update: 1 });
  await t.until(`GS.tidy === null`, 6000);
  await openUpdates(t);
  ok(await t.js(`/What the last night did is not known/.test(${SECTION}?.innerText)`), "no news for two days: it is said", await t.js(`${SECTION}?.innerText`));
  await twist(t, null);
  await wait(2500);
  await openUpdates(t);
  ok(await t.js(`/What the last night did is not known/.test(${SECTION}?.innerText) && ${SECTION}.querySelectorAll("input:enabled").length === 12`), "no news of the night: it is said, and every app can be left out", await t.js(`${SECTION}?.innerText`));
  await t.js(`${SECTION} && ${ROW("Photos")}.querySelector("input").click()`);
  ok(await t.until(`${PROFILE}.then((d) => d.skip?.join() === "demo3")`, 3000), "no news of the night: a tick is kept", await t.js(PROFILE));
  await putProfile(t, { v: 1, told: true });
  await t.reload();
  await t.until(DRAWN);
  await twist(t, NEWS);
  await t.until(`/^Apps will update/.test(${WORD})`, 6000);
  await t.js(`window.plain = fetch; ${REFUSED("GET")}`);
  await wordButton(t, "Settings");
  ok(await t.until(`/did not load/.test(document.querySelector(".gs-window")?.innerText)`, 5000), "Settings, and the profile does not load: the window says so");
  await t.js(`document.querySelector(".gs-window").close()`);
  await t.reload();
  await t.until(DRAWN);
  await twist(t, NEWS);
  ok(await t.until(`/^Apps will update/.test(${WORD})`, 6000), "the apps were not shown, so the word is not read: it comes back", await t.js(WORD));
  ok(!t.errors.length, "rare cases: no errors of ours", t.errors);
  t.close(), s.stop();
};
// A long name and one that is written from the right, where names stand in a sentence.
const names = async (screen) => {
  const on = screen ? `${screen.width} pixels` : "a wide screen";
  const s = await server({}), t = await tab(s.url, { ...screen, init: TWIST });
  await t.until(DRAWN);
  await wordButton(t, "Got it");
  for (const [what, name] of [["long", LONG], ["from the right", RTL], ["with marks that turn the text", "\u202eevil\u2066 app"]]) {
    await t.js(`document.querySelector('[data-app-key$="v2app/demo3"] img').alt = ${JSON.stringify(name)}`);
    await twist(t, { ...NIGHT, ...UPDATING, state: "busy", moving: "demo3", down: ["demo3"], stale: ["demo5"], reasons: { demo5: "its registry was not reached" } });
    const plain = name.replace(/[\u202e\u2066]/g, "");
    const bare = (e) => `(${e}).replace(/[\u2066-\u2069]/g, "")`;
    ok(await t.until(`${bare(TILE("tidy"))}.includes(${JSON.stringify(plain.length > 16 ? plain.slice(0, 15).trim() + "… is down" : plain + " is down")})`, 6000), `${on}, a name ${what}: it stands on the widget, a long one cut`, await t.js(TILE("tidy")));
    const cut = await t.js(`[...document.querySelectorAll(".gs-alert, .gs-alert *")].filter((e) => e.scrollWidth > e.clientWidth + 1 && getComputedStyle(e).display !== "inline").map((e) => e.textContent)`);
    ok(!cut.length, `${on}, a name ${what}: the line of alarms says what is wrong, not only with whom`, cut);
    if (name === RTL) ok(await t.js(`/\\u2068[^\\u2069]+\\u2069 is down/.test(${TILE("tidy")}) && /\\u2068[^\\u2069]+\\u2069 is down/.test(${ALERTS})`), `${on}, a name ${what}: it is set apart from the words beside it`, await t.js(ALERTS));
    await t.js(`document.querySelector(".gs-word")?.remove()`);
    await t.shot(`updates-down-${what.split(" ").pop()}${screen ? "-" + screen.width : ""}`);
    await sound(t, `${on}, a name ${what}`);
    for (const id of ["tidy", "now"]) {
      await t.js(`document.querySelector('[data-gs-tile="${id}"]').click()`);
      ok(await t.until(`${bare(PANEL)}.includes(${JSON.stringify(plain)}) && !/[\u202a-\u202e]/.test(${PANEL})`, 3000), `${on}, a name ${what}: the panel ${id} has all of it`, await t.js(PANEL));
      const wider = await t.js(WIDER("dialog.gs-details[open]"));
      ok(!wider.length, `${on}, a name ${what}: the panel ${id} holds its words`, wider);
      await t.shot(`updates-panel-${id}-${what.split(" ").pop()}${screen ? "-" + screen.width : ""}`);
      await t.js(`document.querySelector("dialog.gs-details").close()`);
    }
  }
  ok(!t.errors.length, `${on}, names: no errors of ours`, t.errors);
  t.close(), s.stop();
};
// Whose choice it was stands only in these two sentences of the night service: the page looks for them.
const sentences = async () => {
  const night = fs.readFileSync("src/tidy", "utf8"), page = fs.readFileSync("src/home.js", "utf8");
  for (const x of [SKIPPED.demo4, SKIPPED.demo6]) ok(night.includes(`"${x}"`) && page.includes(`"${x}"`), `the night service and the page have the same words: ${x}`);
};
// What it does at night is told once: not after a reload, not on another device.
const EMPTY = `GS.known && GS.now.told && GS.usual() && GS.now.names && GS.now.size === "m" && !GS.now.hide.length && !GS.now.off.length && !GS.now.place`;
const word = async () => {
  const since = ago(2 * 86400);
  const s = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, since } }) }), t = await tab(s.url);
  await t.until(DRAWN);
  ok(await t.until(`!!document.querySelector(".gs-word")`, 5000), "the first word about the clean-up is there");
  const said = await t.js(WORD);
  ok(/night/.test(said) && said.includes(`before ${date(since + 30 * 86400)}`) && /sudo \/etc\/tidyhome\/tidyhome tidy off$/m.test(said) && !/\bupdate/i.test(said), "it tells what is done, from which day the network trash is, how to switch it off", said);
  const noted = await t.js(`${PROFILE}.then((d) => JSON.stringify(d))`);
  ok(noted === '{"v":1,"told":true}', "the profile knows that it was told, and nothing else is written", noted);
  await t.shot("tidy-word");
  const metrics = (on) => t.c(`Emulation.${on ? "set" : "clear"}DeviceMetricsOverride`, on ? { ...SMALL, deviceScaleFactor: SMALL.scale } : {});
  await metrics(true);
  await wait(500);
  const wider = await t.js(WIDER(".gs-word"));
  ok(!wider.length, "320 pixels: the first word holds its words", wider);
  await t.shot("tidy-word-320");
  await metrics(false);
  const other = await tab(s.url, PHONE);
  await other.until(DRAWN);
  await wait(2500);
  ok(await other.js(`!!${TIDY} && !document.querySelector(".gs-word")`), "another device: it is not told again");
  ok(await other.js(EMPTY), "another device: a profile that holds only that loads like an empty one", await other.js(`JSON.stringify(GS.now)`));
  other.close();
  await t.js(`document.querySelector(".gs-word button")?.click()`);
  ok(said && (await t.js(`!document.querySelector(".gs-word")`)), "Got it: the word goes");
  await t.reload();
  await t.until(DRAWN);
  await wait(2500);
  ok(await t.js(`!!${TIDY} && !document.querySelector(".gs-word")`), "after a reload: it is not told again");
  ok(await t.js(EMPTY), "after a reload: a profile that holds only that loads like an empty one", await t.js(`JSON.stringify(GS.now)`));
  await t.js(`${TIDY}?.click()`);
  ok(await t.until(`(${PANEL}).includes("before ${date(since + MONTH)}")`, 4000), "after a reload: the panel still tells the day", await t.js(PANEL));
  ok(!t.errors.length, "the first word: no errors of ours", t.errors);
  t.close(), s.stop();
  const later = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, since: ago(40 * 86400) } }) }), l = await tab(later.url);
  await l.until(`!!document.querySelector(".gs-word")`, 5000);
  const now = await l.js(WORD);
  ok(/From the network trash it takes what has lain there long enough, and empty folders\./.test(now), "after the first 30 days: it tells what goes from the network trash, the empty folders too", now);
  l.close(), later.stop();
  // The days are those of settings.conf; a service from before 1.3.2 does not tell them, that is the case above.
  for (const [what, tidy, told] of [
    ["90 days in the settings", { since, days: 90 }, `nothing goes before ${date(since + 90 * 86400)}, 90 days after installation.`],
    ["400 days in the settings", { since, days: 400 }, `nothing goes before ${dated(since + 400 * 86400)}, 400 days after installation.`],
    ["7 days in the settings", { since, days: 7 }, `nothing goes before ${date(since + MONTH)}, 30 days after installation.`],
    ["90 days, the day of the installation is not known", { since: 0, days: 90 }, "nothing goes in the first 90 days after installation."],
    ["the trash is left alone", { since, days: 0 }, "very large logs of apps. To switch it off"],
  ]) {
    const x = await server({ DEMO: JSON.stringify({ tidy: { ...NIGHT, ...tidy } }) }), y = await tab(x.url);
    await y.until(`!!document.querySelector(".gs-word")`, 5000);
    const text = await y.js(WORD);
    ok(text.includes(told) && /trash/.test(text) === (tidy.days !== 0), `the first word, ${what}`, text);
    y.close(), x.stop();
  }
};
// The first word stays until it is read: an outage and a page that loads itself again only put it off.
const SAID = `!!document.querySelector(".gs-word")`;
const unread = async (what, init = "") => {
  const s = await server({}), t = await tab(s.url, { init: `${TWIST}; ${init}` });
  let ahead = 0;
  // The server is away for longer than the 30 seconds that old figures are shown; the clock jumps, nobody waits.
  const outage = async (meanwhile = async () => {}) => {
    const cut = (offline) => t.c("Network.emulateNetworkConditions", { offline, latency: 0, downloadThroughput: -1, uploadThroughput: -1 });
    await cut(true);
    await t.js(`window.ahead = ${(ahead += 31000)}`);
    const gone = await t.until(NATIVE, 8000), over = await t.js(SAID);
    await meanwhile();
    await cut(false);
    return gone && !over && (await t.until(DRAWN, 8000));
  };
  // The service was started with another page: ours loads itself again, once for each.
  const renewed = async (page) => {
    ahead = 0;
    await t.js(`window.old = 1; window.twist = (d) => { d.page = "${page}" }`);
    return (await t.until("!window.old", 8000)) && t.until(DRAWN);
  };
  const silent = async () => (await wait(2500), t.js(`!!${TIDY} && !(${SAID})`));
  await t.c("Network.enable");
  await t.until(DRAWN);
  ok(await t.until(SAID, 5000), `${what}: the first word is there`);
  const said = await t.js(WORD);
  ok(await outage(), `${what}, an outage: the word is not left over ZimaOS's own page`);
  ok((await t.until(SAID, 5000)) && (await t.js(WORD)) === said, `${what}, an outage: the word is there again with the widgets`, await t.js(WORD));
  if (!init) {
    // The sign-in page and the other screens of ZimaOS have no home screen in them.
    await t.js(`window.home = document.querySelector(".min-h-100vh"); home.classList.remove("min-h-100vh")`);
    ok(await t.until(`!(${SAID})`, 5000), `${what}, another screen: the word is not over it`);
    await t.js(`home.classList.add("min-h-100vh")`);
    ok(await t.until(SAID, 5000), `${what}, the home screen again: so is the word`);
    for (const [name, tidy] of [["switched off", { ...NIGHT, state: "off" }], ["without news", null]]) {
      ok((await outage(() => twist(t, tidy))) && (await silent()), `${what}, an outage, then the clean-up is ${name}: the word stays away`, await t.js(WORD));
      await twist(t, NIGHT);
      ok(await t.until(SAID, 6000), `${what}, the clean-up works again: the word is there`);
      await twist(t, tidy);
      ok(await t.until(`!(${SAID})`, 6000), `${what}, the clean-up is ${name} under the word: it goes`);
      await twist(t, NIGHT);
      await t.until(SAID, 6000);
    }
    ok((await renewed("second")) && (await t.until(SAID, 5000)), `${what}, the page loaded itself again: the word is there`);
    await t.reload();
    ahead = 0;
    await t.until(DRAWN);
    ok(await t.until(SAID, 5000), `${what}, a reload by hand: the word is there`);
  }
  await t.js(`document.querySelector(".gs-word button")?.click()`);
  ok(await t.js(`!(${SAID})`), `${what}, Got it: the word goes`);
  ok((await outage()) && (await silent()), `${what}, Got it, then an outage: it stays away`);
  if (!init) {
    ok((await renewed("third")) && (await silent()), `${what}, Got it, then the page loaded itself again: it stays away`);
    await t.reload();
    await t.until(DRAWN);
    ok(await silent(), `${what}, Got it, then a reload by hand: it stays away`);
  }
  ok(!t.errors.length, `${what}: no errors of ours`, t.errors);
  t.close(), s.stop();
};
const mute = async ([what, tidy, init]) => {
  const s = await server({ DEMO: JSON.stringify(tidy === undefined ? {} : { tidy }) }), t = await tab(s.url, { init: `window.plain = fetch; ${init}` });
  await t.until(DRAWN);
  await wait(3000);
  ok(await t.js(`!!${TIDY} && !document.querySelector(".gs-word")`), `${what}: no first word`, await t.js(WORD));
  ok(await t.js(`${PROFILE.replace("fetch(", "plain(")}.then((d) => !d?.told)`), `${what}: and it is not noted as told`);
  t.close(), s.stop();
};
const REFUSED = (method) => `(() => { const ask = plain; window.fetch = (u, o) => (/custom\\/tidyhome$/.test(u) && (o?.method || "GET") === "${method}" ? Promise.resolve(new Response("{}", { status: 500 })) : ask(u, o)); })()`;
const MUTE = [
  ["the clean-up is off", { ...NIGHT, state: "off" }, ""],
  ["no news of the clean-up", null, ""],
  ["settings that did not load", undefined, REFUSED("GET")],
  ["settings that cannot be saved", undefined, REFUSED("POST")],
];
// An unread word waits for the settings: while they do not load, nobody knows if it was read on another device.
const unloaded = async () => {
  const what = "an unread word, the settings do not load";
  const s = await server({}), t = await tab(s.url, { init: `window.plain = fetch; if (sessionStorage.getItem("cut")) ${REFUSED("GET")}` });
  await t.until(DRAWN);
  ok(await t.until(SAID, 5000), `${what}: the word was there before`);
  await t.js(`sessionStorage.setItem("cut", "1")`);
  await t.reload();
  await t.until(DRAWN);
  await wait(2500);
  ok(await t.js(`!!${TIDY} && !GS.known && !(${SAID})`), `${what}: after a reload it is not shown`, await t.js(`[GS.known, ${WORD}]`));
  await t.js(`window.fetch = plain; GS.load().then(() => 1)`);
  ok(await t.until(SAID, 6000), `${what}, then they do: the word is there`);
  t.close(), s.stop();
};
// That a word was told could not be saved: it is tried again after five minutes, not every second, and not only when the page is loaded anew.
const keptLater = async () => {
  const s = await server({}), t = await tab(s.url, { init: `${TWIST}; window.plain = fetch; ${REFUSED("POST")}` }), what = "a word that could not be kept";
  await t.until(DRAWN);
  await wait(3000);
  ok(await t.js(`!!${TIDY} && !(${SAID})`), `${what}: it is not shown`);
  await t.js(`window.fetch = plain`);
  await wait(3000);
  ok(!(await t.js(SAID)), `${what}: nor a moment later`);
  await t.js(`window.ahead = 301000`);
  ok((await t.until(SAID, 8000)) && (await t.js(NOTED)), `${what}: after five minutes it is there, and kept`, await t.js(WORD));
  ok(!t.errors.length, `${what}: no errors of ours`, t.errors);
  t.close(), s.stop();
};
// A layout made before this widget was there: every widget stays where it was, the new one stands after them.
const settled = async (screen) => {
  const s = await server({}), t = await tab(s.url, { ...screen, init: `${TWIST}; window.twist = (d) => { delete d.tidy }` });
  const name = screen ? "phone, a saved layout" : "a saved layout";
  const places = `JSON.stringify([...document.querySelectorAll(".gs-box [data-gs-tile]")].filter((e) => e.dataset.gsTile !== "tidy").map((e) => { const r = e.getBoundingClientRect(); return [e.dataset.gsTile, Math.round(r.left), Math.round(r.top + scrollY)] }))`;
  await t.until(DRAWN);
  const saved = { v: 1, order: ["clock", "net", "cpu", "ram", "own", "disks", "ups", "backup", "now"], join: ["ram", "own", "backup"], off: ["ups"] };
  await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: ${JSON.stringify(JSON.stringify(saved))} }).then(() => 1)`);
  await t.reload();
  await t.until(DRAWN.replace("5", "4"));
  await wait(1500);
  const before = await t.js(places);
  await twist(t, NIGHT);
  ok(await t.until(`!!${TIDY}`, 6000), `${name}: the new widget is there`);
  await wait(500);
  ok((await t.js(places)) === before, `${name}: nobody's widget moved`, [before, await t.js(places)]);
  const last = `[...document.querySelectorAll(".gs-box [data-gs-tile]")].pop().dataset.gsTile`;
  ok((await t.js(last)) === "tidy", `${name}: the new one is the last`, await t.js(last));
  await t.until(`!!document.querySelector(".gs-word")`, 5000);
  const kept = await t.js(`${PROFILE}.then((d) => JSON.stringify(d))`);
  ok(kept === JSON.stringify({ ...saved, told: true }), `${name}: the profile keeps it as it was, and that the clean-up was told`, kept);
  await sound(t, name);
  t.close(), s.stop();
};
// The weather stands beside the date in every language ZimaOS writes it in: neither runs into the other.
// The weekday is whole or short, as the width of the letters on this computer allows.
// AIR: what the stations answer, as window.stations says; "asked" keeps who was asked.
const SKY = `const ask = fetch; window.asked = []; fetch = (u, o) => (String(u).includes("air-quality-api.open-meteo.com") ? (window.asked.push("model"), Promise.resolve(Response.json({ current: { us_aqi: 109 } }))) : String(u).includes("api.airvisual.com") ? (window.asked.push("stations"), Promise.resolve(Response.json(window.stations))) : String(u).includes("api.open-meteo.com") ? Promise.resolve(Response.json({ current: { temperature_2m: -10, weather_code: 3, is_day: 1 }, daily: { temperature_2m_min: [-12], temperature_2m_max: [-10] } })) : ask(u, o));`;
const PLACE = `fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, place: { lat: 41.3, lon: 69.2, name: "Tashkent" } }) }).then(() => 1)`;
async function sky(locale, short) {
  // ZimaOS's own page writes in the language of its settings, English here, whatever the browser speaks.
  if (www) short = /[A-Z][a-z]{2,}, [A-Z][a-z]{2} \d/;
  const s = await server({});
  const t = await tab(s.url, { locale, init: SKY });
  await t.until(DRAWN);
  ok(await t.until(NOTED), `${locale}: the page has written its own word first`);
  await t.js(PLACE);
  await t.reload();
  ok(await t.until(`document.querySelector(".gs-weather")?.children.length === 5`), `${locale}: the weather is there, with the city and its air`);
  await wait(200);
  const seen = await t.js(`(() => {
    const box = document.querySelector(".gs-weather"), clock = document.querySelector(".clock-state");
    const parts = [...box.children, ...[...clock.querySelectorAll("*")].filter((e) => !e.children.length && e.textContent.trim() && getComputedStyle(e).visibility !== "hidden" && e.getClientRects().length)].map((e) => { const r = document.createRange(); r.selectNodeContents(e); return { e, ...r.getBoundingClientRect().toJSON() }; });
    const over = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 1 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 4;
    const on = parts.flatMap((a, i) => parts.slice(i + 1).filter((b) => over(a, b)).map((b) => a.e.textContent + " / " + b.e.textContent));
    return { text: box.innerText, on, fits: box.scrollWidth <= box.clientWidth };
  })()`);
  ok(seen?.on.length === 0 && seen.fits && short.test(seen.text), `${locale}: the time, the date, the range of the day and the air do not touch`, seen);
  await t.shot(`sky-${locale}`);
  t.close(), s.stop();
}
// The air. Without a key nobody but the model is asked, and its figure is called that. With a key the stations speak, unless they are silent, late or refuse the key.
const AIRS = [
  ["no key", "", null, /^AQI 109 model$/, "model", ""],
  ["the stations answer", "a-key-of-a-test", { status: "success", data: { city: "Tashkent", current: { pollution: { ts: "NOW", aqius: 182 } } } }, /^AQI 182$/, "stations", "gs-warn"],
  ["the stations are silent for hours", "a-key-of-a-test", { status: "success", data: { city: "Tashkent", current: { pollution: { ts: "2026-01-01T00:00:00.000Z", aqius: 182 } } } }, /^AQI 109 model$/, "stations,model", ""],
  ["the stations give no number", "a-key-of-a-test", { status: "success", data: { city: "Tashkent", current: { pollution: { ts: "NOW" } } } }, /^AQI 109 model$/, "stations,model", ""],
  ["the key is refused", "a-key-of-a-test", { status: "fail", data: { message: "incorrect_api_key" } }, /^AQI 109 model$/, "stations,model", ""],
];
async function airs([what, key, stations, says, who, colour]) {
  const s = await server({});
  const t = await tab(s.url, { init: `${SKY} window.stations = JSON.parse(${JSON.stringify(JSON.stringify(stations))}.replace("NOW", new Date().toISOString()));` });
  await t.until(DRAWN);
  await t.until(NOTED);
  await t.js(PLACE.replace("v: 1,", `v: 1, air: "${key}",`));
  await t.reload();
  await t.until(`document.querySelector(".gs-air")`);
  const seen = await t.js(`[document.querySelector(".gs-air")?.textContent, window.asked.join(), document.querySelector(".gs-air")?.className]`);
  ok(says.test(seen[0]) && seen[1] === who && (colour ? seen[2].includes(colour) : seen[2] === "gs-air"), `the air, ${what}: its figure, who was asked, its colour`, seen);
  if (key) {
    await t.js(`document.querySelector(".gs-gear").click()`);
    await t.until(`document.querySelector(".gs-window .gs-about")`);
    const words = await t.js(`document.querySelector(".gs-window").innerText + [...document.querySelectorAll(".gs-window *")].flatMap((e) => [...e.attributes]).map((a) => a.value).join()`);
    ok(!words.includes(key), `the air, ${what}: the settings do not show the key`);
    ok(!(await t.js(`JSON.stringify(Object.entries(localStorage)).includes("${key}")`)), `the air, ${what}: the browser does not keep the key`);
    ok(/from the stations of IQAir/.test(words) === (who === "stations"), `the air, ${what}: the settings say where the figure comes from`, words.slice(0, 600));
    ok(/refused/.test(words) === (what === "the key is refused"), `the air, ${what}: the settings say whether it was refused`, words.slice(0, 600));
  } else {
    await t.js(`document.querySelector(".gs-gear").click()`);
    await t.until(`document.querySelector(".gs-window .gs-about")`);
    const looks = await t.js(`["City", "IQAir key"].map((x) => { const e = document.querySelector('.gs-window [aria-label="' + x + '"]'), c = getComputedStyle(e); return [c.backgroundColor, c.borderTopWidth, c.borderTopColor, c.borderRadius, c.padding, e.offsetHeight].join("|") })`);
    ok(looks?.[0] === looks?.[1], "the field for the key looks like the one for the city", looks);
  }
  t.close(), s.stop();
}
const GROUPS = {
  sky: () => [...AIRS.map(airs), sky("en-US", /[A-Z][a-z]{2,}, [A-Z][a-z]{2} \d/), sky("ru-RU", /\d [а-я]{3}/), sky("pt-BR", /\d/), sky("zh-CN", /月/)],
  page: () => [stranger(), longOpen(), twisted(), fallback()],
  screen: () => [desktop(), copies(), copying(), working(), phone(), lacking(), alarm(), alarmPhone(), small(), tiny(), unknown(), many(), both(), both(PHONE), stale(), narrow(), tabs(), ...TOLD.map(told)],
  restart: () => [verdicts()],
  nights: () => [nights(), nights(PHONE), nights(SMALL)],
  updates: () => [nights(null, UPDATES), nights(PHONE, UPDATES), nights(SMALL, UPDATES), names(), names(PHONE), names(SMALL), sentences()],
  choices: () => [choices(), choices(PHONE), choices(SMALL), windows(), atOnce(""), atOnce("late"), atOnce("refused"), notNow("asleep"), notNow("set back"), notNow("login"), leftAlone(), oldFigures(), newsOfAnApp(), unsaved(), refusedInOne(), reset(), atWork(), rare()],
  word: () => [word(), unread("unread"), unread("unread, no storage of the tab", `Object.defineProperty(window, "sessionStorage", { get() { throw new Error("refused"); } })`), unloaded(), keptLater(), ...MUTE.map(mute)],
  news: () => [news(), news(SMALL), unreadFirst(), upgraded(), upgraded(SMALL)],
  settled: () => [settled(), settled(PHONE)],
  widths: () => WIDTHS.map((x) => width(...x)),
};
const wrong = (only || []).filter((x) => !Object.hasOwn(GROUPS, x));
if (only && (!only.length || wrong.length)) ok(false, `no such group: ${wrong.join()}. There are: ${Object.keys(GROUPS).join()}`);
else await Promise.all((only || Object.keys(GROUPS)).flatMap((x) => GROUPS[x]()).map((p) => p.catch((e) => ok(false, "a check broke off", e.stack))));
browser.kill();
await wait(500);
fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
process.exit(bad);
