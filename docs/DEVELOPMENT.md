# Development guide

## Toolchain
- Flutter **3.47.9** / Dart **3.13.7** (pinned; required by pdfrx later). Install from https://docs.flutter.dev/get-started/install.
- **Windows:** enable *Developer Mode* (symlinks) — needed once the PDF engine is added (Phase 4).
- PostgreSQL client + server 16 for the database tests (`psql` on PATH).
- Platform SDKs as usual: Xcode (iOS/macOS), Android SDK, Visual Studio (Windows desktop).

## Layout
```
lib/            app (features, data, design_system, app shell)
packages/sync_engine/   pure-Dart sync primitives + tests + tool/differential.dart (the tracker_engine package was removed)
supabase/       migrations/ and tests/ (SQL)
drift_schemas/  committed snapshot of every released local DB schema
test/           app tests (data, features, app)
spikes/         Phase 0 throwaway experiments (see spikes/RESULTS.md)
docs/ design/ architecture/
```

## Everyday commands
```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # after editing Drift tables
flutter analyze && flutter test                            # app
(cd packages/sync_engine && dart analyze && dart test)     # sync engine
```

## Database / server tests
Needs a throwaway Postgres 16 (not a Supabase project):
```bash
export PGHOST=localhost PGPORT=5432 PGUSER=postgres PGPASSWORD=...
supabase/tests/run.sh                                         # RLS + apply_changes assertions
(cd packages/sync_engine && dart run tool/differential.dart 300)   # Dart reference == Postgres
```
`supabase/tests/00_stub_auth.sql` emulates `auth.uid()`/roles **for tests only**.

## Running the app
```bash
flutter run -d <device>                       # local-only mode (no cloud)
flutter run -d <device> \
  --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
  --dart-define=SUPABASE_PUBLISHABLE_KEY=<publishable/anon key>
```
Apply `supabase/migrations/*.sql` to the project first. Never ship a service-role key.

## Changing the local schema
1. Edit tables in `lib/data/local/app_database.dart`, bump `schemaVersion`.
2. `dart run drift_dev schema dump lib/data/local/app_database.dart drift_schemas/`
3. `dart run drift_dev schema generate drift_schemas/ test/generated_migrations/`
4. Add the upgrade step in `migration.onUpgrade` and a `from N to M` test with seeded data.

## Changing the sync rules
The rule exists in **three** places that must agree: `packages/sync_engine/lib/src/resolve.dart`, the SQL in `supabase/migrations/*_sync_core.sql`, and (client apply) `lib/data/sync/synced_store.dart`. Change them together; `tool/differential.dart` and `supabase/tests` fail if the first two diverge.

## Adding a synced table
Add it to `lib/data/sync/synced_tables.dart` (field → column allow-list; `tasks` is the example) and to the `allowed_tbl` array in `apply_changes` (new migration), then write through `SyncedStore.setFields`. Never write synced columns directly.

## Secrets
Only the Supabase URL and publishable key are compiled into the app. Database encryption key lives in the OS secure store (`DatabaseKeyService`). Do not commit `.env` files or service-role keys.

