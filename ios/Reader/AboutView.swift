// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import SwiftUI

struct AboutView: View {
    private static let privacyPolicy = URL(string: "https://github.com/thenetworkinglab/m-note/blob/main/PRIVACY.md")!

    @Environment(\.dismiss) private var dismiss

    private var version: String {
        let info = Bundle.main.infoDictionary ?? [:]
        return "\(info["CFBundleShortVersionString"] ?? "?")-\(info["CFBundleVersion"] ?? "?")"
    }

    private var license: String {
        Bundle.main.url(forResource: "LICENSE", withExtension: nil)
            .flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? "See gnu.org/licenses/gpl-3.0"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("M-Note for iPhone and iPad").font(.headline)
                    Text("Version \(version)").foregroundStyle(.secondary)
                    Text("© 2026 thenetworkinglab. Free software under the GNU GPL v3 or later, with no warranty.")
                    Link("Privacy Policy", destination: Self.privacyPolicy)
                    Divider()
                    Text(license).font(.caption2.monospaced())
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
