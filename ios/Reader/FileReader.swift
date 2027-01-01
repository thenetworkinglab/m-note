// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

/// Coordinated file access: this is what makes iCloud Drive and other providers download a
/// file before we read it. These calls block, so use them off the main thread.
enum FileReader {
    struct Entry: Identifiable, Hashable {
        let name: String
        let isFolder: Bool
        var id: String { name }
    }

    static func data(at url: URL) throws -> Data {
        try coordinated(url) { try Data(contentsOf: $0) }
    }

    static func modified(_ url: URL) -> Date? {
        try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date
    }

    /// Subfolders and Markdown files, folders first.
    static func entries(in folder: URL) throws -> [Entry] {
        let urls = try coordinated(folder) {
            try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: [.isDirectoryKey])
        }
        var seen = Set<String>()
        return urls.compactMap { url -> Entry? in
            var name = url.lastPathComponent
            // iCloud files that aren't on the device yet can show up as ".name.md.icloud".
            if name.hasPrefix("."), name.hasSuffix(".icloud") { name = String(name.dropFirst().dropLast(7)) }
            guard !name.hasPrefix("."), seen.insert(name).inserted else { return nil }
            let isFolder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let ext = (name as NSString).pathExtension.lowercased()
            guard isFolder || ReaderPage.markdownExtensions.contains(ext) else { return nil }
            return Entry(name: name, isFolder: isFolder)
        }
        .sorted {
            $0.isFolder != $1.isFolder ? $0.isFolder : $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    private static func coordinated<T>(_ url: URL, _ read: (URL) throws -> T) throws -> T {
        var coordinationError: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { u in
            result = Result { try read(u) }
        }
        if let coordinationError { throw coordinationError }
        guard let result else { throw CocoaError(.fileReadUnknown) }
        return try result.get()
    }
}

/// Holds iOS's permission to a file or folder the user picked, for as long as it is alive.
final class ScopedAccess {
    private let url: URL
    private let started: Bool
    init(_ url: URL) {
        self.url = url
        started = url.startAccessingSecurityScopedResource()
    }
    deinit { if started { url.stopAccessingSecurityScopedResource() } }
}
