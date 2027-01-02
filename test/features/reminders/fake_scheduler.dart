import 'dart:async';

import 'package:auraaq/features/reminders/reminder_scheduler.dart';
import 'package:auraaq/features/reminders/reminders.dart';

class FakeScheduler implements ReminderScheduler {
  FakeScheduler({this.granted = true});
  final tapped = StreamController<String>.broadcast();
  String? launch;
  @override
  Stream<String> get taps => tapped.stream;
  @override
  Future<Set<int>> pendingIds() async => {for (final r in last) r.id};
  @override
  Future<void> replaceIslamicReminders(List<Reminder> reminders) async {}
  List<Reminder> vault = const [];
  @override
  Future<void> replaceVaultReminders(List<Reminder> reminders) async => vault = reminders;
  @override
  Future<String?> takeLaunchPayload() async {
    final l = launch;
    launch = null;
    return l;
  }

  bool granted;
  int requests = 0;
  List<Reminder> last = const [];
  int cleared = 0;
  @override
  Future<bool> hasPermission() async => granted;
  @override
  Future<bool> requestPermission() async {
    requests++;
    return granted;
  }

  @override
  Future<void> clearPlannerReminders() async => cleared++;

  int testNow = 0;
  int testLater = 0;
  @override
  Future<ReminderDiagnostics> diagnostics() async => ReminderDiagnostics(
      supported: true,
      permissionGranted: granted,
      exactAlarms: true,
      pendingCount: last.length,
      lastMode: 'exact');
  @override
  Future<bool> sendTestNow() async {
    testNow++;
    return true;
  }

  @override
  Future<bool> scheduleTest(Duration after) async {
    testLater++;
    return true;
  }
  @override
  Future<bool> testPrayerAlarm(Reminder r) async => true;

  final dailyAlarms = <Reminder>[];
  @override
  Future<void> replaceDailyAyahAlarms(List<Reminder> alarms) async {
    dailyAlarms
      ..clear()
      ..addAll(alarms);
  }

  final prayerAlarms = <Reminder>[];
  @override
  Future<void> replacePrayerAlarms(List<Reminder> alarms) async {
    prayerAlarms
      ..clear()
      ..addAll(alarms);
  }
}
