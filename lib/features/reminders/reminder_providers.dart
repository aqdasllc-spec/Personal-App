import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'reminder_scheduler.dart';

/// The phone's notifications, for prayers, the ayah of the day and the vault.
final reminderSchedulerProvider = Provider<ReminderScheduler>((ref) => NoopReminderScheduler());

final reminderDiagnosticsProvider = FutureProvider.autoDispose<ReminderDiagnostics>((ref) => ref.watch(reminderSchedulerProvider).diagnostics());
