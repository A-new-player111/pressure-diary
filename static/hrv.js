// Dependency-free HRV calculations and personal-baseline helpers.
// The module deliberately keeps RMSSD, SDNN and resting heart rate separate.

const ALLOWED_METRICS = new Set(["rmssd", "sdnn", "rhr"]);
const MIN_RR_MS = 300;
const MAX_RR_MS = 2000;
const MIN_VALID_INTERVALS = 30;
const MIN_DURATION_SECONDS = 60;

function finiteNumber(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value !== "string" || value.trim() === "") return null;
  const parsed = Number(value.trim());
  return Number.isFinite(parsed) ? parsed : null;
}

function median(values) {
  if (!values.length) return null;
  const sorted = [...values].sort((a, b) => a - b);
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

function clamp(value, min, max) {
  return Math.min(max, Math.max(min, value));
}

/**
 * Parse RR/NN intervals supplied as a text blob, JSON array, or number array.
 * Parsing is intentionally syntax-focused; physiological artefact filtering is
 * done by analyzeRR so an out-of-range interval can be counted and explained.
 */
export function parseRR(input) {
  let values;
  if (Array.isArray(input)) {
    values = input;
  } else if (typeof input === "string") {
    const text = input.trim();
    if (!text) throw new Error("RR 间期不能为空");
    if (text.startsWith("[")) {
      try {
        const parsed = JSON.parse(text);
        if (!Array.isArray(parsed)) throw new Error("不是数组");
        values = parsed;
      } catch {
        throw new Error("RR 间期格式不正确，请使用数字列表");
      }
    } else {
      values = text.split(/[\s,;|]+/u);
    }
  } else {
    throw new Error("RR 间期需要是数字列表或文本");
  }

  if (!values.length) throw new Error("RR 间期不能为空");
  const parsed = values.map((value) => finiteNumber(value));
  if (parsed.some((value) => value === null || value <= 0 || value > 10000)) {
    throw new Error("RR 间期必须是 0 到 10000 毫秒之间的数字");
  }
  return parsed;
}

function cleanIntervals(raw) {
  const physiological = raw.filter((value) => value >= MIN_RR_MS && value <= MAX_RR_MS);
  if (physiological.length < 3) return physiological;

  // A broad robust global gate removes obvious ectopic/contact artefacts while
  // keeping ordinary beat-to-beat variation. Metrics use the remaining values
  // as one sequence, so a removed sample does not break adjacency.
  const center = median(physiological);
  const deviations = physiological.map((value) => Math.abs(value - center));
  const mad = median(deviations) || 0;
  const threshold = Math.max(center * 0.25, mad * 6, 80);
  return physiological.filter((value) => Math.abs(value - center) <= threshold);
}

function sampleStdDev(values) {
  if (values.length < 2) return 0;
  const mean = values.reduce((sum, value) => sum + value, 0) / values.length;
  const variance = values.reduce((sum, value) => sum + ((value - mean) ** 2), 0) / (values.length - 1);
  return Math.sqrt(variance);
}

/**
 * Analyze RR/NN intervals. Metrics are null when there are too few usable
 * intervals, but quality and counts are still returned for the UI.
 */
export function analyzeRR(input) {
  const raw = parseRR(input);
  const valid = cleanIntervals(raw);
  const diffs = valid.slice(1).map((value, index) => value - valid[index]);
  // Keep the recording duration from the raw sequence for baseline eligibility;
  // the cleaned duration is useful to callers as a separate diagnostic.
  const duration = raw.reduce((sum, value) => sum + value, 0) / 1000;
  const cleanDuration = valid.reduce((sum, value) => sum + value, 0) / 1000;
  const usable = valid.length >= MIN_VALID_INTERVALS && diffs.length >= MIN_VALID_INTERVALS - 1;
  const enoughForLongReading = usable && duration >= MIN_DURATION_SECONDS;
  const mean = valid.length ? valid.reduce((sum, value) => sum + value, 0) / valid.length : null;
  const qualityRatio = raw.length ? (valid.length / raw.length) * 100 : 0;
  // A short recording can still be mathematically useful, but should be
  // visibly lower quality and never become an eligible baseline sample.
  const quality = Math.round(clamp(Math.min(qualityRatio, duration < MIN_DURATION_SECONDS ? 70 : 100), 0, 100));

  if (!usable) {
    return {
      rmssd: null,
      sdnn: null,
      pnn50: null,
      meanHR: mean ? 60000 / mean : null,
      quality,
      count: raw.length,
      validCount: valid.length,
      duration,
      cleanDuration,
      enough: false,
    };
  }

  const rmssd = Math.sqrt(diffs.reduce((sum, diff) => sum + (diff ** 2), 0) / diffs.length);
  const sdnn = sampleStdDev(valid);
  const pnn50 = (diffs.filter((diff) => Math.abs(diff) > 50).length / diffs.length) * 100;
  return {
    rmssd,
    sdnn,
    pnn50,
    meanHR: mean ? 60000 / mean : null,
    quality: enoughForLongReading ? quality : Math.min(quality, 70),
    count: raw.length,
    validCount: valid.length,
    duration,
    cleanDuration,
    enough: true,
  };
}

/** Return a local-calendar YYYY-MM-DD key. */
export function dayKey(date = new Date()) {
  const value = date instanceof Date ? date : new Date(date);
  if (Number.isNaN(value.getTime())) throw new Error("日期格式不正确");
  const year = value.getFullYear();
  const month = String(value.getMonth() + 1).padStart(2, "0");
  const day = String(value.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

function dayDate(key) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/u.exec(String(key));
  if (!match) return null;
  const date = new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3]));
  if (Number.isNaN(date.getTime()) || dayKey(date) !== key) return null;
  return date;
}

