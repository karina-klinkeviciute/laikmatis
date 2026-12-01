import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'model.dart';
import 'platform_bridge.dart';

void main() => runApp(MassageApp(bridge: NativeTimerBridge()));

class MassageApp extends StatelessWidget {
  const MassageApp({super.key, required this.bridge});
  final TimerBridge bridge;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Masažo laikmatis',
    debugShowCheckedModeBanner: false,
    locale: const Locale('lt'),
    supportedLocales: const [Locale('lt')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ThemeData(
      fontFamily: 'MassageSans',
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff244d43),
        brightness: Brightness.light,
        primary: const Color(0xff244d43),
      ),
      scaffoldBackgroundColor: const Color(0xfff5f3ed),
      textTheme: const TextTheme(
        headlineLarge: TextStyle(fontSize: 34, fontWeight: FontWeight.w700),
        titleLarge: TextStyle(fontSize: 23, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(fontSize: 18, height: 1.45),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 60),
          textStyle: const TextStyle(
            fontFamily: 'MassageSans',
            fontSize: 19,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 60),
          textStyle: const TextStyle(fontFamily: 'MassageSans', fontSize: 18),
        ),
      ),
    ),
    home: TimerScreen(bridge: bridge),
  );
}

class TimerScreen extends StatefulWidget {
  const TimerScreen({super.key, required this.bridge});
  final TimerBridge bridge;
  @override
  State<TimerScreen> createState() => _TimerScreenState();
}

