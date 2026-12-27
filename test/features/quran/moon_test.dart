import 'package:auraaq/features/quran/prayer/moon.dart';
import 'package:auraaq/features/quran/prayer/moon_page.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:auraaq/design_system/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';

// New and full moons, and young crescents, worked out with PyEphem 4.2 (another method, full precision).
const _phases = [
  ('2027-01-07T20:24:18Z', '2027-01-22T12:17:18Z'),
  ('2027-02-06T15:56:02Z', '2027-02-20T23:23:34Z'),
  ('2027-03-08T09:29:24Z', '2027-03-22T10:43:43Z'),
  ('2027-04-06T23:51:05Z', '2027-04-20T22:27:04Z'),
  ('2027-05-06T10:58:32Z', '2027-05-20T10:58:55Z'),
  ('2027-06-04T19:40:15Z', '2027-06-19T00:44:14Z'),
  ('2027-07-04T03:01:58Z', '2027-07-18T15:44:48Z'),
  ('2027-08-02T10:05:08Z', '2027-08-17T07:28:35Z'),
  ('2027-08-31T17:41:05Z', '2027-09-15T23:03:26Z'),
  ('2027-09-30T02:35:59Z', '2027-10-15T13:46:55Z'),
  ('2027-10-29T13:36:28Z', '2027-11-14T03:25:50Z'),
  ('2027-11-28T03:24:21Z', '2027-12-13T16:08:42Z'),
  ('2027-12-27T20:12:14Z', '2028-01-12T04:02:59Z'),
  ('2028-01-26T15:12:25Z', '2028-02-10T15:03:40Z'),
];
// evening, place, sunset, minutes until the moon sets, whether it is seen
const _evenings = [
  ('2027-01-07', 24.7136, 46.6753, '2027-01-07T14:20:10Z', 0, Crescent.no),
  ('2027-01-08', 24.7136, 46.6753, '2027-01-08T14:20:53Z', 30.9, Crescent.no),
  ('2027-01-09', 24.7136, 46.6753, '2027-01-09T14:21:36Z', 84.6, Crescent.easy),
  ('2027-01-08', 32.4927, 74.5313, '2027-01-08T12:12:49Z', 24.6, Crescent.no),
  ('2027-01-09', 32.4927, 74.5313, '2027-01-09T12:13:40Z', 81.7, Crescent.easy),
  ('2027-01-10', 32.4927, 74.5313, '2027-01-10T12:14:31Z', 138.2, Crescent.easy),
  ('2027-01-07', -33.9, 18.4, '2027-01-07T18:01:36Z', 2.3, Crescent.no),
  ('2027-01-08', -33.9, 18.4, '2027-01-08T18:01:35Z', 40.0, Crescent.aid),
  ('2027-01-09', -33.9, 18.4, '2027-01-09T18:01:32Z', 72.8, Crescent.easy),
  ('2027-02-06', 24.7136, 46.6753, '2027-02-06T14:41:57Z', 0, Crescent.no),
  ('2027-02-07', 24.7136, 46.6753, '2027-02-07T14:42:38Z', 45.1, Crescent.maybe),
  ('2027-02-08', 24.7136, 46.6753, '2027-02-08T14:43:18Z', 97.0, Crescent.easy),
  ('2027-02-06', 32.4927, 74.5313, '2027-02-06T12:39:23Z', 0, Crescent.no),
  ('2027-02-07', 32.4927, 74.5313, '2027-02-07T12:40:18Z', 43.5, Crescent.aid),
  ('2027-02-08', 32.4927, 74.5313, '2027-02-08T12:41:13Z', 99.4, Crescent.easy),
  ('2027-02-06', -33.9, 18.4, '2027-02-06T17:48:00Z', 0, Crescent.no),
  ('2027-02-07', -33.9, 18.4, '2027-02-07T17:47:08Z', 26.7, Crescent.no),
  ('2027-02-08', -33.9, 18.4, '2027-02-08T17:46:14Z', 53.2, Crescent.easy),
  ('2027-03-08', 24.7136, 46.6753, '2027-03-08T14:59:06Z', 8.1, Crescent.no),
  ('2027-03-09', 24.7136, 46.6753, '2027-03-09T14:59:35Z', 61.7, Crescent.easy),
  ('2027-03-10', 24.7136, 46.6753, '2027-03-10T15:00:03Z', 117.0, Crescent.easy),
  ('2027-03-08', 32.4927, 74.5313, '2027-03-08T13:04:30Z', 5.8, Crescent.no),
  ('2027-03-09', 32.4927, 74.5313, '2027-03-09T13:05:15Z', 63.5, Crescent.easy),
  ('2027-03-10', 32.4927, 74.5313, '2027-03-10T13:06:00Z', 123.0, Crescent.easy),
  ('2027-03-08', -33.9, 18.4, '2027-03-08T17:14:20Z', 0, Crescent.no),
  ('2027-03-09', -33.9, 18.4, '2027-03-09T17:13:02Z', 21.4, Crescent.no),
  ('2027-03-10', -33.9, 18.4, '2027-03-10T17:11:43Z', 50.2, Crescent.easy),
  ('2027-04-07', 24.7136, 46.6753, '2027-04-07T15:12:09Z', 33.8, Crescent.aid),
  ('2027-04-08', 24.7136, 46.6753, '2027-04-08T15:12:35Z', 94.9, Crescent.easy),
  ('2027-04-09', 24.7136, 46.6753, '2027-04-09T15:13:00Z', 158.7, Crescent.easy),
  ('2027-04-07', 32.4927, 74.5313, '2027-04-07T13:25:54Z', 34.5, Crescent.no),
  ('2027-04-08', 32.4927, 74.5313, '2027-04-08T13:26:36Z', 99.6, Crescent.easy),
  ('2027-04-09', 32.4927, 74.5313, '2027-04-09T13:27:18Z', 166.9, Crescent.easy),
  ('2027-04-07', -33.9, 18.4, '2027-04-07T16:34:07Z', 0, Crescent.no),
  ('2027-04-08', -33.9, 18.4, '2027-04-08T16:32:49Z', 35.3, Crescent.easy),
  ('2027-04-09', -33.9, 18.4, '2027-04-09T16:31:32Z', 77.5, Crescent.easy),
  ('2027-05-06', 24.7136, 46.6753, '2027-05-06T15:25:33Z', 11.3, Crescent.no),
  ('2027-05-07', 24.7136, 46.6753, '2027-05-07T15:26:03Z', 77.6, Crescent.easy),
  ('2027-05-08', 24.7136, 46.6753, '2027-05-08T15:26:33Z', 143.6, Crescent.easy),
  ('2027-05-06', 32.4927, 74.5313, '2027-05-06T13:46:40Z', 11.0, Crescent.no),
  ('2027-05-07', 32.4927, 74.5313, '2027-05-07T13:47:24Z', 80.3, Crescent.easy),
  ('2027-05-08', 32.4927, 74.5313, '2027-05-08T13:48:07Z', 148.1, Crescent.easy),
  ('2027-05-06', -33.9, 18.4, '2027-05-06T16:01:19Z', 0, Crescent.no),
  ('2027-05-07', -33.9, 18.4, '2027-05-07T16:00:26Z', 30.2, Crescent.aid),
  ('2027-05-08', -33.9, 18.4, '2027-05-08T15:59:34Z', 87.5, Crescent.easy),
  ('2027-06-04', 24.7136, 46.6753, '2027-06-04T15:39:46Z', 0, Crescent.no),
  ('2027-06-05', 24.7136, 46.6753, '2027-06-05T15:40:12Z', 57.5, Crescent.easy),
  ('2027-06-06', 24.7136, 46.6753, '2027-06-06T15:40:37Z', 118.0, Crescent.easy),
  ('2027-06-05', 32.4927, 74.5313, '2027-06-05T14:06:26Z', 57.4, Crescent.maybe),
  ('2027-06-06', 32.4927, 74.5313, '2027-06-06T14:06:57Z', 116.6, Crescent.easy),
  ('2027-06-07', 32.4927, 74.5313, '2027-06-07T14:07:27Z', 166.9, Crescent.easy),
  ('2027-06-04', -33.9, 18.4, '2027-06-04T15:44:59Z', 0, Crescent.no),
  ('2027-06-05', -33.9, 18.4, '2027-06-05T15:44:48Z', 30.1, Crescent.no),
  ('2027-06-06', -33.9, 18.4, '2027-06-06T15:44:39Z', 101.2, Crescent.easy),
  ('2027-07-04', 24.7136, 46.6753, '2027-07-04T15:46:46Z', 32.1, Crescent.no),
  ('2027-07-05', 24.7136, 46.6753, '2027-07-05T15:46:44Z', 83.1, Crescent.easy),
  ('2027-07-06', 24.7136, 46.6753, '2027-07-06T15:46:41Z', 127.4, Crescent.easy),
  ('2027-07-04', 32.4927, 74.5313, '2027-07-04T14:13:19Z', 29.2, Crescent.no),
  ('2027-07-05', 32.4927, 74.5313, '2027-07-05T14:13:12Z', 76.7, Crescent.easy),
  ('2027-07-06', 32.4927, 74.5313, '2027-07-06T14:13:03Z', 116.8, Crescent.easy),
  ('2027-07-04', -33.9, 18.4, '2027-07-04T15:49:49Z', 26.2, Crescent.no),
  ('2027-07-05', -33.9, 18.4, '2027-07-05T15:50:17Z', 102.2, Crescent.easy),
  ('2027-07-06', -33.9, 18.4, '2027-07-06T15:50:47Z', 176.2, Crescent.easy),
];

