import fs from 'fs';
import path from 'path';
import { execFileSync } from 'child_process';

const SAMPLE_RATE = 44100;
const OUT_DIR = path.resolve('ChronoChime/Resources/Sounds');
const TMP_DIR = path.resolve('scripts/.tmp_wav');

fs.mkdirSync(OUT_DIR, { recursive: true });
fs.mkdirSync(TMP_DIR, { recursive: true });

// Utility math & synthesis helpers
const TAU = Math.PI * 2;

function clamp(v, min = -1, max = 1) {
  return Math.max(min, Math.min(max, v));
}

function midiToFreq(midi) {
  return 440 * Math.pow(2, (midi - 69) / 12);
}

// Deterministic PRNG so generated noise/birds are reproducible
function createRng(seed = 12345) {
  let s = seed >>> 0;
  return () => {
    s = (s * 1664525 + 1013904223) >>> 0;
    return s / 0xffffffff;
  };
}

function writeWav(filePath, samples, sampleRate = SAMPLE_RATE) {
  const numSamples = samples.length;
  const buffer = Buffer.alloc(44 + numSamples * 2);
  buffer.write('RIFF', 0);
  buffer.writeUInt32LE(36 + numSamples * 2, 4);
  buffer.write('WAVE', 8);
  buffer.write('fmt ', 12);
  buffer.writeUInt32LE(16, 16);
  buffer.writeUInt16LE(1, 20); // PCM
  buffer.writeUInt16LE(1, 22); // Mono
  buffer.writeUInt32LE(sampleRate, 24);
  buffer.writeUInt32LE(sampleRate * 2, 28);
  buffer.writeUInt16LE(2, 32);
  buffer.writeUInt16LE(16, 34);
  buffer.write('data', 36);
  buffer.writeUInt32LE(numSamples * 2, 40);

  for (let i = 0; i < numSamples; i++) {
    const s = clamp(samples[i], -1, 1);
    buffer.writeInt16LE(Math.round(s * 32767), 44 + i * 2);
  }
  fs.writeFileSync(filePath, buffer);
}

function normalize(samples, peak = 0.88) {
  let maxVal = 0;
  for (let i = 0; i < samples.length; i++) {
    const a = Math.abs(samples[i]);
    if (a > maxVal) maxVal = a;
  }
  if (maxVal < 1e-6) return samples;
  const gain = peak / maxVal;
  for (let i = 0; i < samples.length; i++) {
    samples[i] *= gain;
  }
  return samples;
}

function applyLoopFades(samples, fadeSec = 0.02) {
  const n = Math.min(Math.floor(fadeSec * SAMPLE_RATE), Math.floor(samples.length / 4));
  for (let i = 0; i < n; i++) {
    const g = i / n;
    samples[i] *= g;
    samples[samples.length - 1 - i] *= g;
  }
  return samples;
}

function addBellHit(buf, startSec, baseFreq, amp, decaySec, partials = [1, 2.0, 2.76, 4.07, 5.43]) {
  const start = Math.floor(startSec * SAMPLE_RATE);
  const len = Math.floor(Math.min(decaySec * 4.5, 4.0) * SAMPLE_RATE);
  for (let i = 0; i < len && start + i < buf.length; i++) {
    const t = i / SAMPLE_RATE;
    const attack = t < 0.003 ? t / 0.003 : 1.0;
    let v = 0;
    for (let p = 0; p < partials.length; p++) {
      const ratio = partials[p];
      const pDecay = decaySec / (1 + p * 0.45);
      const pAmp = 1 / (1 + p * 0.7);
      v += Math.sin(TAU * baseFreq * ratio * t) * Math.exp(-t / pDecay) * pAmp;
    }
    buf[start + i] += v * attack * amp;
  }
}

function addToneNote(buf, startSec, durSec, freq, amp, type = 'sine', attack = 0.01, release = 0.08) {
  const start = Math.floor(startSec * SAMPLE_RATE);
  const len = Math.floor(durSec * SAMPLE_RATE);
  for (let i = 0; i < len && start + i < buf.length; i++) {
    const t = i / SAMPLE_RATE;
    let env = 1.0;
    if (t < attack) env = t / attack;
    else if (t > durSec - release) env = Math.max(0, (durSec - t) / release);
    const phase = TAU * freq * t;
    let osc = 0;
    if (type === 'sine') {
      osc = Math.sin(phase);
    } else if (type === 'square') {
      osc = Math.sin(phase) >= 0 ? 1 : -1;
    } else if (type === 'triangle') {
      osc = (2 / Math.PI) * Math.asin(Math.sin(phase));
    } else if (type === 'saw') {
      osc = 2 * ((freq * t) % 1) - 1;
    } else if (type === 'piano') {
      const dec = Math.exp(-t * 2.8);
      osc = (Math.sin(phase) + 0.45 * Math.sin(2 * phase) + 0.2 * Math.sin(3 * phase) + 0.08 * Math.sin(4 * phase)) * dec;
    } else if (type === 'marimba') {
      const dec = Math.exp(-t * 5.2);
      osc = (Math.sin(phase) + 0.28 * Math.sin(4 * phase) * Math.exp(-t * 14)) * dec;
    } else if (type === 'epiano') {
      const dec = Math.exp(-t * 1.9);
      const tine = Math.sin(7 * phase) * Math.exp(-t * 16) * 0.25;
      osc = (Math.sin(phase) + 0.3 * Math.sin(2 * phase) + tine) * dec;
    } else if (type === 'harp') {
      const dec = Math.exp(-t * 2.4);
      osc = (Math.sin(phase) + 0.5 * Math.sin(2 * phase) * Math.exp(-t * 3) + 0.22 * Math.sin(3 * phase) * Math.exp(-t * 6)) * dec;
    } else if (type === 'brass') {
      osc = Math.sin(phase) + 0.6 * Math.sin(2 * phase) + 0.4 * Math.sin(3 * phase) + 0.25 * Math.sin(4 * phase) + 0.15 * Math.sin(5 * phase);
    } else if (type === 'musicbox') {
      const dec = Math.exp(-t * 4.5);
      osc = (Math.sin(phase) + 0.35 * Math.sin(2.98 * phase) * Math.exp(-t * 9) + 0.12 * Math.sin(5.9 * phase) * Math.exp(-t * 18)) * dec;
    }
    buf[start + i] += osc * env * amp;
  }
}

