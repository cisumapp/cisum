//
//  AccessoryZoom.swift
//  Core
//

#if os(iOS)
import SwiftUI
import UIKit

/// iOS 26.x presents the full player through UIKit's zoom, anchored on the bottom accessory's own
/// morphing view.
///
/// On iOS 26.1 SwiftUI's `matchedTransitionSource` inside `tabViewBottomAccessory` is never found,
/// so `.navigationTransition(.zoom)` falls back to the screen centre. UIKit's zoom takes the source
/// view directly; here it is the accessory's own glass capsule (the view Aether's AccessorySurface
/// (MIT) treats as the accessory's surface). UIKit then hides the source and runs the interactive
/// swipe-down as it does on iOS 27. iOS 27 keeps the SwiftUI cover.
///
/// Non-public: the capsule is found by its private class name. If UIKit renames it the zoom has
/// no source and UIKit falls back to a plain zoom; nothing crashes.
enum AccessoryZoom {
    /// iOS 26.x only. ponytail: 26.1 is the only 26 checked; narrow once a 26.x is seen to work.
    static var isNeeded: Bool {
        if #available(iOS 27.0, *) { return false }
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// The accessory's glass capsule, UIKit's private `_UITabAccessoryContainer` (the mini player
    /// sits in SwiftUI's `UIKitTabBarBottomAccessory` inside it). Every UIView answers
    /// `_morphView` with itself, so the class is what identifies it.
    @MainActor static func sourceView(in window: UIWindow?) -> UIView? {
        guard let window else { return nil }
        var stack: [UIView] = [window]
        while let view = stack.popLast() {
            if NSStringFromClass(type(of: view)).hasSuffix("TabAccessoryContainer"),
               !view.isHidden, !view.bounds.isEmpty {
                return view
            }
            stack.append(contentsOf: view.subviews)
        }
        return nil
    }
}

/// Presents and dismisses the player with UIKit's zoom. Owned by `ZoomCoverBridge`.
@available(iOS 26.0, *)
@MainActor
final class AccessoryZoomPresenter {
    private weak var host: UIViewController?

    func present(_ content: AnyView, onDismissed: @escaping () -> Void) {
        guard host == nil,
              let window = Self.keyWindow,
              var top = window.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }

        let host = DismissReportingHost(rootView: content)
        host.onDismissed = onDismissed
        host.modalPresentationStyle = .fullScreen
        host.view.backgroundColor = .clear
        // Looked up on every call: UIKit asks again on dismissal, and the accessory may have
        // been rebuilt (tab bar minimised, rotation) since the player opened.
        host.preferredTransition = .zoom { [weak window] _ in
            AccessoryZoom.sourceView(in: window)
        }
        self.host = host
        top.present(host, animated: true)
    }

    func dismiss() {
        host?.dismiss(animated: true)
    }

    private static var keyWindow: UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
    }
}

/// Reports when UIKit finishes dismissing it, including the interactive swipe-down.
private final class DismissReportingHost: UIHostingController<AnyView> {
    var onDismissed: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            onDismissed?()
            onDismissed = nil
        }
    }
}
#endif
