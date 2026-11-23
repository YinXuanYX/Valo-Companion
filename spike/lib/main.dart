// P0 auth spike. Throwaway: proves WebView login, hidden reauth and one storefront call.
// Never logs tokens, cookie values or Riot ID. Log lines are prefixed "SPIKE:" for adb logcat.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// The app's cache dir on Android. Read over USB with
/// `adb exec-out run-as dev.personal.valo_spike cat cache/<name>` (profile build is debuggable).
Future<File> _out(String name) async => File('${Directory.systemTemp.path}/$name');

const _optIn = 'https://playvalorant.com/opt_in';
final _authorizeUrl = Uri.https('auth.riotgames.com', '/authorize', {
  'redirect_uri': _optIn,
  'client_id': 'play-valorant-web-prod',
  'response_type': 'token id_token',
  'nonce': '1',
  'scope': 'account openid',
});
const _platformB64 =
    'ew0KCSJwbGF0Zm9ybVR5cGUiOiAiUEMiLA0KCSJwbGF0Zm9ybU9TIjogIldpbmRvd3MiLA0KCSJwbGF0Zm9ybU9TVmVyc2lvbiI6ICIxMC4wLjE5MDQyLjEuMjU2LjY0Yml0IiwNCgkicGxhdGZvcm1DaGlwc2V0IjogIlVua25vd24iDQp9';
const _vp = '85ad13f7-3d1b-5128-9eb2-7cd8ee0b5741';

void main() => runApp(const MaterialApp(home: SpikeScreen()));

class Tokens {
  Tokens(this.access, this.id);
  final String access, id;
}

/// Returns tokens when [url] is the opt_in redirect carrying a fragment.
Tokens? parseRedirect(String url) {
  if (!url.startsWith('$_optIn#')) return null;
  final q = Uri.splitQueryString(Uri.parse(url).fragment);
  final a = q['access_token'], i = q['id_token'];
  return (a == null || i == null) ? null : Tokens(a, i);
}

