// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// A document's text as the editor works on it: plain "\n" line endings, with what is needed
/// to write it back the way it was.
struct SourceText {
    var text: String
    private var lineEnding = "\n"
    /// The invisible marker some Windows editors start a file with.
    private var byteOrderMark = Data()
    /// Older encodings are shown as well as we can, but saving them could garble the file.
    private(set) var canEdit = true

    init(_ data: Data, decode: (Data) -> String) {
        canEdit = String(data: data, encoding: .utf8) != nil
        let mark = Data([0xEF, 0xBB, 0xBF])
        if data.starts(with: mark) { byteOrderMark = mark }
        let raw = decode(data.dropFirst(byteOrderMark.count))
        if let end = raw.rangeOfCharacter(from: CharacterSet(charactersIn: "\r\n")) {
            lineEnding = raw.contains("\r\n") ? "\r\n" : String(raw[end])
        }
        text = raw.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    var data: Data {
        byteOrderMark + Data((lineEnding == "\n" ? text : text.replacingOccurrences(of: "\n", with: lineEnding)).utf8)
    }
}

/// Coordinated writing. These calls block, so use them off the main thread.
enum FileWriter {
    enum Outcome: Equatable { case saved(modified: Date?), changedElsewhere, missing }

    /// Writes `data`, but only if the file still holds `known`: what we last read or wrote.
    /// Anything else there is someone else's work. Pass nil to write regardless.
    static func save(_ data: Data, to url: URL, replacing known: Data?) throws -> Outcome {
        try coordinated(url, options: known == nil ? [] : .forMerging) { file in
            if let known {
                guard FileManager.default.fileExists(atPath: file.path) else { return .missing }
                let current = try Data(contentsOf: file)
                guard current == known || current == data else { return .changedElsewhere }
            }
            try write(data, to: file)
            return .saved(modified: FileReader.modified(file))
        }
    }

    /// Creates a new file; fails if there is already one with that name.
    static func create(_ data: Data, at url: URL) throws {
        try coordinated(url, options: []) { try data.write(to: $0, options: .withoutOverwriting) }
    }

    private static func write(_ data: Data, to file: URL) throws {
        do {
            try data.write(to: file, options: .atomic)
        } catch let error as CocoaError where error.code == .fileWriteNoPermission {
            // Some providers only allow changing the picked file itself, not replacing it.
            try data.write(to: file)
        }
    }

    private static func coordinated<T>(_ url: URL, options: NSFileCoordinator.WritingOptions, _ write: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { u in
            result = Result { try write(u) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileWriteUnknown) }
        return try result.get()
    }
}
