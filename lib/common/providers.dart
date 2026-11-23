import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The app's private files dir. Overridden in `main` (and tests).
final filesDirProvider = Provider<String>((ref) => throw UnimplementedError('override in main'));
