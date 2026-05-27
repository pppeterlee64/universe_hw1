import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:hive/hive.dart';

class DomainSpeedRecord {
  final String domain;
  final int time; // ms

  const DomainSpeedRecord({
    required this.domain,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
        'domain': domain,
        'time': time,
      };

  factory DomainSpeedRecord.fromJson(Map<String, dynamic> json) =>
      DomainSpeedRecord(
        domain: json['domain'] as String,
        time: json['time'] as int,
      );
}

class NetworkSpeedTracker {
  static const String _boxName = 'speed_test_box'; // ignore: avoid_magic_literals
  static const double defaultTimeoutMs = 5000.0; // ignore: avoid_magic_literals

  // Memory cache for loaded images, aligned with iOS loadedImages design to avoid disk I/O
  static final Map<String, Uint8List> loadedImages = {};

  // Stores the last download results, aligned with iOS lastResults design
  static List<DomainSpeedRecord> lastResults = [];

  Box<String> get _box => Hive.box<String>(_boxName);

  /// Clear memory cache and local Box cache
  Future<void> clearCache() async {
    loadedImages.clear();
    lastResults.clear();
    await _box.clear();
  }

  /// Helper to build request URL, aligned with iOS URL rules for easier unit tests
  static String getUrl(String domain, {required bool isCompleteURL}) {
    return isCompleteURL ? domain : 'https://$domain/test-img'; // ignore: avoid_magic_literals
  }

  /// 1. Download image in background without saving, returns download duration in ms
  Future<double> downloadImg(String domain, {bool isCompleteURL = false}) async {
    final urlString = getUrl(domain, isCompleteURL: isCompleteURL);
    
    // Perform Dio get request inside background Isolate
    final result = await Isolate.run(() async {
      final dio = Dio();
      final stopwatch = Stopwatch()..start();
      try {
        final response = await dio.get<List<int>>(
          urlString,
          options: Options(
            responseType: ResponseType.bytes,
            headers: {'Cache-Control': 'no-cache'}, // ignore: avoid_magic_literals
            sendTimeout: const Duration(seconds: 5), // ignore: avoid_magic_literals
            receiveTimeout: const Duration(seconds: 5), // ignore: avoid_magic_literals
          ),
        );
        stopwatch.stop();
        final bytes = response.data != null ? Uint8List.fromList(response.data!) : null;
        return (stopwatch.elapsedMilliseconds.toDouble(), bytes);
      } catch (_) {
        stopwatch.stop();
        return (defaultTimeoutMs, null);
      }
    });

    final time = result.$1;
    final bytes = result.$2;
    if (bytes != null) {
      loadedImages[domain] = bytes;
    }
    return time;
  }

  /// Download a list of domains and store results in lastResults, aligned with iOS design
  Future<List<DomainSpeedRecord>> downloadImgBatch(
    List<String> domains, {
    bool isCompleteURL = false,
    double timeoutSeconds = 10.0,
  }) async {
    final List<DomainSpeedRecord> results = [];
    for (final domain in domains) {
      try {
        final Future<double> downloadFuture = downloadImg(domain, isCompleteURL: isCompleteURL);
        final Future<double> timeoutFuture = Future.delayed(
          Duration(milliseconds: (timeoutSeconds * 1000).toInt()),
          () => throw Exception('Timed out'),
        );
        final time = await Future.any([downloadFuture, timeoutFuture]);
        results.add(DomainSpeedRecord(domain: domain, time: time.round()));
      } catch (_) {
        results.add(DomainSpeedRecord(domain: domain, time: (timeoutSeconds * 1000).toInt()));
      }
    }
    lastResults = results;
    return results;
  }

  /// 2. Save results sorted by download duration ascending
  Future<void> set(String testName, [List<DomainSpeedRecord>? results]) async {
    final targetResults = results ?? lastResults;
    final jsonString = await Isolate.run(() {
      final sorted = List<DomainSpeedRecord>.from(targetResults)
        ..sort((a, b) => a.time.compareTo(b.time));
      final jsonList = sorted.map((e) => e.toJson()).toList();
      return jsonEncode(jsonList);
    });

    await _box.put(testName, jsonString);
  }

  /// 3. Retrieve results by test name
  Future<List<DomainSpeedRecord>?> get(String testName) async {
    final jsonString = _box.get(testName);
    if (jsonString == null) return null;

    return await Isolate.run(() {
      final List<dynamic> decoded = jsonDecode(jsonString) as List<dynamic>;
      return decoded
          .map((e) => DomainSpeedRecord.fromJson(e as Map<String, dynamic>))
          .toList();
    });
  }
}
