import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'diagnostic_log.dart';

const _project = '520jiyue/PulseLog';
const _root = 'https://github.com/$_project';
const releasesUrl = '$_root/releases';
const issuesUrl = '$_root/issues/new';

final projectUpdatesProvider = Provider((ref) => ProjectUpdates());
final buildInfoProvider = FutureProvider((ref) => ref.watch(projectUpdatesProvider).buildInfo());

class BuildInfo {
  const BuildInfo({
    required this.version,
    required this.build,
    required this.sdk,
    required this.abi,
  });
  final String version, abi;
  final int build, sdk;

  String report(String events) {
    const mode = kReleaseMode
        ? 'release'
        : kProfileMode
        ? 'profile'
        : 'debug';
    return 'PulseLog v$version (+$build) $mode\nAndroid API $sdk · $abi\n'
        'UTC ${DateTime.now().toUtc().toIso8601String()}\n\n$events\n';
  }
}

final _stable = RegExp(r'^v?(\d{1,9})\.(\d{1,9})\.(\d{1,9})$');

class ProjectRelease {
  const ProjectRelease._(this.tag, this.notes, this.download, this.bytes);
  final String tag, notes;
  final String? download;
  final int? bytes;
  String get page => '$releasesUrl/tag/$tag';

  static ProjectRelease parse(Object? body) {
    if (body is! Map || body['draft'] == true || body['prerelease'] == true) {
      throw const FormatException();
    }
    final tag = body['tag_name'];
    if (tag is! String || !_stable.hasMatch(tag)) throw const FormatException();
    final raw = body['body'];
    final notes = raw is String ? raw.trim() : '';
    final assets = body['assets'];
    final file = 'PulseLog-$tag-android.apk';
    final link = '$releasesUrl/download/$tag/$file';
    if (assets is List) {
      for (final asset in assets.whereType<Map>()) {
        final size = asset['size'];
        if (asset['name'] == file &&
            asset['browser_download_url'] == link &&
            asset['state'] == 'uploaded' &&
            size is int &&
            size > 0) {
          return ProjectRelease._(tag, notes, link, size);
        }
      }
    }
    return ProjectRelease._(tag, notes, null, null);
  }

  bool newerThan(String current) {
    final m = _stable.firstMatch(current.split('+').first.split('-').first);
    if (m == null) throw const FormatException();
    final next = _stable.firstMatch(tag)!;
    for (var i = 1; i <= 3; i++) {
      final difference = int.parse(next[i]!) - int.parse(m[i]!);
      if (difference != 0) return difference > 0;
    }
    return current.split('+').first.contains('-');
  }
}

class ProjectUpdates {
  static const _platform = MethodChannel('com.pulselog/support');

  Future<BuildInfo> buildInfo() async {
    final info = await _platform.invokeMapMethod<String, dynamic>('buildInfo');
    return BuildInfo(
      version: info!['version'] as String,
      build: info['build'] as int,
      sdk: info['sdk'] as int,
      abi: info['abi'] as String? ?? 'unknown',
    );
  }

  Future<void> open(String url) => _platform.invokeMethod<void>('openProject', url);

  Future<ProjectRelease> check() async {
    const timeout = Duration(seconds: 12);
    final timer = Stopwatch()..start();
    final client = HttpClient()
      ..connectionTimeout = timeout
      ..userAgent = 'PulseLog-Android';
    int? status;
    try {
      final request = await client
          .getUrl(Uri.https('api.github.com', '/repos/$_project/releases/latest'))
          .timeout(timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      final response = await request.close().timeout(timeout);
      status = response.statusCode;
      if (status != 200) throw HttpException('HTTP $status');
      final bytes = await response
          .fold<BytesBuilder>(BytesBuilder(), (data, chunk) {
            if (data.length + chunk.length > 1024 * 1024) throw const FormatException();
            return data..add(chunk);
          })
          .timeout(timeout);
      final release = ProjectRelease.parse(jsonDecode(utf8.decode(bytes.takeBytes())));
      DiagnosticLog.instance.record(
        Operation.update,
        Outcome.ok,
        status: status,
        ms: timer.elapsedMilliseconds,
      );
      return release;
    } catch (e) {
      DiagnosticLog.instance.record(
        Operation.update,
        Outcome.failed,
        error: e,
        status: status,
        ms: timer.elapsedMilliseconds,
      );
      rethrow;
    } finally {
      client.close(force: true);
    }
  }
}