function addMelody(buf, notes, stepSec, type, amp = 0.5, noteDurRatio = 0.9) {
  notes.forEach((n, idx) => {
    if (n === null || n === undefined) return;
    if (Array.isArray(n)) {
      n.forEach(m => addToneNote(buf, idx * stepSec, stepSec * noteDurRatio, midiToFreq(m), amp / n.length, type));
    } else {
      addToneNote(buf, idx * stepSec, stepSec * noteDurRatio, midiToFreq(n), amp, type);
    }
  });
}

function createBuf(seconds) {
  return new Float64Array(Math.floor(seconds * SAMPLE_RATE));
}

// Simple low-pass filter for warm pads / ocean / rain
function lowPass(buf, cutoffHz) {
  const rc = 1 / (TAU * cutoffHz);
  const dt = 1 / SAMPLE_RATE;
  const alpha = dt / (rc + dt);
  let y = 0;
  for (let i = 0; i < buf.length; i++) {
    y = y + alpha * (buf[i] - y);
    buf[i] = y;
  }
  return buf;
}

// Simple comb reverb
function addReverb(buf, delaySec = 0.085, feedback = 0.35) {
  const d = Math.floor(delaySec * SAMPLE_RATE);
  for (let i = d; i < buf.length; i++) {
    buf[i] += buf[i - d] * feedback;
  }
  return buf;
}

