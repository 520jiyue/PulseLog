import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

enum Operation {
  archive,
  framework,
  uncaught,
  aiModels,
  aiTest,
  aiChat,
  xiaomi,
  backup,
  restore,
  update,
  openLink,
  exportLog,
}

enum Outcome { start, ok, partial, failed, cancelled }

enum Fault {
  timeout,
  network,
  tls,
  format,
  file,
  state,
  argument,
  range,
  assertion,
  flutter,
  other,
}

/// Only typed event codes and numeric measurements enter the file. Never persist
/// exception strings, HTTP bodies, request details or platform logs.
class DiagnosticLog extends ChangeNotifier {
  static final instance = DiagnosticLog();
  static const capacity = 200;
  static const fileName = 'pulselog_diagnostics.json';
  final _events = <Map<String, Object>>[];
  File? _file;
  Future<void> _queue = Future.value();
  bool _writing = false;
  bool _dirty = false;

  int get count => _events.length;
  Future<void> get flushed => _queue;

  static Fault _fault(Object error) => switch (error) {
    TimeoutException() => Fault.timeout,
    HandshakeException() => Fault.tls,
    SocketException() => Fault.network,
    FileSystemException() => Fault.file,
    FormatException() => Fault.format,
    RangeError() => Fault.range,
    ArgumentError() => Fault.argument,
    StateError() => Fault.state,
    FlutterError() => Fault.flutter,
    AssertionError() => Fault.assertion,
    _ => Fault.other,
  };

  // Keep a source location from our own code, never the full stack or a device path.
  static final _frame = RegExp(
    r'package:pulse_log/(?:[a-z_0-9]+/)*([a-z_0-9]{1,64}\.dart:[0-9]{1,7}):[0-9]+',
  );
  static final _location = RegExp(r'^[a-z_0-9]{1,64}\.dart:[0-9]{1,7}$');

  void record(
    Operation op,
    Outcome result, {
    Object? error,
    StackTrace? stack,
    int? status,
    int? ms,
  }) {
    _events.add({
      'time': DateTime.now().millisecondsSinceEpoch,
      'op': op.name,
      'result': result.name,
      if (error != null) 'fault': _fault(error).name,
      'source': ?(stack == null ? null : _frame.firstMatch(stack.toString())?.group(1)),
      'http': ?status,
      'ms': ?ms,
    });
    _trim();
    if (_file != null) _persist();
    // An error can be reported while the widget tree is building.
    if (hasListeners) scheduleMicrotask(notifyListeners);
  }

  void _trim() {
    if (_events.length > capacity) _events.removeRange(0, _events.length - capacity);
  }

  Future<void> attach(Directory root) async {
    final file = File(p.join(root.path, fileName));
    if (_file?.path == file.path) return;
    _file = file;
    _queue = _queue.then((_) async {
      try {
        if (!await file.exists() || await file.length() > 128 * 1024) return;
        final data = jsonDecode(await file.readAsString());
        if (data is! List || _file != file) return;
        final previous = <Map<String, Object>>[];
        for (final row in data.whereType<Map>()) {
          final time = row['time'];
          if (time is! int ||
              time < 0 ||
              time > 8640000000000000 ||
              !Operation.values.any((v) => v.name == row['op']) ||
              !Outcome.values.any((v) => v.name == row['result'])) {
            continue;
          }
          previous.add({
            'time': time,
            'op': row['op'] as String,
            'result': row['result'] as String,
            if (Fault.values.any((f) => f.name == row['fault'])) 'fault': row['fault'] as String,
            if (row['source'] case final String source when _location.hasMatch(source))
              'source': source,
            for (final k in ['ms', 'http'])
              if (row[k] is int) k: row[k] as int,
          });
        }
        _events.insertAll(0, previous);
        _trim();
      } catch (_) {
        // A corrupt diagnostic file must never prevent opening the archive.
      }
    });
    await _queue;
  }

  void _persist() {
    _dirty = true;
    if (_writing) return;
    _writing = true;
    _queue = _queue.then((_) async {
      try {
        while (_dirty && _file != null) {
          _dirty = false;
          final target = _file!;
          final tmp = File('${target.path}.tmp');
          await tmp.writeAsString(jsonEncode(_events), flush: true);
          await tmp.rename(target.path);
        }
      } catch (_) {
        // Logging is best-effort and must not recursively log storage errors.
      } finally {
        _writing = false;
      }
    });
  }

  Future<void> clear({bool detach = false}) async {
    final file = _file;
    if (detach) _file = null;
    _events.clear();
    _dirty = false;
    if (file == null) {
      notifyListeners();
      return;
    }
    _queue = _queue.then((_) async {
      for (final f in [file, File('${file.path}.tmp')]) {
        if (await f.exists()) await f.delete();
      }
    });
    final deletion = _queue;
    _queue = deletion.catchError((Object _) {});
    await deletion;
    notifyListeners();
  }

  String snapshot() => _events.reversed
      .map((e) {
        final when = DateTime.fromMillisecondsSinceEpoch(
          e['time'] as int,
          isUtc: true,
        ).toIso8601String();
        return [
          when,
          e['op'],
          e['result'],
          if (e['fault'] != null) e['fault'],
          if (e['source'] != null) e['source'],
          if (e['http'] != null) 'HTTP ${e['http']}',
          if (e['ms'] != null) '${e['ms']}ms',
        ].join(' ');
      })
      .join('\n');

  void installErrorHandlers() {
    final framework = FlutterError.onError;
    FlutterError.onError = (details) {
      record(Operation.framework, Outcome.failed, error: details.exception, stack: details.stack);
      framework?.call(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final uncaught = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      record(Operation.uncaught, Outcome.failed, error: error, stack: stack);
      return uncaught?.call(error, stack) ?? false;
    };
  }
}
