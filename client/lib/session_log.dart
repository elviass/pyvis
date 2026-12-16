import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:path/path.dart' as p;

import 'log_time_zone.dart';

typedef LogEntry = Map<String, Object?>;

class RunReport {
  final LogEntry entry;
  const RunReport(this.entry);

  String get mode => entry['demo'] == true
      ? '演示运行'
      : entry['demo'] == false
          ? '直接运行'
          : '运行';
  DateTime? get end => DateTime.tryParse('${entry['time']}');
  DateTime? get start => DateTime.tryParse('${entry['started_at']}');
  String get duration => entry['duration_ms'] is int ? "${entry['duration_ms']} 毫秒" : '—';

  static List<RunReport> fromEvents(Iterable<LogEntry> events) {
    // Older sessions only stored the start on the matching request.
    final starts = <int, String>{};
    final reports = <RunReport>[];
    for (final event in events) {
      final id = event['run_id'];
      if (event['event'] == 'run_requested' && id is int && event['time'] is String) {
        starts[id] = event['time'] as String;
      } else if (event['event'] == 'run_result') {
        final start = starts.remove(id);
        reports.add(RunReport(
            start != null && event['started_at'] == null ? {...event, 'started_at': start} : event));
      }
    }
    return reports.reversed.toList();
  }

  bool get completed => entry['result'] == 'completed';
  bool get failed => !const {
        'completed',
        'user_stopped',
        'cancelled',
        'app_exit',
        'superseded',
        'source_changed'
      }.contains(entry['result']);
  String get result => switch (entry['result']) {
        'completed' => '运行完成',
        'user_stopped' => '手动停止',
        'cancelled' => '已取消',
        'app_exit' => '退出应用',
        'superseded' => '已开始新运行',
        'source_changed' => '代码有改动，请重新运行',
        'preflight_rejected' => '运行前检查发现 ${entry['error_count'] ?? ''} 个错误',
        'preflight_failed' => '运行前检查失败',
        'save_cancelled_or_failed' => '文件未保存',
        'missing_entry' => '未找到运行入口',
        'timeout' => '运行超时',
        'worker_crashed' => '运行进程意外退出',
        'worker_start_failed' => '无法启动 Python',
        'worker_read_error' || 'worker_protocol_error' => '无法读取运行记录',
        'python_exception' => 'Python 执行出错',
        _ => '运行未完成',
      };
  String get detail => [
        if (entry['line'] is int) '第 ${entry['line']} 行',
        if (entry['error_type'] != null) entry['error_type'],
        if (entry['exit_code'] is int) '退出码 ${entry['exit_code']}',
        if (entry['output_truncated'] == true) '输出已截断',
      ].join(' · ');

  String summary(LogTimeZone zone) =>
      '#${entry['run_id']}  $mode  $result${detail.isEmpty ? '' : '  $detail'}\n'
      '  开始时间  ${zone.format(start)}\n'
      '  结束时间  ${zone.format(end)}\n'
      '  运行耗时  $duration';
}

class SessionLog extends ChangeNotifier {
  static const nativeChannel = MethodChannel('dev.pyvis/session_log');
  static final instance = SessionLog();
  static const _sessionCount = 5;
  static const _maxAge = Duration(days: 7);
  static const _stages = {
    'dart_started',
    'native_start',
    'window_created',
    'flutter_first_frame',
    'workspace_ready',
  };
  static const _runtimeKinds = {
    'call',
    'return',
    'line',
    'statement',
    'expression',
    'exception',
    'output',
    'stderr',
    'input_request',
    'input',
    'finished',
    'step',
    'checkpoint',
    'started',
    'source',
    'protocol_error',
    'assign',
    'branch',
    'loop',
  };

  final _normal = ListQueue<LogEntry>();
  final _details = ListQueue<LogEntry>();
  final _files = <String, int>{};
  final _clock = Stopwatch()..start();
  final _started = DateTime.now().toUtc();
  final bool persistent;
  final Directory? storageRoot;
  SessionLog({this.persistent = true, this.storageRoot});

