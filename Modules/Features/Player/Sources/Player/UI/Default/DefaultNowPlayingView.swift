//
//  DefaultNowPlayingView.swift
//  Player
//
//  cisum's own now-playing layout: the vinyl theme.
//

#if os(iOS)
import SwiftUI

/// The Vinyl theme's now-playing layer: the Animated Artwork layout over the record.
///
/// The record is the background (`PlayerBackground`) and stays where it is, the hero of the
/// screen. Everything drawn on top, the stage for lyrics and the queue, the centred title, the
/// glass action row, the progress bar and the transport, is the Animated Artwork theme's own view,
/// so the two themes share one design language and differ only in what sits behind it.
public struct DefaultNowPlayingView: View {
    public var isPlayerExpanded: Bool
    public var size: CGSize
    public var namespace: Namespace.ID

    public init(isPlayerExpanded: Bool, size: CGSize, namespace: Namespace.ID) {
        self.isPlayerExpanded = isPlayerExpanded
        self.size = size
        self.namespace = namespace
    }

    public var body: some View {
        // 30 pt: with the safe area, the queue and lyrics start at the record's top edge, below the
        // side discs' labels.
        ArtworkNowPlayingView(isPlayerExpanded: isPlayerExpanded, size: size, namespace: namespace, stageTopInset: 30)
    }
}
#endif
