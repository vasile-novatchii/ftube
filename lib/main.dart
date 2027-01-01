import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'config/error_handlers.dart';
import 'config/licenses.dart';
import 'config/providers.dart';
import 'data/services/android/share_link_service.dart';
import 'data/services/binaries/binary_catalog.dart';
import 'data/services/error_reporter.dart';
import 'data/services/log_service.dart';
import 'data/services/prefs_service.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // First, so errors in the rest of the startup are logged too.
  final dirs = await AppDirs.resolve();
  final log = LogService(dirs.logs);
  final errors = ErrorReporter(log);
  installErrorHandlers(errors);
  registerThirdPartyLicenses();
  final platform = AppPlatform.current;
  final prefs = await PrefsService.load();
  final catalog = platform.isDesktop
      ? BinaryCatalog.parse(
          await rootBundle.loadString('assets/binaries/catalog.json'),
        )
      : null;
  // Taken before the first frame, so a share that started the app opens
  // the popup without showing the app first (spec-v0.4-share).
  final share = platform.isDesktop ? null : ShareLinkService();
  await share?.start();
  runApp(
    ProviderScope(
      observers: [ErrorObserver(errors)],
      overrides: [
        prefsServiceProvider.overrideWithValue(prefs),
        appDirsProvider.overrideWithValue(dirs),
        logServiceProvider.overrideWithValue(log),
        errorReporterProvider.overrideWithValue(errors),
        if (catalog != null) binaryCatalogProvider.overrideWithValue(catalog),
        if (share != null) shareLinkServiceProvider.overrideWithValue(share),
      ],
      child: const FtubeApp(),
    ),
  );
}
