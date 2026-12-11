//
//  iOS26TabBar.swift
//  cisum
//
//  Created by Aarav Gupta on 05/12/25.
//

#if os(iOS)

import SwiftUI

struct iOS26TabBar<SelectionValue: Hashable>: View {
    /// What the bar's implicit spring watches. `dragOffset` is deliberately not here: while the
    /// finger is down the lens is the finger, so those writes must not be animated (a spring
    /// there makes it trail). The release springs it explicitly, in `onEnded`.
    private struct AnimationState: Equatable {
        var isActive: Bool
        var activeTab: SelectionValue
        var isKeyboardActive: Bool
    }

    let tabs: [TabViewData<SelectionValue>]
    @Binding var activeTab: SelectionValue
    var showsSearchBar: Bool = false
    @Environment(\.isSearchExpanded) private var searchExpansion

    @Binding var searchText: String
    var onSearchTriggered: () -> Void
    var onSearchSubmitted: () -> Void

    // View Properties
    @GestureState private var isActive = false
    @State private var dragOffset: CGFloat = 0
    @State private var lastDragOffset: CGFloat?
    @State private var lastVisibleSelection: SelectionValue?

    @State private var squash: CGFloat = 0
    @Environment(\.colorScheme) private var colorScheme

    @FocusState private var isKeyboardActive: Bool

    private var isSearchExpanded: Bool {
        get { searchExpansion.wrappedValue }
        nonmutating set { searchExpansion.wrappedValue = newValue }
    }

    private var visibleTabs: [TabViewData<SelectionValue>] {
        tabs.filter { $0.role != .search }
    }

