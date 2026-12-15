import Aesthetics
import Models

//
//  DynamicPlayerIsland.swift
//  cisum
//
//  Created by Aarav Gupta on 13/03/26.
//

import Kingfisher
import SwiftUI
import Utilities

#if os(iOS)
public struct DynamicPlayerIsland: View {
    @Environment(PlayerViewModel.self) private var playerViewModel

    @Binding var isPlayerExpanded: Bool
    var namespace: Namespace.ID

    public init(isPlayerExpanded: Binding<Bool>, namespace: Namespace.ID) {
        self._isPlayerExpanded = isPlayerExpanded
        self.namespace = namespace
    }

    public var body: some View {
        nowPlaying
            .frame(height: Utilities.AppConstants.dynamicPlayerIslandHeight)
            .contentShape(.rect)
            .transformEffect(.identity)
            .onTapGesture {
                guard !isPlayerExpanded else { return }
                withAnimation(.playerExpandAnimation) {
                    isPlayerExpanded = true
                }
            }
            .simultaneousGesture(
                DragGesture()
                    //                    .onChanged { value in
                    //
                    //                    }
                    .onEnded { value in
                        let translation = value.translation
                        let width = translation.width
                        let height = translation.height

                        let threshold: CGFloat = 50

                        if abs(width) < threshold, abs(height) < threshold {
                            return // ignore tiny gestures
                        }

                        if abs(width) > abs(height) * 1.2 {
                            // horizontal swipe
                            if width > threshold {
                                // right swipe
                                playerViewModel.skipToPrevious()
                            } else if width < -threshold {
                                // left swipe
                                playerViewModel.skipToNext()
                            }
                        } else {
                            // vertical swipe
                            if height < -threshold {
                                // swiped up
                                guard !isPlayerExpanded else { return }
                                withAnimation(.playerExpandAnimation) {
                                    isPlayerExpanded = true
                                }
                            }
                        }
                    }
            )
    }
}

fileprivate extension DynamicPlayerIsland {
    /// The artwork leaves while the player is open so the iOS 17/18 overlay's hero can take it. On
    /// iOS 26.x the player is a UIKit zoom out of this very view (Core's `AccessoryZoom`), so
    /// removing it mid-zoom made it vanish and pop back; there it stays. iOS 27 is unchanged.
    var hidesArtworkWhenExpanded: Bool {
        if #available(iOS 27.0, *) { return true }
        if #available(iOS 26.0, *) { return false }
        return true
    }

    var artwork: some View {
        ZStack {
            if !(isPlayerExpanded && hidesArtworkWhenExpanded) {
                KFImage(playerViewModel.currentImageURL)
                    .downsampling(size: CGSize(width: 80, height: 80))
                    .resizable()
                    .frame(width: 38, height: 38)
                    .aspectRatio(contentMode: .fit)
                    .clipShape(.circle)
            }
        }
    }

    var nowPlaying: some View {
        HStack(spacing: 12) {
            artwork

            Text(playerViewModel.currentTitle)
                .fontWeight(.semibold)

            Spacer()

            HStack(spacing: 14) {
                previous

                togglePlayPause

                next
            }
            .font(.title3)
            .fontWeight(.bold)
        }
        .foregroundStyle(.primary)
        .padding(.leading, 6)
        .padding(.trailing, 10)
    }

    var previous: some View {
        Button {
            playerViewModel.skipToPrevious()
        } label: {
            Image(systemName: "backward.fill")
                .tapTarget()
        }
        .buttonStyle(.cisumPlain)
        .disabled(!playerViewModel.canSkipBackward)
        .opacity(playerViewModel.canSkipBackward ? 1 : 0.35)
        .accessibilityLabel("Previous")
    }

    var togglePlayPause: some View {
        Button {
            playerViewModel.togglePlayPause()
        } label: {
            Image(systemName: playerViewModel.isPlaying ? "pause.fill" : "play.fill")
                .tapTarget()
        }
        .buttonStyle(.cisumPlain)
        .disabled(playerViewModel.currentVideoId == nil)
        .accessibilityLabel(playerViewModel.isPlaying ? "Pause" : "Play")
    }

    var next: some View {
        Button {
            playerViewModel.skipToNext()
        } label: {
            Image(systemName: "forward.fill")
                .tapTarget()
        }
        .buttonStyle(.cisumPlain)
        .disabled(!playerViewModel.canSkipForward)
        .opacity(playerViewModel.canSkipForward ? 1 : 0.35)
        .accessibilityLabel("Next")
    }
}
#endif
