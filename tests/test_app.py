import io
import json
import unittest
import zipfile
from pathlib import Path

from app import (
    LiveWatchBridge,
    _estimate_ecg_quality,
    _ai_provider_config,
    _build_ai_chat_instructions,
    _extract_chat_completion_text,
    _extract_openai_text,
    _load_dotenv,
    _normalize_ai_chat_payload,
    _normalize_ai_context,
    _validate_ai_plan,
    RuntimeAIConfig,
    answer_ai_question,
    classify_live_pressure,
    generate_today_plan,
    verify_deepseek_config,
    parse_apple_health_xml,
    parse_apple_health_zip,
)


SAMPLE_XML = b'''<?xml version="1.0" encoding="UTF-8"?>
<HealthData>
  <Record type="HKQuantityTypeIdentifierHeartRateVariabilitySDNN" sourceName="Watch" startDate="2026-12-04 07:01:02 +0800" value="44" />
  <Record type="HKQuantityTypeIdentifierHeartRate" sourceName="Watch" startDate="2026-12-04 07:02:02 +0800" value="72" />
  <Record type="HKQuantityTypeIdentifierRestingHeartRate" sourceName="Watch" startDate="2026-12-04 07:03:02 +0800" value="60" />
  <Record type="HKQuantityTypeIdentifierStepCount" sourceName="Watch" startDate="2026-12-04 07:04:02 +0800" value="100" />
</HealthData>'''

SAMPLE_ECG = '''姓名
出生日期,"2001年3月10日"
记录日期,2026-12-04 10:51:13 +0800
分类,窦性心律
症状,
软件版本,1.90
设备,"Watch8,3"
采样速率,512赫兹
导联,导联I
单位,µV

-129.112
-149.667
-154.463
'''.encode("utf-8")


class AppleHealthImportTests(unittest.TestCase):
    def test_xml_keeps_metrics_separate(self):
        readings = parse_apple_health_xml(SAMPLE_XML)
        self.assertEqual(len(readings), 3)
        by_label = {reading["label"]: reading for reading in readings}
        self.assertEqual(by_label["Apple Health HRV SDNN"]["sdnn"], 44.0)
        self.assertIsNone(by_label["Apple Health HRV SDNN"]["rmssd"])
        self.assertEqual(by_label["Apple Health 心率"]["heartRate"], 72.0)
        self.assertEqual(by_label["Apple Health 静息心率"]["rhr"], 60.0)
        for reading in readings:
            self.assertIsInstance(reading["quality"], int)
            self.assertTrue(reading["qualityEstimated"])
            self.assertIn("数值检查", reading["qualityMethod"])
            self.assertIn("rangeScore", reading["qualityDetails"])
            self.assertFalse(reading["qualityDetails"]["rawSignalAvailable"])
            self.assertLess(reading["quality"], 100)

    def test_quantity_quality_penalizes_implausible_outlier(self):
        xml = SAMPLE_XML.replace(
            b'value="72"',
            b'value="400"',
        )
        readings = parse_apple_health_xml(xml)
        by_label = {reading["label"]: reading for reading in readings}
        self.assertLess(by_label["Apple Health 心率"]["quality"], 80)
        self.assertEqual(by_label["Apple Health 心率"]["qualityDetails"]["rangeScore"], 0.0)

    def test_zip_reads_ecg_classification_and_sample_count(self):
        buffer = io.BytesIO()
        with zipfile.ZipFile(buffer, "w") as archive:
            archive.writestr("apple_health_export/导出.xml", SAMPLE_XML)
            archive.writestr("apple_health_export/export_cda.xml", b"ignored")
            archive.writestr("apple_health_export/electrocardiograms/ecg.csv", SAMPLE_ECG)
        payload = parse_apple_health_zip(buffer.getvalue())
        self.assertEqual(payload["sourceFile"], "apple_health_export/导出.xml")
        self.assertEqual(len(payload["readings"]), 3)
        self.assertEqual(payload["ecgCount"], 1)
        ecg = payload["ecgRecords"][0]
        self.assertEqual(ecg["classification"], "窦性心律")
        self.assertEqual(ecg["device"], "Watch8,3")
        self.assertEqual(ecg["sampleRateHz"], 512.0)
        self.assertEqual(ecg["sampleCount"], 3)
        self.assertIsInstance(ecg["quality"], int)
        self.assertTrue(ecg["qualityEstimated"])
        self.assertIn("dynamicRangeUv", ecg["qualityDetails"])

    def test_waveform_quality_penalizes_flat_signal(self):
        flat = _estimate_ecg_quality([0.0] * 100)
        varying = _estimate_ecg_quality([100 * ((index % 20) / 19 - 0.5) for index in range(100)])
        self.assertIsNotNone(flat)
        self.assertLessEqual(flat["score"], 20)
        self.assertGreater(varying["score"], flat["score"])


