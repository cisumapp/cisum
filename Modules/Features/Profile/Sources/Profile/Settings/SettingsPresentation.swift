//
//  SettingsPresentation.swift
//  Profile
//
//  Draws what SettingsKit indexed. SettingsKit owns the page tree, search and navigation state;
//  this owns how it looks: icon-tile rows, brand surfaces, a sidebar beside the page on the Mac.
//

import Aesthetics
import SettingsKit
import SwiftUI

struct SettingsPresentation: View {
    let context: SettingsPresentationContext
    let layout: SettingsLayout
    let detail: (SettingsNode) -> String?

    var body: some View {
        #if os(macOS)
        if layout == .sidebar {
            SettingsSidebarLayout(context: context)
        } else {
            SettingsStackLayout(context: context, detail: detail)
        }
        #else
        SettingsStackLayout(context: context, detail: detail)
        #endif
    }
}

// MARK: - Shared

private extension SettingsPresentationContext {
    /// The pages of every section, in declaration order. A page declared outside a section counts too.
    var sections: [(id: UUID, pages: [SettingsNode])] {
        nodes.map { node in
            node.presentation == .navigation
                ? (node.id, [node])
                : (node.id, (node.children ?? []).filter { $0.presentation == .navigation })
        }
    }

    func node(id: UUID) -> SettingsNode? {
        func find(_ nodes: [SettingsNode]) -> SettingsNode? {
            for node in nodes {
                if node.id == id { return node }
                if let found = find(node.children ?? []) { return found }
            }
            return nil
        }
        return find(nodes)
    }
}

/// The brand's surfaces in place of the system's cold grouped grey.
struct SettingsSurface: ViewModifier {
    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .listRowBackground(Color.surfaceRaised)
            .background(Color.surfaceBackground.ignoresSafeArea())
            #if os(macOS)
            .formStyle(.grouped)
            #else
            .contentMargins(.bottom, 50)
            #endif
    }
}

/// One page: its own screen when it draws one, otherwise a form of its sections.
struct SettingsPageView: View {
    let group: SettingsGroupConfiguration
    let context: SettingsPresentationContext

    var body: some View {
        // A page whose content is a single screen of its own (Player Appearance, Equalizer) has
        // nothing indexed inside it; wrapping that in a Form would nest two scrolling lists.
        Group {
            if group.children.isEmpty {
                // Its own Form still takes the grouped style and brand surfaces from here.
                group.content.modifier(SettingsSurface())
            } else {
                SettingsReveal(context: context, pageID: group.id) {
                    Form { group.content }.modifier(SettingsSurface())
                }
            }
        }
        .navigationTitle(group.title)
        .settingsNavigationControls()
    }
}

/// Scrolls to the setting a search result points at, once its page is on screen.
private struct SettingsReveal<Content: View>: View {
    let context: SettingsPresentationContext
    let pageID: UUID
    @ViewBuilder let content: Content

    var body: some View {
        ScrollViewReader { proxy in
            content.task(id: context.revealRequest?.id) {
                guard let request = context.revealRequest, request.pageID == pageID else { return }
                await Task.yield()
                guard !Task.isCancelled else { return }
                proxy.scrollTo(request.targetID, anchor: .center)
                context.completeReveal(request)
            }
        }
    }
}

private struct SettingsRow: View {
    let node: SettingsNode
    var detail: String?
    var iconSize: CGFloat = 29

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: node.systemImage ?? "gearshape", size: iconSize)
            Text(node.title)
            if let detail {
                Spacer(minLength: 8)
                Text(detail)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}

private struct SettingsSearchLabel: View {
    let result: SettingsSearchResult

