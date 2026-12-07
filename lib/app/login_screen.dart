import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../auth/riot_auth.dart';

/// Opens Riot's own login page. Riot handles the password, captcha, MFA and Google sign-in;
/// the app only catches the opt_in redirect and never sees a password.
Future<void> signIn(BuildContext context, WidgetRef ref) async {
  final tokens = await Navigator.of(context).push<RiotTokens>(MaterialPageRoute(builder: (_) => const _LoginPage()));
  if (tokens == null || !context.mounted) return;
  try {
    await ref.read(authProvider.notifier).completeLogin(tokens);
  } on Object {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Signed in, but couldn't load your account. Check your connection and try again.")),
      );
    }
  }
}

class _LoginPage extends StatefulWidget {
  const _LoginPage();

  @override
  State<_LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<_LoginPage> {
  late final WebViewController _controller;
  bool _caught = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    void check(String? url) {
      final tokens = url == null ? null : parseRedirect(url);
      if (tokens == null || _caught || !mounted) return;
      _caught = true;
      Navigator.of(context).pop(tokens);
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (r) {
          check(r.url);
          return r.url.startsWith(optInUrl) ? NavigationDecision.prevent : NavigationDecision.navigate;
        },
        onPageStarted: check,
        onUrlChange: (c) => check(c.url),
        onPageFinished: (_) => mounted ? setState(() => _loading = false) : null,
      ))
      ..loadRequest(authorizeUrl);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sign in with Riot'),
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator()) : null,
      ),
      body: WebViewWidget(controller: _controller),
    );
  }
}
