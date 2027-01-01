import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../config/providers.dart';
import '../../../data/services/file_system_service.dart';
import '../../../data/services/log_service.dart';

part 'logs_view_model.g.dart';

/// A failed read is shown at once: the next visit reads again.
Duration? _noRetry(int retryCount, Object error) => null;

/// The logged errors, newest first, read again on every visit.
@Riverpod(retry: _noRetry)
class LogsViewModel extends _$LogsViewModel {
  LogService get _log => ref.read(logServiceProvider);
  FileSystemService get _files => ref.read(fileSystemServiceProvider);

  @override
  Future<List<String>> build() async =>
      (await ref.watch(logServiceProvider).entries()).reversed.toList();

  /// Whether [export] opens the share sheet instead of the folder.
  bool get shares => _files.canShare;

  /// The entries as one text in the order they happened, for the clipboard.
  String get text => (state.value ?? const []).reversed.join('\n');

  /// Shares all logs as one file on Android, or shows the log file in its
  /// folder on desktop. Returns the error to show, or null.
  Future<Object?> export() => _run('logs.export', () async {
    final files = _files;
    if (files.canShare) {
      await files.share((await _log.export()).path);
    } else {
      await files.reveal(_log.current.path);
    }
  });

  /// Deletes the log files. Returns the error to show, or null.
  Future<Object?> clear() => _run('logs.clear', () async {
    await _log.clear();
    if (ref.mounted) state = const AsyncData([]);
  });

  Future<Object?> _run(String source, Future<void> Function() action) async {
    final errors = ref.read(errorReporterProvider);
    try {
      await action();
      return null;
    } on Object catch (e, st) {
      errors.report(e, st, source: source);
      return e;
    }
  }
}