function shiftDay(key, offset) {
  const date = dayDate(key);
  if (!date) return null;
  date.setDate(date.getDate() + offset);
  return dayKey(date);
}

function normalizeDateKey(value) {
  if (typeof value !== "string") return null;
  const key = value.slice(0, 10);
  return dayDate(key) ? key : null;
}

function timeValue(reading) {
  if (!reading || typeof reading.time !== "string") return "";
  return reading.time;
}

function hasMetric(reading, metric) {
  return Object.prototype.hasOwnProperty.call(reading || {}, metric);
}

function numericMetric(reading, metric) {
  if (!hasMetric(reading, metric)) return null;
  const value = finiteNumber(reading[metric]);
  return value !== null && value > 0 ? value : null;
}

function readingEligible(reading, metric) {
  const value = numericMetric(reading, metric);
  if (value === null) return false;
  if (typeof reading.label === "string" && reading.label.includes("运动后")) return false;
  const quality = finiteNumber(reading.quality);
  if (quality !== null && quality < 80) return false;
  const duration = finiteNumber(reading.duration ?? reading.rrDuration ?? reading.rrDurationSec);
  if (duration !== null && duration < MIN_DURATION_SECONDS) return false;
  return true;
}

function sortedReadingsForDay(readings, key) {
  return readings
    .filter((reading) => normalizeDateKey(reading?.date) === key)
    .sort((a, b) => timeValue(a).localeCompare(timeValue(b)));
}

/**
 * Summarize a metric against daily medians from the previous 30 calendar days.
 * Baselines intentionally require seven distinct valid days and never mix
 * RMSSD, SDNN and resting-heart-rate values.
 */
export function summary(readings = [], metric = "rmssd", date = dayKey()) {
  if (!ALLOWED_METRICS.has(metric)) throw new Error(`不支持的 HRV 指标: ${metric}`);
  const target = typeof date === "string" ? normalizeDateKey(date) : dayKey(date);
  if (!target) throw new Error("日期格式不正确");
  const all = Array.isArray(readings) ? readings : [];
  const today = sortedReadingsForDay(all, target);
  const metricReadings = today.filter((reading) => hasMetric(reading, metric));
  const latest = metricReadings.length ? metricReadings[metricReadings.length - 1] : null;
  const eligibleToday = today.filter((reading) => readingEligible(reading, metric));
  const todayValues = eligibleToday.map((reading) => numericMetric(reading, metric));
  const value = median(todayValues);

  const dailyValues = new Map();
  for (let offset = 1; offset <= 30; offset += 1) {
    const key = shiftDay(target, -offset);
    const values = all
      .filter((reading) => normalizeDateKey(reading?.date) === key && readingEligible(reading, metric))
      .map((reading) => numericMetric(reading, metric));
    if (values.length) dailyValues.set(key, median(values));
  }
  const previousDailyMedians = [...dailyValues.values()];
  const baseline = previousDailyMedians.length >= 7 ? median(previousDailyMedians) : null;
  const delta = value !== null && baseline !== null && baseline !== 0
    ? ((value - baseline) / baseline) * 100
    : null;

  return {
    value,
    baseline,
    days: previousDailyMedians.length,
    delta,
    count: eligibleToday.length,
    latest,
    lowQuality: today.filter((reading) => hasMetric(reading, metric) && !readingEligible(reading, metric)).length,
  };
}

const PRESSURE_MIN_BASELINE_DAYS = 7;
const PRESSURE_DELTA_THRESHOLD = 5;

function pressureReason(metric, delta, currentValue = null, baselineValue = null) {
  if (metric === "rhr") {
    const difference = currentValue !== null && baselineValue !== null
      ? currentValue - baselineValue
      : null;
    if (difference === null || Math.abs(difference) < 2) return null;
    const value = Math.abs(difference).toFixed(1).replace(/\.0$/u, "");
    return difference > 0
      ? `静息心率高于个人基线 ${value} bpm`
      : `静息心率低于个人基线 ${value} bpm`;
  }
  if (delta === null || Math.abs(delta) < PRESSURE_DELTA_THRESHOLD) return null;
  const value = Math.abs(delta).toFixed(0);
  const label = metric.toUpperCase();
  return delta < 0
    ? `${label} 低于个人基线 ${value}%`
    : `${label} 高于个人基线 ${value}%`;
}

