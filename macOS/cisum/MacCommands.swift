//
//  MacCommands.swift
//  cisum
//
//  The menu bar: Playback, plus Go and View items, each with the shortcut the Music app uses.
//  Space for play/pause is handled in `AppDelegate`, since a menu key equivalent with no modifier
//  would also swallow the spaces typed into a search field.
//

import Aesthetics
import AppKit
import Core
import Models
import Player
import SwiftUI
import Utilities

struct MacCommands: Commands {
    let cisum: cisumModule

    private var playback: any PlaybackCommands { cisum.playbackCommands }
    private var volume: SystemVolumeController { .shared }

    var body: some Commands {
        CommandMenu("Playback") {
            Button("Play/Pause") { playback.togglePlayPause() }
            Button("Next") { playback.skipToNext() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous") { playback.skipToPrevious() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Shuffle and Repeat") { playback.cyclePlaybackMode() }
                .keyboardShortcut("r", modifiers: [.command, .option])
            Divider()
            Button("Volume Up") { nudgeVolume(by: 0.0625) }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button("Volume Down") { nudgeVolume(by: -0.0625) }
                .keyboardShortcut(.downArrow, modifiers: .command)
        }

        CommandGroup(after: .sidebar) {
            Button("Show Lyrics") { cisum.toggleNowPlayingMode(.lyrics) }
                .keyboardShortcut("l", modifiers: [.command, .option])
            Button("Show Queue") { cisum.toggleNowPlayingMode(.queue) }
                .keyboardShortcut("u", modifiers: [.command, .option])
            Divider()
            Button("Toggle Sidebar") { cisum.toggleSidebar() }
                .keyboardShortcut("s", modifiers: [.command, .option])
        }

        CommandMenu("Go") {
            Button("Back") { cisum.router.pop() }
                .keyboardShortcut("[", modifiers: .command)
            Divider()
            Button("Home") { cisum.showTab(.home) }
                .keyboardShortcut("1", modifiers: .command)
            Button("Discover") { cisum.showTab(.discover) }
                .keyboardShortcut("2", modifiers: .command)
            Button("Library") { cisum.showTab(.library) }
                .keyboardShortcut("3", modifiers: .command)
            Button("Search") { cisum.showTab(.search) }
                .keyboardShortcut("f", modifiers: .command)
            Button("Quick Search") { cisum.focusSearch() }
                .keyboardShortcut("k", modifiers: .command)
        }
    }

    private func nudgeVolume(by delta: Double) {
        volume.activate()
        volume.volume = min(max(volume.volume + delta, 0), 1)
        volume.applyVolumeToSystem()
    }
}
