import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pyvis_editor/creation_dialog.dart';
import 'package:pyvis_editor/editor_settings.dart';
import 'package:pyvis_editor/pyvis_theme.dart';
import 'package:pyvis_editor/session_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('diagnostics use approved error metadata and leave out user data', () async {
    final log = SessionLog(persistent: false);
    for (final type in ['ZeroDivisionError', 'PRIVATE_TYPE']) {
      log.beginRun(true);
      log.finishPython({
        'error': {'line': 3, 'type': type, 'message': 'PRIVATE_MESSAGE', 'file': 'PRIVATE_PATH'}
      });
    }
    log.beginRun(false);
    log.finishRun('user_stopped');
    expect(log.runs.where((run) => run.failed), hasLength(2));
    final zip = ZipDecoder().decodeBytes(await log.export());
    final summary = utf8.decode(zip.findFile('summary.txt')!.content);
    expect(summary, contains('演示运行'));
    expect(summary, contains('第 3 行 · ZeroDivisionError'));
    expect(summary, contains('手动停止'));
    for (final file in zip.files) {
      expect(utf8.decode(file.content), isNot(contains('PRIVATE_')));
    }
  });

  test('trailing deep events reach disk without an export or exit', () async {
    final root = await Directory.systemTemp.createTemp('pyvis-log-tail-');
    final log = SessionLog(storageRoot: root);
    addTearDown(() async {
      await log.close();
      await root.delete(recursive: true);
    });
    await log.initialize();
    log.deep = true;
    log.detail('first', {});
    await log.flush();
    final dir = root.listSync().single.path;
    final normal = File('$dir/normal.jsonl');
    final modified = await normal.lastModified();
    log.detail('last', {});
    await log.flush(force: false);
    final file = File('$dir/deep.jsonl');
    for (var i = 0; i < 45 && !(await file.readAsString()).contains('"last"'); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(await file.readAsString(), contains('"last"'));
    expect(await normal.lastModified(), modified);
  });

  testWidgets('narrow log page filters failures and exports only applied settings', (t) async {
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final log = SessionLog(persistent: false);
    log.beginRun(false);
    log.finishRun('completed');
    await t.pumpWidget(MaterialApp(
        theme: pyvisTheme(),
        home: Scaffold(
            body: EditorSettingsDialog(
                preferences: EditorPreferences(),
                mac: true,
                log: log,
                initialPage: 5,
                onApply: (_) async => true,
                onExportLogs: () async => true))));
    await t.pumpAndSettle();
    expect(find.text('运行完成'), findsOneWidget);
    log.beginRun(true);
    log.finishPython({
      'error': {'type': 'NameError', 'line': 7}
    });
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('只看异常 (1)'));
    await t.tap(find.text('只看异常 (1)'));
    await t.pumpAndSettle();
    expect(find.text('运行完成'), findsNothing);
    expect(find.textContaining('第 7 行'), findsOneWidget);
    await t.ensureVisible(find.text('开启深度日志'));
    await t.tap(find.text('开启深度日志'));
    await t.pumpAndSettle();
    expect(find.textContaining('请先应用'), findsOneWidget);
    await t.tap(find.text('应用'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('导出日志'));
    await t.tap(find.text('导出日志'));
    await t.pumpAndSettle();
    expect(find.textContaining('summary.txt'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('invalid names stay editable in the file dialog', (t) async {
    await t.pumpWidget(MaterialApp(theme: pyvisTheme(), home: const Scaffold(body: CreationDialog())));
    await t.enterText(find.byType(TextField), '../oops');
    await t.tap(find.text('创建'));
    await t.pumpAndSettle();
    expect(find.textContaining('不能包含路径'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'lesson');
    await t.pumpAndSettle();
    expect(find.textContaining('不能包含路径'), findsNothing);
  });
}
