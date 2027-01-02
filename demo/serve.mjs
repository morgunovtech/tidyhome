// A made-up server for looking at the screen without ZimaOS: invented figures, invented apps, nothing real.
//   node demo/serve.mjs              the small stand-in page of this repository (demo/page.html)
//   node demo/serve.mjs /path/to/www the real page of ZimaOS, if you have a copy of its folder /usr/share/casaos/www
// DEMO=updates: an app is down after an update, one is behind, one is being updated; DEMO=first: the day before the first updates.
// DEMO=alarm, unknown, many, both or stale shows a server in trouble, one that cannot be asked, one with many disks, one on
// battery while it copies, one whose figures are old; DEMO='{"ups":null}' any figures you like.
// Then open http://127.0.0.1:8377/?demo . Pages of ZimaOS belong to IceWhale and are not in this repository.
import http from "node:http";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = path.dirname(fileURLToPath(import.meta.url));
const src = path.join(here, "../src");
const www = process.argv[2];
const port = Number(process.env.PORT ?? 8377);
const read = (f) => fs.readFileSync(f, "utf8");
const TYPES = { ".js": "text/javascript", ".css": "text/css", ".svg": "image/svg+xml", ".html": "text/html", ".woff2": "font/woff2" };

// [name, colour, drawing]: icons drawn for this demo
const APPS = [
  ["App Store", "#3d7bff", "M20 24h24l3 26H17zM25 24a7 7 0 0 1 14 0h-3a4 4 0 0 0-8 0z", "#fff", "appstore"],
  ["Settings", "#5a6472", "M16 20h20v4H16zM44 20h4v4h-4zM38 16h4v12h-4zM16 31h4v4h-4zM28 31h20v4H28zM22 27h4v12h-4zM16 42h20v4H16zM44 42h4v4h-4zM38 38h4v12h-4z", "#fff", "settings"],
  ["Files", "#2f6fed", "M14 22h13l5 5h18v23H14z"],
  ["Photos", "#ffffff", "M12 48l13-18 9 12 6-8 12 14zM42 18a5 5 0 1 0 .1 0", "#e2574c"],
  ["Movies", "#6d3bd1", "M24 18l24 14-24 14z"],
  ["Music", "#e0457b", "M26 16l20-4v28a6 6 0 1 1-4-6V20l-12 3v21a6 6 0 1 1-4-6z"],
  ["Books", "#b5651d", "M14 16h16v32H14zM34 16h16v32H34z"],
  ["Recipes", "#f2a33a", "M32 14a14 14 0 0 1 14 14v4H18v-4a14 14 0 0 1 14-14zM18 36h28v12H18z"],
  ["Notes", "#f6d13d", "M18 14h28v36H18zM24 22h16v3H24zM24 29h16v3H24zM24 36h10v3H24z", "#3a3320"],
  ["Cameras", "#16a085", "M14 22h24v20H14zM40 28l10-6v20l-10-6z"],
  ["Passwords", "#263238", "M22 28v-4a10 10 0 0 1 20 0v4h4v20H18V28zM27 28h10v-4a5 5 0 0 0-10 0z", "#8fd3f4"],
  ["Downloads", "#2ca55d", "M29 14h6v16h8L32 42 21 30h8zM18 46h28v4H18z"],
  ["Git", "#ffffff", "M32 12l20 20-20 20-20-20zM30 24h4v16h-4z", "#24292f"],
  ["Smart home", "#18b4e8", "M32 13l20 17h-5v20H37V38H27v12H17V30h-5z"],
];
const icon = ([, bg, d, fg = "#fff"]) =>
  `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" width="256" height="256"><rect width="64" height="64" fill="${bg}"/><path fill="${fg}" fill-rule="evenodd" d="${d}"/></svg>`;

// Not a key to anything: an unsigned token with an invented name, in the form the page of ZimaOS reads.
const part = (x) => Buffer.from(JSON.stringify(x)).toString("base64url");
const TOKEN = `${part({ alg: "none" })}.${part({ username: "demo", role: "admin", id: 1, exp: 4102444800 })}.demo`;
// DEMO_SIGN_IN: after so many milliseconds that sign-in has run out, as ZimaOS's does after three hours, and only the renewed one is good.
const RENEWED = `${TOKEN}-renewed`;
const until = process.env.DEMO_SIGN_IN ? Date.now() + Number(process.env.DEMO_SIGN_IN) : Infinity;
const signedIn = (token) => token === RENEWED || (token === TOKEN && Date.now() < until);