    var body: some View {
        GeometryReader { geo in
            let screenWidth = UIScreen.main.bounds.width
            let scale = ResponsiveLayout.DeviceSizeClass(width: screenWidth).scaleFactor(for: screenWidth)
            let tabBarHeight = 56 * scale
            let size = geo.size
            let visibleTabs = visibleTabs
            let tabsCount = CGFloat(max(visibleTabs.count, 1))
            let tabItemWidth = max(min(size.width / tabsCount, 90 * scale), 60 * scale)
            let tabItemHeight: CGFloat = tabBarHeight

            ZStack {
                if !tabs.isEmpty || showsSearchBar {
                    let mainLayout =
                        isKeyboardActive
                            ? AnyLayout(ZStackLayout(alignment: .leading))
                            : AnyLayout(HStackLayout(spacing: 12))

                    mainLayout {
                        let tabLayout =
                            isSearchExpanded
                                ? AnyLayout(ZStackLayout()) : AnyLayout(HStackLayout(spacing: 0))

                        tabLayout {
                            ForEach(visibleTabs) { tab in
                                tabItemView(
                                    tab,
                                    width: isSearchExpanded ? 45 * scale : tabItemWidth,
                                    height: isSearchExpanded ? 45 * scale : tabItemHeight,
                                    visibleTabs: visibleTabs
                                )
                                .opacity(
                                    isSearchExpanded
                                        ? ((
                                            activeTab == tab.value
                                                || (!visibleTabs.contains(where: {
                                                    $0.value == activeTab
                                                }) && lastVisibleSelection == tab.value)
                                        ) ? 1 : 0) : 1
                                )
                            }
                        }
                        .background(alignment: .leading) {
                            selectionLens(width: tabItemWidth, height: tabItemHeight)
                                .offset(x: isSearchExpanded ? 0 : dragOffset)
                                .opacity(isSearchExpanded ? 0 : 1)
                        }
                        .padding(isSearchExpanded ? 0 : 3)
                        .background(tabBarBackground())
                        .overlay {
                            if isSearchExpanded {
                                Capsule()
                                    .foregroundStyle(.clear)
                                    .contentShape(.capsule)
                                    .onTapGesture {
                                        withAnimation(bouncyAnimation) {
                                            isSearchExpanded = false
                                            isKeyboardActive = false
                                            if let last = lastVisibleSelection {
                                                activeTab = last
                                            }
                                        }
                                    }
                            }
                        }
                        .opacity(isKeyboardActive ? 0 : 1)

                        if showsSearchBar {
                            expandableSearchBar(
                                height: isSearchExpanded ? 45 * scale : tabItemHeight,
                                scale: scale
                            )
                        }
                    }
                    .geometryGroup()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .onAppear {
                setInitialOffset(width: tabItemWidth)
            }
            .onChange(of: activeTab) { _, newValue in
                if visibleTabs.contains(where: { $0.value == newValue }) {
                    lastVisibleSelection = newValue
                }
                withAnimation(.bouncy) {
                    setInitialOffset(width: tabItemWidth)
                }
            }
        }
        .frame(height: 56 * screenScale)
        .padding(
            .horizontal,
            isSearchExpanded
                ? (isKeyboardActive ? 10 * screenScale : 25 * screenScale)
                : 21 * screenScale
        )
        .padding(.bottom, isKeyboardActive ? 10 * screenScale : 0)
        // The glass pill overhangs its 56pt frame; measured against the iOS 27 system bar it sat 6pt
        // too high (28pt above the screen edge, the system's is 22pt).
        .offset(y: isKeyboardActive ? 0 : 6)
        .animation(bouncyAnimation, value: animationState)
    }

    // MARK: - Helpers

    /// Continuous scale factor relative to a 390pt-wide iPhone 14.
    private var screenScale: CGFloat {
        let w = UIScreen.main.bounds.width
        return ResponsiveLayout.DeviceSizeClass(width: w).scaleFactor(for: w)
    }

    private var bouncyAnimation: Animation {
        if #available(iOS 26.0, *) {
            .bouncy
        } else {
            .smooth(duration: 0.35, extraBounce: 0.185)
        }
    }

    private var animationState: AnimationState {
        AnimationState(
            isActive: isActive,
            activeTab: activeTab,
            isKeyboardActive: isKeyboardActive
        )
    }

    private func setInitialOffset(width: CGFloat) {
        let visible = visibleTabs
        if let index = visible.firstIndex(where: { $0.value == activeTab }) {
            dragOffset = CGFloat(index) * width
            lastVisibleSelection = activeTab
        } else if let last = lastVisibleSelection, let idx = visible.firstIndex(where: { $0.value == last }) {
            // Restore to previously remembered visible selection if still present
            dragOffset = CGFloat(idx) * width
        } else if let first = visible.first {
            // No known previous visible selection; default to first tab but do not overwrite lastVisibleSelection
            if let idx = visible.firstIndex(where: { $0.value == first.value }) {
                dragOffset = CGFloat(idx) * width
            }
        }
    }

    @ViewBuilder
    private func tabItemView(
        _ tab: TabViewData<SelectionValue>,
        width: CGFloat,
        height: CGFloat,
        visibleTabs: [TabViewData<SelectionValue>]
    ) -> some View {
        let tabCount = CGFloat(max(visibleTabs.count - 1, 0))
        let lensIndex = Int((dragOffset / max(width, 1)).rounded())

        VStack(spacing: 6) {
            Image(systemName: tab.icon)
                .font(.title2)
                .symbolVariant(.fill)

            if !isSearchExpanded {
                Text(tab.title)
                    .font(.caption2)
                    .lineLimit(1)
            }
        }
        // Tokens, not the player's artwork accent: with nothing playing that accent is a dark grey,
        // and the selected tab vanished on its own highlight. The highlight marks the selection.
        .foregroundStyle(activeTab == tab.value ? Color.textPrimary : Color.textSecondary)
        .frame(width: width, height: height)
        // The lens magnifies what sits under it while pressed.
        .scaleEffect(isActive && !isSearchExpanded && lensIndex == visibleTabs.firstIndex(where: { $0.value == tab.value }) ? 1.15 : 1)
        // The offset is no longer animated, so the magnified tab changing as the lens crosses a
        // boundary needs its own spring or it would pop.
        .animation(bouncyAnimation, value: lensIndex)
        .contentShape(.capsule)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .updating($isActive, body: { _, out, _ in out = true })
                .onChanged { value in
                    squash = min(abs(value.velocity.width) / 1200, 1)
                    let xOffset = value.translation.width
                    if let lastDragOffset {
                        let newDragOffset = xOffset + lastDragOffset
                        dragOffset = max(min(newDragOffset, tabCount * width), 0)
                    } else {
                        lastDragOffset = dragOffset
                    }
                }
                .onEnded { _ in
                    squash = 0
                    lastDragOffset = nil
                    let landingIndex = Int((dragOffset / width).rounded())
                    if visibleTabs.indices.contains(landingIndex) {
                        // Release phase: the lens springs to the tab it is over.
                        withAnimation(bouncyAnimation) {
                            dragOffset = CGFloat(landingIndex) * width
                        }
                        // A tap ends this zero-distance drag too; only a scrub onto another
                        // tab writes here, so a tap reaches the selection once (reselect pops).
                        let landing = visibleTabs[landingIndex].value
                        if landing != activeTab {
                            activeTab = landing
                        }
                    }
                }
        )
        .simultaneousGesture(
            TapGesture()
                .onEnded { _ in
                    activeTab = tab.value
                    if let index = visibleTabs.firstIndex(where: { $0.value == activeTab }) {
                        withAnimation(bouncyAnimation) {
                            dragOffset = CGFloat(index) * width
                        }
                    }
                }
        )
        .geometryGroup()
    }

