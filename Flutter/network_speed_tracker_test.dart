import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:universetech_hw1_flutter/features/speed_test/network_speed_tracker.dart';

void main() {
  late Directory tempDir;
  late NetworkSpeedTracker tracker;

  setUp(() async {
    // 建立臨時資料夾供 Hive 使用
    tempDir = await Directory.systemTemp.createTemp('hive_test_');
    Hive.init(tempDir.path);
    // 開啟 box 讓 tracker 可以同步存取
    await Hive.openBox<String>('speed_test_box');
    tracker = NetworkSpeedTracker();
  });

  tearDown(() async {
    // 關閉並刪除臨時資料夾
    await Hive.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('testClearCache 清除快取與本地 Box', () async {
    // Given
    NetworkSpeedTracker.lastResults = [
      const DomainSpeedRecord(domain: 'test.com', time: 120),
    ];
    NetworkSpeedTracker.loadedImages['test.com'] = Uint8List.fromList([1, 2, 3]);
    final box = Hive.box<String>('speed_test_box');
    await box.put('some_test', 'some_data');

    // When
    await tracker.clearCache();

    // Then
    expect(NetworkSpeedTracker.lastResults, isEmpty);
    expect(NetworkSpeedTracker.loadedImages, isEmpty);
    expect(box.isEmpty, true);
  });

  test('testURLCompositionCorrectness 網址合成正確性', () {
    // isCompleteURL = false
    final url1 = NetworkSpeedTracker.getUrl('mytestdomain.org', isCompleteURL: false);
    expect(url1, 'https://mytestdomain.org/test-img');

    // isCompleteURL = true
    final url2 = NetworkSpeedTracker.getUrl('https://mytestdomain.org/test-img', isCompleteURL: true);
    expect(url2, 'https://mytestdomain.org/test-img');
  });

  test('testDownloadSingleDomain 單一網域下載與記憶體快取', () async {
    const testUrl = 'https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain0/test-img.jpg';
    
    // When
    final time = await tracker.downloadImg(testUrl, isCompleteURL: true);
    
    // Then
    expect(time, greaterThan(0.0));
    final cachedData = NetworkSpeedTracker.loadedImages[testUrl];
    expect(cachedData, isNotNull);
    expect(cachedData, isNotEmpty);
  });

  test('testSequentialDownloadAndHiveSaveLoad 批量下載、排序儲存與讀取', () async {
    final testUrls = [
      'https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain1/test-img.jpg',
      'https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain2/test-img.jpg',
    ];

    // 1. 批量下載
    final results = await tracker.downloadImgBatch(testUrls, isCompleteURL: true);

    expect(results.length, 2);
    expect(results[0].domain, testUrls[0]);
    expect(results[1].domain, testUrls[1]);

    // 2. 儲存與讀取，驗證排序
    const testName = 'UnitTest_SpeedSave';
    await tracker.set(testName);

    final loaded = await tracker.get(testName);
    expect(loaded, isNotNull);
    expect(loaded!.length, 2);

    final first = loaded[0];
    final second = loaded[1];
    // 必須為升冪排序
    expect(first.time, lessThanOrEqualTo(second.time));
  });
}
