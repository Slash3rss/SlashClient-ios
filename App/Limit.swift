import Foundation

/// The player's limit for everything the launcher downloads together, so that others at home have internet too.
enum Limit {
    static let key = "downloads", options = [0, 0.5, 1, 2, 5, 10, 25]
    /// Bytes per second; 0 for none.
    static var rate: Double { UserDefaults.standard.double(forKey: key) * 1_048_576 }

    /// Counts what came, in seconds of the clock it is asked with.
    struct Meter {
        private var free = 0.0

        /// How long to wait after `bytes` came at `now`. A quarter of a second goes at once.
        mutating func wait(_ bytes: Int, at now: Double, rate: Double) -> Double {
            guard rate > 0 else { return 0 }
            free = max(free, now - 0.25) + Double(bytes) / rate
            return max(0, free - now)
        }
    }

    // shortcut: a file that has begun keeps the way it began, and a profile taken from the account or by a code comes at full speed; send those here too when players ask
    static func download(_ url: URL) async throws -> (URL, URLResponse) {
        rate > 0 ? try await SlowDownloads.shared.get(url) : try await URLSession.shared.download(from: url)
    }
}

/// Downloads that rest after each piece, for URLSession has no limit of its own.
final class SlowDownloads: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = SlowDownloads()

    private struct Job { let out: FileHandle, done: CheckedContinuation<URLResponse, Error>; var failed: Error? }
    private let lock = NSLock()
    private var jobs: [Int: Job] = [:], meter = Limit.Meter()
    private var session: URLSession!

    override private init() {
        super.init()
        session = URLSession(configuration: .default, delegate: self, delegateQueue: nil)
    }

    /// The file in a temporary place, like URLSession.download gives it.
    func get(_ url: URL) async throws -> (URL, URLResponse) {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        do {
            let out = try FileHandle(forWritingTo: file), task = session.dataTask(with: url)
            defer { try? out.close() }
            let answer = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { (done: CheckedContinuation<URLResponse, Error>) in
                    lock.withLock { jobs[task.taskIdentifier] = Job(out: out, done: done) }
                    task.resume()
                }
            } onCancel: { task.cancel() }
            // a small file comes in one piece, and thousands of those would go past the limit if they did not wait too
            let wait = lock.withLock { meter.wait(0, at: ProcessInfo.processInfo.systemUptime, rate: Limit.rate) }
            try await Task.sleep(for: .seconds(wait))
            return (file, answer)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
    }

    func urlSession(_ session: URLSession, dataTask task: URLSessionDataTask, didReceive data: Data) {
        let out = lock.withLock { jobs[task.taskIdentifier]?.out }
        do { try out?.write(contentsOf: data) } catch {
            // a full phone: this is the reason to tell, not that the download was stopped
            lock.withLock { jobs[task.taskIdentifier]?.failed = error }
            return task.cancel()
        }
        let wait = lock.withLock { meter.wait(data.count, at: ProcessInfo.processInfo.systemUptime, rate: Limit.rate) }
        guard wait > 0 else { return }
        task.suspend()
        DispatchQueue.global().asyncAfter(deadline: .now() + wait) { task.resume() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let job = lock.withLock({ jobs.removeValue(forKey: task.taskIdentifier) }) else { return }
        if let problem = job.failed ?? error { job.done.resume(throwing: problem) } else if let answer = task.response { job.done.resume(returning: answer) } else { job.done.resume(throwing: URLError(.badServerResponse)) }
    }
}
