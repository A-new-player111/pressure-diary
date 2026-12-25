import { analyzeRR, dayKey, parseRR, pressureTrend, summary } from "./hrv.js?v=18";

const STORAGE_KEY = "morning-hrv-local-v2";
const STORAGE_DB_NAME = "morning-hrv-local-db";
const STORAGE_DB_VERSION = 1;
const STORAGE_STORE = "state";
const DAY_MS = 24 * 60 * 60 * 1000;
const MEASUREMENT_PAGE_SIZE = 100;

const $ = (selector) => document.querySelector(selector);
const $$ = (selector) => [...document.querySelectorAll(selector)];

const state = {
  readings: [],
  logs: [],
  rhythmRecords: [],
};

let toastTimer = null;
let measureMode = "metrics";
let measurementPage = 0;
let storageMode = "localStorage";
let restoredDuplicateCount = 0;
let appleHealthOverview = null;
let appleHealthOverviewRequested = false;

function uid(prefix = "id") {
  return `${prefix}-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 8)}`;
}

function finite(value) {
  if (typeof value === "number") return Number.isFinite(value) ? value : null;
  if (typeof value !== "string" || !value.trim()) return null;
  const n = Number(value.trim());
  return Number.isFinite(n) ? n : null;
}

function dateFromKey(key) {
  const match = /^(\d{4})-(\d{2})-(\d{2})$/u.exec(key || "");
  return match ? new Date(Number(match[1]), Number(match[2]) - 1, Number(match[3])) : null;
}

function dateOffset(key, offset) {
  const date = dateFromKey(key) || new Date();
  date.setTime(date.getTime() + offset * DAY_MS);
  return dayKey(date);
}

function formatDate(key, options = {}) {
  const date = dateFromKey(key);
  if (!date) return "—";
  return new Intl.DateTimeFormat("zh-CN", { month: "short", day: "numeric", ...options }).format(date);
}

function formatLongDate(key) {
  const date = dateFromKey(key);
  if (!date) return "—";
  return new Intl.DateTimeFormat("zh-CN", { weekday: "short", month: "long", day: "numeric" }).format(date);
}

function formatNumber(value, digits = 0) {
  const n = finite(value);
  return n === null ? "—" : n.toFixed(digits);
}

function formatSigned(value, suffix = "%") {
  const n = finite(value);
  if (n === null) return "—";
  return `${n > 0 ? "+" : ""}${n.toFixed(0)}${suffix}`;
}

function formatQuality(value) {
  const n = finite(value);
  return n === null ? "未提供" : `${formatNumber(n)}%`;
}

function quantile(values, fraction) {
  if (!values.length) return null;
  const ordered = [...values].sort((a, b) => a - b);
  const position = (ordered.length - 1) * Math.max(0, Math.min(1, fraction));
  const lower = Math.floor(position);
  const upper = Math.min(lower + 1, ordered.length - 1);
  const weight = position - lower;
  return ordered[lower] + (ordered[upper] - ordered[lower]) * weight;
}

function estimateECGQuality(samples, totalCount = samples.length) {
  const values = samples.map(finite).filter((value) => value !== null);
  if (values.length < 2) return null;
  const total = Math.max(values.length, finite(totalCount) || values.length);
  const validRatio = values.length / total;
  const low = quantile(values, 0.05);
  const high = quantile(values, 0.95);
  const amplitude = Math.max(0, high - low);
  const differences = values.slice(1).map((current, index) => Math.abs(current - values[index]));
  const typicalDifference = quantile(differences, 0.5) || 0;
  const flatThreshold = Math.max(amplitude * 0.001, 0.01);
  const flatFraction = differences.filter((difference) => difference <= flatThreshold).length / differences.length;
  const jumpThreshold = Math.max(amplitude * 0.75, typicalDifference * 12, 1);
  const jumpFraction = differences.filter((difference) => difference > jumpThreshold).length / differences.length;
  const clamp = (value) => Math.max(0, Math.min(1, value));
  const validScore = clamp(validRatio);
  const amplitudeScore = clamp((amplitude - 5) / 45);
  const flatScore = clamp(1 - flatFraction / 0.9);
  const jumpScore = clamp(1 - jumpFraction / 0.15);
  let score = Math.round(100 * (
    validScore * 0.25
    + amplitudeScore * 0.35
    + flatScore * 0.25
    + jumpScore * 0.15
  ));
  if (amplitude < 1 || flatFraction > 0.995) score = Math.min(score, 20);
  return {
    score: Math.max(0, Math.min(100, score)),
    validRatio: Number(validRatio.toFixed(4)),
    dynamicRangeUv: Number(amplitude.toFixed(3)),
    flatFraction: Number(flatFraction.toFixed(4)),
    jumpFraction: Number(jumpFraction.toFixed(4)),
  };
}

const QUANTITY_QUALITY_RULES = {
  rmssd: { hard: [0.1, 500], expected: [10, 100] },
  sdnn: { hard: [0.1, 500], expected: [15, 160] },
  heartRate: { hard: [20, 240], expected: [40, 160] },
  rhr: { hard: [20, 200], expected: [35, 120] },
};

function quantityMetric(reading) {
  if (finite(reading?.rmssd) !== null) return "rmssd";
  if (finite(reading?.sdnn) !== null) return "sdnn";
  if (finite(reading?.rhr) !== null) return "rhr";
  if (finite(reading?.heartRate) !== null) return "heartRate";
  return null;
}

function quantityRangeScore(metric, value) {
  const rules = QUANTITY_QUALITY_RULES[metric];
  if (!rules) return 0;
  const [hardMin, hardMax] = rules.hard;
  const [expectedMin, expectedMax] = rules.expected;
  if (value < hardMin || value > hardMax) return 0;
  if (value >= expectedMin && value <= expectedMax) return 1;
  const distance = value < expectedMin
    ? (value - hardMin) / Math.max(expectedMin - hardMin, 1e-9)
    : (hardMax - value) / Math.max(hardMax - expectedMax, 1e-9);
  return Number((0.7 + 0.3 * Math.min(1, Math.max(0, distance))).toFixed(4));
}

function quantityPeerStats(values) {
  const peers = values.map(finite).filter((value) => value !== null);
  if (peers.length < 8) return { count: peers.length, median: null, iqr: null, scale: null };
  const peerMedian = quantile(peers, 0.5);
  const q1 = quantile(peers, 0.25);
  const q3 = quantile(peers, 0.75);
  const iqr = Math.max(0, (q3 ?? 0) - (q1 ?? 0));
  const scale = Math.max(iqr / 1.349, Math.abs(peerMedian ?? 0) * 0.05, 1);
  return { count: peers.length, median: peerMedian, iqr, scale };
}

function estimateQuantityQuality(reading, stats) {
  const metric = quantityMetric(reading);
  const value = metric ? finite(reading[metric]) : null;
  if (!metric || value === null) return null;
  const rangeScore = quantityRangeScore(metric, value);
  const timestampText = String(reading.qualityTimestamp || `${reading.date || ""} ${reading.time || ""}`).trim();
  const timestampScore = /^\d{4}-\d{2}-\d{2}[ T]\d{2}:\d{2}(?::\d{2})?/u.test(timestampText)
    ? 1
    : /^\d{4}-\d{2}-\d{2}$/u.test(timestampText) ? 0.85 : 0.35;
  const sourceScore = String(reading.qualitySource || reading.source || "").trim() ? 1 : 0.7;
  const peerStats = stats || { count: 0, median: null, iqr: null, scale: null };
  // Quantity exports do not include raw RR/ECG samples. If there are too few
  // peers to run a useful outlier check, keep a small uncertainty penalty.
  let peerScore = peerStats.count >= 8 ? 1 : 0.85;
  let robustZ = null;
  if (peerStats.count >= 8) {
    robustZ = Math.abs(value - (peerStats.median ?? value)) / (peerStats.scale || 1);
    // Let ordinary distance from the user's own distribution show up in the
    // score; reserve the larger drop for clear same-metric outliers.
    peerScore = Math.max(0.55, 1 - Math.min(0.45, robustZ * 0.12));
  }
  const rawSignalScore = 0.55;
  const score = Math.max(0, Math.min(100, Math.round(100 * (
    rangeScore * 0.45
    + timestampScore * 0.15
    + sourceScore * 0.1
    + peerScore * 0.15
    + rawSignalScore * 0.15
  ))));
  return {
    score,
    metric,
    value: Number(value.toFixed(4)),
    rangeScore,
    timestampScore,
    sourceScore,
    peerScore: Number(peerScore.toFixed(4)),
    rawSignalScore,
    rawSignalAvailable: false,
    peerCount: peerStats.count,
    peerMedian: peerStats.median === null ? null : Number(peerStats.median.toFixed(4)),
    peerIqr: peerStats.iqr === null ? null : Number(peerStats.iqr.toFixed(4)),
    robustZ: robustZ === null ? null : Number(robustZ.toFixed(4)),
  };
}