/**
 * Estimate physiological pressure from the current day's HRV and resting
 * heart-rate values. This is a trend signal, not a psychological stress test
 * or a medical measurement.
 *
 * HRV falling below its own baseline and resting heart rate rising above its
 * own baseline both increase the index. RMSSD is preferred when it has a
 * usable current value and baseline; SDNN is used as a fallback. A result is
 * marked insufficient until at least seven distinct previous days support at
 * least one current indicator.
 */
export function pressureTrend(readings = [], date = dayKey()) {
  const all = Array.isArray(readings) ? readings : [];
  const target = typeof date === "string" ? normalizeDateKey(date) : dayKey(date);
  if (!target) throw new Error("日期格式不正确");

  const metrics = {
    rmssd: summary(all, "rmssd", target),
    sdnn: summary(all, "sdnn", target),
    rhr: summary(all, "rhr", target),
  };
  const hrvMetric = (
    metrics.rmssd.value !== null && metrics.rmssd.baseline !== null
      ? "rmssd"
      : metrics.sdnn.value !== null && metrics.sdnn.baseline !== null
        ? "sdnn"
        : metrics.rmssd.baseline !== null ? "rmssd" : "sdnn"
  );
  const selected = [metrics[hrvMetric], metrics.rhr];
  const indicatorDays = Math.max(...selected.map((metric) => metric.days), 0);
  const current = {
    rmssd: metrics.rmssd.value,
    sdnn: metrics.sdnn.value,
    rhr: metrics.rhr.value,
  };
  const baseline = {
    rmssd: metrics.rmssd.baseline,
    sdnn: metrics.sdnn.baseline,
    rhr: metrics.rhr.baseline,
  };
  const deltas = {
    rmssd: metrics.rmssd.delta,
    sdnn: metrics.sdnn.delta,
    rhr: metrics.rhr.delta,
  };
  const hrv = metrics[hrvMetric];
  const hasHrv = hrv.value !== null && hrv.baseline !== null && hrv.baseline > 0;
  const hasRhr = metrics.rhr.value !== null
    && metrics.rhr.baseline !== null
    && metrics.rhr.baseline > 0;
  const rhrDeltaBpm = hasRhr ? metrics.rhr.value - metrics.rhr.baseline : null;

  if (indicatorDays < PRESSURE_MIN_BASELINE_DAYS || (!hasHrv && !hasRhr)) {
    return {
      status: "insufficient",
      label: "数据不足",
      score: null,
      hrvMetric,
      current,
      baseline,
      deltas,
      rhrDeltaBpm,
      days: indicatorDays,
      requiredDays: PRESSURE_MIN_BASELINE_DAYS,
      indicators: [],
      reasons: [],
      confidence: "insufficient",
    };
  }

  const indicators = [];
  if (hasHrv) {
    // A negative HRV delta means more pressure, so invert it here.
    indicators.push({
      metric: hrvMetric,
      delta: hrv.delta,
      pressureDelta: clamp(-(hrv.delta ?? 0), -50, 50),
      weight: hasRhr ? 0.65 : 1,
    });
  }
  if (hasRhr) {
    indicators.push({
      metric: "rhr",
      delta: metrics.rhr.delta,
      pressureDelta: clamp(metrics.rhr.delta ?? 0, -50, 50),
      weight: hasHrv ? 0.35 : 1,
    });
  }
  const totalWeight = indicators.reduce((sum, indicator) => sum + indicator.weight, 0) || 1;
  const pressureChange = indicators.reduce(
    (sum, indicator) => sum + indicator.pressureDelta * indicator.weight,
    0,
  ) / totalWeight;
  const score = Math.round(clamp(50 + pressureChange * 1.25, 0, 100));
  const status = score < 30 ? "low" : score < 65 ? "normal" : "elevated";
  const label = status === "low" ? "较低" : status === "elevated" ? "偏高" : "正常";
  const reasons = indicators
    .map((indicator) => pressureReason(
      indicator.metric,
      indicator.delta,
      current[indicator.metric],
      baseline[indicator.metric],
    ))
    .filter(Boolean);

  return {
    status,
    label,
    score,
    hrvMetric,
    current,
    baseline,
    deltas,
    rhrDeltaBpm,
    days: indicatorDays,
    requiredDays: PRESSURE_MIN_BASELINE_DAYS,
    indicators,
    reasons: reasons.length ? reasons : ["HRV 和静息心率接近个人基线"],
    confidence: indicators.length > 1 ? "normal" : "limited",
  };
}

export const constants = Object.freeze({
  MIN_VALID_INTERVALS,
  MIN_DURATION_SECONDS,
  MIN_RR_MS,
  MAX_RR_MS,
  PRESSURE_MIN_BASELINE_DAYS,
});

