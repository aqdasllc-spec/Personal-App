import 'dart:async';

import 'package:auraaq/app/startup.dart';
import 'package:auraaq/features/security/key_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('started without a screen it waits, and goes on as soon as there is one', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    t.binding.resetInternalState();
    expect(t.binding.lifecycleState, isNull);
    var on = false;
    unawaited(untilSeen().then((_) => on = true));
    await t.pump(const Duration(seconds: 5));
    expect(on, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(on, isTrue);
    on = false;
    unawaited(untilSeen().then((_) => on = true)); // there already
    await t.pump();
    expect(on, isTrue);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('a step that hangs shows a page instead of the logo; the app replaces it when it is ready', (t) async {
    final go = Completer<void>();
    unawaited(
      startWithCare((at) async {
        at('database');
        await go.future;
        runApp(const MaterialApp(home: Text('Home')));
      }),
    );
    await t.pump(const Duration(seconds: 11));
    expect(find.text('Still opening…'), findsNothing);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.text('Still opening…'), findsOneWidget);
    expect(find.text('Step: database'), findsOneWidget);
    go.complete();
    await t.pump();
    await t.pump();
    expect(find.text('Home'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a step that fails says so and can be tried again', (t) async {
    t.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    var tries = 0;
    await startWithCare((at) async {
      at('key');
      if (tries++ == 0) throw StateError('no key');
      runApp(const MaterialApp(home: Text('Home')));
    });
    await t.pump();
    expect(find.text('Auraaq could not start'), findsOneWidget);
    expect(find.textContaining('no key'), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('startup-retry')));
    await t.tap(find.byKey(const Key('startup-retry')));
    await t.pump();
    await t.pump();
    expect(find.text('Home'), findsOneWidget);
    await t.pump(const Duration(seconds: 20));
    expect(find.text('Home'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('no new key is made when there is data that needs the old one', () async {
    final store = InMemoryKeyStore();
    await expectLater(DatabaseKeyService(store).getOrCreate(mayCreate: false), throwsStateError);
    expect(store.map, isEmpty);
    final k = await DatabaseKeyService(store).getOrCreate();
    expect(await DatabaseKeyService(store).getOrCreate(mayCreate: false), k);
  });
}
