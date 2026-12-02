import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'app/shell.dart';
import 'app/theme.dart';
import 'auth/auth_controller.dart';
import 'auth/hidden_reauth.dart';
import 'collection/background.dart';
import 'common/providers.dart';
import 'platform.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  initPlatformHandlers();
  final reauth = HiddenReauth();
  runApp(appScope(
    overrides: [
      ...deviceOverrides(await filesDir(), newDio()),
      reauthProvider.overrideWithValue(reauth.run),
      clearCookiesProvider.overrideWithValue(() => WebViewCookieManager().clearCookies()),
    ],
    child: ValoApp(reauth: reauth),
  ));
}

/// The app's one ProviderScope, shared with widget tests so its settings are tested too.
ProviderScope appScope({required List<Override> overrides, required Widget child}) =>
    ProviderScope(retry: noRetry, overrides: overrides, child: child);

class ValoApp extends StatelessWidget {
  const ValoApp({super.key, this.reauth});

  /// Null in widget tests, which never run a real WebView.
  final HiddenReauth? reauth;

  @override
  Widget build(BuildContext context) {
    final reauth = this.reauth;
    return MaterialApp(
      title: 'Valo Companion',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      builder: reauth == null ? null : (context, child) => HiddenReauthHost(reauth: reauth, child: child!),
      home: const Shell(),
    );
  }
}
