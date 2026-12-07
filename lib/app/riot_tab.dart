import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../auth/auth_controller.dart';
import '../auth/model.dart';
import '../riot/cached_resource.dart';
import '../riot/errors.dart';
import 'diag.dart';
import 'login_screen.dart';
import 'theme.dart';
import 'ui.dart';

/// A user-facing sentence for anything a Riot request chain can throw.
String describeError(Object e) => switch (e) {
      RiotRateLimited() => 'Riot is limiting requests right now. Try again in a few minutes.',
      RiotNetworkError() || ReauthUnavailable() => "Couldn't reach Riot. Check your connection.",
      SessionExpired() || RiotUnauthorized() => 'Your Riot session expired. Sign in again.',
      RiotForbidden() => 'Riot refused the request.',
      // A parse failure means Riot changed a response shape (as with storefront v2 and loadout v2).
      TypeError() || FormatException() => 'Riot changed its data format. The app needs an update.',
      _ => "Couldn't load this from Riot.",
    };

/// Shows a sign-in prompt unless signed in. [what] completes "Sign in to see your ...".
class SignInGate extends ConsumerWidget {
  const SignInGate({super.key, required this.what, required this.child, this.icon = Icons.lock_outline});
  final String what;
  final Widget child;
  final IconData icon;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (title, message, button) = switch (ref.watch(authProvider)) {
      SignedOut() => ('Sign in', 'Sign in to see your $what.', 'SIGN IN WITH RIOT'),
      Expired() => ('Session expired', 'Your Riot session expired.', 'SIGN IN AGAIN'),
      SignedIn() => (null, null, null),
    };
    if (title == null) return child;
    return EmptyState(
      icon: icon,
      title: title,
      message: message,
      action: FilledButton(onPressed: () => signIn(context, ref), child: Text(button!)),
    );
  }
}

/// Pull-to-refresh for a [CachedResource]: respects its cooldown and keeps the current data on failure.
Future<void> refreshResource(BuildContext context, CachedResource<Object> resource, {Future<void> Function()? then}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final wait = await resource.refresh();
    if (!context.mounted) return;
    if (wait != null) {
      messenger.showSnackBar(SnackBar(content: Text('Just refreshed. Try again in ${wait.inSeconds + 1} s.')));
      return;
    }
    await then?.call();
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text(describeError(e))));
  }
}

/// The loading / error / data switch every Riot-backed tab shares, inside a pull-to-refresh.
class ResourceView<T> extends StatelessWidget {
  const ResourceView({super.key, required this.value, required this.onRefresh, required this.builder});
  final AsyncValue<T?> value;
  final Future<void> Function() onRefresh;
  final Widget Function(T data) builder;

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      color: Palette.red,
      backgroundColor: Palette.panelHigh,
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOut,
        child: switch (value) {
          AsyncData(value: final data?) => KeyedSubtree(key: const ValueKey('data'), child: builder(data)),
          AsyncError(:final error) => ListView(key: const ValueKey('error'), children: [
              const SizedBox(height: 120),
              EmptyState(
                icon: Icons.wifi_tethering_error,
                title: 'Something went wrong',
                message: '${describeError(error)}\nPull down to try again.',
              ),
              if (diagEnabled)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text('$error'.split('\n').take(3).join('\n'), style: Theme.of(context).textTheme.bodySmall),
                ),
            ]),
          _ => const Center(key: ValueKey('loading'), child: CircularProgressIndicator(strokeWidth: 3)),
        },
      ),
    );
  }
}
