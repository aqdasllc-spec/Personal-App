import 'package:auraaq/app/router.dart';
import 'package:auraaq/features/quran/prayer/islamic.dart';
import 'package:auraaq/features/quran/prayer/masjid_bank.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet.dart';
import 'package:auraaq/features/quran/prayer/masjid_quiet_page.dart';
import 'package:auraaq/features/quran/prayer/prayer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers.dart';
import '../library/reader_settings_test.dart' show io;

void main() {
  Future<TestEnv> open(WidgetTester t, {bool on = true, double scale = 1}) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 1400);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearAllTestValues);
    final env = await TestEnv.create();
    addTearDown(env.db.close);
    env.masjids.on = on;
    await t.pumpWidget(env.app);
    await io(t);
    ProviderScope.containerOf(t.element(find.byType(Scaffold).first), listen: false).read(routerProvider).push(Routes.prayer);
    await io(t);
    return env;
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
  }

  Future<void> tap(WidgetTester t, String key) async {
    final page = find.byKey(const Key('masjid-page'));
    if (find.byKey(Key(key)).evaluate().isEmpty && page.evaluate().isNotEmpty) {
      final list = find.descendant(of: page, matching: find.byType(Scrollable)).first;
      t.state<ScrollableState>(list).position.jumpTo(0); // it may be above
      await io(t);
      await t.scrollUntilVisible(find.byKey(Key(key)), 200, scrollable: list);
    }
    await t.ensureVisible(find.byKey(Key(key)));
    await io(t);
    await t.tap(find.byKey(Key(key)));
    await io(t);
  }

  testWidgets('switching on explains first, asks one thing at a time, then finds masjids', (t) async {
    final env = await open(t);
    await tap(t, 'masjid-open');
    await tap(t, 'masjid-switch');
    expect(find.textContaining('even when the app is closed'), findsOneWidget);
    expect(env.masjids.calls, isNot(contains('askFine')), reason: 'nothing is asked before the explanation');
    await t.tap(find.text('Not now'));
    await io(t);
    expect(env.masjids.now.enabled, isFalse);

    await tap(t, 'masjid-switch');
    await tap(t, 'masjid-agree');
    expect(env.masjids.calls.last, 'askFine');
    env.masjids.allow(fine: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    await tap(t, 'masjid-background');
    expect(env.masjids.calls.last, 'askBackground');
    env.masjids.allow(background: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    expect(find.text('Within 500 m (10)'), findsOneWidget, reason: 'ten at most, of twelve');
    await t.scrollUntilVisible(find.text('Masjid 10'), 200, scrollable: find.descendant(of: find.byKey(const Key('masjid-page')), matching: find.byType(Scrollable)).first);
    expect(find.text('Masjid 11', skipOffstage: false), findsNothing);
    expect(find.text('Masjid (name not known)'), findsOneWidget);

    await tap(t, 'masjid-node-3');
    expect(env.masjids.now.masjids[2].off, isTrue);
    await t.scrollUntilVisible(find.text('Silent'), -200, scrollable: find.descendant(of: find.byKey(const Key('masjid-page')), matching: find.byType(Scrollable)).first);
    await io(t);
    await t.tap(find.text('Silent'));
    await io(t);
    expect(env.masjids.now.silent, isTrue);
    expect(find.text('Until then the phone vibrates'), findsOneWidget);
    await done(t);
  });

  testWidgets('add the masjid you are at; no internet says so; fits at double text size', (t) async {
    final env = await open(t, scale: 2);
    env.masjids.now = const MasjidQuietState(enabled: true, fine: true, background: true);
    env.masjids.nextProblem = null;
    await tap(t, 'masjid-open');
    await tap(t, 'masjid-switch'); // off
    await tap(t, 'masjid-switch'); // on again: already allowed, so no question
    expect(find.byKey(const Key('masjid-agree')), findsNothing);
    env.masjids.nextProblem = 'net';
    await tap(t, 'masjid-find');
    expect(find.textContaining('The map did not answer'), findsWidgets, reason: 'beside the button that was tapped');
    await tap(t, 'masjid-here');
    await t.enterText(find.byKey(const Key('masjid-name')), 'Corner masjid');
    await tap(t, 'masjid-add');
    await t.scrollUntilVisible(find.text('Corner masjid'), -200, scrollable: find.descendant(of: find.byKey(const Key('masjid-page')), matching: find.byType(Scrollable)).first);
    expect(find.text('Corner masjid'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('rename-own-1')));
    await io(t);
    await tap(t, 'rename-own-1');
    await t.enterText(find.byKey(const Key('masjid-name')), 'Our masjid');
    await tap(t, 'masjid-add');
    expect(find.text('Our masjid'), findsOneWidget);
    await t.ensureVisible(find.text('Remove'));
    await io(t);
    await t.tap(find.text('Remove'));
    await io(t);
    expect(find.text('Our masjid'), findsNothing);
    await t.scrollUntilVisible(find.byKey(const Key('masjid-ask')), -200, scrollable: find.descendant(of: find.byKey(const Key('masjid-page')), matching: find.byType(Scrollable)).first);
    await tap(t, 'masjid-ask');
    expect(env.masjids.now.ask, isFalse);
    expect(t.takeException(), isNull);
    await done(t);
  });

  testWidgets('nearest masjid: found without the quiet phone, sorted by distance, with the way there', (t) async {
    final env = await open(t);
    env.masjids.place = (31.5200, 74.3600);
    env.masjids.found = const [Masjid(id: 'a', name: 'Far', lat: 31.5400, lng: 74.3600), Masjid(id: 'b', name: 'Near', lat: 31.5240, lng: 74.3600)];
    await tap(t, 'masjid-open');
    await tap(t, 'nearest-find');
    await tap(t, 'masjid-agree');
    expect(env.masjids.calls.last, 'askFine');
    env.masjids.allow(fine: true);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await io(t);
    expect(env.masjids.now.enabled, isFalse);
    expect(t.widget<Text>(find.byKey(const Key('nearest-name'))).data, 'Near');
    expect(t.widget<Text>(find.byKey(const Key('nearest-far'))).data, '440 m in a straight line · about 8 min on foot');
    await tap(t, 'nearest-go');
    expect(env.opened.last.toString(), startsWith('geo:31.524,74.36?q=31.524,74.36('));
    await done(t);
  });

  testWidgets('visits: when I came and left, what the phone did; can be cleared; large text fits', (t) async {
    final env = await open(t, scale: 2);
    final now = DateTime.now(), noon = DateTime(now.year, now.month, now.day, 12);
    env.masjids.visits = [
      MasjidVisit(name: 'Bilal Masjid', arrived: noon, how: 'vibrate'),
      for (var i = 1; i < 6; i++) MasjidVisit(name: i == 2 ? '' : 'Masjid no. $i', arrived: noon.subtract(Duration(days: i)), left: noon.subtract(Duration(days: i)).add(const Duration(minutes: 22)), how: 'already'),
    ];
    env.masjids.now = const MasjidQuietState(fine: true, background: true);
    await tap(t, 'masjid-open');
    await io(t);
    expect(find.textContaining('there now'), findsOneWidget);
    expect(find.textContaining('Yesterday, 12:00 PM – 12:22 PM · 22 min'), findsOneWidget);
    expect(find.text('Masjid no. 5'), findsNothing);
    await tap(t, 'visits-all');
    expect(find.text('Masjid no. 5', skipOffstage: false), findsOneWidget);
    expect(t.takeException(), isNull);
    await tap(t, 'visits-clear');
    await tap(t, 'visits-clear-yes');
    expect(find.text('Bilal Masjid', skipOffstage: false), findsOneWidget, reason: 'still there: kept');
    expect(find.text('Masjid no. 1', skipOffstage: false), findsNothing);
    await done(t);
  });

  test('listed: within 500 m, nearest first, ten at most, and your own', () {
    Masjid at(String id, double metres, {bool own = false}) => Masjid(id: id, name: id, own: own, lat: 24.7 + metres / 111195, lng: 46.7);
    final s = MasjidQuietState(here: (24.7, 46.7), masjids: [at('far', 520), at('mine', 490, own: true), at('mine far away', 4000, own: true), for (var i = 12; i > 0; i--) at('$i', i * 40)]);
    expect(s.around.map((m) => m.id), ['1', '2', '3', '4', '5', '6', '7', '8', '9', '10', 'mine']);
    expect(s.own.map((m) => m.id), ['mine', 'mine far away']);
  });

  testWidgets('none close by says how to add one; no Google anywhere', (t) async {
    final env = await open(t, scale: 2);
    env.masjids.place = (24.7, 46.7);
    env.masjids.now = const MasjidQuietState(enabled: true, fine: true, background: true, masjids: [Masjid(id: 'x', name: 'Far', lat: 24.71, lng: 46.7)]);
    env.masjids.watch = 'times';
    await tap(t, 'masjid-open');
    expect(find.text('Set your place'), findsOneWidget);
    await t.scrollUntilVisible(find.byKey(const Key('masjid-here')), 300, scrollable: find.byType(Scrollable).last);
    expect(find.byKey(const Key('masjid-none'), skipOffstage: false), findsOneWidget);
    expect(find.textContaining('Google', skipOffstage: false), findsNothing);
    expect(t.takeException(), isNull);
    await done(t);
  });

  test('which way a masjid is, and its place for any map app', () {
    Masjid m(double a, double b, [String n = '']) => Masjid(id: 'x', name: n, lat: 24.7 + a, lng: 46.7 + b);
    const here = (24.7, 46.7);
    expect([m(.003, 0), m(.003, .0033), m(0, .003), m(-.003, 0), m(0, -.003), m(.003, -.0033)].map((x) => x.way(here)), [' · north', ' · north-east', ' · east', ' · south', ' · west', ' · north-west']);
    expect(m(0, 0).way(here), '');
    expect(m(0, 0).way(null), '');
    expect(m(0, 0, 'مسجد (النور)').onMap.toString(), startsWith('geo:24.7,46.7?q=24.7,46.7(%D9%85'));
    expect(m(0, 0).directions(here).toString(), contains('24.7,46.7;24.7,46.7'));
  });

  test('watched only around prayer: an hour from each adhan, 11 to 2 on Friday', () {
    const p = PrayerSettings(lat: 31.5204, lng: 74.3587, iqamah: {Prayer.isha: 75});
    final now = DateTime(2026, 11, 11, 12); // a Wednesday
    final w = masjidWindows(p, const IslamicSettings(), now, days: 4);
    List<int> of(int day, Prayer pr) {
      final at = prayerDay(p, DateTime(2026, 11, day)).times[pr]!.millisecondsSinceEpoch;
      return w.singleWhere((x) => x[0] <= at && x[1] > at && at - x[0] < 7200000);
    }

    const hour = 3600000;
    final asr = of(12, Prayer.asr), isha = of(12, Prayer.isha), jumuah = of(13, Prayer.dhuhr);
    expect(asr[1] - asr[0], hour);
    expect(isha[1] - isha[0], hour, reason: 'an hour, however late the iqamah is');
    final khutbah = DateTime(2026, 11, 13, 13, 30).millisecondsSinceEpoch;
    expect(jumuah[0] <= khutbah - hour ~/ 2 && jumuah[1] >= khutbah + hour, isTrue);
    expect(asr[2], 0);
    expect(asr[3], greaterThan(asr[0]));
    expect(asr[3], lessThan(asr[1]));
    // a place where noon is noon on this machine's clock
    final here = PrayerSettings(lat: 20, lng: DateTime(2026, 11, 13).timeZoneOffset.inMinutes / 4);
    List<int> friday((int, int) k) => masjidWindows(here, IslamicSettings(khutbahAt: (hour: k.$1, minute: k.$2)), now, days: 4).singleWhere((x) => x[2] == 1);
    int at(int h, int m) => DateTime(2026, 11, 13, h, m).millisecondsSinceEpoch;
    expect(friday((12, 30)), [at(11, 0), at(14, 0), 1, at(12, 55)], reason: '11 to 2');
    expect(friday((13, 30)), [at(11, 0), at(14, 30), 1, at(13, 55)], reason: 'a later khutbah: an hour from it');
    expect(w.every((x) => x[1] > now.millisecondsSinceEpoch), isTrue);
    expect(masjidWindows(const PrayerSettings(), const IslamicSettings(), now), isEmpty);
  });

  testWidgets('says when the phone is not watching, or battery saving is in the way; "Try it now" says what happened', (t) async {
    final env = await open(t, scale: 2);
    env.masjids.now = const MasjidQuietState(enabled: true, fine: true, background: true);
    env.masjids.watch = 'location';
    env.battery.unrestricted = false;
    await tap(t, 'masjid-open');
    expect(find.text('Not watching now'), findsOneWidget);
    env.masjids.watch = 'ok';
    await tap(t, 'masjid-not-watching');
    expect(find.text('Not watching now'), findsNothing);
    await tap(t, 'masjid-battery');
    expect(env.battery.asked, 1);
    await tap(t, 'masjid-try');
    expect(find.textContaining('It works'), findsOneWidget);
    env.masjids.nextProblem = 'refused';
    await tap(t, 'masjid-try');
    expect(find.text('Your phone did not allow it'), findsOneWidget);
    expect(env.masjids.calls.last, 'askPolicy');
    expect(t.takeException(), isNull);
    await done(t);
  });

  test('a bank file: read back, checked, and nothing else is taken for one', () {
    const m = Masjid(id: 'own-1', name: 'مسجد النور', own: true, lat: 32.45, lng: 74.74);
    expect(decodeBank(encodeBank([m])), [{'name': 'مسجد النور', 'lat': 32.45, 'lng': 74.74}]);
    expect(decodeBank('{"format":"auraaq-masjids","masjids":[{"name":7,"lat":32,"lng":74.5},{"lat":99,"lng":1},{"lat":"x","lng":1},3]}'), [{'name': '', 'lat': 32.0, 'lng': 74.5}]);
    for (final bad in ['', 'x', '[]', '{}', '{"format":"other","masjids":[]}']) {
      expect(decodeBank(bad), isNull);
    }
    expect(parsePlace(' 32.45391, 74.74070 '), (32.45391, 74.7407));
    expect(parsePlace('(-6.200, 106.816)'), (-6.2, 106.816));
    for (final bad in ['32', 'a, b', '132.123, 74.123', '32.453 , 274.123', '32.4, 74.7']) {
      expect(parsePlace(bad), isNull, reason: bad);
    }
  });

  testWidgets('my masjid bank: add from afar, from a file, share, remove; the backup knows them', (t) async {
    final env = await open(t, scale: 2);
    env.masjids.now = const MasjidQuietState(enabled: true, fine: true, background: true);
    await tap(t, 'masjid-open');
    await tap(t, 'masjid-bank');
    Future<void> go(String k) async {
      await t.ensureVisible(find.byKey(Key(k)));
      await io(t);
      await t.tap(find.byKey(Key(k)));
      await io(t);
    }

    expect(find.byKey(const Key('bank-share')), findsNothing);
    await go('bank-place');
    await t.enterText(find.byKey(const Key('place-field')), 'somewhere');
    await t.pump();
    expect(t.widget<FilledButton>(find.byKey(const Key('place-save'))).onPressed, isNull);
    await t.enterText(find.byKey(const Key('place-field')), '32.10000, 74.20000');
    await t.enterText(find.byKey(const Key('place-name')), 'Village masjid');
    await t.pump();
    expect(t.takeException(), isNull);
    await go('place-save');
    expect(find.text('Village masjid'), findsOneWidget);
    env.bankFile = encodeBank(const [Masjid(id: 'a', name: 'Village masjid', lat: 32.1, lng: 74.2), Masjid(id: 'b', name: 'From family', lat: 32.2, lng: 74.3)]);
    await go('bank-import');
    expect(find.text('From family'), findsOneWidget);
    expect(find.text('2 masjids'), findsOneWidget);
    env.bankFile = 'a picture';
    await t.pump(const Duration(seconds: 5));
    await go('bank-import');
    await t.pump(const Duration(seconds: 1));
    expect(find.text('2 masjids'), findsOneWidget);
    expect(await env.store.state('masjid_bank'), contains('From family'));
    await go('bank-more-own-b0');
    await t.tap(find.text('Remove'));
    await io(t);
    expect(find.text('Village masjid'), findsNothing);
    expect(await env.store.state('masjid_bank'), isNot(contains('Village')));
    expect(t.takeException(), isNull);
    // a backup from another phone
    await env.store.setState('masjid_bank_restored', '[{"name":"Restored","lat":32.3,"lng":74.4}]');
    env.store.announcePrefChange('masjid_bank_restored');
    await io(t);
    expect(find.text('Restored'), findsOneWidget);
    expect(await env.store.state('masjid_bank_restored'), '');
    await done(t);
  });

  testWidgets('not offered where the phone cannot do it', (t) async {
    await open(t, on: false);
    expect(find.byKey(const Key('dates-open')), findsOneWidget);
    expect(find.byKey(const Key('masjid-open')), findsNothing);
    expect(find.byType(MasjidQuietPage), findsNothing);
    await done(t);
  });
}
