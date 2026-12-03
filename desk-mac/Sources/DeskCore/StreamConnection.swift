import Foundation

/// A phone over a pair of byte streams: Bluetooth's L2CAP channel hands Desk
/// exactly that. Lines in go to the hub; messages out queue until the stream
/// has room. `keep` holds whatever owns the streams (the channel closes when
/// it's let go). Wireless by default, so the hub won't pair over it.
public final class StreamConnection: NSObject, Connection, StreamDelegate {
    public let id: String
    public let overNetwork: Bool
    private let input: InputStream
    private let output: OutputStream
    private let keep: AnyObject?
    private let runLoop: RunLoop
    private let framer = LineFramer()
    private weak var hub: Hub?
    private var pending = Data()
    private var finished = false
    public var onFinished: (() -> Void)?

    /// More than this waiting to go out: the phone has stopped reading.
    static let backlog = 8 << 20

    public init(id: String, input: InputStream, output: OutputStream, keep: AnyObject? = nil, overNetwork: Bool = true, hub: Hub, runLoop: RunLoop = .main) {
        self.id = id
        self.overNetwork = overNetwork
        self.input = input
        self.output = output
        self.keep = keep
        self.hub = hub
        self.runLoop = runLoop
    }

    public func start() {
        for s in [input, output] as [Stream] {
            s.delegate = self
            s.schedule(in: runLoop, forMode: .default)
            s.open()
        }
    }

    public func send(_ m: Msg) {
        guard !finished else { return }
        pending.append(Protocol.encode(m))
        if pending.count > Self.backlog { return close() }
        flush()
    }

    public func close() { finish() }

    public func stream(_ s: Stream, handle event: Stream.Event) {
        switch event {
        case .hasBytesAvailable: read()
        case .hasSpaceAvailable: flush()
        case .endEncountered, .errorOccurred: finish()
        default: break
        }
    }

    private func read() {
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        while !finished, input.hasBytesAvailable {
            let n = input.read(&buffer, maxLength: buffer.count)
            guard n > 0 else { return n < 0 ? finish() : () }
            do {
                for line in try framer.push(Data(buffer[0..<n])) { hub?.onLine(self, line) }
            } catch {
                return finish() // a line over 1 MiB: protocol error
            }
        }
    }

    private func flush() {
        while !finished, !pending.isEmpty, output.hasSpaceAvailable {
            let n = pending.withUnsafeBytes { output.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: $0.count) }
            guard n > 0 else { return n < 0 ? finish() : () }
            pending.removeFirst(n)
        }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        for s in [input, output] as [Stream] {
            s.delegate = nil
            s.close()
            s.remove(from: runLoop, forMode: .default)
        }
        pending = Data()
        hub?.onClosed(self)
        onFinished?()
    }
}