class _TimerScreenState extends State<TimerScreen> with WidgetsBindingObserver {
  TimerSnapshot _snapshot = const TimerSnapshot();
  Massage _selected = massages.first;
  Timer? _poller;
  bool _busy = false;
  bool _polling = false;
  bool _listening = false;
  bool _available = true;
  String? _message;
  String? _dismissedError;
  bool _pendingStart = false;
  bool _finishedDismissed = false;
  Timer? _startDeadline;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
    _poller = Timer.periodic(const Duration(seconds: 1), (_) => _refresh());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  @override
  void dispose() {
    _poller?.cancel();
    _startDeadline?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_polling || !_available) return;
    _polling = true;
    try {
      final next = await widget.bridge.snapshot();
      if (!mounted) return;
      setState(() {
        _snapshot = next;
        if (next.active) {
          _pendingStart = false;
          _finishedDismissed = false;
          _startDeadline?.cancel();
        }
        if (next.active ||
            (next.phase == TimerPhase.finished &&
                !_pendingStart &&
                !_finishedDismissed)) {
          _selected = massages.firstWhere(
            (m) => m.id == next.id,
            orElse: () => massages.first,
          );
        }
        if (next.error != null && next.error != _dismissedError) {
          _message = next.error;
        }
      });
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _available = false;
          _message = 'Ši programėlė skirta „Android“ ir „iPhone“ telefonams.';
        });
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message ?? 'Nepavyko nuskaityti laikmačio.';
        });
      }
    } finally {
      _polling = false;
    }
  }

  Future<bool> _run(String command, [Map<String, Object?>? arguments]) async {
    if (_busy) return false;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.bridge.command(command, arguments);
      await _refresh();
      return true;
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message ?? 'Veiksmas nepavyko. Bandykite dar kartą.';
        });
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _message = 'Paleiskite programėlę telefone.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
    return false;
  }

  Future<void> _start([Massage? massage]) async {
    if (_busy || _pendingStart || _snapshot.active) return;
    setState(() {
      if (massage != null) _selected = massage;
      _pendingStart = true;
      _finishedDismissed = true;
    });
    final success = await _run('start', {'id': _selected.id});
    if (!mounted) return;
    if (!success) {
      setState(() {
        _pendingStart = false;
      });
    } else if (_pendingStart) {
      _startDeadline = Timer(const Duration(seconds: 15), () {
        if (mounted && _pendingStart) {
          setState(() {
            _pendingStart = false;
            _message = 'Laikmatis neatsiliepia. Bandykite dar kartą.';
          });
        }
      });
    }
  }

  Future<void> _stop() async {
    if (_busy) return;
    if (_snapshot.phase == TimerPhase.finished) {
      setState(() {
        _finishedDismissed = true;
      });
      return;
    }
    await _run('stop');
  }

  Future<void> _listen() async {
    if (_busy || _listening) return;
    setState(() {
      _listening = true;
      _message = 'Klausau…';
    });
    try {
      final words = await widget.bridge.listen();
      if (!mounted) return;
      final command = parseVoiceCommand(words);
      setState(() {
        _message = words.isEmpty
            ? 'Komandos neišgirdau.'
            : 'Išgirdau: „$words“';
      });
      if (command == null) {
        await _run('speak', {
          'text':
              'Komandos nesupratau. Pasakykite, pavyzdžiui, pradėti arba kiek liko laiko.',
        });
        return;
      }
      switch (command.action) {
        case VoiceAction.select:
          if (_snapshot.active) {
            await _run('speak', {
              'text': 'Prieš keisdami masažą sustabdykite laikmatį.',
            });
          } else {
            await _start(command.massage!);
          }
        case VoiceAction.start:
          if (!_snapshot.active) await _start();
        case VoiceAction.pause:
          if (_snapshot.phase == TimerPhase.running) await _run('pause');
        case VoiceAction.resume:
          if (_snapshot.phase == TimerPhase.paused) await _run('resume');
        case VoiceAction.stop:
          if (_snapshot.active || _snapshot.phase == TimerPhase.finished) {
            await _stop();
          }
        case VoiceAction.remaining:
          await _run('remaining');
      }
    } on PlatformException catch (e) {
      if (mounted) {
        setState(() {
          _message = e.message ?? 'Balso atpažinimas nepasiekiamas.';
        });
      }
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _message = 'Balso valdymą išbandykite telefone.';
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _listening = false;
        });
      }
    }
  }

  String get _status => switch (_snapshot.phase) {
    TimerPhase.idle => 'Pasirinkite masažą',
    TimerPhase.preparing => 'Ruošiami balsiniai pranešimai…',
    TimerPhase.running => 'Masažas vyksta',
    TimerPhase.paused => 'Pristabdyta',
    TimerPhase.finished => 'Masažas baigtas',
  };

  bool get _showSession =>
      _pendingStart ||
      _snapshot.active ||
      (_snapshot.phase == TimerPhase.finished && !_finishedDismissed);

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && !_listening && _available;
    return PopScope(
      canPop: !_showSession,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Semantics(
                scopesRoute: true,
                explicitChildNodes: true,
                namesRoute: true,
                label: _showSession ? 'Masažo eiga' : 'Laiko pasirinkimas',
                child: ListView(
                  key: ValueKey(
                    _showSession ? 'session_screen' : 'choices_screen',
                  ),
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (_message != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: const Color(0xffffedc8),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _message!,
                                style: const TextStyle(
                                  fontSize: 17,
                                  color: Color(0xff493300),
                                ),
                              ),
                              TextButton(
                                onPressed: () => setState(() {
                                  _dismissedError = _snapshot.error;
                                  _message = null;
                                }),
                                child: const Text('Uždaryti pranešimą'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                    if (_showSession)
                      ..._sessionWidgets(context, enabled)
                    else ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final interval in [1, 5]) ...[
                            if (interval == 5) const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Semantics(
                                    header: true,
                                    child: Text(
                                      interval == 1
                                          ? 'Kas 1 min.'
                                          : 'Kas 5 min.',
                                      textAlign: TextAlign.center,
                                      style: Theme.of(
                                        context,
                                      ).textTheme.titleLarge,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  for (final massage in massages.where(
                                    (m) => m.interval == interval,
                                  ))
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 12,
                                      ),
                                      child: _MassageCard(
                                        key: ValueKey(massage.id),
                                        massage: massage,
                                        onTap: enabled
                                            ? () => _start(massage)
                                            : null,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    OutlinedButton.icon(
                      onPressed: enabled && !_pendingStart ? _listen : null,
                      icon: Icon(_listening ? Icons.hearing : Icons.mic_none),
                      label: Text(_listening ? 'Klausau…' : 'Kalbėti'),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _showSession
                          ? 'Sakykite „Pristabdyti“, „Tęsti“, „Sustabdyti“ arba „Kiek liko laiko?“'
                          : 'Paspauskite laiką ir masažas prasidės. Arba paspauskite „Kalbėti“ ir sakykite „Kairėje 45 minutės“ arba „90 minučių kas 5 minutes“.',
                      style: const TextStyle(fontSize: 16, height: 1.5),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _sessionWidgets(BuildContext context, bool enabled) {
    final preparing = _pendingStart || _snapshot.phase == TimerPhase.preparing;
    final finished = _snapshot.phase == TimerPhase.finished && !_pendingStart;
    final remaining = _pendingStart
        ? _selected.minutes * 60000
        : _snapshot.remainingMs;
    return [
      Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: const Color(0xffe1e9df),
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          children: [
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                preparing ? 'Ruošiami balsiniai pranešimai…' : _status,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              label: 'Likęs laikas',
              value: clockText(remaining),
              child: ExcludeSemantics(
                child: FittedBox(
                  child: Text(
                    clockText(remaining),
                    style: const TextStyle(
                      fontSize: 76,
                      fontWeight: FontWeight.w500,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _selected.label,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ],
        ),
      ),
      const SizedBox(height: 24),
      if (!finished) ...[
        FilledButton.icon(
          onPressed: enabled && !preparing
              ? () => _run(
                  _snapshot.phase == TimerPhase.paused ? 'resume' : 'pause',
                )
              : null,
          icon: Icon(
            _snapshot.phase == TimerPhase.paused
                ? Icons.play_arrow
                : Icons.pause,
          ),
          label: Text(
            _snapshot.phase == TimerPhase.paused ? 'Tęsti' : 'Pristabdyti',
          ),
        ),
        const SizedBox(height: 12),
      ],
      OutlinedButton.icon(
        onPressed: enabled && !_pendingStart ? _stop : null,
        icon: Icon(finished ? Icons.arrow_back : Icons.stop),
        label: Text(
          finished
              ? 'Grįžti į pasirinkimus'
              : preparing
              ? 'Atšaukti'
              : 'Sustabdyti',
        ),
      ),
      if (!preparing && !finished) ...[
        const SizedBox(height: 12),
        TextButton(
          onPressed: enabled ? () => _run('remaining') : null,
          style: TextButton.styleFrom(minimumSize: const Size(64, 56)),
          child: const Text(
            'Pasakyti likusį laiką',
            style: TextStyle(fontSize: 18),
          ),
        ),
      ],
    ];
  }
}

class _MassageCard extends StatelessWidget {
  const _MassageCard({super.key, required this.massage, this.onTap});
  final Massage massage;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Semantics(
    label: massage.label,
    hint: 'Pradėti masažą',
    button: true,
    enabled: onTap != null,
    onTap: onTap,
    child: ExcludeSemantics(
      child: Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: const Color(0xffcbcfc8), width: 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        massage.name,
                        style: const TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        massage.interval == 1 ? 'Kas minutę' : 'Kas 5 min.',
                        style: const TextStyle(fontSize: 17),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.play_circle_outline,
                  color: const Color(0xff244d43),
                  size: 28,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
