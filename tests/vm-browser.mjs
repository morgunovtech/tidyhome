// A user of the virtual ZimaOS, and the page of that ZimaOS in a real browser: for tests/vm-page.mjs and tests/vm-apps-page.mjs.
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";

export const wait = (ms) => new Promise((r) => setTimeout(r, ms));
export const result = { bad: 0 };
export const ok = (good, what, more = "") => (console.log(`${good ? "ok   " : "FAIL "} browser: ${what}${good ? "" : ` ${JSON.stringify(more)}`}`), good || (result.bad = 1));
export const speaker = (base) => async (where, body, token) => {
  const r = await fetch(base + where, { method: body ? "POST" : "GET", headers: { "Content-Type": "application/json", ...(token && { Authorization: token }) }, body: body && JSON.stringify(body) });
  return { status: r.status, data: (await r.json().catch(() => ({}))).data };
};

// The only user of a machine that is thrown away in a few minutes.
export async function newUser(api) {
  const who = { username: "tester", password: `made-up-${process.pid}-${Date.now()}` };
  await api("/v1/users/register", { ...who, key: (await api("/v1/users/status")).data?.key });
  const { token } = (await api("/v1/users/login", who)).data;
  ok(token?.access_token, "a user of ZimaOS is made and signed in");
  return token;
}

export async function openPage(base, token) {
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
    const { id: n, result: answer, method, params } = JSON.parse(m.data);
    if (n) waiting[n](answer || {});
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
  const close = async () => {
    browser.kill();
    await wait(500);
    fs.rmSync(profile, { recursive: true, force: true, maxRetries: 5 });
  };
  return { c, js, until, seen, t0, close };
}

export const DRAWN = `document.querySelectorAll("[data-gs-tile]").length > 3`;
// ZimaOS greets a new user with a window of its own; closed, as a person would.
export async function closeGreeting({ c, js, until }) {
  const WINDOW = `document.querySelector('[role="dialog"],dialog[open]')`;
  await until(`!!${WINDOW}`, 5000);
  for (const type of ["keyDown", "keyUp"]) await c("Input.dispatchKeyEvent", { type, key: "Escape", code: "Escape", windowsVirtualKeyCode: 27 });
  ok(await until(`!${WINDOW}`, 5000), "the greeting of ZimaOS is closed", await js(`[...(${WINDOW}?.querySelectorAll("button") || [])].map((b) => b.getAttribute("aria-label") || b.textContent.trim()).join("|")`));
}
