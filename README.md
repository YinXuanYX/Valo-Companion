# Valo Companion

Valo Companion is a personal, read-only VALORANT companion app for Android. Everything runs on your phone without a backend server.

## Features

- **Shop.** View daily offers with a live reset countdown, flip-to-reveal cards, featured bundles, Night Market offers, and the Kingdom Credits accessory store.
- **Career.** Browse match history by queue and time range with text search and outcome, map, or agent filters. Open any match for the scoreboard, round-by-round economy and kill feed, and weapon or duel breakdowns.
- **Loadout.** Inspect your equipped weapon skins, buddies, player card, and player title.
- **Collection.** Track your collection value in VP, manage a skin wishlist, view locally saved shop history, and enable an optional daily background check for wishlist notifications.
- **Catalog.** Browse all weapon skins, player cards, sprays, and flex items offline with search, weapon and rarity filters, owned badges, level and chroma details, and preview videos.
- **Profile and wallet.** Tap your avatar in the top bar for your rank, act history, account level, and VP, RP, and Kingdom Credits balances.

## Install

Download the latest `arm64` APK from [GitHub Releases](https://github.com/YinXuanYX/Valo-Companion/releases) and install it on your Android phone. Android may ask you to allow installs from unknown sources on the first install.

## How Riot requests work

- **Sign-in and tokens.** Login opens Riot's own WebView page, so the app never sees your password. Session cookies stay in the Android WebView cookie store, only your PUUID, region, and Riot ID are saved to disk, and short-lived tokens refresh in memory through a hidden WebView.
- **Read-only requests.** All requests to Riot are reads. `RiotClient` and `noRetry` in `ProviderScope` never loop on failed requests.
- **Caching and cooldowns.** Every Riot response is cached on disk. The shop refetches after Riot's reset countdown, match history refetches after 6 hours, and manual refreshes wait 30 seconds between requests.
- **Match archive.** Match details are fetched once and stored per account on your phone, so matches older than Riot's 30-day list stay available across sign-outs. When you open **Career**, the app backfills details for the newest 20 matches per queue at 1 request per second and stops on the first error. Delete the archive anytime from **Settings > Clear match history**.
- **Daily background check.** Off by default on the **Collection** tab. When enabled, `ShopCheckJob` wakes once per day after the shop reset, fetches the shop if the app has not cached it yet, updates shop history, and posts a local notification for wishlist hits.
- **Catalog assets.** Skin names, art, and videos come from `valorant-api.com` and stay cached offline on disk.

## Build from source

Requirements are Flutter 3.50 on the `stable` channel, Android SDK with NDK 28.2, and JDK 17 or 21. On Windows, run `tool/check.sh` from Git Bash.

```sh
flutter pub get
bash tool/check.sh
flutter build apk --release --split-per-abi --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

## Release signing

Release builds read `android/key.properties`, which is git-ignored and points to an external keystore such as `~/.valo-keys/valo-release.jks`. Back up both files. If you lose the signing key, Android rejects in-place APK upgrades and requires an uninstall that deletes local app data. When `android/key.properties` is missing, release builds fall back to the debug key.

## Assets

`assets/fonts/` bundles Bebas Neue and Barlow under the SIL Open Font License. `assets/currency/` bundles VP, RP, and Kingdom Credits icons from `valorant-api.com`.

## Diagnostics

Build with `--dart-define=DIAG=true` to add reauth, request, and scroll-frame logs to the settings sheet and write Riot payloads to `/sdcard/Android/data/dev.personal.valo_companion/files/diag/` for `adb pull`.

## Test fixtures

Fixtures in `test/fixtures/` are trimmed from captured payloads using the scripts in `tool/`:

1. Run `dart run tool/trim_catalog_fixtures.dart <raw-dir>` to rebuild `test/fixtures/valapi/`.
2. Run `dart run tool/trim_storefront_fixture.dart <storefront.json>` to rebuild `test/fixtures/riot/storefront.json`.
3. Run `dart run tool/trim_match_fixture.dart <in.json> <out.json> --me <puuid>` to build anonymized match fixtures with PUUIDs, party IDs, match IDs, and player names stripped.

Loadout, owned-items, and Night Market tests use synthetic payloads in the real response shapes.
