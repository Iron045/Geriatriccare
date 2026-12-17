import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';

/// Keeps a single alarm playing regardless of how many SOS alerts are waiting.
class SosAlarm extends StatefulWidget {
  const SosAlarm({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<SosAlarm> createState() => _SosAlarmState();
}

class _SosAlarmState extends State<SosAlarm> {
  AudioPlayer? _player;
  Future<void> _audioWork = Future<void>.value();
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    if (widget.active) _sync();
  }

  @override
  void didUpdateWidget(SosAlarm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _sync();
  }

  void _sync() {
    _audioWork = _audioWork.then((_) async {
      if (!mounted) return;
      try {
        if (widget.active && !_playing) {
          final player = _player ??= AudioPlayer();
          await player.setReleaseMode(ReleaseMode.loop);
          await player.play(
            AssetSource('audio/sos_alarm.wav'),
            ctx: AudioContext(
              android: const AudioContextAndroid(
                usageType: AndroidUsageType.alarm,
                contentType: AndroidContentType.sonification,
              ),
            ),
          );
          _playing = true;
        } else if (!widget.active && _playing) {
          await _player!.stop();
          _playing = false;
        }
      } catch (error, stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'SOS',
            context: ErrorDescription('khi phát hoặc dừng âm báo'),
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    unawaited(
      _audioWork
          .then((_) async {
            await _player?.dispose();
          })
          .catchError((Object error, StackTrace stackTrace) {
            FlutterError.reportError(
              FlutterErrorDetails(
                exception: error,
                stack: stackTrace,
                library: 'SOS',
              ),
            );
          }),
    );
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
