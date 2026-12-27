// App Store 미리 보기 편집 — 녹화(raw/)에서 고른 구간을 잘라 아이폰 886×1920 · 아이패드 1200×1600 으로.
//
//   node Tools/preview/edit.mjs                  # → out/app-preview-886x1920.mp4
//   node Tools/preview/edit.mjs --device ipad    # → out/app-preview-1200x1600.mp4
//
// 화면은 손대지 않는다(애플 2.3.4 — 앱 화면 녹화만). 위쪽에 장면마다 한 줄 자막을 얹고, 장면 사이를
// 0.35초 녹여 잇는다. 길이는 애플 규정 15~30초.
import { execFileSync } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const require = createRequire(import.meta.url);
let playwright;
try { playwright = require("playwright"); }
catch { playwright = require("/opt/node22/lib/node_modules/playwright"); }

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.join(here, "out");
const work = path.join(out, "work");
mkdirSync(work, { recursive: true });

const FADE = 0.35;

// 장면마다 같은 자막 — 기기마다 고른 구간만 다르다
const CAPTIONS = {
  review: { title: "매주 토요일, 직접 적기", sub: "적으면 지난주 대비 증감이 바로" },
  // 2.0 의 점검 완료 첫 화면에는 연속 기록 줄이 없고 `다음에 볼 것` 이 있다 — 화면에 있는 것을 적는다.
  complete: { title: "점검 완료, 다음에 볼 것", sub: "3분이면 이번 주가 끝납니다" },
  dashboard: { title: "계획선 위인가, 아래인가", sub: "은퇴까지 하나의 궤적으로" },
  // 2.0 (12-17): 손잡이를 끄는 대신 `한 번 눌러 보기` 를 누른다 — 손잡이가 화면 아래로 내려가 숫자와 함께 안 보인다.
  simulation: { title: "‘만약에’를 눌러 보기", sub: "한 번 누르면 예상 금액이 따라옵니다" },
  // 화면에 실제로 지나가는 카드만 적는다 (2.0 의 진단 첫 화면: 국가 배분 · 목표 비중 · 부동산 비중).
  diagnostics: { title: "원칙은 앱이 기억합니다", sub: "국가 배분 · 목표 비중 · 부동산 비중" },
};

