import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/exceptions/ftube_exception.dart';
import '../../core/l10n.dart';
import '../../shell/app_shell.dart' show maxContentWidth;
import '../view_model/logs_view_model.dart';

/// The errors logged on this device, opened from Settings > Logs. The
/// entries are technical and English only.
class LogsView extends ConsumerWidget {
  const LogsView({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const LogsView()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final logs = ref.watch(logsViewModelProvider);
    final vm = ref.read(logsViewModelProvider.notifier);
    final hasLogs = logs.value?.isNotEmpty ?? false;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.logsTitle),
        actions: [
          IconButton(
            key: const Key('logs.copy'),
            tooltip: l10n.logsCopy,
            icon: const Icon(Icons.copy_outlined),
            onPressed: hasLogs ? () => _copy(context, vm) : null,
          ),
          IconButton(
            key: const Key('logs.export'),
            tooltip: vm.shares ? l10n.libraryShare : l10n.libraryReveal,
            icon: Icon(
              vm.shares ? Icons.share_outlined : Icons.folder_open_outlined,
            ),
            onPressed: hasLogs ? () => _show(context, vm.export()) : null,
          ),
          IconButton(
            key: const Key('logs.clear'),
            tooltip: l10n.logsClear,
            icon: const Icon(Icons.delete_outline),
            onPressed: hasLogs ? () => _clear(context, vm) : null,
          ),
        ],
      ),
      body: switch (logs) {
        AsyncValue(value: final entries?) when entries.isNotEmpty => Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxContentWidth),
            child: SelectionArea(
              child: ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const Divider(),
                itemBuilder: (_, i) => Text(
                  entries[i],
                  // English and stack traces, also in an Arabic app.
                  textDirection: TextDirection.ltr,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontFamily: 'monospace',
                    fontFamilyFallback: const ['Menlo', 'Consolas'],
                  ),
                ),
              ),
            ),
          ),
        ),
        AsyncValue(hasValue: true) => _Message(l10n.logsEmpty),
        AsyncValue(hasError: true) => _Message(
          l10n.errorMessage(const FileError()),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Future<void> _copy(BuildContext context, LogsViewModel vm) async {
    final messenger = ScaffoldMessenger.of(context);
    final copied = context.l10n.logsCopied;
    await Clipboard.setData(ClipboardData(text: vm.text));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(copied)));
  }

  Future<void> _clear(BuildContext context, LogsViewModel vm) async {
    final l10n = context.l10n;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.logsClearTitle),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('logs.confirmClear'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.settingsClearDataConfirm),
          ),
        ],
      ),
    );
    if ((ok ?? false) && context.mounted) await _show(context, vm.clear());
  }

  /// Shows the error of [action], if it has one.
  Future<void> _show(BuildContext context, Future<Object?> action) async {
    final error = await action;
    if (error == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(context.l10n.errorMessage(error))));
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Text(text, textAlign: TextAlign.center),
    ),
  );
}
