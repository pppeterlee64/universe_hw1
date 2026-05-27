import XCTest
import SwiftData
#if canImport(universetech_hw1_iOS)
@testable import universetech_hw1_iOS
#else
// @testable import YOUR_APP_NAME
#endif

// Mock URLProtocol to intercept and verify URL requests
final class MockURLProtocol: URLProtocol {
    static var lastRequest: URLRequest?
    
    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }
    
    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }
    
    override func startLoading() {
        MockURLProtocol.lastRequest = request
        
        // Simulate successful 200 OK with empty image Data
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "image/jpeg"]
        )!
        
        self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        self.client?.urlProtocol(self, didLoad: Data())
        self.client?.urlProtocolDidFinishLoading(self)
    }
    
    override func stopLoading() {}
}

final class NetworkSpeedTrackerTests: XCTestCase {
    var tracker: NetworkSpeedTracker!
    
    override func setUpWithError() throws {
        try super.setUpWithError()
        tracker = NetworkSpeedTracker()
        MockURLProtocol.lastRequest = nil
    }
    
    override func tearDownWithError() throws {
        tracker = nil
        try super.tearDownWithError()
    }
    
    @MainActor
    func testClearCache() async {
        let record = DomainSpeedRecord(domain: "test.com", time: 120)
        NetworkSpeedTracker.setLastResults([record])
        
        tracker.clearCache()
        
        XCTAssertTrue(NetworkSpeedTracker.lastResults.isEmpty)
    }
    
    func testURLCompositionCorrectness() async throws {
        // Given
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let mockSession = URLSession(configuration: config)
        let mockTracker = NetworkSpeedTracker(session: mockSession)
        
        // When: Pass isCompleteURL = false to run speed test
        let testDomain = "mytestdomain.org"
        _ = try? await mockTracker.downloadImg(domain: testDomain, isCompleteURL: false)
        
        // Then: Verify composed URL is correct (https://domain/test-img)
        XCTAssertNotNil(MockURLProtocol.lastRequest)
        XCTAssertEqual(MockURLProtocol.lastRequest?.url?.absoluteString, "https://mytestdomain.org/test-img")
    }
    
    func testDownloadSingleDomain() async throws {
        // Test with raw GitHub image download
        let testUrl = "https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain0/test-img.jpg"
        let time = try await tracker.downloadImg(domain: testUrl, isCompleteURL: true)
        XCTAssertGreaterThan(time, 0.0)
        
        let cachedData = await MainActor.run {
            NetworkSpeedTracker.loadedImages[testUrl]
        }
        XCTAssertNotNil(cachedData)
    }
    
    func testSequentialDownloadAndSwiftDataSaveLoad() async throws {
        let testUrls = [
            "https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain1/test-img.jpg",
            "https://raw.githubusercontent.com/pppeterlee64/universe_hw1/main/domain2/test-img.jpg"
        ]
        
        // Download full URLs
        let results = await tracker.downloadImg(domains: testUrls, isCompleteURL: true)
        
        XCTAssertEqual(results.count, 2)
        XCTAssertEqual(results[0].domain, testUrls[0])
        XCTAssertEqual(results[1].domain, testUrls[1])
        
        // Create an in-memory ModelContainer for testing
        let modelConfig = ModelConfiguration(isStoredInMemoryOnly: true)
        let testContainer = try ModelContainer(for: TestResultModel.self, configurations: modelConfig)
        
        let testName = "UnitTest_SpeedSave"
        try await tracker.set(testName: testName, records: results, container: testContainer)
        
        let loaded = try await tracker.get(testName: testName, container: testContainer)
        XCTAssertNotNil(loaded)
        XCTAssertEqual(loaded?.count, 2)
        
        if let first = loaded?.first, let last = loaded?.last {
            XCTAssertLessThanOrEqual(first.time, last.time)
        }
    }
}
