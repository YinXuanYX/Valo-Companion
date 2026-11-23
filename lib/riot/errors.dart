/// Why a request to Riot's pd servers failed, after the client's own single retries.
/// Auth failures surface as `SessionExpired` / `ReauthUnavailable` from the auth controller.
sealed class RiotError implements Exception {
  const RiotError();
}

/// 429. Riot is throttling us; never retried (anti-lock rule).
final class RiotRateLimited extends RiotError {
  const RiotRateLimited();
  @override
  String toString() => 'RiotRateLimited';
}

/// 403. Never retried.
final class RiotForbidden extends RiotError {
  const RiotForbidden();
  @override
  String toString() => 'RiotForbidden';
}

/// 401 even after one forced token refresh.
final class RiotUnauthorized extends RiotError {
  const RiotUnauthorized();
  @override
  String toString() => 'RiotUnauthorized';
}

/// Any other non-2xx status.
final class RiotHttpError extends RiotError {
  const RiotHttpError(this.status, this.body);
  final int status;
  final String body;
  @override
  String toString() => 'RiotHttpError($status)';
}

/// No response at all: offline, DNS, timeout.
final class RiotNetworkError extends RiotError {
  const RiotNetworkError(this.reason);
  final String reason;
  @override
  String toString() => 'RiotNetworkError($reason)';
}
