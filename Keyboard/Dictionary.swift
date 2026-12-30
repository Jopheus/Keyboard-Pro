//
//  Dictionary.swift
//  Reads the word files of the language packs (made by scripts/make_languages.py).
//
//  iOS closes keyboards that use too much memory, so a file is never loaded
//  whole: it is memory-mapped, and entries are found by binary search.
//

import Foundation

/// A text file with one "key<tab>value" per line, sorted by the bytes of the key.
final class SortedLines {
    private let data: NSData                    // keeps the mapped file alive
    private let bytes: UnsafeRawBufferPointer
    private static let newline: UInt8 = 10
    private static let tab: UInt8 = 9

    init?(url: URL?) {
        guard let url = url,
              let data = try? NSData(contentsOf: url, options: .mappedIfSafe),
              data.length > 0 else { return nil }
        self.data = data
        bytes = UnsafeRawBufferPointer(start: data.bytes, count: data.length)
    }

    /// The value stored for exactly this key.
    func value(for key: [UInt8]) -> String? {
        let query = key + [Self.tab]
        let start = lowerBound(query)
        guard matches(query, at: start) else { return nil }
        return String(decoding: bytes[(start + query.count)..<lineEnd(from: start)], as: UTF8.self)
    }

    func hasKey(withPrefix prefix: [UInt8]) -> Bool {
        matches(prefix, at: lowerBound(prefix))
    }

    /// Calls `body` with every entry whose key starts with `prefix`.
    func forEach(prefix: [UInt8], _ body: (_ key: String, _ value: String) -> Void) {
        var start = lowerBound(prefix)
        while matches(prefix, at: start) {
            let end = lineEnd(from: start)
            if let split = bytes[start..<end].firstIndex(of: Self.tab) {
                body(String(decoding: bytes[start..<split], as: UTF8.self),
                     String(decoding: bytes[(split + 1)..<end], as: UTF8.self))
            }
            start = end + 1
        }
    }

    private func matches(_ query: [UInt8], at start: Int) -> Bool {
        guard start + query.count <= bytes.count else { return false }
        for i in 0..<query.count where bytes[start + i] != query[i] { return false }
        return true
    }

    private func lineEnd(from start: Int) -> Int {
        var i = start
        while i < bytes.count, bytes[i] != Self.newline { i += 1 }
        return i
    }

    /// Where the first line that is not before `query` starts (the file's end if none).
    private func lowerBound(_ query: [UInt8]) -> Int {
        var low = 0
        var high = bytes.count
        while low < high {
            var start = (low + high) / 2
            while start > low, bytes[start - 1] != Self.newline { start -= 1 }
            if isLine(at: start, before: query) {
                low = min(lineEnd(from: start) + 1, bytes.count)
            } else {
                high = start
            }
        }
        return low
    }

    private func isLine(at start: Int, before query: [UInt8]) -> Bool {
        for i in 0..<query.count {
            guard start + i < bytes.count else { return true }
            let byte = bytes[start + i]
            if byte != query[i] { return byte < query[i] }
        }
        return false
    }
}