// 40 Distinct Built-In Alarm Sounds across 6 categories
const SOUND_SPECS = [
  // === 1. 定番・確実に起きる (classic) ===
  {
    id: 'builtin_twin_bell',
    name: 'クラシック・ツインベル',
    category: 'classic',
    intensity: 5,
    description: '昔ながらの金属ベルが激しく鳴り響く定番目覚まし音',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      for (let burst = 0; burst < 2; burst++) {
        const base = burst * 2.0;
        for (let h = 0; h < 22; h++) {
          const t = base + h * 0.055;
          addBellHit(buf, t, 1480 + (h % 2) * 85, 0.35, 0.18, [1, 2.13, 3.41, 4.92]);
        }
      }
      return buf;
    }
  },
  {
    id: 'builtin_digital_pipipi',
    name: 'デジタル・ピピピピ',
    category: 'classic',
    intensity: 5,
    description: 'キレのある電子目覚まし時計の4連ビープ',
    duration: 2.0,
    synth: () => {
      const buf = createBuf(2.0);
      for (let i = 0; i < 4; i++) {
        addToneNote(buf, 0.08 + i * 0.13, 0.075, 2950, 0.65, 'square', 0.003, 0.008);
        addToneNote(buf, 0.08 + i * 0.13, 0.075, 2950, 0.35, 'sine', 0.003, 0.008);
      }
      for (let i = 0; i < 4; i++) {
        addToneNote(buf, 1.08 + i * 0.13, 0.075, 2950, 0.65, 'square', 0.003, 0.008);
      }
      return buf;
    }
  },
  {
    id: 'builtin_radar_pulse',
    name: 'レーダー・パルス',
    category: 'classic',
    intensity: 4,
    description: 'スマホ標準風の聞き慣れたレーダー系アラーム',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      const pattern = [0, 0.18, 0.36, 0.72, 0.9, 1.08, 1.6, 1.78, 1.96, 2.32, 2.5, 2.68];
      for (const t of pattern) {
        addToneNote(buf, t, 0.12, 1320, 0.5, 'triangle', 0.005, 0.02);
        addToneNote(buf, t, 0.12, 2640, 0.25, 'sine', 0.005, 0.02);
      }
      return addReverb(buf, 0.07, 0.22);
    }
  },
  {
    id: 'builtin_school_chime',
    name: 'キンコンカンコン',
    category: 'classic',
    intensity: 3,
    description: 'ウェストミンスターの鐘（学校のチャイム）',
    duration: 6.4,
    synth: () => {
      const buf = createBuf(6.4);
      const notes = [69, 65, 67, 60, null, 60, 67, 69, 65];
      notes.forEach((m, i) => {
        if (m) addBellHit(buf, 0.1 + i * 0.68, midiToFreq(m), 0.7, 0.85, [1, 2.0, 3.01, 4.2]);
      });
      return addReverb(buf, 0.11, 0.3);
    }
  },
  {
    id: 'builtin_buzzer_heavy',
    name: '強力ブザー',
    category: 'classic',
    intensity: 5,
    description: '二度寝を許さない重厚なアラートブザー',
    duration: 2.4,
    synth: () => {
      const buf = createBuf(2.4);
      for (let b = 0; b < 3; b++) {
        const s = 0.05 + b * 0.8;
        addToneNote(buf, s, 0.5, 440, 0.5, 'saw', 0.005, 0.015);
        addToneNote(buf, s, 0.5, 466.16, 0.45, 'square', 0.005, 0.015);
        addToneNote(buf, s, 0.5, 880, 0.3, 'saw', 0.005, 0.015);
      }
      return buf;
    }
  },
  {
    id: 'builtin_rail_crossing',
    name: 'カンカン・リズム',
    category: 'classic',
    intensity: 4,
    description: '規則正しい金属音のリズムで強制覚醒',
    duration: 3.0,
    synth: () => {
      const buf = createBuf(3.0);
      for (let i = 0; i < 6; i++) {
        addBellHit(buf, i * 0.5, 760, 0.65, 0.35, [1, 1.51, 2.42, 3.8]);
        addBellHit(buf, i * 0.5, 810, 0.5, 0.32, [1, 1.49, 2.38]);
      }
      return buf;
    }
  },
  {
    id: 'builtin_classic_desk_bell',
    name: 'レトロ卓上ベル',
    category: 'classic',
    intensity: 4,
    description: '澄んだ高音が響くホテル・卓上呼び鈴風',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      [0.1, 0.45, 1.4, 1.75, 2.1].forEach(t => {
        addBellHit(buf, t, 1760, 0.6, 0.9, [1, 2.02, 2.95, 4.12]);
      });
      return buf;
    }
  },
  {
    id: 'builtin_rapid_beeper',
    name: 'ハイスピード・アラート',
    category: 'classic',
    intensity: 5,
    description: '徐々にピッチが上がる緊急電子ビープ',
    duration: 2.4,
    synth: () => {
      const buf = createBuf(2.4);
      const freqs = [1800, 2100, 2400, 2800, 1800, 2100, 2400, 2800, 3200, 3200, 3200, 3200];
      freqs.forEach((f, i) => {
        addToneNote(buf, i * 0.19, 0.11, f, 0.6, 'square', 0.002, 0.006);
      });
      return buf;
    }
  },

  // === 2. 優しい・心地よい目覚め (gentle) ===
  {
    id: 'builtin_morning_marimba',
    name: 'マリンバの朝',
    category: 'gentle',
    intensity: 2,
    description: '木のぬくもりを感じる軽やかなマリンバフレーズ',
    duration: 4.8,
    synth: () => {
      const buf = createBuf(4.8);
      const notes = [60, 64, 67, 72, 67, 64, 62, 67, 71, 74, 71, 67, 64, 69, 72, 76];
      addMelody(buf, notes, 0.28, 'marimba', 0.85, 1.2);
      return addReverb(buf, 0.09, 0.28);
    }
  },
  {
    id: 'builtin_dew_musicbox',
    name: '朝露オルゴール',
    category: 'gentle',
    intensity: 2,
    description: 'キラキラと繊細に響くオルゴールの旋律',
    duration: 6.0,
    synth: () => {
      const buf = createBuf(6.0);
      const notes = [76, 79, 84, 83, 79, 76, 74, 79, 83, 81, 77, 74, 72, 76, 79, 84];
      addMelody(buf, notes, 0.35, 'musicbox', 0.8, 1.6);
      return addReverb(buf, 0.12, 0.35);
    }
  },
  {
    id: 'builtin_harp_sunrise',
    name: 'ハープ・アルペジオ',
    category: 'gentle',
    intensity: 2,
    description: '優雅なハープの上昇アルペジオ',
    duration: 5.2,
    synth: () => {
      const buf = createBuf(5.2);
      const notes = [60, 64, 67, 71, 74, 76, 79, 83, 79, 76, 74, 71, 67, 64, 67, 72];
      addMelody(buf, notes, 0.3, 'harp', 0.8, 2.2);
      return addReverb(buf, 0.14, 0.38);
    }
  },
  {
    id: 'builtin_warm_piano',
    name: '温かなモーニングピアノ',
    category: 'gentle',
    intensity: 2,
    description: '柔らかなメジャーセブンスのピアノコード',
    duration: 6.4,
    synth: () => {
      const buf = createBuf(6.4);
      const chords = [
        [60, 64, 67, 71], [62, 65, 69, 72], [64, 67, 71, 74], [60, 64, 67, 72]
      ];
      chords.forEach((c, idx) => {
        c.forEach((m, j) => {
          addToneNote(buf, idx * 1.55 + j * 0.09, 1.5, midiToFreq(m), 0.25, 'piano', 0.015, 0.25);
        });
      });
      return addReverb(buf, 0.13, 0.35);
    }
  },
  {
    id: 'builtin_japanese_fuurin',
    name: '夏の風鈴',
    category: 'gentle',
    intensity: 2,
    description: '涼しげなガラス風鈴の余韻',
    duration: 5.6,
    synth: () => {
      const buf = createBuf(5.6);
      const hits = [
        [0.2, 2349], [0.55, 2637], [1.4, 2349], [1.65, 3136],
        [2.6, 2637], [3.1, 2349], [3.35, 2793], [4.3, 3136]
      ];
      hits.forEach(([t, f]) => {
        addBellHit(buf, t, f, 0.45, 1.1, [1, 2.71, 4.19]);
      });
      return addReverb(buf, 0.1, 0.3);
    }
  },
  {
    id: 'builtin_sunrise_pad',
    name: 'サンライズ・パッド',
    category: 'gentle',
    intensity: 1,
    description: '朝日が昇るようにゆっくり広がるアンビエント和音',
    duration: 6.4,
    synth: () => {
      const buf = createBuf(6.4);
      const freqs = [261.63, 329.63, 392.0, 493.88, 587.33];
      for (let i = 0; i < buf.length; i++) {
        const t = i / SAMPLE_RATE;
        const swell = Math.sin(Math.PI * (t / 6.4));
        let v = 0;
        for (let k = 0; k < freqs.length; k++) {
          v += Math.sin(TAU * freqs[k] * t + 0.3 * Math.sin(TAU * 0.4 * t)) * (0.22 / (1 + k * 0.25));
        }
        buf[i] = v * swell;
      }
      return buf;
    }
  },
  {
    id: 'builtin_wood_waltz',
    name: '木琴ワルツ',
    category: 'gentle',
    intensity: 3,
    description: '三拍子で弾む可愛らしい木琴のメロディ',
    duration: 4.8,
    synth: () => {
      const buf = createBuf(4.8);
      const notes = [67, 72, 76, 74, 71, 67, 69, 72, 76, 79, 76, 72, 69, 74, 71, 72];
      addMelody(buf, notes, 0.29, 'marimba', 0.85, 0.85);
      return addReverb(buf, 0.08, 0.25);
    }
  },
  {
    id: 'builtin_crystal_chime',
    name: 'クリスタル・チャイム',
    category: 'gentle',
    intensity: 3,
    description: '透明感あふれる高音ベルのハーモニー',
    duration: 4.8,
    synth: () => {
      const buf = createBuf(4.8);
      const notes = [72, 76, 79, 84, 79, 76, 74, 79, 83, 86];
      notes.forEach((m, i) => {
        addBellHit(buf, 0.1 + i * 0.44, midiToFreq(m), 0.45, 0.9, [1, 2.0, 3.0]);
      });
      return addReverb(buf, 0.12, 0.35);
    }
  },

  // === 3. 自然・ヒーリング (nature) ===
  {
    id: 'builtin_morning_birds',
    name: '朝のさえずり',
    category: 'nature',
    intensity: 2,
    description: '澄んだ朝に小鳥たちが歌う爽やかな目覚め',
    duration: 5.5,
    synth: () => {
      const buf = createBuf(5.5);
      const chirps = [
        [0.2, 2600, 3800, 0.14], [0.42, 3400, 2900, 0.12], [0.65, 2900, 4100, 0.16],
        [1.5, 3100, 4300, 0.12], [1.68, 3200, 4400, 0.13], [1.9, 3900, 2800, 0.18],
        [2.9, 2500, 3600, 0.15], [3.15, 3600, 4600, 0.14], [3.4, 4200, 3100, 0.15],
        [4.2, 2800, 4000, 0.12], [4.4, 3000, 4200, 0.14], [4.65, 3800, 3200, 0.16]
      ];
      for (const [startSec, f1, f2, dur] of chirps) {
        const start = Math.floor(startSec * SAMPLE_RATE);
        const len = Math.floor(dur * SAMPLE_RATE);
        let phase = 0;
        for (let i = 0; i < len && start + i < buf.length; i++) {
          const p = i / len;
          const env = Math.sin(Math.PI * p);
          const vibrato = Math.sin(TAU * 38 * (i / SAMPLE_RATE)) * 120;
          const freq = f1 + (f2 - f1) * p + vibrato;
          phase += (TAU * freq) / SAMPLE_RATE;
          buf[start + i] += Math.sin(phase) * env * 0.65;
        }
      }
      return addReverb(buf, 0.14, 0.35);
    }
  },
  {
    id: 'builtin_forest_chorus',
    name: '森の鳥とチャイム',
    category: 'nature',
    intensity: 2,
    description: '森のさえずりに優しいベルを重ねたヒーリング音',
    duration: 5.6,
    synth: () => {
      const buf = createBuf(5.6);
      [60, 67, 72, 76].forEach((m, idx) => {
        addBellHit(buf, idx * 1.35 + 0.1, midiToFreq(m), 0.35, 1.3, [1, 2.0]);
      });
      const chirps = [[0.5, 2900, 4100, 0.13], [0.72, 3300, 4500, 0.11], [2.1, 3500, 2700, 0.16], [3.6, 2800, 3900, 0.14], [3.85, 3200, 4400, 0.12]];
      for (const [s, f1, f2, dur] of chirps) {
        const st = Math.floor(s * SAMPLE_RATE);
        const len = Math.floor(dur * SAMPLE_RATE);
        let ph = 0;
        for (let i = 0; i < len && st + i < buf.length; i++) {
          const p = i / len;
          ph += (TAU * (f1 + (f2 - f1) * p)) / SAMPLE_RATE;
          buf[st + i] += Math.sin(ph) * Math.sin(Math.PI * p) * 0.45;
        }
      }
      return addReverb(buf, 0.15, 0.38);
    }
  },
  {
    id: 'builtin_ocean_waves',
    name: 'さざ波と朝ベル',
    category: 'nature',
    intensity: 2,
    description: '穏やかな波音に心地よいベルが響く海辺の朝',
    duration: 6.4,
    synth: () => {
      const buf = createBuf(6.4);
      const rng = createRng(777);
      for (let i = 0; i < buf.length; i++) {
        const t = i / SAMPLE_RATE;
        const wave = 0.25 + 0.75 * Math.pow(0.5 + 0.5 * Math.sin(TAU * (t / 3.2) - Math.PI / 2), 2);
        buf[i] = (rng() * 2 - 1) * wave * 0.55;
      }
      lowPass(buf, 520);
      addBellHit(buf, 0.8, 523.25, 0.35, 1.6, [1, 2.0, 3.0]);
      addBellHit(buf, 4.0, 659.25, 0.35, 1.6, [1, 2.0, 3.0]);
      return buf;
    }
  },
  {
    id: 'builtin_temple_bell',
    name: '静寂の梵鐘（お寺の鐘）',
    category: 'nature',
    intensity: 3,
    description: '深く荘厳な和の鐘の響き',
    duration: 6.0,
    synth: () => {
      const buf = createBuf(6.0);
      addBellHit(buf, 0.15, 146.83, 0.85, 2.6, [1, 2.01, 2.75, 3.92, 5.15]);
      addBellHit(buf, 3.15, 146.83, 0.75, 2.4, [1, 2.01, 2.75, 3.92]);
      return buf;
    }
  },
  {
    id: 'builtin_rain_chimes',
    name: '雨音とハープ',
    category: 'nature',
    intensity: 2,
    description: 'しとしと降る雨にハープの雫が落ちる癒やし音',
    duration: 6.0,
    synth: () => {
      const buf = createBuf(6.0);
      const rng = createRng(991);
      for (let i = 0; i < buf.length; i++) {
        buf[i] = (rng() * 2 - 1) * 0.18;
      }
      lowPass(buf, 1100);
      [69, 72, 76, 79, 81, 76, 72, 74].forEach((m, i) => {
        addToneNote(buf, 0.25 + i * 0.7, 1.2, midiToFreq(m), 0.38, 'harp', 0.01, 0.2);
      });
      return addReverb(buf, 0.12, 0.3);
    }
  },
  {
    id: 'builtin_singing_bowl',
    name: 'シンギングボウル',
    category: 'nature',
    intensity: 2,
    description: '瞑想的な倍音が揺らぐチベタンボウル',
    duration: 6.0,
    synth: () => {
      const buf = createBuf(6.0);
      for (let i = 0; i < buf.length; i++) {
        const t = i / SAMPLE_RATE;
        const beat = 0.75 + 0.25 * Math.sin(TAU * 3.2 * t);
        const env = Math.sin(Math.PI * (t / 6.0));
        buf[i] = (Math.sin(TAU * 256 * t) + 0.55 * Math.sin(TAU * 518 * t) + 0.25 * Math.sin(TAU * 775 * t)) * beat * env * 0.4;
      }
      addBellHit(buf, 0.1, 256, 0.45, 2.4, [1, 2.02, 3.03]);
      return buf;
    }
  },

  // === 4. メロディ・音楽 (melody) ===
  {
    id: 'builtin_8bit_adventure',
    name: '8bit 冒険の朝',
    category: 'melody',
    intensity: 4,
    description: 'レトロゲーム風のワクワクするチップチューン',
    duration: 4.8,
    synth: () => {
      const buf = createBuf(4.8);
      const lead = [72, 76, 79, 84, 79, 76, 74, 77, 81, 86, 83, 79, 76, 79, 84, 88];
      const bass = [48, 48, 55, 55, 50, 50, 55, 55, 53, 53, 55, 55, 48, 52, 55, 60];
      addMelody(buf, lead, 0.28, 'square', 0.38, 0.72);
      addMelody(buf, bass, 0.28, 'triangle', 0.42, 0.85);
      return buf;
    }
  },
  {
    id: 'builtin_chiptune_levelup',
    name: 'レベルアップ・ファンファーレ',
    category: 'melody',
    intensity: 4,
    description: '朝イチからテンションが上がるゲーム風ファンファーレ',
    duration: 3.6,
    synth: () => {
      const buf = createBuf(3.6);
      const seq = [
        [0.0, 0.14, 72], [0.16, 0.14, 76], [0.32, 0.14, 79], [0.48, 0.45, 84],
        [1.1, 0.14, 74], [1.26, 0.14, 78], [1.42, 0.14, 81], [1.58, 0.45, 86],
        [2.2, 0.14, 76], [2.36, 0.14, 79], [2.52, 0.14, 83], [2.68, 0.75, 88]
      ];
      seq.forEach(([s, d, m]) => {
        addToneNote(buf, s, d, midiToFreq(m), 0.45, 'square', 0.005, 0.03);
        addToneNote(buf, s, d, midiToFreq(m - 12), 0.35, 'triangle', 0.005, 0.03);
      });
      return buf;
    }
  },
  {
    id: 'builtin_lofi_epiano',
    name: 'ローファイ・エレピ',
    category: 'melody',
    intensity: 2,
    description: 'おしゃれなカフェの朝のようなエレクトリックピアノ',
    duration: 6.4,
    synth: () => {
      const buf = createBuf(6.4);
      const chords = [
        [62, 65, 69, 72], [67, 71, 74, 77], [60, 64, 67, 71], [57, 60, 64, 67]
      ];
      chords.forEach((ch, idx) => {
        ch.forEach((m, j) => {
          addToneNote(buf, idx * 1.55 + j * 0.06, 1.4, midiToFreq(m), 0.25, 'epiano', 0.01, 0.2);
        });
      });
      return addReverb(buf, 0.11, 0.3);
    }
  },
  {
    id: 'builtin_upbeat_synth',
    name: 'アップビート・ポップ',
    category: 'melody',
    intensity: 4,
    description: '軽快なシンセポップでシャキッと起床',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      const notes = [69, 73, 76, 81, 76, 73, 71, 74, 78, 83, 78, 74, 76, 80, 83, 88];
      addMelody(buf, notes, 0.24, 'triangle', 0.5, 0.7);
      addMelody(buf, notes.map(n => n - 12), 0.24, 'saw', 0.2, 0.5);
      return addReverb(buf, 0.08, 0.24);
    }
  },
  {
    id: 'builtin_jazz_vibes',
    name: 'ジャズ・ビブラフォン',
    category: 'melody',
    intensity: 3,
    description: '心地よいスウィング感のビブラフォンコード',
    duration: 5.6,
    synth: () => {
      const buf = createBuf(5.6);
      const notes = [[65, 69, 72, 76], [64, 68, 71, 74], [62, 65, 69, 72], [67, 71, 74, 79]];
      notes.forEach((ch, idx) => {
        ch.forEach((m, j) => {
          addToneNote(buf, idx * 1.35 + j * 0.1, 1.25, midiToFreq(m), 0.28, 'sine', 0.01, 0.25);
        });
      });
      // Add subtle tremolo characteristic of vibraphone
      for (let i = 0; i < buf.length; i++) {
        buf[i] *= 0.82 + 0.18 * Math.sin(TAU * 5.5 * (i / SAMPLE_RATE));
      }
      return addReverb(buf, 0.1, 0.3);
    }
  },
  {
    id: 'builtin_tropical_steel',
    name: 'トロピカル・スチールパン',
    category: 'melody',
    intensity: 3,
    description: '南国リゾート気分の明るいスチールパン',
    duration: 4.4,
    synth: () => {
      const buf = createBuf(4.4);
      const notes = [72, 76, 79, 76, 81, 79, 76, 74, 72, 74, 76, 79, 84, 79, 76, 72];
      notes.forEach((m, i) => {
        addBellHit(buf, i * 0.26, midiToFreq(m), 0.5, 0.32, [1, 2.0, 3.01]);
      });
      return addReverb(buf, 0.08, 0.25);
    }
  },
  {
    id: 'builtin_royal_fanfare',
    name: 'ロイヤル・ファンファーレ',
    category: 'melody',
    intensity: 4,
    description: '堂々としたブラス風の目覚ましファンファーレ',
    duration: 4.4,
    synth: () => {
      const buf = createBuf(4.4);
      const seq = [
        [0.1, 0.22, 60], [0.35, 0.22, 67], [0.6, 0.22, 67], [0.88, 0.75, 72],
        [1.9, 0.22, 64], [2.15, 0.22, 67], [2.4, 0.22, 72], [2.7, 1.2, 76]
      ];
      seq.forEach(([s, d, m]) => {
        addToneNote(buf, s, d, midiToFreq(m), 0.35, 'brass', 0.03, 0.08);
        addToneNote(buf, s, d, midiToFreq(m - 12), 0.22, 'brass', 0.03, 0.08);
      });
      return addReverb(buf, 0.11, 0.32);
    }
  },
  {
    id: 'builtin_carillon_tower',
    name: '時計台のカリヨン',
    category: 'melody',
    intensity: 3,
    description: 'ヨーロッパの広場に響く時計台の組鐘',
    duration: 6.0,
    synth: () => {
      const buf = createBuf(6.0);
      const notes = [72, 74, 76, 79, 76, 74, 72, 67, 69, 71, 72, 76, 79, 84];
      notes.forEach((m, i) => {
        addBellHit(buf, 0.1 + i * 0.4, midiToFreq(m), 0.52, 0.9, [1, 2.0, 2.98, 4.02]);
      });
      return addReverb(buf, 0.14, 0.35);
    }
  },

  // === 5. モダン・エレクトロ (modern) ===
  {
    id: 'builtin_electro_pulse',
    name: 'エレクトロ・パルス',
    category: 'modern',
    intensity: 4,
    description: '近未来的なリズミカル・シンセパルス',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      const notes = [64, 71, 76, 71, 67, 74, 79, 74, 69, 76, 81, 76, 71, 78, 83, 78];
      addMelody(buf, notes, 0.19, 'saw', 0.32, 0.55);
      addMelody(buf, notes, 0.19, 'sine', 0.4, 0.65);
      return addReverb(buf, 0.09, 0.28);
    }
  },
  {
    id: 'builtin_future_alert',
    name: 'フューチャー・アラート',
    category: 'modern',
    intensity: 4,
    description: 'SF映画のコックピット風スマートアラート',
    duration: 3.0,
    synth: () => {
      const buf = createBuf(3.0);
      for (let k = 0; k < 3; k++) {
        const b = k * 1.0;
        addToneNote(buf, b + 0.05, 0.12, 880, 0.5, 'sine', 0.005, 0.02);
        addToneNote(buf, b + 0.2, 0.12, 1318.5, 0.55, 'sine', 0.005, 0.02);
        addToneNote(buf, b + 0.35, 0.25, 1760, 0.6, 'triangle', 0.005, 0.05);
      }
      return addReverb(buf, 0.08, 0.26);
    }
  },
  {
    id: 'builtin_deep_bass_wake',
    name: 'ディープベース・ウェイク',
    category: 'modern',
    intensity: 4,
    description: '重低音とシャープなハイハット風クリックのビート',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      const rng = createRng(404);
      for (let b = 0; b < 8; b++) {
        const st = Math.floor(b * 0.4 * SAMPLE_RATE);
        // Kick
        for (let i = 0; i < 9000 && st + i < buf.length; i++) {
          const t = i / SAMPLE_RATE;
          const f = 140 * Math.exp(-t * 22) + 48;
          buf[st + i] += Math.sin(TAU * f * t) * Math.exp(-t * 11) * 0.75;
        }
        // Synth stab on offbeats
        if (b % 2 === 1) {
          addToneNote(buf, b * 0.4, 0.18, 523.25, 0.38, 'saw', 0.005, 0.05);
          addToneNote(buf, b * 0.4, 0.18, 659.25, 0.32, 'saw', 0.005, 0.05);
        }
        // Hi-hat tick
        const hst = Math.floor((b * 0.4 + 0.2) * SAMPLE_RATE);
        for (let i = 0; i < 1800 && hst + i < buf.length; i++) {
          buf[hst + i] += (rng() * 2 - 1) * Math.exp(-(i / SAMPLE_RATE) * 45) * 0.28;
        }
      }
      return buf;
    }
  },
  {
    id: 'builtin_cyber_arpeggio',
    name: 'サイバー・アルペジオ',
    category: 'modern',
    intensity: 3,
    description: 'ネオン時計に映える輝くシンセアルペジオ',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      const notes = [60, 67, 72, 79, 84, 79, 72, 67, 62, 69, 74, 81, 86, 81, 74, 69];
      addMelody(buf, notes, 0.24, 'triangle', 0.55, 0.9);
      addMelody(buf, notes.map(n => n + 12), 0.24, 'sine', 0.22, 0.6);
      return addReverb(buf, 0.1, 0.35);
    }
  },
  {
    id: 'builtin_sonar_ping',
    name: 'ソナー・ピング',
    category: 'modern',
    intensity: 3,
    description: '潜水艦のソナーのように澄んで遠くまで届く音',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      [0.2, 2.2].forEach(s => {
        addBellHit(buf, s, 1244.5, 0.75, 1.2, [1, 2.0]);
      });
      return addReverb(buf, 0.16, 0.42);
    }
  },
  {
    id: 'builtin_minimal_drop',
    name: 'ミニマル・ドロップ',
    category: 'modern',
    intensity: 2,
    description: '水滴のようなモダン・ミニマルなトーン',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      const hits = [0.2, 0.65, 1.1, 1.85, 2.3, 2.75, 3.3];
      const freqs = [784, 987.77, 1174.66, 1318.5, 1174.66, 987.77, 1567.98];
      hits.forEach((s, idx) => {
        const st = Math.floor(s * SAMPLE_RATE);
        const len = Math.floor(0.28 * SAMPLE_RATE);
        let ph = 0;
        for (let i = 0; i < len && st + i < buf.length; i++) {
          const t = i / SAMPLE_RATE;
          const f = freqs[idx] * (1 + 0.15 * Math.exp(-t * 25));
          ph += (TAU * f) / SAMPLE_RATE;
          buf[st + i] += Math.sin(ph) * Math.exp(-t * 10) * 0.65;
        }
      });
      return addReverb(buf, 0.11, 0.32);
    }
  },

  // === 6. 強力・緊急・ユニーク (intense) ===
  {
    id: 'builtin_emergency_siren',
    name: 'エマージェンシー・サイレン',
    category: 'intense',
    intensity: 5,
    description: '絶対に寝過ごせない日のための緊急サイレン',
    duration: 3.0,
    synth: () => {
      const buf = createBuf(3.0);
      let ph = 0;
      for (let i = 0; i < buf.length; i++) {
        const t = i / SAMPLE_RATE;
        const sweep = 0.5 + 0.5 * Math.sin(TAU * 1.333 * t - Math.PI / 2);
        const f = 680 + sweep * 920;
        ph += (TAU * f) / SAMPLE_RATE;
        buf[i] = (Math.sin(ph) + 0.45 * Math.sin(2 * ph) + 0.2 * Math.sin(3 * ph)) * 0.55;
      }
      return buf;
    }
  },
  {
    id: 'builtin_air_horn',
    name: '爆音エアホーン風',
    category: 'intense',
    intensity: 5,
    description: 'インパクト抜群の不協和ブラスホーン3連発',
    duration: 3.0,
    synth: () => {
      const buf = createBuf(3.0);
      [[0.1, 0.35], [0.55, 0.35], [1.05, 1.3]].forEach(([s, d]) => {
        [440, 466.16, 554.37, 880].forEach(f => {
          addToneNote(buf, s, d, f, 0.25, 'saw', 0.01, 0.05);
        });
      });
      return buf;
    }
  },
  {
    id: 'builtin_high_freq_wake',
    name: 'シャープ・ハイビープ',
    category: 'intense',
    intensity: 5,
    description: '耳に刺さる高周波クリアビープで即覚醒',
    duration: 2.0,
    synth: () => {
      const buf = createBuf(2.0);
      for (let i = 0; i < 8; i++) {
        const f = i % 2 === 0 ? 3520 : 4186;
        addToneNote(buf, i * 0.24, 0.14, f, 0.65, 'sine', 0.002, 0.01);
        addToneNote(buf, i * 0.24, 0.14, f / 2, 0.35, 'triangle', 0.002, 0.01);
      }
      return buf;
    }
  },
  {
    id: 'builtin_ticktock_rush',
    name: '加速チクタク・アラーム',
    category: 'intense',
    intensity: 4,
    description: '時計の秒針が加速してベルに繋がるユニーク音',
    duration: 4.0,
    synth: () => {
      const buf = createBuf(4.0);
      let t = 0.05;
      let dt = 0.35;
      let idx = 0;
      while (t < 2.8) {
        addBellHit(buf, t, idx % 2 === 0 ? 1100 : 880, 0.6, 0.05, [1, 2.5]);
        t += dt;
        dt = Math.max(0.08, dt * 0.87);
        idx++;
      }
      for (let k = 0; k < 10; k++) {
        addBellHit(buf, 2.85 + k * 0.09, 1760, 0.6, 0.15, [1, 2.2, 3.6]);
      }
      return buf;
    }
  },
  {
    id: 'builtin_drum_roll',
    name: 'マーチング・ドラムロール',
    category: 'intense',
    intensity: 4,
    description: 'スネア連打とシンバル風の力強い起床ビート',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      const rng = createRng(2026);
      for (let i = 0; i < 24; i++) {
        const st = Math.floor(i * 0.11 * SAMPLE_RATE);
        const accent = i % 4 === 0 ? 0.85 : 0.45;
        for (let j = 0; j < 3500 && st + j < buf.length; j++) {
          const t = j / SAMPLE_RATE;
          const body = Math.sin(TAU * 190 * t) * Math.exp(-t * 25) * 0.4;
          const snare = (rng() * 2 - 1) * Math.exp(-t * 18) * 0.6;
          buf[st + j] += (body + snare) * accent;
        }
      }
      // Final brass hit
      addToneNote(buf, 2.65, 0.45, 523.25, 0.5, 'brass', 0.01, 0.08);
      addToneNote(buf, 2.65, 0.45, 659.25, 0.45, 'brass', 0.01, 0.08);
      return buf;
    }
  },
  {
    id: 'builtin_submarine_klaxon',
    name: '潜水艦クラクション',
    category: 'intense',
    intensity: 5,
    description: '「アウーガ！」風の重低音警報クラクション',
    duration: 3.2,
    synth: () => {
      const buf = createBuf(3.2);
      for (let k = 0; k < 2; k++) {
        const start = Math.floor((0.1 + k * 1.55) * SAMPLE_RATE);
        const len = Math.floor(1.15 * SAMPLE_RATE);
        let ph = 0;
        for (let i = 0; i < len && start + i < buf.length; i++) {
          const p = i / len;
          const freq = p < 0.35 ? 240 + (p / 0.35) * 320 : 560 - ((p - 0.35) / 0.65) * 280;
          ph += (TAU * freq) / SAMPLE_RATE;
          const env = p < 0.05 ? p / 0.05 : (p > 0.9 ? (1 - p) / 0.1 : 1);
          buf[start + i] += ((Math.sin(ph) >= 0 ? 0.6 : -0.6) + 0.4 * Math.sin(2 * ph)) * env * 0.6;
        }
      }
      return buf;
    }
  }
];

