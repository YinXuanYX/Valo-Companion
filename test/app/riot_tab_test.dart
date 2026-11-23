import 'package:flutter_test/flutter_test.dart';
import 'package:valo_companion/app/riot_tab.dart';
import 'package:valo_companion/auth/auth_controller.dart';
import 'package:valo_companion/riot/errors.dart';

void main() {
  test('each failure gets a sentence that says what to do', () {
    expect(describeError(const RiotRateLimited()), contains('limiting'));
    expect(describeError(const RiotNetworkError('connectionError')), contains('connection'));
    expect(describeError(const ReauthUnavailable('offline')), contains('connection'));
    expect(describeError(const SessionExpired()), contains('Sign in'));
    expect(describeError(const FormatException('bad')), contains('data format'));
    Object castFailure() {
      try {
        return (null as Object?)! as Map<String, dynamic>;
      } on Object catch (e) {
        return e;
      }
    }

    expect(describeError(castFailure()), contains('data format')); // a TypeError from a changed response
    expect(describeError(const RiotHttpError(500, '')), "Couldn't load this from Riot.");
  });
}