function applyQuantityQuality(readings) {
  const groups = new Map();
  readings.forEach((reading) => {
    const metric = quantityMetric(reading);
    if (!metric) return;
    if (!groups.has(metric)) groups.set(metric, []);
    groups.get(metric).push(reading[metric]);
  });
  const stats = new Map([...groups.entries()].map(([metric, values]) => [metric, quantityPeerStats(values)]));
  readings.forEach((reading) => {
    const quality = estimateQuantityQuality(reading, stats.get(quantityMetric(reading)));
    if (!quality) return;
    reading.quality = quality.score;
    reading.qualityEstimated = true;
    reading.qualityKind = "quantity-check";
    reading.qualityMethod = "Apple Health 数值检查：范围、时间、来源和同类离群；没有原始 RR/ECG，不能代表信号质量";
    reading.qualityDetails = quality;
  });
  return readings;
}

function escapeHTML(value) {
  return String(value ?? "")
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#039;");
}

function sortReadings(readings = state.readings) {
  return [...readings].sort((a, b) => `${b.date} ${b.time || ""}`.localeCompare(`${a.date} ${a.time || ""}`));
}

function sortLogs(logs = state.logs) {
  return [...logs].sort((a, b) => String(b.date).localeCompare(String(a.date)));
}

function sortRhythmRecords(records = state.rhythmRecords) {
  return [...records].sort((a, b) => `${b.date} ${b.time || ""}`.localeCompare(`${a.date} ${a.time || ""}`));
}

function dataKey(values) {
  return JSON.stringify(values.map((value) => value ?? null));
}

function readingDataKey(reading) {
  const stableTimestamp = reading.timestamp || reading.qualityTimestamp || "";
  const stableAppleId = String(reading.id || "").startsWith("apple-health-") ? reading.id : "";
  return dataKey([
    stableTimestamp || stableAppleId || reading.date, stableTimestamp ? "" : reading.time,
    reading.source, reading.label,
    reading.rmssd, reading.sdnn, reading.rhr, reading.heartRate,
    reading.duration, reading.rrCount, reading.rrValidCount,
  ]);
}

function uniqueRecords(records, keyFor) {
  const seen = new Set();
  return records.filter((record) => {
    const key = keyFor(record);
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
}

function isLegacyAppleReading(reading) {
  const timestamp = String(reading.timestamp || reading.qualityTimestamp || "");
  return String(reading.label || "").startsWith("Apple Health")
    && !String(reading.recordType || "").trim()
    && !/\d{2}:\d{2}:\d{2}/u.test(timestamp);
}

function logDataKey(log) {
  return dataKey([log.date, log.sleep, log.energy, log.mood, log.training, log.caffeine, log.note]);
}

function rhythmDataKey(record) {
  return record.fileName || dataKey([
    record.date, record.time, record.classification, record.symptoms,
    record.device, record.sampleRate, record.lead, record.sampleCount,
  ]);
}

function appendUnique(existing, incoming, keyFor) {
  const keys = new Set(existing.map(keyFor));
  const added = [];
  incoming.forEach((item) => {
    const key = keyFor(item);
    if (keys.has(key)) return;
    keys.add(key);
    existing.push(item);
    added.push(item);
  });
  return added;
}

function defaultDemoData() {
  const today = dayKey();
  const readings = [];
  const logs = [];
  for (let offset = 17; offset >= 0; offset -= 1) {
    const date = dateOffset(today, -offset);
    const phase = offset * 0.57;
    const rmssd = 44 + Math.sin(phase) * 6 + ((offset % 4) - 1.5) * 1.4;
    const sdnn = 58 + Math.sin(phase * 0.83) * 8 + (offset % 3) * 1.6;
    const rhr = 57 + Math.cos(phase * 0.72) * 2.5 + (offset % 3) * 0.35;
    readings.push({
      id: `demo-r-${date}`,
      date,
      time: offset === 0 ? "07:12" : `07:0${offset % 9}`,
      source: "演示数据",
      label: "晨间静息",
      rmssd: Number(rmssd.toFixed(1)),
      sdnn: Number(sdnn.toFixed(1)),
      rhr: Number(rhr.toFixed(1)),
      quality: 93 + (offset % 5),
      duration: 180,
      isDemo: true,
      notes: "",
    });
    if (offset % 3 === 0 || offset === 0) {
      logs.push({
        id: `demo-l-${date}`,
        date,
        sleep: Number((7.1 + Math.sin(phase * 0.4) * 0.7).toFixed(1)),
        energy: Math.max(1, Math.min(5, Math.round(4 + Math.sin(phase) * 0.7))),
        mood: Math.max(1, Math.min(5, Math.round(4 + Math.cos(phase) * 0.6))),
        training: offset % 6 === 0 ? "中等" : "无",
        caffeine: offset % 5 === 0 ? "较多" : "少量",
        note: offset === 0 ? "今天可以按平常节奏开始。" : "",
        isDemo: true,
      });
    }
  }
  return { readings, logs };
}

function normalizeReading(input) {
  const dateSource = input?.date || input?.timestamp || input?.startDate || input?.datetime;
  const parsedDate = dateSource ? new Date(dateSource) : null;
  const date = /^\d{4}-\d{2}-\d{2}$/u.test(String(dateSource || ""))
    ? String(dateSource).slice(0, 10)
    : parsedDate && !Number.isNaN(parsedDate.getTime())
      ? dayKey(parsedDate)
      : dayKey();
  const time = input?.time || (parsedDate && !Number.isNaN(parsedDate.getTime())
    ? `${String(parsedDate.getHours()).padStart(2, "0")}:${String(parsedDate.getMinutes()).padStart(2, "0")}`
    : "07:00");
  const normalizedTime = String(time).includes("${") ? "07:00" : String(time).slice(0, 8);
  return {
    id: input?.id || uid("reading"),
    date,
    time: normalizedTime,
    timestamp: input?.timestamp || input?.startDate || input?.datetime || input?.qualityTimestamp || "",
    recordType: input?.recordType || input?.type || "",
    source: input?.source || input?.sourceName || "导入数据",
    label: input?.label || "其他",
    rmssd: finite(input?.rmssd ?? input?.RMSSD),
    sdnn: finite(input?.sdnn ?? input?.SDNN ?? input?.value),
    rhr: finite(input?.rhr ?? input?.restingHeartRate),
    heartRate: finite(input?.heartRate ?? input?.heart_rate ?? input?.hr),
    pnn50: finite(input?.pnn50),
    quality: finite(input?.quality),
    qualityEstimated: Boolean(input?.qualityEstimated),
    qualityKind: input?.qualityKind || (
      String(input?.label || "").startsWith("Apple Health") ? "quantity-check" : ""
    ),
    qualityMethod: input?.qualityMethod || "",
    qualityDetails: input?.qualityDetails || null,
    qualityTimestamp: input?.qualityTimestamp || input?.startDate || input?.timestamp
      || (input?.date && input?.time ? `${input.date} ${input.time}` : ""),
    qualitySource: input?.qualitySource || input?.sourceName || input?.source || "",
    duration: finite(input?.duration ?? input?.rrDuration ?? input?.durationSeconds),
    rrCount: finite(input?.rrCount),
    rrValidCount: finite(input?.rrValidCount),
    notes: input?.notes || input?.note || "",
    isDemo: Boolean(input?.isDemo),
  };
}

function normalizeStoredReading(input) {
  const reading = normalizeReading(input);
  // Older Apple Health imports used 90 as a placeholder quality score.
  if (
    reading.quality === 90
    && String(reading.label || "").startsWith("Apple Health")
    && !reading.qualityEstimated
    && reading.duration === null
    && reading.rrCount === null
  ) {
    reading.quality = null;
  }
  return reading;
}

function normalizeLog(input) {
  const dateSource = input?.date || input?.timestamp;
  const parsedDate = dateSource ? new Date(dateSource) : null;
  const date = /^\d{4}-\d{2}-\d{2}$/u.test(String(dateSource || ""))
    ? String(dateSource).slice(0, 10)
    : parsedDate && !Number.isNaN(parsedDate.getTime()) ? dayKey(parsedDate) : dayKey();
  return {
    id: input?.id || uid("log"),
    date,
    sleep: finite(input?.sleep),
    energy: finite(input?.energy),
    mood: finite(input?.mood),
    training: input?.training || "无",
    caffeine: input?.caffeine || "无",
    note: input?.note || input?.notes || "",
    isDemo: Boolean(input?.isDemo),
  };
}

function normalizeRhythmRecord(input) {
  const dateSource = input?.date || input?.recordedAt || input?.timestamp || input?.recordDate || input?.datetime;
  const parsedDate = dateSource ? new Date(dateSource) : null;
  const date = /^\d{4}-\d{2}-\d{2}$/u.test(String(dateSource || ""))
    ? String(dateSource).slice(0, 10)
    : parsedDate && !Number.isNaN(parsedDate.getTime())
      ? dayKey(parsedDate)
      : dayKey();
  const time = input?.time || (parsedDate && !Number.isNaN(parsedDate.getTime())
    ? `${String(parsedDate.getHours()).padStart(2, "0")}:${String(parsedDate.getMinutes()).padStart(2, "0")}:${String(parsedDate.getSeconds()).padStart(2, "0")}`
    : "");
  return {
    id: input?.id || uid("rhythm"),
    date,
    time: String(time || "").slice(0, 8),
    classification: input?.classification || input?.rhythm || input?.category || input?.label || "未提供",
    symptoms: input?.symptoms || input?.symptom || "",
    device: input?.device || input?.deviceName || "",
    softwareVersion: input?.softwareVersion || input?.software || "",
    sampleRate: input?.sampleRate || input?.samplingRate || input?.sampleRateHz || "",
    lead: input?.lead || input?.leads || "",
    unit: input?.unit || "",
    source: input?.source || "Apple Health ECG",
    fileName: input?.fileName || input?.filename || "",
    sampleCount: finite(input?.sampleCount ?? input?.waveformCount ?? input?.samples),
    quality: finite(input?.quality ?? input?.qualityScore),
    qualityEstimated: Boolean(input?.qualityEstimated),
    qualityMethod: input?.qualityMethod || "",
    qualityDetails: input?.qualityDetails || null,
    notes: input?.notes || input?.note || "",
    isDemo: Boolean(input?.isDemo),
  };
}

function normalizeStoredRhythmRecord(input) {
  return normalizeRhythmRecord(input);
}

function statePayload() {
  return {
    version: 2,
    readings: state.readings,
    logs: state.logs,
    rhythmRecords: state.rhythmRecords,
  };
}

function openStateDatabase() {
  if (!window.indexedDB) return Promise.reject(new Error("当前浏览器不支持 IndexedDB"));
  return new Promise((resolve, reject) => {
    const request = window.indexedDB.open(STORAGE_DB_NAME, STORAGE_DB_VERSION);
    request.onupgradeneeded = () => request.result.createObjectStore(STORAGE_STORE);
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error || new Error("无法打开本机数据库"));
  });
}

async function readIndexedState() {
  const database = await openStateDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction(STORAGE_STORE, "readonly");
    const request = transaction.objectStore(STORAGE_STORE).get("state");
    request.onsuccess = () => { database.close(); resolve(request.result || null); };
    request.onerror = () => { database.close(); reject(request.error || new Error("无法读取本机数据库")); };
  });
}