    var body: some View {
        HStack(spacing: 12) {
            SettingsIcon(symbol: symbol)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.entry.searchTitle)
                let trail = result.breadcrumbs.map(\.title).filter { !$0.isEmpty }
                if !trail.isEmpty {
                    Text(trail.joined(separator: " › "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }

    private var symbol: String {
        result.entry.systemImage
            ?? result.breadcrumbs.reversed().compactMap(\.systemImage).first
            ?? "gearshape"
    }
}

// MARK: - Embedded: a form that pushes onto the surrounding stack

/// Inside the app's own stack (iOS, and the Mac's main window): a form of rows, one per page.
private struct SettingsStackLayout: View {
    let context: SettingsPresentationContext
    let detail: (SettingsNode) -> String?

    var body: some View {
        Form {
            if context.isSearching {
                SettingsStackResults(context: context)
            } else {
                ForEach(context.sections, id: \.id) { section in
                    Section {
                        ForEach(section.pages) { page in
                            if let group = context.groupConfiguration(for: page) {
                                NavigationLink(value: group) {
                                    SettingsRow(node: page, detail: detail(page))
                                }
                            }
                        }
                    }
                }
                Section {} footer: { VersionStamp() }
            }
        }
        .modifier(SettingsSurface())
        .navigationTitle(context.title)
        .navigationDestination(for: SettingsGroupConfiguration.self) { group in
            SettingsPageView(group: group, context: context)
        }
        #if os(iOS)
        .searchable(text: context.searchText, prompt: String(localized: "Search Settings"))
        #endif
    }
}

/// "cisum v2.1 (10)": the app's version and build, quiet at the foot of Settings.
private struct VersionStamp: View {
    var body: some View {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        Text("cisum v\(version) (\(build))")
            .font(.footnote)
            .foregroundStyle(.tertiary)
            .frame(maxWidth: .infinity)
            .padding(.top, 8)
    }
}

private struct SettingsStackResults: View {
    let context: SettingsPresentationContext

    var body: some View {
        if context.searchResults.isEmpty {
            ContentUnavailableView.search(text: context.searchText.wrappedValue)
                .listRowBackground(Color.clear)
        } else {
            ForEach(context.searchResults) { result in
                // The stack is the app's, not SettingsKit's, so open the page the result lives on
                // by pushing it, rather than through `context.open`.
                if let page = result.destination.pageIDs.last.flatMap({ context.node(id: $0) }),
                   let group = context.groupConfiguration(for: page)
                {
                    NavigationLink(value: group) { SettingsSearchLabel(result: result) }
                }
            }
        }
    }
}

// MARK: - Sidebar: the Mac's Settings window

#if os(macOS)
/// The Mac's Settings window: pages down the left, the selected one beside them.
private struct SettingsSidebarLayout: View {
    let context: SettingsPresentationContext

    var body: some View {
        NavigationSplitView {
            List(selection: context.selectedGroup) {
                if context.isSearching {
                    SettingsSidebarResults(context: context)
                } else {
                    ForEach(context.sections, id: \.id) { section in
                        Section {
                            ForEach(section.pages) { page in
                                if let group = context.groupConfiguration(for: page) {
                                    SettingsRow(node: page, iconSize: 22).tag(group)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .searchable(text: context.searchText, placement: .sidebar, prompt: String(localized: "Search"))
            .navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 260)
        } detail: {
            NavigationStack(path: context.navigationPath) {
                Group {
                    if let group = context.selectedGroup.wrappedValue {
                        SettingsPageView(group: group, context: context).id(group.id)
                    } else {
                        ContentUnavailableView("Settings", systemImage: "gearshape", description: Text("Pick a page on the left."))
                    }
                }
                .navigationDestination(for: SettingsGroupConfiguration.self) { group in
                    SettingsPageView(group: group, context: context)
                }
            }
            .background(Color.surfaceBackground)
        }
        // The index builds after the window opens; select the first page once it exists.
        .onChange(of: context.sections.first?.pages.first?.id, initial: true) { _, id in
            guard context.selectedGroup.wrappedValue == nil, let id,
                  let page = context.node(id: id) else { return }
            context.selectedGroup.wrappedValue = context.groupConfiguration(for: page)
        }
    }
}

private struct SettingsSidebarResults: View {
    let context: SettingsPresentationContext

    var body: some View {
        if context.searchResults.isEmpty {
            ContentUnavailableView.search(text: context.searchText.wrappedValue)
        } else {
            ForEach(context.searchResults) { result in
                Button {
                    context.open(result.destination, style: .split)
                } label: {
                    SettingsSearchLabel(result: result)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
#endif
