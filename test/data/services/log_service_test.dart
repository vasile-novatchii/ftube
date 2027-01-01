import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ftube/data/services/log_service.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory dir;
  late LogService log;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ftube_log');
    dir = Directory(p.join(root.path, 'logs'));
    log = LogService(dir);
  });

  tearDown(() => root.deleteSync(recursive: true));

  List<String> names() =>
      [for (final f in dir.listSync()) p.basename(f.path)]..sort();

  test('no folder yet means no entries', () async {
    expect(await log.entries(), isEmpty);
    await log.clear();
  });

  test('keeps concurrent writes whole and in order', () async {
    await Future.wait([for (var i = 0; i < 50; i++) log.write('e$i\nmore')]);
    expect(await log.entries(), [for (var i = 0; i < 50; i++) 'e$i\n  more']);
  });

  test('survives a restart', () async {
    await log.write('one');
    expect(await LogService(dir).entries(), ['one']);
  });

  test('text from outside cannot start an entry', () async {
    await log.write('real\r\nfake\rfake\n\nend');
    expect(await log.entries(), ['real\n  fake\n  fake\n  \n  end']);
  });

  test('rotates and keeps three files', () async {
    final small = LogService(dir, maxBytes: 10);
    for (var i = 0; i < 6; i++) {
      await small.write('entry-$i');
    }
    expect(names(), ['ftube.1.log', 'ftube.2.log', 'ftube.log']);
    expect(await small.entries(), ['entry-3', 'entry-4', 'entry-5']);
    final export = await small.export();
    expect(export.readAsStringSync(), 'entry-3\nentry-4\nentry-5\n');
  });

  test('entries returns only the latest text', () async {
    final big = 'x' * (LogService.maxShownChars ~/ 2);
    for (final name in ['a', 'b', 'c']) {
      await log.write('$name$big'.substring(0, big.length));
    }
    expect((await log.entries()).map((e) => e[0]), ['b', 'c']);
  });

  test('reads a file with broken characters', () async {
    dir.createSync();
    log.current.writeAsBytesSync([0x61, 0xC3, 0x0A]);
    expect(await log.entries(), ['a\uFFFD']);
  });

  test('clear deletes every file, and writing goes on', () async {
    await log.write('one');
    await log.export();
    await log.clear();
    expect(names(), isEmpty);
    await log.write('two');
    expect(await log.entries(), ['two']);
  });

  test('write never throws, reading reports the failure', () async {
    // A file where the folder should be.
    File(dir.path).writeAsStringSync('');
    await log.write('lost');
    await expectLater(log.export(), throwsA(isA<FileSystemException>()));
    // The queue goes on after a failure.
    File(dir.path).deleteSync();
    await log.write('kept');
    expect(await log.entries(), ['kept']);
  });
}
