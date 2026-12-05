import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

typedef LogEntry = Map<String, Object?>;

class SessionLog {
  static const nativeChannel = MethodChannel('dev.pyvis/session_log');
  static final instance = SessionLog();
  static const _sessionCount = 5;
  static const _maxAge = Duration(days: 7);
  static const _stages = {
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
  late String _id =
      's-${_started.microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 30)}';
  Future<void>? _initialization;
  Future<void> _writes = Future.value();
  Timer? _flushTimer;
  int _writtenDeepSequence = 0;
  int _lastDeepWrite = -2000;
  bool _deep = false;
  int _droppedNormal = 0;
  int _droppedDetails = 0;
  int _sequence = 100;
  int _nextRun = 0;
  int? _run;
  int _runStarted = 0;
  String _exitStatus = 'running';

  set deep(bool enabled) => _deep = enabled;

  int? get runId => _run;

  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    if (!persistent ||
        (storageRoot == null &&
            Platform.environment['FLUTTER_TEST'] == 'true')) {
      return;
    }
    try {
      if (storageRoot != null) {
        _directory = Directory(p.join(storageRoot!.path, _id));
      } else if (Platform.isMacOS) {
        final path = await nativeChannel.invokeMethod<String>('sessionPath');
        if (path != null) {
          _directory = Directory(path);
          _id = p.basename(path);
        }
      } else {
        final String? root;
        if (Platform.isAndroid || Platform.isIOS) {
          root = await nativeChannel.invokeMethod<String>('logRoot');
        } else {
          final home = Platform.environment['USERPROFILE'] ??
              Platform.environment['HOME'];
          root = home == null
              ? null
              : p.join(
                  Platform.environment['APPDATA'] ?? home, 'Pyvis', 'logs');
        }
        if (root != null) _directory = Directory(p.join(root, _id));
      }
      await _directory?.create(recursive: true);
    } catch (_) {
      _directory = null;
    }
    record('dart_started', {
      'platform': Platform.operatingSystem,
      'system_version': Platform.operatingSystemVersion
    });
    try {
      final source = await rootBundle.loadString('pubspec.yaml');
      final version = RegExp(r'^version:\s*(\S+)', multiLine: true)
          .firstMatch(source)
          ?.group(1);
      if (version != null) record('app_version', {'version': version});
    } catch (_) {}
    await _guardDisk(() async {
      await _retained(prune: true);
    });
    await flush();
  }

  void record(String event, [LogEntry fields = const {}]) {
    if (_normal.length == 1000) {
      final removed = _normal.firstWhere(
          (entry) =>
              !_stages.contains(entry['event']) &&
              entry['event'] != 'dart_started' &&
              entry['event'] != 'app_version' &&
              entry['event'] != 'run_result',
          orElse: () => _normal.first);
      _normal.remove(removed);
      _droppedNormal++;
    }
    _normal.add(_entry(event, fields));
    _scheduleFlush();
  }

  void detail(String event, LogEntry fields, {bool attachRun = true}) {
    if (!_deep) return;
    if (_details.length == 20000) {
      _details.removeFirst();
      _droppedDetails++;
    }
    _details.add(_entry(event, fields, attachRun: attachRun));
    _scheduleFlush();
  }

  void beginRun(bool demo) {
    finishRun('superseded');
    _run = ++_nextRun;
    _runStarted = _clock.elapsedMilliseconds;
    record('run_requested', {'demo': demo});
  }

