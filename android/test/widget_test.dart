import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:n3on_sniper_android/core/selftest.dart';

void main() {
  test('N3ON SNIPER Android core self-test suite passes completely', () {
    final raw = File('assets/config.json').readAsStringSync();
    final cfg = jsonDecode(raw) as Map<String, dynamic>;
    final results = runSelfTests(cfg);
    expect(results, isNotEmpty);
    for (final r in results) {
      expect(r.passed, isTrue, reason: '${r.name} failed: ${r.detail}');
    }
  });
}