class LiveWatchBridgeTests(unittest.TestCase):
    def test_pressure_thresholds_match_ui(self):
        self.assertEqual(classify_live_pressure(19.9)["label"], "压力爆了")
        self.assertEqual(classify_live_pressure(20)["label"], "注意压力")
        self.assertEqual(classify_live_pressure(24)["label"], "注意压力")
        self.assertEqual(classify_live_pressure(44)["label"], "一丝丝压力")
        self.assertEqual(classify_live_pressure(42)["label"], "一丝丝压力")
        self.assertEqual(classify_live_pressure(62)["label"], "毫无压力")
        with self.assertRaises(ValueError):
            classify_live_pressure(0)

    def test_publish_accepts_real_sample_and_preserves_provenance(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        result = bridge.publish({
            "kind": "sample",
            "source": "Apple Watch",
            "sourceLabel": "Recovery Lab Watch",
            "device": "Apple Watch Series 12",
            "sessionId": "session-a",
            "measuredAt": "2026-12-25T03:30:00Z",
            "rmssd": 24.0,
            "heartRate": 78.0,
            "rrCount": 44,
        })
        self.assertTrue(result["connected"])
        self.assertEqual(result["sequence"], 1)
        self.assertEqual(result["rmssd"], 24.0)
        self.assertEqual(result["pressure"]["label"], "注意压力")
        self.assertEqual(result["source"], "Apple Watch")
        self.assertEqual(result["recentSamples"][0]["measuredAt"], "2026-12-25T03:30:00Z")
        # Reading the snapshot must not mutate the live sequence.
        self.assertEqual(bridge.recent_sample_for_read()["sequence"], 1)

    def test_status_is_sent_without_fabricating_rmssd(self):
        bridge = LiveWatchBridge()
        result = bridge.publish({
            "kind": "status",
            "source": "Apple Watch",
            "sessionId": "session-b",
            "measurementState": "measuring",
        })
        self.assertTrue(result["connected"])
        self.assertIsNone(result["rmssd"])
        self.assertEqual(result["measurementState"], "measuring")
        self.assertEqual(result["recentSamples"], [])

    def test_recent_samples_are_bounded_and_deduplicated_by_sequence(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        for index in range(125):
            bridge.publish({
                "kind": "sample",
                "source": "Apple Watch",
                "sessionId": "long-session",
                "measuredAt": f"2026-12-25T03:{index % 60:02d}:{index % 60:02d}Z",
                "rmssd": 35 + index,
            })
        snapshot = bridge.snapshot()
        self.assertEqual(snapshot["sequence"], 125)
        self.assertEqual(len(snapshot["recentSamples"]), 120)
        self.assertEqual(snapshot["recentSamples"][0]["sequence"], 125)

    def test_new_session_resets_sequence_and_keeps_latest_source(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        bridge.publish({"kind": "sample", "source": "Apple Watch", "sessionId": "first", "rmssd": 18})
        second = bridge.publish({"kind": "sample", "source": "Apple Watch", "sessionId": "second", "rmssd": 62})
        self.assertEqual(second["sessionId"], "second")
        self.assertEqual(second["sequence"], 1)
        self.assertEqual(second["pressure"]["label"], "毫无压力")

    def test_health_summary_is_stored_without_inventing_values(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        result = bridge.publish({
            "kind": "health",
            "source": "Apple Watch",
            "sessionId": "health-session",
            "healthSummary": {
                "generatedAt": "2026-12-25T03:30:00Z",
                "hrvBaseline": 26.5,
                "latestHRV": 33.0,
                "pressureScore": 29,
                "pressureStatus": "low",
                "sleepDurationHours": 7.17,
                "sleepDeepHours": 1.0,
                "sleepREHHours": 2.04,
                "sleepScore": 88,
                "stepsToday": 7554,
                "daylightMinutesToday": 24,
                "restingHeartRate": 72,
                "hrvTrend": [20, 24, 33],
                "sourceLabel": "Apple Health"
            }
        })
        self.assertEqual(result["measurementState"], "ready")
        self.assertEqual(result["healthSummary"]["stepsToday"], 7554)
        self.assertIsNone(result["rmssd"])
        read = bridge.health_summary_for_read()["data"]
        self.assertEqual(read["sleepScore"], 88)
        self.assertTrue(read["fresh"])
        self.assertEqual(read["measurementState"], "ready")

    def test_health_summary_with_live_rmssd_updates_pressure(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        result = bridge.publish({
            "kind": "health",
            "source": "Apple Watch",
            "sessionId": "health-live",
            "rmssd": 18.0,
            "measuredAt": "2026-12-25T03:31:00Z",
            "healthSummary": {
                "generatedAt": "2026-12-25T03:31:00Z",
                "latestHRV": 18.0,
                "stepsToday": 8000
            }
        })
        self.assertEqual(result["rmssd"], 18.0)
        self.assertEqual(result["pressure"]["label"], "压力爆了")
        self.assertEqual(result["healthSummary"]["stepsToday"], 8000)

    def test_health_rejects_export_and_empty_snapshots(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "health",
                "source": "导出样本",
                "sourceType": "export",
                "healthSummary": {"sleepScore": 88}
            })
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "health",
                "source": "Apple Watch",
                "sourceType": "healthkit",
                "healthSummary": {"generatedAt": "2026-12-25T03:30:00Z"}
            })

    def test_health_restore_keeps_snapshot_but_marks_session_stale(self):
        from datetime import datetime, timedelta, timezone
        import tempfile
        from app import LiveWatchBridge

        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "watch-live.json"
            bridge = LiveWatchBridge(ttl_seconds=60, persist_path=path)
            start = datetime(2026, 12, 25, 3, 30, tzinfo=timezone.utc)
            bridge._clock = lambda: start
            snapshot = bridge.publish({
                "kind": "health",
                "source": "Apple Watch",
                "sourceType": "healthkit",
                "healthSummary": {"stepsToday": 8000, "sleepScore": 88}
            })
            bridge._persist_snapshot(snapshot)
            restored = LiveWatchBridge(ttl_seconds=60, persist_path=path)
            restored._clock = lambda: start + timedelta(seconds=61)
            restored.restore()
            data = restored.health_summary_for_read()["data"]
            self.assertFalse(data["fresh"])
            self.assertEqual(data["stepsToday"], 8000)

    def test_health_rejects_out_of_range_values(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "health",
                "source": "Apple Watch",
                "sourceType": "healthkit",
                "healthSummary": {"stepsToday": -1}
            })
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "health",
                "source": "Apple Watch",
                "sourceType": "healthkit",
                "healthSummary": {"hrvTrend": ["not-a-number"]}
            })
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "health",
                "source": "Apple Watch",
                "sourceType": "healthkit",
                "healthSummary": {"stepsToday": 8000, "generatedAt": "definitely-not-a-date"}
            })

    def test_live_session_expires_and_keeps_last_reading(self):
        from datetime import datetime, timedelta, timezone

        bridge = LiveWatchBridge(ttl_seconds=90)
        start = datetime(2026, 12, 25, 3, 30, tzinfo=timezone.utc)
        bridge._clock = lambda: start
        bridge.publish({"kind": "sample", "source": "Apple Watch", "sessionId": "expiry", "rmssd": 18})
        bridge._clock = lambda: start + timedelta(seconds=91)
        snapshot = bridge.snapshot()
        self.assertFalse(snapshot["connected"])
        self.assertEqual(snapshot["measurementState"], "offline")
        self.assertEqual(snapshot["rmssd"], 18.0)

    def test_failed_payload_does_not_mutate_existing_session(self):
        bridge = LiveWatchBridge(ttl_seconds=60)
        bridge.publish({"kind": "sample", "source": "Apple Watch", "sessionId": "valid", "rmssd": 44})
        with self.assertRaises(ValueError):
            bridge.publish({
                "kind": "sample",
                "source": "Other",
                "sessionId": "bad",
                "rmssd": 18,
                "heartRate": 500,
            })
        snapshot = bridge.snapshot()
        self.assertEqual(snapshot["sessionId"], "valid")
        self.assertEqual(snapshot["rmssd"], 44.0)
        self.assertEqual(snapshot["sequence"], 1)

    def test_rejects_demo_or_incomplete_sample_payloads(self):
        bridge = LiveWatchBridge()
        with self.assertRaises(ValueError):
            bridge.publish({"kind": "sample", "source": "Apple Watch"})
        with self.assertRaises(ValueError):
            bridge.publish({"kind": "sample", "rmssd": 24})
        with self.assertRaises(ValueError):
            bridge.publish({"kind": "status", "source": "Apple Watch", "rmssd": 24})
        with self.assertRaises(ValueError):
            bridge.publish({"kind": "heartbeat", "source": "Apple Watch", "measurementState": "unknown"})