const ago = (hours) => Math.floor(Date.now() / 1000 - hours * 3600);
const disk = (kind, name, used, free, more) => ({ kind, name, used, free, silent: false, room: "", mark: 85, state: "", health: "ok", temp: 38, asked: more?.health === "unknown" ? 0 : ago(0), ...more });
const backup = (more) => ({ at: ago(5), hours: 36, pct: null, stuck: null, lost: false, was: 0, week: [1, 1, 0, 1, 1, 1, 1], ...more });
const SETS = {
  alarm: () => ({
    disks: [
      disk("sys", "Built-in", 93, 4e9, { room: "full", temp: 0 }),
      disk("raid", "Family", 58, 3.4e12, { state: "degraded", health: "failing" }),
      disk("disk", "Work", 23, 1.5e12, { health: "hot", temp: 61 }),
      disk("usb", "WD Elements Backup A", 82, 0.7e12, { health: "sectors" }),
      disk("usb", "WD Elements Backup B", 40, 2.4e12),
    ],
    ups: { status: "OB DISCHRG", charge: 44, load: 18, volt: 0, since: ago(1) },
    backup: backup({ at: ago(70), week: [1, 1, 1, 1, 1, 0, 0] }),
    down: ["demo3", "demo5"],
  }),
  unknown: () => ({
    disks: [disk("sys", "Built-in", 31, 41e9, { health: "unknown", temp: 0 }), disk("usb", "Films", null, 0, { silent: true, health: "unknown", temp: 0 })],
    ups: { status: "", charge: 0, load: 0, volt: 0, since: 0 },
    backup: backup({ at: null }),
    down: null,
    watching: null,
    now: { macs: null, ota: "unknown", lost: true, usb: "unknown" },
  }),
  // On battery, a copy under way, and the last good one too old: all three are told.
  both: () => ({
    ups: { status: "OB DISCHRG", charge: 71, load: 21, volt: 0, since: ago(0.2) },
    backup: backup({ at: ago(52), pct: 64, week: [1, 1, 1, 1, 1, 0, 0] }),
    disks: [disk("sys", "Built-in", 31, 41e9), disk("raid", "Family", 58, 3.4e12, { state: "degraded", health: "failing" }), disk("usb", "Films", 82, 0.7e12)],
    now: { usb: "busy" },
  }),
  // The last look at the server is a minute old, the disks sleep, a run of the backup broke off.
  stale: () => ({
    disks: [disk("sys", "Built-in", 31, 41e9), disk("raid", "Family", 58, 3.4e12, { state: "ok", health: "unknown", temp: 0 }), disk("disk", "Work", 23, 1.5e12, { asked: ago(3.1), temp: 0 }), disk("usb", "Films", 82, 0.7e12, { asked: ago(80), temp: 0 })],
    backup: backup({ at: ago(26), lost: true, was: ago(2), week: [1, 1, 1, 1, 1, 1, 0] }),
    now: { at: (Date.now() - 60000) * 1000 },
  }),
  many: () => ({
    disks: [disk("sys", "Built-in", 31, 41e9), disk("raid", "Family", 58, 3.4e12, { state: "ok" }), ...[1, 2, 3, 4, 5].map((i) => disk("disk", `Seagate Archive ${i}`, 10 * i, 1.5e12)), disk("disk", "Фотографии_2025😀архив", 60, 1.5e12)],
  }),
};
// What the night service told three hours ago, when it had put things in order.
const night = (more) => ({
  at: ago(3), state: "ok", moving: null, down: [], stale: [], skipped: ["demo4", "demo10", "demo13"], freed: 1.2e9, since: ago(30 * 24), days: 30, update: 1, first: 0, left: [], why: "", step: "", updated: ["demo8"], took: 3.1e8, macs: ago(7),
  reasons: { demo4: "it was left out on the home screen", demo10: "its data lies in a Docker volume", demo13: "there is no way to tell whether it works" },
  ...more,
});
SETS.updates = () => ({ tidy: night({ state: "busy", moving: "demo8", down: ["demo3"], stale: ["demo5"], reasons: { ...night().reasons, demo5: "its registry was not reached" } }) });
SETS.first = () => ({ tidy: night({ skipped: [], reasons: undefined, first: ago(-20) }) });
const wish = process.env.DEMO || "{}";
const given = SETS[wish] || (() => JSON.parse(wish));