async function writeIndexedState(payload) {
  const database = await openStateDatabase();
  return new Promise((resolve, reject) => {
    const transaction = database.transaction(STORAGE_STORE, "readwrite");
    transaction.objectStore(STORAGE_STORE).put(payload, "state");
    transaction.oncomplete = () => { database.close(); resolve(); };
    transaction.onerror = () => { database.close(); reject(transaction.error || new Error("无法保存本机数据库")); };
    transaction.onabort = () => { database.close(); reject(transaction.error || new Error("无法保存本机数据库")); };
  });
}

function restoreState(saved) {
  if (!saved || !Array.isArray(saved.readings) || !Array.isArray(saved.logs)) return false;
  const normalizedReadings = saved.readings.map(normalizeStoredReading);
  const normalizedLogs = saved.logs.map(normalizeLog);
  const normalizedRhythmRecords = Array.isArray(saved.rhythmRecords)
    ? saved.rhythmRecords.map(normalizeStoredRhythmRecord)
    : [];
  state.readings = uniqueRecords(normalizedReadings, readingDataKey);
  state.logs = uniqueRecords(normalizedLogs, logDataKey);
  state.rhythmRecords = uniqueRecords(normalizedRhythmRecords, rhythmDataKey);
  const removedDuplicates = (normalizedReadings.length - state.readings.length)
    + (normalizedLogs.length - state.logs.length)
    + (normalizedRhythmRecords.length - state.rhythmRecords.length);
  restoredDuplicateCount += removedDuplicates;
  const hasRealData = state.readings.some((reading) => !reading.isDemo)
    || state.logs.some((log) => !log.isDemo)
    || state.rhythmRecords.some((record) => !record.isDemo);
  if (!hasRealData && (state.readings.length || state.logs.length || state.rhythmRecords.length)) {
    state.readings = [];
    state.logs = [];
    state.rhythmRecords = [];
    persist();
  }
  state.readings.forEach((reading) => {
    if (String(reading.time).includes("${")) reading.time = "07:00";
  });
  const unscoredAppleReadings = state.readings.filter((reading) => (
    reading.quality === null
    && String(reading.label || "").startsWith("Apple Health")
  ));
  if (unscoredAppleReadings.length) {
    applyQuantityQuality(unscoredAppleReadings);
    persist();
  }
  if (removedDuplicates > 0 && !unscoredAppleReadings.length) persist();
  return true;
}

async function loadState() {
  try {
    const saved = JSON.parse(localStorage.getItem(STORAGE_KEY) || "null");
    if (saved?.storage === "indexeddb") {
      storageMode = "indexedDB";
      if (restoreState(await readIndexedState())) return;
    } else if (restoreState(saved)) {
      return;
    }
  } catch (error) {
    console.warn("Unable to load local HRV data", error);
  }
  state.readings = [];
  state.logs = [];
  state.rhythmRecords = [];
  persist();
}

function persist() {
  const payload = statePayload();
  if (storageMode === "indexedDB") {
    void writeIndexedState(payload).catch((error) => console.warn("Unable to save local HRV data", error));
    return;
  }
  try {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(payload));
  } catch (error) {
    const isQuotaError = error?.name === "QuotaExceededError" || error?.code === 22;
    if (!isQuotaError || !window.indexedDB) throw error;
    storageMode = "indexedDB";
    try {
      localStorage.removeItem(STORAGE_KEY);
      localStorage.setItem(STORAGE_KEY, JSON.stringify({ version: 2, storage: "indexeddb" }));
    } catch (markerError) {
      console.warn("Unable to mark IndexedDB storage", markerError);
    }
    void writeIndexedState(payload).catch((indexedError) => console.warn("Unable to save local HRV data", indexedError));
  }
}

function hasDemoData() {
  return state.readings.some((reading) => reading.isDemo) || state.logs.some((log) => log.isDemo);
}

