//
//  Constants.swift
//
//
//  Created by Aarav Gupta on 08/04/26.
//

import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

public enum AppConstants {
    public static let dynamicPlayerIslandHeight: CGFloat = 45

    public static var safeAreaInsets: EdgeInsets {
        #if canImport(UIKit)
        MainActor.assumeIsolated {
            EdgeInsets(UIApplication.shared.keyWindow?.safeAreaInsets ?? .zero)
        }
        #else
        EdgeInsets()
        #endif
    }
}

#if canImport(UIKit)
public extension EdgeInsets {
    init(_ insets: UIEdgeInsets) {
        self.init(
            top: insets.top,
            leading: insets.left,
            bottom: insets.bottom,
            trailing: insets.right
        )
    }
}
#endif
