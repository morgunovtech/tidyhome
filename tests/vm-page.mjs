// The page of the virtual ZimaOS in a real browser: tests/vm.sh starts it. Is the screen there for who is signed in, are
// the figures nowhere for who is not, and does the screen live on when the sign-in of ZimaOS (three hours) runs out?
//   node tests/vm-page.mjs http://127.0.0.1:8088 the-folder-served-to-the-machine
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

const [base, web] = process.argv.slice(2);
const FIGURES = "/v1/users/current/custom/tidyhome-now";
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let bad = 0;
const ok = (good, what, more = "") => (console.log(`${good ? "ok   " : "FAIL "} browser: ${what}${good ? "" : ` ${JSON.stringify(more)}`}`), good || (bad = 1));
const api = async (where, body, token) => {
  const r = await fetch(base + where, { method: body ? "POST" : "GET", headers: { "Content-Type": "application/json", ...(token && { Authorization: token }) }, body: body && JSON.stringify(body) });
  return { status: r.status, data: (await r.json().catch(() => ({}))).data };
};

// The only user of a machine that is thrown away in a few minutes.
const who = { username: "tester", password: `made-up-${process.pid}-${Date.now()}` };
await api("/v1/users/register", { ...who, key: (await api("/v1/users/status")).data?.key });
const { token } = (await api("/v1/users/login", who)).data;
ok(token?.access_token, "a user of ZimaOS is made and signed in");

ok((await api(FIGURES)).status === 401, "nobody signed in: ZimaOS refuses the figures");
// The night service has been at work just before, and tests/vm-inside.sh knows how it went. Here: does its word get through?
let tidy;
for (const end = Date.now() + 60000; !tidy && Date.now() < end; await wait(2000)) tidy = (await api(FIGURES, undefined, token.access_token)).data?.tidy;
ok(/^(ok|unknown)$/.test(tidy?.state) && Math.abs(Date.now() / 1000 - tidy.at) < 900, "the figures tell how the last night went", tidy);
console.log("      # tidy:", JSON.stringify(tidy));
const picture = await (await fetch(`${base}/images/bg-ota-default.jpg`)).text();
ok(!/"disks"/.test(picture), "they do not lie in the open any more");

const profile = fs.mkdtempSync(path.join(os.tmpdir(), "tidyhome-vm-"));
const browser = spawn("/usr/bin/google-chrome", ["--headless=new", "--disable-gpu", "--no-first-run", "--no-sandbox", `--user-data-dir=${profile}`, "--remote-debugging-port=0", "about:blank"], { stdio: ["ignore", "ignore", "pipe"] });
const debug = await new Promise((r) => browser.stderr.on("data", (d) => /ws:\/\/127\.0\.0\.1:(\d+)/.test(d) && r(RegExp.$1)));
const [first] = (await (await fetch(`http://127.0.0.1:${debug}/json/list`)).json()).filter((t) => t.type === "page");
const ws = new WebSocket(first.webSocketDebuggerUrl);
await new Promise((r) => (ws.onopen = r));
const waiting = {};
const asked = {};
const seen = [];
let id = 0;
const t0 = Date.now();
ws.onmessage = (m) => {
  const { id: n, result, method, params } = JSON.parse(m.data);
  if (n) waiting[n](result || {});
  if (method === "Network.requestWillBeSent") asked[params.requestId] = `${params.request.method} ${new URL(params.request.url).pathname}`;
  if (method === "Network.responseReceived" && /^\S+ \/v\d/.test(asked[params.requestId] || "")) seen.push([Math.round((Date.now() - t0) / 1000), asked[params.requestId], params.response.status]);
};
const c = (method, params = {}) => new Promise((r) => ((waiting[++id] = r), ws.send(JSON.stringify({ id, method, params }))));
const js = async (e) => (await c("Runtime.evaluate", { expression: e, returnByValue: true, awaitPromise: true })).result?.value;
const until = async (e, ms) => {
  for (const end = Date.now() + ms; Date.now() < end; await wait(250)) if (await js(e)) return true;
  return false;
};
await c("Page.enable");
await c("Network.enable");
await c("Emulation.setFocusEmulationEnabled", { enabled: true });
await c("Emulation.setDeviceMetricsOverride", { width: 1440, height: 900, deviceScaleFactor: 1, mobile: false });
const keep = { access_token: token.access_token, refresh_token: token.refresh_token };
await c("Page.addScriptToEvaluateOnNewDocument", { source: `for (const [k, v] of Object.entries(${JSON.stringify(keep)})) if (!localStorage.getItem(k)) localStorage.setItem(k, v)` });
await c("Page.navigate", { url: base });

const DRAWN = `document.querySelectorAll("[data-gs-tile]").length > 3`;
ok(await until(DRAWN, 60000), "a user who has saved nothing yet has the widgets", { at: await js("location.href"), seen: seen.slice(-25) });
console.log(`      after ${Math.round((Date.now() - t0) / 1000)} s`);

// ZimaOS greets a new user with a window of its own; closed, as a person would.
const WINDOW = `document.querySelector('[role="dialog"],dialog[open]')`;
await until(`!!${WINDOW}`, 5000);
for (const type of ["keyDown", "keyUp"]) await c("Input.dispatchKeyEvent", { type, key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 });
ok(await until(`!${WINDOW}`, 5000), "the greeting of ZimaOS is closed", await js(`[...(${WINDOW}?.querySelectorAll("button") || [])].map((b) => b.getAttribute("aria-label") || b.textContent.trim()).join("|")`));

// Four hours pass on the server.
const before = await js(`localStorage.getItem("access_token")`);
const from = seen.length;
fs.writeFileSync(path.join(web, "clock"), "");
let refused = false;
for (const end = Date.now() + 40000; Date.now() < end && !refused; await wait(250)) refused = seen.slice(from).some(([, what, status]) => what.endsWith(FIGURES) && status === 401);
ok(refused, "the sign-in runs out: ZimaOS refuses the figures", seen.slice(from).slice(-10));
const stored = `localStorage.getItem("access_token")`;
const renewed = (ms) => until(`${stored} && ${stored} !== ${JSON.stringify(before)}`, ms);
// What the page takes for an open window: then it is not loaded again.
const windows = `JSON.stringify([...document.querySelectorAll('[role="dialog"],dialog[open],.gs-install')].map((e) => [e.tagName, e.id, e.checkVisibility(), e.dataset.state, e.textContent.trim().slice(0, 60)]))`;
const open = await js(windows);
const byItself = await renewed(20000);
ok(byItself, "loaded again, and ZimaOS renews the sign-in", { open, classes: await js("document.documentElement.className"), marks: await js("JSON.stringify(Object.keys(sessionStorage))"), at: await js("location.href") });
if (!byItself) {
  await c("Page.reload");
  ok(await renewed(20000), "loaded again by hand, ZimaOS renews the sign-in", { at: await js("location.href"), seen: seen.slice(from).slice(-12) });
}
ok(await until(DRAWN, 20000), "the widgets are there again");
await js(`window.loaded = "last"`);
await wait(35000);
ok((await js(DRAWN)) && (await js("window.loaded")) === "last", "they stay, and the page is not loaded any more");
const saved = await api("/v1/users/current/custom/tidyhome", { v: 1, kept: "by the test" }, await js(stored));
ok(saved.status === 200, "a layout is saved", saved.status);
const told = {};
for (const [, what, status] of seen.slice(from)) told[`${what} ${status}`] = (told[`${what} ${status}`] || 0) + 1;
console.log(`      asked since the clock moved: ${JSON.stringify(told)}`);

browser.kill();
await wait(500);
fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
process.exit(bad);
