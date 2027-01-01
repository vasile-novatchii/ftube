import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/exceptions/ftube_exception.dart';
import 'log_service.dart';

/// The one place errors go to be logged, from widgets down to services.
///
/// Reporting never throws and never changes what the user sees.
class ErrorReporter {
  ErrorReporter(
    this._log, {
    DateTime Function()? now,
    Map<String, String>? environment,
  }) : _now = now ?? DateTime.now,
       _homes = _homeDirs(environment ?? Platform.environment);

  final LogService _log;
  final DateTime Function() _now;

  /// Matches the user's home folder, or null when it is unknown.
  final RegExp? _homes;

  /// The same error from the same place is logged once in this time, so a
  /// failure in every frame or retry can't fill the log.
  static const repeatWindow = Duration(seconds: 10);

  /// Longer entries are cut.
  static const maxChars = 16 * 1024;

  final _recent = <String, _Recent>{};

  /// Logs [error]. [source] names the place, for example `home.fetch`, and
  /// [context] adds what it was working on. [uncaught] marks an error no
  /// code handled, which is never just a warning.
  ///
  /// [Cancelled] and [Paused] are the user's choice and are not logged.
  void report(
    Object error,
    StackTrace? stackTrace, {
    required String source,
    String? context,
    bool uncaught = false,
  }) {
    if (error is Cancelled || error is Paused) return;
    final now = _now();
    final what = _redact(
      [
        '$source: $error',
        if (context != null) 'context: $context',
        if (error case ProcessFailed(:final stderrTail)
            when stderrTail.isNotEmpty)
          'stderr:\n$stderrTail',
      ].join('\n'),
    );

    _recent.removeWhere(
      (key, r) => key != what && now.difference(r.logged).abs() >= repeatWindow,
    );
    final recent = _recent[what];
    if (recent != null && now.difference(recent.logged).abs() < repeatWindow) {
      recent.skipped++;
      return;
    }
    _recent[what] = _Recent(now);

    final level = uncaught || !_expected(error) ? 'ERROR' : 'WARN';
    var entry = [
      '${now.toIso8601String()} $level $what',
      if (recent != null && recent.skipped > 0)
        'repeated ${recent.skipped} more times before this',
      if (stackTrace != null && stackTrace != StackTrace.empty)
        _redact('$stackTrace'),
    ].join('\n');
    if (entry.length > maxChars) {
      entry = '${entry.substring(0, maxChars)}\n[cut]';
    }
    // Flutter already prints the uncaught ones.
    if (kDebugMode && !uncaught) debugPrint(entry);
    unawaited(_log.write(entry));
  }

  /// Failures the app is built to meet: a bad link, no network, no access.
  static bool _expected(Object error) => switch (error) {
    InvalidUrl() ||
    Unsupported() ||
    Network() ||
    StoragePermission() ||
    InvalidFileName() ||
    FileExists() => true,
    _ => false,
  };

  static final _credentials = RegExp(r'(https?://)[^/\s@]+@');
  static final _query = RegExp(r'''(https?://[^\s?#"'<>]+)[?#][^\s"'<>]*''');

  /// A query in a link written without its scheme, as in yt-dlp's
  /// `[generic] name?token=...:`. A closing colon is kept.
  static final _bareQuery = RegExp(
    r'''\?[\w.%\[\]-]+=[^\s"'<>]*?(?=:?(?:[\s"'<>]|$))''',
  );

  /// Drops what may be private: link queries, which can hold tokens, link
  /// passwords, and the home folder, which holds the user name.
  String _redact(String text) {
    final links = text
        .replaceAllMapped(_credentials, (m) => m[1]!)
        .replaceAllMapped(_query, (m) => '${m[1]}?...')
        .replaceAll(_bareQuery, '?...');
    final homes = _homes;
    return homes == null ? links : links.replaceAll(homes, '~');
  }

  static RegExp? _homeDirs(Map<String, String> env) {
    final dirs = {
      for (final key in ['HOME', 'USERPROFILE'])
        if (env[key] case final String dir when dir.length > 3) ...[
          dir,
          // Stack traces use file URLs, also on Windows.
          dir.replaceAll(r'\', '/'),
        ],
    };
    if (dirs.isEmpty) return null;
    return RegExp(
      '(?:${dirs.map(RegExp.escape).join('|')})(?![\\w-])',
      caseSensitive: false,
    );
  }
}

class _Recent {
  _Recent(this.logged);

  final DateTime logged;
  int skipped = 0;
}
