//
//  iOSApp.swift
//  cisum
//
//  Created by Aarav Gupta on 29/11/25.
//

import Aesthetics
import AppIntents
import Core
import Intents
import Models
import SwiftData
import SwiftUI
import Utilities

@main
struct iOSApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    private let cisum: cisumModule

    init() {
        PerfLog.info("cisum iOS app initializing")
        // Written by the "ShellScript" build phase: branch@commit, SDK commit, source tree, build time.
        PerfLog.info("build stamp: \(Bundle.main.object(forInfoDictionaryKey: "CisumBuildStamp") as? String ?? "none (not built by Xcode's script phase)")")
        MainThreadWatchdog.start()
        let timer = PerfLog.start("ios-app-init")
        self.cisum = cisumModule()
        // Siri / Shortcuts intents run in this process and drive the same player.
        IntentBridge.module = cisum
        // Tells Siri which song names the "Play X on cisum" phrases accept.
        CisumShortcuts.updateAppShortcutParameters()
        PerfLog.end(timer)
    }

    var body: some Scene {
        WindowGroup {
            #warning("fonts are not expanded </3")
            cisum.rootView
//                .fontWidth(.expanded)
                .persistentSystemOverlays(.hidden)
                .tint(cisum.playerAccentColor)
                .cisumGlassControls()
                .modelContainer(cisum.modelContainer)
                .onOpenURL { url in
                    PerfLog.info("Handling incoming URL: \(url.absoluteString)")
                    cisum.handleIncomingURL(url)
                }
                .onAppear {
                    PerfLog.mark("ios-root-view-appeared")
                }
        }
        .onChange(of: scenePhase) { _, newPhase in
            PerfLog.info("Scene phase changed: \(String(describing: newPhase))")
            cisum.handleScenePhaseChange(newPhase)
            // Picks up songs saved during this session.
            if newPhase == .background {
                CisumShortcuts.updateAppShortcutParameters()
                // Teaches Siri the playlist names, so it hears them in "play … on cisum".
                Task {
                    let titles = await cisum.siriPlaylists().map(\.title)
                    INVocabulary.shared().setVocabularyStrings(NSOrderedSet(array: titles), of: .mediaPlaylistTitle)
                }
            }
            // SiriKit's "play <anything> on cisum" needs the user's permission, asked once.
            if newPhase == .active, INPreferences.siriAuthorizationStatus() == .notDetermined {
                INPreferences.requestSiriAuthorization { _ in }
            }
        }
    }
}
