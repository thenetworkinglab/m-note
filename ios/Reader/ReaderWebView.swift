// M-Note — Markdown editor and viewer for iPhone and iPad.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import WebKit

/// Works out side margins for the text. In landscape iOS reserves the same wide strip on both
/// sides, although the camera is only on one of them; the other side can use most of its strip.
final class ReaderWebView: WKWebView {
    var onMarginsChange: ((ReaderPage.Margins) -> Void)?

    private var margins = ReaderPage.Margins()
    private var geometryObservation: NSKeyValueObservation?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Turning straight from one landscape to the other changes no sizes, so layout alone would miss it.
        geometryObservation = window?.windowScene?.observe(\.effectiveGeometry) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateMargins() }
        }
        updateMargins()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateMargins()
    }

    private func updateMargins() {
        guard let window, let scene = window.windowScene else { return }
        let new = Self.margins(orientation: scene.effectiveGeometry.interfaceOrientation,
                               reserved: max(window.safeAreaInsets.left, window.safeAreaInsets.right))
        guard new != margins else { return }
        margins = new
        onMarginsChange?(new)
    }

    /// `reserved` is the strip iOS keeps clear on each side: 0 in portrait and on phones without a cutout.
    static func margins(orientation: UIInterfaceOrientation, reserved: Double) -> ReaderPage.Margins {
        guard orientation.isLandscape, reserved > 0 else { return .init() }
        let camera = reserved + 8
        let clear = min(camera, 38)   // lines up with the back button
        // Interface orientations are named after the home button's side; the camera is opposite.
        return orientation == .landscapeRight ? .init(left: camera, right: clear) : .init(left: clear, right: camera)
    }
}
