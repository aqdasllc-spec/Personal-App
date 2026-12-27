# Publishing Auraaq on Google Play

This is the checklist for putting Auraaq on the Play Store, with the answers Play Console asks for. Nothing here
contains a password or key; the signing files stay outside the repository (see DEVELOPMENT.md).

## 1. The bundle

Play takes an **app bundle** (`.aab`), not an APK. Build it with the same signing key as the APKs:

```bash
AURAAQ_PLAY=1 AURAAQ_KEY_PROPERTIES=~/auraaq-signing/key.properties flutter build appbundle --release
```

`AURAAQ_PLAY=1` leaves out the app's own updater (`REQUEST_INSTALL_PACKAGES`, `android/app/src/play/`), which Play does not allow;
the app then shows no "App updates". The app targets Android 16 (API 36), which Play asks of new apps since 31 August 2026.

The file is `build/app/outputs/bundle/release/app-release.aab`. Raise the build number in `pubspec.yaml`
(`version: 1.0.0+N`) for every upload; Play refuses a number it has seen.

## 2. Signing: keep the APK and the Play app interchangeable

When Play App Signing asks how to sign, choose **"Use a key from Java keystore"** and upload the existing
`auraaq-release.jks` key (Play gives a small tool, PEPK, that encrypts it for upload). Then the copy from Play and
the APKs you install yourself are signed alike and update each other. If you let Google create a new key instead,
an APK installed by hand and the Play version cannot replace each other (Android refuses: "App not installed").

## 3. Store listing

- **Name (30 characters at most):** Auraaq: Prayer, Quran & Books
- **Short description (80 at most):** Prayer times, the Quran and your PDF books in one calm, private app. No ads.
- **Full description:**

  Auraaq keeps your prayers, the Quran and your books together. No ads, no account.

  PRAYER
  • Times for your place, with the time left and the sun's way through the day
  • Reminders with a sound you choose, and one before the iqamah
  • Mark each prayer, see your month, and keep count of qaza
  • Qibla compass
  • Quiet at the masjid: your phone goes to vibrate when you arrive and rings again when you leave (you switch it on)
  • Widget and always-on screen

  RAMADAN
  • Countdown to iftar and to the end of sehri, and an alarm for sehri
  • A timetable of the month to send to your family
  • Your fasts, and those to make up

  THE QURAN
  • Arabic with Urdu and English translations, tafsir and search
  • Listen to many reciters, also offline once downloaded
  • Bookmarks, khatm and hifz plans, morning and evening adhkar

  YOUR BOOKS
  • Your PDFs on a desk: read on where you stopped
  • Highlight, take notes, draw, listen, and search inside every book

  AND
  • A vault for your papers, encrypted, with reminders before they expire
  • A planner for tasks and events
  • Backups you keep yourself

  What you put into Auraaq stays on your phone. The privacy policy says exactly what the app fetches from the internet.
- **Category:** Lifestyle. **Tags:** prayer times, Quran, PDF reader.
- **Pictures:** `docs/store/`: icon 512×512, banner 1024×500, six phone screens 1080×1920.

## 4. Permissions Play will ask about

