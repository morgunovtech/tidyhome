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

// Four hours pass on the server.
const before = await js(`localStorage.getItem("access_token")`);
const from = seen.length;
fs.writeFileSync(path.join(web, "clock"), "");
let refused = false;
for (const end = Date.now() + 40000; Date.now() < end && !refused; await wait(250)) refused = seen.slice(from).some(([, what, status]) => what.endsWith(FIGURES) && status === 401);
ok(refused, "the sign-in runs out: ZimaOS refuses the figures", seen.slice(from).slice(-10));
const again = () => seen.slice(from).findIndex(([, what, status]) => what.endsWith(FIGURES) && status === 401) + 1;
const good = () => seen.slice(from + again()).some(([, what, status]) => what.endsWith(FIGURES) && status === 200);
for (const end = Date.now() + 15000; Date.now() < end && !good(); ) await wait(250);
ok(good(), "the page renews it for itself and gets them again", seen.slice(from).slice(-10));
await wait(35000);
ok(await js(DRAWN), "the widgets stay");
ok((await js(`localStorage.getItem("access_token")`)) === before, "what ZimaOS keeps about the sign-in is not touched");
// ZimaOS's own page still has the old key to renew with: it must be good after we used it.
const renewed = await api("/v1/users/refresh", { refresh_token: token.refresh_token });
ok(renewed.status === 200 && renewed.data?.access_token, "ZimaOS's page can renew its own as before", renewed.status);
const saved = await api("/v1/users/current/custom/tidyhome", { v: 1, kept: "by the test" }, renewed.data?.access_token);
ok(saved.status === 200, "a layout is saved", saved.status);
const told = {};
for (const [, what, status] of seen.slice(from)) told[`${what} ${status}`] = (told[`${what} ${status}`] || 0) + 1;
console.log(`      asked since the clock moved: ${JSON.stringify(told)}`);

browser.kill();
await wait(500);
fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
process.exit(bad);
