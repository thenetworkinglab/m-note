// M-Note — Markdown reader for iPhone.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let markdownText = UTType(importedAs: "net.daringfireball.markdown", conformingTo: .plainText)
}

struct LibraryView: View {
    @EnvironmentObject private var library: Library
    @State private var showPicker = false
    @State private var pickingFolder = false
    @State private var showAbout = false

    var body: some View {
        NavigationStack(path: $library.path) {
            List {
                if library.recents.isEmpty {
                    Section {
                        Text("Open a Markdown file, or a whole folder. With a folder, images and links between its files work too.")
                            .foregroundStyle(.secondary)
                        Button("Open File…", systemImage: "doc.text") { pick(folder: false) }
                        Button("Open Folder…", systemImage: "folder") { pick(folder: true) }
                    }
                } else {
                    Section("Recent") {
                        ForEach(library.recents) { doc in
                            NavigationLink(value: Route.document(doc.id, fragment: nil)) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(doc.name).lineLimit(1)
                                    Text(detail(doc)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        }
                        .onDelete(perform: library.removeRecents)
                    }
                }
                Section("Folders") {
                    NavigationLink(value: Route.folder(Library.deviceFolderID, path: "")) {
                        Label(library.folderName(Library.deviceFolderID), systemImage: "iphone")
                    }
                    ForEach(library.folders) { folder in
                        NavigationLink(value: Route.folder(folder.id, path: "")) {
                            Label(folder.name, systemImage: "folder")
                        }
                    }
                    .onDelete(perform: library.removeFolders)
                }
            }
            .navigationTitle("M-Note")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("About", systemImage: "info.circle") { showAbout = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Open", systemImage: "plus") {
                        Button("Open File…", systemImage: "doc.text") { pick(folder: false) }
                        Button("Open Folder…", systemImage: "folder") { pick(folder: true) }
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .folder(let id, let path): FolderView(folderID: id, path: path)
                case .document(let id, let fragment): ReaderView(documentID: id, fragment: fragment)
                }
            }
        }
        .fileImporter(isPresented: $showPicker,
                      allowedContentTypes: pickingFolder ? [.folder] : [.markdownText, .plainText]) { result in
            switch result {
            case .success(let url): library.open(url)
            case .failure(let error): library.errorMessage = error.localizedDescription
            }
        }
        .sheet(isPresented: $showAbout) { AboutView() }
        .alert("M-Note", isPresented: Binding(get: { library.errorMessage != nil },
                                              set: { if !$0 { library.errorMessage = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(library.errorMessage ?? "")
        }
    }

    private func pick(folder: Bool) {
        pickingFolder = folder
        showPicker = true
    }

    private func detail(_ doc: RecentDocument) -> String {
        let when = doc.opened.formatted(.relative(presentation: .named))
        guard let id = doc.folderID else { return when }
        let sub = (doc.path as NSString).deletingLastPathComponent
        return library.folderName(id) + (sub.isEmpty ? "" : "/" + sub) + " · " + when
    }
}

struct FolderView: View {
    let folderID: UUID
    let path: String

    @EnvironmentObject private var library: Library
    @State private var entries: [FileReader.Entry]?
    @State private var failure: String?
    @State private var filter = ""

    var body: some View {
        List {
            ForEach(shown) { entry in
                if entry.isFolder {
                    NavigationLink(value: Route.folder(folderID, path: join(entry.name))) {
                        Label(entry.name, systemImage: "folder")
                    }
                } else {
                    Button {
                        library.openDocument(folderID: folderID, path: join(entry.name))
                    } label: {
                        Label(entry.name, systemImage: "doc.text").foregroundStyle(Color.primary)
                    }
                }
            }
        }
        .overlay {
            if let failure {
                ContentUnavailableView("Can't open this folder", systemImage: "folder.badge.questionmark", description: Text(failure))
            } else if entries == nil {
                ProgressView()
            } else if shown.isEmpty {
                ContentUnavailableView(filter.isEmpty ? "No Markdown files here" : "No matches", systemImage: "doc.text")
            }
        }
        .searchable(text: $filter, prompt: "Filter by name")
        .navigationTitle(path.isEmpty ? library.folderName(folderID) : (path as NSString).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private var shown: [FileReader.Entry] {
        let all = entries ?? []
        return filter.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(filter) }
    }

    private func join(_ name: String) -> String { path.isEmpty ? name : path + "/" + name }

    private func load() async {
        do {
            let root = try library.folderURL(folderID)
            let folder = path.isEmpty ? root : root.appendingPathComponent(path)
            entries = try await Task.detached {
                let access = ScopedAccess(root)
                defer { withExtendedLifetime(access) {} }
                return try FileReader.entries(in: folder)
            }.value
            failure = nil
        } catch {
            entries = []
            failure = error.localizedDescription
        }
    }
}