    /// The selected-tab lens. At rest a faint translucent capsule (Telegram's resting values: white 10%
    /// in dark, black 7.5% in light). Pressed, it lifts into a clear glass bubble that bends the page
    /// under it, and while it is dragged it squashes and stretches with the finger's speed.
    private func selectionLens(width: CGFloat, height: CGFloat) -> some View {
        let shape = Capsule(style: .continuous)
        let lift: CGFloat = isActive ? 1.2 : 1
        let stretch = 1 + 0.2 * squash
        return ZStack {
            shape.fill(colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.075))
                .opacity(isActive ? 0 : 1)
            CisumGlassSurface(in: shape, variant: .clear)
                .opacity(isActive ? 1 : 0)
        }
        .frame(width: width, height: height)
        .scaleEffect(x: lift * stretch, y: lift / stretch)
        .animation(.spring(response: 0.3, dampingFraction: 0.55), value: squash)
    }

    private func tabBarBackground() -> some View {
        CisumGlassSurface(in: Capsule(style: .continuous))
    }

    @ViewBuilder
    private func expandableSearchBar(height: CGFloat, scale: CGFloat) -> some View {
        let searchLayout =
            isKeyboardActive
                ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(ZStackLayout(alignment: .trailing))

        searchLayout {
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(isSearchExpanded ? .body : .title2)
                    .foregroundStyle(isSearchExpanded ? Color.textTertiary : Color.textPrimary)
                    .frame(width: isSearchExpanded ? nil : height, height: height)
                    .contentShape(.rect)
                    .onTapGesture {
                        // Already in Search: the icon is Search's tab button, so tapping it
                        // again reselects Search (which pops its stack to the root).
                        guard !isSearchExpanded else {
                            onSearchTriggered()
                            return
                        }
                        withAnimation(bouncyAnimation) {
                            isSearchExpanded = true
                            let visible = visibleTabs
                            if visible.contains(where: { $0.value == activeTab }) {
                                lastVisibleSelection = activeTab
                            }
                            onSearchTriggered()
                        }
                    }

                if isSearchExpanded {
                    TextField("Search...", text: $searchText)
                        .focused($isKeyboardActive)
                        .onSubmit {
                            onSearchSubmitted()
                        }
                }
            }
            .padding(.horizontal, isSearchExpanded ? 15 * scale : 0)
            .padding(isSearchExpanded ? 0 : 3 * scale)
            .background(tabBarBackground())
            .geometryGroup()
            .zIndex(1)

            Button {
                withAnimation(bouncyAnimation) {
                    isKeyboardActive = false
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.title2)
                    .foregroundStyle(.primary)
                    .frame(width: height, height: height)
                    .background(tabBarBackground())
                    .contentShape(.rect)
            }
            .opacity(isKeyboardActive ? 1 : 0)
        }
    }
}

#endif
