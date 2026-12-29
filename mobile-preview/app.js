const tabs = [...document.querySelectorAll(".device-tab")];
const screens = [...document.querySelectorAll("[data-screen]")];
const phoneScreen = document.querySelector(".phone-screen");
const phoneViews = [...document.querySelectorAll("[data-phone-view]")];
const phoneNavButtons = [...document.querySelectorAll("[data-phone-nav]")];
const watchShell = document.querySelector(".watch-shell");
const watchButton = document.querySelector("#watch-measure");
const watchHRV = document.querySelector("#watch-hrv");
const watchDetail = document.querySelector("#watch-detail");
const watchConnection = document.querySelector("#watch-connection");
const watchSessionTitle = document.querySelector("#watch-session-title");
const watchState = document.querySelector("#watch-state");
const watchStateDetail = document.querySelector("#watch-state-detail");
const watchProgress = document.querySelector(".watch-progress");
const watchProgressValue = document.querySelector("#watch-progress-value");
const watchProgressLabel = document.querySelector("#watch-progress-label");
const watchPressureLabel = document.querySelector("#watch-pressure-label");
const watchPressureDetail = document.querySelector("#watch-pressure-detail");
const watchSpectrumMarker = document.querySelector("#watch-spectrum-marker");
const watchButtonCopy = document.querySelector(".watch-button-copy");
const watchMascotImage = document.querySelector("#watch-mascot-image");
const watchMascotFallback = document.querySelector(".watch-mascot");
const watchPages = [...document.querySelectorAll("section.watch-page[data-watch-page]")];
const watchPageDots = [...document.querySelectorAll("[data-watch-page-dot]")];
const watchCrown = document.querySelector(".watch-crown");
const watchClock = document.querySelector("#watch-clock");
const openWatch = document.querySelector("#open-watch");
const watchLaunchCopy = document.querySelector("#watch-launch-copy");
const settingsWatchCopy = document.querySelector("#settings-watch-copy");
const settingsWatchState = document.querySelector("#settings-watch-state");
const deviceStage = document.querySelector(".device-stage");
const previewHeading = document.querySelector("#preview-heading");
const demoControls = [...document.querySelectorAll("[data-demo-rmssd]")];
const demoSelectedLabel = document.querySelector("#demo-selected-label");
const watchDetailOverlay = document.querySelector("#watch-detail-overlay");
const watchDetailScroll = document.querySelector("#watch-detail-scroll");
const watchDetailBack = document.querySelector("#watch-detail-back");
const watchDetailSource = document.querySelector("#watch-detail-source");
const autoCheckStatus = document.querySelector("#auto-check-status");
const autoCheckToggle = document.querySelector("#auto-check-toggle");
const autoCheckNow = document.querySelector("#auto-check-now");
const phoneContent = document.querySelector(".phone-content");
const phoneDetailLayer = document.querySelector("#phone-detail-layer");
const phoneDetailScroll = document.querySelector("#phone-detail-scroll");
const previewDataStatus = document.querySelector("#preview-data-status");
const previewDataStatusLabel = document.querySelector("#preview-data-status-label");
const previewDemoControls = document.querySelector("#preview-demo-controls");
const previewSourceNote = document.querySelector("#preview-source-note");
const watchAiContent = document.querySelector("#watch-ai-content");
const watchAiSource = document.querySelector("#watch-ai-source");
const watchAiTime = document.querySelector("#watch-ai-time");
const watchAiRequest = document.querySelector("#watch-ai-request");
const aiCoachCard = document.querySelector("#ai-coach-card");
const aiCoachResult = document.querySelector("#ai-coach-result");
const aiCoachGenerate = document.querySelector("#ai-coach-generate");
const aiCoachSource = document.querySelector("#ai-coach-source");
const aiCoachRefresh = document.querySelector("#ai-coach-refresh");
const watchChatScroll = document.querySelector("#watch-chat-scroll");
const watchChatEmpty = document.querySelector("#watch-chat-empty");
const watchChatMessages = document.querySelector("#watch-chat-messages");
const watchChatLoading = document.querySelector("#watch-chat-loading");
const watchChatError = document.querySelector("#watch-chat-error");
const watchChatPrompts = document.querySelector("#watch-chat-prompts");
const watchChatForm = document.querySelector("#watch-chat-form");
const watchChatInput = document.querySelector("#watch-chat-input");
const watchChatSend = document.querySelector("#watch-chat-send");
const phoneConsultScroll = document.querySelector("#phone-consult-scroll");
const phoneConsultEmpty = document.querySelector("#phone-consult-empty");
const phoneConsultMessages = document.querySelector("#phone-consult-messages");
const phoneConsultLoading = document.querySelector("#phone-consult-loading");
const phoneConsultError = document.querySelector("#phone-consult-error");
const phoneConsultPrompts = document.querySelector("#phone-consult-prompts");
const phoneConsultForm = document.querySelector("#phone-consult-form");
const phoneConsultInput = document.querySelector("#phone-consult-input");
const phoneConsultSend = document.querySelector("#phone-consult-send");

let measuring = false;
let complete = false;
let measurementTimer;
let progressTimer;
let watchDetailExpanded = false;
let mascotSwapTimer;
let demoMeasurementIndex = 0;
let forcedDemoMeasurementIndex = null;
let activeWatchPage = 0;
let crownScrollAccumulator = 0;
let detailOpen = false;
let detailMode = null;
let autoCheckEnabled = true;
let autoCheckTimer = null;
let nextAutoCheckAt = null;
let lastAutoCheckAt = null;
let lastSeenAutoSampleTimestamp = null;
let pageIndicatorHideTimer = null;
let liveBridgeTimer = null;
let liveBridgeRequestInFlight = false;
let liveBridgeMisses = 0;
let liveBridgeMode = "export";
let liveSessionFingerprint = "";
let liveBridgeSequence = 0;
let liveBridgeEverReceived = false;
let selectedMood = "";
let caffeineEnabled = false;
let aiCoachResultCache = null;
let aiCoachRequestInFlight = false;
const AI_COACH_CACHE_KEY = "recovery-lab.ai-today-plan.v1";
const WATCH_CHAT_CACHE_KEY = "recovery-lab.watch-ai-chat.v1";
let watchChatMessagesState = [];
let watchChatRequestInFlight = false;
let watchChatTimeoutTimer = null;
let watchChatRequestId = null;

const mascotAssets = {
  // High and notice use expressive static stills; lower states use real GIFs.
  idle: ["./assets/mascots/lulu-idle-a.gif", "./assets/mascots/lulu-idle-b.gif"],
  measuring: ["./assets/mascots/lulu-measuring-a.gif", "./assets/mascots/lulu-measuring-b.gif"],
  high: ["./assets/mascots/lulu-high-1.jpg", "./assets/mascots/lulu-high-2.jpg", "./assets/mascots/lulu-high-3.jpg", "./assets/mascots/lulu-high-4.jpg"],
  notice: ["./assets/mascots/lulu-notice-1.jpg", "./assets/mascots/lulu-notice-2.jpg", "./assets/mascots/lulu-notice-3.jpg", "./assets/mascots/lulu-notice-4.jpg"],
  mild: ["./assets/mascots/lulu-mild-a.gif", "./assets/mascots/lulu-mild-b.gif"],
  calm: ["./assets/mascots/lulu-calm-a.gif", "./assets/mascots/lulu-calm-b.gif"],
};
const mascotLabels = {
  idle: "等待开始",
  measuring: "正在测量",
  high: "高压力 · 情绪紧绷",
  notice: "需要留意 · 状态下降",
  mild: "轻微压力",
  calm: "放松平稳",
};
const liveHealthData = {
  date: "2026-12-24",
  latestHrv: 19,
  latestHrvTimestamp: "2026-12-24 15:30:48",
  sdnn: 44,
  latestHeartRate: 82.1,
  restingHeartRate: 72,
  hrvDailyMedian: 33.2,
  baselineHrv: 26.5,
  pressureScore: 29,
  pressureStatus: "normal",
  pressureLabel: "压力偏低 · 恢复良好",
  pressureDetail: "今日中位数 33.2 ms，高于个人基线 26.5 ms",
  sourceType: "export",
  pressureBaseline: 26.5,
  trend: [30.7, 10.5, 24, 28, 28.2, 22.8, 33.1, 24, 29.5, 26.8, 21.2, 18, 33.2],
  sleepScore: 88,
  sleepDuration: "7小时10分",
  sleepDeep: "60分钟",
  sleepRem: "2小时03分",
  sleepCoreText: "4小时08分",
  sleepAwakeText: "约13分钟",
  steps: 7554,
  daylightMinutes: 24,
  daylightTimeline: [
    { range: "12:23–12:28", minutes: 5 },
    { range: "12:28–12:33", minutes: 5 },
    { range: "12:33–12:38", minutes: 2 },
    { range: "13:56–14:01", minutes: 5 },
    { range: "14:01–14:06", minutes: 5 },
    { range: "14:06–14:11", minutes: 2 },
  ],
  stepHours: [
    { hour: "01:00", steps: 2 },
    { hour: "02:00", steps: 2 },
    { hour: "09:00", steps: 1834 },
    { hour: "11:00", steps: 71 },
    { hour: "12:00", steps: 2718 },
    { hour: "13:00", steps: 2441 },
    { hour: "14:00", steps: 486 },
  ],
  hrvTrendDetails: [
    { date: "2026-12-11", value: 30.7, count: 129 },
    { date: "2026-12-12", value: 10.5, count: 4 },
    { date: "2026-12-14", value: 24.0, count: 29 },
    { date: "2026-12-15", value: 28.0, count: 94 },
    { date: "2026-12-16", value: 28.2, count: 139 },
    { date: "2026-12-17", value: 22.8, count: 56 },
    { date: "2026-12-18", value: 33.1, count: 112 },
    { date: "2026-12-19", value: 24.0, count: 3 },
    { date: "2026-12-20", value: 29.5, count: 10 },
    { date: "2026-12-21", value: 26.8, count: 137 },
    { date: "2026-12-22", value: 21.2, count: 78 },
    { date: "2026-12-23", value: 18.0, count: 49 },
    { date: "2026-12-24", value: 33.2, count: 121 },
  ],
  pressureChecks: [],
};
const manualPressureChecks = [];
const livePressureChecks = [];
const mascotRotation = Object.fromEntries(Object.keys(mascotAssets).map((key) => [key, 0]));
const demoMeasurements = [
  { rmssd: 16, heartRate: 91, validRR: "37 / 60 秒", label: "压力爆了" },
  { rmssd: 18, heartRate: 85, validRR: "40 / 60 秒", label: "注意压力" },
  { rmssd: 24, heartRate: 72, validRR: "42 / 60 秒", label: "一丝丝压力" },
  { rmssd: 42, heartRate: 58, validRR: "46 / 60 秒", label: "毫无压力" },
];

function setDevice(device, shouldFocus = true) {
  document.body.dataset.device = device;
  document.querySelector(".watch-companion")?.classList.toggle("is-visible", device === "watch");
  tabs.forEach((tab) => {
    const active = tab.dataset.device === device;
    tab.classList.toggle("is-active", active);
    tab.setAttribute("aria-selected", String(active));
  });

  screens.forEach((screen) => {
    const active = screen.dataset.screen === device;
    screen.classList.toggle("is-visible", active);
    screen.setAttribute("aria-hidden", String(!active));
  });

  deviceStage?.classList.toggle("watch-mode", device === "watch");
  if (previewHeading) {
    previewHeading.textContent = device === "watch" ? "腕上测量，翻页看今天的身体信号。" : "把身体状态，变成每天的一件小事。";
  }

  if (shouldFocus) {
    const target = document.querySelector(`[data-screen="${device}"]`);
    target?.focus({ preventScroll: true });
  }
}

function setPhoneView(view, shouldFocus = false) {
  // Switching tabs while a sleep/steps detail is open must dismiss the detail
  // page first; otherwise the old overlay stays above the new tab's content.
  if (phoneDetailLayer?.classList.contains("is-open")) closePhoneDetail({ restoreFocus: false });
  phoneContent?.scrollTo({ top: 0 });
  phoneViews.forEach((screen) => {
    const active = screen.dataset.phoneView === view;
    screen.classList.toggle("is-active", active);
    screen.setAttribute("aria-hidden", String(!active));
  });

  phoneNavButtons.forEach((button) => {
    const active = button.dataset.phoneNav === view;
    button.classList.toggle("is-active", active);
    if (active) button.setAttribute("aria-current", "page");
    else button.removeAttribute("aria-current");
  });

  if (view === "consult") renderPhoneConsult();
  if (shouldFocus) {
    document.querySelector(`[data-phone-view="${view}"]`)?.focus({ preventScroll: true });
  }
}

tabs.forEach((tab, index) => {
  tab.addEventListener("click", () => setDevice(tab.dataset.device));
  tab.addEventListener("keydown", (event) => {
    if (event.key !== "ArrowLeft" && event.key !== "ArrowRight") return;
    event.preventDefault();
    const nextIndex = event.key === "ArrowRight" ? (index + 1) % tabs.length : (index - 1 + tabs.length) % tabs.length;
    tabs[nextIndex].focus();
    setDevice(tabs[nextIndex].dataset.device, false);
  });
});

phoneNavButtons.forEach((button) => {
  button.addEventListener("click", () => setPhoneView(button.dataset.phoneNav, true));
});

demoControls.forEach((button) => {
  button.addEventListener("click", () => {
    if (liveBridgeMode === "live" || liveBridgeMode === "measuring") return;
    const index = Number(button.dataset.demoIndex);
    if (!Number.isInteger(index) || !demoMeasurements[index]) return;
    forcedDemoMeasurementIndex = index;
    demoControls.forEach((item) => item.classList.toggle("is-active", item === button));
    if (demoSelectedLabel) demoSelectedLabel.textContent = `下一次演示：${demoMeasurements[index].rmssd} ms · ${demoMeasurements[index].label}`;
  });
});

openWatch.addEventListener("click", () => setDevice("watch"));

document.querySelectorAll("[data-phone-detail]").forEach((button) => {
  button.addEventListener("click", () => openPhoneDetail(button.dataset.phoneDetail));
});
phoneDetailScroll?.addEventListener("click", (event) => {
  if (event.target.closest("[data-phone-detail-back]")) closePhoneDetail();
});
document.addEventListener("keydown", (event) => {
  if (event.key === "Escape" && phoneDetailLayer?.classList.contains("is-open")) closePhoneDetail();
});

document.querySelectorAll("[data-range]").forEach((button) => {
  button.addEventListener("click", () => {
    const range = button.dataset.range;
    document.querySelectorAll("[data-range]").forEach((item) => item.classList.toggle("is-active", item.dataset.range === range));
    const trendEyebrow = document.querySelector(".overview-hero .eyebrow, .trend-hero .eyebrow");
    const trendValue = document.querySelector(".overview-hero strong, .trend-hero strong");
    const trendCopy = document.querySelector(".overview-hero p, .trend-hero p");
    const values = { 7: ["7 DAY MEDIAN", "61", "比个人基线高 22%"], 14: ["14 DAY MEDIAN", "62", "比个人基线高 23%"], 30: ["30 DAY MEDIAN", "59", "比个人基线高 18%"] };
    if (trendEyebrow && trendValue && trendCopy && values[range]) {
      trendEyebrow.textContent = values[range][0];
      trendValue.firstChild.textContent = values[range][1];
      trendCopy.textContent = values[range][2];
    }
  });
});