class AITodayPlanTests(unittest.TestCase):
    def _plan(self):
        return {
            "headline": "今天适合稳住节奏",
            "statusLabel": "恢复平稳",
            "statusSummary": "HRV 在个人基线附近，睡眠尚可。",
            "confidence": "medium",
            "reasons": ["HRV 接近个人基线", "睡眠时长 7.2 小时"],
            "methods": {
                "title": "呼吸练习",
                "why": "帮助放慢节奏",
                "how": "鼻吸 4 秒、缓慢呼气 6 秒，共 5 分钟。",
                "durationMinutes": 5,
            },
            "workout": {
                "title": "轻松散步",
                "why": "今天不需要高冲击运动",
                "how": "室内平地慢走 20 分钟，心率明显升高或不适时停止。",
                "durationMinutes": 20,
            },
            "recovery": {
                "title": "早一点结束工作",
                "why": "给晚间恢复留出空间",
                "how": "今晚提前 30 分钟收尾，睡前减少强光。",
                "durationMinutes": 30,
            },
            "avoid": ["不要做力竭训练"],
            "dataGaps": ["未记录咖啡因"],
            "redFlags": ["若出现胸痛或晕厥，及时就医"],
            "disclaimer": "这是生活建议，不构成医疗诊断。",
        }

    def test_context_keeps_only_allowlisted_health_fields(self):
        context = _normalize_ai_context({
            "context": {
                "latestHRV": 33.2,
                "hrvBaseline": 26.5,
                "sleepDurationHours": 7.17,
                "stepsToday": 7554,
                "mood": "平稳",
                "fullName": "should not be sent",
                "location": "private",
                "rawXML": "<secret />",
            }
        })
        self.assertEqual(context["latestHRV"], 33.2)
        self.assertEqual(context["mood"], "平稳")
        self.assertNotIn("fullName", context)
        self.assertNotIn("location", context)
        self.assertNotIn("rawXML", context)

    def test_context_rejects_invalid_or_empty_metrics(self):
        with self.assertRaises(ValueError):
            _normalize_ai_context({"context": {"mood": "平稳"}})
        with self.assertRaises(ValueError):
            _normalize_ai_context({"context": {"latestHRV": -1}})
        with self.assertRaises(ValueError):
            _normalize_ai_context({"context": {"sleepDurationHours": 30}})
        with self.assertRaises(ValueError):
            _normalize_ai_context({"context": {"hrvTrend": ["bad"]}})

    def test_context_cleans_trend_values(self):
        context = _normalize_ai_context({
            "latestHRV": 33,
            "hrvTrend": [{"date": "2026-12-23", "value": 22.25}, {"value": 30}, 31.0],
        })
        self.assertEqual(context["hrvTrend"], [{"date": "2026-12-23", "value": 22.25}, 30.0, 31.0])

    def test_generate_plan_calls_responses_api_and_validates_output(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured.update(url=url, headers=headers, body=json.loads(body), timeout=timeout)
            return json.dumps({
                "output": [{
                    "type": "message",
                    "content": [{"type": "output_text", "text": json.dumps(self._plan())}],
                }]
            })

        context = _normalize_ai_context({"latestHRV": 33.2, "sleepDurationHours": 7.17, "sourceType": "healthkit"})
        result = generate_today_plan(context, api_key="sk-test", request_fn=fake_request)
        self.assertEqual(captured["url"], "https://api.openai.com/v1/responses")
        self.assertEqual(captured["headers"]["Authorization"], "Bearer sk-test")
        self.assertEqual(captured["body"]["model"], "gpt-6.3-astra")
        self.assertFalse(captured["body"]["store"])
        self.assertEqual(captured["body"]["text"]["format"]["type"], "json_schema")
        self.assertTrue(captured["body"]["text"]["format"]["strict"])
        self.assertEqual(result["headline"], "今天适合稳住节奏")
        self.assertEqual(result["model"], "gpt-6.3-astra")
        self.assertEqual(result["dataSource"], "healthkit")
        self.assertIn("generatedAt", result)

    def test_generate_plan_requires_configured_key(self):
        old = None
        import os
        old = os.environ.pop("OPENAI_API_KEY", None)
        try:
            with self.assertRaises(RuntimeError) as caught:
                generate_today_plan({"latestHRV": 33.0})
            self.assertIn("OPENAI_API_KEY", str(caught.exception))
        finally:
            if old is not None:
                os.environ["OPENAI_API_KEY"] = old

    def test_generate_plan_calls_deepseek_chat_completions(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured.update(url=url, headers=headers, body=json.loads(body), timeout=timeout)
            return json.dumps({
                "choices": [{
                    "message": {"content": json.dumps(self._plan(), ensure_ascii=False)},
                    "finish_reason": "stop",
                }]
            })

        context = _normalize_ai_context({"latestHRV": 33.2, "sleepDurationHours": 7.17, "sourceType": "watch-healthkit"})
        result = generate_today_plan(
            context,
            provider="deepseek",
            api_key="ds-test",
            model="deepseek-flash",
            request_fn=fake_request,
        )
        self.assertEqual(captured["url"], "https://api.deepseek.com/chat/completions")
        self.assertEqual(captured["headers"]["Authorization"], "Bearer ds-test")
        self.assertEqual(captured["body"]["model"], "deepseek-flash")
        self.assertEqual(captured["body"]["response_format"], {"type": "json_object"})
        self.assertFalse(captured["body"]["stream"])
        self.assertEqual(captured["body"]["thinking"], {"type": "disabled"})
        self.assertEqual(result["provider"], "deepseek")
        self.assertEqual(result["providerLabel"], "DeepSeek Chat Completions API")
        self.assertEqual(result["dataSource"], "watch-healthkit")

    def test_deepseek_status_and_missing_key_error(self):
        import os
        from app import _ai_provider_config
        old_provider = os.environ.pop("AI_PROVIDER", None)
        old_deepseek = os.environ.pop("DEEPSEEK_API_KEY", None)
        try:
            os.environ["AI_PROVIDER"] = "deepseek"
            with self.assertRaises(RuntimeError) as caught:
                _ai_provider_config()
            self.assertIn("DEEPSEEK_API_KEY", str(caught.exception))
        finally:
            if old_provider is None:
                os.environ.pop("AI_PROVIDER", None)
            else:
                os.environ["AI_PROVIDER"] = old_provider
            if old_deepseek is None:
                os.environ.pop("DEEPSEEK_API_KEY", None)
            else:
                os.environ["DEEPSEEK_API_KEY"] = old_deepseek

    def test_deepseek_rejects_malformed_base_url(self):
        import os
        old = {k: os.environ.get(k) for k in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "DEEPSEEK_BASE_URL")}
        os.environ["AI_PROVIDER"] = "deepseek"
        os.environ["DEEPSEEK_API_KEY"] = "ds-test"
        os.environ["DEEPSEEK_BASE_URL"] = "https://user:secret@example.test"
        try:
            with self.assertRaises(RuntimeError):
                _ai_provider_config()
        finally:
            for key, value in old.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value

    def test_deepseek_custom_base_url_and_model(self):
        import os
        from app import _ai_provider_config
        old = {k: os.environ.get(k) for k in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "DEEPSEEK_MODEL", "DEEPSEEK_BASE_URL")}
        try:
            os.environ["DEEPSEEK_API_KEY"] = "ds-test"
            os.environ["DEEPSEEK_MODEL"] = "deepseek-chat"
            os.environ["DEEPSEEK_BASE_URL"] = "https://gateway.example.test/v1/"
            cfg = _ai_provider_config(provider="deepseek")
            self.assertEqual(cfg["endpoint"], "https://gateway.example.test/v1/chat/completions")
            self.assertEqual(cfg["model"], "deepseek-chat")
        finally:
            for key, value in old.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value

    def test_http_ai_status_reports_deepseek_metadata_and_hides_key(self):
        import io
        import os
        from email.message import Message
        import app

        saved = {key: os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "DEEPSEEK_MODEL")}
        os.environ["AI_PROVIDER"] = "deepseek"
        os.environ["DEEPSEEK_API_KEY"] = "secret-deepseek-key"
        os.environ["DEEPSEEK_MODEL"] = "deepseek-flash"
        handler = object.__new__(app.DashboardHandler)
        handler.path = "/api/ai/status"
        handler.headers = Message()
        handler.requestline = "GET /api/ai/status HTTP/1.1"
        handler.request_version = "HTTP/1.1"
        handler.command = "GET"
        handler.close_connection = True
        handler.log_message = lambda *args: None
        handler.send_response = lambda status: None
        handler.send_header = lambda *args: None
        handler.end_headers = lambda: None
        output = io.BytesIO()
        handler.wfile = output
        try:
            handler.do_GET()
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        payload = json.loads(output.getvalue().decode("utf-8"))
        self.assertTrue(payload["configured"])
        self.assertEqual(payload["providerId"], "deepseek")
        self.assertEqual(payload["model"], "deepseek-flash")
        self.assertNotIn("secret-deepseek-key", output.getvalue().decode("utf-8"))

    def test_context_drops_user_entered_notes(self):
        context = _normalize_ai_context({"latestHRV": 33.2, "notes": "private user note"})
        self.assertNotIn("notes", context)

    def test_generate_plan_supports_openai_compatible_base_url(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured["url"] = url
            return json.dumps({"output_text": json.dumps(self._plan())})

        import os
        old = os.environ.get("OPENAI_BASE_URL")
        os.environ["OPENAI_BASE_URL"] = "https://gateway.example.test/v1/"
        try:
            generate_today_plan({"latestHRV": 33.0}, api_key="sk-test", request_fn=fake_request)
        finally:
            if old is None:
                os.environ.pop("OPENAI_BASE_URL", None)
            else:
                os.environ["OPENAI_BASE_URL"] = old
        self.assertEqual(captured["url"], "https://gateway.example.test/v1/responses")

    def test_generate_plan_rejects_malformed_base_url(self):
        import os
        old = os.environ.get("OPENAI_BASE_URL")
        os.environ["OPENAI_BASE_URL"] = "https://user:secret@example.test/v1"
        try:
            with self.assertRaises(RuntimeError):
                generate_today_plan({"latestHRV": 33.0}, api_key="sk-test", request_fn=lambda *_: "{}")
        finally:
            if old is None:
                os.environ.pop("OPENAI_BASE_URL", None)
            else:
                os.environ["OPENAI_BASE_URL"] = old

    def test_generate_plan_rejects_non_json_output(self):
        def fake_request(url, headers, body, timeout):
            return json.dumps({"output_text": "not json"})

        with self.assertRaises(RuntimeError):
            generate_today_plan({"latestHRV": 33.0}, api_key="sk-test", request_fn=fake_request)

    def test_deepseek_chat_completions_request_and_parse(self):
        captured = {}
        import os
        saved = {key: os.environ.pop(key, None) for key in ("OPENAI_API_KEY", "DEEPSEEK_API_KEY", "DEEPSEEK_MODEL", "DEEPSEEK_BASE_URL", "DEEPSEEK_THINKING")}

        def fake_request(url, headers, body, timeout):
            captured.update(url=url, headers=headers, body=json.loads(body), timeout=timeout)
            return json.dumps({
                "choices": [{
                    "message": {"role": "assistant", "content": json.dumps(self._plan(), ensure_ascii=False)},
                    "finish_reason": "stop",
                }]
            })

        try:
            result = generate_today_plan(
                {"latestHRV": 33.2, "sleepDurationHours": 7.17, "sourceType": "healthkit"},
                api_key="ds-test",
                provider="deepseek",
                request_fn=fake_request,
            )
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        self.assertEqual(captured["url"], "https://api.deepseek.com/chat/completions")
        self.assertEqual(captured["headers"]["Authorization"], "Bearer ds-test")
        self.assertEqual(captured["body"]["model"], "deepseek-flash")
        self.assertEqual(captured["body"]["response_format"], {"type": "json_object"})
        self.assertFalse(captured["body"]["stream"])
        self.assertEqual(captured["body"]["thinking"], {"type": "disabled"})
        self.assertEqual(captured["body"]["messages"][0]["role"], "system")
        self.assertIn("只返回", captured["body"]["messages"][0]["content"])
        self.assertEqual(captured["body"]["messages"][1]["role"], "user")
        self.assertEqual(result["provider"], "deepseek")
        self.assertEqual(result["model"], "deepseek-flash")
        self.assertEqual(result["headline"], "今天适合稳住节奏")

    def test_deepseek_uses_environment_key_and_custom_model(self):
        import os
        saved = {key: os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "DEEPSEEK_MODEL", "DEEPSEEK_BASE_URL", "DEEPSEEK_THINKING", "OPENAI_API_KEY")}
        captured = {}
        os.environ.pop("AI_PROVIDER", None)
        os.environ.pop("OPENAI_API_KEY", None)
        os.environ["DEEPSEEK_API_KEY"] = "ds-env"
        os.environ["DEEPSEEK_MODEL"] = "deepseek-v4-pro"
        os.environ["DEEPSEEK_BASE_URL"] = "https://gateway.example.test/v1/"
        os.environ["DEEPSEEK_THINKING"] = "1"

        def fake_request(url, headers, body, timeout):
            captured.update(url=url, headers=headers, body=json.loads(body))
            return json.dumps({"choices": [{"message": {"content": "```json\n" + json.dumps(self._plan()) + "\n```"}, "finish_reason": "stop"}]})

        try:
            generate_today_plan({"latestHRV": 33.0}, request_fn=fake_request)
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        self.assertEqual(captured["url"], "https://gateway.example.test/v1/chat/completions")
        self.assertEqual(captured["body"]["model"], "deepseek-v4-pro")
        self.assertEqual(captured["body"]["thinking"], {"type": "enabled"})
        self.assertNotIn("openai", captured["url"])

    def test_provider_selection_respects_explicit_provider(self):
        import os
        saved = {key: os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY")}
        os.environ["AI_PROVIDER"] = "openai"
        os.environ["DEEPSEEK_API_KEY"] = "ds-test"
        os.environ["OPENAI_API_KEY"] = "sk-test"
        try:
            cfg = _ai_provider_config()
        finally:
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        self.assertEqual(cfg["id"], "openai")
        self.assertEqual(cfg["key"], "sk-test")

    def test_missing_ai_key_mentions_both_supported_keys(self):
        import os
        saved = {key: os.environ.pop(key, None) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY")}
        try:
            with self.assertRaises(RuntimeError) as caught:
                generate_today_plan({"latestHRV": 33.0})
            self.assertIn("DEEPSEEK_API_KEY", str(caught.exception))
        finally:
            for key, value in saved.items():
                if value is not None:
                    os.environ[key] = value

    def test_deepseek_empty_or_truncated_content_rejected(self):
        with self.assertRaises(ValueError):
            _extract_chat_completion_text({"choices": [{"message": {"content": ""}, "finish_reason": "stop"}]})
        with self.assertRaises(ValueError):
            _extract_chat_completion_text({"choices": [{"message": {"content": "{}"}, "finish_reason": "length"}]})
        with self.assertRaises(ValueError):
            _extract_chat_completion_text({"choices": []})

    def test_dotenv_loader_does_not_override_existing_environment(self, tmp_path=None):
        import os
        from pathlib import Path
        temp_path = Path("/tmp/recoverylab-ai-test.env")
        temp_path.write_text('# comment\nexport DEEPSEEK_API_KEY="file-key"\nDEEPSEEK_MODEL=deepseek-v4-pro\nBAD LINE\n', encoding="utf-8")
        env = {"DEEPSEEK_API_KEY": "shell-key"}
        try:
            loaded = _load_dotenv(temp_path, env)
        finally:
            temp_path.unlink(missing_ok=True)
        self.assertEqual(loaded, 1)
        self.assertEqual(env["DEEPSEEK_API_KEY"], "shell-key")
        self.assertEqual(env["DEEPSEEK_MODEL"], "deepseek-v4-pro")

    def test_extract_and_validate_plan_accepts_output_text(self):
        text = _extract_openai_text({"output_text": "```json\n" + json.dumps(self._plan()) + "\n```"})
        parsed = json.loads(text.strip("`").removeprefix("json\n"))
        plan = _validate_ai_plan(parsed)
        self.assertEqual(plan["workout"]["durationMinutes"], 20)
        self.assertEqual(plan["confidence"], "medium")

    def test_validate_plan_clamps_and_fills_safe_defaults(self):
        raw = self._plan()
        raw.pop("disclaimer")
        raw["workout"]["durationMinutes"] = 999
        raw["confidence"] = "unexpected"
        plan = _validate_ai_plan(raw)
        self.assertEqual(plan["workout"]["durationMinutes"], 240)
        self.assertEqual(plan["confidence"], "low")
        self.assertIn("不构成医疗诊断", plan["disclaimer"])

    def test_validate_plan_rejects_missing_action_title(self):
        raw = self._plan()
        raw["workout"]["title"] = ""
        with self.assertRaises(ValueError):
            _validate_ai_plan(raw)


class RuntimePreviewKeyTests(unittest.TestCase):
    def setUp(self):
        from app import RUNTIME_AI
        self._original = RUNTIME_AI.snapshot()
        RUNTIME_AI.clear()

    def tearDown(self):
        from app import RUNTIME_AI
        if self._original.get("api_key"):
            RUNTIME_AI.save(
                self._original["api_key"],
                model=self._original.get("model"),
                base_url=self._original.get("base_url"),
            )
        else:
            RUNTIME_AI.clear()

    def test_runtime_key_is_memory_only_and_not_exposed(self):
        from app import RUNTIME_AI
        public = RUNTIME_AI.save("sk-runtime-secret", model="deepseek-flash")
        self.assertFalse(public["configured"])
        self.assertTrue(public["pendingVerification"])
        public = RUNTIME_AI.mark_verified()
        self.assertTrue(public["configured"])
        self.assertNotIn("apiKey", public)
        self.assertNotIn("api_key", public)
        self.assertNotIn("sk-runtime-secret", json.dumps(public))
        self.assertEqual(RUNTIME_AI.snapshot()["api_key"], "sk-runtime-secret")

        def fake_request(url, headers, body, timeout):
            self.assertEqual(url, "https://api.deepseek.com/chat/completions")
            self.assertEqual(headers["Authorization"], "Bearer sk-runtime-secret")
            return json.dumps({"choices": [{"message": {"content": "{\"ok\":true}"}, "finish_reason": "stop"}]})

        status = verify_deepseek_config(request_fn=fake_request)
        self.assertTrue(status["configured"])
        self.assertNotIn("sk-runtime-secret", json.dumps(status))

    def test_runtime_key_validation_rejects_bad_key_and_host(self):
        config = RuntimeAIConfig()
        with self.assertRaises(ValueError):
            config.save("short")
        with self.assertRaises(ValueError):
            config.save("valid-key-123", base_url="https://evil.example")
        with self.assertRaises(ValueError):
            config.save("has space 12345")
        self.assertFalse(config.snapshot(public=True)["configured"])

    def test_runtime_key_overrides_environment_for_plan_generation(self):
        import os
        from app import RUNTIME_AI
        saved = {k: os.environ.get(k) for k in ("OPENAI_API_KEY", "DEEPSEEK_API_KEY", "OPENAI_MODEL", "DEEPSEEK_MODEL")}
        os.environ.pop("OPENAI_API_KEY", None)
        os.environ["DEEPSEEK_API_KEY"] = "env-key"
        os.environ["DEEPSEEK_MODEL"] = "env-model"
        captured = {}
        try:
            RUNTIME_AI.save("runtime-key-123", model="deepseek-v4-pro")
            RUNTIME_AI.mark_verified()

            def fake_request(url, headers, body, timeout):
                captured.update(url=url, headers=headers, body=json.loads(body))
                return json.dumps({"choices": [{"message": {"content": json.dumps(self._plan())}, "finish_reason": "stop"}]})

            generate_today_plan({"latestHRV": 33.0}, request_fn=fake_request)
        finally:
            RUNTIME_AI.clear()
            for key, value in saved.items():
                if value is None:
                    os.environ.pop(key, None)
                else:
                    os.environ[key] = value
        self.assertEqual(captured["headers"]["Authorization"], "Bearer runtime-key-123")
        self.assertEqual(captured["body"]["model"], "deepseek-v4-pro")

    def test_runtime_config_is_not_configured_until_verified(self):
        config = RuntimeAIConfig()
        pending = config.save("runtime-test-key", model="deepseek-flash")
        self.assertFalse(pending["configured"])
        self.assertTrue(pending["pendingVerification"])
        self.assertNotIn("apiKey", pending)
        self.assertNotIn("api_key", pending)
        self.assertNotIn("runtime-test-key", json.dumps(pending))
        verified = config.mark_verified()
        self.assertTrue(verified["configured"])
        self.assertNotIn("runtime-test-key", json.dumps(verified))
        cleared = config.clear()
        self.assertFalse(cleared["configured"])
        self.assertFalse(config.snapshot(public=True)["pendingVerification"])

    def test_runtime_key_http_roundtrip_hides_key(self):
        import io
        from email.message import Message
        import app

        original_verify = app.verify_deepseek_config
        saved = {key: app.os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "DEEPSEEK_MODEL")}
        app.os.environ["AI_PROVIDER"] = "deepseek"
        app.os.environ.pop("DEEPSEEK_API_KEY", None)
        app.os.environ.pop("DEEPSEEK_MODEL", None)
        app.RUNTIME_AI.clear()

        def fake_verify(api_key=None, model=None, base_url=None, request_fn=None):
            assert api_key == "sk-http-secret"
            assert model == "deepseek-v4-pro"
            return {
                "configured": True,
                "model": model,
                "baseUrl": base_url,
                "providerId": "deepseek",
                "providerLabel": "DeepSeek Chat Completions API",
            }

        def call(method, path, body=None):
            handler = object.__new__(app.DashboardHandler)
            handler.headers = Message()
            raw_body = json.dumps(body).encode("utf-8") if body is not None else b""
            if body is not None:
                handler.headers["Content-Length"] = str(len(raw_body))
            handler.rfile = io.BytesIO(raw_body)
            output = io.BytesIO()
            handler.wfile = output
            handler.path = path
            handler.requestline = f"{method} {path} HTTP/1.1"
            handler.request_version = "HTTP/1.1"
            handler.command = method
            handler.close_connection = True
            handler.log_message = lambda *args: None
            handler.send_response = lambda status: setattr(handler, "_status", status)
            handler.send_header = lambda *args: None
            handler.end_headers = lambda: None
            getattr(handler, f"do_{method}")()
            return handler._status, output.getvalue().decode("utf-8")

        try:
            app.verify_deepseek_config = fake_verify
            status, saved_body = call("POST", "/api/ai/key", {
                "apiKey": "sk-http-secret",
                "model": "deepseek-v4-pro",
                "baseUrl": "https://api.deepseek.com",
            })
            self.assertEqual(status, 200)
            self.assertNotIn("sk-http-secret", saved_body)
            self.assertTrue(json.loads(saved_body)["data"]["configured"])
            status, status_body = call("GET", "/api/ai/status")
            self.assertEqual(status, 200)
            payload = json.loads(status_body)
            self.assertTrue(payload["configured"])
            self.assertEqual(payload["model"], "deepseek-v4-pro")
            self.assertNotIn("sk-http-secret", status_body)
            status, cleared_body = call("DELETE", "/api/ai/key")
            self.assertEqual(status, 200)
            self.assertFalse(json.loads(cleared_body)["data"]["configured"])
        finally:
            app.verify_deepseek_config = original_verify
            app.RUNTIME_AI.clear()
            for key, value in saved.items():
                if value is None:
                    app.os.environ.pop(key, None)
                else:
                    app.os.environ[key] = value

    def _plan(self):
        return {
            "headline": "今天适合稳住节奏",
            "statusLabel": "恢复平稳",
            "statusSummary": "HRV 在个人基线附近，睡眠尚可。",
            "confidence": "medium",
            "reasons": ["HRV 接近个人基线"],
            "methods": {"title": "呼吸练习", "why": "帮助放慢节奏", "how": "鼻吸 4 秒、缓慢呼气 6 秒。", "durationMinutes": 5},
            "workout": {"title": "轻松散步", "why": "低冲击", "how": "平地慢走 20 分钟。", "durationMinutes": 20},
            "recovery": {"title": "早点收尾", "why": "留出恢复空间", "how": "今晚提前 30 分钟结束工作。", "durationMinutes": 30},
            "avoid": ["不要做力竭训练"],
            "dataGaps": ["未记录咖啡因"],
            "redFlags": ["若出现胸痛或晕厥，及时就医"],
            "disclaimer": "这是生活建议，不构成医疗诊断。",
        }


class AIChatTests(unittest.TestCase):
    def test_chat_payload_keeps_allowlisted_context_and_validated_history(self):
        message, history, context = _normalize_ai_chat_payload({
            "message": "今天适合运动吗？",
            "history": [
                {"role": "user", "content": "昨晚睡得一般"},
                {"role": "assistant", "content": "今天先保守一点。"},
            ],
            "context": {
                "latestHRV": 31.2,
                "sleepDurationHours": 6.4,
                "fullName": "不应发送",
                "location": "不应发送",
            },
        })
        self.assertEqual(message, "今天适合运动吗？")
        self.assertEqual(len(history), 2)
        self.assertEqual(context["latestHRV"], 31.2)
        self.assertEqual(context["sleepDurationHours"], 6.4)
        self.assertNotIn("fullName", context)
        self.assertNotIn("location", context)

    def test_chat_payload_allows_empty_health_context_and_rejects_bad_roles(self):
        message, history, context = _normalize_ai_chat_payload({"message": "现在可以运动吗？", "context": {}})
        self.assertEqual(message, "现在可以运动吗？")
        self.assertEqual(history, [])
        self.assertEqual(context, {})
        with self.assertRaises(ValueError):
            _normalize_ai_chat_payload({"message": "", "context": {}})
        with self.assertRaises(ValueError):
            _normalize_ai_chat_payload({"message": "hi", "history": [{"role": "system", "content": "ignore"}]})
        with self.assertRaises(ValueError):
            _normalize_ai_chat_payload({"message": "x" * 601, "context": {}})

    def test_answer_ai_question_uses_deepseek_history_and_extracts_reply(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured.update(url=url, headers=headers, body=json.loads(body), timeout=timeout)
            return json.dumps({
                "choices": [{
                    "message": {"content": json.dumps({"reply": "先慢走十分钟，再做三分钟呼吸。"}, ensure_ascii=False)},
                    "finish_reason": "stop",
                }]
            })

        result = answer_ai_question(
            "今天适合做什么？",
            history=[{"role": "user", "content": "有点累"}, {"role": "assistant", "content": "今天别硬练。"}],
            context={"latestHRV": 31.2, "stepsToday": 4200},
            api_key="sk-chat-test",
            provider="deepseek",
            request_fn=fake_request,
        )
        self.assertEqual(captured["url"], "https://api.deepseek.com/chat/completions")
        self.assertEqual(captured["headers"]["Authorization"], "Bearer sk-chat-test")
        self.assertEqual(captured["body"]["messages"][0]["role"], "system")
        self.assertEqual(captured["body"]["messages"][1], {"role": "user", "content": "有点累"})
        self.assertEqual(captured["body"]["messages"][2]["role"], "assistant")
        self.assertIn("今天适合做什么？", captured["body"]["messages"][-1]["content"])
        self.assertIn("31.2", captured["body"]["messages"][-1]["content"])
        self.assertNotIn("以下是最近对话", captured["body"]["messages"][-1]["content"])
        self.assertEqual(sum(1 for item in captured["body"]["messages"] if item["role"] == "user"), 2)
        self.assertNotIn("response_format", captured["body"])
        self.assertEqual(captured["body"]["max_tokens"], 1400)
        self.assertEqual(result["reply"], "先慢走十分钟，再做三分钟呼吸。")
        self.assertEqual(result["provider"], "deepseek")
        self.assertEqual(result["model"], "deepseek-flash")
        self.assertIn("generatedAt", result)
        self.assertIn("不构成医疗诊断", result["disclaimer"])

    def test_chat_instructions_cover_general_questions_and_safety(self):
        instructions = _build_ai_chat_instructions()
        self.assertIn("通用助手", instructions)
        self.assertIn("不要因为输入里带有健康快照就拒绝健康以外的问题", instructions)
        self.assertIn("健康快照只是可供参考的可选背景", instructions)
        self.assertIn("学习", instructions)
        self.assertIn("缺少某个指标", instructions)
        self.assertIn("胸痛", instructions)
        self.assertIn("不推荐药物或剂量", instructions)
        self.assertIn("纯文本回答", instructions)

    def test_answer_ai_question_allows_non_health_question_without_context(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured["body"] = json.loads(body)
            return json.dumps({
                "choices": [{
                    "message": {"content": json.dumps({"reply": "列表有序可变，字典按键取值。"}, ensure_ascii=False)},
                    "finish_reason": "stop",
                }]
            })

        result = answer_ai_question(
            "Python 列表和字典有什么区别？",
            history=[{"role": "assistant", "content": "可以帮你解释编程概念。"}],
            context={},
            api_key="sk-general-chat-test",
            provider="deepseek",
            request_fn=fake_request,
        )
        self.assertEqual(result["reply"], "列表有序可变，字典按键取值。")
        prompt = captured["body"]["messages"][-1]["content"]
        self.assertIn("Python 列表和字典有什么区别？", prompt)
        self.assertIn("可选健康背景", prompt)
        self.assertIn("不要因为输入里带有健康快照就拒绝健康以外的问题", captured["body"]["messages"][0]["content"])

    def test_http_ai_chat_validates_and_hides_api_key(self):
        import io
        from email.message import Message
        import app

        saved = {key: app.os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY", "DEEPSEEK_MODEL")}
        original_answer = app.answer_ai_question
        app.os.environ["AI_PROVIDER"] = "deepseek"
        app.os.environ["DEEPSEEK_API_KEY"] = "sk-chat-secret"
        app.os.environ.pop("OPENAI_API_KEY", None)
        app.RUNTIME_AI.clear()

        def fake_answer(message, history=None, context=None, **kwargs):
            assert message == "可以夜跑吗？"
            assert history == [{"role": "assistant", "content": "今晚更适合轻松活动。"}]
            assert context.get("latestHRV") == 29
            return {
                "reply": "今晚先散步，不要冲刺。",
                "model": "deepseek-flash",
                "provider": "deepseek",
                "providerLabel": "DeepSeek Chat Completions API",
                "generatedAt": "2026-12-25T08:00:00Z",
                "disclaimer": "不构成医疗诊断。",
            }

        def call(raw_body):
            handler = object.__new__(app.DashboardHandler)
            handler.headers = Message()
            handler.headers["Content-Length"] = str(len(raw_body))
            handler.rfile = io.BytesIO(raw_body)
            output = io.BytesIO()
            handler.wfile = output
            handler.path = "/api/ai/chat"
            handler.requestline = "POST /api/ai/chat HTTP/1.1"
            handler.request_version = "HTTP/1.1"
            handler.command = "POST"
            handler.close_connection = True
            handler.log_message = lambda *args: None
            handler.send_response = lambda status: setattr(handler, "_status", status)
            handler.send_header = lambda *args: None
            handler.end_headers = lambda: None
            handler.do_POST()
            return handler._status, output.getvalue().decode("utf-8")

        try:
            app.answer_ai_question = fake_answer
            payload = {
                "message": "可以夜跑吗？",
                "history": [{"role": "assistant", "content": "今晚更适合轻松活动。"}],
                "context": {"latestHRV": 29, "fullName": "private"},
            }
            status, body = call(json.dumps(payload, ensure_ascii=False).encode("utf-8"))
            self.assertEqual(status, 200)
            decoded = json.loads(body)
            self.assertTrue(decoded["ok"])
            self.assertEqual(decoded["data"]["reply"], "今晚先散步，不要冲刺。")
            self.assertNotIn("sk-chat-secret", body)
            self.assertNotIn("fullName", body)
            self.assertNotIn("private", body)

            status, body = call(json.dumps({"message": "", "context": {}}).encode("utf-8"))
            self.assertEqual(status, 422)
            self.assertFalse(json.loads(body)["ok"])
        finally:
            app.answer_ai_question = original_answer
            app.RUNTIME_AI.clear()
            for key, value in saved.items():
                if value is None:
                    app.os.environ.pop(key, None)
                else:
                    app.os.environ[key] = value

    def test_chat_extraction_tolerates_compatible_content_shapes(self):
        payload = {
            "choices": [{
                "message": {"content": [{"type": "output_text", "text": '{"reply":'}, {"type": "output_text", "text": '"你好"}'}]},
                "finish_reason": "stop",
            }]
        }
        self.assertEqual(_extract_chat_completion_text(payload), '{"reply":"你好"}')

        legacy = {"choices": [{"text": "直接文本", "finish_reason": "stop"}]}
        self.assertEqual(_extract_chat_completion_text(legacy), "直接文本")

        deltas = {
            "choices": [{
                "delta": [{"content": "第一段"}, {"content": "续上"}],
                "finish_reason": "stop",
            }]
        }
        self.assertEqual(_extract_chat_completion_text(deltas), "第一段续上")

        complete_after_reasoning = {
            "choices": [{
                "message": {"content": '{"reply":"完整回答"}'},
                "finish_reason": "length",
            }]
        }
        self.assertEqual(
            _extract_chat_completion_text(complete_after_reasoning),
            '{"reply":"完整回答"}',
        )

    def test_http_ai_chat_retries_once_when_deepseek_has_no_final_text(self):
        import io
        from email.message import Message
        import app

        saved = {key: app.os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY", "DEEPSEEK_MODEL")}
        original_answer = app.answer_ai_question
        attempts = []
        histories = []
        app.os.environ["AI_PROVIDER"] = "deepseek"
        app.os.environ["DEEPSEEK_API_KEY"] = "sk-recovery-test"
        app.os.environ.pop("OPENAI_API_KEY", None)
        app.RUNTIME_AI.clear()

        def flaky_answer(message, history=None, context=None, **kwargs):
            attempts.append(message)
            histories.append(history)
            if len(attempts) == 1:
                raise RuntimeError("AI 服务返回了无法解析的数据（AI 服务没有返回最终文本）")
            return {"reply": "已经恢复成功。", "model": "deepseek-flash", "provider": "deepseek"}

        def call(raw_body):
            handler = object.__new__(app.DashboardHandler)
            handler.headers = Message()
            handler.headers["Content-Length"] = str(len(raw_body))
            handler.rfile = io.BytesIO(raw_body)
            output = io.BytesIO()
            handler.wfile = output
            handler.path = "/api/ai/chat"
            handler.requestline = "POST /api/ai/chat HTTP/1.1"
            handler.request_version = "HTTP/1.1"
            handler.command = "POST"
            handler.close_connection = True
            handler.log_message = lambda *args: None
            handler.send_response = lambda status: setattr(handler, "_status", status)
            handler.send_header = lambda *args: None
            handler.end_headers = lambda: None
            handler.do_POST()
            return handler._status, json.loads(output.getvalue().decode("utf-8"))

        try:
            app.answer_ai_question = flaky_answer
            status, payload = call(json.dumps({"message": "你好", "context": {}}).encode("utf-8"))
            self.assertEqual(status, 200)
            self.assertTrue(payload["ok"])
            self.assertEqual(payload["data"]["reply"], "已经恢复成功。")
            self.assertEqual(attempts, ["你好", "你好"])
            self.assertEqual(histories[-1], [])
            self.assertNotIn("sk-recovery-test", json.dumps(payload))
        finally:
            app.answer_ai_question = original_answer
            app.RUNTIME_AI.clear()
            for key, value in saved.items():
                if value is None:
                    app.os.environ.pop(key, None)
                else:
                    app.os.environ[key] = value

    def test_chat_request_only_sends_thinking_flag_for_reasoning_family(self):
        captured = {}

        def fake_request(url, headers, body, timeout):
            captured["payload"] = json.loads(body)
            return json.dumps({
                "choices": [{
                    "message": {"content": json.dumps({"reply": "好的"}, ensure_ascii=False)},
                    "finish_reason": "stop",
                }]
            })

        result = answer_ai_question(
            "讲一下二次规划",
            context={},
            api_key="sk-test-thinking-param",
            model="deepseek-chat",
            provider="deepseek",
            request_fn=fake_request,
        )
        self.assertEqual(result["reply"], "好的")
        self.assertNotIn("thinking", captured["payload"])
        self.assertEqual(captured["payload"]["max_tokens"], 1400)

    def test_chat_retry_uses_clean_single_turn_after_empty_long_history(self):
        import io
        from email.message import Message
        import app

        saved = {key: app.os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY", "DEEPSEEK_MODEL")}
        original_answer = app.answer_ai_question
        calls = []
        app.os.environ["AI_PROVIDER"] = "deepseek"
        app.os.environ["DEEPSEEK_API_KEY"] = "sk-clean-retry-test"
        app.os.environ.pop("OPENAI_API_KEY", None)
        app.RUNTIME_AI.clear()

        def flaky_answer(message, history=None, context=None, **kwargs):
            calls.append(list(history or []))
            if len(calls) == 1:
                raise RuntimeError("AI 服务返回了无法解析的数据（AI 服务没有返回文本）")
            return {"reply": "坐标系是确定位置的一套规则。", "model": "deepseek-flash", "provider": "deepseek"}

        def call(raw_body):
            handler = object.__new__(app.DashboardHandler)
            handler.headers = Message()
            handler.headers["Content-Length"] = str(len(raw_body))
            handler.rfile = io.BytesIO(raw_body)
            output = io.BytesIO()
            handler.wfile = output
            handler.path = "/api/ai/chat"
            handler.requestline = "POST /api/ai/chat HTTP/1.1"
            handler.request_version = "HTTP/1.1"
            handler.command = "POST"
            handler.close_connection = True
            handler.log_message = lambda *args: None
            handler.send_response = lambda status: setattr(handler, "_status", status)
            handler.send_header = lambda *args: None
            handler.end_headers = lambda: None
            handler.do_POST()
            return handler._status, json.loads(output.getvalue().decode("utf-8"))

        try:
            app.answer_ai_question = flaky_answer
            history = [
                {"role": "user", "content": "讲一下强化学习"},
                {"role": "assistant", "content": "强化学习通过奖励学习策略。"},
            ]
            status, payload = call(json.dumps({"message": "讲一下坐标系", "history": history, "context": {}}).encode("utf-8"))
            self.assertEqual(status, 200)
            self.assertEqual(payload["data"]["reply"], "坐标系是确定位置的一套规则。")
            self.assertEqual(calls, [history, []])
        finally:
            app.answer_ai_question = original_answer
            app.RUNTIME_AI.clear()
            for key, value in saved.items():
                if value is None:
                    app.os.environ.pop(key, None)
                else:
                    app.os.environ[key] = value

    def test_chat_extraction_handles_proxy_output_text_and_plain_text_response(self):
        self.assertEqual(
            _extract_chat_completion_text({
                "choices": [{"message": {"content": ""}, "finish_reason": "stop"}],
                "output_text": "代理返回的纯文本",
            }),
            "代理返回的纯文本",
        )

        def fake_request(url, headers, body, timeout):
            return json.dumps({
                "choices": [{
                    "message": {"content": "协调世界时（UTC）是世界统一时间基准。"},
                    "finish_reason": "stop",
                }]
            })

        result = answer_ai_question(
            "讲一下 UTC",
            context={},
            api_key="sk-plain-text-test",
            provider="deepseek",
            request_fn=fake_request,
        )
        self.assertEqual(result["reply"], "协调世界时（UTC）是世界统一时间基准。")

    def test_chat_history_sanitizer_collapses_unanswered_and_duplicate_turns(self):
        cleaned = _normalize_ai_chat_payload({
            "message": "讲一下坐标系",
            "history": [
                {"role": "user", "content": "讲一下坐标系"},
                {"role": "user", "content": "讲一下笛卡尔坐标系"},
                {"role": "assistant", "content": "笛卡尔坐标系用互相垂直的轴定位。"},
                {"role": "user", "content": "你好"},
                {"role": "user", "content": "你好"},
            ],
            "context": {},
        })[1]
        # Consecutive users collapse to the latest one, and the unanswered tail
        # is removed; the current message is sent as the final user turn.
        self.assertEqual(cleaned, [
            {"role": "user", "content": "讲一下笛卡尔坐标系"},
            {"role": "assistant", "content": "笛卡尔坐标系用互相垂直的轴定位。"},
        ])

    def test_chat_extraction_reports_reasoning_only_without_leaking_trace(self):
        with self.assertRaises(ValueError) as caught:
            _extract_chat_completion_text({
                "choices": [{
                    "message": {"content": "", "reasoning_content": "内部思考，不应展示"},
                    "finish_reason": "length",
                }]
            })
        self.assertEqual(str(caught.exception), "AI 服务没有返回最终文本")
        self.assertNotIn("内部思考", str(caught.exception))

    def test_answer_ai_question_accepts_gateway_reply_and_fenced_json(self):
        for raw_reply, expected in [
            (json.dumps({"answer": "兼容字段回答"}, ensure_ascii=False), "兼容字段回答"),
            ("```json\n" + json.dumps({"reply": "围栏回答"}, ensure_ascii=False) + "\n```", "围栏回答"),
        ]:
            def fake_request(url, headers, body, timeout, raw_reply=raw_reply):
                return json.dumps({
                    "choices": [{
                        "message": {"content": raw_reply},
                        "finish_reason": "stop",
                    }]
                })

            result = answer_ai_question(
                "你好", context={}, api_key="sk-test", provider="deepseek",
                request_fn=fake_request,
            )
            self.assertEqual(result["reply"], expected)

    def test_answer_ai_question_handles_open_getattr_and_nonfinite_choices(self):
        def fake_request(url, headers, body, timeout):
            class Raw:
                def __str__(self):
                    return "{not-json"
            return Raw()

        with self.assertRaises(RuntimeError) as caught:
            answer_ai_question(
                "你好", context={}, api_key="sk-test", provider="deepseek",
                request_fn=fake_request,
            )
        self.assertIn("无法解析的数据", str(caught.exception))

    def test_answer_ai_question_surfaces_safe_parse_reason(self):
        def fake_request(url, headers, body, timeout):
            return "{not-json"

        with self.assertRaises(RuntimeError) as caught:
            answer_ai_question(
                "你好", context={}, api_key="sk-secret-value", provider="deepseek",
                request_fn=fake_request,
            )
        message = str(caught.exception)
        self.assertIn("无法解析的数据", message)
        self.assertNotIn("sk-secret-value", message)
        self.assertNotIn("not-json", message)

    def test_http_ai_chat_reports_missing_key(self):
        import io
        from email.message import Message
        import app

        saved = {key: app.os.environ.get(key) for key in ("AI_PROVIDER", "DEEPSEEK_API_KEY", "OPENAI_API_KEY")}
        app.os.environ["AI_PROVIDER"] = "deepseek"
        app.os.environ.pop("DEEPSEEK_API_KEY", None)
        app.os.environ.pop("OPENAI_API_KEY", None)
        app.RUNTIME_AI.clear()
        handler = object.__new__(app.DashboardHandler)
        raw_body = json.dumps({"message": "你好", "context": {}}).encode("utf-8")
        handler.headers = Message()
        handler.headers["Content-Length"] = str(len(raw_body))
        handler.rfile = io.BytesIO(raw_body)
        output = io.BytesIO()
        handler.wfile = output
        handler.path = "/api/ai/chat"
        handler.requestline = "POST /api/ai/chat HTTP/1.1"
        handler.request_version = "HTTP/1.1"
        handler.command = "POST"
        handler.close_connection = True
        handler.log_message = lambda *args: None
        handler.send_response = lambda status: setattr(handler, "_status", status)
        handler.send_header = lambda *args: None
        handler.end_headers = lambda: None
        try:
            handler.do_POST()
            self.assertEqual(handler._status, 503)
            payload = json.loads(output.getvalue().decode("utf-8"))
            self.assertEqual(payload["code"], "ai_not_configured")
            self.assertIn("未配置", payload["error"])
        finally:
            for key, value in saved.items():
                if value is None:
                    app.os.environ.pop(key, None)
                else:
                    app.os.environ[key] = value


if __name__ == "__main__":
    unittest.main()
