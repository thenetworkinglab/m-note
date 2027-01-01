// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

struct SavedFolder: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var bookmark: Data
}

/// A document that has been opened, and where the reader got to in it.
struct RecentDocument: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    /// Folder it was opened from; `path` is then relative to it. Otherwise the file was
    /// opened on its own: `path` is absolute and `bookmark` gives access to it.
    var folderID: UUID?
    var path: String
    var bookmark: Data?
    var opened: Date
    var line: Double = 0
}

enum Route: Hashable {
    case folder(UUID, path: String)
    case document(UUID, fragment: String?)
}

/// The home screen's data: saved folders and recent documents.
@MainActor
final class Library: ObservableObject {
    /// The app's own folder: On My iPhone > M-Note in the Files app.
    static let deviceFolderID = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
    private static let maxRecents = 50

    @Published private(set) var folders: [SavedFolder] = []
    @Published private(set) var recents: [RecentDocument] = []
    @Published var path: [Route] = []
    @Published var errorMessage: String?
    /// A copy to share is being made.
    @Published var preparingShare = false
    /// Where the copy now in `sharedFolder` came from.
    var sharedOriginal: URL?
    static let sharedFolder = URL.temporaryDirectory.appendingPathComponent("Shared")

    /// A document just created, which should open ready for typing.
    var editOnOpen: UUID?

    private let defaults = UserDefaults.standard

    init() {
        folders = load("folders") ?? []
        recents = load("recents") ?? []
    }

    // MARK: Opening

