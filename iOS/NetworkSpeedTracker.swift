import Foundation
import SwiftData

struct DomainSpeedRecord: Codable, Identifiable, Equatable, Sendable {
    var id: String { domain }
    let domain: String
    let time: Int // ms
}

final class NetworkSpeedTracker: Sendable {
    static let defaultTimeout: TimeInterval = 10.0
    
    // Protect loadedImages and lastResults for safe async access, or run them on MainActor
    // Since UI uses loadedImages for testing, we perform read/write on MainActor for thread safety
    @MainActor
    private(set) static var loadedImages: [String: Data] = [:]
    
    // Store the results of the last download
    @MainActor
    private(set) static var lastResults: [DomainSpeedRecord] = []
    
    @MainActor
    static func setLastResults(_ results: [DomainSpeedRecord]) {
        NetworkSpeedTracker.lastResults = results
    }
    
    private let session: URLSession
    
    init(session: URLSession = .shared) {
        self.session = session
    }
    
    /// Clear memory cache
    @MainActor
    func clearCache() {
        NetworkSpeedTracker.loadedImages.removeAll()
        NetworkSpeedTracker.lastResults.removeAll()
    }
    
    /// Download single domain image, returns duration in ms
    /// isCompleteURL for testing
    func downloadImg(domain: String, isCompleteURL: Bool = false) async throws -> Double {
        let urlString: String
        if isCompleteURL {
            urlString = domain
        } else {
            urlString = "https://\(domain)/test-img"
        }
        
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        
        // Use reloadIgnoringLocalAndRemoteCacheData to bypass local/remote cache
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: NetworkSpeedTracker.defaultTimeout)
        request.httpMethod = "GET"
        
        let clock = ContinuousClock()
        var downloadData: Data?
        
        let elapsed = try await clock.measure {
            let (data, response) = try await self.session.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
                throw URLError(.badServerResponse)
            }
            downloadData = data
        }
        
        let timeInMs = Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000
        
        if let data = downloadData {
            await MainActor.run {
                NetworkSpeedTracker.loadedImages[domain] = data
            }
        }
        
        return timeInMs
    }
    
    /// Download domain array sequentially and store results in lastResults
    /// isCompleteURL for testing
    func downloadImg(domains: [String], isCompleteURL: Bool = false, timeout: TimeInterval = NetworkSpeedTracker.defaultTimeout) async -> [DomainSpeedRecord] {
        var results: [DomainSpeedRecord] = []
        
        for domain in domains {
            do {
                // Limit download duration with task group timeout
                let time = try await withThrowingTaskGroup(of: Double.self) { group in
                    group.addTask {
                        return try await self.downloadImg(domain: domain, isCompleteURL: isCompleteURL)
                    }
                    
                    group.addTask {
                        try await Task.sleep(for: .seconds(timeout))
                        throw URLError(.timedOut)
                    }
                    
                    guard let firstResult = try await group.next() else {
                        throw URLError(.unknown)
                    }
                    group.cancelAll()
                    return firstResult
                }
                
                results.append(DomainSpeedRecord(domain: domain, time: Int(round(time))))
            } catch {
                print("Failed or timed out downloading \(domain): \(error)")
                // Record timeout duration in case of failure or timeout
                results.append(DomainSpeedRecord(domain: domain, time: Int(timeout * 1000)))
            }
        }
        
        let finalResults = results
        await MainActor.run {
            NetworkSpeedTracker.lastResults = finalResults
        }
        
        return results
    }
    
    /// Save results to SwiftData, sorted by time, using the provided ModelContainer
    func set(testName: String, records: [DomainSpeedRecord], container: ModelContainer) async throws {
        let actor = SpeedTestDatabaseActor(modelContainer: container)
        try await actor.set(testName: testName, results: records)
    }
    
    /// Get results from SwiftData by test name using the provided ModelContainer
    func get(testName: String, container: ModelContainer) async throws -> [DomainSpeedRecord]? {
        let actor = SpeedTestDatabaseActor(modelContainer: container)
        return try await actor.get(testName: testName)
    }
}

@ModelActor
actor SpeedTestDatabaseActor {
    func get(testName: String) throws -> [DomainSpeedRecord]? {
        let descriptor = FetchDescriptor<TestResultModel>(
            predicate: #Predicate { $0.testName == testName }
        )
        let results = try modelContext.fetch(descriptor)
        return results.first?.results
    }
    
    func set(testName: String, results: [DomainSpeedRecord]) throws {
        let sortedResults = results.sorted { $0.time < $1.time }
        
        let descriptor = FetchDescriptor<TestResultModel>(
            predicate: #Predicate { $0.testName == testName }
        )
        let existing = try modelContext.fetch(descriptor)
        
        if let existingModel = existing.first {
            existingModel.results = sortedResults
            existingModel.createdAt = Date()
        } else {
            let newModel = TestResultModel(testName: testName, results: sortedResults)
            modelContext.insert(newModel)
        }
        try modelContext.save()
    }
}
