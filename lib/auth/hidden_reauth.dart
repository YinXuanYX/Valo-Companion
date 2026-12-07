import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../common/diag_log.dart';
import 'model.dart';
import 'riot_auth.dart';

/// Runs Riot's cookie reauth in an invisible WebView: load the authorize URL with the WebView's saved cookies
/// and catch the opt_in redirect (proved in P0 at 129-384 ms). Concurrent callers share one attempt.
class HiddenReauth extends ChangeNotifier {
  Completer<ReauthOutcome>? _pending;
  WebViewController? controller;

  Future<ReauthOutcome> run({Duration timeout = const Duration(seconds: 15)}) {
    final existing = _pending;
    if (existing != null) return existing.future;
    final done = _pending = Completer<ReauthOutcome>();
    final sw = Stopwatch()..start();
    diag('reauth: start');

    late final Timer timer;

    void finish(ReauthOutcome outcome) {
      if (done.isCompleted) return;
      timer.cancel();
      diag('reauth: ${outcome.runtimeType} after ${sw.elapsedMilliseconds} ms');
      done.complete(outcome);
      _pending = null;
      controller = null;
      notifyListeners();
    }

    void check(String? url) {
      if (url == null) return;
      diag('reauth: nav ${safeUrl(url)} @${sw.elapsedMilliseconds}');
      final tokens = parseRedirect(url);
      if (tokens != null) return finish(Reauthed(tokens));
      if (isLoginPage(url)) finish(const LoginRequired());
    }

    controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (r) {
          check(r.url);
          return r.url.startsWith(optInUrl) ? NavigationDecision.prevent : NavigationDecision.navigate;
        },
        onPageStarted: check,
        onUrlChange: (c) => check(c.url),
        onWebResourceError: (e) {
          // Subresource errors (e.g. ERR_BLOCKED_BY_ORB on Riot's pages) are noise; only the main frame counts.
          if (e.isForMainFrame ?? false) finish(ReauthFailed('${e.errorCode} ${e.description}'));
        },
      ))
      ..loadRequest(authorizeUrl);
    notifyListeners();
    timer = Timer(timeout, () => finish(const ReauthFailed('timed out')));
    return done.future;
  }
}

/// Keeps the reauth WebView in the widget tree (1x1, invisible) only while an attempt is running.
class HiddenReauthHost extends StatelessWidget {
  const HiddenReauthHost({super.key, required this.reauth, required this.child});

  final HiddenReauth reauth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      child,
      ListenableBuilder(
        listenable: reauth,
        builder: (_, _) {
          final c = reauth.controller;
          if (c == null) return const SizedBox.shrink();
          return Positioned(left: 0, top: 0, width: 1, height: 1, child: WebViewWidget(controller: c));
        },
      ),
    ]);
  }
}