// **고른 구간** — 장면 표시(marks.txt)는 녹화 시간축과 어긋났다(simctl 녹화는 화면이 멈춘 동안 프레임을
// 건너뛰어, 진단 장면 끝이 표시와 51초 차이). 그래서 녹화를 눈으로 훑어 구간을 골랐다 (2026-10-12).
// speed > 1 은 그만큼 빠르게(점검 입력의 멈춰 있는 몇 초를 줄인다).
//
// 크기는 App Store Connect 가 받는 미리 보기 크기 (2026-10-12 사용자가 보낸 화면):
//   아이폰 15.5 · 15.9cm(6.1 · 6.3")  886×1920   — 스크린샷 1179×2556 · 1206×2622 칸
//   아이패드 32.8 · 33.0cm(12.9 · 13") 1200×1600 — 스크린샷 2048×2732 · 2064×2752 칸
const PROFILES = {
  iphone: {
    W: 886, H: 1920, TOP: 300, titleTop: 96, titleSize: 62, subTop: 186, subSize: 34,
    file: "app-preview-886x1920.mp4",
    //   **2.1 (2026-12-27 녹화 13번)** — 294 로 탭 머리가, 295 로 `만약에` 의 순서(금액 → 단추 → 그래프)가 바뀌어 다시 녹화했다.
    //   raw.mp4 = 2.1 녹화 (1206×2622). 점검 완료 · 현황판 · 만약에 · 진단은 여기서 골랐다(1초 · 0.25초 간격 장면표).
    //   raw-2.0.mp4 = 2.0 녹화 (12-17 녹화 11번). **점검 두 토막만 여기서 쓴다** — 13번 녹화는 치는 동안 프레임이 빠져
    //   `4` 한 글자 뒤에 곧장 점검 완료로 넘어갔다(다 친 화면이 없다). 점검 창은 2.0 과 2.1 이 같다(같은 순간의
    //   프레임을 겹쳐 보니 커서 깜박임 78픽셀만 달랐다).
    //   점검은 **치기 전** 과 **다 친 뒤** 두 토막 — 한 글자씩 치는 18초 동안은 반쪽 숫자에 "30%↑" 가 번쩍인다.
    //   만약에는 단추 셋을 누르는 19.5초를 2.3배로 줄였다 (CI 에서는 누를 때마다 5초쯤 걸린다).
    scenes: [
      { key: "review", src: "raw-2.0.mp4", from: 203.4, to: 205.8, speed: 1 },
      { key: "review", src: "raw-2.0.mp4", from: 223.55, to: 230.2, speed: 1.5 },
      { key: "complete", src: "raw.mp4", from: 98.6, to: 102.1, speed: 1 },
      { key: "dashboard", src: "raw.mp4", from: 117.0, to: 125.7, speed: 1.3 },
      { key: "simulation", src: "raw.mp4", from: 141.0, to: 160.5, speed: 2.3 },
      { key: "diagnostics", src: "raw.mp4", from: 174.6, to: 179.8, speed: 1 },
    ],
  },
  ipad: {
    W: 1200, H: 1600, TOP: 230, titleTop: 62, titleSize: 58, subTop: 142, subSize: 30,
    file: "app-preview-1200x1600.mp4",
    //   raw-ipad.mp4 = **2.1 녹화 (2026-12-27 녹화 14번**, iPad Pro 13" 2064×2752 원본 크기 그대로) — 다섯 장면 모두 여기서 골랐다.
    //   점검은 치지 않고 보여만 준다 — 아이패드에서 칸을 누르면 점검 창이 저절로 닫혔다 (10월 네 번째 녹화).
    //   만약에는 단추 셋을 누르는 19.5초를 2.15배로 줄였다.
    scenes: [
      { key: "review", src: "raw-ipad.mp4", from: 118.0, to: 122.5, speed: 1 },
      { key: "complete", src: "raw-ipad.mp4", from: 140.0, to: 144.0, speed: 1 },
      { key: "dashboard", src: "raw-ipad.mp4", from: 164.0, to: 175.3, speed: 1.6 },
      { key: "simulation", src: "raw-ipad.mp4", from: 194.5, to: 214.0, speed: 2.15 },
      { key: "diagnostics", src: "raw-ipad.mp4", from: 234.5, to: 240.6, speed: 1.2 },
    ],
  },
};

const device = process.argv.includes("--device") ? process.argv[process.argv.indexOf("--device") + 1] : "iphone";
const profile = PROFILES[device];
if (!profile) throw new Error(`모르는 기기: ${device} (iphone · ipad)`);
const { W, H, TOP } = profile;
const scenes = profile.scenes.map(s => ({ ...s, ...CAPTIONS[s.key], dur: (s.to - s.from) / s.speed }));
if (scenes.length === 0) throw new Error(`${device} 구간이 비었다 — 녹화를 훑어 PROFILES.${device}.scenes 를 채운다`);
const total = scenes.reduce((sum, s) => sum + s.dur, 0) - FADE * (scenes.length - 1);
if (total < 15 || total > 30) throw new Error(`길이 ${total.toFixed(2)}초 — 애플 규정 15~30초를 벗어난다`);
console.log(device, scenes.map(s => `${s.key} ${s.src} ${s.from}-${s.to} ×${s.speed} → ${s.dur.toFixed(2)}초`).join("\n"),
  `\n합계 ${total.toFixed(2)}초`);

