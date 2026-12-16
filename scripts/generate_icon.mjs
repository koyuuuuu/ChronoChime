import fs from 'fs';
import path from 'path';
import { execFileSync } from 'child_process';

const SIZE = 1024;
const raw = Buffer.alloc(SIZE * SIZE * 4);
const cx = SIZE / 2;
const cy = SIZE / 2;

function setPixelBlend(x, y, r, g, b, a) {
  if (x < 0 || y < 0 || x >= SIZE || y >= SIZE || a <= 0) return;
  const idx = (y * SIZE + x) * 4;
  const alpha = Math.min(1, Math.max(0, a));
  const inv = 1 - alpha;
  raw[idx] = Math.round(r * alpha + raw[idx] * inv);
  raw[idx + 1] = Math.round(g * alpha + raw[idx + 1] * inv);
  raw[idx + 2] = Math.round(b * alpha + raw[idx + 2] * inv);
  raw[idx + 3] = 255;
}

function smoothstep(edge0, edge1, x) {
  const t = Math.max(0, Math.min(1, (x - edge0) / (edge1 - edge0)));
  return t * t * (3 - 2 * t);
}

function distToSegment(px, py, x1, y1, x2, y2) {
  const dx = x2 - x1;
  const dy = y2 - y1;
  const l2 = dx * dx + dy * dy;
  if (l2 === 0) return Math.hypot(px - x1, py - y1);
  let t = ((px - x1) * dx + (py - y1) * dy) / l2;
  t = Math.max(0, Math.min(1, t));
  return Math.hypot(px - (x1 + t * dx), py - (y1 + t * dy));
}

// Render sleek dark-gold analog clock icon
for (let y = 0; y < SIZE; y++) {
  for (let x = 0; x < SIZE; x++) {
    const dx = x - cx;
    const dy = y - cy;
    const dist = Math.hypot(dx, dy);

    // Rich midnight radial background
    const bgGrad = Math.min(1, dist / (SIZE * 0.72));
    const idx = (y * SIZE + x) * 4;
    raw[idx] = Math.round(18 + (1 - bgGrad) * 20);
    raw[idx + 1] = Math.round(22 + (1 - bgGrad) * 24);
    raw[idx + 2] = Math.round(36 + (1 - bgGrad) * 34);
    raw[idx + 3] = 255;

    // Subtle outer gold bezel ring
    const outerR = 395;
    const innerR = 368;
    if (dist <= outerR + 3 && dist >= innerR - 3) {
      const a1 = 1 - smoothstep(outerR - 1.5, outerR + 1.5, dist);
      const a2 = smoothstep(innerR - 1.5, innerR + 1.5, dist);
      const sheen = 0.75 + 0.25 * Math.cos(Math.atan2(dy, dx) + 0.8);
      setPixelBlend(x, y, 232 * sheen, 184 * sheen, 96 * sheen, a1 * a2);
    }

    // Inner dial face
    if (dist < innerR + 1) {
      const a = 1 - smoothstep(innerR - 1.5, innerR + 1.5, dist);
      const dialGrad = Math.min(1, dist / innerR);
      setPixelBlend(x, y, 16 + (1 - dialGrad) * 14, 19 + (1 - dialGrad) * 16, 29 + (1 - dialGrad) * 20, a);
    }
  }
}

function drawCapsule(x1, y1, x2, y2, radius, r, g, b, alpha = 1) {
  const minX = Math.max(0, Math.floor(Math.min(x1, x2) - radius - 3));
  const maxX = Math.min(SIZE - 1, Math.ceil(Math.max(x1, x2) + radius + 3));
  const minY = Math.max(0, Math.floor(Math.min(y1, y2) - radius - 3));
  const maxY = Math.min(SIZE - 1, Math.ceil(Math.max(y1, y2) + radius + 3));
  for (let y = minY; y <= maxY; y++) {
    for (let x = minX; x <= maxX; x++) {
      const d = distToSegment(x, y, x1, y1, x2, y2);
      if (d <= radius + 2) {
        const a = (1 - smoothstep(radius - 1.2, radius + 1.2, d)) * alpha;
        setPixelBlend(x, y, r, g, b, a);
      }
    }
  }
}

