class Massage {
  const Massage(this.id, this.side, this.name, this.minutes, this.interval);
  final String id;
  final String side;
  final String name;
  final int minutes;
  final int interval;
  String get label =>
      '$minutes minučių, '
      '${interval == 1 ? 'pranešimai kas minutę' : 'pranešimai kas 5 minutes'}';
}

const massages = [
  Massage('m30_i1', 'Kairė', '30 min.', 30, 1),
  Massage('m45_i1', 'Kairė', '45 min.', 45, 1),
  Massage('m60_i1', 'Kairė', '60 min.', 60, 1),
  Massage('m90_i1', 'Kairė', '90 min.', 90, 1),
  Massage('m30_i5', 'Dešinė', '30 min.', 30, 5),
  Massage('m45_i5', 'Dešinė', '45 min.', 45, 5),
  Massage('m60_i5', 'Dešinė', '60 min.', 60, 5),
  Massage('m90_i5', 'Dešinė', '90 min.', 90, 5),
];

enum TimerPhase { idle, preparing, running, paused, finished }

class TimerSnapshot {
  const TimerSnapshot({
    this.phase = TimerPhase.idle,
    this.id = 'm30_i1',
    this.remainingMs = 1800000,
    this.error,
  });
  final TimerPhase phase;
  final String id;
  final int remainingMs;
  final String? error;
  bool get active =>
      phase == TimerPhase.running ||
      phase == TimerPhase.paused ||
      phase == TimerPhase.preparing;
  factory TimerSnapshot.fromMap(Map<Object?, Object?> map) => TimerSnapshot(
    phase: TimerPhase.values.firstWhere(
      (p) => p.name == map['phase'],
      orElse: () => TimerPhase.idle,
    ),
    id: map['id'] as String? ?? 'm30_i1',
    remainingMs: (map['remainingMs'] as num?)?.toInt() ?? 1800000,
    error: map['error'] as String?,
  );
}

enum VoiceAction { start, pause, resume, stop, remaining, select }

class VoiceCommand {
  const VoiceCommand(this.action, [this.massage]);
  final VoiceAction action;
  final Massage? massage;
}

VoiceCommand? parseVoiceCommand(String input) {
  var text = input.toLowerCase();
  const replacements = {
    'ą': 'a',
    'č': 'c',
    'ę': 'e',
    'ė': 'e',
    'į': 'i',
    'š': 's',
    'ų': 'u',
    'ū': 'u',
    'ž': 'z',
  };
  replacements.forEach((key, value) {
    text = text.replaceAll(key, value);
  });
  text = text
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (RegExp(r'\b(liko|liko laiko|kiek)\b').hasMatch(text)) {
    return const VoiceCommand(VoiceAction.remaining);
  }
  if (RegExp(r'\b(sustabdyk|sustabdyti|baik|baigti)\b').hasMatch(text)) {
    return const VoiceCommand(VoiceAction.stop);
  }
  if (RegExp(r'\b(pristabdyk|pristabdyti|pauze)\b').hasMatch(text)) {
    return const VoiceCommand(VoiceAction.pause);
  }
  if (RegExp(r'\b(tesk|testi)\b').hasMatch(text)) {
    return const VoiceCommand(VoiceAction.resume);
  }
  for (final entry in const {
    'keturiasdesimt penkios': '45',
    'keturiasdesimt penkiu': '45',
    'trisdesimt': '30',
    'sesiasdesimt': '60',
    'devyniasdesimt': '90',
  }.entries) {
    text = text.replaceAll(entry.key, entry.value);
  }
  final durations = [
    30,
    45,
    60,
    90,
  ].where((m) => RegExp('\\b$m\\b').hasMatch(text)).toList();
  final one =
      text.contains('kaire') ||
      RegExp(r'\bkas (1|minute|minutę)\b').hasMatch(text);
  final five =
      text.contains('desine') || RegExp(r'\bkas (5|penkias)\b').hasMatch(text);
  if (durations.length == 1 && one != five) {
    return VoiceCommand(
      VoiceAction.select,
      massages.firstWhere(
        (m) => m.minutes == durations.single && m.interval == (one ? 1 : 5),
      ),
    );
  }
  if (RegExp(r'^(pradeti|pradek)( masaza| laikmati)?$').hasMatch(text)) {
    return const VoiceCommand(VoiceAction.start);
  }
  return null;
}

String minutePhrase(int minutes) {
  final mod100 = minutes % 100;
  final mod10 = minutes % 10;
  final noun = mod100 >= 11 && mod100 <= 19 || mod10 == 0
      ? 'minučių'
      : mod10 == 1
      ? 'minutė'
      : 'minutės';
  return 'Liko $minutes $noun';
}

String clockText(int milliseconds) {
  final seconds = (milliseconds.clamp(0, 5400000) / 1000).ceil();
  return '${(seconds ~/ 60).toString().padLeft(2, '0')}:'
      '${(seconds % 60).toString().padLeft(2, '0')}';
}
