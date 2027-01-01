// The page of the virtual ZimaOS in a real browser: tests/vm.sh starts it. Is the screen there for who is signed in, are
// the figures nowhere for who is not, and does the screen live on when the sign-in of ZimaOS (three hours) runs out?
//   node tests/vm-page.mjs http://127.0.0.1:8088 the-folder-served-to-the-machine
import fs from "node:fs";
import path from "node:path";
import { closeGreeting, DRAWN, newUser, ok, openPage, result, speaker, wait } from "./vm-browser.mjs";

const [base, web] = process.argv.slice(2);
const FIGURES = "/v1/users/current/custom/tidyhome-now";
const api = speaker(base);

const token = await newUser(api);

ok((await api(FIGURES)).status === 401, "nobody signed in: ZimaOS refuses the figures");
// The night service has been at work just before, and tests/vm-inside.sh knows how it went. Here: does its word get through?
let tidy;
for (const end = Date.now() + 60000; !tidy && Date.now() < end; await wait(2000)) tidy = (await api(FIGURES, undefined, token.access_token)).data?.tidy;
ok(/^(ok|unknown)$/.test(tidy?.state) && Math.abs(Date.now() / 1000 - tidy.at) < 900, "the figures tell how the last night went", tidy);
console.log("      # tidy:", JSON.stringify(tidy));
const picture = await (await fetch(`${base}/images/bg-ota-default.jpg`)).text();
ok(!/"disks"/.test(picture), "they do not lie in the open any more");

const page = await openPage(base, token);
const { c, js, until, seen, t0 } = page;

ok(await until(DRAWN, 60000), "a user who has saved nothing yet has the widgets", { at: await js("location.href"), seen: seen.slice(-25) });
console.log(`      after ${Math.round((Date.now() - t0) / 1000)} s`);

await closeGreeting(page);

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

await page.close();
process.exit(result.bad);