console.log(`Generating ${SOUND_SPECS.length} built-in alarm sounds...`);
const catalog = [];

for (const spec of SOUND_SPECS) {
  const samples = spec.synth();
  normalize(samples, 0.88);
  applyLoopFades(samples, 0.015);
  const wavPath = path.join(TMP_DIR, `${spec.id}.wav`);
  const m4aPath = path.join(OUT_DIR, `${spec.id}.m4a`);
  writeWav(wavPath, samples, SAMPLE_RATE);
  execFileSync('ffmpeg', [
    '-y', '-loglevel', 'error',
    '-i', wavPath,
    '-c:a', 'aac',
    '-b:a', '128k',
    '-movflags', '+faststart',
    m4aPath
  ]);
  catalog.push({
    id: spec.id,
    name: spec.name,
    category: spec.category,
    intensity: spec.intensity,
    description: spec.description,
    duration: spec.duration,
    filename: `${spec.id}.m4a`
  });
}

// Generate ultra-tiny 1-second silent WAV (8kHz mono PCM = ~16KB) for LiveContainer background keep-alive
const silentSamples = new Float64Array(8000); // exact zeros
writeWav(path.join(OUT_DIR, 'silence_keepalive.wav'), silentSamples, 8000);

// Generate 24-second backup notification sound (.caf) for UNUserNotificationCenter fallback
{
  const unit = SOUND_SPECS[0].synth(); // classic twin bell (4s)
  normalize(unit, 0.9);
  const longBuf = new Float64Array(unit.length * 6); // 24s (< 30s iOS notification limit)
  for (let rep = 0; rep < 6; rep++) {
    longBuf.set(unit, rep * unit.length);
  }
  const backupWav = path.join(TMP_DIR, 'alarm_backup_notif.wav');
  const backupCaf = path.join(OUT_DIR, 'alarm_backup_notif.caf');
  writeWav(backupWav, longBuf, SAMPLE_RATE);
  execFileSync('ffmpeg', [
    '-y', '-loglevel', 'error',
    '-i', backupWav,
    '-ar', '22050',
    '-c:a', 'adpcm_ima_qt',
    backupCaf
  ]);
}

fs.writeFileSync(
  path.join(OUT_DIR, 'catalog.json'),
  JSON.stringify(catalog, null, 2),
  'utf8'
);

// Clean temporary wavs
fs.rmSync(TMP_DIR, { recursive: true, force: true });

console.log(`Done! Generated ${catalog.length} sounds + silence_keepalive.wav + alarm_backup_notif.caf`);
