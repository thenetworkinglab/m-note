// M-Note — a native macOS Markdown editor and viewer.
// Copyright (C) 2026 thenetworkinglab
// SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE)

import Foundation

extension Markdown {
    /// Decodes a file. Nearly all are UTF-8. Older ones don't say what they are, so this picks
    /// Windows or classic Mac text, whichever makes more sense of the accents and quotes.
    public static func text(from data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
           let text = String(data: data, encoding: .utf16) { return text }
        let bytes = [UInt8](data)
        let windows = OldEncoding(.windowsCP1252), mac = OldEncoding(.macOSRoman)
        return (mac.score(bytes) > windows.score(bytes) ? mac : windows).text(bytes)
    }
}

/// An encoding with one byte for each character.
private struct OldEncoding {
    private enum Kind { case none, digit, lower, upper, rareLetter, apostrophe, opening, inverted, closing, spaced, symbol, undefined }

    private var characters: [Unicode.Scalar] = []
    private var kinds: [Kind] = []

    init(_ encoding: String.Encoding) {
        for byte in UInt8.min...UInt8.max {
            let decoded = String(data: Data([byte]), encoding: encoding)?.unicodeScalars.first
            let character = decoded ?? Unicode.Scalar(byte)
            characters.append(character)
            // 0x80 to 0x9F are control codes, which no text contains.
            kinds.append(decoded == nil || (0x80...0x9F).contains(character.value) ? .undefined : Self.kind(character))
        }
    }

    func text(_ bytes: [UInt8]) -> String {
        var text = String.UnicodeScalarView()
        text.append(contentsOf: bytes.lazy.map { characters[Int($0)] })
        return String(text)
    }

    /// How natural the characters beyond ASCII look where they are. Higher is better.
    func score(_ bytes: [UInt8]) -> Int {
        var score = 0
        for (i, byte) in bytes.enumerated() where byte >= 0x80 {
            let before = i > 0 ? kinds[Int(bytes[i - 1])] : .none
            let after = i + 1 < bytes.count ? kinds[Int(bytes[i + 1])] : .none
            let follows = Self.isLetter(before), leads = Self.isLetter(after)
            switch kinds[Int(byte)] {
            case .none, .digit: break
            case .lower: score += follows || leads ? 2 : 0
            case .upper: score += before == .lower ? -2 : follows || leads ? 2 : 0   // not “cafÈ”
            case .rareLetter: score += before == .lower && !leads ? -1 : 1
            case .apostrophe: score += follows ? 2 : 1
            case .opening: score += follows ? -2 : leads ? 2 : 1
            case .inverted: score += leads && !follows && before != .digit ? 2 : -1   // ¿ and ¡ touch the next word
            case .closing: score += leads ? -2 : follows ? 2 : 1
            case .spaced: score += follows && leads ? 0 : follows || leads ? 1 : 2
            case .symbol: score += follows || leads ? -1 : 0
            case .undefined: score -= 4
            }
        }
        return score
    }

    private static func isLetter(_ kind: Kind) -> Bool { kind == .lower || kind == .upper || kind == .rareLetter }

    private static func kind(_ character: Unicode.Scalar) -> Kind {
        switch character {
        case "’": return .apostrophe
        case "“", "‘", "„", "‚": return .opening
        case "¿", "¡": return .inverted
        case "0"..."9": return .digit
        case "”", "…", "™", "®": return .closing
        case "–", "—", "•", "«", "»", "€", "£", "°", "©", "\u{A0}": return .spaced
        case "š", "Š", "ž", "Ž", "Ÿ", "ÿ": return .rareLetter
        case "ƒ", "ﬁ", "ﬂ", "ª", "º", "Ω", "π", "ˆ": return .symbol
        default:
            if character.properties.isLowercase { return .lower }
            if character.properties.isUppercase { return .upper }
            return character.isASCII ? .none : .symbol
        }
    }
}