function showToast(message) {
  const element = $("#toast");
  element.textContent = message;
  element.classList.add("is-visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => element.classList.remove("is-visible"), 2600);
}

function metricSummary(metric, target = dayKey()) {
  return summary(state.readings, metric, target);
}

function metricDisplay(result, metric) {
  return result.value ?? result.latest?.[metric] ?? null;
}

function latestToday() {
  return sortReadings(state.readings.filter((reading) => reading.date === dayKey()))[0] || null;
}

function isUsableMetricReading(reading, metric) {
  const value = finite(reading?.[metric]);
  if (value === null || value <= 0) return false;
  const quality = finite(reading.quality);
  if (quality !== null && quality < 80) return false;
  if (String(reading.label || "").includes("运动后")) return false;
  const duration = finite(reading.duration);
  return duration === null || duration >= 60;
}

function preferredHrvMetric(target = dayKey()) {
  const todayHas = (metric) => state.readings.some((reading) => reading.date === target && isUsableMetricReading(reading, metric));
  if (todayHas("rmssd")) return "rmssd";
  if (todayHas("sdnn")) return "sdnn";

  const start = dateOffset(target, -30);
  const coveredDays = (metric) => new Set(
    state.readings
      .filter((reading) => reading.date >= start && reading.date <= target && isUsableMetricReading(reading, metric))
      .map((reading) => reading.date),
  ).size;
  return coveredDays("sdnn") > coveredDays("rmssd") ? "sdnn" : "rmssd";
}

function hrvMetricLabel(metric) {
  return metric === "sdnn" ? "HRV（SDNN）" : "HRV（RMSSD）";
}

function trendScore(rmssd, rhr) {
  if (rmssd.baseline === null && rhr.baseline === null) return null;
  const hrvDelta = rmssd.delta ?? 0;
  const rhrDelta = rhr.delta ?? 0;
  return Math.round(Math.max(0, Math.min(100, 50 + hrvDelta * 0.85 - rhrDelta * 0.75)));
}

function signalCopy(score, rmssd, rhr) {
  if (score === null) {
    return {
      title: "还需要几天个人数据",
      copy: `目前已有 ${Math.max(rmssd.days, rhr.days)} 个有效测量日，至少积累 7 个不同日期后才会显示个人基线。`,
      pill: "建立基线",
      status: "amber",
    };
  }
  if (score >= 68) return { title: "接近或高于你的近期水平", copy: "今天的 HRV 和静息心率整体在个人基线附近或更好，可以按平常节奏安排。", pill: "平稳", status: "green" };
  if (score <= 38) return { title: "低于你的近期水平", copy: "先结合睡眠、训练和身体感受看趋势。单次下降不代表一定有问题，今天可以给恢复留余地。", pill: "留意背景", status: "red" };
  return { title: "在你的个人范围内", copy: "信号和个人基线有一些波动。继续用相近的时间和姿势测量，趋势会更有参考价值。", pill: "正常波动", status: "amber" };
}

function pressureViewCopy(result) {
  if (result.status === "insufficient") {
    const days = result.days || 0;
    return {
      title: "还需要几天个人数据",
      copy: `当前只有 ${days} 个有效历史测量日，至少需要 ${result.requiredDays} 个不同日期后才会估算生理压力趋势。`,
    };
  }
  const base = result.status === "elevated"
    ? "今天的组合信号显示生理负荷偏高，先结合睡眠、训练和身体感受看趋势。"
    : result.status === "low"
      ? "目前没有明显的生理压力升高信号，可以按身体感受安排今天。"
      : "目前的生理信号接近个人基线，保持相近的测量时间和姿势即可。";
  const reasons = result.reasons?.length ? `依据：${result.reasons.join("；")}。` : "";
  const limited = result.confidence === "limited"
    ? `当前只有 ${result.hrvMetric.toUpperCase()} 或静息心率可用于比较，结论更适合看趋势。`
    : "";
  return { title: `${result.label}趋势`, copy: `${base} ${reasons} ${limited}`.trim() };
}

function renderPressureTrend(result) {
  const view = pressureViewCopy(result);
  const pill = $("#pressure-pill");
  const level = $("#pressure-level");
  const score = $("#pressure-score");
  const title = $("#pressure-title");
  const copy = $("#pressure-copy");
  const levelBox = $(".pressure-level-box");
  const statusClass = result.status === "elevated" ? " is-red" : result.status === "insufficient" ? " is-amber" : "";

  pill.textContent = result.label;
  pill.className = `status-pill${statusClass}`;
  level.textContent = result.label;
  score.textContent = result.score === null ? "—" : `生理压力指数 ${result.score}/100`;
  title.textContent = view.title;
  copy.textContent = view.copy;
  levelBox.className = `pressure-level-box pressure-${result.status}`;

  const hrvDelta = result.deltas?.[result.hrvMetric];
  $("#pressure-hrv-delta").textContent = hrvDelta === null || hrvDelta === undefined
    ? "—"
    : `${result.hrvMetric.toUpperCase()} ${formatSigned(hrvDelta)}`;
  $("#pressure-rhr-delta").textContent = result.rhrDeltaBpm === null || result.rhrDeltaBpm === undefined
    ? "—"
    : formatSigned(result.rhrDeltaBpm, " bpm");
  $("#pressure-days").textContent = result.days ? `${result.days} 天` : "—";
}

function renderOverview() {
  const today = dayKey();
  const hrvMetric = preferredHrvMetric(today);
  const hrv = metricSummary(hrvMetric, today);
  const sdnn = metricSummary("sdnn", today);
  const rhr = metricSummary("rhr", today);
  const latest = latestToday();
  const hrvValue = metricDisplay(hrv, hrvMetric);
  const sdnnValue = metricDisplay(sdnn, "sdnn");
  const rhrValue = metricDisplay(rhr, "rhr");

  $("#today-label").textContent = formatLongDate(today);
  $("#hrv-card-label").textContent = hrvMetricLabel(hrvMetric);
  $("#today-hrv-value").textContent = formatNumber(hrvValue, 1);
  $("#today-sdnn").textContent = formatNumber(sdnnValue, 1);
  $("#today-rhr").textContent = formatNumber(rhrValue, 1);
  $("#hrv-baseline").textContent = hrv.baseline === null ? `积累 ${hrv.days}/7 天` : `${formatNumber(hrv.baseline, 1)} ms`;
  $("#rhr-baseline").textContent = rhr.baseline === null ? `积累 ${rhr.days}/7 天` : `${formatNumber(rhr.baseline, 1)} bpm`;
  const latestQuality = latest ? measurementQualityDisplay(latest) : null;
  $("#today-quality").textContent = latestQuality?.text || "—";
  $("#today-quality").title = latestQuality?.title || "暂无测量质量信息";

  const score = trendScore(hrv, rhr);
  const signal = signalCopy(score, hrv, rhr);
  const pressure = pressureTrend(state.readings, today);
  $("#readiness-score").textContent = score === null ? "—" : String(score);
  $("#readiness-status").textContent = signal.title;
  $("#readiness-change").textContent = hrv.delta === null ? "—" : `HRV ${formatSigned(hrv.delta)}`;
  $("#signal-ring-value").textContent = score === null ? "—" : String(score);
  $("#signal-title").textContent = signal.title;
  $("#signal-copy").textContent = signal.copy;
  $("#signal-pill").textContent = signal.pill;
  $("#signal-pill").className = `status-pill${signal.status === "amber" ? " is-amber" : signal.status === "red" ? " is-red" : ""}`;
  const ringValue = score === null ? 0 : score;
  $("#signal-ring").style.background = `conic-gradient(var(--blue) 0 ${ringValue}%, #e8edf1 ${ringValue}% 100%)`;
  $("#signal-hrv-delta").textContent = hrv.delta === null ? "—" : formatSigned(hrv.delta);
  $("#signal-rhr-delta").textContent = rhr.delta === null ? "—" : formatSigned(rhr.delta);
  $("#signal-freshness").textContent = latest ? `${formatDate(latest.date)} ${latest.time || ""}` : "暂无测量";
  renderPressureTrend(pressure);

  const range = Number($("#range-select")?.value || 14);
  renderTrendChart(range, hrvMetric);
  renderRecentReadings();
  renderContext();
}

function dailyMedian(metric, date) {
  const result = summary(state.readings, metric, date);
  return result.value ?? null;
}

function renderTrendChart(range, metric = preferredHrvMetric()) {
  const today = dayKey();
  const metricLabel = hrvMetricLabel(metric);
  const days = Array.from({ length: range }, (_, index) => dateOffset(today, -(range - 1 - index)));
  const points = days.map((date) => ({ date, value: dailyMedian(metric, date) }));
  const values = points.map((point) => point.value).filter((value) => value !== null);
  const baseline = metricSummary(metric, today).baseline;
  const chart = $("#trend-chart");
  $("#chart-metric-label").textContent = metricLabel.replace("HRV（", "").replace("）", "");
  if (!values.length) {
    chart.innerHTML = `<div class="empty-state">暂无足够的 ${metricLabel} 数据</div>`;
    $("#chart-summary").textContent = "导入或录入测量后显示趋势";
    return;
  }
  const width = 760;
  const height = 250;
  const pad = { left: 42, right: 14, top: 16, bottom: 30 };
  const min = Math.max(0, Math.floor(Math.min(...values, baseline ?? Infinity) - 8));
  const max = Math.ceil(Math.max(...values, baseline ?? -Infinity) + 8);
  const x = (index) => pad.left + (index * (width - pad.left - pad.right)) / Math.max(1, points.length - 1);
  const y = (value) => pad.top + ((max - value) * (height - pad.top - pad.bottom)) / Math.max(1, max - min);
  const yTicks = [0, 1, 2, 3].map((index) => min + ((max - min) * index) / 3);
  const linePoints = points.filter((point) => point.value !== null).map((point) => `${x(points.indexOf(point)).toFixed(1)},${y(point.value).toFixed(1)}`);
  const line = linePoints.length > 1 ? `<polyline points="${linePoints.join(" ")}" fill="none" stroke="#2d6cdf" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>` : "";
  const circles = points.map((point, index) => point.value === null ? "" : `<circle cx="${x(index).toFixed(1)}" cy="${y(point.value).toFixed(1)}" r="4" fill="#fff" stroke="#2d6cdf" stroke-width="2"/>`).join("");
  const grid = yTicks.map((tick) => `<line x1="${pad.left}" x2="${width - pad.right}" y1="${y(tick).toFixed(1)}" y2="${y(tick).toFixed(1)}" stroke="#e6ebee"/><text x="${pad.left - 9}" y="${(y(tick) + 4).toFixed(1)}" text-anchor="end" fill="#80909b" font-size="11">${Math.round(tick)}</text>`).join("");
  const xLabels = points.map((point, index) => index % Math.max(1, Math.ceil(points.length / 5)) === 0 ? `<text x="${x(index).toFixed(1)}" y="${height - 6}" text-anchor="middle" fill="#80909b" font-size="11">${escapeHTML(formatDate(point.date))}</text>` : "").join("");
  const baselineLine = baseline === null ? "" : `<line x1="${pad.left}" x2="${width - pad.right}" y1="${y(baseline).toFixed(1)}" y2="${y(baseline).toFixed(1)}" stroke="#a9b5bd" stroke-width="2" stroke-dasharray="5 5"/>`;
  chart.innerHTML = `<svg viewBox="0 0 ${width} ${height}" role="img" aria-label="${metricLabel} 近 ${range} 天趋势">${grid}${baselineLine}${line}${circles}${xLabels}</svg>`;
  const last = values[values.length - 1];
  $("#chart-summary").textContent = `${metricLabel} 最近测量 ${formatNumber(last, 1)} ms${baseline === null ? "" : `，基线 ${formatNumber(baseline, 1)} ms`}`;
}

function renderAppleHealthOverviewChart(summary) {
  const trend = Array.isArray(summary?.hrvTrend) ? summary.hrvTrend : [];
  const baseline = finite(summary?.hrvBaseline);
  const values = trend.map((point) => finite(point?.value)).filter((value) => value !== null);
  if (!values.length) return `<div class="health-overview-empty">这份导出中没有可绘制的 HRV 趋势</div>`;
  const width = 420;
  const height = 98;
  const pad = { left: 8, right: 8, top: 8, bottom: 8 };
  const allValues = baseline === null ? values : [...values, baseline];
  const min = Math.max(0, Math.floor(Math.min(...allValues) - 4));
  const max = Math.ceil(Math.max(...allValues) + 4);
  const x = (index) => pad.left + (index * (width - pad.left - pad.right)) / Math.max(1, trend.length - 1);
  const y = (value) => pad.top + ((max - value) * (height - pad.top - pad.bottom)) / Math.max(1, max - min);
  const linePoints = trend
    .map((point, index) => ({ point, index, value: finite(point?.value) }))
    .filter((item) => item.value !== null)
    .map((item) => `${x(item.index).toFixed(1)},${y(item.value).toFixed(1)}`);
  const dots = linePoints.map((value) => {
    const [cx, cy] = value.split(",");
    return `<circle class="ho-dot" cx="${cx}" cy="${cy}" r="3"/>`;
  }).join("");
  const lastPoint = trend.map((point, index) => ({ point, index, value: finite(point?.value) })).filter((item) => item.value !== null).at(-1);
  const baselineValue = baseline || 0;
  return `<svg class="health-overview-chart" viewBox="0 0 ${width} ${height}" role="img" aria-label="最近 ${trend.length} 个有记录日期的 HRV 趋势">
    <line class="ho-grid" x1="${pad.left}" x2="${width - pad.right}" y1="${y(max).toFixed(1)}" y2="${y(max).toFixed(1)}"/>
    <line class="ho-grid" x1="${pad.left}" x2="${width - pad.right}" y1="${y((min + max) / 2).toFixed(1)}" y2="${y((min + max) / 2).toFixed(1)}"/>
    <line class="ho-grid" x1="${pad.left}" x2="${width - pad.right}" y1="${y(min).toFixed(1)}" y2="${y(min).toFixed(1)}"/>
    ${baseline === null ? "" : `<line class="ho-baseline" x1="${pad.left}" x2="${width - pad.right}" y1="${y(baselineValue).toFixed(1)}" y2="${y(baselineValue).toFixed(1)}"/>`}
    ${linePoints.length > 1 ? `<polyline class="ho-line" points="${linePoints.join(" ")}"/>` : ""}
    ${dots}
  </svg>
  <div class="health-overview-trend-meta"><span>${escapeHTML(formatDate(trend[0]?.date))} → ${escapeHTML(formatDate(lastPoint?.point?.date))}</span><span>${baseline === null ? "暂无常驻基线" : `个人基线 ${formatNumber(baseline, 1)} ms`}</span></div>`;
}

function renderAppleHealthOverview() {
  const body = $("#apple-health-overview-body");
  const datePill = $("#apple-health-overview-date");
  if (!body || !datePill) return;
  const summary = appleHealthOverview;
  if (!summary) {
    datePill.textContent = "暂无汇总";
    body.innerHTML = `<div class="health-overview-empty">还没有读取到 Apple Health 汇总文件。真实导入逻辑不受影响。</div>`;
    return;
  }
  const pressureScore = finite(summary.pressureScore);
  const pressureBarWidth = pressureScore === null ? 0 : Math.max(4, Math.min(100, 100 - (pressureScore || 0)));
  const sleepScore = finite(summary.sleepScore);
  const steps = finite(summary.stepsToday);
  const daylight = finite(summary.daylightMinutesToday);
  const latestHrv = finite(summary.latestHRV);
  datePill.textContent = summary.date ? formatDate(summary.date) : "Apple Health";
  body.innerHTML = `
    <article class="health-overview-trend">
      <div class="health-overview-trend-head"><span>HRV 趋势 · RMSSD</span><strong>${formatNumber(latestHrv, 1)} <small>ms</small></strong></div>
      ${renderAppleHealthOverviewChart(summary)}
    </article>
    <article class="health-overview-card is-pressure">
      <div class="ho-label"><span>生理压力</span><i>∿</i></div>
      <strong>${pressureScore === null ? "—" : formatNumber(pressureScore)} <small>/100</small></strong>
      <p>${escapeHTML(summary.pressureLabel || "趋势估算")}</p>
      <div class="ho-bar"><i style="width:${pressureBarWidth}%"></i></div>
    </article>
    <article class="health-overview-card is-sleep">
      <div class="ho-label"><span>睡眠评分</span><i>☾</i></div>
      <strong>${sleepScore === null ? "—" : formatNumber(sleepScore)} <small>分</small></strong>
      <p>${escapeHTML(summary.sleepDurationText || (finite(summary.sleepDurationHours) === null ? "昨夜暂无" : `${formatNumber(summary.sleepDurationHours, 1)} 小时`))} · 本地估算</p>
      <div class="ho-bar"><i style="width:${Math.max(4, Math.min(100, sleepScore ?? 0))}%"></i></div>
    </article>
    <article class="health-overview-card is-steps">
      <div class="ho-label"><span>今日步数</span><i>⌁</i></div>
      <strong>${steps === null ? "—" : formatNumber(steps)} <small>步</small></strong>
      <p>Apple Health 当日累计</p>
      <div class="ho-bar"><i style="width:${Math.max(4, Math.min(100, steps === null ? 0 : (steps / 10000) * 100))}%"></i></div>
    </article>
    <article class="health-overview-card is-daylight">
      <div class="ho-label"><span>晒太阳</span><i>☼</i></div>
      <strong>${daylight === null ? "—" : formatNumber(daylight)} <small>分钟</small></strong>
      <p>Time in Daylight</p>
      <div class="ho-bar"><i style="width:${Math.max(4, Math.min(100, daylight === null ? 0 : (daylight / 60) * 100))}%"></i></div>
    </article>`;
}

async function loadAppleHealthOverview() {
  if (appleHealthOverviewRequested) return;
  appleHealthOverviewRequested = true;
  try {
    const response = await fetch("./apple-health-summary.json", { cache: "no-store" });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const payload = await response.json();
    if (!payload || typeof payload !== "object" || Array.isArray(payload)) throw new Error("汇总文件格式不正确");
    appleHealthOverview = payload;
    renderAppleHealthOverview();
  } catch (error) {
    console.warn("Unable to load Apple Health summary", error);
    appleHealthOverview = null;
    renderAppleHealthOverview();
  }
}

function median(values) {
  const sorted = [...values].sort((a, b) => a - b);
  if (!sorted.length) return null;
  const middle = Math.floor(sorted.length / 2);
  return sorted.length % 2 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2;
}

function renderRecentReadings() {
  const readings = sortReadings().slice(0, 5);
  const container = $("#recent-readings");
  if (!readings.length) {
    container.innerHTML = `<div class="empty-state">还没有测量记录</div>`;
    return;
  }
  container.innerHTML = readings.map((reading) => {
    const metrics = [
      ["rmssd", "RMSSD", "ms"],
      ["sdnn", "SDNN", "ms"],
      ["heartRate", "心率", "bpm"],
      ["rhr", "静息心率", "bpm"],
    ];
    const [metric, metricLabel, unit] = metrics.find(([key]) => finite(reading[key]) !== null) || ["", "", ""];
    const value = metric ? finite(reading[metric]) : null;
    return `<div class="reading-row">
    <div class="reading-time">${escapeHTML(formatDate(reading.date))}<br>${escapeHTML(reading.time || "")}</div>
    <div><div class="reading-title">${escapeHTML(reading.label || "测量")}</div><div class="reading-meta">${escapeHTML(reading.source || "本地")}${reading.notes ? ` · ${escapeHTML(reading.notes)}` : ""}</div></div>
    <div class="reading-value">${formatNumber(value, 1)} <small>${metricLabel ? `${metricLabel} · ${unit}` : ""}</small></div>
  </div>`;
  }).join("");
}

function renderContext() {
  const today = dayKey();
  const recentLogs = sortLogs().filter((log) => log.date >= dateOffset(today, -6)).slice(0, 4);
  const seven = state.logs.filter((log) => log.date >= dateOffset(today, -6));
  const sleep = seven.map((log) => finite(log.sleep)).filter((value) => value !== null);
  const energy = seven.map((log) => finite(log.energy)).filter((value) => value !== null);
  $("#context-summary").innerHTML = [
    ["睡眠", sleep.length ? `${formatNumber(sleep.reduce((a, b) => a + b, 0) / sleep.length, 1)}h` : "—"],
    ["能量", energy.length ? `${formatNumber(energy.reduce((a, b) => a + b, 0) / energy.length, 1)}/5` : "—"],
    ["日志", `${seven.length} 天`],
  ].map(([label, value]) => `<div class="context-stat"><span>${label}</span><strong>${value}</strong></div>`).join("");
  $("#context-log-list").innerHTML = recentLogs.length ? recentLogs.map((log) => `<div class="context-log"><span>${escapeHTML(formatDate(log.date))}</span><strong>${escapeHTML(log.training || "无训练")} · ${escapeHTML(log.caffeine || "无咖啡因")}</strong></div>`).join("") : `<div class="empty-state">还没有生活日志</div>`;
}

function measurementQualityDisplay(reading) {
  const quality = finite(reading.quality);
  const isQuantityCheck = reading.qualityKind === "quantity-check"
    || String(reading.qualityMethod || "").includes("Apple Health");
  if (isQuantityCheck) {
    const title = `${reading.qualityMethod || "Apple Health 数值检查"}。该记录只有最终数值，没有原始 RR 间期或 ECG 波形；这里不能判断传感器信号质量。${quality === null ? "当前没有可计算的记录检查分。" : `记录检查分：${formatQuality(quality)}。`}`;
    if (quality === null) return { text: "无法判断", className: " is-unknown", title };
    if (quality >= 98) return { text: "仅数值", className: " is-quantity", title };
    if (quality >= 80) return { text: `数值检查 ${formatQuality(quality)}`, className: " is-quantity", title };
    return { text: `异常值 ${formatQuality(quality)}`, className: " is-warn", title };
  }
  if (quality === null) return { text: "未提供", className: " is-unknown", title: reading.qualityMethod || "没有质量字段" };
  return {
    text: `${formatQuality(quality)}${reading.qualityEstimated ? "（估算）" : ""}`,
    className: quality < 80 ? " is-warn" : reading.qualityEstimated ? " is-estimated" : "",
    title: reading.qualityMethod || "没有质量字段",
  };
}

function renderMeasurements() {
  const readings = sortReadings();
  const pageCount = Math.max(1, Math.ceil(readings.length / MEASUREMENT_PAGE_SIZE));
  measurementPage = Math.min(measurementPage, pageCount - 1);
  const start = measurementPage * MEASUREMENT_PAGE_SIZE;
  const visibleReadings = readings.slice(start, start + MEASUREMENT_PAGE_SIZE);
  $("#measurement-count").textContent = `${readings.length} 条`;
  $("#measurement-table-body").innerHTML = readings.length ? visibleReadings.map((reading) => {
    const qualityDisplay = measurementQualityDisplay(reading);
    return `<tr>
      <td><strong>${escapeHTML(formatDate(reading.date))}</strong><br><span class="muted-label">${escapeHTML(reading.time || "")}</span></td>
      <td>${escapeHTML(reading.source || "本地")}<br><span class="muted-label">${escapeHTML(reading.label || "")}</span></td>
      <td>${formatNumber(reading.rmssd, 1)} ms</td><td>${formatNumber(reading.sdnn, 1)} ms</td><td>${formatNumber(reading.heartRate, 1)} bpm</td><td>${formatNumber(reading.rhr, 1)} bpm</td>
      <td><span class="quality${qualityDisplay.className}" title="${escapeHTML(qualityDisplay.title)}">${escapeHTML(qualityDisplay.text)}</span></td>
      <td><button class="delete-button" data-delete-reading="${escapeHTML(reading.id)}">删除</button></td>
    </tr>`;
  }).join("") : `<tr><td colspan="8"><div class="empty-state">还没有测量记录</div></td></tr>`;
  const pagination = $("#measurement-pagination");
  if (!readings.length || pageCount === 1) {
    pagination.innerHTML = "";
    return;
  }
  const end = Math.min(start + MEASUREMENT_PAGE_SIZE, readings.length);
  pagination.innerHTML = `
    <span>显示 ${start + 1}–${end} / ${readings.length}</span>
    <button class="pagination-button" data-measurement-page="${measurementPage - 1}" aria-label="上一页" title="上一页" ${measurementPage === 0 ? "disabled" : ""}>‹</button>
    <button class="pagination-button" data-measurement-page="${measurementPage + 1}" aria-label="下一页" title="下一页" ${measurementPage === pageCount - 1 ? "disabled" : ""}>›</button>`;
}

function renderRhythmRecords() {
  const records = sortRhythmRecords();
  const count = $("#rhythm-record-count");
  const body = $("#rhythm-table-body");
  if (!count || !body) return;
  count.textContent = `${records.length} 条`;
  body.innerHTML = records.length ? records.map((record) => {
    const quality = finite(record.quality);
    const qualityText = quality === null
      ? "未提供"
      : `${formatQuality(quality)}${record.qualityEstimated ? "（估算）" : ""}`;
    const qualityTitle = record.qualityMethod || "没有质量字段";
    return `<tr>
    <td><strong>${escapeHTML(formatDate(record.date))}</strong><br><span class="muted-label">${escapeHTML(record.time || "")}</span></td>
    <td><span class="rhythm-classification">${escapeHTML(record.classification || "未提供")}</span></td>
    <td>${escapeHTML(record.symptoms || "—")}</td>
    <td>${escapeHTML(record.device || "—")}</td>
    <td>${escapeHTML(record.sampleRate || "—")}</td>
    <td>${escapeHTML(record.lead || "—")}</td>
    <td>${record.sampleCount === null ? "—" : escapeHTML(record.sampleCount)}</td>
    <td><span class="quality${quality === null ? " is-unknown" : quality < 80 ? " is-warn" : " is-estimated"}" title="${escapeHTML(qualityTitle)}">${escapeHTML(qualityText)}</span></td>
    <td><button class="delete-button" data-delete-rhythm="${escapeHTML(record.id)}">删除</button></td>
  </tr>`;
  }).join("") : `<tr><td colspan="9"><div class="empty-state">还没有心电图 / 心律记录</div></td></tr>`;
}

function renderJournal() {
  const logs = sortLogs();
  const lastSeven = logs.filter((log) => log.date >= dateOffset(dayKey(), -6));
  const average = (field) => {
    const values = lastSeven.map((log) => finite(log[field])).filter((value) => value !== null);
    return values.length ? values.reduce((a, b) => a + b, 0) / values.length : null;
  };
  $("#journal-sleep-average").textContent = average("sleep") === null ? "—" : `${formatNumber(average("sleep"), 1)} h`;
  $("#journal-energy-average").textContent = average("energy") === null ? "—" : `${formatNumber(average("energy"), 1)} / 5`;
  $("#journal-coverage").textContent = `${new Set(state.readings.map((reading) => reading.date)).size} / ${new Set(logs.map((log) => log.date)).size}`;
  $("#log-count").textContent = `${logs.length} 条`;
  $("#journal-table-body").innerHTML = logs.length ? logs.map((log) => `<tr>
    <td><strong>${escapeHTML(formatDate(log.date))}</strong></td><td>${formatNumber(log.sleep, 1)} h</td><td>${formatNumber(log.energy)}</td><td>${formatNumber(log.mood)}</td>
    <td>${escapeHTML(log.training || "无")}</td><td>${escapeHTML(log.caffeine || "无")}</td><td title="${escapeHTML(log.note || "")}">${escapeHTML(log.note || "—")}</td>
    <td><button class="delete-button" data-delete-log="${escapeHTML(log.id)}">删除</button></td>
  </tr>`).join("") : `<tr><td colspan="8"><div class="empty-state">还没有生活日志</div></td></tr>`;
}

function renderAll() {
  $("#demo-ribbon").hidden = !hasDemoData();
  renderOverview();
  renderAppleHealthOverview();
  renderMeasurements();
  renderRhythmRecords();
  renderJournal();
}

function setView(view) {
  $$(".tab").forEach((tab) => tab.classList.toggle("is-active", tab.dataset.view === view));
  $$(".view").forEach((section) => section.classList.toggle("is-visible", section.id === `view-${view}`));
  window.scrollTo({ top: 0, behavior: "smooth" });
}

function setMeasureMode(mode) {
  measureMode = mode;
  $$("[data-measure-mode]").forEach((button) => button.classList.toggle("is-active", button.dataset.measureMode === mode));
  $("#metrics-entry").classList.toggle("is-hidden", mode !== "metrics");
  $("#rr-entry").classList.toggle("is-hidden", mode !== "rr");
}

function openDialog(dialogId) {
  const dialog = $(`#${dialogId}`);
  if (typeof dialog.showModal === "function") dialog.showModal();
  else dialog.setAttribute("open", "");
}

function closeDialogs() {
  $$("dialog").forEach((dialog) => {
    if (dialog.open) dialog.close();
  });
}

function openMeasurement(mode = "metrics") {
  const form = $("#measurement-form");
  form.reset();
  form.elements.date.value = dayKey();
  const now = new Date();
  form.elements.time.value = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
  form.elements.quality.value = "";
  setMeasureMode(mode);
  openDialog("measurement-dialog");
}

function openLog() {
  const form = $("#log-form");
  form.reset();
  form.elements.date.value = dayKey();
  openDialog("log-dialog");
}

function saveMeasurement(form) {
  const data = new FormData(form);
  const reading = {
    id: uid("reading"),
    date: data.get("date"),
    time: data.get("time"),
    source: data.get("source"),
    label: data.get("label"),
    quality: finite(data.get("quality")),
    notes: data.get("notes") || "",
    isDemo: false,
  };
  if (!reading.date || !reading.time) throw new Error("请填写日期和时间");
  if (measureMode === "rr") {
    const result = analyzeRR(data.get("rrIntervals"));
    if (!result.enough || result.rmssd === null) throw new Error("有效 RR 间期不足，建议粘贴至少 30 个间期");
    reading.rmssd = Number(result.rmssd.toFixed(2));
    reading.sdnn = Number(result.sdnn.toFixed(2));
    reading.pnn50 = Number(result.pnn50.toFixed(2));
    reading.rhr = Number(result.meanHR.toFixed(2));
    reading.quality = Math.min(reading.quality ?? 100, result.quality);
    reading.duration = Number(result.duration.toFixed(2));
    reading.rrCount = result.count;
    reading.rrValidCount = result.validCount;
  } else {
    reading.rmssd = finite(data.get("rmssd"));
    reading.sdnn = finite(data.get("sdnn"));
    reading.rhr = finite(data.get("rhr"));
    if (reading.rmssd === null && reading.sdnn === null && reading.rhr === null) throw new Error("至少填写一个指标");
  }
  state.readings.push(reading);
  persist();
  closeDialogs();
  renderAll();
  showToast("测量已保存到本机");
}

function saveLog(form) {
  const data = new FormData(form);
  if (!data.get("date")) throw new Error("请填写日期");
  state.logs.push(normalizeLog({
    id: uid("log"),
    date: data.get("date"),
    sleep: data.get("sleep"),
    energy: data.get("energy"),
    mood: data.get("mood"),
    training: data.get("training"),
    caffeine: data.get("caffeine"),
    note: data.get("note"),
  }));
  persist();
  closeDialogs();
  renderAll();
  showToast("生活日志已保存到本机");
}

function splitCSVLine(line) {
  const cells = [];
  let cell = "";
  let quoted = false;
  for (let index = 0; index < line.length; index += 1) {
    const char = line[index];
    if (char === '"' && line[index + 1] === '"' && quoted) { cell += '"'; index += 1; continue; }
    if (char === '"') { quoted = !quoted; continue; }
    if (char === "," && !quoted) { cells.push(cell.trim()); cell = ""; continue; }
    cell += char;
  }
  cells.push(cell.trim());
  return cells;
}

function parseCSV(text) {
  const lines = text.replace(/^\uFEFF/u, "").split(/\r?\n/u).filter((line) => line.trim());
  if (lines.length < 2) throw new Error("CSV 至少需要一行表头和一行数据");
  const header = splitCSVLine(lines[0]).map((value) => value.toLowerCase());
  return lines.slice(1).map((line) => {
    const cells = splitCSVLine(line);
    return Object.fromEntries(header.map((key, index) => [key, cells[index] ?? ""]));
  });
}

function parseAppleHealthECGCSV(text, fileName = "") {
  const metadata = {};
  const samples = [];
  let waveformStarted = false;
  let waveformTotal = 0;
  text.replace(/^\uFEFF/u, "").split(/\r?\n/u).forEach((line) => {
    const trimmed = line.trim();
    if (!trimmed) return;
    const separator = trimmed.indexOf(",");
    if (separator > -1) {
      const key = trimmed.slice(0, separator).trim();
      const value = trimmed.slice(separator + 1).trim().replace(/^"|"$/gu, "").replaceAll('""', '"');
      if (key) metadata[key] = value;
      return;
    }
    const value = finite(trimmed);
    if (value !== null) waveformStarted = true;
    if (waveformStarted) {
      waveformTotal += 1;
      if (value !== null) samples.push(value);
    }
  });
  const valueFor = (...keys) => keys
    .map((key) => metadata[key])
    .find((value) => value !== undefined && value !== "") || "";
  const recordedAt = valueFor("记录日期", "date", "record date");
  const classification = valueFor("分类", "classification");
  if (!recordedAt || !classification) {
    throw new Error("这不是 Apple Health 心电图 CSV");
  }
  const quality = estimateECGQuality(samples, waveformTotal);
  return normalizeRhythmRecord({
    id: `apple-health-ecg-${recordedAt}-${fileName}`,
    date: recordedAt,
    classification,
    symptoms: valueFor("症状", "symptoms"),
    device: valueFor("设备", "device"),
    softwareVersion: valueFor("软件版本", "software version"),
    sampleRate: valueFor("采样速率", "sample rate"),
    lead: valueFor("导联", "lead"),
    unit: valueFor("单位", "unit", "units"),
    sampleCount: samples.length,
    quality: quality?.score ?? null,
    qualityEstimated: Boolean(quality),
    qualityMethod: quality ? "ECG 波形估算（有效采样、振幅、平线和突变比例）" : "",
    qualityDetails: quality,
    source: "Apple Health ECG",
    fileName,
  });
}

function rowToReading(row) {
  const type = String(row.type || row.metric || row.kind || "").toLowerCase();
  const value = row.value || row.measurement || row.amount;
  const reading = {
    id: row.id || uid("import"),
    date: row.date || row.startdate || row.timestamp || row.datetime,
    time: row.time,
    source: row.source || row.sourcename || "CSV 导入",
    label: row.label || "导入测量",
    rmssd: row.rmssd,
    sdnn: row.sdnn,
    rhr: row.rhr || row.restingheartrate,
    heartRate: row.heartrate || row.heart_rate || row.hr,
    quality: row.quality,
    duration: row.duration || row.durationseconds,
    notes: row.notes || row.note,
  };
  if (type.includes("variability") || type.includes("sdnn")) reading.sdnn = value;
  if (type.includes("resting") || type.includes("restingheartrate")) reading.rhr = value;
  if (type.includes("rmssd")) reading.rmssd = value;
  if (row.rr_intervals || row.rrintervals || row.rr) {
    const result = analyzeRR(row.rr_intervals || row.rrintervals || row.rr);
    if (result.enough) {
      reading.rmssd = result.rmssd;
      reading.sdnn = result.sdnn;
      reading.rhr = result.meanHR;
      reading.duration = result.duration;
      reading.quality = Math.min(finite(row.quality) ?? 100, result.quality);
    }
  }
  return normalizeReading(reading);
}

function parseAppleHealthXML(text) {
  if (typeof DOMParser === "undefined") throw new Error("当前浏览器不支持 XML 导入");
  const documentNode = new DOMParser().parseFromString(text, "application/xml");
  if (documentNode.querySelector("parsererror")) throw new Error("Apple Health XML 格式不正确");
  const readings = [];
  const records = [...documentNode.querySelectorAll("Record")];
  records.forEach((record) => {
    const type = record.getAttribute("type") || "";
    const lowerType = type.toLowerCase();
    const isRmssd = lowerType.includes("heartratevariabilityrmssd");
    const isSdnn = lowerType.includes("heartratevariabilitysdnn");
    const isRhr = lowerType.includes("restingheartrate");
    const isHeartRate = lowerType === "hkquantitytypeidentifierheartrate";
    if (!isRmssd && !isSdnn && !isRhr && !isHeartRate) return;
    const value = finite(record.getAttribute("value"));
    if (value === null || value <= 0) return;
    const startDate = record.getAttribute("startDate") || record.getAttribute("creationDate");
    const sourceName = record.getAttribute("sourceName") || "Apple Health";
    readings.push(normalizeReading({
      id: `apple-health-${startDate || Date.now()}-${type}-${value}`,
      date: startDate,
      timestamp: startDate,
      recordType: type,
      source: sourceName,
      label: isRmssd ? "Apple Health HRV RMSSD"
        : isSdnn ? "Apple Health HRV SDNN"
          : isRhr ? "Apple Health 静息心率"
            : "Apple Health 心率",
      rmssd: isRmssd ? value : null,
      sdnn: isSdnn ? value : null,
      rhr: isRhr ? value : null,
      heartRate: isHeartRate ? value : null,
      quality: null,
      qualityTimestamp: startDate,
      qualitySource: record.getAttribute("sourceName") || "",
    }));
  });
  if (!readings.length) throw new Error("没有找到 Apple Health 的 HRV SDNN 或静息心率记录");
  return applyQuantityQuality(readings);
}

async function importFile(file) {
  let importedReadings = [];
  let importedLogs = [];
  let importedRhythmRecords = [];
  const filename = file.name.toLowerCase();
  if (filename.endsWith(".zip")) {
    const response = await fetch("/api/import/apple-health", { method: "POST", body: file });
    let payload = null;
    try { payload = await response.json(); } catch (error) { /* handled below */ }
    if (!response.ok) throw new Error(payload?.error || "Apple Health ZIP 导入失败");
    importedReadings = Array.isArray(payload?.readings) ? payload.readings.map(normalizeReading) : [];
    importedLogs = Array.isArray(payload?.logs) ? payload.logs.map(normalizeLog) : [];
    const rhythmRows = payload?.rhythmRecords || payload?.rhythms || payload?.ecgs || payload?.ecgRecords || [];
    importedRhythmRecords = Array.isArray(rhythmRows) ? rhythmRows.map(normalizeRhythmRecord) : [];
    if (!importedReadings.length && !importedRhythmRecords.length && !importedLogs.length) {
      throw new Error("ZIP 中没有找到可识别的 Apple Health 数据");
    }
  } else {
    const text = await file.text();
    if (filename.endsWith(".xml")) {
      importedReadings = parseAppleHealthXML(text);
    } else if (filename.endsWith(".json")) {
      const parsed = JSON.parse(text);
      const readings = Array.isArray(parsed) ? parsed : parsed.readings;
      if (!Array.isArray(readings)) throw new Error("JSON 中没有 readings 数组");
      importedReadings = readings.map((row) => rowToReading(row));
      importedLogs = Array.isArray(parsed.logs) ? parsed.logs.map(normalizeLog) : [];
      const rhythmRows = parsed.rhythmRecords || parsed.rhythms || parsed.ecgs || parsed.ecgRecords || [];
      importedRhythmRecords = Array.isArray(rhythmRows) ? rhythmRows.map(normalizeRhythmRecord) : [];
    } else {
      try {
        importedRhythmRecords = [parseAppleHealthECGCSV(text, file.name)];
      } catch (error) {
        importedReadings = parseCSV(text).map(rowToReading);
      }
    }
  }
  const importedRealData = importedReadings.some((reading) => !reading.isDemo)
    || importedLogs.some((log) => !log.isDemo)
    || importedRhythmRecords.some((record) => !record.isDemo);
  const removedDemo = importedRealData && hasDemoData();
  if (removedDemo) {
    state.readings = state.readings.filter((reading) => !reading.isDemo);
    state.logs = state.logs.filter((log) => !log.isDemo);
  }
  const hasFreshAppleRecords = importedReadings.some((reading) => (
    String(reading.label || "").startsWith("Apple Health")
    && (String(reading.recordType || "").trim() || /\d{2}:\d{2}:\d{2}/u.test(String(reading.timestamp || "")))
  ));
  const legacyAppleCount = state.readings.filter(isLegacyAppleReading).length;
  const replacedLegacyApple = Boolean(hasFreshAppleRecords && legacyAppleCount);
  if (replacedLegacyApple) {
    state.readings = state.readings.filter((reading) => !isLegacyAppleReading(reading));
  }
  const addedReadings = appendUnique(state.readings, importedReadings, readingDataKey);
  const addedLogs = appendUnique(state.logs, importedLogs, logDataKey);
  const addedRhythmRecords = appendUnique(state.rhythmRecords, importedRhythmRecords, rhythmDataKey);
  persist();
  renderAll();
  const importedParts = [];
  if (addedReadings.length) importedParts.push(`${addedReadings.length} 条测量`);
  if (addedRhythmRecords.length) importedParts.push(`${addedRhythmRecords.length} 条心律记录`);
  if (addedLogs.length) importedParts.push(`${addedLogs.length} 条日志`);
  if (!importedParts.length) importedParts.push("没有新增记录");
  showToast(`已导入 ${importedParts.join("、")}${removedDemo ? "，已移除演示数据" : ""}${replacedLegacyApple ? `，已替换 ${legacyAppleCount} 条旧导入` : ""}`);
}

function exportData() {
  const payload = {
    version: 2,
    exportedAt: new Date().toISOString(),
    readings: state.readings,
    logs: state.logs,
    rhythmRecords: state.rhythmRecords,
  };
  const blob = new Blob([JSON.stringify(payload, null, 2)], { type: "application/json" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = `morning-hrv-backup-${dayKey()}.json`;
  link.click();
  URL.revokeObjectURL(link.href);
  showToast("备份已导出");
}

function clearDemo() {
  state.readings = state.readings.filter((reading) => !reading.isDemo);
  state.logs = state.logs.filter((log) => !log.isDemo);
  persist();
  renderAll();
  showToast("演示数据已清除");
}

function clearAll() {
  if (!window.confirm("确定清空本机的全部测量、心律记录和生活日志吗？此操作无法撤销。")) return;
  state.readings = [];
  state.logs = [];
  state.rhythmRecords = [];
  persist();
  renderAll();
  showToast("本机数据已清空");
}

function deleteReading(id) {
  state.readings = state.readings.filter((reading) => reading.id !== id);
  persist();
  renderAll();
  showToast("测量已删除");
}

function deleteLog(id) {
  state.logs = state.logs.filter((log) => log.id !== id);
  persist();
  renderAll();
  showToast("日志已删除");
}

function deleteRhythmRecord(id) {
  state.rhythmRecords = state.rhythmRecords.filter((record) => record.id !== id);
  persist();
  renderAll();
  showToast("心律记录已删除");
}

function wireEvents() {
  document.addEventListener("click", (event) => {
    const actionTarget = event.target.closest("[data-action]");
    const viewTarget = event.target.closest("[data-view]");
    if (viewTarget) setView(viewTarget.dataset.view);
    if (!actionTarget) return;
    const action = actionTarget.dataset.action;
    if (action === "import") $("#file-input").click();
    if (action === "export") exportData();
    if (action === "open-measurement") openMeasurement("metrics");
    if (action === "open-measurement-rr") openMeasurement("rr");
    if (action === "open-log") openLog();
    if (action === "close-dialog") closeDialogs();
    if (action === "clear-demo") clearDemo();
    if (action === "clear-all") clearAll();
  });
  document.addEventListener("click", (event) => {
    const reading = event.target.closest("[data-delete-reading]");
    const log = event.target.closest("[data-delete-log]");
    const rhythm = event.target.closest("[data-delete-rhythm]");
    if (reading) deleteReading(reading.dataset.deleteReading);
    if (log) deleteLog(log.dataset.deleteLog);
    if (rhythm) deleteRhythmRecord(rhythm.dataset.deleteRhythm);
  });
  document.addEventListener("click", (event) => {
    const mode = event.target.closest("[data-measure-mode]");
    if (mode) setMeasureMode(mode.dataset.measureMode);
    const page = event.target.closest("[data-measurement-page]");
    if (page && !page.disabled) {
      measurementPage = Number(page.dataset.measurementPage);
      renderMeasurements();
    }
  });
  $("#range-select").addEventListener("change", () => renderOverview());
  $("#file-input").addEventListener("change", async (event) => {
    const file = event.target.files?.[0];
    if (!file) return;
    try { await importFile(file); } catch (error) { showToast(error.message || "导入失败"); }
    event.target.value = "";
  });
  $("#measurement-form").addEventListener("submit", (event) => {
    event.preventDefault();
    try { saveMeasurement(event.currentTarget); } catch (error) { showToast(error.message || "无法保存测量"); }
  });
  $("#log-form").addEventListener("submit", (event) => {
    event.preventDefault();
    try { saveLog(event.currentTarget); } catch (error) { showToast(error.message || "无法保存日志"); }
  });
  $$("dialog").forEach((dialog) => dialog.addEventListener("click", (event) => {
    if (event.target === dialog) dialog.close();
  }));
}

async function init() {
  await loadState();
  wireEvents();
  renderAll();
  void loadAppleHealthOverview();
  if ("serviceWorker" in navigator) navigator.serviceWorker.register("/static/sw.js").catch(() => {});
}

init();
