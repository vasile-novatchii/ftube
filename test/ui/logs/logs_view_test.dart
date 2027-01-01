import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ftube/domain/exceptions/ftube_exception.dart';
import 'package:ftube/ui/logs/widgets/logs_view.dart';
import 'package:ftube/ui/settings/widgets/settings_view.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers.dart';

void main() {
  late TestEnv env;

  Future<void> pump(
    WidgetTester tester, {
    Widget child = const LogsView(),
    Size size = const Size(1200, 2400),
    Locale locale = const Locale('en'),
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = await env.container();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localized(child, locale: locale),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder button(String key) => find.byKey(Key('logs.$key'));
  bool enabled(WidgetTester tester, String key) =>
      tester.widget<IconButton>(button(key)).onPressed != null;

  setUp(() => env = TestEnv.desktop());

  testWidgets('Settings > Logs opens it, empty at first', (tester) async {
    await pump(tester, child: const SettingsView());
    final tile = find.byKey(const Key('settings.logs'));
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('No errors logged.'), findsOneWidget);
    for (final key in ['copy', 'export', 'clear']) {
      expect(enabled(tester, key), isFalse, reason: key);
    }
  });

  testWidgets('shows the newest first and copies the oldest first', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
        }
        return null;
      },
    );
    env.log.written.addAll(['old', 'new']);
    await pump(tester);
    expect(
      tester.getTopLeft(find.text('new')).dy,
      lessThan(tester.getTopLeft(find.text('old')).dy),
    );
    await tester.tap(button('copy'));
    await tester.pumpAndSettle();
    expect(copied, 'old\nnew');
    expect(find.text('Logs copied.'), findsOneWidget);
  });

  testWidgets('desktop shows the log file in its folder', (tester) async {
    when(() => env.files.reveal(any())).thenAnswer((_) async {});
    env.log.written.add('old');
    await pump(tester);
    expect(find.byTooltip('Show in folder'), findsOneWidget);
    await tester.tap(button('export'));
    await tester.pumpAndSettle();
    verify(() => env.files.reveal(env.log.current.path)).called(1);
  });

  testWidgets('Android shares one file, and a failure is shown and logged', (
    tester,
  ) async {
    env = TestEnv.android();
    when(() => env.files.share(any())).thenThrow(const FileError('no'));
    env.log.written.add('old');
    await pump(tester);
    await tester.tap(button('export'));
    await tester.pumpAndSettle();
    verify(() => env.files.share('/support/logs/ftube-export.log')).called(1);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(env.log.written.last, contains('ERROR logs.export: FileError: no'));
  });

  testWidgets('clears only after confirming', (tester) async {
    env.log.written.add('old');
    await pump(tester);
    await tester.tap(button('clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(env.log.written, ['old']);
    await tester.tap(button('clear'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('logs.confirmClear')));
    await tester.pumpAndSettle();
    expect(env.log.written, isEmpty);
    expect(find.text('No errors logged.'), findsOneWidget);
  });

  testWidgets('unreadable logs show an error', (tester) async {
    env.log.error = const FileSystemException('denied');
    await pump(tester);
    expect(find.text('No errors logged.'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  for (final code in ['en', 'ar', 'de', 'es', 'ro', 'ru']) {
    testWidgets('fits a tiny window in $code', (tester) async {
      env.log.written.add('ERROR ${'x' * 500}');
      await pump(tester, size: const Size(300, 400), locale: Locale(code));
      expect(tester.takeException(), isNull);
    });
  }
}
