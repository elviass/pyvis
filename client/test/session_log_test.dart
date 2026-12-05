import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:pyvis_editor/session_log.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('exports an interrupted native-only launch after restart', () async {
    final root = await Directory.systemTemp.createTemp('pyvis-journal-');
    addTearDown(() => root.delete(recursive: true));
    final failed = await Directory(p.join(root.path, 's-interrupted')).create();
    await File(p.join(failed.path, 'native.jsonl')).writeAsString(
      '{"seq":1,"event":"native_start"}\n'
      '{"seq":2,"event":"window_created"}\n',
    );

    final session = SessionLog(storageRoot: root);
    await session.initialize();
    session.record('flutter_first_frame');
    session.record('workspace_ready');
    session.deep = true;
    session.beginRun(true);
    session.runtimeEvent({
      'kind': 'input_request',
      'seq': 12,
      'line': 3,
      'file': '/private/local/project/main.py',
      'prompt': 'PRIVATE_INPUT',
    });
    session.finishRun('user_stopped');
    session.finishRun('worker_crashed');

    session.deep = false;
    final normal = ZipDecoder().decodeBytes(await session.export());
    final manifest =
        jsonDecode(utf8.decode(normal.findFile('manifest.json')!.content))
            as Map;
    final sessions = (manifest['sessions'] as List).cast<Map>();
    final previous = sessions.singleWhere((s) => s['id'] == 's-interrupted');
    expect(previous['exit_status'], 'abnormal_end');
    expect(previous['last_startup_stage'], 'window_created');
    expect(normal.findFile('sessions/s-interrupted/normal.jsonl'), isNotNull);
    expect(
        normal.files.any((file) => file.name.endsWith('/deep.jsonl')), isFalse);

    session.deep = true;
    final deep = ZipDecoder().decodeBytes(await session.export());
    final detail = utf8.decode(deep.files
        .singleWhere((file) => file.name.endsWith('/deep.jsonl'))
        .content);
    expect(detail, contains('"file_id":1'));
    expect(detail, contains('"worker_seq":12'));
    expect(detail, isNot(contains('PRIVATE_INPUT')));
    expect(detail, isNot(contains('/private/')));
    final current = sessions.singleWhere((s) => s['current'] == true);
    final events = utf8.decode(
        normal.findFile('sessions/${current['id']}/normal.jsonl')!.content);
    expect(RegExp('"event":"run_result"').allMatches(events), hasLength(1));
    expect(events, contains('"result":"user_stopped"'));

    await session.close();
    final next = SessionLog(storageRoot: root);
    final restarted = ZipDecoder().decodeBytes(await next.export());
    final restartedManifest =
        jsonDecode(utf8.decode(restarted.findFile('manifest.json')!.content))
            as Map;
    final prior = (restartedManifest['sessions'] as List)
        .cast<Map>()
        .singleWhere((s) => s['id'] == current['id']);
    expect(prior['exit_status'], 'normal');
  });
}