class SpikeScreen extends StatefulWidget {
  const SpikeScreen({super.key});
  @override
  State<SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<SpikeScreen> {
  final _log = <String>[];
  final _dio = Dio(BaseOptions(
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
    validateStatus: (_) => true,
  ));
  final _sw = Stopwatch();
  Tokens? _tokens;
  WebViewController? _hidden;
  bool _hiddenDone = false;

  int _orbBlocked = 0;

  void log(String s) {
    // Chromium blocks some cross-origin subresources on Riot's login page; count them instead of flooding the log.
    if (s.contains('ERR_BLOCKED_BY_ORB')) {
      _orbBlocked++;
      return;
    }
    final line = '${DateTime.now().toIso8601String().substring(11, 23)} $s';
    debugPrint('SPIKE: $line');
    setState(() => _log.add(line));
    _out('spike-log.txt').then((f) => f.writeAsString('$line\n', mode: FileMode.append));
  }

  /// Runs a button action and logs any exception instead of letting it vanish.
  Future<void> _run(String name, Future<void> Function() fn) async {
    try {
      await fn();
    } on DioException catch (e) {
      log('$name FAILED: DioException ${e.type} host=${e.requestOptions.uri.host} '
          'path=${e.requestOptions.uri.path.split('/').take(4).join('/')}');
    } catch (e) {
      log('$name FAILED: ${e.runtimeType}: ${e.toString().split('\n').first}');
    }
  }

  /// Builds a controller whose every navigation callback reports the opt_in redirect,
  /// so the log shows which callback caught it.
  WebViewController _controller(String tag, void Function(Tokens, String via) onTokens,
      {void Function(String url)? onOther}) {
    var caught = false;
    void check(String? url, String via) {
      if (url == null || caught) return;
      final t = parseRedirect(url);
      if (t != null) {
        caught = true;
        onTokens(t, via);
      } else {
        onOther?.call(url);
      }
    }

    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (r) {
          check(r.url, '$tag/onNavigationRequest');
          return r.url.startsWith(_optIn) ? NavigationDecision.prevent : NavigationDecision.navigate;
        },
        onPageStarted: (u) => check(u, '$tag/onPageStarted'),
        onUrlChange: (c) => check(c.url, '$tag/onUrlChange'),
        onWebResourceError: (e) => log('$tag webview error ${e.errorCode} ${e.description}'),
      ));
  }

  Future<void> _signIn() async {
    _sw
      ..reset()
      ..start();
    log('sign-in: opening WebView');
    final tokens = await Navigator.of(context).push<Tokens>(MaterialPageRoute(
      builder: (ctx) {
        final c = _controller('login', (t, via) {
          log('login redirect caught via $via');
          Navigator.of(ctx).pop(t);
        }, onOther: (u) => log('login nav: ${_safe(u)}'));
        c.loadRequest(_authorizeUrl);
        return Scaffold(appBar: AppBar(title: const Text('Riot sign-in')), body: WebViewWidget(controller: c));
      },
    ));
    if (tokens == null) return log('sign-in cancelled');
    _tokens = tokens;
    log('tokens ok (access ${tokens.access.length} chars, id ${tokens.id.length} chars)');
    await _fetchStore();
    log('TIMING sign-in tap -> storefront JSON: ${_sw.elapsedMilliseconds} ms (includes typing)');
  }

  Future<void> _hiddenReauth({int attempt = 1}) async {
    _sw
      ..reset()
      ..start();
    log('hidden reauth: attempt $attempt');
    setState(() {
      _hiddenDone = false;
      _hidden = _controller('hidden', (t, via) {
        if (_hiddenDone) return;
        _hiddenDone = true;
        _tokens = t;
        log('hidden reauth OK via $via in ${_sw.elapsedMilliseconds} ms');
        setState(() => _hidden = null);
      }, onOther: (u) {
        if (u.contains('authenticate.riotgames.com') && !_hiddenDone) {
          _hiddenDone = true;
          log('hidden reauth landed on login page: session EXPIRED (${_safe(u)})');
          setState(() => _hidden = null);
        }
      });
    });
    await _hidden!.loadRequest(_authorizeUrl);
    Future.delayed(const Duration(seconds: 15), () {
      if (!_hiddenDone && mounted) {
        _hiddenDone = true;
        log('hidden reauth TIMEOUT after 15 s');
        setState(() => _hidden = null);
      }
    });
  }

  Future<void> _fetchStore() async {
    final t = _tokens;
    if (t == null) return log('no tokens: sign in or reauth first');
    final bearer = {'Authorization': 'Bearer ${t.access}'};

    final ent = await _dio.post('https://entitlements.auth.riotgames.com/api/token/v1',
        data: {}, options: Options(headers: bearer, contentType: 'application/json'));
    log('entitlements: ${ent.statusCode}');
    final entToken = (ent.data is Map) ? (ent.data['entitlements_token'] as String?) : null;

    final ui = await _dio.get('https://auth.riotgames.com/userinfo', options: Options(headers: bearer));
    final puuid = (ui.data is Map) ? (ui.data['sub'] as String?) : null;
    log('userinfo: ${ui.statusCode}, puuid ${puuid == null ? "MISSING" : "ok"}');

    final geo = await _dio.put('https://riot-geo.pas.si.riotgames.com/pas/v1/product/valorant',
        data: {'id_token': t.id}, options: Options(headers: bearer, contentType: 'application/json'));
    final live = (geo.data is Map) ? (geo.data['affinities']?['live'] as String?) : null;
    final shard = (live == 'latam' || live == 'br') ? 'na' : live;
    log('riot-geo: ${geo.statusCode}, live=$live -> shard=$shard');

    final ver = await _dio.get('https://valorant-api.com/v1/version');
    final clientVersion = ver.data['data']['riotClientVersion'] as String;
    log('client version: $clientVersion');

    if (entToken == null || puuid == null || shard == null) return log('ABORT: missing entitlements/puuid/shard');
    final sw = Stopwatch()..start();
    final sf = await _dio.post('https://pd.$shard.a.pvp.net/store/v3/storefront/$puuid',
        data: {},
        options: Options(contentType: 'application/json', headers: {
          ...bearer,
          'X-Riot-Entitlements-JWT': entToken,
          'X-Riot-ClientPlatform': _platformB64,
          'X-Riot-ClientVersion': clientVersion,
        }));
    log('storefront v3: ${sf.statusCode} in ${sw.elapsedMilliseconds} ms');
    if (sf.statusCode != 200 || sf.data is! Map) return log('storefront body: ${_short(sf.data)}');

    final data = sf.data as Map;
    // The storefront body holds offer ids and prices only (no tokens); keep it as a real fixture for P4-P6.
    await (await _out('storefront.json')).writeAsString(const JsonEncoder.withIndent(' ').convert(data));
    log('storefront.json saved');
    log('storefront top-level keys: ${data.keys.join(", ")}');
    final panel = data['SkinsPanelLayout'] as Map;
    log('reset in ${panel['SingleItemOffersRemainingDurationInSeconds']} s');
    final offers = (panel['SingleItemStoreOffers'] as List).cast<Map>();
    log('offer count: ${offers.length}');
    for (final o in offers) {
      final id = o['OfferID'] as String;
      final lsw = Stopwatch()..start();
      String name;
      try {
        final lvl = await _dio.get('https://valorant-api.com/v1/weapons/skinlevels/$id');
        name = lvl.statusCode == 200 ? '${lvl.data['data']['displayName']}' : 'UNRESOLVED (${lvl.statusCode})';
      } on DioException catch (e) {
        name = 'LOOKUP FAILED (${e.type})';
      }
      log('offer $id -> $name, ${o['Cost']?[_vp]} VP, IsDirectPurchase=${o['IsDirectPurchase']} '
          '[lookup ${lsw.elapsedMilliseconds} ms]');
    }
    final fb = data['FeaturedBundle'] as Map?;
    log('FeaturedBundle.Bundles: ${(fb?['Bundles'] as List?)?.length}, keys of first: '
        '${((fb?['Bundles'] as List?)?.firstOrNull as Map?)?.keys.join(", ")}');
    log('BonusStore present: ${data['BonusStore'] != null}');
  }

  /// Fallback probe: can we read Riot cookies (incl. HttpOnly ssid) and do reauth over dio?
  Future<void> _probeFallback() async {
    final cookies = await WebViewCookieManager().getCookies(domain: Uri.parse('https://auth.riotgames.com'));
    log('cookie names for auth.riotgames.com: ${cookies.map((c) => c.name).join(", ")}');
    log('ssid (HttpOnly) readable: ${cookies.any((c) => c.name == 'ssid')}');
    final header = cookies.map((c) => '${c.name}=${c.value}').join('; ');
    final r = await _dio.getUri(_authorizeUrl,
        options: Options(followRedirects: false, headers: {'Cookie': header}));
    final loc = r.headers.value('location');
    final hasToken = loc != null && loc.contains('#access_token=');
    log('dio no-redirect reauth: ${r.statusCode}, Location -> ${loc == null ? "none" : _safe(loc)}, '
        'fragment has access_token: $hasToken');
  }

  Future<void> _clearCookies() async {
    final ok = await WebViewCookieManager().clearCookies();
    _tokens = null;
    log('cookies cleared: $ok (tokens dropped)');
  }

  /// Strips query and fragment so nothing secret reaches the log.
  String _safe(String url) {
    final u = Uri.tryParse(url);
    return u == null ? '?' : '${u.scheme}://${u.host}${u.path}';
  }

  String _short(Object? o) {
    final s = o is String ? o : jsonEncode(o);
    return s.length > 300 ? '${s.substring(0, 300)}…' : s;
  }

  @override
  Widget build(BuildContext context) {
    final buttons = <(String, Future<void> Function())>[
      ('Sign in', _signIn),
      ('Hidden reauth', _hiddenReauth),
      ('Fetch store', _fetchStore),
      ('Probe fallback', _probeFallback),
      ('Clear cookies', _clearCookies),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('P0 auth spike'), actions: [
        IconButton(
          icon: const Icon(Icons.copy),
          onPressed: () => Clipboard.setData(ClipboardData(text: _log.join('\n'))),
        ),
      ]),
      body: Stack(children: [
        Column(children: [
          Wrap(spacing: 8, children: [
            for (final (label, fn) in buttons)
              ElevatedButton(onPressed: () => _run(label, fn), child: Text(label)),
          ]),
          Expanded(
            child: ListView(padding: const EdgeInsets.all(8), children: [
              Text('newest first · ORB-blocked subresources: $_orbBlocked',
                  style: const TextStyle(fontWeight: FontWeight.bold)),
              for (final l in _log.reversed) Text(l, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
            ]),
          ),
        ]),
        if (_hidden != null)
          Positioned(left: 0, top: 0, width: 1, height: 1, child: WebViewWidget(controller: _hidden!)),
      ]),
    );
  }
}