let turn = 0;
let saved = null;
const WALL = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 10"><defs><linearGradient id="g" x2="1" y2="1"><stop stop-color="#16324a"/><stop offset=".6" stop-color="#2b2440"/><stop offset="1" stop-color="#5a2f33"/></linearGradient></defs><rect width="16" height="10" fill="url(#g)"/></svg>`;
const wave = (a, b, k) => Math.round(a + (b - a) * (0.5 + 0.5 * Math.sin(turn / k)));
function figures() {
  turn++;
  const t = Date.now() * 1000;
  // DEMO: other figures, as JSON; of "now" only what differs, so that the look stays a fresh one.
  const { now, ...other } = given();
  if (other.backup) other.backup = backup(other.backup);
  return {
    t,
    rx: wave(2e6, 9e6, 3),
    tx: wave(3e5, 2e6, 4),
    down: [],
    watching: 0,
    backup: backup(),
    disks: [disk("sys", "Built-in", 31, 41e9, { temp: 0 }), disk("raid", "Family", 58, 3.4e12, { state: "ok" }), disk("disk", "Work", 23, 1.5e12, { temp: 41 }), disk("usb", "Films", 82, 0.7e12, { temp: 36 })],
    cpu: { busy: wave(6, 24, 5), temp: wave(44, 49, 9), watt: wave(5, 9, 6) },
    ram: { used: 47, free: 8.6e9 },
    net: { up: true, link: 2500, rx: 812e9, tx: 96e9 },
    now: { at: t, jobs: [], macs: 0, ota: "idle", lost: false, moving: 0, usb: "free", ...now },
    ups: { status: "OL", charge: 100, load: 12, volt: 230, since: 0 },
    tidy: night(),
    page: "",
    ...other,
  };
}
/* The same figures for ZimaOS's own cards, so that "before" and "after" show one server. */
function usage() {
  const f = figures();
  const now = Date.now() / 1000;
  return {
    cpu: { model: "demo", num: 4, percent: f.cpu.busy, temperature: f.cpu.temp, power: { timestamp: Math.round(now), value: Math.round(now) * 7e6 } },
    mem: { total: 16e9, used: 7.4e9, free: 8.6e9, available: 8.6e9, usedPercent: 47 },
    gpu: [],
    net: [{ name: "eth0", state: "up", bytesRecv: f.net.rx, bytesSent: f.net.tx, time: Math.round(now) }],
    sys_disk: { size: 60e9, used: 19e9, avail: 41e9, health: "true" },
    sys_usb: [],
  };
}
const list = {
  revision: "1",
  items: APPS.map((a, i) => ({
    id: a[4] ? `zimaapp://system/app/com.zimaos.${a[4]}` : `zimaapp://v2app/demo${i}`,
    name: a[0],
    type: a[4] ? "system" : "module",
    icon: `/demo/${i}.svg`,
    rank: `a${String(i).padStart(2, "0")}`,
    url: "/",
    module: {},
  })),
};
function page() {
  const js = read(`${src}/home.js`)
    .replaceAll("@BUILD@", "0")
    .replaceAll("@VERSION@", read(`${src}/tidyhome`).match(/^VERSION=(.*)$/m)[1]);
  const fonts = [400, 500].flatMap((w) =>
    ["latin", "cyr"].map((s) => `@font-face{font-family:"IBM Plex Sans";font-weight:${w};src:url(/demo/plex-sans-${s}-${w}.woff2);unicode-range:${s === "latin" ? "U+0000-00FF,U+2000-22FF" : "U+0400-045F"}}`),
  );
  // The page of ZimaOS renews a sign-in that ran out when it is loaded; here it comes renewed.
  const sign = `<script>for (const k of ["access_token", "refresh_token"]) localStorage.setItem(k, "${signedIn(TOKEN) ? TOKEN : RENEWED}")</script>`;
  const add = () => `${sign}<style id="tidyhome">${fonts.join("\n")}\n${read(`${src}/home.css`)}</style>\n<script>\n${js}\n</script>\n</head>`;
  return read(www ? `${www}/index.html` : `${here}/page.html`).replace("</head>", add);
}
http
  .createServer((q, r) => {
    const p = new URL(q.url, "http://x").pathname;
    const send = (type, body) => (r.setHeader("content-type", type), r.end(body));
    const json = (data) => send("application/json", JSON.stringify({ success: 200, message: "ok", data }));
    const drawing = p.match(/^\/demo\/(\d+)\.svg$/);
    if (drawing && APPS[drawing[1]]) return send("image/svg+xml", icon(APPS[drawing[1]]));
    if (/^\/demo\/plex-sans-[a-z]+-\d+\.woff2$/.test(p)) return send("font/woff2", fs.readFileSync(`${src}/fonts/${path.basename(p)}`));
    if (p === "/") return send("text/html", page());
    // As ZimaOS does: what lies in a profile is only for who is signed in.
    if (p.startsWith("/v1/users/current/") && !signedIn(q.headers.authorization)) return (r.statusCode = 401), send("application/json", '{"message":"Unauthorized"}');
    if (p === "/v1/users/current/custom/tidyhome-now") return json(process.env.DEMO_DEAD ? {} : figures());
    if (p === "/v1/users/current/custom/tidyhome") {
      if (q.method !== "POST") return json(saved);
      let body = "";
      q.on("data", (c) => (body += c)).on("end", () => ((saved = JSON.parse(body)), json(saved)));
      return;
    }
    // What the page of ZimaOS asks before it shows the home screen.
    if (p === "/v2/zimaos/device/info") return send("application/json", JSON.stringify({ arch: "amd64", device_model: "demo", device_image_path: "", device_code: "" }));
    if (p === "/v1/users/refresh") return json({ access_token: RENEWED, refresh_token: TOKEN, expires_at: 9999999999 });
    if (p === "/v1/sys/utilization") return json(usage());
    if (p === "/v2/dashboard/list") return json(list);
    if (p === "/v1/users/current") return json({ id: 1, username: "demo", role: "admin", nickname: "demo" });
    if (www && /^\/(assets|images)\/[\w./-]+$/.test(p) && !p.includes("..") && fs.existsSync(www + p)) return send(TYPES[path.extname(p)] || "application/octet-stream", fs.readFileSync(www + p));
    if (p.startsWith("/images/wallpaper/")) return send("image/svg+xml", WALL);
    if (p.startsWith("/images/")) return (r.statusCode = 404), r.end();
    json(p === "/v1/users/status" ? { initialized: true } : []);
  })
  // The clock of ZimaOS waits for word from its server: the least of socket.io that says it.
  .on("upgrade", (q, s) => {
    const key = crypto.createHash("sha1").update(`${q.headers["sec-websocket-key"]}258EAFA5-E914-47DA-95CA-C5AB0DC85B11`).digest("base64");
    s.write(`HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ${key}\r\n\r\n`);
    const say = (text) => {
      const b = Buffer.from(text);
      const head = b.length < 126 ? Buffer.from([0x81, b.length]) : Buffer.from([0x81, 126, b.length >> 8, b.length & 255]);
      if (s.writable) s.write(Buffer.concat([head, b]));
    };
    const tell = () => {
      const u = usage();
      const facts = { sys_cpu: u.cpu, sys_mem: u.mem, sys_net: u.net, sys_disk: u.sys_disk, sys_usb: [], sys_time: {} };
      const Properties = Object.fromEntries(Object.entries(facts).map(([k, v]) => [k, JSON.stringify(v)]));
      say(`42${JSON.stringify(["casaos:system:utilization", { Name: "casaos:system:utilization", Properties }])}`);
    };
    let timer = 0;
    say(`0${JSON.stringify({ sid: "demo", upgrades: [], pingInterval: 25000, pingTimeout: 20000 })}`);
    s.on("data", () => {
      if (timer) return;
      say('40{"sid":"demo"}');
      tell();
      timer = setInterval(tell, 2000);
    });
    s.on("close", () => clearInterval(timer)).on("error", () => clearInterval(timer));
  })
  .listen(port, "127.0.0.1", function () {
    console.log(`http://127.0.0.1:${this.address().port}/`);
  });
