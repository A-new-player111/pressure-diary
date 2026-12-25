import test from "node:test";
import assert from "node:assert/strict";
import { analyzeRR, dayKey, parseRR, pressureTrend, summary } from "../static/hrv.js";

const repeated = (value, count) => Array.from({ length: count }, () => value);

test("parseRR accepts comma, whitespace, and JSON lists", () => {
  assert.deepEqual(parseRR("800, 810\n820"), [800, 810, 820]);
  assert.deepEqual(parseRR("[800, 810, 820]"), [800, 810, 820]);
  assert.deepEqual(parseRR([800, "810"]), [800, 810]);
});

test("parseRR rejects malformed values", () => {
  assert.throws(() => parseRR(""), /不能为空/);
  assert.throws(() => parseRR("800, nope"), /数字/);
  assert.throws(() => parseRR([800, 0]), /0 到 10000/);
});

test("analyzeRR computes metrics and filters obvious artefacts", () => {
  const rr = [...repeated(800, 15), 200, ...repeated(820, 15), 2500, ...repeated(810, 20)];
  const result = analyzeRR(rr);
  assert.equal(result.count, 52);
  assert.ok(result.validCount >= 48);
  assert.ok(result.rmssd !== null);
  assert.ok(result.sdnn !== null);
  assert.ok(result.pnn50 !== null);
  assert.ok(result.meanHR > 70 && result.meanHR < 80);
  assert.ok(result.duration > 35);
});

test("short recordings retain counts but are not long-recording quality", () => {
  const result = analyzeRR(repeated(800, 35));
  assert.equal(result.enough, true);
  assert.equal(result.duration, 28);
  assert.equal(result.quality, 70);
  assert.ok(result.rmssd !== null);
});

test("dayKey uses local calendar components", () => {
  const date = new Date(2026, 11, 24, 9, 30);
  assert.equal(dayKey(date), "2026-12-24");
});

test("summary keeps metrics isolated and requires seven previous days", () => {
  const readings = [];
  for (let i = 1; i <= 8; i += 1) {
    const date = `2026-12-${String(24 - i).padStart(2, "0")}`;
    readings.push({ id: `r${i}`, date, time: "07:00", rmssd: 40 + i, sdnn: 70 + i, rhr: 60 - i * 0.1, quality: 95 });
  }
  readings.push({ id: "today-a", date: "2026-12-24", time: "06:30", rmssd: 60, sdnn: 140, rhr: 56, quality: 95 });
  readings.push({ id: "today-b", date: "2026-12-24", time: "07:00", rmssd: 64, sdnn: 144, rhr: 55, quality: 95 });
  const rmssd = summary(readings, "rmssd", "2026-12-24");
  const sdnn = summary(readings, "sdnn", "2026-12-24");
  assert.equal(rmssd.value, 62);
  assert.equal(sdnn.value, 142);
  assert.equal(rmssd.days, 8);
  assert.equal(rmssd.baseline, 44.5);
  assert.equal(sdnn.baseline, 74.5);
  assert.ok(rmssd.delta > 35);
  assert.equal(rmssd.count, 2);
  assert.equal(rmssd.latest.id, "today-b");
});

test("summary excludes low quality, exercise-after, and short RR readings", () => {
  const readings = [];
  for (let i = 1; i <= 7; i += 1) {
    readings.push({ id: `b${i}`, date: `2026-12-${String(24 - i).padStart(2, "0")}`, time: "07:00", rmssd: 40, quality: 95, duration: 70 });
  }
  readings.push({ id: "good", date: "2026-12-24", time: "06:00", rmssd: 50, quality: 90, duration: 70 });
  readings.push({ id: "bad-quality", date: "2026-12-24", time: "06:30", rmssd: 90, quality: 60, duration: 70 });
  readings.push({ id: "exercise", date: "2026-12-24", time: "07:00", rmssd: 100, quality: 99, duration: 70, label: "运动后" });
  readings.push({ id: "short", date: "2026-12-24", time: "07:30", rmssd: 110, quality: 99, duration: 40 });
  const result = summary(readings, "rmssd", "2026-12-24");
  assert.equal(result.value, 50);
  assert.equal(result.count, 1);
  assert.equal(result.lowQuality, 3);
  assert.equal(result.latest.id, "short");
});

test("baseline stays null before seven distinct previous days", () => {
  const readings = Array.from({ length: 6 }, (_, index) => ({
    date: `2026-12-${String(23 - index).padStart(2, "0")}`,
    time: "07:00",
    rhr: 60,
  }));
  readings.push({ date: "2026-12-24", time: "07:00", rhr: 58 });
  const result = summary(readings, "rhr", "2026-12-24");
  assert.equal(result.days, 6);
  assert.equal(result.baseline, null);
  assert.equal(result.delta, null);
});

test("pressureTrend combines lower HRV and higher resting heart rate", () => {
  const readings = [];
  for (let i = 1; i <= 7; i += 1) {
    readings.push({
      date: `2026-12-${String(24 - i).padStart(2, "0")}`,
      time: "07:00",
      rmssd: 50,
      rhr: 60,
      quality: 95,
    });
  }
  readings.push({ date: "2026-12-24", time: "07:00", rmssd: 35, rhr: 66, quality: 95 });

  const result = pressureTrend(readings, "2026-12-24");
  assert.equal(result.status, "elevated");
  assert.equal(result.label, "偏高");
  assert.ok(result.score >= 70);
  assert.equal(result.hrvMetric, "rmssd");
  assert.equal(Math.round(result.deltas.rmssd), -30);
  assert.equal(Math.round(result.deltas.rhr), 10);
  assert.deepEqual(result.reasons, [
    "RMSSD 低于个人基线 30%",
    "静息心率高于个人基线 6 bpm",
  ]);
});

test("pressureTrend falls back to SDNN and can report low pressure", () => {
  const readings = [];
  for (let i = 1; i <= 7; i += 1) {
    readings.push({
      date: `2026-12-${String(24 - i).padStart(2, "0")}`,
      time: "07:00",
      sdnn: 50,
      rhr: 60,
    });
  }
  readings.push({ date: "2026-12-24", time: "07:00", sdnn: 65, rhr: 55 });

  const result = pressureTrend(readings, "2026-12-24");
  assert.equal(result.status, "low");
  assert.equal(result.hrvMetric, "sdnn");
  assert.ok(result.score < 35);
  assert.equal(Math.round(result.deltas.sdnn), 30);
});

test("pressureTrend stays insufficient with fewer than seven baseline days", () => {
  const readings = Array.from({ length: 6 }, (_, index) => ({
    date: `2026-12-${String(23 - index).padStart(2, "0")}`,
    time: "07:00",
    rmssd: 50,
    rhr: 60,
  }));
  readings.push({ date: "2026-12-24", time: "07:00", rmssd: 30, rhr: 70 });

  const result = pressureTrend(readings, "2026-12-24");
  assert.equal(result.status, "insufficient");
  assert.equal(result.label, "数据不足");
  assert.equal(result.score, null);
  assert.equal(result.days, 6);
  assert.equal(result.requiredDays, 7);
});
