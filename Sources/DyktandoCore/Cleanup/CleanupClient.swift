import Foundation

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, http)
    }
}

/// Cleans a transcript with one Messages API call. It never throws and never blocks the
/// paste on the network: on any problem it returns the raw transcript.
public struct CleanupClient: Sendable {
    public static let defaultTimeout: TimeInterval = 3

    public enum Failure: Equatable, Sendable {
        case missingAPIKey
        case timeout
        case http(status: Int, errorType: String?)
        case network(String)
        case badResponse(String)
        /// The reply was far longer than the transcript, so the model likely answered it.
        case suspiciousOutput
    }

    public struct Outcome: Equatable, Sendable {
        /// The text to paste: cleaned on success, the raw transcript otherwise.
        public let text: String
        public let failure: Failure?
        public let seconds: TimeInterval

        public var cleaned: Bool { failure == nil }
    }

    private let transport: any HTTPTransport
    private let timeout: TimeInterval

    public init(transport: any HTTPTransport = URLSessionTransport(), timeout: TimeInterval = defaultTimeout) {
        self.transport = transport
        self.timeout = timeout
    }

    public func clean(transcript: String, dictionary: [String], apiKey: String?) async -> Outcome {
        let started = Date()
        func outcome(_ text: String, _ failure: Failure?) -> Outcome {
            Outcome(text: text, failure: failure, seconds: Date().timeIntervalSince(started))
        }

        guard let apiKey, !apiKey.isEmpty else { return outcome(transcript, .missingAPIKey) }
        do {
            let request = try CleanupRequestBuilder.request(transcript: transcript, dictionary: dictionary, apiKey: apiKey)
            let (data, response) = try await sendWithTimeout(request)
            guard response.statusCode == 200 else {
                let errorType = CleanupRequestBuilder.errorType(from: data)
                return outcome(transcript, .http(status: response.statusCode, errorType: errorType))
            }
            let cleaned = try CleanupRequestBuilder.cleanedText(from: data)
            guard !Self.looksLikeAnAnswer(cleaned: cleaned, transcript: transcript) else {
                return outcome(transcript, .suspiciousOutput)
            }
            return outcome(cleaned, nil)
        } catch is TimeoutError {
            return outcome(transcript, .timeout)
        } catch let error as CleanupRequestBuilder.ResponseError {
            return outcome(transcript, .badResponse(String(describing: error)))
        } catch {
            return outcome(transcript, .network(error.localizedDescription))
        }
    }

    /// Cleanup only removes or lightly edits text, so a much longer reply is not a cleanup.
    static func looksLikeAnAnswer(cleaned: String, transcript: String) -> Bool {
        cleaned.count > transcript.count * 2 + 40
    }

    private struct TimeoutError: Error {}

    private func sendWithTimeout(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let transport = transport
        let timeout = timeout
        return try await withThrowingTaskGroup(of: (Data, HTTPURLResponse).self) { group in
            group.addTask { try await transport.send(request) }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                throw TimeoutError()
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw TimeoutError() }
            return first
        }
    }
}
