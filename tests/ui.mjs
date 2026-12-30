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
setTimeout(() => (console.log("FAIL  it hangs"), browser.kill(), process.exit(1)), 80000).unref();
const ok = (good, what, more = "") => (console.log(`${good ? "ok   " : "FAIL "} ${what}${good ? "" : ` ${JSON.stringify(more)}`}`), good || (bad = 1));

const servers = [];
process.on("exit", () => servers.forEach((p) => p.kill()));
async function server(env) {
  const p = spawn(process.execPath, ["demo/serve.mjs", ...(www ? [www] : [])], { env: { ...process.env, PORT: 0, ...env }, stdio: ["ignore", "pipe", "inherit"] });
  const url = String(await new Promise((r) => p.stdout.once("data", r))).trim();
  servers.push(p);
  return { url, stop: () => p.kill() };
}
const browser = spawn(chrome, ["--headless=new", "--disable-gpu", "--no-first-run", "--no-sandbox", "--disable-renderer-backgrounding", "--disable-background-timer-throttling", "--disable-backgrounding-occluded-windows", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const debug = await new Promise((r) => browser.stderr.on("data", (d) => /ws:\/\/127\.0\.0\.1:(\d+)/.test(d) && r(RegExp.$1)));

async function tab(url, { width = 1280, height = 720, scale = 1.5, mobile = false, init = "", locale = "" } = {}) {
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
  return { c, js, until, mouse, shot, errors, close };
}
const TILES = `[...document.querySelectorAll("[data-gs-tile]")].map(e=>e.dataset.gsTile).sort().join()`;
const DRAWN = `document.querySelectorAll("[data-gs-tile]").length>5`;
const centre = (s) => `(()=>{const r=document.querySelector('${s}').getBoundingClientRect();return [r.left+r.width/2,r.top+r.height/2]})()`;

// "Restart" and "Safe to unplug USB": what stands beside each, and why.
const ANSWERS = `[...document.querySelectorAll('[data-gs-tile="now"] .gs-answer')].map((e) => e.textContent).join()`;
const WHY = `[...document.querySelectorAll('[data-gs-tile="now"] .gs-line')].map((e) => [...e.children].map((c) => c.textContent).join(": ")).join("; ")`;

async function desktop() {
  const s = await server({});
  const t = await tab(s.url);
  ok(await t.until(DRAWN), "widgets are drawn");
  const tiles = await t.js(TILES);
  ok(/backup.*cpu.*disk.*net.*now.*raid.*ram.*sys.*ups.*usb/.test(tiles), "a widget for each figure", tiles);
  // The first answers have no "now" yet: a word of safety needs two looks.
  ok(await t.until(`${ANSWERS} === "Nothing in the way,Yes"`), "nothing in the way of a restart, safe to unplug", await t.js(ANSWERS));
  ok(await t.until(`/\\d:\\d\\d/.test(document.querySelector(".clock-state")?.textContent || document.body.textContent)`), "the clock is there");
  await wait(2500);
  await t.shot("after");
  ok(!(await t.js(`!!document.querySelector(".gs-alerts")`)), "nothing is wrong: no line above the grid", await t.js(ALERTS));
  const rings = await t.js(`[...new Set([...document.querySelectorAll("[data-gs-tile] circle")].map((c) => c.getAttribute("stroke")))].join()`);
  ok(rings === "#ffffff33,#ece7dd", "nothing is wrong: no ring has a colour, and 82 % with 700 GB free is not wrong", rings);
  ok(await t.js(`/Speed/.test(document.querySelector('[data-gs-tile="net"]').textContent) && getComputedStyle(document.querySelector(".gs-go"), "::after").opacity === "0"`), "at rest: the arrows wait for the pointer");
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
  const s = await server({ DEMO: JSON.stringify({ backup: { at: Math.floor(Date.now() / 1000) - 86000, hours: 36, pct: 64, stuck: null } }) });
  const t = await tab(s.url);
  ok(await t.until(`/64/.test(document.querySelector('[data-gs-tile="backup"] .gs-ring')?.textContent)`), "a backup under way: a ring with its progress");
  t.close(), s.stop();
}
async function working() {
  const t0 = Date.now() * 1000;
  const s = await server({ DEMO: JSON.stringify({ watching: 2, now: { at: t0 + 60e6, jobs: [{ k: "check", at: 0, pct: 43 }], macs: 0, ota: "idle", moving: 0, usb: "busy" } }) });
  const t = await tab(s.url);
  ok(await t.until(`${ANSWERS} === "Not now,No: in use"`), "a server at work: not now, and the disk is in use", await t.js(ANSWERS));
  const why = await t.js(WHY);
  ok(/RAID check: 43 %; Jellyfin: 2 watching/.test(why), "a server at work: what it does is the reason", why);
  ok(await t.js(`!document.querySelector('[data-gs-tile="now"] :is(.gs-warn, .gs-bad)')`), "ordinary work has no colour");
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
const RAID = { kind: "raid", name: "Family", used: 58, free: 3e12, silent: false, state: "ok", health: "ok", temp: 38 };
const VERDICTS = [
  ["a backup at 0 %", { backup: { at: ago(86000), hours: 36, pct: 0, stuck: null } }, "Not now", ["Backup: 0 %"]],
  ["a backup at 99 % that writes little", { backup: { at: ago(86000), hours: 36, pct: 99, stuck: null }, now: { moving: 0 } }, "Not now", ["Backup: 99 %"]],
  ["a backup that went silent", { backup: { at: ago(86000), hours: 36, pct: null, stuck: 64 } }, "Not checked", ["Backup: stuck at 64 %"]],
  ["no backup set up", { backup: null }, "Nothing in the way", []],
  ["a slow copy", { now: { moving: 1.2e6 } }, "Not now", ["Files moving: 1.2 MB/s"]],
  ["files moving", { now: { moving: 2e7 } }, "Not now", ["Files moving: 20.0 MB/s"]],
  ["on battery, and somebody watches", { ups: { status: "OB DISCHRG", charge: 80, load: 12, volt: 0, since: ago(720) }, watching: 1 }, "Not now", ["On battery: since", "Jellyfin: 1 watching"]],
  ["a rebuild, and no answer about the update", { now: { jobs: [{ k: "rebuild", at: 0, pct: 40 }], ota: "unknown" } }, "Not now", ["RAID rebuild: 40 %", "ZimaOS update: not checked"]],
  ["Samba cannot be asked", { now: { macs: null } }, "Not checked", ["Time Machine: not checked"]],
  ["an array cannot be asked", { now: { lost: true } }, "Not checked", ["RAID: not checked"]],
  ["an array without a disk", { disks: [{ ...RAID, state: "degraded" }] }, "Take care", ["Family: disk missing"]],
  ["a failing disk", { disks: [{ ...RAID, health: "failing" }] }, "Take care", ["Family: disk is failing"]],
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
  await t.until(`!!document.querySelector('[data-gs-tile="now"] .gs-next')`);
  const say = (await t.js(ANSWERS))?.split(",")[0];
  const rows = (await t.js(WHY)).split("; ");
  const green = await t.js(`!!document.querySelector('[data-gs-tile="now"] .gs-head .gs-ok')`);
  ok(say === word && green === (word === "Nothing in the way") && why.every((w, i) => rows[i]?.startsWith(w)), `restart, ${what}: ${word}`, [say, green, rows]);
  if (demo.backup?.stuck) ok(/Backup: stuck at 64 %/.test(await t.js(ALERTS)), "a stuck backup is told above the grid", await t.js(ALERTS));
  if (demo.backup === null) {
    await t.js(`document.querySelector('[data-gs-tile="now"]').click()`);
    ok(await t.until(`/no backup is set up[\\s\\S]*Other apps are not asked/.test(${PANEL})`, 2000), "the panel tells what was looked at and what was not", await t.js(PANEL));
  }
  t.close(), s.stop();
}
async function phone() {
  const s = await server({});
  const t = await tab(s.url, PHONE);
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
  const bare = { ups: null, backup: null, disks: [{ kind: "sys", name: "Built-in", used: 93, free: 2e9, silent: false, state: "", health: "failing", temp: 51 }] };
  const s = await server({ DEMO: JSON.stringify(bare) });
  const t = await tab(s.url);
  ok(await t.until(`document.querySelectorAll("[data-gs-tile]").length>4`), "a plain server: widgets are drawn");
  const tiles = await t.js(TILES);
  ok(!/ups|backup|raid|usb/.test(tiles), "a plain server: no widget without figures", tiles);
  await t.js(`document.querySelector(".gs-gear").click()`);
  await t.until(`!!document.querySelector(".gs-window .gs-about")`);
  ok(await t.js(`!/UPS|Backup/.test(document.querySelector(".gs-window").textContent)`), "a plain server: not offered in the settings");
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
  for (const e of document.querySelectorAll("[data-gs-mark] .desktop-card-surface")) look(e, getComputedStyle(e.closest("[data-gs-mark]"), "::after"), "the mark of an app");
  return least;
})()`;
const readable = async (t, name) => {
  const [least, text] = await t.js(CONTRAST);
  ok(least >= 4.5, `${name}: every word can be read on a white wallpaper`, [least, text]);
};
// Words that stick out of their tile, which cuts them off.
const CUT = `[...document.querySelectorAll("[data-gs-tile]")].flatMap((t) => {
  const r = t.getBoundingClientRect();
  return [...t.querySelectorAll("*")].filter((e) => !e.children.length && e.textContent.trim()).filter((e) => {
    const m = document.createRange(); m.selectNodeContents(e);
    const w = m.getBoundingClientRect(), c = getComputedStyle(e).textOverflow === "ellipsis";
    return w.bottom > r.bottom + 1 || w.top < r.top - 1 || (!c && (w.right > r.right + 1 || w.left < r.left - 1));
  }).map((e) => e.textContent);
}).join()`;
const whole = async (t, name) => ok((await t.js(CUT)) === "", `${name}: no word is cut off by its tile`, await t.js(CUT));
// The panel of a tile or an alarm: its words, a press on one of its buttons.
const PANEL = `document.querySelector("dialog.gs-details[open]")?.innerText || ""`;
const press = (t, text) => t.js(`(() => { const b = [...document.querySelectorAll("dialog[open] button, .gs-alert")].find((b) => b.textContent.startsWith("${text}")); b?.click(); return !!b })()`);
const key = async (t, name) => {
  for (const type of ["keyDown", "keyUp"]) await t.c("Input.dispatchKeyEvent", { type, key: name, code: name, windowsVirtualKeyCode: name === "Enter" ? 13 : 27, text: name === "Enter" && type === "keyDown" ? "\r" : undefined });
};
const PROFILE = `fetch("/v1/users/current/custom/tidyhome", { headers: { Authorization: localStorage.getItem("access_token") } }).then((r) => r.json()).then((d) => d.data)`;
// The smallest of our letters, in pixels.
const LEAST = `Math.min(...[...document.querySelectorAll(".gs-box *, .apps-panel-app-card-item span")].filter((e) => !e.matches(".gs-grip") && e.offsetWidth && [...e.childNodes].some((n) => n.nodeType === 3 && n.data.trim())).map((e) => parseFloat(getComputedStyle(e).fontSize)))`;
const ringOf = (id) => `document.querySelector('[data-gs-tile="${id}"] circle:last-of-type').getAttribute("stroke")`;
const ALERTS = `[...document.querySelectorAll(".gs-alert")].map((e) => e.textContent).join("; ")`;
const alarm = () =>
  set("alarm", async (t) => {
    const told = await t.js(ALERTS);
    ok(/^Built-in: almost full; Family: replace a disk; Backup: no fresh copy; \d more$/.test(told), "alarm: a line above the grid says what is wrong, the red first", told);
    const place = centre('[data-gs-tile="net"]');
    const [before, after] = [await t.js(place), await t.js(`document.querySelector(".gs-alerts").remove(), ${place}`)];
    ok(before?.join() === after?.join(), "alarm: that line does not move the grid", [before, after]);
    ok(await t.js(`${ringOf("raid")} === ${ringOf("sys")}`), "alarm: the ring of a failing disk is as red as that of a full one", await t.js(ringOf("raid")));
    ok(await t.js(`/Replace a disk/.test(document.querySelector('[data-gs-tile="raid"]').title) && /Disk missing/.test(document.querySelector('[data-gs-tile="raid"]').title)`), "alarm: every fault of a disk is told, not only the worst", await t.js(`document.querySelector('[data-gs-tile="raid"]').title`));
    const [answers, why] = [await t.js(ANSWERS), await t.js(WHY)];
    ok(answers === "Not now,Yes", "alarm: no restart while on battery", answers);
    ok(/^On battery: since .*; Family: disk is failing/.test(why), "alarm: and the reasons stand there, the weightiest first", why);
    await readable(t, "alarm");
    await whole(t, "alarm");
    await t.js(`document.querySelector('[data-gs-tile="raid"]').click()`);
    const said = await t.js(PANEL);
    ok(["Family", "Replace a disk\n", "Disk missing\n", "3.4 TB"].every((x, i, all) => said?.includes(x) && (!i || said.indexOf(x) > said.indexOf(all[i - 1]))), "alarm: a click tells every fault and what to do", said);
    ok(!/Replace it while/.test(said) && /Copy what you cannot lose now/.test(said), "alarm: with no spare copy the advice is to copy first, not to pull a disk out", said);
    await t.shot("panel");
    await t.js(`[...document.querySelectorAll("button")].find((b) => b.textContent === "Storage").addEventListener("click", () => (window.stored = true))`);
    await press(t, "Open storage");
    ok(await t.js(`window.stored === true && !document.querySelector("dialog")`), "alarm: and leads to ZimaOS's own storage");
    await t.c("Emulation.setEmulatedMedia", { features: [{ name: "forced-colors", value: "active" }] });
    ok(await t.js(`(() => { const d = getComputedStyle(document.querySelector("[data-gs-tile] .gs-dot")).backgroundColor, p = document.createElement("p"); p.style.background = "Canvas"; document.body.append(p); return d !== getComputedStyle(p).backgroundColor })()`), "alarm: the dots stay when the system forces its own colours");
    await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, off: ["backup", "disks"] }) }).then(() => 1)`);
    await t.c("Page.reload");
    await t.until(`document.querySelectorAll("[data-gs-tile]").length > 3 && ${ALERTS}`);
    ok(await t.js(`!document.querySelector('[data-gs-tile="backup"],[data-gs-tile="raid"]') && /Family.*Backup/.test(${ALERTS})`), "alarm: it is told for a widget taken off the screen too", await t.js(ALERTS));
    await press(t, "Backup");
    ok(await t.js(`/No fresh copy\\n.+/.test(${PANEL})`), "alarm: a click on it tells why", await t.js(PANEL));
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
      const [x, y] = await t.js(centre('[data-gs-tile="ups"]'));
      // Chrome makes no click of a touch in a tab that is not the front one, and here are many: so a press.
      await t.mouse("mousePressed", x, y);
      await t.mouse("mouseReleased", x, y);
      ok(await t.until(`/On battery[^\\n]*\\n.+[\\s\\S]*44 %/.test(${PANEL})`, 2000), "alarm on a phone: a press tells why", await t.js(PANEL));
      await t.shot("panel-phone");
      const first = `Object.values(document.querySelectorAll(".gs-pack")).sort((a, b) => a.style.order - b.style.order)[0].querySelector("[data-gs-tile]").dataset.gsTile`;
      for (const [way, place] of [["Move back", true], ["Move back", true], ["Move forward", false]]) {
        await press(t, way);
        await wait(400);
        ok(((await t.js(first)) === "ups") === place, `alarm on a phone: "${way}" is one place that can be seen, a clock that is not there does not count`, await t.js(first));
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
  await t.js(`fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, size: "s", at: { now: 2 } }) }).then(() => 1)`);
  await t.c("Page.reload");
  await t.until(`document.documentElement.dataset.gsSize === "s" && ${DRAWN}`);
  await wait(1000);
  ok((await t.js(LEAST)) >= 12, "small tiles: no letter is smaller than 12", await t.js(LEAST));
  await whole(t, "small tiles");
  ok(await t.js(`[...document.querySelectorAll(".gs-ring > .gs-dot")].every((d) => d.getBoundingClientRect().bottom <= d.closest(".gs-tile").querySelector(".gs-name").getBoundingClientRect().top + 1)`), "small tiles: the dot does not lie on the name");
  ok(await t.js(`!document.querySelector(".gs-fill") && +document.querySelector('[data-gs-tile="now"]').closest(".gs-pack").style.order > 2000`), "small tiles: a widget that you put among the apps stands there, and nothing is kept free");
  await t.shot("small");
  t.close(), s.stop();
};
const unknown = () =>
  set("unknown", async (t) => {
    const [answers, why] = [await t.js(ANSWERS), await t.js(WHY)];
    ok(answers === "Not checked,Not checked", "unknown: no go-ahead", answers);
    ok(/^RAID: not checked; .*and 3 more/.test(why), "unknown: the tile says that there is more", why);
    await below(t, "unknown");
    await readable(t, "unknown");
    await whole(t, "unknown");
    await t.js(`document.querySelector('[data-gs-tile="now"]').click()`);
    const said = await t.js(PANEL);
    ok(["RAID", "ZimaOS update", "Time Machine", "Jellyfin", "UPS"].every((x) => said?.includes(`${x}\nnot checked`)), "unknown: what could not be checked is named, all of it", said);
  });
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
      await t.c("Page.reload");
      await t.until(DRAWN);
      await wait(1500);
      ok(await t.js(`tops.size === 1`), "many disks: the apps do not jump when the figures come", await t.js(`[...tops]`));
    },
    { init: JUMPS },
  );
