<div align="center">

# Valo Companion

**Your VALORANT store, career and collection, in your pocket.**

A personal, read-only companion app for Android. It talks to Riot directly from your phone, with no backend server and no password ever entered into the app.

[![Download](https://img.shields.io/github/v/release/YinXuanYX/Valo-Companion?label=download&color=ff4655&style=for-the-badge)](https://github.com/YinXuanYX/Valo-Companion/releases/latest)
![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)
![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)

<br>

<img src="screenshots/shop.png" width="260" alt="Daily shop">&nbsp;&nbsp;
<img src="screenshots/night-market-reveal.gif" width="260" alt="Night Market reveal">&nbsp;&nbsp;
<img src="screenshots/career.png" width="260" alt="Match history">

</div>

<br>

## Shop

Check today's four offers with a live countdown to the reset, featured bundles, and the Kingdom Credits accessory store. Wishlist skins are flagged the moment they show up.

<div align="center">
<img src="screenshots/shop.png" width="240" alt="Daily offers">&nbsp;&nbsp;
<img src="screenshots/night-market.png" width="240" alt="Night Market in the shop tab">
</div>

## Night Market reveal

When the Night Market is on, it opens as its own event. The cards are dealt face down onto a night sky. Tap one and it charges up in its rarity colour, flips and bursts open, and its discount slams onto the card. Exclusive and wishlist pulls get the stage to themselves: the other cards dim, the screen flashes and shakes, and the card keeps a halo once it's open.

**Reveal all** opens the cards from the quietest to the rarest and pauses before the best one. A tally then adds up what the whole market saves you. Tap the savings strip in the shop at any time to watch the reveal again.

<div align="center">
<img src="screenshots/reveal-sealed.png" width="200" alt="Sealed cards">&nbsp;
<img src="screenshots/reveal-burst.png" width="200" alt="A card bursting open">&nbsp;
<img src="screenshots/reveal-finale.png" width="200" alt="The finale card charging">&nbsp;
<img src="screenshots/reveal-tally.png" width="200" alt="Savings tally">
</div>

## Career

Browse your match history by queue and act, then filter by outcome, map or agent, or search. Open any match for the scoreboard, round-by-round economy and kill feed, and weapon and duel breakdowns.

<div align="center">
<img src="screenshots/career.png" width="240" alt="Match history">&nbsp;&nbsp;
<img src="screenshots/match.png" width="240" alt="Match scoreboard">
</div>

## Loadout and profile

See your equipped skins, buddies, player card and title. Tap your avatar for your rank, peak rank, act history, account level, stats and wallet.

<div align="center">
<img src="screenshots/loadout.png" width="240" alt="Loadout">&nbsp;&nbsp;
<img src="screenshots/profile.png" width="240" alt="Profile and rank">
</div>

## Catalog

Search every weapon skin, player card, spray and flex item, even offline. Filter by weapon and rarity, see what you own, and open a skin for its variants, upgrade levels and preview videos.

<div align="center">
<img src="screenshots/catalog.png" width="240" alt="Skin catalog">&nbsp;&nbsp;
<img src="screenshots/skin.png" width="240" alt="Skin details">
</div>

## Collection

Track the value of your skin collection, keep a wishlist, and look back at every shop you've had since you installed the app. An optional daily background check fetches your shop after the reset and notifies you when a wishlist skin is in it.

## Install

1. Download the latest **arm64** APK from [Releases](https://github.com/YinXuanYX/Valo-Companion/releases/latest). Pick **universal** for older or unusual phones.
2. Open it on your phone. Android may ask you to allow installs from unknown sources the first time.
3. Sign in with Riot. The login page is Riot's own, so the app never sees your password.

## Privacy and Riot requests

- **Sign-in and tokens.** Login opens Riot's own WebView page. Session cookies stay in the Android WebView cookie store. Only your PUUID, region and Riot ID are saved to disk, and short-lived tokens refresh in memory through a hidden WebView.
- **Read-only.** Every request to Riot is a read. `RiotClient` and `noRetry` in `ProviderScope` never loop on failed requests.
- **Caching and cooldowns.** Every Riot response is cached on disk. The shop refetches after Riot's reset countdown, match history after 6 hours, and manual refreshes wait 30 seconds between requests.
- **Shop ownership.** The shop reads your cached owned skins (and owned accessories once a featured bundle includes them, fetched once and cached) to mark items you already own. Pulling down on **Shop** also refreshes entitlements; the Kingdom Credits store reuses already-loaded accessory ownership without making extra requests of its own.
- **Match archive.** Match details are fetched once and stored per account on your phone, so matches older than Riot's 30-day list stay available. Opening **Career** backfills details for the newest 20 matches per queue at 1 request per second and stops on the first error. Delete the archive from **Settings > Clear match history**.
- **Daily background check.** Off by default. When enabled on the **Collection** tab, `ShopCheckJob` wakes once a day after the shop reset, fetches the shop if it isn't cached yet, updates shop history, and posts a local notification for wishlist hits.
- **Catalog assets.** Skin names, art and videos come from `valorant-api.com` and stay cached on disk. Under **Settings > Data & offline storage**, you can opt in to pre-downloading the core image pack (~103 MB, or +106 MB with skin variants) on Wi-Fi with automatic patch deltas. Skin preview videos (~43 MB each) warn before playing on mobile data and cache up to 250 MB locally so replays use no extra data, and the 7-day same-patch catalog check waits for Wi-Fi unless you pull to refresh.

<sub>Screenshots are from a real account with the Riot ID replaced by "PLAYER #TAG".</sub>

## Development

<details>
<summary><b>Build from source</b></summary>

<br>

Requires Flutter 3.50 on the `stable` channel, the Android SDK with NDK 28.2, and JDK 17 or 21. On Windows, run `tool/check.sh` from Git Bash.

```sh
flutter pub get
bash tool/check.sh
flutter build apk --release --split-per-abi --target-platform android-arm64
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

</details>

<details>
<summary><b>Release signing</b></summary>

<br>

Release builds read `android/key.properties`, which is git-ignored and points to an external keystore such as `~/.valo-keys/valo-release.jks`. Back up both files. If you lose the signing key, Android rejects in-place APK upgrades and requires an uninstall that deletes local app data. When `android/key.properties` is missing, release builds fall back to the debug key.

</details>

<details>
<summary><b>Diagnostics</b></summary>

<br>

Build with `--dart-define=DIAG=true` to add reauth, request and scroll-frame logs to the settings sheet and write Riot payloads to `/sdcard/Android/data/dev.personal.valo_companion/files/diag/` for `adb pull`.

</details>

<details>
<summary><b>Night Market animation frames</b></summary>

<br>

`flutter test tool/night_market_frames_test.dart` renders the reveal frame by frame to `build/night_market_frames/` with the app's real fonts, for reviewing the motion without a phone. Add `NM_SEQUENCE=1` to also write a dense frame sequence for stitching into a clip.

</details>

<details>
<summary><b>Test fixtures</b></summary>

<br>

Fixtures in `test/fixtures/` are trimmed from captured payloads using the scripts in `tool/`:

1. `dart run tool/trim_catalog_fixtures.dart <raw-dir>` rebuilds `test/fixtures/valapi/`.
2. `dart run tool/trim_storefront_fixture.dart <storefront.json>` rebuilds `test/fixtures/riot/storefront.json`.
3. `dart run tool/trim_match_fixture.dart <in.json> <out.json> --me <puuid>` builds anonymized match fixtures with PUUIDs, party IDs, match IDs and player names stripped.

Loadout, owned-items and Night Market tests use synthetic payloads in the real response shapes.

</details>

## Credits

`assets/fonts/` bundles Bebas Neue and Barlow under the SIL Open Font License. `assets/currency/` bundles the VP, RP and Kingdom Credits icons from `valorant-api.com`.

Valo Companion isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games and all associated properties are trademarks or registered trademarks of Riot Games, Inc.
