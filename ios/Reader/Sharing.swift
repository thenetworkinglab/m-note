// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import MNoteCore
import SwiftUI

enum ShareFormat { case markdown, pdf }

/// The choice of what to send, for use in any menu.
struct ShareButtons: View {
    let share: (ShareFormat) -> Void

    var body: some View {
        Button("Markdown File", systemImage: "doc.text") { share(.markdown) }
        Button("PDF", systemImage: "doc.richtext") { share(.pdf) }
    }
}

extension Library {
    /// Shares a file from a list, without opening it.
    func share(_ format: ShareFormat, location: () throws -> (file: URL, granted: URL)) {
        do {
            let (file, granted) = try location()
            let access = ScopedAccess(granted)
            share(format, file: file, access: access) {
                try await Task.detached { try FileReader.data(at: file) }.value
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// What is sent is always a copy, so nothing done with it can change the original.
    /// `access` is held until the copy is made, as images may have to be read too.
    func share(_ format: ShareFormat, file: URL, access: ScopedAccess?, data: @escaping () async throws -> Data) {
        guard !preparingShare else { return }
        preparingShare = true
        Task {
            defer {
                preparingShare = false
                withExtendedLifetime(access) {}
            }
            do {
                var data = try await data()
                var name = file.lastPathComponent
                if format == .pdf {
                    data = try await PDFMaker.pdf(text: SourceText(data, decode: Markdown.text).text, file: file)
                    name = file.deletingPathExtension().lastPathComponent + ".pdf"
                }
                let copy = try Self.sharedCopy(data, name: name)
                sharedOriginal = file
                present(copy)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    /// The copy keeps the document's name, as that is what the other side sees.
    private static func sharedCopy(_ data: Data, name: String) throws -> URL {
        try? FileManager.default.removeItem(at: sharedFolder)   // the previous one
        try FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)
        let url = sharedFolder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func present(_ url: URL) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard var top = scenes.compactMap(\.keyWindow).first?.rootViewController else { return }
        while let next = top.presentedViewController, !next.isBeingDismissed { top = next }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // An iPad shows this as a popover, which needs a place: the middle of the window.
        sheet.popoverPresentationController?.sourceView = top.view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        top.present(sheet, animated: true)
    }
}