  void finishRun(String result, [LogEntry fields = const {}]) {
    if (_run == null) return;
    record('run_result', {
      'result': result,
      'duration_ms': _clock.elapsedMilliseconds - _runStarted,
      ...fields,
    });
    _run = null;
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

  LogEntry _entry(String event, LogEntry fields, {bool attachRun = true}) => {
        'seq': ++_sequence,
        'time': DateTime.now().toUtc().toIso8601String(),
        'event': event,
        if (attachRun && _run != null) 'run_id': _run,
        ...fields,
      };

  void _scheduleFlush() {
    if (_directory == null) return;
    _flushTimer ??= Timer(const Duration(milliseconds: 250), () {
      _flushTimer = null;
      unawaited(flush(force: false));
    });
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
    _writes = _writes.then((_) => _guardDisk(() async {
          await _replace(
              File(p.join(directory.path, 'normal.jsonl')), _jsonl(_normal));
          if (_details.isNotEmpty &&
              _details.last['seq'] != _writtenDeepSequence &&
              (force || _clock.elapsedMilliseconds - _lastDeepWrite >= 2000)) {
            final sequence = _details.last['seq'] as int;
            await _replace(
                File(p.join(directory.path, 'deep.jsonl')), _jsonl(_details));
            _writtenDeepSequence = sequence;
            _lastDeepWrite = _clock.elapsedMilliseconds;
          }
          await _replace(
              File(p.join(directory.path, 'state.json')),
              jsonEncode({
                'exit_status': _exitStatus,
                'dropped_normal': _droppedNormal,
                'dropped_deep': _droppedDetails,
              }));
        }));
    return _writes;
  }

  static String _jsonl(Iterable<LogEntry> entries) =>
      entries.map((entry) => '${jsonEncode(entry)}\n').join();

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
      if (entry is! Directory ||
          !p.basename(entry.path).startsWith('s-') ||
          entry.path == directory.path) {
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

  Future<List<({int pid, DateTime launch, DateTime crash})>>
      _crashReports() async {
    final reports = <({int pid, DateTime launch, DateTime crash})>[];
    final home = Platform.environment['HOME'];
    if (!Platform.isMacOS || home == null) return reports;
    final folder =
        Directory(p.join(home, 'Library', 'Logs', 'DiagnosticReports'));
    await _guardDisk(() async {
      await for (final item in folder.list(followLinks: false)) {
        if (item is! File ||
            !p.basename(item.path).startsWith('Pyvis-') ||
            !item.path.endsWith('.ips')) {
          continue;
        }
        try {
          if (await item.length() > 5000000) continue;
          final raw = await item.readAsString();
          final newline = raw.indexOf('\n');
          final report = jsonDecode(raw.substring(newline + 1)) as Map;
          if ((report['bundleInfo'] as Map?)?['CFBundleIdentifier'] !=
              'dev.pyvis.pyvisEditor') {
            continue;
          }
          DateTime? parse(Object? value) => value is String
              ? DateTime.tryParse(value.trim().replaceFirst(' ', 'T'))
              : null;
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

  Future<Uint8List> export() async {
    await initialize();
    await flush();
    final deepEnabled = _deep;
    final archive = Archive();
    final sessions = <LogEntry>[];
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
      final native = (await _read(dir, 'native.jsonl', 65536));
      final nativeEntries = _entries(native).toList();
      final normal = [
        ...nativeEntries.where((e) => e['level'] != 'deep'),
        if (current)
          ..._normal
        else
          ..._entries(await _read(dir, 'normal.jsonl', 1000000)),
      ];
      final deep = deepEnabled
          ? [
              ...nativeEntries.where((e) => e['level'] == 'deep'),
              if (current)
                ..._details
              else
                ..._entries(await _read(dir, 'deep.jsonl', 10000000)),
            ]
          : <LogEntry>[];
      LogEntry state = {};
      try {
        state = Map<String, Object?>.from(
            jsonDecode(await _read(dir, 'state.json', 4096)) as Map);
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
      final start =
          nativeEntries.where((e) => e['event'] == 'native_start').firstOrNull;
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
        'last_startup_stage': normal
            .where((e) =>
                _stages.contains(e['event']) || e['event'] == 'dart_started')
            .lastOrNull?['event'],
        'dropped_normal':
            current ? _droppedNormal : state['dropped_normal'] ?? 0,
        if (deepEnabled)
          'dropped_deep':
              current ? _droppedDetails : state['dropped_deep'] ?? 0,
      });
      add('sessions/$id/normal.jsonl', _jsonl(normal));
      if (deep.isNotEmpty) add('sessions/$id/deep.jsonl', _jsonl(deep));
    }
    add(
        'manifest.json',
        jsonEncode({
          'format_version': 1,
          'exported_at': DateTime.now().toUtc().toIso8601String(),
          'level': deepEnabled ? 'deep' : 'normal',
          'sessions': sessions,
        }));
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}