// ── 자막 띠 그림 (Pretendard) ────────────────────────────────
const browser = await playwright.chromium.launch();
const page = await browser.newPage({ viewport: { width: W, height: H } });
const fonts = pathToFileURL(path.join(here, "..", "promo", "fonts")).href;
for (const [i, s] of scenes.entries()) {
  await page.setContent(`<!doctype html><html><head><meta charset="utf-8"><style>
    @font-face { font-family: P; font-weight: 500; src: url("${fonts}/Pretendard-Medium.woff2"); }
    @font-face { font-family: P; font-weight: 800; src: url("${fonts}/Pretendard-ExtraBold.woff2"); }
    html, body { margin: 0; width: ${W}px; height: ${H}px; background: #F4F7F8; font-family: P; }
    .t { position: absolute; left: 0; right: 0; top: ${profile.titleTop}px; text-align: center; font-size: ${profile.titleSize}px; font-weight: 800; color: #0B1017; letter-spacing: -1.4px; }
    .s { position: absolute; left: 0; right: 0; top: ${profile.subTop}px; text-align: center; font-size: ${profile.subSize}px; font-weight: 500; color: #5E6A75; }
  </style></head><body><div class="t">${s.title}</div><div class="s">${s.sub}</div></body></html>`);
  await page.evaluate(() => document.fonts.ready);
  await page.screenshot({ path: path.join(work, `${device}-bg-${i}.png`) });
}
await browser.close();

// ── 장면마다 자르고 얹기 ─────────────────────────────────────
// 녹화를 띠 아래 칸에 맞춘다: 높이 H-TOP-40, 가운데.
const vh = H - TOP - 40;
const parts = [];
for (const [i, s] of scenes.entries()) {
  const part = path.join(work, `${device}-scene-${i}.mp4`);
  execFileSync("ffmpeg", [
    "-y", "-loglevel", "error",
    "-loop", "1", "-t", s.dur.toFixed(3), "-i", path.join(work, `${device}-bg-${i}.png`),
    // 처음부터 풀어 trim 으로 프레임 시각 그대로 자른다. 녹화가 가변 프레임이라 입력 앞 -ss 로 감으면 시각이
    // 0.6초쯤 밀려, 점검 장면 끝에 앱이 닫히며 홈 화면이 4프레임 비쳤다 (2026-10-12). 느리지만 정확하다.
    // fps 를 trim 앞에 둔다 — 화면이 멈춘 동안은 프레임이 없어서, 먼저 30fps 로 메워야 구간 끝이 비지 않는다.
    "-i", path.join(here, "raw", s.src),
    "-filter_complex",
    `[1:v]fps=30,trim=start=${s.from}:end=${s.to},setpts=(PTS-STARTPTS)/${s.speed},fps=30,scale=-2:${vh}:flags=lanczos,setsar=1[app];` +
    `[0:v]fps=30,format=yuv420p[bg];` +
    `[bg][app]overlay=x=(W-w)/2:y=${TOP}:shortest=1,format=yuv420p[v]`,
    "-map", "[v]", "-an", "-c:v", "libx264", "-preset", "slow", "-crf", "16", "-r", "30", part,
  ]);
  parts.push(part);
}

// ── 이어 붙이기 (녹이며) ─────────────────────────────────────
const inputs = parts.flatMap(p => ["-i", p]);
let filter = "", last = "[0:v]", offset = 0;
for (let i = 1; i < parts.length; i++) {
  offset += scenes[i - 1].dur - FADE;
  const label = i === parts.length - 1 ? "[v]" : `[x${i}]`;
  filter += `${last}[${i}:v]xfade=transition=fade:duration=${FADE}:offset=${offset.toFixed(3)}${label};`;
  last = label;
}
const file = path.join(out, profile.file);
execFileSync("ffmpeg", [
  "-y", "-loglevel", "error", ...inputs,
  // 애플: H.264, 30fps 이하. 소리는 없어도 되지만 무음 트랙을 넣으면 업로드가 덜 까다롭다.
  "-f", "lavfi", "-t", total.toFixed(3), "-i", "anullsrc=channel_layout=stereo:sample_rate=44100",
  ...(parts.length > 1 ? ["-filter_complex", filter.replace(/;$/, ""), "-map", "[v]"] : ["-map", "0:v"]),
  "-map", `${parts.length}:a`,
  "-c:v", "libx264", "-profile:v", "high", "-level", "4.0", "-pix_fmt", "yuv420p", "-r", "30", "-crf", "18",
  "-c:a", "aac", "-b:a", "128k", "-shortest", "-movflags", "+faststart", file,
]);
writeFileSync(path.join(out, `scenes-${device}.txt`), scenes.map(s => `${s.key}\t${s.dur.toFixed(2)}s\t${s.title}`).join("\n") + "\n");
console.log("완성:", file);
