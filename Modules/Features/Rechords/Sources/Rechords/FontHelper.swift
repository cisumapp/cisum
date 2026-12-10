// KEEP: important, do not delete — Rechords (listening recap). See docs/PROTECTED.md.
//
//  FontHelper.swift
//  Rechords
//
//  Created by Aarav Gupta on 13/05/26.
//

import SwiftUI

#if canImport(UIKit)
import UIKit

typealias PlatformFont = UIFont
typealias PlatformFontDescriptor = UIFontDescriptor
#else
import AppKit

typealias PlatformFont = NSFont
typealias PlatformFontDescriptor = NSFontDescriptor
#endif

public func notoSerifItalic(size: CGFloat, weight: CGFloat = 200, width: CGFloat = 100) -> Font {
    FontRegistration.registerFonts()

    let descriptor = PlatformFontDescriptor(fontAttributes: [
        .name: "NotoSerif-Italic",
        kCTFontVariationAttribute as PlatformFontDescriptor.AttributeName: [
            2_003_265_652: weight, // wght: 100–900
            2_003_072_104: width, // wdth: 62.5–100
        ],
    ])

    #if canImport(UIKit)
    let platformFont = PlatformFont(descriptor: descriptor, size: size)
    #else
    let platformFont = PlatformFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
    #endif
    return Font(platformFont)
}
