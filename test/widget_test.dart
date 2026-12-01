import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'dart:convert';
import 'package:masazo_laikmatis/main.dart';
import 'package:masazo_laikmatis/model.dart';
import 'package:masazo_laikmatis/platform_bridge.dart';

class FakeBridge implements TimerBridge {
  TimerSnapshot state = const TimerSnapshot();
  final commands = <String>[];
  String words = '';
  String id = 'm30_i1';
  bool failStart = false;
  bool delayedStart = false;
  @override
  Future<TimerSnapshot> snapshot() async => state;
  @override
  Future<String> listen() async => words;
  @override
  Future<void> command(String name, [Map<String, Object?>? arguments]) async {
    commands.add(name);
    if (name == 'start' && failStart) {
      throw PlatformException(
        code: 'start',
        message: 'Laikmačio paleisti nepavyko.',
      );
    }
    if (name == 'start') id = arguments!['id']! as String;
    if (name == 'start' && delayedStart) return;
    final phase = switch (name) {
      'start' || 'resume' => TimerPhase.running,
      'pause' => TimerPhase.paused,
      'stop' => TimerPhase.idle,
      _ => state.phase,
    };
    state = TimerSnapshot(
      phase: phase,
      id: id,
      remainingMs: massages.firstWhere((m) => m.id == id).minutes * 60000,
    );
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final textFont = FontLoader('MassageSans')
      ..addFont(rootBundle.load('assets/fonts/roboto-regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/roboto-medium.ttf'))
      ..addFont(rootBundle.load('assets/fonts/roboto-bold.ttf'));
    final iconFont = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await textFont.load();
    await iconFont.load();
  });
  test(
    'Lithuanian voice commands accept inflections and reject ambiguous choices',
    () {
      expect(parseVoiceCommand('Dešinėje 90 minučių')?.massage?.id, 'm90_i5');
      expect(
        parseVoiceCommand('Pasirink kairėje trisdešimt minučių')?.massage?.id,
        'm30_i1',
      );
      expect(parseVoiceCommand('Pradėti')?.action, VoiceAction.start);
      expect(parseVoiceCommand('Pristabdyti')?.action, VoiceAction.pause);
      expect(parseVoiceCommand('Tęsti')?.action, VoiceAction.resume);
      expect(parseVoiceCommand('Sustabdyti')?.action, VoiceAction.stop);
      expect(
        parseVoiceCommand('Kiek liko laiko?')?.action,
        VoiceAction.remaining,
      );
      expect(parseVoiceCommand('Kairė ir dešinė pusė, 30 minučių'), isNull);
      expect(parseVoiceCommand('Kairė pusė, 30 arba 45 minučių'), isNull);
      expect(parseVoiceCommand('Nepradėk'), isNull);
    },
  );
  test('Time rounding never shows zero before the actual end', () {
    expect(clockText(1), '00:01');
    expect(clockText(59999), '01:00');
    expect(clockText(3600000), '60:00');
    expect(clockText(5400000), '90:00');
    expect(clockText(-1), '00:00');
    expect(minutePhrase(11), 'Liko 11 minučių');
    expect(minutePhrase(21), 'Liko 21 minutė');
  });
  test(
    'Every new choice and remaining minute has a bundled Lithuanian recording',
    () async {
      final phrases =
          jsonDecode(await rootBundle.loadString('assets/voice/phrases.json'))
              as Map<String, dynamic>;
      for (final massage in massages) {
        expect(phrases.containsKey('${massage.label}. Pradėta.'), isTrue);
        expect(
          phrases.containsKey(
            'Pasirinkta. ${massage.label}. Sakykite pradėti.',
          ),
          isTrue,
        );
      }
      for (var minute = 1; minute <= 90; minute++) {
        final file = phrases[minutePhrase(minute)] as String;
        expect(
          (await rootBundle.load('assets/voice/$file')).lengthInBytes,
          greaterThan(1000),
        );
      }
    },
  );
  testWidgets(
    'Choose, start, pause, resume, stop and retain the selected preset',
    (tester) async {
      final bridge = FakeBridge();
      await tester.pumpWidget(MassageApp(bridge: bridge));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('m90_i5')),
        250,
      );
      await tester.tap(find.byKey(const ValueKey('m90_i5')));
      await tester.pumpAndSettle();
      expect(bridge.id, 'm90_i5');
      expect(find.byKey(const ValueKey('choices_screen')), findsNothing);
      expect(find.byKey(const ValueKey('session_screen')), findsOneWidget);
      expect(find.text('90:00'), findsOneWidget);
      await tester.tap(find.text('Pristabdyti'));
      await tester.pumpAndSettle();
      expect(find.text('Pristabdyta'), findsOneWidget);
      await tester.tap(find.text('Tęsti'));
      await tester.pumpAndSettle();
      expect(find.text('Masažas vyksta'), findsOneWidget);
      await tester.tap(find.text('Sustabdyti'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('choices_screen')), findsOneWidget);
      expect(find.byKey(const ValueKey('session_screen')), findsNothing);
      expect(find.text('Pradėti'), findsNothing);
      expect(bridge.commands, ['start', 'pause', 'resume', 'stop']);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('All eight choices have full accessible labels', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(MassageApp(bridge: FakeBridge()));
    await tester.pumpAndSettle();
    for (final massage in massages) {
      final choice = find.bySemanticsLabel(massage.label);
      await tester.scrollUntilVisible(choice, 200);
      expect(choice, findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox());
    handle.dispose();
  });
  testWidgets('A narrow screen with large text has no layout overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(MassageApp(bridge: FakeBridge()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Kalbėti'), 300);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Eight durations stay in two vertical columns without the old headings',
    (tester) async {
      await tester.pumpWidget(MassageApp(bridge: FakeBridge()));
      await tester.pumpAndSettle();
      expect(massages.length, 8);
      expect(find.text('Masažo laikmatis'), findsNothing);
      expect(find.text('Jūsų laikas ramybei'), findsNothing);
      for (final minutes in [30, 45, 60, 90]) {
        final left = find.byKey(
          ValueKey(
            'm$minutes'
            '_i1',
          ),
        );
        final right = find.byKey(
          ValueKey(
            'm$minutes'
            '_i5',
          ),
        );
        expect(
          tester.getTopLeft(left).dx,
          lessThan(tester.getTopLeft(right).dx),
        );
        expect(tester.getTopLeft(left).dy, tester.getTopLeft(right).dy);
      }
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Start failure returns to choices and explains the error', (
    tester,
  ) async {
    final bridge = FakeBridge()..failStart = true;
    await tester.pumpWidget(MassageApp(bridge: bridge));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('m30_i1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('choices_screen')), findsOneWidget);
    expect(find.text('Laikmačio paleisti nepavyko.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Delayed native start opens the session immediately and prevents a second start',
    (tester) async {
      final bridge = FakeBridge()..delayedStart = true;
      await tester.pumpWidget(MassageApp(bridge: bridge));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('m45_i1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('session_screen')), findsOneWidget);
      expect(find.text('45:00'), findsOneWidget);
      expect(bridge.commands, ['start']);
      bridge.state = const TimerSnapshot(
        phase: TimerPhase.running,
        id: 'm45_i1',
        remainingMs: 2699000,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Masažas vyksta'), findsOneWidget);
      await tester.tap(find.text('Sustabdyti'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('choices_screen')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'An existing session reopens on the timer screen and completion can be dismissed',
    (tester) async {
      final bridge = FakeBridge()
        ..state = const TimerSnapshot(
          phase: TimerPhase.paused,
          id: 'm60_i5',
          remainingMs: 120000,
        );
      await tester.pumpWidget(MassageApp(bridge: bridge));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('session_screen')), findsOneWidget);
      expect(find.text('Tęsti'), findsOneWidget);
      bridge.state = const TimerSnapshot(
        phase: TimerPhase.finished,
        id: 'm60_i5',
        remainingMs: 0,
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Grįžti į pasirinkimus'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      expect(find.byKey(const ValueKey('choices_screen')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('Active phone preview', (tester) async {
    tester.view.physicalSize = const Size(430, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MassageApp(bridge: FakeBridge()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('m30_i1')));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/session.png'),
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Phone preview', (tester) async {
    tester.view.physicalSize = const Size(430, 1360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MassageApp(bridge: FakeBridge()));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home.png'),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
