import Foundation
import OSLog

/// One outstanding probe at most. No user content is recorded.
enum MainThreadMonitor {
    static func start() -> Task<Void, Never> {
        Task.detached(priority: .utility) {
            let log = Logger(subsystem: "NotchIsland", category: "responsiveness")
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { break }
                let start = DispatchTime.now()
                let deadline = Task {
                    try await Task.sleep(for: .seconds(3))
                    log.error("Main thread unresponsive for 3 seconds")
                }
                await MainActor.run { deadline.cancel() }
                let ms = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
                if ms >= 3000 { log.notice("Main thread recovered after \(ms) ms") }
            }
        }
    }
}
