// 느린 부자 홍보 영상 굽기 — promo.html 을 1/30초씩 찍어 MP4 로.
//
//   node Tools/promo/render.mjs                 # → Tools/promo/out/slowrich-promo.mp4
//   node Tools/promo/render.mjs --stills 2,10,15  # 그 초의 한 장씩 PNG 로 (확인용)
//   node Tools/promo/render.mjs --page whatif.html --out slowrich-shorts-whatif.mp4   # 쇼츠 2편 (먼저 clips.mjs)
//
// 필요한 것: Node, Playwright(Chromium), ffmpeg. 원격 세션에는 셋 다 있다.
// 화면은 render(t) 하나로 그려지므로 찍을 때마다 같은 그림이 나온다.
import { spawn } from "node:child_process";
import { mkdirSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const require = createRequire(import.meta.url);
let playwright;
try { playwright = require("playwright"); }
catch { playwright = require("/opt/node22/lib/node_modules/playwright"); }

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.join(here, "out");
mkdirSync(out, { recursive: true });

const FPS = 30;
const args = process.argv.slice(2);
const option = name => args.includes(name) ? args[args.indexOf(name) + 1] : null;
const stillsArg = option("--stills");
const pageName = option("--page") ?? "promo.html";
const outName = option("--out") ?? "slowrich-promo.mp4";

const browser = await playwright.chromium.launch();
const page = await browser.newPage({ viewport: { width: 1080, height: 1920 }, deviceScaleFactor: 1 });
await page.goto(pathToFileURL(path.join(here, pageName)).href + "?frames");
await page.evaluate(() => window.ready);
const duration = await page.evaluate(() => window.DURATION);
// 가로 영상(허브 영상 · 1920×1080)은 페이지가 `window.SIZE` 로 크기를 알린다. 없으면 쇼츠 세로 그대로.
const size = await page.evaluate(() => window.SIZE ?? null);
if (size) await page.setViewportSize(size);

if (stillsArg) {
  for (const s of stillsArg.split(",").map(Number)) {
    await page.evaluate(t => window.render(t), s);
    const file = path.join(out, `still-${path.parse(pageName).name}-${String(s).replace(".", "_")}.png`);
    await page.screenshot({ path: file });
    console.log("찍음:", file);
  }
  await browser.close();
  process.exit(0);
}

const file = path.join(out, outName);
const ffmpeg = spawn("ffmpeg", [
  "-y", "-loglevel", "error",
  "-f", "image2pipe", "-framerate", String(FPS), "-c:v", "mjpeg", "-i", "-",
  "-c:v", "libx264", "-preset", "slow", "-crf", "18", "-pix_fmt", "yuv420p",
  "-movflags", "+faststart", file,
], { stdio: ["pipe", "inherit", "inherit"] });

const frames = Math.round(duration * FPS);
// 구간만 굽기 — PART=0/4 (나눠서 동시에 굽고 ffmpeg concat 으로 잇는다)
const [part, parts] = (process.env.PART ?? "0/1").split("/").map(Number);
for (let i = Math.floor(frames * part / parts); i < Math.floor(frames * (part + 1) / parts); i++) {
  await page.evaluate(t => window.render(t), i / FPS);
  const jpg = await page.screenshot({ type: "jpeg", quality: 95 });
  if (!ffmpeg.stdin.write(jpg)) await new Promise(r => ffmpeg.stdin.once("drain", r));
  if (i % 150 === 0) console.log(`${i}/${frames}`);
}
ffmpeg.stdin.end();
await new Promise((resolve, reject) => ffmpeg.on("close", code => code === 0 ? resolve() : reject(new Error(`ffmpeg ${code}`))));
await browser.close();
console.log("완성:", file);
