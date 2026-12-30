from pathlib import Path
import json
import re
import unittest


ROOT = Path(__file__).resolve().parents[1]


class WatchLayoutContractTests(unittest.TestCase):
    def read(self, relative: str) -> str:
        return (ROOT / relative).read_text(encoding="utf-8")

    def test_navigation_hint_is_not_duplicated(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        self.assertNotIn("向上翻页 · 转动表冠", source)
        self.assertNotIn("向上轻扫或转动表冠", source)
        self.assertNotIn("Text(Date(), style: .time)", source)

    def test_pager_hides_inactive_pages_without_offset(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        self.assertIn("Int(page.rounded())", source)
        for condition in ("currentPage == 0", "currentPage == 1", "shouldShowAI", "shouldShowChat"):
            self.assertIn(f".watchPageVisibility({condition})", source)
        visibility = source[source.index("func watchPageVisibility"):source.index("private struct WatchPagedContainer")]
        for modifier in (".clipped()", ".opacity(active ? 1 : 0)", ".allowsHitTesting(active)", ".accessibilityHidden(!active)"):
            self.assertIn(modifier, visibility)
        pager = source[source.index("private struct WatchPagedContainer"):source.index("private struct WatchAIPage")]
        self.assertNotIn(".offset(", pager)
        self.assertNotIn("withAnimation", pager)
        self.assertNotIn(".animation(.spring", pager)

    def test_hrv_value_can_shrink_instead_of_clipping(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        latest = source[source.index('Text(latest.map'):source.index('if showsDisclosure')]
        self.assertIn(".lineLimit(1)", latest)
        self.assertIn(".minimumScaleFactor", latest)
        self.assertIn(".layoutPriority(1)", latest)

    def test_watch_ai_plan_has_direct_and_durable_delivery(self):
        source = self.read("mobile/Shared/WatchConnectivityService.swift")
        queue = source[source.index("func queue(_ plan"):source.index("func sendAIChatRequest")]
        self.assertIn('session.sendMessage(["aiPlan": data]', queue)
        self.assertIn('session.updateApplicationContext([', queue)
        self.assertIn("func session(_ session: WCSession, didReceiveApplicationContext", source)

    def test_watch_healthkit_requests_workout_permission(self):
        source = self.read("mobile/Shared/HealthKitService.swift")
        self.assertIn("shareTypes.insert(HKObjectType.workoutType())", source)
        self.assertRegex(source, r"requestAuthorization\(toShare:\s*shareTypes")

    def test_watch_measurement_has_latest_value_fallback(self):
        source = self.read("mobile/Watch/WatchSessionController.swift")
        self.assertIn("20_000_000_000", source)
        self.assertIn("finishMeasurementWithLatestSample()", source)
        self.assertNotIn("实时数据未返回，已显示最近一次 HRV", source)
        fallback = source[source.index("private func finishMeasurementWithLatestSample"):source.index("#if canImport(HealthKit)")]
        self.assertIn("state.collectionError = nil", fallback)

    def test_chat_composer_and_long_messages_are_bounded(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        self.assertIn("expandedMessageIDs", source)
        self.assertIn("isLong && !isExpanded ? 4 : nil", source)
        composer = source[source.index("private var composer"):source.index("private func submit")]
        self.assertIn(".frame(height: 32)", composer)
        self.assertIn(".layoutPriority(3)", composer)

    def test_watch_header_and_footer_resist_compression(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        header = source[source.index("private var header"):source.index("private var mascotButton")]
        footer = source[source.index("private var footer"):source.index("private var footerTitle")]
        self.assertIn(".fixedSize(horizontal: false, vertical: true)", header)
        self.assertIn(".fixedSize(horizontal: false, vertical: true)", footer)

    def test_watch_chat_has_no_prompt_overlay(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        chat = source[source.index("private struct WatchAIChatPage"):source.index("private struct WatchAIAdviceRow")]
        self.assertNotIn("quickPromptRow", chat)
        self.assertNotIn("emptyState", chat)
        self.assertIn("直接输入问题，或点右上角麦克风", chat)

    def test_preview_pressure_panel_is_lifted(self):
        source = self.read("mobile-preview/styles.css")
        self.assertIn(".watch-pressure-copy", source)
        self.assertRegex(source, r"\.watch-pressure-copy\s*\{[^}]*margin-top:\s*-5px")
        self.assertRegex(source, r"\.watch-pressure-meter\s*\{[^}]*margin:\s*0\s+8px\s+0")

    def test_ai_plan_can_use_a_conservative_empty_snapshot(self):
        source = self.read("mobile/Shared/AICoachService.swift")
        method = source[source.index("func generatePlan(context:"):source.index("func answerChat(")]
        self.assertNotIn("guard context.hasHealthMetric", method)

    def test_release_version_is_at_least_0_5_5(self):
        source = self.read("mobile/project.yml")
        marketing = re.search(r'MARKETING_VERSION: "([^"]+)"', source)
        build = re.search(r'CURRENT_PROJECT_VERSION: "([^"]+)"', source)
        self.assertIsNotNone(marketing)
        self.assertIsNotNone(build)
        values = tuple(int(part) for part in marketing.group(1).split("."))
        self.assertGreaterEqual(values, (0, 5, 5))
        self.assertGreaterEqual(int(build.group(1)), 19)

    def test_watch_details_expose_installed_version(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        self.assertIn('LabeledContent("版本", value: appVersion)', source)
        self.assertIn('CFBundleShortVersionString', source)

    def test_lulu_gif_uses_all_frames_and_timeline(self):
        source = self.read("mobile/Watch/WatchHomeView.swift")
        mascot = source[source.index("private struct WatchMascotView"):source.index("private struct WatchMascotAnimationFrame")]
        self.assertIn("TimelineView(.animation", mascot)
        self.assertIn("CGImageSourceGetCount", mascot)
        self.assertIn("kCGImagePropertyGIFUnclampedDelayTime", mascot)
        self.assertIn("mascotFrame(at: timeline.date)", mascot)

    def test_clean_frontend_preview_has_synthetic_fallback(self):
        app = self.read("mobile-preview/app.js")
        self.assertIn("./apple-health-summary.example.json", app)
        sample = json.loads(
            (ROOT / "mobile-preview/apple-health-summary.example.json").read_text(encoding="utf-8")
        )
        self.assertEqual(sample["source"], "Synthetic preview sample")
        self.assertNotIn("/home/", json.dumps(sample))

    def test_clean_frontend_preview_does_not_repeat_visual_paging_hints(self):
        source = self.read("mobile-preview/index.html")
        self.assertNotIn("也可以向上滑动屏幕或转动右侧表冠", source)
        self.assertNotIn("向上滑动或转动右侧滑轮，第二页", source)


if __name__ == "__main__":
    unittest.main()
