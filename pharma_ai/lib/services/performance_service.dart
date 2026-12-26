import 'package:firebase_performance/firebase_performance.dart';

/// Firebase Performance Monitoring helper for custom traces (`app_startup`, `medicine_search`).
class PerformanceService {
  PerformanceService({this._performance});

  final FirebasePerformance? _performance;

  FirebasePerformance? get _client {
    try {
      return _performance ?? FirebasePerformance.instance;
    } catch (_) {
      return null;
    }
  }

  Future<Trace?> startTrace(String name) async {
    try {
      final trace = _client?.newTrace(name);
      if (trace != null) {
        await trace.start();
      }
      return trace;
    } catch (_) {
      return null;
    }
  }

  Future<void> stopTrace(
    Trace? trace, {
    Map<String, String> attributes = const {},
    Map<String, int> metrics = const {},
  }) async {
    if (trace == null) return;
    try {
      attributes.forEach(trace.putAttribute);
      metrics.forEach(trace.setMetric);
      await trace.stop();
    } catch (_) {
      // Ignore telemetry failures.
    }
  }
}