    /// Opens something chosen in the file picker or handed over by another app.
    func open(_ url: URL) {
        // M-Note is in the share sheet too. The copy it is handed there is soon deleted, so open the original.
        if let sharedOriginal, Self.canonical(url).hasPrefix(Self.canonical(Self.sharedFolder) + "/") { return open(sharedOriginal) }
        let access = ScopedAccess(url)
        defer { withExtendedLifetime(access) {} }
        do {
            if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                path = [.folder(try addFolder(url), path: "")]
            } else if let (folderID, relative) = locateInFolders(url) {
                // Already have the whole folder: use it, so images and links work.
                openDocument(folderID: folderID, path: relative, replacingPath: true)
            } else {
                let bookmark = try url.bookmarkData()
                let id = remember(folderID: nil, path: Self.canonical(url), name: url.lastPathComponent, bookmark: bookmark)
                path = [.document(id, fragment: nil)]
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func openDocument(folderID: UUID, path relative: String, fragment: String? = nil, editing: Bool = false, replacingPath: Bool = false) {
        let id = remember(folderID: folderID, path: relative, name: (relative as NSString).lastPathComponent, bookmark: nil)
        if editing { editOnOpen = id }
        let route = Route.document(id, fragment: fragment)
        if replacingPath { path = [route] } else { path.append(route) }
    }

    /// Follows a link to another Markdown file from an open document.
    func openLink(to target: URL, fragment: String?) {
        if let (folderID, relative) = locateInFolders(target) {
            openDocument(folderID: folderID, path: relative, fragment: fragment)
        } else {
            errorMessage = "iOS only lets M-Note read files you've picked. To follow links to “\(target.lastPathComponent)”, open the folder it's in."
        }
    }

    /// Creates an empty document in a folder and opens it for editing.
    func createDocument(named name: String, folderID: UUID, path folderPath: String) async {
        var name = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        while name.hasPrefix(".") { name.removeFirst() }
        if name.isEmpty { name = "Untitled" }
        if !ReaderPage.markdownExtensions.contains((name as NSString).pathExtension.lowercased()) { name += ".md" }
        let relative = folderPath.isEmpty ? name : folderPath + "/" + name
        do {
            let root = try folderURL(folderID)
            try await Task.detached {
                let access = ScopedAccess(root)
                defer { withExtendedLifetime(access) {} }
                try FileWriter.create(Data(), at: root.appendingPathComponent(relative))
            }.value
            openDocument(folderID: folderID, path: relative, editing: true)
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            errorMessage = "There is already a file called “\(name)” here."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// An unused name in the app's own folder.
    static func freeURL(for name: String, extension ext: String) -> URL {
        var n = 1
        while true {
            let url = URL.documentsDirectory.appendingPathComponent(n == 1 ? name : "\(name) \(n)").appendingPathExtension(ext)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            n += 1
        }
    }

    // MARK: Locations

    func folderName(_ id: UUID) -> String {
        id == Self.deviceFolderID ? "M-Note Folder" : folders.first { $0.id == id }?.name ?? "Folder"
    }

    func folderURL(_ id: UUID) throws -> URL {
        if id == Self.deviceFolderID { return .documentsDirectory }
        guard let i = folders.firstIndex(where: { $0.id == id }) else { throw CocoaError(.fileNoSuchFile) }
        let (url, fresh) = try Self.resolve(folders[i].bookmark)
        if let fresh {
            folders[i].bookmark = fresh
            save()
        }
        return url
    }

    /// The document's file, and the URL iOS gave us permission for (its folder, or itself).
    func location(of doc: RecentDocument) throws -> (file: URL, granted: URL) {
        if let folderID = doc.folderID {
            let folder = try folderURL(folderID)
            return (folder.appendingPathComponent(doc.path), folder)
        }
        guard let bookmark = doc.bookmark else { throw CocoaError(.fileNoSuchFile) }
        let (url, fresh) = try Self.resolve(bookmark)
        if let fresh, let i = recents.firstIndex(where: { $0.id == doc.id }) {
            recents[i].bookmark = fresh
            save()
        }
        return (url, url)
    }

    // MARK: Changes

    func document(_ id: UUID) -> RecentDocument? { recents.first { $0.id == id } }

    func setLine(_ line: Double, for id: UUID) {
        guard let i = recents.firstIndex(where: { $0.id == id }), recents[i].line != line else { return }
        recents[i].line = line
        save()
    }

    func removeRecents(at offsets: IndexSet) {
        for i in offsets.sorted(by: >) { recents.remove(at: i) }
        save()
    }

    func removeFolders(at offsets: IndexSet) {
        let ids = Set(offsets.map { folders[$0].id })
        folders.removeAll { ids.contains($0.id) }
        recents.removeAll { $0.folderID.map(ids.contains) ?? false }
        save()
    }

    // MARK: Private

    private func addFolder(_ url: URL) throws -> UUID {
        let wanted = Self.canonical(url)
        if wanted == Self.canonical(.documentsDirectory) { return Self.deviceFolderID }
        let bookmark = try url.bookmarkData()
        if let i = folders.firstIndex(where: { (try? Self.resolve($0.bookmark).url).map(Self.canonical) == wanted }) {
            folders[i].bookmark = bookmark
            save()
            return folders[i].id
        }
        let folder = SavedFolder(id: UUID(), name: url.lastPathComponent, bookmark: bookmark)
        folders.append(folder)
        save()
        return folder.id
    }

    private func locateInFolders(_ url: URL) -> (UUID, String)? {
        let file = Self.canonical(url)
        for id in folders.map(\.id) + [Self.deviceFolderID] {
            guard let folder = try? folderURL(id) else { continue }
            let prefix = Self.canonical(folder) + "/"
            if file.hasPrefix(prefix) { return (id, String(file.dropFirst(prefix.count))) }
        }
        return nil
    }

    private func remember(folderID: UUID?, path: String, name: String, bookmark: Data?) -> UUID {
        var doc = RecentDocument(id: UUID(), name: name, folderID: folderID, path: path, bookmark: bookmark, opened: Date())
        if let i = recents.firstIndex(where: { $0.folderID == folderID && $0.path == path }) {
            doc = recents.remove(at: i)
            doc.opened = Date()
            if let bookmark { doc.bookmark = bookmark }
        }
        recents.insert(doc, at: 0)
        // Never drop a document that is still open further down the navigation stack.
        let open = Set(self.path.compactMap { if case .document(let id, _) = $0 { return id } else { return nil } })
        while recents.count > Self.maxRecents, let i = recents.lastIndex(where: { !open.contains($0.id) }), i > 0 {
            recents.remove(at: i)
        }
        save()
        return doc.id
    }

    private static func resolve(_ bookmark: Data) throws -> (url: URL, fresh: Data?) {
        var stale = false
        let url = try URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &stale)
        guard stale else { return (url, nil) }
        let access = ScopedAccess(url)
        defer { withExtendedLifetime(access) {} }
        return (url, try? url.bookmarkData())
    }

    private static func canonical(_ url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(folders), forKey: "folders")
        defaults.set(try? JSONEncoder().encode(recents), forKey: "recents")
    }

    private func load<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
}