// The weather stands beside the date in every language ZimaOS writes it in: neither runs into the other.
// The weekday is whole or short, as the width of the letters on this computer allows.
const SKY = `const ask = fetch; fetch = (u, o) => (String(u).includes("api.open-meteo.com") ? Promise.resolve(Response.json({ current: { temperature_2m: -10, weather_code: 3, is_day: 1 }, daily: { temperature_2m_min: [-12], temperature_2m_max: [-10] } })) : ask(u, o));`;
const PLACE = `fetch("/v1/users/current/custom/tidyhome", { method: "POST", headers: { Authorization: localStorage.getItem("access_token") }, body: JSON.stringify({ v: 1, place: { lat: 41.3, lon: 69.2, name: "Tashkent" } }) }).then(() => 1)`;
async function sky(locale, short) {
  const s = await server({});
  const t = await tab(s.url, { locale, init: SKY });
  await t.until(DRAWN);
  await t.js(PLACE);
  await t.c("Page.reload");
  ok(await t.until(`document.querySelector(".gs-weather")?.children.length > 1`), `${locale}: the weather is there`);
  await wait(1200);
  const seen = await t.js(`(() => {
    const own = document.querySelector(".clock-state > .text-sm"), box = document.querySelector(".gs-weather");
    const parts = [...box.children].map((e) => e.getBoundingClientRect()).slice(1);
    if (getComputedStyle(own).visibility !== "hidden") parts.push(own.firstElementChild.getBoundingClientRect());
    return { text: box.innerText, apart: parts.every((a, i) => parts.every((b, k) => i === k || a.right <= b.left || b.right <= a.left)), fits: box.scrollWidth <= box.clientWidth };
  })()`);
  ok(seen?.apart && seen.fits && short.test(seen.text), `${locale}: the date and the range of the day do not touch`, seen);
  await t.shot(`sky-${locale}`);
  t.close(), s.stop();
}
await Promise.all([sky("en-US", /[A-Z][a-z]{2,}, [A-Z][a-z]{2} \d/), sky("ru-RU", /\d [а-я]{3}/), sky("pt-BR", /\d/), sky("zh-CN", /月/), stranger(), longOpen(), desktop(), copying(), verdicts(), working(), phone(), fallback(), lacking(), alarm(), alarmPhone(), small(), tiny(), unknown(), many()].map((p) => p.catch((e) => ok(false, "a check broke off", e.stack))));
browser.kill();
await wait(500);
fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
process.exit(bad);
