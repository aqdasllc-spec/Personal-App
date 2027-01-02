class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
    this.tone = 'notification',
    this.insistent = false,
    this.times = 1,
    this.speech,
    this.sound,
  });

  /// Prayer reminders that speak: the words to say (made into sound on the phone).
  final String? speech;

  /// Prayer reminders with the user's own sound: the file, relative to the app's documents folder.
  final String? sound;

  /// Sound: 'notification' (the phone's notification sound), 'alarm', 'ringtone' or 'vibrate'; prayer reminders also
  /// 'spoken' / 'voice' (they say [speech]) and 'own' (they play [sound]). The rest keep the default.
  final String tone;

  /// Keep ringing until the notification is opened or swiped away.
  final bool insistent;

  /// How often the sound of a prayer reminder plays, unless [insistent].
  final int times;

  /// Stable 31-bit notification id derived from what is being reminded.
  final int id;
  final DateTime at;
  final String title;
  final String body;

  /// What a tap opens, e.g. `prayer:asr` or `vault:`.
  final String payload;
}

/// Ids below this belonged to the planner of earlier versions; what it left waiting is cancelled at the start.
const reservedNotificationIds = 0x7f000000;

/// Prayer-time reminders use ids from here (up to 0x7f00ffff).
const prayerNotificationIds = 0x7f000000;

/// The morning "ayah of the day" notification uses ids from here (up to 0x7f01ffff).
const dailyAyahNotificationIds = 0x7f010000;

/// Sunnah surahs, Jumu'ah, "Did you pray?" and Islamic dates use ids from here (up to 0x7f02ffff).
const islamicNotificationIds = 0x7f020000;

/// "A paper in your vault ends soon" uses ids from here (up to 0x7f03ffff).
const vaultNotificationIds = 0x7f030000;