## Testing rule: go through the real shell
Widget tests that pump a screen inside a bare `MaterialApp` can hide navigation bugs (e.g. `Navigator.pop(outerContext)` in a dialog works there but pops the *page* inside the app's nested shell navigator → blank screen). Every dialog/sheet must pop with **its own** `dialogContext`, and each user flow needs at least one test that starts from `TestEnv.app` (the real router + shell) — see `test/app/phone_layout_test.dart`.


## Cloud sync (Supabase)
1. In the Supabase dashboard → SQL Editor, run each file in `supabase/migrations/` once, oldest first: `20261106000000_sync_core.sql` (creates the sync tables, row-level security and `apply_changes`), then `…07_cloud_books`, `…08_sync_more_tables`, `…09_sync_marks` and `…10_sync_prefs` (each later one only widens what syncs). If `sync_prefs` has not run yet, Quran and prayer settings simply wait on the phone (tried again once a day) while everything else syncs.
2. Auth → Providers → Email: enabled. For a personal app, turn **Confirm email** off (otherwise sign-up needs a link that opens in a browser).
3. Build with the project URL and the *publishable* key (never the secret/service-role key):
   `flutter build apk --release --dart-define=SUPABASE_URL=https://<ref>.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=<key>`
   Without these the app runs local-only. The key is deliberately not committed.
4. Rules in the app: sync runs only when signed in; the first account to sync owns the device database, and a different account is refused rather than mixed in; "Local only" is remembered across restarts and can be left from Settings → Account → Sign in to sync.


## Android release APK (signing)
The repository is public, so the release signing key is **never committed**. The owner keeps `auraaq-release.jks` + `key.properties` privately; every APK must be signed with that same key, or it will not install over the previous one.
1. Put both files in a folder **outside** the repo (e.g. `~/auraaq-signing/`). `key.properties` holds `storePassword`, `keyPassword`, `keyAlias=auraaq`, `storeFile=auraaq-release.jks` (relative to the properties file). The current key was made on the owner's device on 24 December 2026; its backup is `auraaq-key-backup.txt` (base64 of the key file, then key.properties).
2. Bump the build number in `pubspec.yaml` (`version: 1.0.0+N`); Android refuses to install a lower number over a higher one.
3. Build one arm64 APK (no `--split-per-abi`, so the version code is just N):
   ```bash
   AURAAQ_KEY_PROPERTIES=~/auraaq-signing/key.properties flutter build apk --release --target-platform android-arm64 \
     --dart-define=SUPABASE_URL=https://<ref>.supabase.co --dart-define=SUPABASE_PUBLISHABLE_KEY=<key>
   ```
   (`android/key.properties` also works; it is git-ignored.) Without a key file the release build falls back to the debug key, which will not update an installed copy.
   To try a build without the key, set `AURAAQ_PREVIEW=1`: it makes a separate app, "Auraaq Preview", that installs next to the real one and shares no data with it.
4. Check: `apksigner verify --print-certs` must show `CN=Auraaq` and SHA-256 `4F:1A:1B:EE:F5:F9:71:C3:16:6C:28:9C:CA:ED:F6:AD:8D:F5:EF:EE:EB:A8:FA:42:F4:2F:A8:DA:C8:26:F7:86`.

Build machine notes: the Android SDK comes from `dl.google.com` (allowed in the `personal-app` cloud environment). If Maven Central answers 429 (rate limit), a local Gradle init script can rewrite `repo.maven.apache.org` to `https://maven-central.storage-download.googleapis.com/maven2/`.

## Quran and hadith data
`assets/quran/*.json.gz` are generated, never edited by hand: `python3 tool/quran/build_assets.py` downloads the published datasets, checks them (counts, alignment, spot checks) and writes the files. The Quran corner's fonts are in `assets/fonts` (OFL, licences alongside and registered in the app's licence page).

Texts about prayer: `tool/quran/build_namaz.py <folder with the downloaded editions>` picks the ayat and hadith by number and writes
`lib/features/quran/data/namaz_texts.dart`. Only hadith graded sahih are used. Do not edit the texts by hand.

Adhan sounds: `tool/prayer_sounds.py` (numpy, ffmpeg) plucks and blows them by calculation and writes `assets/sounds/`. A new one needs a value
in `PrayerTone`; it must stay under 30 seconds.

## Sending out an update (the app's "Update available")
**Automatic** (`.github/workflows/release.yml`): raise `version:` in `pubspec.yaml` (the number after `+` must go up), add a `## <version>` section to `docs/RELEASE_NOTES.md`, and push both. GitHub runs the tests, builds, signs, checks the package, version and signing key, and publishes `auraaq-<build>.apk`. The app finds it within a day.
- Needs two repository secrets (Settings → Secrets and variables → Actions): `KEYSTORE_BASE64` (auraaq-release.jks as base64; `tool/key_to_text.html` makes it, offline) and `KEY_PROPERTIES` (the whole key.properties). Releases are built without a Supabase address, so they have no account and no sync. Without them it publishes nothing and says so.
- To start it by hand: Actions → release → Run workflow. A version that is already published is left alone.

**What the app looks for:**

It asks `api.github.com/repos/aqdasllc-spec/Personal-App/releases/latest` once a day (`lib/features/update/`). Users see a release when all of this is true:
1. `version:` in `pubspec.yaml` has a higher build number (after the `+`) than the installed app, and the APK is built **with the release key** (above). With another key the app refuses it.
2. A GitHub release exists, not a draft or pre-release, tagged exactly `v<version>+<build>`, for example `v1.1.0+13`.
3. The APK is attached under a name ending in `.apk` without "preview" in it (Auraaq Preview only takes files with "preview" in the name). GitHub adds the SHA-256 checksum the app verifies.
4. The release text is what users read under "What's new": short lines, `- ` bullets.

The app only downloads after a tap, checks size, checksum, package name and signing key, and then Android's installer asks the user. If the repository is renamed or made private, change `updateRepo` first: the check needs a public address. Google Play does not allow apps to update themselves this way; remove it (and `REQUEST_INSTALL_PACKAGES`) for a Play version.
