//
//  AccessoryZoom.swift
//  Core
//

#if os(iOS)
import SwiftUI
import UIKit

/// iOS 26.x presents the full player through UIKit's zoom, anchored on the mini player inside the
/// bottom accessory.
///
/// On iOS 26.1 SwiftUI's `matchedTransitionSource` inside `tabViewBottomAccessory` is never found,
/// so `.navigationTransition(.zoom)` falls back to the screen centre. UIKit's zoom takes the source
/// view directly; here it is the very view SwiftUI marks as the source inside the accessory (found
/// with help from Aether's AccessorySurface (MIT) notes on the accessory's view tree). UIKit then
/// hides it and runs the interactive swipe-down as on iOS 27. iOS 27 keeps the SwiftUI cover.
///
/// Non-public: the views are found by their private class names. If UIKit renames it the zoom has
/// no source and UIKit falls back to a plain zoom; nothing crashes.
enum AccessoryZoom {
    /// iOS 26.x only. ponytail: 26.1 is the only 26 checked; narrow once a 26.x is seen to work.
    static var isNeeded: Bool {
        if #available(iOS 27.0, *) { return false }
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// The view SwiftUI's `matchedTransitionSource` marks inside the accessory (private
    /// `MatchedTransitionSourceMarkingView`, inside UIKit's `_UITabAccessoryContainer` glass). It is
    /// the content, not the glass, that zooms on iOS 27; the capsule stays put.
    @MainActor static func sourceView(in window: UIWindow?) -> UIView? {
        guard let window,
              let container = firstView(in: window, classSuffix: "TabAccessoryContainer") else { return nil }
        return firstView(in: container, classSuffix: "MatchedTransitionSourceMarkingView") ?? container
    }

    @MainActor private static func firstView(in root: UIView, classSuffix: String) -> UIView? {
        var stack: [UIView] = [root]
        while let view = stack.popLast() {
            if NSStringFromClass(type(of: view)).hasSuffix(classSuffix), !view.isHidden, !view.bounds.isEmpty {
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
