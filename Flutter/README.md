# Network Speed Tracker

A lightweight, performance-optimized utility to measure and cache network response times for specific domains in Flutter.

## Key Libraries Used & Rationale

*   **`dart:isolate` (`Isolate.run`)**: Offloads JSON parsing (encoding/decoding) and network requests to a background thread to prevent UI thread stutter (jank).
*   **`package:dio`**: A robust HTTP client used to download images. It provides clean APIs for timeouts (`sendTimeout`/`receiveTimeout`) and headers to bypass system caching (`Cache-Control: no-cache`).
*   **`package:hive`**: An ultra-fast, lightweight key-value database used to persist speed test results locally.
*   **`dart:convert`**: Handles encoding and decoding of test results into JSON format.
*   **`dart:typed_data`**: Provides `Uint8List` to temporarily cache downloaded image bytes in memory without writing them to disk.

## Usage Guide

Initialize Hive in your `main()` before calling the tracker:
```dart
await Hive.initFlutter();
await Hive.openBox<String>('speed_test_box');
```

### 1. Initialize Tracker
```dart
final tracker = NetworkSpeedTracker();
```

### 2. Measure Single Domain
```dart
// Returns download duration in milliseconds
final double time = await tracker.downloadImg('example.com');
```

### 3. Measure Domain Batch
```dart
final domains = ['google.com', 'github.com', 'example.com'];
final List<DomainSpeedRecord> results = await tracker.downloadImgBatch(domains);
```

### 4. Save and Retrieve Results
```dart
// Saves the results sorted by download time (fastest first)
await tracker.set('my_test_run', results);

// Retrieves and parses sorted results in a background isolate
final List<DomainSpeedRecord>? savedResults = await tracker.get('my_test_run');
```

### 5. Clear Cache
```dart
// Clears both memory cache (loadedImages/lastResults) and local Hive box
await tracker.clearCache();
```