const loadPanel = document.querySelector(".load-panel");
document.querySelector("#load-why")?.addEventListener("click", (event) => {
  const expanded = loadPanel.classList.toggle("is-expanded");
  event.currentTarget.setAttribute("aria-expanded", String(expanded));
});

document.querySelector(".chart-wrap")?.addEventListener("click", () => {
  document.querySelector("#chart-tooltip")?.classList.toggle("is-visible");
});

document.querySelectorAll("[data-mood]").forEach((button) => {
  button.addEventListener("click", () => {
    selectedMood = button.dataset.mood;
    document.querySelectorAll("[data-mood]").forEach((item) => item.classList.toggle("is-selected", item === button));
    document.querySelector("#journal-saved").textContent = button.dataset.mood;
    updateAiCoachSource();
  });
});

document.querySelector("#caffeine-toggle")?.addEventListener("click", (event) => {
  const button = event.currentTarget;
  const on = button.classList.toggle("is-on");
  caffeineEnabled = on;
  button.setAttribute("aria-pressed", String(on));
  button.querySelector("span").textContent = on ? "有" : "无";
  updateAiCoachSource();
});

document.querySelector("#journal-save")?.addEventListener("click", (event) => {
  const button = event.currentTarget;
  button.textContent = "已保存到本地 · 12:24";
  window.setTimeout(() => { button.textContent = "保存今天的记录"; }, 1800);
});

function setWatchProgress(value, label = "采集中") {
  const rounded = Math.max(0, Math.min(100, Math.round(value)));
  watchProgress.style.setProperty("--progress", rounded);
  watchProgressValue.textContent = `${rounded}%`;
  watchProgressLabel.textContent = label;
}

function setMascotAsset(state, { swap = true } = {}) {
  const pool = mascotAssets[state] || mascotAssets.idle;
  const index = mascotRotation[state] ?? 0;
  const asset = pool[index % pool.length];
  mascotRotation[state] = index + 1;
  watchShell.dataset.mascotState = state;
  watchShell.dataset.mascotFrame = String(index % pool.length);
  watchShell.dataset.mascotType = /\.(gif)$/i.test(asset) ? "gif" : "static";
  watchShell.style.setProperty("--still-index", String(index % pool.length));
  watchMascotImage.classList.remove("is-swapping");
  window.clearTimeout(mascotSwapTimer);
  if (swap) {
    window.requestAnimationFrame(() => watchMascotImage.classList.add("is-swapping"));
    mascotSwapTimer = window.setTimeout(() => watchMascotImage.classList.remove("is-swapping"), 520);
  }
  watchMascotImage.src = asset;
  watchMascotImage.alt = `噜噜${mascotLabels[state] || state}图`;
  watchMascotImage.hidden = false;
  watchMascotFallback.hidden = true;
}

watchMascotImage.addEventListener("error", () => {
  watchMascotImage.hidden = true;
  watchMascotFallback.hidden = false;
});
watchMascotImage.addEventListener("load", () => {
  watchMascotImage.hidden = false;
  watchMascotFallback.hidden = true;
});

function classifyPressure(rmssd) {
  if (rmssd < 20) return { key: "high", label: "压力爆了", detail: "今天先停一下，给自己一点缓冲" };
  if (rmssd < 40) return { key: "notice", label: "注意压力", detail: "身体有点紧绷，慢一点会更好" };
  if (rmssd < 60) return { key: "mild", label: "一丝丝压力", detail: "状态还不错，给自己留一点余地" };
  return { key: "calm", label: "毫无压力", detail: "节奏很稳，今天可以放心前进" };
}

function classifyHistoryPressure(rmssd) {
  const value = Number(rmssd);
  if (!Number.isFinite(value)) return { key: "mild", label: "待确认" };
  // These match the documented 30-minute history thresholds.
  if (value < 15) return { key: "high", label: "压力爆了" };
  if (value < 20) return { key: "notice", label: "注意压力" };
  if (value < 27) return { key: "mild", label: "一丝丝压力" };
  return { key: "calm", label: "毫无压力" };
}

function setPressureResult(rmssd) {
  const pressure = classifyPressure(rmssd);
  const marker = Math.max(5, Math.min(95, ((rmssd - 10) / 80) * 100));
  watchShell.dataset.pressure = pressure.key;
  setMascotAsset(pressure.key);
  watchPressureLabel.textContent = pressure.label;
  watchPressureDetail.textContent = pressure.detail;
  watchHRV.textContent = `${Math.round(rmssd)}`;
  watchSpectrumMarker.style.left = `${marker}%`;
  return pressure;
}


const liveBridgeStatusCopy = {
  export: "导出样本 · 非实时",
  importing: "正在读取 Watch 健康数据",
  waiting: "等待 Watch 实时样本",
  measuring: "Watch 正在采集",
  live: "Watch 实时数据",
  offline: "Watch 已离线 · 保留上次数据",
};

function formatLiveTimestamp(value) {
  if (!value) return "刚刚";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  return new Intl.DateTimeFormat("zh-CN", {
    month: "numeric",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    second: "2-digit",
    hour12: false,
  }).format(date);
}

function formatHealthDuration(hours) {
  const value = Number(hours);
  if (!Number.isFinite(value) || value <= 0) return "—";
  const totalMinutes = Math.round(value * 60);
  return `${Math.floor(totalMinutes / 60)}小时${String(totalMinutes % 60).padStart(2, "0")}分`;
}

function applyLiveHealthSummary(summary) {
  if (!summary || typeof summary !== "object") return;
  const isWatchSnapshot = summary.sourceType === "healthkit";
  liveHealthData.sourceType = isWatchSnapshot ? "healthkit" : "export";
  liveHealthData.latestHrv = Number.isFinite(Number(summary.latestHRV)) ? Number(summary.latestHRV) : null;
  liveHealthData.baselineHrv = Number.isFinite(Number(summary.hrvBaseline)) ? Number(summary.hrvBaseline) : null;
  liveHealthData.latestHeartRate = null;
  liveHealthData.restingHeartRate = Number.isFinite(Number(summary.restingHeartRate)) ? Number(summary.restingHeartRate) : null;
  liveHealthData.sdnn = null;
  liveHealthData.hrvDailyMedian = null;
  liveHealthData.sleepCoreText = "—";
  liveHealthData.sleepAwakeText = "—";
  liveHealthData.stepHours = [];
  liveHealthData.daylightTimeline = [];
  liveHealthData.hrvTrendDetails = isWatchSnapshot
    ? (Array.isArray(summary.hrvTrend) ? summary.hrvTrend.map((value, index) => ({ date: `D${index + 1}`, value: Number(value), count: null })) : [])
    : [];
  liveHealthData.sleepScore = Number.isFinite(Number(summary.sleepScore)) ? Math.round(Number(summary.sleepScore)) : null;
  liveHealthData.sleepDuration = Number.isFinite(Number(summary.sleepDurationHours)) ? formatHealthDuration(summary.sleepDurationHours) : null;
  liveHealthData.sleepDeep = Number.isFinite(Number(summary.sleepDeepHours)) ? `${Math.round(Number(summary.sleepDeepHours) * 60)}分钟` : null;
  liveHealthData.sleepRem = Number.isFinite(Number(summary.sleepREHHours)) ? formatHealthDuration(summary.sleepREHHours) : null;
  liveHealthData.steps = Number.isFinite(Number(summary.stepsToday)) ? Math.round(Number(summary.stepsToday)) : null;
  liveHealthData.daylightMinutes = Number.isFinite(Number(summary.daylightMinutesToday)) ? Math.round(Number(summary.daylightMinutesToday)) : null;
  liveHealthData.pressureScore = Number.isFinite(Number(summary.pressureScore))
    ? Math.max(0, Math.min(100, Number(summary.pressureScore)))
    : estimatedLivePressureScore(liveHealthData.latestHrv, liveHealthData.baselineHrv);
  if (summary.pressureStatus) liveHealthData.pressureStatus = summary.pressureStatus;
  if (summary.generatedAt) liveHealthData.latestHrvTimestamp = summary.generatedAt;
  liveHealthData.trend = Array.isArray(summary.hrvTrend) ? summary.hrvTrend.map(Number).filter(Number.isFinite) : [];
  if (summary.pressureScore != null || summary.latestHRV != null) {
    const baseline = Number(summary.hrvBaseline);
    const latest = Number(summary.latestHRV);
    liveHealthData.pressureDetail = Number.isFinite(baseline) && Number.isFinite(latest)
      ? `最新 ${latest.toFixed(1)} ms · 个人基线 ${baseline.toFixed(1)} ms`
      : "来自 Apple Watch 的最新健康数据";
  }
  updateMorningHeroCopy();
  renderWatchHealthData();
  renderPhoneHealthData();
}

function updateMorningHeroCopy() {
  const heroState = document.querySelector(".morning-hero-top span");
  if (heroState && (liveHealthData.sourceType === "healthkit" || liveBridgeMode === "live")) heroState.innerHTML = `<i></i>Watch 最新恢复状态`;
  const heroInsight = document.querySelector(".hero-insight");
  if (heroInsight && (liveHealthData.sourceType === "healthkit" || liveBridgeMode === "live")) {
    const hrvText = liveHealthData.latestHrv == null ? "暂无 HRV" : `HRV ${Number(liveHealthData.latestHrv).toFixed(1)} ms`;
    const baseText = liveHealthData.baselineHrv == null ? "基线待建立" : `基线 ${Number(liveHealthData.baselineHrv).toFixed(1)} ms`;
    heroInsight.innerHTML = `<span>Watch HealthKit 每日快照</span><b>${hrvText} · ${baseText}</b>`;
  }
  const loadCopy = document.querySelector(".load-panel .load-copy h3");
  if (loadCopy && liveHealthData.sourceType === "healthkit") loadCopy.textContent = "根据 Watch 最新 HRV 估算";
  const loadNote = document.querySelector(".load-panel .load-copy p");
  if (loadNote && liveHealthData.sourceType === "healthkit") loadNote.textContent = "这是生理趋势提示，不是心理压力诊断；数值随实时 HRV 与个人基线更新。";
  updateAiCoachSource();
}

function renderPhoneHealthData() {
  const sleepShort = liveHealthData.sleepDuration
    ? liveHealthData.sleepDuration.replace("小时", "h ").replace("分", "m").replace("00m", "")
    : "—";
  const sleepMetric = document.querySelector('[data-phone-detail="sleep"] strong');
  if (sleepMetric) sleepMetric.textContent = sleepShort;
  const stepsMetric = document.querySelector('[data-phone-detail="steps"] strong');
  if (stepsMetric) stepsMetric.textContent = liveHealthData.steps == null ? "—" : new Intl.NumberFormat("zh-CN").format(liveHealthData.steps);
  const journalSleepMetric = document.querySelector(".sleep-summary-block strong");
  if (journalSleepMetric) journalSleepMetric.textContent = sleepShort;
  const heroScore = document.querySelector(".morning-hero .hero-score strong");
  if (heroScore) {
    const recoverable = Number.isFinite(Number(liveHealthData.latestHrv)) && Number.isFinite(Number(liveHealthData.baselineHrv));
    heroScore.textContent = recoverable
      ? String(Math.max(0, Math.min(100, Math.round((Number(liveHealthData.baselineHrv) / Math.max(Number(liveHealthData.latestHrv), 1)) * 55 + 30))))
      : "—";
  }
  const orbValue = document.querySelector(".morning-hero .orb-core b");
  if (orbValue) orbValue.textContent = liveHealthData.latestHrv == null ? "—" : String(Math.round(Number(liveHealthData.latestHrv)));
  const heroTime = document.querySelector(".morning-hero-top small");
  if (heroTime) heroTime.textContent = `${formatLiveTimestamp(liveHealthData.latestHrvTimestamp)} · 实时`;
  const loadValue = document.querySelector(".load-panel .panel-kicker b");
  if (loadValue) loadValue.textContent = liveHealthData.pressureScore == null ? "— / 100" : `${Math.round(liveHealthData.pressureScore)} / 100`;
  const loadBar = document.querySelector(".load-panel .load-bar i");
  if (loadBar) loadBar.style.width = `${liveHealthData.pressureScore == null ? 3 : Math.max(3, Math.min(100, liveHealthData.pressureScore))}%`;
  const composition = document.querySelector(".journal-block .sleep-meta");
  if (composition) composition.innerHTML = `<span>深睡 ${liveHealthData.sleepDeep || "—"}</span><span>REM ${liveHealthData.sleepRem || "—"}</span><span>${liveHealthData.sourceType === "healthkit" ? "Watch 快照" : "恢复良好"}</span>`;
}

async function pollLiveHealthSummary() {
  try {
    const response = await fetch("/api/watch/health", { cache: "no-store" });
    if (!response.ok) return;
    const envelope = await response.json();
    if (envelope?.data) {
      const summary = envelope.data;
      applyLiveHealthSummary(summary);
      if (summary.fresh && summary.sourceType === "healthkit") {
        if (liveBridgeMode === "export" || liveBridgeMode === "waiting") liveBridgeMode = "importing";
        previewDataStatus.dataset.source = liveBridgeMode;
        previewDataStatusLabel.textContent = liveBridgeStatusCopy[liveBridgeMode] || liveBridgeStatusCopy.export;
        if (previewDemoControls) {
          previewDemoControls.classList.add("is-live-disabled");
          previewDemoControls.setAttribute("aria-disabled", "true");
          previewDemoControls.querySelectorAll("[data-demo-rmssd]").forEach((button) => { button.disabled = true; });
        }
        if (previewSourceNote) {
          previewSourceNote.textContent = "已从 Apple Watch 读取到 HealthKit 最新快照（睡眠、步数、HRV 最新值等）。这些数据来自 Watch 的系统同步，不是网页本地演示值；演示按钮已禁用。";
        }
      } else if (!summary.fresh && liveBridgeMode === "importing") {
        setLiveBridgeMode("offline", { device: summary.sourceLabel });
      }
    }
  } catch (error) {
    // /api/watch/health is optional and only exists with the live bridge.
  }
}

