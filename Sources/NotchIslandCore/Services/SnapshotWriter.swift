import Foundation

/// Coalesce bursts, and only retire files once the replacement index is durable.
@MainActor
final class SnapshotWriter<Value: Encodable & Sendable> {
    private let queue = DispatchQueue(label: "NotchIsland.snapshot", qos: .utility)
    private let url: URL
    private var pending: Task<Void, Never>?
    private var latest: Value?
    private var retired = Set<URL>()
    var onFailure: (@MainActor () -> Void)?

    init(_ url: URL) { self.url = url }

    func retire(_ file: URL) { retired.insert(file) }

    func save(_ value: Value, immediately: Bool = false) {
        latest = value
        if immediately { flush(); return }
        guard pending == nil else { return }
        pending = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            self?.submit()
        }
    }

    private func submit() {
        pending = nil
        guard let value = latest else { return }
        latest = nil
        let files = retired
        retired.removeAll()
        queue.async { [url, onFailure] in
            do {
                try JSONEncoder().encode(value).write(to: url, options: .atomic)
                for file in files where FileManager.default.fileExists(atPath: file.path) {
                    try FileManager.default.removeItem(at: file)
                }
            } catch {
                Task { @MainActor in onFailure?() }
            }
        }
    }

    func flush() {
        pending?.cancel()
        submit()
        queue.sync {}
    }
}
