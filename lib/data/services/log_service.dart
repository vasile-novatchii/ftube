import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The log file on this device. Nothing here is ever sent anywhere.
///
/// An entry starts at the beginning of a line; its further lines are
/// indented by two spaces, so text from outside can't look like an entry.
/// Every operation waits for the earlier ones, so entries never mix.
class LogService {
  LogService(this.dir, {this.maxBytes = 1024 * 1024});

  final Directory dir;

  /// The current file is rotated before it grows past this size.
  final int maxBytes;

  /// The current file and the rotated ones.
  static const maxFiles = 3;

  /// How much text [entries] returns at most.
  static const maxShownChars = 200 * 1024;

  static const _indent = '  ';

  Future<void> _last = Future.value();

  /// The file being written. Missing until the first entry.
  File get current => _file(0);

  File _file(int index) =>
      File(p.join(dir.path, index == 0 ? 'ftube.log' : 'ftube.$index.log'));

  File get _export => File(p.join(dir.path, 'ftube-export.log'));

  /// Existing files, oldest first.
  List<File> get _files => [
    for (var i = maxFiles - 1; i >= 0; i--)
      if (_file(i).existsSync()) _file(i),
  ];

  /// Appends [entry]. Never throws: a log that can't be written must not
  /// cause another error.
  Future<void> write(String entry) => _queue(() async {
    try {
      final bytes = utf8.encode(
        '${entry.trimRight().split(RegExp(r'\r\n|\r|\n')).join('\n$_indent')}'
        '\n',
      );
      dir.createSync(recursive: true);
      if (current.existsSync() &&
          current.lengthSync() + bytes.length > maxBytes) {
        _rotate();
      }
      await current.writeAsBytes(bytes, mode: FileMode.append, flush: true);
    } on FileSystemException {
      // Disk full or no access.
    }
  });

  /// The latest entries, oldest first. Throws [FileSystemException].
  Future<List<String>> entries() => _queue(() async {
    final all = <String>[];
    for (final file in _files) {
      for (final line in const LineSplitter().convert(await _read(file))) {
        if (line.startsWith(_indent) && all.isNotEmpty) {
          all.last += '\n$line';
        } else if (line.isNotEmpty) {
          all.add(line);
        }
      }
    }
    var chars = 0;
    var start = all.length;
    while (start > 0 && (chars += all[start - 1].length) <= maxShownChars) {
      start--;
    }
    return all.sublist(start);
  });

  /// Joins every log file into one to share. Throws [FileSystemException].
  Future<File> export() => _queue(() async {
    final text = [for (final f in _files) await _read(f)].join();
    dir.createSync(recursive: true);
    return _export.writeAsString(text, flush: true);
  });

  /// Deletes every log file. Throws [FileSystemException].
  Future<void> clear() => _queue(() async {
    for (final file in [..._files, if (_export.existsSync()) _export]) {
      await file.delete();
    }
  });

  void _rotate() {
    final oldest = _file(maxFiles - 1);
    if (oldest.existsSync()) oldest.deleteSync();
    for (var i = maxFiles - 2; i >= 0; i--) {
      if (_file(i).existsSync()) _file(i).renameSync(_file(i + 1).path);
    }
  }

  /// A crash can cut a character in half, so bad bytes are allowed.
  static Future<String> _read(File file) async =>
      utf8.decode(await file.readAsBytes(), allowMalformed: true);

  Future<T> _queue<T>(Future<T> Function() action) {
    final result = _last.then((_) => action());
    _last = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }
}
