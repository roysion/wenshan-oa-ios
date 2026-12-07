import Foundation
import NIOCore

/// 在握手阶段按需读取定长 / 直到分隔符的数据。
/// 握手结束后必须从 pipeline 上移除，并取走剩余字节。
final class ByteStreamReader: ChannelInboundHandler, RemovableChannelHandler, @unchecked Sendable {
    typealias InboundIn = ByteBuffer
    typealias OutboundOut = ByteBuffer

    private var buffer = ByteBuffer()
    private var closed = false
    private var closeReason: String?

    private struct Waiter {
        let kind: Kind
        let promise: EventLoopPromise<ByteBuffer>
    }

    private enum Kind {
        case count(Int)
        case until(Data)
    }

    private var waiters: [Waiter] = []

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        var incoming = self.unwrapInboundIn(data)
        if buffer.readableBytes > 0 {
            buffer.writeBuffer(&incoming)
        } else {
            buffer = incoming
        }
        pump()
    }

    func channelInactive(context: ChannelHandlerContext) {
        closed = true
        failAll("连接已关闭")
        context.fireChannelInactive()
    }

    func errorCaught(context: ChannelHandlerContext, error: Error) {
        closed = true
        failAll(error.localizedDescription)
        context.fireErrorCaught(error)
    }

    private func failAll(_ reason: String) {
        let pending = waiters
        waiters.removeAll()
        for waiter in pending {
            waiter.promise.fail(DialerError.connectionFailed(reason))
        }
    }

    private func pump() {
        while let waiter = waiters.first {
            switch waiter.kind {
            case .count(let count):
                guard buffer.readableBytes >= count else { return }
                waiters.removeFirst()
                if let slice = buffer.readSlice(length: count) {
                    waiter.promise.succeed(slice)
                } else {
                    waiter.promise.fail(DialerError.connectionFailed("读取数据失败"))
                }
            case .until(let pattern):
                guard let range = find(pattern: pattern, in: buffer) else { return }
                waiters.removeFirst()
                let endOffset = range.lowerBound + pattern.count
                if let slice = buffer.readSlice(length: endOffset) {
                    waiter.promise.succeed(slice)
                } else {
                    waiter.promise.fail(DialerError.connectionFailed("读取数据失败"))
                }
            }
        }
    }

    private func find(pattern: Data, in buffer: ByteBuffer) -> Range<Int>? {
        let bytes = buffer.getBytes(at: buffer.readerIndex, length: buffer.readableBytes) ?? []
        guard !bytes.isEmpty, bytes.count >= pattern.count else { return nil }
        let haystack = [UInt8](bytes)
        let needle = [UInt8](pattern)
        let limit = haystack.count - needle.count
        if limit < 0 { return nil }
        for index in 0...limit {
            if haystack[index] == needle[0] {
                var matched = true
                for offset in 1..<needle.count where haystack[index + offset] != needle[offset] {
                    matched = false
                    break
                }
                if matched {
                    return index..<(index + needle.count)
                }
            }
        }
        return nil
    }

    func read(count: Int, on channel: Channel) -> EventLoopFuture<ByteBuffer> {
        channel.eventLoop.flatSubmit {
            let promise = channel.eventLoop.makePromise(of: ByteBuffer.self)
            if self.closed {
                promise.fail(DialerError.connectionFailed("连接已关闭"))
                return promise.futureResult
            }
            if self.buffer.readableBytes >= count {
                if let slice = self.buffer.readSlice(length: count) {
                    promise.succeed(slice)
                } else {
                    promise.fail(DialerError.connectionFailed("读取数据失败"))
                }
            } else {
                self.waiters.append(Waiter(kind: .count(count), promise: promise))
            }
            return promise.futureResult
        }
    }

    func read(until marker: Data, on channel: Channel) -> EventLoopFuture<ByteBuffer> {
        channel.eventLoop.flatSubmit {
            let promise = channel.eventLoop.makePromise(of: ByteBuffer.self)
            if self.closed {
                promise.fail(DialerError.connectionFailed("连接已关闭"))
                return promise.futureResult
            }
            if let range = self.find(pattern: marker, in: self.buffer) {
                let endOffset = range.lowerBound + marker.count
                if let slice = self.buffer.readSlice(length: endOffset) {
                    promise.succeed(slice)
                } else {
                    promise.fail(DialerError.connectionFailed("读取数据失败"))
                }
            } else {
                self.waiters.append(Waiter(kind: .until(marker), promise: promise))
            }
            return promise.futureResult
        }
    }

    /// 移除 handler 并取走尚未消费的字节
    func detach(from channel: Channel) -> EventLoopFuture<ByteBuffer> {
        channel.eventLoop.flatSubmit {
            var leftover = ByteBuffer()
            if self.buffer.readableBytes > 0, let slice = self.buffer.readSlice(length: self.buffer.readableBytes) {
                leftover = slice
            }
            return channel.pipeline.removeHandler(self).map { leftover }
        }
    }
}

extension ByteBuffer {
    func bytesArray() -> [UInt8] {
        guard let data = self.getBytes(at: self.readerIndex, length: self.readableBytes) else { return [] }
        return [UInt8](data)
    }

    func stringValue() -> String {
        guard let data = self.getBytes(at: self.readerIndex, length: self.readableBytes) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }
}
