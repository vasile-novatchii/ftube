import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ftube/config/error_handlers.dart';
import 'package:ftube/data/services/error_reporter.dart';

import '../ui/helpers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MemoryLog log;
  late ErrorReporter errors;

  setUp(() {
    log = MemoryLog();
    errors = ErrorReporter(log);
  });

  test('uncaught errors are logged and still passed on', () {
    final flutter = FlutterError.onError;
    final dispatcher = PlatformDispatcher.instance;
    final platform = dispatcher.onError;
    addTearDown(() {
      FlutterError.onError = flutter;
      dispatcher.onError = platform;
    });
    final presented = <FlutterErrorDetails>[];
    FlutterError.onError = presented.add;
    dispatcher.onError = null;

    installErrorHandlers(errors);
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: StateError('layout'),
        library: 'rendering library',
        context: ErrorDescription('during layout'),
      ),
    );
    FlutterError.reportError(
      FlutterErrorDetails(exception: StateError('image'), silent: true),
    );
    final handled = dispatcher.onError!(StateError('late'), StackTrace.current);

    expect(presented, hasLength(2));
    expect(handled, isFalse);
    expect(log.written, hasLength(3));
    expect(
      log.written[0],
      contains('ERROR rendering library: Bad state: layout'),
    );
    expect(log.written[0], contains('context: during layout'));
    expect(log.written[1], contains('Bad state: image'));
    expect(log.written[2], contains('ERROR async: Bad state: late'));
  });

  test('a failing provider is logged once, not per dependent', () async {
    final base = FutureProvider<int>(
      (ref) => throw StateError('base'),
      name: 'base',
    );
    final dependent = Provider<int>(
      (ref) => ref.watch(base).requireValue,
      name: 'dependent',
    );
    final c = ProviderContainer.test(
      observers: [ErrorObserver(errors)],
      retry: (_, _) => null,
    );
    expect(() => c.read(dependent), throwsA(anything));
    await pumpEventQueue();
    expect(log.written, hasLength(1));
    expect(
      log.written.single,
      contains('ERROR provider base: Bad state: base'),
    );
  });
}
