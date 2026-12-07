import CSpaceyCore
import Foundation

/// The real cleaner: the Rust core behind `spacey_core.h`.
///
/// Core calls block (a scan takes seconds), so they run on a dedicated dispatch queue rather
/// than Swift's cooperative pool, and are bridged back with continuations. Progress arrives
/// on core threads; handlers must be thread-safe (they are `@Sendable`).
public final class RustBackend: CleanerBackend {
    /// Where the old Tauri app kept state.json, so history carries over.
    public static var defaultStateDirectory: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return support.appendingPathComponent("com.rakshit087.spacey", isDirectory: true)
    }

    /// Version of the linked core, e.g. "0.2.0" ("stub" when the Rust library was not built).
    public static var coreVersion: String { String(cString: spacey_core_version()) }

    private let queue = DispatchQueue(label: "com.rakshit087.spacey.core", qos: .userInitiated,
                                      attributes: .concurrent)

    public init(stateDirectory: URL = RustBackend.defaultStateDirectory) {
        let status = stateDirectory.path.withCString { spacey_init($0) }
        if status != 0 {
            // The core then answers every call with an error the UI shows.
            NSLog("Spacey: core could not open %@ (status %d)", stateDirectory.path, status)
        }
    }

    public func state() async throws -> SpaceyState {
        try await call(SpaceyState.self) { spacey_get_state() }
    }

    public func scan(progress: @escaping @Sendable (ScanProgress) -> Void) async throws -> CleanReport {
        let box = ProgressBox(decoding: ScanProgress.self, handler: progress)
        return try await withTaskCancellationHandler {
            try await call(CleanReport.self) {
                box.withContext { spacey_scan(progressTrampoline, $0) }
            }
        } onCancel: {
            spacey_cancel()
        }
    }

    public func clean(excluding: Set<String>,
                      progress: @escaping @Sendable (CleanProgress) -> Void) async throws -> CleanResult {
        let data = try JSONEncoder().encode(excluding.sorted())
        let exclusions = String(decoding: data, as: UTF8.self)
        let box = ProgressBox(decoding: CleanProgress.self, handler: progress)
        return try await call(CleanResult.self) {
            exclusions.withCString { json in
                box.withContext { spacey_clean(json, progressTrampoline, $0) }
            }
        }
    }

    public func cancel() {
        spacey_cancel()
    }

    // MARK: - Plumbing

    private func call<T: Decodable & Sendable>(
        _ type: T.Type,
        _ body: @escaping @Sendable () -> UnsafeMutablePointer<CChar>?
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard let pointer = body() else {
                    continuation.resume(throwing: CleanerError("The cleaner returned no response."))
                    return
                }
                defer { spacey_string_free(pointer) }
                let data = Data(bytes: pointer, count: strlen(pointer))
                continuation.resume(with: Result { try Self.decodeEnvelope(T.self, from: data) })
            }
        }
    }

    static func decodeEnvelope<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let envelope: Envelope<T>
        do {
            envelope = try decoder().decode(Envelope<T>.self, from: data)
        } catch {
            throw CleanerError("The cleaner sent an unreadable response: \(error.localizedDescription)")
        }
        if let message = envelope.error { throw CleanerError(message) }
        guard let value = envelope.ok else { throw CleanerError("The cleaner sent an empty response.") }
        return value
    }

    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return decoder
    }
}

private struct Envelope<T: Decodable>: Decodable {
    var ok: T?
    var error: String?
}

/// Carries a typed progress handler through the core's `void *ctx`.
private final class ProgressBox: @unchecked Sendable {
    // Immutable after init; the handler itself is @Sendable.
    private let deliver: @Sendable (Data) -> Void

    init<T: Decodable>(decoding type: T.Type, handler: @escaping @Sendable (T) -> Void) {
        deliver = { data in
            if let value = try? RustBackend.decoder().decode(T.self, from: data) { handler(value) }
        }
    }

    func receive(_ json: UnsafePointer<CChar>) {
        deliver(Data(bytes: json, count: strlen(json)))
    }

    /// Passes a retained pointer to `self` for the duration of `body`.
    func withContext<R>(_ body: (UnsafeMutableRawPointer) -> R) -> R {
        let context = Unmanaged.passRetained(self)
        defer { context.release() }
        return body(context.toOpaque())
    }
}

private func progressTrampoline(_ json: UnsafePointer<CChar>?, _ context: UnsafeMutableRawPointer?) {
    guard let json, let context else { return }
    Unmanaged<ProgressBox>.fromOpaque(context).takeUnretainedValue().receive(json)
}
