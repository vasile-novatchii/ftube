import 'package:flutter_test/flutter_test.dart';
import 'package:ftube/data/services/error_reporter.dart';
import 'package:ftube/domain/exceptions/ftube_exception.dart';

import '../../ui/helpers.dart';

void main() {
  late MemoryLog log;
  late DateTime now;

  ErrorReporter reporter([Map<String, String> env = const {}]) =>
      ErrorReporter(log, now: () => now, environment: env);

  setUp(() {
    log = MemoryLog();
    now = DateTime(2027);
  });

  test('writes time, level, source, context and stack trace', () {
    reporter().report(
      StateError('boom'),
      StackTrace.fromString('#0 main'),
      source: 'home.fetch',
      context: 'job 1',
    );
    expect(
      log.written.single,
      '2027-01-01T00:00:00.000 ERROR home.fetch: Bad state: boom\n'
      'context: job 1\n'
      '#0 main',
    );
  });

  test('cancelling and pausing are not errors', () {
    reporter()
      ..report(const Cancelled(), null, source: 'a')
      ..report(const Paused(), null, source: 'a', uncaught: true);
    expect(log.written, isEmpty);
  });

  test('expected failures are warnings unless nobody caught them', () {
    reporter()
      ..report(const Network('offline'), null, source: 'a')
      ..report(const Network('offline'), null, source: 'b', uncaught: true);
    expect(log.written[0], contains(' WARN a: Network: offline'));
    expect(log.written[1], contains(' ERROR b: Network: offline'));
  });

  test('a failed process keeps its stderr', () {
    reporter().report(
      const ProcessFailed(1, 'ERROR: no formats'),
      null,
      source: 'download',
    );
    expect(log.written.single, contains('exit 1\nstderr:\nERROR: no formats'));
  });

  test('link queries and passwords are dropped', () {
    reporter().report(
      const Network('GET https://me:pw@x.com/v?token=abc#t failed'),
      null,
      source: 'a',
      context: '"https://y.com/watch?v=1"',
    );
    expect(log.written.single, contains('GET https://x.com/v?... failed'));
    expect(log.written.single, contains('"https://y.com/watch?..."'));
  });

  test('queries are dropped from links without a scheme too', () {
    reporter().report(
      const ProcessFailed(
        1,
        'ERROR: [generic] nothing?token=SECRET123: Unable to download webpage\n'
        'retrying x.com/v?a.b=SECRET123&c=2',
      ),
      null,
      source: 'a',
    );
    expect(log.written.single, isNot(contains('SECRET123')));
    expect(log.written.single, contains('[generic] nothing?...: Unable to'));
    expect(log.written.single, endsWith('retrying x.com/v?...'));
  });

  test('the home folder is dropped, also in file URLs', () {
    reporter({'HOME': '/Users/ann'}).report(
      const FileError('/Users/ann/a.mp4 and /Users/anna/b.mp4'),
      StackTrace.fromString('file:///Users/ann/x.dart'),
      source: 'a',
    );
    expect(log.written.single, contains('~/a.mp4 and /Users/anna/b.mp4'));
    expect(log.written.single, contains('file://~/x.dart'));

    reporter({'USERPROFILE': r'C:\Users\Ann'}).report(
      const FileError(r'c:\users\ann\a.mp4 file:///C:/Users/Ann/x.dart'),
      null,
      source: 'a',
    );
    expect(log.written.last, contains(r'~\a.mp4 file:///~/x.dart'));
  });

  test('a repeated error is logged once per window, with a count', () {
    final errors = reporter();
    void fail() => errors.report(StateError('x'), null, source: 'a');
    fail();
    fail();
    fail();
    errors.report(StateError('x'), null, source: 'b');
    expect(log.written, hasLength(2));
    now = now.add(ErrorReporter.repeatWindow);
    fail();
    expect(log.written, hasLength(3));
    expect(log.written.last, endsWith('repeated 2 more times before this'));
  });

  test('a huge entry is cut', () {
    reporter().report('x' * 100000, null, source: 'a');
    expect(log.written.single.length, lessThan(ErrorReporter.maxChars + 10));
    expect(log.written.single, endsWith('[cut]'));
  });
}
