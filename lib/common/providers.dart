import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's private files dir. Overridden in `main` (and tests).
final filesDirProvider = Provider<String>((ref) => throw UnimplementedError('override in main'));

/// Riverpod 3 retries failed providers by default (200 ms doubling to 6.4 s, forever). Against Riot that is a
/// retry storm, including on 429s, which the PRD forbids. The app's own single retries live in RiotClient and
/// AuthController, so Riverpod must never retry.
Duration? noRetry(int retryCount, Object error) => null;
