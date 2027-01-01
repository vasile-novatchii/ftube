import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:ftube/config/providers.dart';
import 'package:ftube/data/services/android/android_update_notifier.dart';
import 'package:ftube/data/services/android/ffmpeg_kit_runner.dart';
import 'package:ftube/data/services/android/share_link_service.dart';
import 'package:ftube/data/services/android/storage_permission_service.dart';
import 'package:ftube/data/services/android/yt_dlp_bridge.dart';
import 'package:ftube/data/services/app_update_service.dart';
import 'package:ftube/data/services/binaries/binary_catalog.dart';
import 'package:ftube/data/services/binaries/binary_installer.dart';
import 'package:ftube/data/services/binary_service.dart';
import 'package:ftube/data/services/error_reporter.dart';
import 'package:ftube/data/services/file_system_service.dart';
import 'package:ftube/data/services/log_service.dart';
import 'package:ftube/data/services/prefs_service.dart';
import 'package:ftube/domain/exceptions/ftube_exception.dart';
import 'package:ftube/domain/models/models.dart';
import 'package:ftube/ui/core/l10n.dart';
import 'package:ftube/ui/core/theme.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/repositories/fake_media_service.dart';

class MockBinaryService extends Mock implements BinaryService {}

class MockBinaryInstaller extends Mock implements BinaryInstaller {}

class MockStorage extends Mock implements StoragePermissionService {}

class MockFfmpegRunner extends Mock implements FfmpegRunner {}

class MockFileSystemService extends Mock implements FileSystemService {}

class MockYtDlpBridge extends Mock implements YtDlpBridge {}

class MockAppUpdateService extends Mock implements AppUpdateService {}

/// Keeps the log in memory instead of a file.
class MemoryLog implements LogService {
  final written = <String>[];

  /// Thrown by everything but [write] when set.
  Object? error;

  @override
  Directory get dir => Directory('/support/logs');

  @override
  int get maxBytes => 1024;

  @override
  File get current => File('/support/logs/ftube.log');

  @override
  Future<void> write(String entry) async => written.add(entry);

  @override
  Future<List<String>> entries() async => _orThrow([...written]);

  @override
  Future<File> export() async =>
      _orThrow(File('/support/logs/ftube-export.log'));

  @override
  Future<void> clear() async {
    _orThrow(null);
    written.clear();
  }

  T _orThrow<T>(T value) => error == null ? value : throw error!;
}

/// Prefs backed by an in-memory map.
Future<PrefsService> testPrefs([Map<String, Object> values = const {}]) {
  SharedPreferences.setMockInitialValues(values);
  return PrefsService.load();
}

CatalogEntry entry(Binary binary, int size) => CatalogEntry(
  binary: binary,
  os: DesktopOs.macos,
  arch: CpuArch.arm64,
  url: Uri.parse('https://example.com/${binary.label}.gz'),
  sha256: 'x' * 64,
  size: size,
);

/// Desktop or Android fakes, with every service answering by default.
class TestEnv {
  TestEnv.desktop() : platform = AppPlatform.desktop {
    _registerFallbacks();
    _offline();
    when(() => files.emptyDir(any())).thenAnswer((_) async {});
    when(() => files.canOpen).thenReturn(true);
    when(() => files.canReveal).thenReturn(true);
    when(() => files.canShare).thenReturn(false);
    when(() => files.list(any())).thenAnswer((_) async => []);
    when(() => binaries.version(Binary.ytDlp)).thenAnswer((_) async => '1.0');
    when(() => binaries.version(Binary.ffmpeg)).thenAnswer((_) async => '9.0');
    when(() => installer.missing()).thenAnswer((_) async => []);
  }

  TestEnv.android() : platform = AppPlatform.android {
    _registerFallbacks();
    _offline();
    when(() => files.emptyDir(any())).thenAnswer((_) async {});
    when(() => files.canOpen).thenReturn(true);
    when(() => files.canReveal).thenReturn(false);
    when(() => files.canShare).thenReturn(true);
    when(() => files.list(any())).thenAnswer((_) async => []);
    when(storage.ensureGranted).thenAnswer((_) async {});
    when(() => storage.scanFile(any())).thenAnswer((_) async {});
    when(() => ffmpeg.version()).thenAnswer((_) async => '7.1');
    when(() => ytDlp.version()).thenAnswer((_) async => '2026.10.26');
    when(() => ytDlp.update()).thenAnswer((_) async => '2026.11.01');
    when(() => storage.status()).thenAnswer((_) async => StorageAccess.granted);
    when(() => storage.openSettings()).thenAnswer((_) async => true);
  }

