import 'package:flutter/services.dart';

enum ProactiveMode { off, daily, twice, sixHours, custom }

class ProactivePreferences {
  final ProactiveMode mode;
  final int start;
  final int end;
  final int interval;

  const ProactivePreferences({
    this.mode = ProactiveMode.off,
    this.start = 9 * 60,
    this.end = 20 * 60,
    this.interval = 6,
  });

  bool get enabled => mode != ProactiveMode.off;
  bool get isValid =>
      start >= 9 * 60 &&
      start <= 19 * 60 &&
      end >= 10 * 60 &&
      end <= 20 * 60 &&
      end - start >= 60 &&
      interval >= 6 &&
      interval <= 12;

  factory ProactivePreferences.fromNative(Map<Object?, Object?>? data) {
    if (data == null) return const ProactivePreferences();
    final rawMode = data['mode'];
    final mode = ProactiveMode.values.asNameMap()[rawMode];
    final start = data['start'];
    final end = data['end'];
    final interval = data['interval'];
    if (mode == null || start is! int || end is! int || interval is! int) {
      return const ProactivePreferences();
    }
    final value = ProactivePreferences(
      mode: mode, start: start, end: end, interval: interval,
    );
    return value.isValid ? value : const ProactivePreferences();
  }

  Map<String, Object> toNative() =>
      {'mode': mode.name, 'start': start, 'end': end, 'interval': interval};

  ProactivePreferences copyWith({ProactiveMode? mode, int? start, int? end, int? interval}) =>
      ProactivePreferences(
        mode: mode ?? this.mode, start: start ?? this.start,
        end: end ?? this.end, interval: interval ?? this.interval,
      );
}

class ProactiveNotifications {
  static const channel = MethodChannel('lembreai/proactive');
  const ProactiveNotifications._();

  static Future<ProactivePreferences> load() async =>
      ProactivePreferences.fromNative(await channel.invokeMapMethod<Object?, Object?>('load'));

  static Future<bool> configure(ProactivePreferences preferences) async {
    if (!preferences.isValid) return false;
    return (await channel.invokeMethod<bool>('configure', preferences.toNative())) ?? false;
  }

  static Future<void> markActivity() async {
    try {
      await channel.invokeMethod<void>('activity');
    } on MissingPluginException {
      // Other platforms do not run the Android suggestion scheduler.
    } on PlatformException {
      // Suggestions must not interfere with normal app use.
    }
  }

  static Future<bool> takeOpenRequest() async {
    try {
      return (await channel.invokeMethod<bool>('takeOpenRequest')) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
