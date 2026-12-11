import { chromium } from 'playwright';
import fs from 'fs';

const OUT = 'shots';
fs.mkdirSync(OUT, { recursive: true });

const browser = await chromium.launch();
const page = await browser.newPage({ viewport: { width: 430, height: 932 }, deviceScaleFactor: 2 });

await page.goto('http://localhost:8080/', { waitUntil: 'load', timeout: 120000 });
await page.waitForTimeout(12000);

await page.screenshot({ path: `${OUT}/01-home.png` });

const w = 430;
const h = 932;
const tabs = 4;
for (let i = 1; i <= tabs; i++) {
  const x = Math.round((w * (2 * i - 1)) / (2 * tabs));
  const y = h - 40;
  await page.mouse.click(x, y);
  await page.waitForTimeout(4000);
  await page.screenshot({ path: `${OUT}/0${i + 1}-tab${i}.png` });
}

await browser.close();
console.log('done');