  void _offline() {
    when(updates.latestRelease).thenThrow(const Network('offline'));
    when(() => files.openUrl(any())).thenAnswer((_) async {});
  }

  static void _registerFallbacks() {
    registerFallbackValue(Directory('/'));
    registerFallbackValue(Uri());
    registerFallbackValue(<LibraryItem>[]);
  }

  final AppPlatform platform;
  final binaries = MockBinaryService();
  final installer = MockBinaryInstaller();
  final storage = MockStorage();
  final ffmpeg = MockFfmpegRunner();
  final ytDlp = MockYtDlpBridge();
  final media = FakeMediaService();
  final files = MockFileSystemService();

  /// Every error the app reported.
  final log = MemoryLog();

  /// GitHub releases; offline by default, so no test reaches the network.
  final updates = MockAppUpdateService();

  /// The Android update notification; none by default.
  AndroidUpdateNotifier? notice;

  /// What the clipboard holds; a [StateError] is thrown when it is
  /// [clipboardError].
  String? clipboard;
  bool clipboardError = false;
  final pickedDirs = <String?>[];
  final pickerCalls = <String?>[];
  Completer<String?>? defaultDir;

  /// Shares from other apps; none by default.
  ShareLinkService? share;

  /// Makes the default folder and app version lookups fail.
  bool failLookups = false;

  List<Override> overrides(PrefsService prefs) => [
    appPlatformProvider.overrideWithValue(platform),
    prefsServiceProvider.overrideWithValue(prefs),
    appDirsProvider.overrideWithValue(
      AppDirs(support: Directory('/support'), temp: Directory('/tmp/ftube')),
    ),
    logServiceProvider.overrideWithValue(log),
    errorReporterProvider.overrideWithValue(ErrorReporter(log)),
    binaryServiceProvider.overrideWithValue(
      platform.isDesktop ? binaries : null,
    ),
    binaryInstallerProvider.overrideWithValue(
      platform.isDesktop ? installer : null,
    ),
    storagePermissionServiceProvider.overrideWithValue(
      platform.isDesktop ? null : storage,
    ),
    ffmpegRunnerProvider.overrideWithValue(ffmpeg),
    ytDlpBridgeProvider.overrideWithValue(platform.isDesktop ? null : ytDlp),
    shareLinkServiceProvider.overrideWithValue(share),
    defaultDownloadDirProvider.overrideWith((ref) async {
      if (failLookups) throw StateError('no downloads folder');
      return defaultDir?.future ?? '/home/me/Downloads/Ftube';
    }),
    appVersionProvider.overrideWith((ref) async {
      if (failLookups) throw StateError('no package info');
      return '0.1.0';
    }),
    appUpdateServiceProvider.overrideWithValue(updates),
    androidUpdateNoticeProvider.overrideWithValue(notice),
    mediaServiceProvider.overrideWithValue(media),
    fileSystemServiceProvider.overrideWithValue(files),
    clipboardReaderProvider.overrideWithValue(() async {
      if (clipboardError) throw StateError('no clipboard');
      return clipboard;
    }),
    directoryPickerProvider.overrideWithValue(({initialDirectory}) async {
      pickerCalls.add(initialDirectory);
      return pickedDirs.isEmpty ? null : pickedDirs.removeAt(0);
    }),
  ];

  Future<ProviderContainer> container([
    Map<String, Object> prefs = const {},
  ]) async =>
      ProviderContainer.test(overrides: overrides(await testPrefs(prefs)));
}

/// Wraps [child] in a localized, themed MaterialApp.
Widget localized(
  Widget child, {
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
}) => MaterialApp(
  theme: AppTheme.light(),
  darkTheme: AppTheme.dark(),
  themeMode: themeMode,
  locale: locale,
  supportedLocales: AppLocalizations.supportedLocales,
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  home: child,
);

/// Loads [PrefsService] again without resetting the mock values, as a new
/// app start would.
Future<PrefsService> reloadPrefs() => PrefsService.load();