| Permission | Why Auraaq needs it (text for the declaration form) |
|---|---|
| `USE_EXACT_ALARM` | Prayer-time reminders must come at the exact minute of each prayer; the app works as an alarm clock for the five daily prayers (and a second "get up" alarm the user sets). This is core functionality. |
| `USE_FULL_SCREEN_INTENT` | The prayer alarm shows a full-screen "I'm up" screen, like an alarm clock, so the user can stop it. Only used for alarms the user turned on. |
| `SYSTEM_ALERT_WINDOW`, `FOREGROUND_SERVICE_SPECIAL_USE` | *Always-on screen*: shows the user's prayer times over the lock screen when the screen goes off. Off until the user turns it on. Play reviews special-use services by hand. |
| `FOREGROUND_SERVICE_MEDIA_PLAYBACK` | Playing Quran recitation with the screen off (with lock-screen controls), and sounding the prayer alarm until the user stops it. |
| `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` | Some phones hold back alarms of apps under battery optimisation, so prayer alarms came late or not at all. The user is asked once, from the prayer reminders card, with an explanation; the app works without it. |
| `ACCESS_COARSE_LOCATION` | To calculate prayer times and the Qibla direction for where the user is. Only when the user taps "Use my location"; the place can also be typed. The location stays on the phone. |
| `ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION` | *Quiet at the masjid*: the phone notices, with the app closed, that the user arrived at a masjid and switches to vibrate. *In safar*: while on, it looks about every 30 minutes whether the user is back home, on the phone only. Off until the user turns it on; an explanation is shown before the permission is asked. **Google must approve this**: a declaration form and a short video of the feature are needed, and it can be refused. |
| `ACCESS_NOTIFICATION_POLICY` | Only for the *Silent* choice of the same feature. |
| `REQUEST_INSTALL_PACKAGES` | The in-app updater for hand-installed APKs. **Must be left out of the Play build**: Play apps may only update through Play. |
| `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `VIBRATE`, `WAKE_LOCK` | Reminders (planner, prayer, ayah of the day), kept after a restart. |
| `USE_BIOMETRIC` | The optional app lock. |

`READ_EXTERNAL_STORAGE` is removed on purpose: files are chosen with the system picker and copied into the app.

## 5. Data safety form

- **Data collected by us:** none. There is no account and no server; books, notes, tasks, prayers and settings stay on the phone and in the
  backups its owner makes.
- **Collected by a part of the app:** Google's ML Kit (scanning papers, making scanned books searchable) sends Google diagnostics: device and app
  information, an installation id, performance figures ([Google's list](https://developers.google.com/ml-kit/android-data-disclosure)). Declare
  *Device or other IDs* and *App info and performance: diagnostics*, collected, encrypted in transit, for analytics. The pages themselves are not sent.
- **Location:** used on the device (prayer times, Qibla, quiet at the masjid). The masjids come from a list inside the app. Only where that list
  covers nothing (outside the Gulf and Pakistan), and only if the *Masjid* page is used, the place
  rounded to about a kilometre is sent to OpenStreetMap's search (Nominatim, and Overpass as a spare) and to Photon (komoot) to look up masjids; declare this as
  approximate location, shared, optional.
- **Weather** on the always-on screen (only if the user turns that screen on; own switch): the place rounded to about 10 km is sent to MET Norway: approximate location, shared, optional.
- **Users can delete their data:** yes, in the app or by removing it; nothing is kept elsewhere.
- **No ads, no tracking.**

## 6. Privacy policy

The text is `docs/PRIVACY.md`; the app shows the same under Settings, More, Privacy. Its public address for Play Console:
<https://github.com/aqdasllc-spec/Personal-App/blob/claude/personal-library-productivity-app-d0eoh2/docs/PRIVACY.md>.
Google needs a way to reach you: the policy names the project's public Issues page, and Play shows the e-mail address you give the console.
A test fails when the app talks to a service the policy does not name.

## 7. Content and audience

- Content rating questionnaire: reference / religious texts, no violence, no user-to-user content → rated for everyone.
- Target audience: 13 and over (no features aimed at children).
- News app: no. Government app: no. Financial features: none.

## 8. What can go wrong, worst first

1. **Location all the time** (*Quiet at the masjid*, *In safar*). Google approves it only for a core feature, after a form and a short video that
   shows the app opening, the explanation in the app, the permission and the feature working. If it is refused, publish without this feature first.
2. **Recitations.** See the end of this page: no written permission yet for the recordings.
3. **Always-on screen and full-screen alarm.** Reviewed by hand. If refused, leave the always-on screen out of the Play version.
4. **Testers.** A personal developer account made after 13 November 2023 first needs a closed test with at least 12 people for 14 days in a row
   ([Google's rule](https://support.google.com/googleplay/android-developer/answer/14151465)).

## 9. Before each release

1. All tests pass (`flutter test`), `flutter analyze` is clean.
2. Build number raised; bundle built with the release key (§1); check it with
   `jarsigner -verify -verbose build/app/outputs/bundle/release/app-release.aab`.
3. Upload to an **internal testing** track first, install from Play on your phone, check prayer alarms, then promote.

**Recitations.** The recordings (Alafasy; Shamshad Ali Khan for Urdu) are free for personal use; the source gives no written permission for other uses. Ask for it before a store release, or leave the spoken reminder out there. It uses a `mediaPlayback` foreground service, which the Play Console asks to explain.