function setLiveBridgeMode(mode, { sample = null, device = "" } = {}) {
  const resolvedMode = liveBridgeStatusCopy[mode] ? mode : "export";
  liveBridgeMode = resolvedMode;
  if (previewDataStatus) previewDataStatus.dataset.source = resolvedMode;
  if (previewDataStatusLabel) previewDataStatusLabel.textContent = liveBridgeStatusCopy[resolvedMode];

  if (previewDemoControls) {
    const liveActive = liveBridgeEverReceived || ["live", "measuring", "importing", "offline"].includes(resolvedMode);
    previewDemoControls.classList.toggle("is-live-disabled", liveActive);
    previewDemoControls.setAttribute("aria-disabled", String(liveActive));
    previewDemoControls.querySelectorAll("[data-demo-rmssd]").forEach((button) => {
      button.disabled = liveActive;
    });
  }

  updateAiCoachSource();
  if (!previewSourceNote) return;
  if (resolvedMode === "live" && sample) {
    const source = sample.sourceLabel || sample.source || device || "Apple Watch";
    previewSourceNote.textContent = `正在显示 ${source} 实时采集的 RMSSD ${Number(sample.rmssd).toFixed(1)} ms，采集时间 ${formatLiveTimestamp(sample.measuredAt)}。演示按钮已禁用，避免示例值混入实时数据。`;
  } else if (resolvedMode === "importing") {
    previewSourceNote.textContent = `${device || "Apple Watch"} 已连接，正在读取 HealthKit 中的最新健康数据；完整快照到达后会切换到实时状态。`;
  } else if (resolvedMode === "measuring") {
    previewSourceNote.textContent = `${device || "Apple Watch"} 正在采集，尚未推送新的 RMSSD。页面保持真实健康概览，不会伪造 HRV 或压力结果。`;
  } else if (resolvedMode === "waiting") {
    previewSourceNote.textContent = "实时数据接口已连接，正在等待 Watch/iPhone 推送第一条真实 RMSSD 样本。";
  } else if (resolvedMode === "offline") {
    previewSourceNote.textContent = "Watch 实时连接已超时；最后一次实时读数保留在页面，后续新样本到达时会自动更新。";
  } else {
    previewSourceNote.textContent = "当前显示你提供的 Apple Health 导出样本，不是实时 Watch 数据。只有 Watch/iPhone 推送新样本后，这里才会切换为实时数据。";
  }
}

