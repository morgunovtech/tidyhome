// What the page of the virtual ZimaOS shows of its apps, in a real browser: tests/vm-apps.sh starts it. It answers two questions:
// what is in data-app-key, by which TidyHome knows an app, and does the page show the notice that TidyHome has left with ZimaOS?
//   node tests/vm-apps-page.mjs http://127.0.0.1:8088
import { closeGreeting, DRAWN, newUser, ok, openPage, result, speaker } from "./vm-browser.mjs";

const [base] = process.argv.slice(2);
const NOTICE = "is down after an update";   // card_up of src/tidy writes it, tests/vm-apps-inside.sh has called that
const token = await newUser(speaker(base));
const page = await openPage(base, token);
const { c, js, until, seen } = page;
ok(await until(DRAWN, 60000), "TidyHome's page is there", { at: await js("location.href"), seen: seen.slice(-25) });

const keys = `JSON.stringify([...new Set([...document.querySelectorAll("[data-app-key]")].map((e) => e.dataset.appKey))])`;
await until(`/v2app/.test(${keys})`, 20000);
console.log(`ANSWER data-app-key on the page: ${await js(keys)}`);

const shown = `(document.body.innerText + [...document.querySelectorAll("*")].map((e) => e.shadowRoot?.textContent || "").join("")).includes(${JSON.stringify(NOTICE)})`;
const where = `(() => { const e = [...document.querySelectorAll("body *")].filter((e) => e.textContent.includes(${JSON.stringify(NOTICE)})).pop(); const b = e?.getBoundingClientRect(); return JSON.stringify(e ? { tag: e.tagName, seen: e.checkVisibility(), at: [b.x, b.y, b.width, b.height].map(Math.round), of: [innerWidth, innerHeight] } : null) })()`;
console.log(`ANSWER the notice of TidyHome on the page, before the greeting of ZimaOS is closed: ${(await until(shown, 5000)) ? "shown" : "not shown"} ${await js(where)}`);
await closeGreeting(page);
console.log(`ANSWER the notice of TidyHome on the page, after that: ${(await until(shown, 10000)) ? "shown" : "not shown"} ${await js(where)}`);
await c("Page.reload");
await until(DRAWN, 30000);
console.log(`ANSWER the notice of TidyHome on the page, loaded again: ${(await until(shown, 10000)) ? "shown" : "not shown"} ${await js(where)}`);
console.log(`      # asked for notices: ${JSON.stringify(seen.filter(([, what]) => /ysk/.test(what)))}`);

await page.close();
process.exit(result.bad);