  Directory? _directory;
  late String _id = 's-${_started.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  Future<void>? _initialization;
  Future<void> _writes = Future.value();
  Timer? _flushTimer;
  int _writtenDeepSequence = 0, _writtenNormalSequence = 0;
  Timer? _deepTimer;
  bool _diskError = false, _demo = false;
  bool get diskAvailable => _directory != null && !_diskError;
  int get dropped => _droppedNormal + (_deep ? _droppedDetails : 0);
  List<RunReport> get runs => RunReport.fromEvents(_normal);
  int _lastDeepWrite = -2000;
  bool _deep = false;
  int _droppedNormal = 0;
  int _droppedDetails = 0;
  int _sequence = 100;
  int _nextRun = 0;
  int? _run;
  int _runStartTick = 0;
  DateTime? _runStart;
  DateTime? get runStart => _runStart;
  String _exitStatus = 'running';

  set deep(bool enabled) => _deep = enabled;

  int? get runId => _run;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (!persistent || (storageRoot == null && Platform.environment['FLUTTER_TEST'] == 'true')) {
      return;
    }
    try {
      if (storageRoot == null && Platform.isMacOS) {
        final path = await nativeChannel.invokeMethod<String>('sessionPath');
        if (path != null) {
          _directory = Directory(path);
          _id = p.basename(path);
        }
      } else {
        final root = storageRoot?.path ?? await _logRoot();
        if (root != null) _directory = Directory(p.join(root, _id));
      }
      await _directory?.create(recursive: true);
    } catch (_) {
      _directory = null;
    }
    record('dart_started',
        {'platform': Platform.operatingSystem, 'system_version': Platform.operatingSystemVersion});
    try {
      final source = await rootBundle.loadString('pubspec.yaml');
      final version = RegExp(r'^version:\s*(\S+)', multiLine: true).firstMatch(source)?.group(1);
      if (version != null) record('app_version', {'version': version});
    } catch (_) {}
    await _guardDisk(() => _retained(prune: true));
    await flush();
  }

  Future<String?> _logRoot() async {
    if (Platform.isAndroid || Platform.isIOS) {
      return nativeChannel.invokeMethod<String>('logRoot');
    }
    final env = Platform.environment;
    final home = env['USERPROFILE'] ?? env['HOME'];
    return home == null ? null : p.join(env['APPDATA'] ?? home, 'Pyvis', 'logs');
  }

  void record(String event, [LogEntry fields = const {}]) {
    if (_normal.length == 1000) {
      final removed = _normal.firstWhere(
          (entry) =>
              !_stages.contains(entry['event']) &&
              entry['event'] != 'app_version' &&
              entry['event'] != 'run_result',
          orElse: () => _normal.first);
      _normal.remove(removed);
      _droppedNormal++;
    }
    _append(_normal, event, fields, true);
  }

  void detail(String event, LogEntry fields, {bool attachRun = true}) {
    if (!_deep) return;
    if (_details.length == 20000) {
      _details.removeFirst();
      _droppedDetails++;
    }
    _append(_details, event, fields, attachRun);
  }

  void beginRun(bool demo) {
    finishRun('superseded');
    _demo = demo;
    _run = ++_nextRun;
    _runStartTick = _clock.elapsedMilliseconds;
    _runStart = DateTime.now().toUtc();
    record('run_requested', {'demo': demo, 'time': _runStart!.toIso8601String()});
    notifyListeners();
  }

  void finishRun(String result, [LogEntry fields = const {}]) {
    if (_run == null) return;
    record('run_result', {
      'result': result,
      'started_at': _runStart!.toIso8601String(),
      'demo': _demo,
      'duration_ms': _clock.elapsedMilliseconds - _runStartTick,
      ...fields,
    });
    _run = null;
    _runStart = null;
    notifyListeners();
  }

  // Error messages and custom exception names can contain user data.
  void finishPython(Map event) {
    final error = event['error'];
    final type = error is Map ? error['type'] : null;
    const known = {
      'SyntaxError',
      'IndentationError',
      'TypeError',
      'NameError',
      'ValueError',
      'KeyError',
      'IndexError',
      'ZeroDivisionError',
      'AttributeError',
      'ImportError',
      'ModuleNotFoundError',
      'FileNotFoundError',
      'RecursionError',
      'TimeoutError',
      'OverflowError',
      'RuntimeError',
      'AssertionError'
    };
    finishRun(
        error == null
            ? 'completed'
            : type == 'TimeoutError'
                ? 'timeout'
                : 'python_exception',
        {
          if (known.contains(type)) 'error_type': type,
          if (error is Map && error['line'] is int && error['line'] > 0) 'line': error['line'],
          'output_truncated': event['output_truncated'] == true,
        });
  }

  void runtimeEvent(Map<String, dynamic> event) {
    if (!_deep) return;
    final kind = event['kind'];
    final file = event['file'];
    detail('python_event', {
      'kind': _runtimeKinds.contains(kind) ? kind : 'other',
      if (event['seq'] is int) 'worker_seq': event['seq'],
      if (event['line'] is int) 'line': event['line'],
      if (file is String && (_files.containsKey(file) || _files.length < 4096))
        'file_id': _files.putIfAbsent(file, () => _files.length + 1),
    });
  }

  Future<void> close() async {
    if (_exitStatus == 'normal') return;
    finishRun('app_exit');
    _exitStatus = 'normal';
    record('normal_exit');
    await flush();
  }

  void _append(ListQueue<LogEntry> entries, String event, LogEntry fields, bool attachRun) {
    entries.add({
      'seq': ++_sequence,
      'time': fields['time'] ?? DateTime.now().toUtc().toIso8601String(),
      'event': event,
      if (attachRun && _run != null) 'run_id': _run,
      ...fields,
    });
    if (_directory == null || (identical(entries, _details) && _deepTimer != null)) return;
    _flushTimer ??= Timer(const Duration(milliseconds: 250), () => unawaited(flush(force: false)));
  }

  Future<void> _guardDisk(Future<void> Function() operation) async {
    try {
      await operation();
    } catch (_) {
      // Keep the bounded in-memory buffers available when disk access fails.
    }
  }

  Future<void> flush({bool force = true}) {
    _flushTimer?.cancel();
    _flushTimer = null;
    final directory = _directory;
    if (directory == null) return _writes;
    if (force) {
      _deepTimer?.cancel();
      _deepTimer = null;
    }
    _writes = _writes.then((_) async {
      final previousError = _diskError;
      try {
        final normalSequence = _normal.lastOrNull?['seq'] as int? ?? 0;
        final normalChanged = normalSequence != _writtenNormalSequence;
        if (normalChanged) {
          await _replace(File(p.join(directory.path, 'normal.jsonl')), _jsonl(_normal));
        }
        final sequence = _details.lastOrNull?['seq'] as int? ?? 0;
        final delay = 2000 - (_clock.elapsedMilliseconds - _lastDeepWrite);
        final deepChanged = sequence != _writtenDeepSequence;
        final writeDeep = deepChanged && (force || delay <= 0);
        if (writeDeep) {
          await _replace(File(p.join(directory.path, 'deep.jsonl')), _jsonl(_details));
          _lastDeepWrite = _clock.elapsedMilliseconds;
        } else if (deepChanged && _exitStatus == 'running') {
          _deepTimer ??= Timer(Duration(milliseconds: delay), () {
            _deepTimer = null;
            unawaited(flush(force: false));
          });
        }
        if (normalChanged || writeDeep) {
          await _replace(
              File(p.join(directory.path, 'state.json')),
              jsonEncode({
                'exit_status': _exitStatus,
                'dropped_normal': _droppedNormal,
                'dropped_deep': _droppedDetails,
              }));
          _writtenNormalSequence = normalSequence;
          if (writeDeep) _writtenDeepSequence = sequence;
          _diskError = false;
        }
      } catch (_) {
        _diskError = true;
      }
      if (previousError != _diskError) notifyListeners();
    });
    return _writes;
  }

  static String _jsonl(Iterable<LogEntry> entries) => entries.map((entry) => '${jsonEncode(entry)}\n').join();

  static Future<void> _replace(File file, String contents) async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(contents, flush: true);
    await temp.rename(file.path);
  }

  Future<List<Directory>> _retained({bool prune = false}) async {
    final directory = _directory;
    if (directory == null) return [];
    final cutoff = DateTime.now().subtract(_maxAge);
    final sessions = <(Directory, DateTime)>[];
    await for (final entry in directory.parent.list(followLinks: false)) {
      if (entry is! Directory || !p.basename(entry.path).startsWith('s-') || entry.path == directory.path) {
        continue;
      }
      try {
        // Both native-only sessions and Dart sessions start by writing a journal.
        final native = File(p.join(entry.path, 'native.jsonl'));
        final normal = File(p.join(entry.path, 'normal.jsonl'));
        final journal = await native.exists() ? native : normal;
        if (!await journal.exists()) continue;
        sessions.add((entry, await journal.lastModified()));
      } catch (_) {}
    }
    sessions.sort((a, b) => b.$2.compareTo(a.$2));
    final kept = <Directory>[];
    for (final (session, modified) in sessions) {
      if (kept.length < _sessionCount - 1 && modified.isAfter(cutoff)) {
        kept.add(session);
      } else if (prune) {
        await _guardDisk(() async {
          await session.delete(recursive: true);
        });
      }
    }
    return kept;
  }

  static Future<String> _read(Directory? dir, String name, int limit) async {
    if (dir == null) return '';
    try {
      final file = File(p.join(dir.path, name));
      if (await file.length() > limit) return '';
      return await file.readAsString();
    } catch (_) {
      return '';
    }
  }

  static Iterable<LogEntry> _entries(String text) sync* {
    for (final line in const LineSplitter().convert(text)) {
      try {
        final entry = jsonDecode(line);
        if (entry is Map<String, dynamic>) yield entry;
      } catch (_) {}
    }
  }

  Future<List<({int pid, DateTime launch, DateTime crash})>> _crashReports() async {
    final reports = <({int pid, DateTime launch, DateTime crash})>[];
    final home = Platform.environment['HOME'];
    if (!Platform.isMacOS || home == null) return reports;
    final folder = Directory(p.join(home, 'Library', 'Logs', 'DiagnosticReports'));
    await _guardDisk(() async {
      await for (final item in folder.list(followLinks: false)) {
        if (item is! File || !p.basename(item.path).startsWith('Pyvis-') || !item.path.endsWith('.ips')) {
          continue;
        }
        try {
          if (await item.length() > 5000000) continue;
          final raw = await item.readAsString();
          final newline = raw.indexOf('\n');
          final report = jsonDecode(raw.substring(newline + 1)) as Map;
          if ((report['bundleInfo'] as Map?)?['CFBundleIdentifier'] != 'dev.pyvis.pyvisEditor') {
            continue;
          }
          DateTime? parse(Object? value) =>
              value is String ? DateTime.tryParse(value.trim().replaceFirst(' ', 'T')) : null;
          final launch = parse(report['procLaunch']);
          final crash = parse(report['captureTime']);
          final process = report['pid'];
          if (process is int && launch != null && crash != null) {
            reports.add((pid: process, launch: launch, crash: crash));
          }
        } catch (_) {}
      }
    });
    return reports;
  }

  Future<Uint8List> export({LogTimeZone zone = LogTimeZone.system}) async {
    await initialize();
    await flush();
    final deepEnabled = _deep;
    final archive = Archive();
    final sessions = <LogEntry>[];
    final exportedAt = DateTime.now().toUtc();
    final summary = StringBuffer('Pyvis 运行摘要 · UTF-8\n')
      ..writeln('显示时区  ${zone.label}（每条记录均标注当时的 UTC 偏移）')
      ..writeln('导出时间  ${zone.format(exportedAt)}')
      ..writeln('原始日志时区  UTC（Z）');
    void add(String name, String content) {
      final bytes = utf8.encode(content);
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    }

    var history = <Directory>[];
    await _guardDisk(() async {
      history = await _retained();
    });
    final reports = await _crashReports();
    for (final dir in [_directory, ...history]) {
      final current = dir == _directory;
      final id = current ? _id : p.basename(dir!.path);
      final nativeEntries = _entries(await _read(dir, 'native.jsonl', 65536)).toList();
      final normal = [
        ...nativeEntries.where((e) => e['level'] != 'deep'),
        if (current) ..._normal else ..._entries(await _read(dir, 'normal.jsonl', 1000000)),
      ];
      final deep = deepEnabled
          ? [
              ...nativeEntries.where((e) => e['level'] == 'deep'),
              if (current) ..._details else ..._entries(await _read(dir, 'deep.jsonl', 10000000)),
            ]
          : <LogEntry>[];
      LogEntry state = {};
      try {
        state = Map<String, Object?>.from(jsonDecode(await _read(dir, 'state.json', 4096)) as Map);
      } catch (_) {}
      final nativeExit = await _read(dir, 'normal-exit', 128);
      final normalExit = normal.any((e) => e['event'] == 'normal_exit');
      if (nativeExit.isNotEmpty && !normalExit) {
        normal.add({
          'seq': (normal.lastOrNull?['seq'] as int? ?? 100) + 20001,
          'time': nativeExit.trim(),
          'event': 'normal_exit'
        });
      }
      final start = nativeEntries.where((e) => e['event'] == 'native_start').firstOrNull;
      final startTime = DateTime.tryParse(start?['time'] as String? ?? '');
      final confirmedCrash = !current &&
          startTime != null &&
          reports.any((report) =>
              report.pid == start?['pid'] &&
              !report.crash.isBefore(startTime) &&
              startTime.difference(report.launch).inMilliseconds.abs() < 15000);
      sessions.add({
        'id': id,
        'current': current,
        'exit_status': current
            ? _exitStatus
            : normalExit || nativeExit.isNotEmpty
                ? 'normal'
                : confirmedCrash
                    ? 'confirmed_crash'
                    : 'abnormal_end',
        'last_startup_stage': normal.where((e) => _stages.contains(e['event'])).lastOrNull?['event'],
        'dropped_normal': current ? _droppedNormal : state['dropped_normal'] ?? 0,
        if (deepEnabled) 'dropped_deep': current ? _droppedDetails : state['dropped_deep'] ?? 0,
      });
      final runs = RunReport.fromEvents(normal);
      summary.writeln('\n${current ? '当前会话' : '历史会话'}  $id  ·  ${runs.length} 次运行');
      for (final run in runs) {
        summary.writeln(run.summary(zone));
      }
      add('sessions/$id/normal.jsonl', _jsonl(normal));
      if (deep.isNotEmpty) add('sessions/$id/deep.jsonl', _jsonl(deep));
    }
    add('summary.txt', summary.toString());
    add(
        'manifest.json',
        jsonEncode({
          'format_version': 1,
          'exported_at': exportedAt.toIso8601String(),
          'encoding': 'UTF-8',
          'time_zone': 'UTC',
          'summary_time_zone': zone.id,
          'summary_utc_offset_at_export': zone.offset(exportedAt),
          'level': deepEnabled ? 'deep' : 'normal',
          'sessions': sessions,
        }));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}
