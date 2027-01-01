import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../data/services/error_reporter.dart';

/// Sends every error nobody caught to [errors]. They are still printed to
/// the console as before.
void installErrorHandlers(ErrorReporter errors) {
  final present = FlutterError.onError;
  FlutterError.onError = (details) {
    present?.call(details);
    errors.report(
      details.exception,
      details.stack,
      source: details.library ?? 'flutter',
      context: details.context?.toDescription(),
      // Silent errors are expected, such as a thumbnail that didn't load.
      uncaught: !details.silent,
    );
  };
  final dispatcher = PlatformDispatcher.instance;
  final handle = dispatcher.onError;
  dispatcher.onError = (error, stackTrace) {
    errors.report(error, stackTrace, source: 'async', uncaught: true);
    return handle?.call(error, stackTrace) ?? false;
  };
}

/// Reports providers that fail while building or loading.
final class ErrorObserver extends ProviderObserver {
  const ErrorObserver(this._errors);

  final ErrorReporter _errors;

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    // Comes from another provider, which was reported itself.
    if (error is ProviderException) return;
    final provider = context.provider;
    _errors.report(
      error,
      stackTrace,
      source: 'provider ${provider.name ?? provider}',
    );
  }
}
