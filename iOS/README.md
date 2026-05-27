# NetworkSpeedTracker

A lightweight, async/await-based Swift utility designed to measure network download speeds for domain targets, persist test records using SwiftData asynchronously, and optimize UI image rendering.

## Features

- **Sequential Network Speed Test**: Download assets from multiple domains sequentially and calculate latency in milliseconds (`ms`).
- **Thread-Safe SwiftData Storage**: Implemented via Swift 6 `@ModelActor` (`SpeedTestDatabaseActor`) to perform database reads and writes asynchronously on background threads, ensuring no thread contention.
- **Image Downsampling & Pre-decoding**: Integrated using Apple's `ImageIO` framework to scale down image assets on a background thread and pre-cache them, preventing main-thread lag when rendering.

## Requirements

- iOS 17.0+ / macOS 14.0+
- Swift 6.0+
- SwiftData

## Usage

### 1. Initialize and Run Speed Test

Instantiate the tracker and measure download speeds for a list of URLs/domains:

```swift
let tracker = NetworkSpeedTracker()

// Measures speeds and stores data locally in memory
let results = await tracker.downloadImg(
    domains: ["domain1.com", "domain2.com"],
    isCompleteURL: false,
    timeout: 5.0
)
```

### 2. Save Test Results to SwiftData (Async)

Save your speed test records safely to your database using the shared `ModelContainer`:

```swift
try await tracker.set(
    testName: "SpeedTest_July",
    records: results,
    container: modelContainer
)
```

### 3. Fetch Test Results from SwiftData (Async)

Retrieve saved records asynchronously by test name:

```swift
if let savedRecords = try await tracker.get(
    testName: "SpeedTest_July",
    container: modelContainer
) {
    for record in savedRecords {
        print("\(record.domain): \(record.time) ms")
    }
}
```

## Unit Testing

Includes `NetworkSpeedTrackerTests` utilizing `MockURLProtocol` to intercept network requests, enabling complete unit testing offline without touching the live network.