function applyLiveSample(sample, snapshot = {}) {
  const rmssd = Number(sample?.rmssd);
  if (!Number.isFinite(rmssd) || rmssd <= 0) return false;
  const pressure = setPressureResult(rmssd);
  // Keep the local live result aligned with the bridge's authoritative pressure label.
  if (sample?.pressure?.label) watchPressureLabel.textContent = sample.pressure.label;
  const measuredAt = sample.measuredAt || snapshot.measuredAt || new Date().toISOString();
  const sourceLabel = sample.sourceLabel || sample.source || snapshot.sourceLabel || snapshot.source || "Apple Watch";
  const sourceName = sample.source || snapshot.source || sourceLabel;
  const timeText = formatLiveTimestamp(measuredAt);
  complete = true;
  measuring = false;
  clearMeasurementTimers();
  watchShell.classList.remove("is-measuring");
  watchShell.classList.add("is-complete");
  watchButton.classList.remove("is-running");
  watchButton.setAttribute("aria-pressed", "false");
  watchButton.setAttribute("aria-busy", "false");
  setWatchButtonCopy("再测一次", "点击噜噜重新测量当前压力");
  watchConnection.textContent = "实时已更新";
  watchSessionTitle.textContent = "实时结果已收到";
  watchState.textContent = "Watch 实时采集";
  watchStateDetail.textContent = `${sourceLabel} · ${timeText}`;
  watchDetail.innerHTML = `本次结果已同步到 iPhone <span>i</span>`;
  watchDetail.setAttribute("aria-expanded", "false");
  setWatchProgress(100, "实时结果可用");
  watchLaunchCopy.textContent = `实时 · ${timeText} · RMSSD ${Number(rmssd).toFixed(1)} ms`;
  settingsWatchCopy.textContent = `实时测量 ${timeText} · RMSSD ${Number(rmssd).toFixed(1)} ms`;
  settingsWatchState.textContent = "实时在线";
  const heartRate = Number(sample.heartRate ?? snapshot.heartRate);
  const detail = [
    `实测 RMSSD ${Number(rmssd).toFixed(1)} ms`,
    Number.isFinite(heartRate) ? `心率 ${heartRate.toFixed(0)} bpm` : "",
    sourceLabel,
  ].filter(Boolean).join(" · ");
  watchDetail.dataset.liveDetail = detail;
  liveBridgeEverReceived = true;
  liveHealthData.latestHrv = rmssd;
  liveHealthData.latestHrvTimestamp = measuredAt;
  liveHealthData.pressureScore = estimatedLivePressureScore(rmssd) ?? liveHealthData.pressureScore;
  liveHealthData.pressureLabel = sample.pressure?.label || pressure.label;
  liveHealthData.pressureStatus = pressure.key === "high" ? "elevated" : pressure.key === "calm" ? "low" : "normal";
  liveHealthData.pressureDetail = `${sourceLabel} 实测 ${Number(rmssd).toFixed(1)} ms · ${pressure.label}`;
  const sampleStamp = String(sample.measuredAt || snapshot.measuredAt || "");
  const liveBucket = new Intl.DateTimeFormat("zh-CN", { month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date(measuredAt));
  const liveKey = `${sourceName}:${sampleStamp}:${Number(rmssd).toFixed(2)}`;
  if (!livePressureChecks.some((item) => item.id === liveKey)) {
    livePressureChecks.unshift({
      id: liveKey,
      bucket: liveBucket,
      sampleAt: sampleStamp,
      sampleTime: timeText,
      timestamp: measuredAt,
      rmssd,
      pressureKey: pressure.key,
      pressureLabel: sample.pressure?.label || pressure.label,
      source: "live",
      sourceLabel: "Apple Watch 实时",
      sourceName,
      live: true,
    });
    livePressureChecks.splice(0, 60);
  }
  renderWatchHealthData();
  if (detailOpen) {
    if (detailMode === "hrv") renderHRVDetail();
    else if (detailMode === "pressure") renderPressureDetail();
  }
  setLiveBridgeMode("live", { sample: { ...sample, measuredAt, sourceLabel, source: sourceName }, device: snapshot.device || sourceName });
  updateMorningHeroCopy();
  renderPhoneHealthData();
  return pressure;
}

async function pollLiveWatchBridge() {
  if (liveBridgeRequestInFlight) return;
  liveBridgeRequestInFlight = true;
  try {
    const response = await fetch("/api/watch/live", { cache: "no-store" });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const envelope = await response.json();
    const snapshot = envelope?.data;
    if (!snapshot) return;
    liveBridgeMisses = 0;
    const sequence = Number(snapshot.sequence) || 0;
    const samples = Array.isArray(snapshot.recentSamples) ? snapshot.recentSamples : [];
    const matchedSample = samples.find((item) => Number(item.sequence) === sequence);
    const fingerprint = `${snapshot.sessionId || ""}:${sequence}`;
    const hasNewSample = Boolean(matchedSample) && (
      sequence > liveBridgeSequence ||
      fingerprint !== liveSessionFingerprint
    );

    if (!snapshot.connected) {
      const nextMode = liveBridgeEverReceived || liveBridgeMode !== "export"
        ? "offline"
        : snapshot.sessionId
          ? "waiting"
          : "export";
      if (nextMode !== liveBridgeMode) setLiveBridgeMode(nextMode, { device: snapshot.device });
      liveSessionFingerprint = fingerprint;
      return;
    }

    if (hasNewSample) {
      liveBridgeSequence = Math.max(liveBridgeSequence, sequence);
      liveSessionFingerprint = fingerprint;
      applyLiveSample(matchedSample, snapshot);
      return;
    }

    if (snapshot.measurementState === "measuring") {
      setLiveBridgeMode("measuring", { device: snapshot.device || snapshot.source });
    } else if (snapshot.sessionId && matchedSample) {
      setLiveBridgeMode("live", { sample: matchedSample, device: snapshot.device || snapshot.source });
    } else if (liveBridgeMode === "export" && snapshot.sessionId) {
      setLiveBridgeMode("waiting", { device: snapshot.device || snapshot.source });
    }
  } catch (error) {
    liveBridgeMisses += 1;
    if (liveBridgeMode !== "export" && liveBridgeMode !== "offline") setLiveBridgeMode("offline");
  } finally {
    liveBridgeRequestInFlight = false;
  }
}

function startLiveWatchBridge() {
  window.clearInterval(liveBridgeTimer);
  void pollLiveWatchBridge();
  liveBridgeTimer = window.setInterval(pollLiveWatchBridge, 1500);
  void pollLiveHealthSummary();
  window.setInterval(pollLiveHealthSummary, 5000);
}

function setWatchButtonCopy(copy, label = copy) {
  watchButtonCopy.textContent = copy;
  watchButton.setAttribute("aria-label", label);
}

function updateWatchClock() {
  if (!watchClock) return;
  watchClock.textContent = new Intl.DateTimeFormat("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false }).format(new Date());
}

function peekPageIndicators(duration = 950) {
  watchShell.dataset.pageIndicator = "visible";
  window.clearTimeout(pageIndicatorHideTimer);
  pageIndicatorHideTimer = window.setTimeout(() => {
    delete watchShell.dataset.pageIndicator;
  }, duration);
}

function hidePageIndicators() {
  window.clearTimeout(pageIndicatorHideTimer);
  delete watchShell.dataset.pageIndicator;
}

function setWatchPage(page, { focus = false } = {}) {
  const next = Math.max(0, Math.min(3, Number(page) || 0));
  if (detailOpen) closeWatchDetail();
  activeWatchPage = next;
  watchShell.dataset.watchPage = String(next);
  watchPages.forEach((section) => {
    const index = Number(section.dataset.watchPage);
    const active = index === next;
    section.classList.toggle("is-active", active);
    section.classList.toggle("is-before", index < next);
    section.classList.toggle("is-after", index > next);
    section.setAttribute("aria-hidden", String(!active));
  });
  watchPageDots.forEach((dot) => dot.classList.toggle("is-active", Number(dot.dataset.watchPageDot) === next));
  if (next === 3) renderWatchChat();
  document.querySelectorAll(".preview-page-controls [data-watch-page]").forEach((button) => {
    button.classList.toggle("is-active", Number(button.dataset.watchPage) === next);
  });
  if (focus) watchPages.find((section) => Number(section.dataset.watchPage) === next)?.focus({ preventScroll: true });
}

function renderWatchHealthData() {
  const values = Array.isArray(liveHealthData.trend) && liveHealthData.trend.length ? liveHealthData.trend : [50, 50];
  const baselineHrv = Number.isFinite(Number(liveHealthData.baselineHrv)) ? Number(liveHealthData.baselineHrv) : 50;
  const width = 250;
  const height = 76;
  const padX = 5;
  const padY = 8;
  const minValue = Math.min(...values, baselineHrv) - 5;
  const maxValue = Math.max(...values, baselineHrv) + 5;
  const points = values.map((value, index) => ({
    x: padX + (index / Math.max(values.length - 1, 1)) * (width - padX * 2),
    y: height - padY - ((value - minValue) / Math.max(maxValue - minValue, 1)) * (height - padY * 2),
  }));
  const linePath = points.map((point, index) => `${index ? "L" : "M"}${point.x.toFixed(1)} ${point.y.toFixed(1)}`).join(" ");
  const areaPath = `${linePath} L${points.at(-1).x.toFixed(1)} ${height} L${points[0].x.toFixed(1)} ${height} Z`;
  document.querySelector("#watch-trend-path")?.setAttribute("d", linePath);
  document.querySelector("#watch-trend-area")?.setAttribute("d", areaPath);
  const end = points.at(-1);
  const dot = document.querySelector("#watch-trend-dot");
  if (end && dot) {
    dot.setAttribute("cx", end.x.toFixed(1));
    dot.setAttribute("cy", end.y.toFixed(1));
  }
  const baselineLine = document.querySelector(".watch-baseline-line");
  if (baselineLine) baselineLine.setAttribute("x2", String(width));
  const chartFoot = document.querySelector(".watch-chart-foot");
  if (chartFoot) chartFoot.innerHTML = `<span>${liveHealthData.hrvTrendDetails.length || values.length} 个有记录日期</span><span>个人基线 ${Number.isFinite(Number(liveHealthData.baselineHrv)) ? `${liveHealthData.baselineHrv} ms` : "待建立"}</span>`;
  const baselineY = height - padY - ((baselineHrv - minValue) / Math.max(maxValue - minValue, 1)) * (height - padY * 2);
  document.querySelector(".watch-baseline-line")?.setAttribute("y1", baselineY.toFixed(1));
  document.querySelector(".watch-baseline-line")?.setAttribute("y2", baselineY.toFixed(1));
  const latest = document.querySelector("#watch-trend-latest");
  if (latest) latest.textContent = String(liveHealthData.latestHrv);
  const pressureValue = document.querySelector("#watch-pressure-value");
  if (pressureValue) pressureValue.textContent = liveHealthData.pressureScore == null ? "—" : String(Math.round(liveHealthData.pressureScore));
  const pressureDetail = document.querySelector("#watch-pressure-value-detail");
  if (pressureDetail) pressureDetail.textContent = liveHealthData.pressureDetail || "等待 Watch 最新数据";
  const pressureBar = document.querySelector("#watch-pressure-value-bar");
  if (pressureBar) pressureBar.style.width = `${liveHealthData.pressureScore == null ? 4 : Math.max(4, Math.min(100, 100 - liveHealthData.pressureScore))}%`;
  const pressureBarHost = pressureBar?.closest(".watch-mini-meter");
  if (pressureBarHost) pressureBarHost.style.opacity = liveHealthData.pressureScore == null ? ".35" : liveHealthData.pressureScore === 0 ? ".45" : "1";
  const sleepScore = document.querySelector("#watch-sleep-score");
  if (sleepScore) sleepScore.textContent = liveHealthData.sleepScore == null ? "—" : String(Math.round(liveHealthData.sleepScore));
  const sleepDuration = document.querySelector("#watch-sleep-duration");
  if (sleepDuration) sleepDuration.textContent = liveHealthData.sleepDuration || "—";
  const sleepBar = document.querySelector("#watch-sleep-bar");
  if (sleepBar) sleepBar.style.width = `${liveHealthData.sleepScore == null ? 4 : Math.max(4, Math.min(100, liveHealthData.sleepScore))}%`;
  const steps = document.querySelector("#watch-steps-value");
  if (steps) steps.textContent = liveHealthData.steps == null ? "—" : new Intl.NumberFormat("zh-CN").format(liveHealthData.steps);
  const daylight = document.querySelector("#watch-daylight-value");
  if (daylight) daylight.textContent = liveHealthData.daylightMinutes == null ? "—" : String(Math.round(liveHealthData.daylightMinutes));
}

const aiCoachConfidenceLabels = {
  low: "谨慎参考",
  medium: "中等置信",
  high: "较高置信",
};

function escapeHtml(value) {
  return String(value ?? "").replace(/[&<>"']/g, (char) => ({
    "&": "&amp;",
    "<": "&lt;",
    ">": "&gt;",
    '"': "&quot;",
    "'": "&#039;",
  })[char]);
}

function finiteNumber(value) {
  const number = Number(value);
  return Number.isFinite(number) ? number : null;
}

function formatAiDataTimestamp(value) {
  if (!value) return "刚刚";
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return String(value);
  return new Intl.DateTimeFormat("zh-CN", {
    month: "numeric",
    day: "numeric",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).format(date);
}

function formatHealthHoursValue(text) {
  const raw = String(text || "");
  const hourMatch = raw.match(/(\d+)\s*小时(?:\s*(\d+)\s*分)?/);
  if (hourMatch) return Number(hourMatch[1]) + Number(hourMatch[2] || 0) / 60;
  const minuteMatch = raw.match(/(\d+)\s*分钟/);
  if (minuteMatch) return Number(minuteMatch[1]) / 60;
  return finiteNumber(raw);
}

function currentAiCoachContext() {
  const numericFields = {
    latestHRV: finiteNumber(liveHealthData.latestHrv),
    hrvBaseline: finiteNumber(liveHealthData.baselineHrv),
    hrvDailyMedian: finiteNumber(liveHealthData.hrvDailyMedian),
    pressureScore: finiteNumber(liveHealthData.pressureScore),
    restingHeartRate: finiteNumber(liveHealthData.restingHeartRate),
    latestHeartRate: finiteNumber(liveHealthData.latestHeartRate),
    sdnn: finiteNumber(liveHealthData.sdnn),
    sleepDurationHours: formatHealthHoursValue(liveHealthData.sleepDuration),
    sleepScore: finiteNumber(liveHealthData.sleepScore),
    sleepDeepHours: formatHealthHoursValue(liveHealthData.sleepDeep),
    sleepREMHours: formatHealthHoursValue(liveHealthData.sleepRem),
    stepsToday: finiteNumber(liveHealthData.steps),
    daylightMinutesToday: finiteNumber(liveHealthData.daylightMinutes),
  };
  const context = {};
  Object.entries(numericFields).forEach(([key, value]) => {
    if (value !== null) context[key] = Math.round(value * 100) / 100;
  });
  const trend = (Array.isArray(liveHealthData.trend) ? liveHealthData.trend : [])
    .map(finiteNumber)
    .filter((value) => value !== null)
    .slice(-14);
  if (trend.length) context.hrvTrend = trend;
  if (liveHealthData.date) context.date = liveHealthData.date;
  if (liveHealthData.pressureLabel) context.pressureLabel = liveHealthData.pressureLabel;
  context.sourceType = liveHealthData.sourceType === "healthkit" || liveBridgeMode === "live"
    ? "watch-healthkit"
    : "apple-health-export";
  context.dataFreshness = liveHealthData.latestHrvTimestamp || new Date().toISOString();
  if (selectedMood) context.mood = selectedMood;
  if (caffeineEnabled) context.caffeine = "今日有咖啡因";
  return context;
}

function aiSourceDescription() {
  const isLive = liveHealthData.sourceType === "healthkit" || liveBridgeMode === "live";
  if (isLive) return "Watch 实时健康摘要";
  if (["live", "measuring", "importing", "waiting", "offline"].includes(liveBridgeMode)) return "最近一次 Watch 摘要";
  return "Apple Health 导出样本";
}

function updateAiCoachSource() {
  if (aiCoachSource) {
    const extras = [selectedMood ? `心情 ${selectedMood}` : "", caffeineEnabled ? "今日有咖啡因" : ""].filter(Boolean);
    aiCoachSource.textContent = `${aiSourceDescription()}${extras.length ? ` · ${extras.join(" · ")}` : ""}`;
  }
}

function aiActionMinutes(action) {
  const minutes = Number(action?.durationMinutes);
  return Number.isFinite(minutes) && minutes > 0 ? `${Math.round(minutes)} 分钟` : "";
}

function aiActionCard(icon, label, action, fallbackTitle) {
  if (!action || typeof action !== "object") return "";
  const title = String(action.title || fallbackTitle || "今日安排");
  const why = String(action.why || "");
  const how = String(action.how || "");
  const minutes = aiActionMinutes(action);
  return `
    <article class="ai-result-tile">
      <span><i>${escapeHtml(icon)}</i>${escapeHtml(label)}${minutes ? ` · ${escapeHtml(minutes)}` : ""}</span>
      <strong>${escapeHtml(title)}</strong>
      ${why ? `<p>${escapeHtml(why)}</p>` : ""}
      ${how ? `<p>${escapeHtml(how)}</p>` : ""}
    </article>`;
}

function renderWatchAiPlan(plan, meta = {}) {
  if (!watchAiContent) return;
  if (!plan) {
    watchAiContent.innerHTML = `
      <div class="watch-ai-empty">
        <span class="watch-ai-spark" aria-hidden="true">✦</span>
        <strong>先在 iPhone 生成今日计划</strong>
        <p>AI 会结合 HRV、睡眠和活动给出状态解读与运动建议。</p>
      </div>`;
    if (watchAiSource) watchAiSource.textContent = "等待同步";
    if (watchAiTime) watchAiTime.textContent = "未生成";
    if (watchAiRequest) watchAiRequest.textContent = "请求 AI 建议";
    return;
  }
  const workbook = plan.workout || {};
  const methods = plan.methods || {};
  const recovery = plan.recovery || {};
  const avoid = Array.isArray(plan.avoid) ? plan.avoid.filter(Boolean) : [];
  const provider = plan.providerLabel ? `${plan.providerLabel}${plan.model ? ` · ${plan.model}` : ""}` : (meta.sourceLabel || "DeepSeek");
  const generatedAt = plan.generatedAt || meta.generatedAt || new Date().toISOString();
  const timeText = formatAiDataTimestamp(generatedAt);
  const renderSection = (label, action) => action?.title ? `
    <section class="watch-ai-section">
      <div class="watch-ai-section-head"><span>${escapeHtml(label)}</span>${Number.isFinite(Number(action.durationMinutes)) && Number(action.durationMinutes) > 0 ? `<span>${escapeHtml(action.durationMinutes)} 分钟</span>` : ""}</div>
      <strong>${escapeHtml(action.title)}</strong>
      ${action.why ? `<p>${escapeHtml(action.why)}</p>` : ""}
      ${action.how ? `<p class="watch-ai-how">${escapeHtml(action.how)}</p>` : ""}
    </section>` : "";
  watchAiContent.innerHTML = `
    <div class="watch-ai-hero">
      <div class="watch-ai-hero-top"><span>${escapeHtml(plan.statusLabel || "今日状态")}</span><span class="watch-ai-chip">${escapeHtml(aiCoachConfidenceLabels[plan.confidence] || aiCoachConfidenceLabels.low)}</span></div>
      <h3>${escapeHtml(plan.headline || "今天按自己的节奏来")}</h3>
      <p>${escapeHtml(plan.statusSummary || "")}</p>
    </div>
    ${renderSection("推荐运动", workbook)}
    ${renderSection("执行方法", methods)}
    ${renderSection("恢复安排", recovery)}
    ${avoid.length ? `<section class="watch-ai-section"><div class="watch-ai-section-head"><span>今天先避开</span></div><ul class="watch-ai-list">${avoid.slice(0, 4).map((item) => `<li>${escapeHtml(item)}</li>`).join("")}</ul></section>` : ""}
    <p class="watch-ai-disclaimer">${escapeHtml(timeText)} 由 iPhone 同步 · ${escapeHtml(provider)}<br>${escapeHtml(plan.disclaimer || "仅供个人生活参考，不构成医疗诊断")}</p>`;
  if (watchAiSource) watchAiSource.textContent = provider;
  if (watchAiTime) watchAiTime.textContent = timeText;
  if (watchAiRequest) watchAiRequest.textContent = "刷新 AI 建议";
}

function renderAiCoachPlan(plan, cachedMeta = {}) {
  if (!aiCoachResult || !plan) return;
  const providerText = plan.providerLabel
    ? `${plan.providerLabel}${plan.model ? ` · ${plan.model}` : ""}`
    : aiSourceDescription();
  const reasons = Array.isArray(plan.reasons) ? plan.reasons.filter(Boolean) : [];
  const dataGaps = Array.isArray(plan.dataGaps) ? plan.dataGaps.filter(Boolean) : [];
  const redFlags = Array.isArray(plan.redFlags) ? plan.redFlags.filter(Boolean) : [];
  const avoid = Array.isArray(plan.avoid) ? plan.avoid.filter(Boolean) : [];
  const confidence = aiCoachConfidenceLabels[plan.confidence] || aiCoachConfidenceLabels.low;
  const generatedAt = plan.generatedAt || cachedMeta.generatedAt || new Date().toISOString();
  const sourceLabel = cachedMeta.sourceLabel || aiSourceDescription();
  const gridCards = [
    aiActionCard("↗", "推荐运动", plan.workout, "今天适合这样动"),
    aiActionCard("◎", "执行方法", plan.methods, "让状态更稳一点"),
  ].filter(Boolean).join("");
  aiCoachResult.innerHTML = `
    <div class="ai-result-hero">
      <div class="ai-result-top">
        <span class="ai-result-badge">● ${escapeHtml(plan.statusLabel || "今日状态")}</span>
        <span class="ai-result-confidence">${escapeHtml(confidence)} · ${escapeHtml(sourceLabel)}</span>
      </div>
      <h4>${escapeHtml(plan.headline || "今天按自己的节奏来")}</h4>
      <p>${escapeHtml(plan.statusSummary || "")}</p>
      ${reasons.length ? `<div class="ai-result-reasons">${reasons.slice(0, 4).map((reason) => `<span>${escapeHtml(reason)}</span>`).join("")}</div>` : ""}
    </div>
    ${gridCards ? `<div class="ai-result-grid">${gridCards}</div>` : ""}
    <details class="ai-result-details">
      <summary>恢复安排与今日避开项</summary>
      <div class="ai-result-details-body">
        ${plan.recovery ? `<p><strong>恢复 · ${escapeHtml(plan.recovery.title || "留一点缓冲")}</strong><br>${escapeHtml(plan.recovery.how || plan.recovery.why || "")}</p>` : ""}
        ${avoid.length ? `<p><strong>今天尽量避开</strong><br>${avoid.map(escapeHtml).join(" · ")}</p>` : ""}
      </div>
    </details>
    ${dataGaps.length ? `<div class="ai-result-gaps"><b>数据边界</b> · ${dataGaps.map(escapeHtml).join(" · ")}</div>` : ""}
    ${redFlags.length ? `<div class="ai-result-redflags"><b>需要留意</b>：${redFlags.map(escapeHtml).join(" · ")}。若出现胸痛、晕厥、持续心悸或明显呼吸困难，请及时就医。</div>` : ""}
    <div class="ai-result-footer">
      <span>${escapeHtml(formatAiDataTimestamp(generatedAt))} 生成 · ${escapeHtml(providerText)} · ${escapeHtml(plan.disclaimer || "仅供个人生活参考，不构成医疗诊断")}</span>
      <button type="button" data-ai-coach-regenerate>重新生成</button>
    </div>`;
  aiCoachCard?.classList.remove("is-loading", "is-expanded-info");
  aiCoachCard?.classList.add("is-ready");
  aiCoachCard?.setAttribute("aria-busy", "false");
  if (aiCoachGenerate) {
    aiCoachGenerate.disabled = false;
    aiCoachGenerate.hidden = false;
    aiCoachGenerate.querySelector("strong").textContent = cachedMeta.fromCache ? "基于缓存 · 重新生成" : "重新生成今日计划";
    aiCoachGenerate.querySelector("small").textContent = `已基于 ${sourceLabel} 生成，点击可刷新`;
  }
  updateAiCoachSource();
  renderWatchAiPlan(plan, { generatedAt, sourceLabel });
  if (watchAiRequest) watchAiRequest.disabled = false;
}

function renderAiCoachLoading() {
  if (!aiCoachResult) return;
  if (watchAiContent) {
    watchAiContent.innerHTML = `<div class="watch-ai-loading"><span class="watch-ai-loader" aria-hidden="true"></span><span><strong>正在生成今日 AI 建议…</strong><br>生成完成后会自动同步到手表。</span></div>`;
  }
  if (watchAiRequest) watchAiRequest.disabled = true;
  aiCoachCard?.classList.add("is-loading");
  aiCoachCard?.classList.remove("is-ready", "is-expanded-info");
  aiCoachCard?.setAttribute("aria-busy", "true");
  aiCoachResult.innerHTML = `
    <div class="ai-coach-state">
      <span class="mini-loader" aria-hidden="true"></span>
      <span><strong>正在分析今天的身体状态…</strong><br>正在结合 HRV、心率、睡眠和活动生成一份保守计划。</span>
    </div>`;
  if (aiCoachGenerate) {
    aiCoachGenerate.disabled = true;
    aiCoachGenerate.querySelector("strong").textContent = "AI 正在思考";
    aiCoachGenerate.querySelector("small").textContent = "通常需要几秒钟";
  }
}

function renderAiCoachError(error, code = "") {
  if (watchAiContent) {
    watchAiContent.innerHTML = `<div class="watch-ai-empty"><span class="watch-ai-spark" aria-hidden="true">!</span><strong>AI 建议暂时不可用</strong><p>${escapeHtml(error || "请稍后在 iPhone 重试")}</p></div>`;
  }
  if (watchAiRequest) { watchAiRequest.disabled = false; watchAiRequest.textContent = "重试 AI 建议"; }
  if (!aiCoachResult) return;
  aiCoachCard?.classList.remove("is-loading", "is-ready");
  aiCoachCard?.setAttribute("aria-busy", "false");
  const missingKey = code === "ai_not_configured" || /DEEPSEEK_API_KEY|OPENAI_API_KEY|未配置/.test(String(error || ""));
  const title = missingKey ? "AI 还没有配置" : "暂时没能生成今日计划";
  const detail = missingKey
    ? "在项目根目录的 .env 或启动环境里设置 DEEPSEEK_API_KEY（或 OPENAI_API_KEY）后重新启动本机服务。页面不会保存或显示你的密钥。"
    : (error || "请检查网络后再试一次。");
  aiCoachResult.innerHTML = `
    <div class="ai-coach-state ai-coach-error">
      <span><strong>${escapeHtml(title)}</strong>${escapeHtml(detail)}</span>
      <button type="button" class="ai-coach-retry" data-ai-coach-retry>重试</button>
    </div>`;
  if (aiCoachGenerate) {
    aiCoachGenerate.disabled = false;
    aiCoachGenerate.querySelector("strong").textContent = missingKey ? "重新检查 AI 配置" : "重新生成今日计划";
    aiCoachGenerate.querySelector("small").textContent = missingKey ? "配置 DEEPSEEK_API_KEY 后点这里重试" : "点击后重新请求 AI";
  }
}

watchAiRequest?.addEventListener("click", () => {
  if (watchAiRequest.disabled) return;
  watchAiRequest.disabled = true;
  void generateAiCoachPlan({ force: Boolean(aiCoachResultCache?.plan) }).finally(() => {
    if (watchAiRequest) watchAiRequest.disabled = false;
  });
});

function chatMessageMarkup(message, className = "watch-chat-bubble") {
  const role = message?.role === "assistant" ? "assistant" : "user";
  return `<article class="${className} is-${role}"><span>${escapeHtml(message?.content || "")}</span></article>`;
}

function renderWatchChat() {
  if (watchChatMessages && watchChatEmpty) {
    const allMessages = Array.isArray(watchChatMessagesState) ? watchChatMessagesState : [];
    const messages = allMessages.slice(-8);
    const canStartChat = messages.length === 0 || messages.at(-1)?.role === "assistant";
    watchChatMessages.innerHTML = messages.map((message) => chatMessageMarkup(message, "watch-chat-bubble")).join("");
    watchChatEmpty.hidden = messages.length > 0 || Boolean(watchChatRequestInFlight);
    if (watchChatPrompts) watchChatPrompts.hidden = !canStartChat || Boolean(watchChatRequestInFlight);
    if (watchChatLoading) watchChatLoading.hidden = !watchChatRequestInFlight;
    if (watchChatSend) watchChatSend.disabled = Boolean(watchChatRequestInFlight) || !(watchChatInput?.value?.trim());
    if (watchChatScroll) watchChatScroll.scrollTop = watchChatScroll.scrollHeight;
  }
  renderPhoneConsult();
}

function renderPhoneConsult() {
  if (!phoneConsultMessages || !phoneConsultEmpty) return;
  const allMessages = Array.isArray(watchChatMessagesState) ? watchChatMessagesState : [];
  const messages = allMessages.slice(-20);
  const canStartChat = messages.length === 0 || messages.at(-1)?.role === "assistant";
  phoneConsultMessages.innerHTML = messages.map((message) => chatMessageMarkup(message, "consult-bubble")).join("");
  phoneConsultEmpty.hidden = messages.length > 0 || Boolean(watchChatRequestInFlight);
  if (phoneConsultPrompts) phoneConsultPrompts.hidden = !canStartChat || Boolean(watchChatRequestInFlight);
  if (phoneConsultLoading) phoneConsultLoading.hidden = !watchChatRequestInFlight;
  if (phoneConsultSend) phoneConsultSend.disabled = Boolean(watchChatRequestInFlight) || !(phoneConsultInput?.value?.trim());
  if (phoneConsultScroll) phoneConsultScroll.scrollTop = phoneConsultScroll.scrollHeight;
}

function setWatchChatError(message = "") {
  const text = String(message || "").trim();
  if (watchChatError) {
    watchChatError.textContent = text;
    watchChatError.hidden = !text;
  }
  if (phoneConsultError) {
    phoneConsultError.textContent = text;
    phoneConsultError.hidden = !text;
  }
  watchChatPrompts?.classList.toggle("has-error", Boolean(text));
  phoneConsultPrompts?.classList.toggle("has-error", Boolean(text));
}

function loadWatchChatCache() {
  try {
    const raw = localStorage.getItem(WATCH_CHAT_CACHE_KEY);
    if (!raw) return [];
    const messages = JSON.parse(raw);
    if (!Array.isArray(messages)) return [];
    return messages
      .filter((item) => item && ["user", "assistant"].includes(item.role) && typeof item.content === "string")
      .slice(-20);
  } catch (error) {
    return [];
  }
}

function saveWatchChatCache() {
  try {
    localStorage.setItem(WATCH_CHAT_CACHE_KEY, JSON.stringify(watchChatMessagesState.slice(-20)));
  } catch (error) {
    // Chat remains usable even when local storage is unavailable.
  }
}

function appendWatchChatMessage(role, content) {
  watchChatMessagesState = [
    ...watchChatMessagesState,
    { id: `${role}-${Date.now()}-${Math.random().toString(16).slice(2)}`, role, content: String(content || "") },
  ].slice(-20);
  saveWatchChatCache();
  renderWatchChat();
}

async function sendWatchChatQuestion(rawQuestion) {
  const question = String(rawQuestion || "").trim().slice(0, 600);
  if (!question || watchChatRequestInFlight) return;
  setWatchChatError("");
  const history = watchChatMessagesState.slice(-8).map((item) => ({ role: item.role, content: String(item.content || "").slice(0, 1200) }));
  if (history.at(-1)?.role === "user") history.pop();
  appendWatchChatMessage("user", question);
  watchChatRequestInFlight = true;
  watchChatRequestId = `web-${Date.now()}-${Math.random().toString(16).slice(2)}`;
  renderWatchChat();
  const requestId = watchChatRequestId;
  const controller = new AbortController();
  let didTimeout = false;
  watchChatTimeoutTimer = window.setTimeout(() => {
    didTimeout = true;
    controller.abort();
  }, 105000);
  try {
    const response = await fetch("/api/ai/chat", {
      method: "POST",
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
      body: JSON.stringify({ message: question, history, context: currentAiCoachContext() }),
      signal: controller.signal,
    });
    let payload = null;
    try { payload = await response.json(); } catch (error) { payload = null; }
    const reply = payload?.data?.reply ?? (typeof payload?.reply === "string" ? payload.reply : undefined);
    if (!response.ok || payload?.ok === false || typeof reply !== "string" || !reply.trim()) {
      throw Object.assign(new Error(payload?.error || `请求失败（HTTP ${response.status}）`), { code: payload?.code || "" });
    }
    if (watchChatRequestId !== requestId) return;
    appendWatchChatMessage("assistant", reply.trim().slice(0, 2800));
  } catch (error) {
    if (watchChatRequestId !== requestId) return;
    const message = didTimeout || error?.name === "AbortError"
      ? "DeepSeek 回复超时，请稍后重试。"
      : (error?.message || "DeepSeek 暂时无法回答，请稍后再试。");
    setWatchChatError(message);
  } finally {
    if (watchChatRequestId !== requestId) return;
    window.clearTimeout(watchChatTimeoutTimer);
    watchChatTimeoutTimer = null;
    watchChatRequestInFlight = false;
    watchChatRequestId = null;
    renderWatchChat();
  }
}

watchChatForm?.addEventListener("submit", (event) => {
  event.preventDefault();
  const question = watchChatInput?.value?.trim() || "";
  if (!question || watchChatRequestInFlight) return;
  if (watchChatInput) watchChatInput.value = "";
  void sendWatchChatQuestion(question);
});

watchChatInput?.addEventListener("input", () => {
  setWatchChatError("");
  renderWatchChat();
});

// A click on the text field should focus it without bubbling into the Watch's
// page-turn gesture handler on trackpads and touch screens.
watchChatForm?.addEventListener("pointerdown", (event) => event.stopPropagation());
watchChatPrompts?.addEventListener("pointerdown", (event) => event.stopPropagation());

document.querySelectorAll("[data-watch-chat-prompt], [data-phone-consult-prompt]").forEach((button) => {
  button.addEventListener("click", () => {
    const question = button.dataset.watchChatPrompt || button.dataset.phoneConsultPrompt || button.textContent || "";
    if (question) void sendWatchChatQuestion(question);
  });
});

phoneConsultForm?.addEventListener("submit", (event) => {
  event.preventDefault();
  const question = phoneConsultInput?.value?.trim() || "";
  if (!question || watchChatRequestInFlight) return;
  if (phoneConsultInput) phoneConsultInput.value = "";
  void sendWatchChatQuestion(question);
});

phoneConsultForm?.addEventListener("pointerdown", (event) => event.stopPropagation());
phoneConsultPrompts?.addEventListener("pointerdown", (event) => event.stopPropagation());

phoneConsultInput?.addEventListener("input", () => {
  setWatchChatError("");
  renderPhoneConsult();
});

window.addEventListener("storage", (event) => {
  if (event.key !== WATCH_CHAT_CACHE_KEY || !event.newValue) return;
  try {
    const next = JSON.parse(event.newValue);
    if (!Array.isArray(next)) return;
    watchChatMessagesState = next
      .filter((item) => item && ["user", "assistant"].includes(item.role) && typeof item.content === "string")
      .slice(-20);
    renderWatchChat();
    renderPhoneConsult();
  } catch (error) {
    // Ignore malformed external cache updates.
  }
});

function loadAiCoachCache() {
  try {
    const raw = localStorage.getItem(AI_COACH_CACHE_KEY);
    if (!raw) return null;
    const cached = JSON.parse(raw);
    if (!cached || cached.version !== 1 || !cached.plan) return null;
    const context = currentAiCoachContext();
    if (cached.contextFingerprint !== aiCoachFingerprint(context)) return null;
    return cached;
  } catch (error) {
    return null;
  }
}

function aiCoachFingerprint(context) {
  return JSON.stringify([
    context.sourceType,
    context.date,
    context.latestHRV,
    context.hrvBaseline,
    context.sleepDurationHours,
    context.sleepScore,
    context.stepsToday,
    context.daylightMinutesToday,
    context.restingHeartRate,
    context.mood,
    context.caffeine,
  ]);
}

function saveAiCoachCache(plan, context) {
  try {
    const cached = {
      version: 1,
      generatedAt: plan.generatedAt || new Date().toISOString(),
      sourceLabel: aiSourceDescription(),
      contextFingerprint: aiCoachFingerprint(context),
      plan,
    };
    localStorage.setItem(AI_COACH_CACHE_KEY, JSON.stringify(cached));
    aiCoachResultCache = cached;
  } catch (error) {
    // Local storage can be unavailable in private browsing.
  }
}

async function generateAiCoachPlan({ force = false } = {}) {
  if (aiCoachRequestInFlight || !aiCoachResult) return;
  const context = currentAiCoachContext();
  const cached = force ? null : (aiCoachResultCache || loadAiCoachCache());
  if (cached && cached.plan && cached.contextFingerprint === aiCoachFingerprint(context)) {
    renderAiCoachPlan(cached.plan, { fromCache: true, generatedAt: cached.generatedAt, sourceLabel: cached.sourceLabel });
    if (aiCoachGenerate) aiCoachGenerate.disabled = false;
    if (watchAiRequest) watchAiRequest.disabled = false;
    return;
  }
  aiCoachRequestInFlight = true;
  renderAiCoachLoading();
  const controller = new AbortController();
  const timeout = window.setTimeout(() => controller.abort(), 105000);
  try {
    const response = await fetch("/api/ai/today-plan", {
      method: "POST",
      headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
      body: JSON.stringify({ context, refreshNonce: force ? Date.now() : undefined }),
      signal: controller.signal,
    });
    let payload = null;
    try { payload = await response.json(); } catch (error) { payload = null; }
    if (!response.ok || !payload?.ok || !payload?.data) {
      throw Object.assign(new Error(payload?.error || `请求失败（HTTP ${response.status}）`), { code: payload?.code || "" });
    }
    aiCoachResultCache = { version: 1, generatedAt: payload.data.generatedAt, sourceLabel: aiSourceDescription(), contextFingerprint: aiCoachFingerprint(context), plan: payload.data };
    saveAiCoachCache(payload.data, context);
    renderAiCoachPlan(payload.data, { sourceLabel: aiSourceDescription() });
  } catch (error) {
    const message = error?.name === "AbortError" ? "AI 请求超时，请稍后重试。" : (error?.message || "AI 服务暂时不可用");
    renderAiCoachError(message, error?.code || "");
  } finally {
    window.clearTimeout(timeout);
    aiCoachRequestInFlight = false;
  }
}

async function hydrateHealthData() {
  try {
    let response = await fetch("./apple-health-summary.json", { cache: "no-store" });
    if (!response.ok) {
      response = await fetch("./apple-health-summary.example.json", { cache: "no-store" });
    }
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const summary = await response.json();
    const latest = Number(summary.latestHRV);
    const baseline = Number(summary.hrvBaseline);
    const dailyMedian = Number(summary.hrvDailyMedian);
    if (Number.isFinite(latest)) liveHealthData.latestHrv = latest;
    if (Number.isFinite(baseline)) liveHealthData.baselineHrv = baseline;
    if (Number.isFinite(dailyMedian)) liveHealthData.hrvDailyMedian = dailyMedian;
    if (Number.isFinite(Number(summary.pressureScore))) {
      liveHealthData.pressureScore = Math.max(0, Math.min(100, Number(summary.pressureScore)));
    }
    if (summary.pressureStatus) liveHealthData.pressureStatus = summary.pressureStatus;
    if (summary.pressureLabel) {
      liveHealthData.pressureLabel = summary.pressureLabel;
      const relation = dailyMedian >= baseline ? "高于" : "低于";
      liveHealthData.pressureDetail = `今日中位数 ${dailyMedian} ms，${relation}个人基线 ${baseline} ms`;
    }
    if (summary.latestHRVTimestamp) liveHealthData.latestHrvTimestamp = summary.latestHRVTimestamp;
    if (Array.isArray(summary.hrvTrend) && summary.hrvTrend.length) {
      liveHealthData.hrvTrendDetails = summary.hrvTrend;
      liveHealthData.trend = summary.hrvTrend.map((item) => Number(item.value)).filter(Number.isFinite);
    }
    if (Number.isFinite(Number(summary.sleepScore))) liveHealthData.sleepScore = Number(summary.sleepScore);
    if (summary.sleepDurationText) liveHealthData.sleepDuration = summary.sleepDurationText;
    if (summary.sleepDeepText) liveHealthData.sleepDeep = summary.sleepDeepText;
    if (summary.sleepRemText) liveHealthData.sleepRem = summary.sleepRemText;
    if (summary.sleepCoreText) liveHealthData.sleepCoreText = summary.sleepCoreText;
    if (Number.isFinite(Number(summary.stepsToday))) liveHealthData.steps = Number(summary.stepsToday);
    if (Number.isFinite(Number(summary.daylightMinutesToday))) liveHealthData.daylightMinutes = Number(summary.daylightMinutesToday);
    if (Number.isFinite(Number(summary.latestHeartRate))) liveHealthData.latestHeartRate = Number(summary.latestHeartRate);
    if (Number.isFinite(Number(summary.restingHeartRateToday))) liveHealthData.restingHeartRate = Number(summary.restingHeartRateToday);
    if (Number.isFinite(Number(summary.latestSDNN))) liveHealthData.sdnn = Number(summary.latestSDNN);
    if (Array.isArray(summary.daylightTimeline)) liveHealthData.daylightTimeline = summary.daylightTimeline;
    if (Array.isArray(summary.stepHours)) liveHealthData.stepHours = summary.stepHours;
    if (Array.isArray(summary.pressureChecks)) liveHealthData.pressureChecks = summary.pressureChecks;
    lastSeenAutoSampleTimestamp = liveHealthData.latestHrvTimestamp;
    renderWatchHealthData();
    renderPhoneHealthData();
  } catch (error) {
    console.warn("Unable to load Apple Health summary", error);
  }
}

function renderPhoneSleepDetail() {
  const stages = [
    { name: "深睡", value: liveHealthData.sleepDeep, width: 14, color: "#6867c8" },
    { name: "REM", value: liveHealthData.sleepRem, width: 28, color: "#7b79db" },
    { name: "核心睡眠", value: liveHealthData.sleepCoreText, width: 48, color: "#8fa4e4" },
    { name: "清醒", value: liveHealthData.sleepAwakeText, width: 10, color: "#e7c3b5" },
  ];
  phoneDetailScroll.innerHTML = `
    <div class="phone-detail-title-row"><button type="button" data-phone-detail-back aria-label="返回今日概览">‹ 返回</button><span>Apple Health</span></div>
    <div class="phone-detail-title"><span>SLEEP</span><h2>昨夜睡眠</h2><p>12月24日 · 7小时10分</p></div>
    <section class="phone-detail-hero phone-detail-hero-sleep">
      <div><span>睡眠评分</span><strong>${liveHealthData.sleepScore}<em>分</em></strong><p>恢复状态良好</p></div>
      <div class="phone-detail-badge">本地估算</div>
    </section>
    <section class="phone-detail-card">
      <div class="phone-detail-card-head"><div><span>睡眠阶段</span><small>Apple Health</small></div><strong>${liveHealthData.sleepDuration}</strong></div>
      <div class="phone-sleep-stack">${stages.map((stage) => `<i style="width:${stage.width}%;background:${stage.color}" title="${stage.name}"></i>`).join("")}</div>
      <div class="phone-detail-stage-grid">${stages.map((stage) => `<div><i style="background:${stage.color}"></i><span>${stage.name}</span><b>${stage.value}</b></div>`).join("")}</div>
    </section>
    <section class="phone-detail-card phone-detail-note"><b>评分怎么来的？</b><p>时长 76% + 深睡比例 14% + REM 比例 14%，这是个人估算，不是 Apple 官方睡眠评分。</p></section>
    <section class="phone-detail-card phone-detail-insight"><b>今天怎么安排</b><p>昨夜恢复状态良好，上午适合保持稳定节奏，不需要安排额外刺激性的高强度训练。</p></section>`;
}

function renderPhoneStepsDetail() {
  const maxSteps = Math.max(...liveHealthData.stepHours.map((item) => item.steps), 1);
  phoneDetailScroll.innerHTML = `
    <div class="phone-detail-title-row"><button type="button" data-phone-detail-back aria-label="返回今日概览">‹ 返回</button><span>Apple Health</span></div>
    <div class="phone-detail-title"><span>ACTIVITY</span><h2>今日步数</h2><p>12月24日 · 当地累计</p></div>
    <section class="phone-detail-hero phone-detail-hero-steps">
      <div><span>STEPS</span><strong>${new Intl.NumberFormat("zh-CN").format(liveHealthData.steps)}<em>步</em></strong><p>已经完成今天的小目标</p></div>
      <div class="phone-detail-badge">Apple Health</div>
    </section>
    <section class="phone-detail-card">
      <div class="phone-detail-card-head"><div><span>今日活动</span><small>主要来自 iPhone 和 Apple Watch</small></div></div>
      <div class="phone-hour-chart" role="img" aria-label="今日步数按小时分布">${liveHealthData.stepHours.map((item) => `<div class="phone-hour-bar"><i style="height:${Math.max(12, Math.round(item.steps / maxSteps * 68))}px"></i><b>${item.steps >= 1000 ? `${(item.steps / 1000).toFixed(1)}k` : item.steps}</b><small>${item.hour.replace(':00', '')}</small></div>`).join("")}</div>
    </section>
    <section class="phone-detail-mini-grid">
      <article><span>晒太阳</span><strong>${liveHealthData.daylightMinutes}<em>分钟</em></strong><small>Time in Daylight</small></article>
      <article><span>静息心率</span><strong>${liveHealthData.restingHeartRate}<em>bpm</em></strong><small>今日记录</small></article>
      <article><span>最新心率</span><strong>${liveHealthData.latestHeartRate}<em>bpm</em></strong><small>Apple Health</small></article>
      <article><span>HRV SDNN</span><strong>${liveHealthData.sdnn}<em>ms</em></strong><small>最新记录</small></article>
    </section>
    <section class="phone-detail-card phone-detail-insight"><b>今天怎么用</b><p>把步数和 HRV、睡眠放在一起看，比单独盯住一天的数字更有参考价值。</p></section>`;
}

function openPhoneDetail(detail) {
  if (!phoneDetailLayer || !phoneDetailScroll) return;
  if (detail === "sleep") renderPhoneSleepDetail();
  else renderPhoneStepsDetail();
  phoneScreen?.classList.add("is-detail-open");
  phoneContent?.setAttribute("inert", "");
  const activeView = phoneContent?.querySelector(".phone-view.is-active");
  activeView?.setAttribute("aria-hidden", "true");
  const tabbar = document.querySelector("#phone-panel .phone-tabbar");
  tabbar?.setAttribute("inert", "");
  tabbar?.setAttribute("aria-hidden", "true");
  phoneDetailLayer.classList.add("is-open");
  phoneDetailLayer.setAttribute("aria-hidden", "false");
  phoneDetailScroll.scrollTop = 0;
  phoneDetailScroll.querySelector("[data-phone-detail-back]")?.focus({ preventScroll: true });
}

function closePhoneDetail({ restoreFocus = true } = {}) {
  if (!phoneDetailLayer) return;
  const wasOpen = phoneDetailLayer.classList.contains("is-open");
  phoneDetailLayer.classList.remove("is-open");
  phoneDetailLayer.setAttribute("aria-hidden", "true");
  phoneScreen?.classList.remove("is-detail-open");
  phoneContent?.removeAttribute("inert");
  const activeView = phoneContent?.querySelector(".phone-view.is-active");
  activeView?.setAttribute("aria-hidden", "false");
  const tabbar = document.querySelector("#phone-panel .phone-tabbar");
  tabbar?.removeAttribute("inert");
  tabbar?.removeAttribute("aria-hidden");
  if (phoneDetailScroll) phoneDetailScroll.innerHTML = "";
  if (wasOpen && restoreFocus) {
    document.querySelector('[data-phone-detail]:not([hidden])')?.focus?.({ preventScroll: true });
  }
}

const detailClassNames = {
  high: "is-high",
  notice: "is-notice",
  mild: "is-mild",
  calm: "is-calm",
};

function detailPressureClass(item) {
  if (item?.pressureKey) return `is-${item.pressureKey}`;
  return detailClassNames[classifyPressure(Number(item?.rmssd)).key] || "";
}

function renderHRVDetail() {
  const checks = allPressureChecks().filter((item) => item.source !== "manual");
  const latestCheck = checks[0];
  const trendPressureKey = latestCheck ? (latestCheck.pressureKey || classifyHistoryPressure(latestCheck.rmssd).key) : "calm";
  const trendPressureLabel = latestCheck ? (latestCheck.pressureLabel || classifyHistoryPressure(latestCheck.rmssd).label) : "暂无检查";
  const hasLiveReading = liveBridgeMode === "live" || liveBridgeMode === "offline" || livePressureChecks.length > 0;
  const liveRows = livePressureChecks.map((item) => ({ date: item.sampleTime || item.bucket, value: item.rmssd, count: 1, live: true }));
  const baseTrendRows = liveHealthData.sourceType === "healthkit"
    ? liveHealthData.trend.map((value, index) => ({ date: `D${index + 1}`, value, count: null }))
    : liveHealthData.hrvTrendDetails;
  const rows = [...(hasLiveReading ? liveRows : baseTrendRows), ...(hasLiveReading ? baseTrendRows : [])].reverse();
  const maxValue = Math.max(...rows.map((item) => Number(item.value)), Number(liveHealthData.baselineHrv) || 1, 1);
  const chartBars = [...rows].reverse().map((item, index, items) => {
    const height = Math.max(12, Math.round((item.value / maxValue) * 48));
    const current = index === items.length - 1;
    return `<span class="detail-bar ${current ? "is-current" : ""}" style="height:${height}px" title="${item.date} · ${item.value} ms"><i></i></span>`;
  }).join("");
  watchDetailSource.textContent = hasLiveReading ? "APPLE WATCH · LIVE RMSSD" : "APPLE HEALTH · RMSSD";
  watchDetailScroll.innerHTML = `
    <div class="watch-detail-title"><span>HRV 趋势</span><strong>最近 14 天</strong></div>
    <div class="watch-detail-hero">
      <div><small>${hasLiveReading ? "Watch 实时 RMSSD" : "最新 RMSSD"}</small><b>${liveHealthData.latestHrv == null ? "—" : Number(liveHealthData.latestHrv).toFixed(liveHealthData.latestHrv % 1 ? 1 : 0)}<em>ms</em></b><p>${hasLiveReading ? `实时采集 · ${formatLiveTimestamp(liveHealthData.latestHrvTimestamp)}` : "2026年12月24日 15:30"}</p></div>
      <div class="watch-detail-orbit"><span>${trendPressureLabel}<small>${latestCheck ? `${latestCheck.bucket} · ${latestCheck.sourceLabel}` : ""}</small></span></div>
    </div>
    <div class="watch-detail-chart-card">
      <div class="watch-detail-chart-head"><span>有记录日期</span><strong>${liveHealthData.baselineHrv == null ? "基线待建立" : `基线 ${liveHealthData.baselineHrv} ms`}</strong></div>
      <div class="detail-bars" role="img" aria-label="近 14 天 HRV 趋势柱状图">${chartBars}</div>
      <div class="detail-chart-axis"><span>${hasLiveReading ? "最近" : "12/11"}</span><span>${hasLiveReading ? "历次" : "12/18"}</span><span>${hasLiveReading ? "现在" : "12/24"}</span></div>
    </div>
    <div class="watch-detail-note"><b>今天</b><span>${liveHealthData.hrvDailyMedian == null ? "" : `今日 RMSSD 中位数 ${liveHealthData.hrvDailyMedian} ms，`}最新记录 ${liveHealthData.latestHrv ?? "—"} ms；SDNN ${liveHealthData.sdnn ?? "—"} ms。<br>最新自动检查：${trendPressureLabel}${latestCheck?.bucket ? ` · ${latestCheck.bucket}` : ""}。</span></div>
    <div class="watch-detail-section-title"><span>历史记录</span><small>${rows.length} 个有记录日期</small></div>
    <div class="watch-detail-history-list">
      ${rows.map((item, index) => `
        <button type="button" class="watch-detail-history-item" data-hrv-history-index="${index}">
          <span class="history-date">${item.date.slice(5).replace("-", "/")}</span>
          <span class="history-main"><b>${item.value}</b><small>ms</small></span>
          <span class="history-meta">${item.live ? "Watch 实时" : `${item.count} 条记录`}</span>
          <b class="detail-arrow">›</b>
        </button>`).join("")}
    </div>`;
}

function allPressureChecks() {
  return [...liveHealthData.pressureChecks, ...manualPressureChecks, ...livePressureChecks].sort((a, b) => String(b.timestamp).localeCompare(String(a.timestamp)));
}

function estimatedLivePressureScore(rmssd, baseline = liveHealthData.pressureBaseline) {
  const value = Number(rmssd);
  const base = Number(baseline);
  if (!Number.isFinite(value) || !Number.isFinite(base) || base <= 0) return null;
  const ratio = Math.max(0.35, Math.min(2.2, value / base));
  return Math.max(0, Math.min(100, Math.round(92 - ratio * 58)));
}

function renderPressureDetail() {
  const checks = allPressureChecks();
  const latest = checks[0];
  const counts = checks.reduce((result, item) => {
    const key = item.pressureKey || classifyHistoryPressure(item.rmssd).key;
    result[key] = (result[key] || 0) + 1;
    return result;
  }, {});
  const autoChecks = checks.filter((item) => item.source !== "manual" || item.source === "live");
  const latestAuto = autoChecks[0];
  const latestResult = latestAuto ? (latestAuto.pressureKey || classifyHistoryPressure(latestAuto.rmssd).key) : "calm";
  const latestLabel = latestAuto ? (latestAuto.pressureLabel || classifyHistoryPressure(latestAuto.rmssd).label) : "暂无数据";
  watchDetailSource.textContent = checks.some((item) => item.source === "live") ? "WATCH 实时 + APPLE HEALTH" : "每 30 分钟自动检查";
  if (!checks.some((item) => item.source === "live")) {
    watchDetailScroll.querySelector("[data-live-history]")?.remove();
  }
  watchDetailScroll.innerHTML = `
    <div class="watch-detail-title"><span>压力历史</span><strong>${checks.length} 次检查</strong></div>
    <div class="watch-detail-hero pressure-hero">
      <div><small>${latestAuto?.source === "live" ? "最近一次 Watch 实时" : "最近一次自动检查"}</small><b>${latestAuto ? Number(latestAuto.rmssd).toFixed(latestAuto.rmssd % 1 ? 1 : 0) : "—"}<em>ms</em></b><p>${latestLabel}${latestAuto?.source === "live" ? ` · ${formatLiveTimestamp(latestAuto.timestamp)}` : latestAuto?.sampleAt ? ` · ${latestAuto.sampleAt.slice(11, 16)}` : ""}</p></div>
      <div class="watch-detail-orbit is-pressure"><span>${latestAuto?.sourceLabel || "等待检查"}</span></div>
    </div>
    <div class="pressure-history-summary">
      <div><i class="dot high"></i><b>${counts.high || 0}</b><span>压力爆了</span></div>
      <div><i class="dot notice"></i><b>${counts.notice || 0}</b><span>注意压力</span></div>
      <div><i class="dot mild"></i><b>${counts.mild || 0}</b><span>一丝丝压力</span></div>
      <div><i class="dot calm"></i><b>${counts.calm || 0}</b><span>毫无压力</span></div>
    </div>
    <div class="auto-check-banner">
      <span><i></i>每 30 分钟自动检查</span><b id="detail-auto-status">${autoCheckEnabled ? "已开启" : "已暂停"}</b>
    </div>
    <div class="watch-detail-section-title"><span>检测记录</span><small>${checks.some((item) => item.source === "live") ? "Watch 实时 + Apple Health" : "Apple Health 30 分钟档位"}</small></div>
    <div class="watch-detail-history-list">
      ${checks.length ? checks.map((item) => {
        const pressureKey = item.pressureKey || classifyHistoryPressure(item.rmssd).key;
        const pressureLabel = item.pressureLabel || classifyHistoryPressure(item.rmssd).label;
        const time = item.bucket || item.sampleTime || "刚刚";
        const sourceLabel = item.sourceLabel || (item.source === "manual" ? "手动演示" : "自动检查");
        return `<button type="button" class="watch-detail-history-item pressure-history-item" data-pressure-history-id="${item.id}">
          <span class="history-date">${time}</span>
          <span class="history-main"><b>${Number(item.rmssd).toFixed(item.rmssd % 1 ? 1 : 0)}</b><small>ms</small></span>
          <span class="history-status ${pressureKey}">${pressureLabel}</span>
          <span class="history-source ${item.source}">${sourceLabel}</span>
          <b class="detail-arrow">›</b>
        </button>`;
      }).join("") : '<div class="watch-detail-empty">还没有压力检测历史<br><small>新 HRV 样本到达后会自动记录</small></div>'}
    </div>`;
}

function renderSleepDetail() {
  watchDetailSource.textContent = "APPLE HEALTH · SLEEP ANALYSIS";
  watchDetailScroll.innerHTML = `
    <div class="watch-detail-title"><span>睡眠评分</span><strong>${liveHealthData.sourceType === "healthkit" ? "Watch 最新快照" : "12月24日"}</strong></div>
    <div class="watch-detail-hero sleep-hero">
      <div><small>昨夜恢复评分</small><b>${liveHealthData.sleepScore ?? "—"}<em>分</em></b><p>睡眠时长 ${liveHealthData.sleepDuration || "—"}</p></div>
      <div class="watch-detail-orbit is-sleep"><span>时长＋阶段</span></div>
    </div>
    <div class="sleep-stage-card">
      <div><span>深睡</span><b>${liveHealthData.sleepDeep || "—"}</b></div>
      <div><span>REM</span><b>${liveHealthData.sleepRem || "—"}</b></div>
      <div><span>核心睡眠</span><b>${liveHealthData.sleepCoreText || "—"}</b></div>
      <div><span>清醒</span><b>${liveHealthData.sleepAwakeText || "—"}</b></div>
    </div>
    <div class="watch-detail-note"><b>怎么算的？</b><span>评分根据睡眠时长、深睡和 REM 比例本地估算，并不是 Apple 官方健康评分。</span></div>
    <div class="watch-detail-note"><b>来源</b><span>Apple Health Sleep Analysis 夜间睡眠阶段记录。</span></div>`;
}

function renderActivityDetail(metric) {
  watchDetailSource.textContent = "APPLE HEALTH · TODAY";
  if (metric === "daylight") {
    watchDetailScroll.innerHTML = `
      <div class="watch-detail-title"><span>晒太阳</span><strong>今日累计</strong></div>
      <div class="watch-detail-hero sun-hero">
        <div><small>TIME IN DAYLIGHT</small><b>${liveHealthData.daylightMinutes ?? "—"}<em>分钟</em></b><p>${liveHealthData.sourceType === "healthkit" ? "Watch 最新快照" : "12月24日 · Apple Watch"}</p></div>
        <div class="watch-detail-orbit is-sun"><span>今日</span></div>
      </div>
      <div class="watch-detail-note"><b>为什么在意它？</b><span>白天接触自然光有助于稳定昼夜节律，也会为晚间睡眠提供参考。</span></div>
      <div class="watch-detail-note"><b>数据来源</b><span>Apple Health 的 Time in Daylight 记录。只有在手表记录到实际日照样本时才会累计。</span></div>
      <div class="watch-detail-section-title"><span>今天的时间线</span><small>${liveHealthData.sourceType === "healthkit" ? "Watch 快照未含明细" : "共 6 条日照记录"}</small></div>
      <div class="watch-detail-history-list">
        ${liveHealthData.daylightTimeline.length ? liveHealthData.daylightTimeline.map((item) => `<div class="watch-detail-history-item static"><span class="history-date">${item.range}</span><span class="history-status mild">${item.minutes} 分钟</span></div>`).join("") : '<div class="watch-detail-empty">当前只同步了今日累计分钟数<br><small>后续可由 HealthKit 尝试补充明细</small></div>'}
      </div>`;
    return;
  }
  watchDetailScroll.innerHTML = `
    <div class="watch-detail-title"><span>步数</span><strong>今日累计</strong></div>
    <div class="watch-detail-hero steps-hero">
      <div><small>STEPS</small><b>${liveHealthData.steps == null ? "—" : new Intl.NumberFormat("zh-CN").format(liveHealthData.steps)}<em>步</em></b><p>${liveHealthData.sourceType === "healthkit" ? "Watch 最新快照" : "12月24日 · Apple Health"}</p></div>
      <div class="watch-detail-orbit is-steps"><span>今日</span></div>
    </div>
    <div class="sleep-stage-card activity-stages">
      <div><span>晒太阳</span><b>${liveHealthData.daylightMinutes ?? "—"} 分钟</b></div>
      <div><span>静息心率</span><b>${liveHealthData.restingHeartRate ?? "—"} bpm</b></div>
      <div><span>最新心率</span><b>${liveHealthData.latestHeartRate ?? "—"} bpm</b></div>
      <div><span>SDNN</span><b>${liveHealthData.sdnn ?? "—"} ms</b></div>
    </div>
    <div class="watch-detail-note"><b>步数来源</b><span>Apple Health 当天全部 Step Count 记录汇总，可能来自 iPhone 和 Apple Watch。</span></div>
    <div class="watch-detail-section-title"><span>按小时分布</span><small>${liveHealthData.stepHours.length ? "今日主要活动" : "HealthKit 未提供小时明细"}</small></div>
    <div class="sleep-stage-card activity-stages">
      ${liveHealthData.stepHours.length ? liveHealthData.stepHours.map((item) => `<div><span>${item.hour}</span><b>${new Intl.NumberFormat("zh-CN").format(item.steps)} 步</b></div>`).join("") : '<div><span>当前快照</span><b>仅今日累计</b></div>'}
    </div>
    <div class="watch-detail-note"><b>怎么用</b><span>把步数和 HRV、睡眠放在一起看，比单独看某一天的数字更有帮助。</span></div>`;
}

function openWatchDetail(detail) {
  if (!watchDetailOverlay || !watchDetailScroll) return;
  detailOpen = true;
  detailMode = detail;
  watchDetailOverlay.classList.add("is-open");
  watchDetailOverlay.setAttribute("aria-hidden", "false");
  watchDetailScroll.scrollTop = 0;
  if (detail === "hrv") renderHRVDetail();
  else if (detail === "pressure") renderPressureDetail();
  else if (detail === "sleep") renderSleepDetail();
  else if (detail === "daylight") renderActivityDetail("daylight");
  else renderActivityDetail("steps");
  window.requestAnimationFrame(() => watchDetailBack?.focus({ preventScroll: true }));
}

function closeWatchDetail() {
  if (!watchDetailOverlay) return;
  detailOpen = false;
  detailMode = null;
  watchDetailOverlay.classList.remove("is-open");
  watchDetailOverlay.setAttribute("aria-hidden", "true");
  watchDetailScroll.innerHTML = "";
  const returnTarget = document.querySelector(`[data-watch-detail]:not([hidden])`);
  returnTarget?.focus?.({ preventScroll: true });
}

watchDetailBack?.addEventListener("click", closeWatchDetail);
document.querySelectorAll("[data-watch-detail]").forEach((button) => {
  button.addEventListener("click", (event) => {
    event.preventDefault();
    event.stopPropagation();
    openWatchDetail(button.dataset.watchDetail);
  });
});

function formatAutoCheckTime(date) {
  return new Intl.DateTimeFormat("zh-CN", { hour: "2-digit", minute: "2-digit", hour12: false }).format(date);
}

function updateAutoCheckStatus(message = "") {
  if (!autoCheckStatus) return;
  if (!autoCheckEnabled) {
    autoCheckStatus.textContent = "已暂停 · 手动测量仍可使用";
    return;
  }
  const nextText = nextAutoCheckAt ? `下次 ${formatAutoCheckTime(nextAutoCheckAt)}` : "正在安排下一次检查";
  autoCheckStatus.textContent = message || `已开启 · ${nextText}`;
  const detailStatus = document.querySelector("#detail-auto-status");
  if (detailStatus) detailStatus.textContent = "已开启";
}

function nextAutoCheckTimestamp() {
  nextAutoCheckAt = new Date(Date.now() + 30 * 60 * 1000);
}

function scheduleAutoCheck() {
  window.clearTimeout(autoCheckTimer);
  if (!autoCheckEnabled) {
    nextAutoCheckAt = null;
    updateAutoCheckStatus();
    return;
  }
  nextAutoCheckTimestamp();
  updateAutoCheckStatus();
  autoCheckTimer = window.setTimeout(runAutoCheck, 30 * 60 * 1000);
}

function runAutoCheck({ manualTrigger = false } = {}) {
  if (!autoCheckEnabled && !manualTrigger) return;
  lastAutoCheckAt = new Date();
  const hasData = Number.isFinite(Number(liveHealthData.latestHrv));
  if (hasData) {
    updateAutoCheckStatus(`已开启 · 上次检查 ${formatAutoCheckTime(lastAutoCheckAt)} · 已是最新 HRV 样本`);
  } else {
    updateAutoCheckStatus("已开启 · 未发现新的 HRV 样本");
  }
  scheduleAutoCheck();
}

autoCheckToggle?.addEventListener("click", () => {
  autoCheckEnabled = !autoCheckEnabled;
  autoCheckToggle.setAttribute("aria-checked", String(autoCheckEnabled));
  autoCheckToggle.textContent = autoCheckEnabled ? "自动检查 · 开" : "自动检查 · 关";
  autoCheckToggle.classList.toggle("is-off", !autoCheckEnabled);
  if (detailOpen) renderPressureDetail();
  scheduleAutoCheck();
});

autoCheckNow?.addEventListener("click", () => runAutoCheck({ manualTrigger: true }));

document.addEventListener("keydown", (event) => {
  if (event.key === "Escape" && detailOpen) closeWatchDetail();
});

document.querySelectorAll(".watch-page [data-watch-page]").forEach((element) => {
  element.addEventListener("click", () => setWatchPage(Number(element.dataset.watchPage)));
});

document.querySelectorAll(".preview-page-controls [data-watch-page]").forEach((button) => {
  button.addEventListener("click", () => {
    hidePageIndicators();
    setWatchPage(Number(button.dataset.watchPage));
  });
});

let wheelLockedUntil = 0;
watchShell.addEventListener("wheel", (event) => {
  if (detailOpen) return;
  if (activeWatchPage === 2 && event.target.closest?.(".watch-ai-scroll") && watchAiContent && watchAiContent.scrollHeight > watchAiContent.clientHeight) {
    // Let the third-page advice panel scroll before treating the wheel as
    // a page-turn gesture.
    return;
  }
  if (activeWatchPage === 3 && event.target.closest?.(".watch-chat-scroll") && watchChatScroll && watchChatScroll.scrollHeight > watchChatScroll.clientHeight) {
    return;
  }
  event.preventDefault();
  peekPageIndicators();
  const now = performance.now();
  if (now < wheelLockedUntil) return;
  const delta = Math.abs(event.deltaY) >= Math.abs(event.deltaX) ? event.deltaY : event.deltaX;
  if (Math.abs(delta) < 3) return;
  const next = Math.max(0, Math.min(3, activeWatchPage + (delta > 0 ? 1 : -1)));
  wheelLockedUntil = now + 360;
  if (next !== activeWatchPage) setWatchPage(next);
}, { passive: false });

let pointerStart = null;
watchPages.forEach((section) => {
  section.addEventListener("pointerdown", (event) => {
    if (detailOpen || event.target.closest("button") || event.target.closest("input") || event.target.closest(".watch-ai-scroll") || event.target.closest(".watch-chat-scroll")) return;
    pointerStart = { x: event.clientX, y: event.clientY };
  });
  section.addEventListener("pointerup", (event) => {
    if (!pointerStart) return;
    const dy = event.clientY - pointerStart.y;
    const dx = event.clientX - pointerStart.x;
    pointerStart = null;
    if (Math.abs(dy) > Math.abs(dx) && Math.abs(dy) > 34) {
      const next = Math.max(0, Math.min(3, activeWatchPage + (dy < 0 ? 1 : -1)));
      if (next !== activeWatchPage) setWatchPage(next);
    }
  });
});

document.querySelector("#watch-pages")?.addEventListener("keydown", (event) => {
  if (!["ArrowUp", "ArrowDown", "PageUp", "PageDown", "Escape"].includes(event.key)) return;
  const target = event.target;
  const isEditable = target instanceof HTMLElement && (target.isContentEditable || ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName));
  if (isEditable) {
    if (event.key === "Escape") target.blur();
    return;
  }
  if (detailOpen) {
    if (event.key === "Escape") {
      event.preventDefault();
      closeWatchDetail();
    } else if (watchDetailScroll) {
      event.preventDefault();
      watchDetailScroll.scrollTop += event.key === "ArrowDown" || event.key === "PageDown" ? 70 : -70;
    }
    return;
  }
  const forward = event.key === "ArrowDown" || event.key === "PageDown";
  event.preventDefault();
  const next = Math.max(0, Math.min(3, activeWatchPage + (forward ? 1 : -1)));
  if (next !== activeWatchPage) setWatchPage(next);
});

watchCrown.addEventListener("wheel", (event) => {
  if (detailOpen) {
    event.preventDefault();
    if (watchDetailScroll) watchDetailScroll.scrollTop += event.deltaY;
    return;
  }
  if (activeWatchPage === 2 && watchAiContent && watchAiContent.scrollHeight > watchAiContent.clientHeight) {
    return;
  }
  if (activeWatchPage === 3 && watchChatScroll && watchChatScroll.scrollHeight > watchChatScroll.clientHeight) {
    return;
  }
  event.preventDefault();
  peekPageIndicators();
  const now = performance.now();
  if (now < wheelLockedUntil) return;
  const next = Math.max(0, Math.min(3, activeWatchPage + (event.deltaY > 0 ? 1 : -1)));
  wheelLockedUntil = now + 280;
  if (next !== activeWatchPage) setWatchPage(next);
}, { passive: false });

let crownStartY = null;
watchCrown.addEventListener("pointerdown", (event) => {
  if (!detailOpen) peekPageIndicators(1200);
  crownStartY = event.clientY;
  watchCrown.setPointerCapture?.(event.pointerId);
});
watchCrown.addEventListener("pointermove", (event) => {
  if (crownStartY === null) return;
  if (Math.abs(event.clientY - crownStartY) > 12) {
    if (detailOpen && watchDetailScroll) {
      watchDetailScroll.scrollTop += event.clientY > crownStartY ? 32 : -32;
    } else {
      peekPageIndicators();
      const next = Math.max(0, Math.min(3, activeWatchPage + (event.clientY > crownStartY ? 1 : -1)));
      if (next !== activeWatchPage) setWatchPage(next);
    }
    crownStartY = null;
  }
});
watchCrown.addEventListener("pointerup", () => {
  crownStartY = null;
  if (watchShell.dataset.pageIndicator === "visible") peekPageIndicators(650);
});
watchCrown.addEventListener("pointercancel", () => {
  crownStartY = null;
  hidePageIndicators();
});

function clearMeasurementTimers() {
  window.clearTimeout(measurementTimer);
  window.clearInterval(progressTimer);
}

function resetWatch() {
  clearMeasurementTimers();
  measuring = false;
  complete = false;
  watchDetailExpanded = false;
  watchShell.classList.remove("is-measuring", "is-complete");
  delete watchShell.dataset.pressure;
  setMascotAsset("idle", { swap: false });
  watchButton.classList.remove("is-running");
  watchButton.setAttribute("aria-pressed", "false");
  watchButton.setAttribute("aria-busy", "false");
  setWatchButtonCopy("轻点角色开始", "点击角色测量当前压力");
  watchConnection.textContent = "已连接";
  watchSessionTitle.textContent = "准备好了吗？";
  watchState.textContent = "等待开始";
  watchStateDetail.textContent = "点一下角色，看看今天的压力";
  watchPressureLabel.textContent = "快来测一下当前的状态";
  watchPressureDetail.textContent = "先测一次，再给你对应的心情";
  watchHRV.textContent = "—";
  watchDetail.innerHTML = "保持手腕放松 <span>i</span>";
  watchDetail.setAttribute("aria-expanded", "false");
  watchSpectrumMarker.style.left = "50%";
  watchLaunchCopy.textContent = "在手腕上打开采集界面";
  settingsWatchCopy.textContent = "等待实时测量";
  settingsWatchState.textContent = "已配对";
  setWatchProgress(0, "准备开始");
  hidePageIndicators();
  setWatchPage(0);
}

function stopMeasurement() {
  clearMeasurementTimers();
  measuring = false;
  watchDetailExpanded = false;
  watchShell.classList.remove("is-measuring");
  watchButton.classList.remove("is-running");
  watchButton.setAttribute("aria-pressed", "false");
  watchButton.setAttribute("aria-busy", "false");
  setWatchButtonCopy("继续测量", "点击噜噜继续测量当前压力");
  watchConnection.textContent = "已暂停";
  watchSessionTitle.textContent = "采集已暂停";
  watchState.textContent = "等待继续";
  watchStateDetail.textContent = "再点一下继续获取状态";
  watchPressureLabel.textContent = "先歇一会儿";
  watchPressureDetail.textContent = "暂停不会生成新的压力结果";
  watchDetail.innerHTML = "暂停不会生成结果 <span>i</span>";
  watchDetail.setAttribute("aria-expanded", "false");
  watchLaunchCopy.textContent = "回到手腕上继续采集";
}

function finishMeasurement() {
  clearMeasurementTimers();
  if (["live", "measuring"].includes(liveBridgeMode)) {
    measuring = false;
    watchShell.classList.remove("is-measuring");
    watchButton.classList.remove("is-running");
    setWatchButtonCopy("等待 Watch", "等待 Watch 推送实时结果");
    watchStateDetail.textContent = "等待 Watch/iPhone 推送真实 RMSSD";
    return;
  }
  measuring = false;
  complete = true;
  watchDetailExpanded = false;
  watchShell.classList.remove("is-measuring");
  watchShell.classList.add("is-complete");
  watchButton.classList.remove("is-running");
  watchButton.setAttribute("aria-pressed", "false");
  watchButton.setAttribute("aria-busy", "false");
  const demoMeasurement = demoMeasurements[forcedDemoMeasurementIndex ?? demoMeasurementIndex];
  const demoIndex = forcedDemoMeasurementIndex ?? demoMeasurementIndex;
  forcedDemoMeasurementIndex = null;
  demoMeasurementIndex = (demoIndex + 1) % demoMeasurements.length;
  demoControls.forEach((button) => button.classList.toggle("is-active", Number(button.dataset.demoIndex) === demoMeasurementIndex));
  if (demoSelectedLabel) demoSelectedLabel.textContent = `下一次演示：${demoMeasurements[demoMeasurementIndex].rmssd} ms · ${demoMeasurements[demoMeasurementIndex].label}`;
  const pressure = setPressureResult(demoMeasurement.rmssd);
  setWatchButtonCopy("再测一次", "点击噜噜重新测量当前压力");
  watchConnection.textContent = "已更新";
  watchSessionTitle.textContent = "结果出来啦";
  watchState.textContent = "获得有效 RR";
  watchStateDetail.textContent = "根据 RMSSD 毫秒值给出提示";
  watchDetail.innerHTML = "本次结果已发送到 iPhone <span>i</span>";
  watchDetail.setAttribute("aria-expanded", "false");
  watchLaunchCopy.textContent = `最近一次 12:24 · RMSSD ${demoMeasurement.rmssd} ms`;
  settingsWatchCopy.textContent = `最近一次测量 12:24 · RMSSD ${demoMeasurement.rmssd} ms`;
  settingsWatchState.textContent = "已更新";
  setWatchProgress(100, "结果可用");
  manualPressureChecks.unshift({
    id: `manual-${Date.now()}`,
    bucket: "刚刚",
    sampleTime: new Intl.DateTimeFormat("zh-CN", { hour: "2-digit", minute: "2-digit", second: "2-digit", hour12: false }).format(new Date()),
    timestamp: new Date().toISOString(),
    rmssd: demoMeasurement.rmssd,
    pressureKey: pressure.key,
    pressureLabel: pressure.label,
    source: "manual",
    sourceLabel: "手动演示",
  });
}

function startMeasurement() {
  clearMeasurementTimers();
  measuring = true;
  complete = false;
  watchDetailExpanded = false;
  watchShell.classList.remove("is-complete");
  watchShell.classList.add("is-measuring");
  watchButton.classList.add("is-running");
  watchButton.setAttribute("aria-pressed", "true");
  watchButton.setAttribute("aria-busy", "true");
  delete watchShell.dataset.pressure;
  setMascotAsset("measuring");
  setWatchButtonCopy("轻点暂停", "点击暂停测量");
  watchConnection.textContent = "采集中";
  watchSessionTitle.textContent = "正在测量中";
  watchState.textContent = "保持静止";
  watchStateDetail.textContent = "正在等待有效 RR 间期";
  watchPressureLabel.textContent = "正在感受你的节奏";
  watchPressureDetail.textContent = "请保持手腕放松，不要移动";
  watchHRV.textContent = "—";
  watchDetail.innerHTML = "约 60 秒 · 只计算有效 RR <span>i</span>";
  watchDetail.setAttribute("aria-expanded", "false");
  watchLaunchCopy.textContent = "正在同步当前采集状态";
  settingsWatchCopy.textContent = "实时采集中 · 等待有效 RR";
  settingsWatchState.textContent = "采集中";
  setWatchProgress(8, "采集中");

  let progress = 8;
  progressTimer = window.setInterval(() => {
    progress = Math.min(96, progress + 11);
    setWatchProgress(progress, "采集中");
  }, 160);
  measurementTimer = window.setTimeout(finishMeasurement, 1400);
}

watchButton.addEventListener("click", () => {
  const realBridgeActive = ["live", "measuring"].includes(liveBridgeMode);
  if (realBridgeActive) {
    // A live session owns the first page. Keep its actual result visible and
    // point to the bridge instead of generating a demo value.
    watchConnection.textContent = liveBridgeMode === "measuring" ? "实时采集中" : "实时已更新";
    watchDetail.innerHTML = liveBridgeMode === "measuring"
      ? "正在等待 Watch 推送真实 RR 结果 <span>i</span>"
      : `${watchDetail.dataset.liveDetail || "显示 Watch 实时结果"} <span>i</span>`;
    return;
  }
  if (measuring) {
    stopMeasurement();
  } else if (complete) {
    resetWatch();
    startMeasurement();
  } else {
    startMeasurement();
  }
});

watchDetail.addEventListener("click", () => {
  watchDetailExpanded = !watchDetailExpanded;
  if (watchDetailExpanded) {
    watchDetail.innerHTML = "只有足够有效 RR/NN 间期时才会计算 RMSSD <span>i</span>";
    watchDetail.setAttribute("aria-expanded", "true");
    return;
  }

  const copy = measuring
    ? "约 60 秒 · 只计算有效 RR"
    : complete
      ? "本次结果已发送到 iPhone"
      : watchConnection.textContent === "已暂停"
        ? "暂停不会生成结果"
        : "保持手腕放松";
  watchDetail.innerHTML = `${copy} <span>i</span>`;
  watchDetail.setAttribute("aria-expanded", "false");
});

aiCoachGenerate?.addEventListener("click", () => {
  if (aiCoachGenerate.disabled) return;
  // Once a result is on screen the CTA says "重新生成", so it must bypass
  // the localStorage cache and issue a fresh request even if the health
  // snapshot fingerprint has not changed.
  const hasRenderedResult = Boolean(aiCoachResult?.querySelector(".ai-result-hero"));
  void generateAiCoachPlan({ force: hasRenderedResult || Boolean(aiCoachResult?.querySelector(".ai-coach-error")) });
});
aiCoachResult?.addEventListener("click", (event) => {
  if (event.target.closest("[data-ai-coach-retry]")) {
    void generateAiCoachPlan({ force: true });
  } else if (event.target.closest("[data-ai-coach-regenerate]")) {
    void generateAiCoachPlan({ force: true });
  }
});
aiCoachRefresh?.addEventListener("click", () => {
  if (!aiCoachResult) return;
  const existing = aiCoachResult?.querySelector(".ai-coach-info-note");
  if (existing) {
    existing.remove();
    aiCoachRefresh.setAttribute("aria-expanded", "false");
    aiCoachCard?.classList.remove("is-expanded-info");
    return;
  }
  aiCoachRefresh.setAttribute("aria-expanded", "true");
  aiCoachCard?.classList.add("is-expanded-info");
  const note = document.createElement("div");
  note.className = "ai-coach-info-note";
  note.innerHTML = `<span class="ai-coach-state"><span><strong>AI 教练如何工作</strong><br>点击“生成我的今日计划”时，才会把汇总后的 HRV、心率、睡眠、步数、日照和你的心情记录发送给 AI。AI 建议会经过你配置的 DeepSeek 或 OpenAI 服务处理，请确认你接受发送这些匿名健康摘要。不会发送姓名、定位、原始心率波形或照片。</span></span>`;
  aiCoachResult.prepend(note);
  note.scrollIntoView({ block: "nearest", behavior: "smooth" });
});

// The browser sends the key only to the local 气压日记 server, which keeps
// it in memory for this running process. The key is never written to browser
// storage, disk, logs, or any response body.
const previewDeepSeekConfig = document.querySelector(".ai-mobile-config");
const previewDeepSeekKey = document.querySelector("#preview-deepseek-key");
const previewDeepSeekModel = document.querySelector("#preview-deepseek-model");
const previewDeepSeekBase = document.querySelector("#preview-deepseek-base");
const previewDeepSeekSave = document.querySelector("#preview-deepseek-save");
const previewDeepSeekClear = document.querySelector("#preview-deepseek-clear");
const previewDeepSeekStatus = document.querySelector("#preview-deepseek-status");
const previewDeepSeekSummary = document.querySelector("#preview-deepseek-summary");
const previewDeepSeekBadge = document.querySelector("#preview-deepseek-badge");
let previewDeepSeekConfigured = false;

function updatePreviewDeepSeekSummary(configured, model = "") {
  previewDeepSeekConfigured = configured;
  previewDeepSeekConfig?.classList.toggle("is-configured", configured);
  const activeModel = model || previewDeepSeekModel?.value || "deepseek-flash";
  if (previewDeepSeekSummary) {
    previewDeepSeekSummary.textContent = configured
      ? `${activeModel} · 已配置，点此修改`
      : "DeepSeek 未配置 · 点此展开";
  }
  if (previewDeepSeekBadge) previewDeepSeekBadge.textContent = configured ? "已配置" : "未配置";
  if (previewDeepSeekClear) previewDeepSeekClear.disabled = !configured;
}

function setPreviewDeepSeekStatus(message, state = "") {
  if (!previewDeepSeekStatus) return;
  previewDeepSeekStatus.textContent = message;
  previewDeepSeekStatus.classList.remove("is-success", "is-error");
  if (state) previewDeepSeekStatus.classList.add(`is-${state}`);
}

async function refreshPreviewDeepSeekStatus() {
  try {
    const response = await fetch("/api/ai/status", { cache: "no-store" });
    const payload = await response.json();
    if (!response.ok || !payload?.ok) return;
    if (payload.providerId === "deepseek") {
      if (previewDeepSeekModel) previewDeepSeekModel.value = payload.model || "deepseek-flash";
      if (payload.runtimeConfigured && payload.baseUrl && previewDeepSeekBase) {
        previewDeepSeekBase.value = payload.baseUrl;
      }
      const envConfigured = Boolean(payload.configured && payload.keySource === "env");
      const runtimeReady = Boolean(payload.configured && payload.runtimeConfigured);
      updatePreviewDeepSeekSummary(envConfigured || runtimeReady, payload.model || "");
      if (runtimeReady) {
        setPreviewDeepSeekStatus("实时配置已就绪；Key 仅保存在当前本机服务内存，重启服务后需要重新填写。", "success");
      } else if (envConfigured) {
        setPreviewDeepSeekStatus(`当前服务已从环境变量读取密钥 · ${payload.model}；如需更换，请填写新 Key。`, "success");
      }
    }
  } catch (error) {
    // The local status endpoint is optional when this page is opened statically.
  }
}

previewDeepSeekSave?.addEventListener("click", async () => {
  const key = previewDeepSeekKey?.value?.trim() || "";
  if (key.length < 8 || /\s/.test(key)) {
    setPreviewDeepSeekStatus("请粘贴完整 Key。", "error");
    return;
  }
  if (!/^https:\/\/api\.deepseek\.com(?:\.cn)?(?:\/|$)/.test(previewDeepSeekBase?.value?.trim() || "")) {
    setPreviewDeepSeekStatus("API 地址需使用 https://api.deepseek.com。", "error");
    return;
  }
  previewDeepSeekSave.disabled = true;
  setPreviewDeepSeekStatus("正在保存到本机服务内存并验证 DeepSeek Key…");
  try {
    const response = await fetch("/api/ai/key", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        apiKey: key,
        model: previewDeepSeekModel?.value || "deepseek-flash",
        baseUrl: previewDeepSeekBase?.value?.trim() || "https://api.deepseek.com",
      }),
    });
    let payload = null;
    try { payload = await response.json(); } catch (error) { payload = null; }
    if (!response.ok || !payload?.ok) {
      throw new Error(payload?.error || `验证失败（HTTP ${response.status}）`);
    }
    if (previewDeepSeekKey) previewDeepSeekKey.value = "";
    updatePreviewDeepSeekSummary(true, payload?.data?.model || "");
    setPreviewDeepSeekStatus(`验证成功 · ${payload?.data?.model || "deepseek-flash"}。现在可以回到首页生成真实 AI 建议。`, "success");
    aiCoachResultCache = null;
    window.localStorage.removeItem(AI_COACH_CACHE_KEY);
    renderWatchAiPlan(null);
    if (aiCoachResult) {
      aiCoachResult.innerHTML = `<div class="ai-coach-empty"><span class="ai-coach-spark" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i></span><div><strong>今天适合怎么练？</strong><p>API Key 已验证，回到首页点击“生成我的今日计划”。</p></div></div>`;
    }
  } catch (error) {
    updatePreviewDeepSeekSummary(false);
    setPreviewDeepSeekStatus(error?.message || "DeepSeek Key 验证失败。", "error");
  } finally {
    previewDeepSeekSave.disabled = false;
  }
});