void main() {
  test('new and full moons fall within five minutes of the astronomers', () {
    for (final (a, b) in _phases) {
      final young = DateTime.parse(a), full = DateTime.parse(b);
      expect(nextMoon(young.subtract(const Duration(days: 3)), 0).difference(young).inMinutes.abs(), lessThan(5), reason: a);
      expect(nextMoon(young, 180).difference(full).inMinutes.abs(), lessThan(5), reason: b);
    }
  });

  test('the crescent: when the moon sets, and whether it is seen', () {
    for (final (day, lat, lng, sunset, lag, seen) in _evenings) {
      final e = crescentOn(DateTime.parse(day), lat, lng)!;
      expect(e.sunset.difference(DateTime.parse(sunset)).inSeconds.abs(), lessThan(60), reason: '$day $lat');
      expect((e.minutes - lag).abs(), lessThan(3), reason: '$day $lat');
      expect(e.seen, seen, reason: '$day $lat');
    }
    expect(crescentOn(DateTime(2027, 6, 21), 78, 15), isNull, reason: 'the sun does not set');
  });

  test('names, light and months', () {
    expect([0.0, 45.0, 90.0, 135.0, 180.0, 225.0, 270.0, 315.0, 359.0].map(moonName), ['New moon', 'Waxing crescent', 'First quarter', 'Waxing gibbous', 'Full moon', 'Waning gibbous', 'Last quarter', 'Waning crescent', 'New moon']);
    expect(moonLit(0), 0);
    expect(moonLit(180), 1);
    var m = MoonMonth.of(DateTime(2026, 12, 27), 0);
    expect((m.month, m.year, m.first), (7, 1448, DateTime(2026, 12, 10)));
    for (var i = 0; i < 30; i++) {
      final n = m.next(0);
      expect(n.month, m.month % 12 + 1);
      expect(m.length, anyOf(29, 30));
      expect(n.before(0).first, m.first);
      m = n;
    }
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the Moon page: tonight, any month, and the crescents (letters x$scale)', (t) async {
      final env = await TestEnv.create();
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(360, 5200);
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() {
        t.view.reset();
        t.platformDispatcher.clearAllTestValues();
      });
      await t.runAsync(() => env.store.setState('prayer_settings', const PrayerSettings(lat: 24.7136, lng: 46.6753, place: 'Riyadh').encode()));
      await t.pumpWidget(
        ProviderScope(
          overrides: env.overrides,
          child: MaterialApp(theme: buildTheme(Brightness.dark), home: MoonPage(now: () => DateTime(2026, 12, 27, 20))),
        ),
      );
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await t.pumpAndSettle();
      expect(find.text('Waning gibbous'), findsOneWidget);
      expect(find.textContaining('18 Rajab 1448'), findsOneWidget);
      expect(find.text('Rajab 1448'), findsOneWidget);
      expect(find.byKey(const Key('crescent-first')), findsOneWidget);
      expect(find.text('Ramadan 1448'), findsOneWidget, reason: 'the twelve coming months are listed');
      await t.tap(find.byKey(const Key('moon-day-1')));
      await t.pumpAndSettle();
      expect(find.text('Waxing crescent'), findsOneWidget);
      for (var i = 0; i < 2; i++) {
        await t.tap(find.byKey(const Key('moon-next')));
        await t.pumpAndSettle();
      }
      expect(t.widget<Text>(find.byKey(const Key('moon-month'))).data, 'Ramadan 1448');
      await t.tap(find.byKey(const Key('moon-now')));
      await t.pumpAndSettle();
      expect(t.widget<Text>(find.byKey(const Key('moon-month'))).data, 'Rajab 1448');
      expect(find.text('Waning gibbous'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      await env.db.close();
    });
  }
}
