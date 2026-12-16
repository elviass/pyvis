import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pyvis_editor/editor_settings.dart';
import 'package:pyvis_editor/log_time_zone.dart';
import 'package:pyvis_editor/pyvis_theme.dart';
import 'package:pyvis_editor/session_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('system is the default and saved zone IDs round-trip safely', () {
    expect(EditorPreferences.fromJson({}).logTimeZone.id, 'system');
    expect(EditorPreferences.fromJson({'log_time_zone': 'bad/id'}).logTimeZone.id, 'system');
    final settings = EditorPreferences(logTimeZone: LogTimeZone('Asia/Shanghai'));
    expect(EditorPreferences.fromJson(settings.toJson()).logTimeZone.id, 'Asia/Shanghai');
    final now = DateTime.now();
    expect(LogTimeZone.system.format(now.toUtc()), startsWith(now.toString().substring(0, 23)));
  });

  test('each instant uses its own offset at the DST boundary', () {
    final newYork = LogTimeZone('America/New_York');
    expect(
        newYork.format(DateTime.parse('2026-11-01T05:59:59.999999Z')), '2026-11-01 01:59:59.999 UTC-04:00');
    expect(newYork.format(DateTime.parse('2026-11-01T06:00:00.001Z')), '2026-11-01 01:00:00.001 UTC-05:00');
    expect(LogTimeZone('Asia/Kathmandu').format(DateTime.utc(2026, 12, 31, 20)),
        '2027-01-01 01:45:00.000 UTC+05:45');
  });

  test('older logs match requests by ID and never invent missing starts', () {
    final runs = RunReport.fromEvents([
      {'event': 'run_requested', 'run_id': 1, 'time': '2026-12-12T15:59:59.988Z'},
      {'event': 'run_result', 'run_id': 1, 'time': '2026-12-12T16:00:00.012Z', 'duration_ms': 24},
      {'event': 'run_result', 'run_id': 2, 'time': 'invalid'},
    ]);
    expect(runs.first.start, isNull);
    expect(runs.first.end, isNull);
    final summary = runs.last.summary(LogTimeZone('Asia/Shanghai'));
    expect(summary, contains('开始时间  2026-12-12 23:59:59.988 UTC+08:00'));
    expect(summary, contains('结束时间  2026-12-13 00:00:00.012 UTC+08:00'));
    expect(summary, contains('运行耗时  24 毫秒'));
  });

  test('a result keeps its start even if the request has been pruned', () async {
    final log = SessionLog(persistent: false)..beginRun(true);
    final start = log.runStart;
    for (var i = 0; i < 1000; i++) {
      log.record('file_opened');
    }
    log.finishRun('completed');
    expect(log.dropped, greaterThan(0));
    expect(log.runs.single.start, start);
    final zip = ZipDecoder().decodeBytes(await log.export(zone: LogTimeZone.utc));
    final summary = utf8.decode(zip.findFile('summary.txt')!.content);
    expect(summary, contains('开始时间  ${LogTimeZone.utc.format(start)}'));
  });

  test('ZIP labels UTF-8 and both zones, raw events stay UTC across exports', () async {
    final log = SessionLog(persistent: false)..deep = true;
    log.beginRun(true);
    final start = log.runStart;
    log.detail('step', {});
    log.finishRun('user_stopped');
    final run = log.runs.single;
    expect(run.start, start);
    expect(log.runStart, isNull);
    final snapshots = <String>{};
    for (final zone in [LogTimeZone.system, LogTimeZone.utc, LogTimeZone('Asia/Shanghai')]) {
      final archive = ZipDecoder().decodeBytes(await log.export(zone: zone));
      String read(String path) =>
          utf8.decode(archive.files.singleWhere((f) => f.name.endsWith(path)).content);
      final manifest = jsonDecode(read('manifest.json')) as Map;
      expect(manifest['encoding'], 'UTF-8');
      expect(manifest['summary_time_zone'], zone.id);
      expect(manifest['time_zone'], 'UTC');
      final summary = read('summary.txt');
      expect(summary, contains('UTF-8'));
      expect(summary, contains(zone.label));
      expect(summary, contains('原始日志时区  UTC'));
      expect(summary, contains(run.summary(zone)));
      snapshots.add(read('normal.jsonl'));
      for (final file in ['normal.jsonl', 'deep.jsonl']) {
        for (final line in const LineSplitter().convert(read(file))) {
          expect(jsonDecode(line)['time'], endsWith('Z'));
        }
      }
    }
    expect(snapshots, hasLength(1));
    final rows = const LineSplitter().convert(snapshots.single).map(jsonDecode).toList();
    expect(rows.last['started_at'], rows.first['time']);
    expect(rows.last['duration_ms'], greaterThanOrEqualTo(0));
  });

  testWidgets('phone can search zones, preview history and apply before export', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final log = SessionLog(persistent: false)..beginRun(false);
    EditorPreferences? saved;
    await t.pumpWidget(MaterialApp(
      theme: pyvisTheme(),
      home: Scaffold(
          body: EditorSettingsDialog(
        preferences: EditorPreferences(),
        mac: true,
        log: log,
        initialPage: 5,
        onApply: (value) async {
          saved = value;
          return true;
        },
        onExportLogs: () async => true,
      )),
    ));
    await t.pumpAndSettle();
    expect(find.textContaining('UTF-8'), findsOneWidget);
    expect(find.textContaining('开始时间'), findsOneWidget);
    expect(find.textContaining('结束时间'), findsNothing);
    log.finishRun('completed');
    await t.pumpAndSettle();
    await t.tap(find.textContaining('跟随系统'));
    await t.pumpAndSettle();
    await t.enterText(find.descendant(of: find.byType(Dialog), matching: find.byType(TextField)).last, '纽约');
    await t.pumpAndSettle();
    await t.tap(find.text('纽约 · America/New_York'));
    await t.pumpAndSettle();
    final zone = LogTimeZone('America/New_York');
    expect(find.text('开始时间  ${zone.format(log.runs.single.start)}'), findsOneWidget);
    expect(find.text('结束时间  ${zone.format(log.runs.single.end)}'), findsOneWidget);
    expect(find.textContaining('运行耗时'), findsOneWidget);
    expect(find.textContaining('请先应用'), findsOneWidget);
    await t.tap(find.text('应用'));
    await t.pumpAndSettle();
    expect(saved?.logTimeZone.id, zone.id);
    expect(find.textContaining('请先应用'), findsNothing);
    expect(t.takeException(), isNull);
  });
}