previewDeepSeekClear?.addEventListener("click", async () => {
  previewDeepSeekClear.disabled = true;
  try {
    const response = await fetch("/api/ai/key", { method: "DELETE" });
    if (!response.ok) throw new Error(`清除失败（HTTP ${response.status}）`);
    if (previewDeepSeekKey) previewDeepSeekKey.value = "";
    updatePreviewDeepSeekSummary(false);
    setPreviewDeepSeekStatus("已从本机服务内存删除 Key。", "success");
    aiCoachResultCache = null;
    window.localStorage.removeItem(AI_COACH_CACHE_KEY);
    renderWatchAiPlan(null);
  } catch (error) {
    previewDeepSeekClear.disabled = false;
    setPreviewDeepSeekStatus(error?.message || "无法删除 Key。", "error");
  }
});

updatePreviewDeepSeekSummary(false);
void refreshPreviewDeepSeekStatus();
renderWatchAiPlan(null);
watchChatMessagesState = loadWatchChatCache();
renderWatchChat();
updateWatchClock();
renderWatchHealthData();
void hydrateHealthData().then(() => {
  updateAiCoachSource();
  const cached = loadAiCoachCache();
  if (cached) {
    aiCoachResultCache = cached;
    renderAiCoachPlan(cached.plan, { fromCache: true, generatedAt: cached.generatedAt, sourceLabel: cached.sourceLabel });
    renderWatchAiPlan(cached.plan, { generatedAt: cached.generatedAt, sourceLabel: cached.sourceLabel });
  }
});
scheduleAutoCheck();
window.setInterval(updateWatchClock, 30000);
resetWatch();
setLiveBridgeMode("export");
startLiveWatchBridge();
setDevice("phone", false);
setPhoneView("today", false);
