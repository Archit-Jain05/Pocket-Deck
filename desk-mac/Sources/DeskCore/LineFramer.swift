import Foundation

public struct ProtocolError: Error, Equatable {
    public let message: String
    public init(_ message: String) { self.message = message }
}

/// Splits a byte stream into UTF-8 lines on "\n", dropping a trailing "\r".
/// A line longer than 1 MiB is a protocol error.
public final class LineFramer {
    public static let maxLine = 1_048_576
    private var buffer = Data()

    public init() {}

    public func push(_ chunk: Data) throws -> [String] {
        var lines: [String] = []
        var rest = chunk[...]
        while true {
            guard let nl = rest.firstIndex(of: 0x0A) else {
                if buffer.count + rest.count > Self.maxLine { throw ProtocolError("Line longer than 1 MiB.") }
                buffer.append(contentsOf: rest)
                return lines
            }
            let part = rest[rest.startIndex..<nl]
            if buffer.count + part.count > Self.maxLine { throw ProtocolError("Line longer than 1 MiB.") }
            buffer.append(contentsOf: part)
            if buffer.last == 0x0D { buffer.removeLast() }
            lines.append(String(decoding: buffer, as: UTF8.self))
            buffer.removeAll(keepingCapacity: true)
            rest = rest[rest.index(after: nl)...]
        }
    }
}
