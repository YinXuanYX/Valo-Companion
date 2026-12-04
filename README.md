# Valo Companion

A personal, read-only VALORANT companion for Android: daily shop with reset countdown, featured bundles, Night
Market and the Kingdom Credits accessory store, equipped loadout, owned skins, and the full catalog (skins with
search, rarity filters and preview videos, plus player cards, sprays and flex with owned filters). The Career tab
lists your matches with search and filters, opens each one on a scoreboard, a round-by-round view and a
performance breakdown, and shows your stats per queue and act. Everything runs on the phone; there is no server.

## How it talks to Riot

- Sign-in uses Riot's own login page in a WebView (password, MFA, Google). The app never sees a password.
- Session cookies stay in the WebView's cookie store. Only the account identity (PUUID, region, Riot ID) is
  saved; tokens live in memory and are refreshed through a hidden WebView.
- All Riot requests are reads. Failed requests are never retried in a loop (see `RiotClient`, `noRetry`).
- Every Riot response is cached on the phone. The shop refetches after Riot's own reset countdown and match
  history after 6 hours. Everything else (wallet, loadout, profile, owned items, prices) stays until you pull to
  refresh, and a refresh within 30 s of the last one is ignored.
- Match details are fetched once and kept. Opening Career fills in details for the newest 20 matches of a queue,
  1 request per second, and stops at the first error. Older matches load when you open them.
- Saved matches stay on the phone after you sign out, so matches Riot no longer lists (after about 30 days) stay
  available. Each account has its own archive, and **Settings > Clear match history** deletes it.
- **Daily background check** (Collection tab) is off by default. When on, it makes at most 1 shop request a day,
  a few minutes after the reset, saves the shop to your shop history, and can notify you about wishlist skins.
- Skin names, art and videos come from the community API valorant-api.com, cached on the phone.

## Build

Requirements: Flutter 3.50 (stable), Android SDK with NDK 28.2, JDK 17 or 21.

```sh
flutter pub get
bash tool/check.sh                      # analyze + all tests, non-zero exit on failure
flutter build apk --release --split-per-abi --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

Release signing reads `android/key.properties` (git-ignored), which points at a keystore outside the repo
(for example `~/.valo-keys/valo-release.jks`). **Back up both.** Without them the app can only be updated by
uninstalling it, which deletes its data. With no `key.properties`, release builds fall back to the debug key.

## Assets

`assets/fonts/` holds Bebas Neue and Barlow (SIL Open Font License, texts alongside). `assets/currency/` holds the VP,
RP and Kingdom Credits icons from valorant-api.com, bundled so the wallet draws without a network request.

## Diagnostics

`flutter build apk --release --dart-define=DIAG=true` adds reauth, request and scroll-frame logs
to the settings sheet and saves each Riot response to
`/sdcard/Android/data/dev.personal.valo_companion/files/diag/` for `adb pull`. Logcat is not used because the
test phone's ROM blocks it.

## Fixtures

Test fixtures are trimmed from real payloads and rebuilt with the scripts in `tool/`:

- `dart run tool/trim_catalog_fixtures.dart <dir with *.raw.json>` → `test/fixtures/valapi/`
- `dart run tool/trim_storefront_fixture.dart <storefront.json>` → `test/fixtures/riot/storefront.json`
- `dart run tool/trim_match_fixture.dart <in.json> <out.json> --me <puuid>` → `test/fixtures/riot/`, with every
  PUUID, party ID and match ID replaced

Loadout, owned-items and Night Market tests use synthetic payloads in the real shapes, so no personal inventory
is committed.
