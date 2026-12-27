import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class ReadingSize {
  static const storage = FlutterSecureStorage();
  static const key = 'agenda_reading_size';
  static const labels = ['صغير', 'متوسط', 'كبير'];
  static const factors = [0.9, 1.0, 1.16];
  static final index = ValueNotifier<int>(1);

  static Future<void> load() async {
    try {
      final value = int.tryParse(await storage.read(key: key) ?? '');
      if (value != null && value >= 0 && value < factors.length) index.value = value;
    } catch (_) {
      // Keep the system size when device storage is unavailable.
    }
  }

  static Future<void> save(int value) async {
    await storage.write(key: key, value: value.toString());
    index.value = value;
  }
}

class ReadingScaler extends TextScaler {
  final TextScaler system;
  final double factor;
  const ReadingScaler(this.system, this.factor);

  @override
  double scale(double fontSize) => system.scale(fontSize) * factor;

  @override
  double get textScaleFactor => scale(14) / 14;
}
