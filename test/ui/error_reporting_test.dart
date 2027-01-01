import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ftube/config/providers.dart';
import 'package:ftube/data/services/binary_service.dart';
import 'package:ftube/domain/exceptions/ftube_exception.dart';
import 'package:ftube/domain/models/models.dart';
import 'package:ftube/ui/home/view_model/home_view_model.dart';
import 'package:ftube/ui/library/view_model/library_view_model.dart';
import 'package:ftube/ui/settings/view_model/settings_view_model.dart';
import 'package:ftube/ui/setup/view_model/setup_view_model.dart';
import 'package:ftube/ui/update/view_model/app_update_view_model.dart';
import 'package:mocktail/mocktail.dart';

import 'helpers.dart';

/// Errors the view models and the queue catch also reach the log.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnv env;

  setUp(() => env = TestEnv.desktop());

  List<String> from(String source) => [
    for (final e in env.log.written)
      if (e.contains(' $source: ')) e,
  ];

  test('a failed fetch', () async {
    final c = await env.container();
    c.listen(homeViewModelProvider, (_, _) {});
    final vm = c.read(homeViewModelProvider.notifier);
    vm.setUrl('https://example.com/v');
    await vm.fetch();
    expect(c.read(homeViewModelProvider).error, isA<Network>());
    expect(from('home.fetch').single, contains('https://example.com/v'));
    // With the stack trace.
    expect(from('home.fetch').single, contains('#0'));
  });

  test('a failed download, once, and not a cancelled one', () async {
    final c = await env.container();
    final repo = c.read(downloadRepositoryProvider);
    DownloadJob add(String name) => repo.enqueue(
      url: 'https://example.com/$name',
      title: name,
      preset: QualityPreset.best,
      outDir: Directory('/out'),
    );
    final failed = add('a');
    final cancelled = add('b');
    env.media.fail(failed.id, const ProcessFailed(1, 'no formats'));
    await repo.cancel(cancelled.id);
    await pumpEventQueue();
    expect(repo.job(failed.id)!.status, JobStatus.failed);
    expect(from('download').single, contains('no formats'));
    expect(from('download').single, contains('https://example.com/a (best)'));
  });

  test('a download without a result', () async {
    final c = await env.container();
    final repo = c.read(downloadRepositoryProvider);
    final job = repo.enqueue(
      url: 'https://example.com/a',
      title: 'a',
      preset: QualityPreset.best,
      outDir: Directory('/out'),
    );
    env.media.close(job.id);
    await pumpEventQueue();
    expect(from('download').single, contains('ended without a result'));
  });

  test('a library that cannot be listed', () async {
    when(() => env.files.list(any())).thenThrow(const FileError('denied'));
    final c = await env.container();
    await c.read(libraryViewModelProvider.notifier).load();
    expect(from('library.load'), isNotEmpty);
  });

  test('a failed yt-dlp update, also after leaving Settings', () async {
    when(() => env.binaries.updateYtDlp()).thenAnswer((_) async {
      await pumpEventQueue();
      throw const ProcessFailed(2, 'locked');
    });
    final c = await env.container();
    final sub = c.listen(settingsViewModelProvider, (_, _) {});
    await pumpEventQueue();
    final update = c.read(settingsViewModelProvider.notifier).updateYtDlp();
    sub.close();
    await update;
    expect(from('settings.updateYtDlp').single, contains('locked'));
  });

  test('a failed setup check', () async {
    when(() => env.installer.missing())
        .thenThrow(BinaryMissing(Binary.ytDlp.label));
    final c = await env.container();
    c.read(setupViewModelProvider);
    await pumpEventQueue();
    expect(from('setup.check'), hasLength(1));
  });

  test('a failed update check', () async {
    final c = await env.container();
    await c.read(appUpdateViewModelProvider.notifier).checkNow();
    expect(from('update.check').single, contains('WARN'));
  });
}