function drawCircle(cx0, cy0, radius, r, g, b, alpha = 1) {
  const minX = Math.max(0, Math.floor(cx0 - radius - 3));
  const maxX = Math.min(SIZE - 1, Math.ceil(cx0 + radius + 3));
  const minY = Math.max(0, Math.floor(cy0 - radius - 3));
  const maxY = Math.min(SIZE - 1, Math.ceil(cy0 + radius + 3));
  for (let y = minY; y <= maxY; y++) {
    for (let x = minX; x <= maxX; x++) {
      const d = Math.hypot(x - cx0, y - cy0);
      if (d <= radius + 2) {
        const a = (1 - smoothstep(radius - 1.2, radius + 1.2, d)) * alpha;
        setPixelBlend(x, y, r, g, b, a);
      }
    }
  }
}

// 12 Hour ticks
for (let i = 0; i < 12; i++) {
  const ang = (i / 12) * Math.PI * 2 - Math.PI / 2;
  const major = i % 3 === 0;
  const r1 = major ? 288 : 310;
  const r2 = 342;
  drawCapsule(
    cx + Math.cos(ang) * r1, cy + Math.sin(ang) * r1,
    cx + Math.cos(ang) * r2, cy + Math.sin(ang) * r2,
    major ? 10 : 5.5,
    major ? 245 : 195, major ? 210 : 198, major ? 130 : 210,
    major ? 0.96 : 0.72
  );
}

// Alarm indicator hand (7:00)
{
  const ang = (7 / 12) * Math.PI * 2 - Math.PI / 2;
  drawCapsule(cx, cy, cx + Math.cos(ang) * 210, cy + Math.sin(ang) * 210, 6, 255, 168, 64, 0.85);
}

// Hour hand (10:10 classic watch pose)
{
  const ang = ((10 + 10 / 60) / 12) * Math.PI * 2 - Math.PI / 2;
  drawCapsule(cx - Math.cos(ang) * 35, cy - Math.sin(ang) * 35, cx + Math.cos(ang) * 195, cy + Math.sin(ang) * 195, 16, 248, 249, 252, 1.0);
}

// Minute hand (10:10)
{
  const ang = (10 / 60) * Math.PI * 2 - Math.PI / 2;
  drawCapsule(cx - Math.cos(ang) * 45, cy - Math.sin(ang) * 45, cx + Math.cos(ang) * 285, cy + Math.sin(ang) * 285, 11.5, 240, 244, 250, 1.0);
}

// Crimson sweep second hand
{
  const ang = (36 / 60) * Math.PI * 2 - Math.PI / 2;
  drawCapsule(cx - Math.cos(ang) * 75, cy - Math.sin(ang) * 75, cx + Math.cos(ang) * 310, cy + Math.sin(ang) * 310, 5, 242, 84, 78, 1.0);
}

// Center pivot cap
drawCircle(cx, cy, 24, 232, 184, 96, 1.0);
drawCircle(cx, cy, 11, 20, 24, 34, 1.0);

const outDir = path.resolve('ChronoChime/Resources/Assets.xcassets/AppIcon.appiconset');
fs.mkdirSync(outDir, { recursive: true });
const rawPath = path.resolve('scripts/.tmp_icon.rgba');
const pngPath = path.join(outDir, 'AppIcon.png');
fs.writeFileSync(rawPath, raw);

execFileSync('ffmpeg', [
  '-y', '-loglevel', 'error',
  '-f', 'rawvideo',
  '-pixel_format', 'rgba',
  '-video_size', `${SIZE}x${SIZE}`,
  '-i', rawPath,
  pngPath
]);

fs.rmSync(rawPath, { force: true });
console.log('Generated AppIcon.png (1024x1024)');
