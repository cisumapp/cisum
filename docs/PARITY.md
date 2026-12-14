# iOS ↔ Android parity

The spec is iOS 2.1 (build 10), `~/Programming/Swift/SwiftUI/cisum`. Android is a native
Compose port. It reaches the Swift SDKs through `CisumBridge.aar` (`swift/SwiftBridge.kt` →
`Packages/StreamingKit/AndroidBridge/Sources/BridgeCore/Bridge.swift`).

Status: **done** means it matches iOS in layout, values and motion. **partial** means it works but
differs, and the note says how. **missing** means not started. **blocked** means it can't be built
yet; the note gives the reason. Paths are relative to `Modules/` on iOS.

Verification: `./gradlew :app:assembleDebug`, plus screenshots in `docs/screenshots/` from a
Pixel 10 emulator on API 31 (Android 12, the app's minSdk). API 31 has no AGSL, so the breathing
cover and ASCII art (API 33+) are not screenshot-verified. Rows marked "built before this pass"
existed already and haven't been compared against iOS values.

Design rule for Android: no liquid glass. Floating controls are Material 3 components (`Surface`,
`NavigationBarItem`, `Slider`, `IconButton`) shaped, coloured and animated like the iOS ones.

## Bridge: what Swift exports today

`youtube.search`, `youtube.searchSongs`, `youtube.searchArtists`, `youtube.searchPlaylists`,
`youtube.suggestions`, `youtube.charts`, `youtube.resolve`, `youtube.warmUp`, `youtube.solveN`,
`itunes.search`, `itunes.lookup`, `lyrics.best`, `spotify.search`, `spotify.canvas`,
`queue.*` (PlaybackQueue), `home.load`/`refresh`/`loadMore`/`state` (HomeViewModel),
`listen.begin`/`tick`/`finish`, `history.jumpBackIn`/`recentPlays`/`import`, `search.record`/`remove`/`top`, `library.state`/`items`/`isSaved`/`toggleSaved`/`add`/`remove`/`create`/`rename`/`delete`/`local`, `catalog.artist`/`albumTracks`/`playlistTracks`, `search.federated`, `match.youtube`/`forget`.

### Bridge tasks (Swift side, iOS repo; one `case` in `Bridge.swift` each)

| Call to add | Wraps | Unblocks |
|---|---|---|
| `spotify.session.*` (login, token, library) | `Authentication/Streaming/SpotifySessionCoordinator.swift` | Spotify connect, Spotify import |
| `youtube.oauth.*`, `youtube.library` | `Authentication/AuthService.swift`, `Library/Importing/YouTubeImportService.swift` | Signed-in YouTube library import |
| `plugins.registry`, `plugins.install` | `Plugins/Registry/RegistryClient.swift`, `PluginStore.swift` (ProviderSDK) | Plugins screen with real data |
| `analysis.track(url)` | `PlaybackCore/Analysis/*` (BeatThis, TempoAnalyzer, KeyAnalyzer) | AutoMix beat-matched transitions |

## Shared design system (`Shared/Aesthetics`)

| Feature | iOS file | Android | Status | Notes |
|---|---|---|---|---|
| Brand palette (light/dark) | `UI/Extensions/Color+Extension.swift` | `ui/theme/Color.kt` | done | |
| Role tokens: surfaces, text primary/secondary/tertiary, on-accent, destructive, link, warning, fills, separator, on-media | `UI/DesignTokens.swift` | `ui/theme/Color.kt` (`CisumColors`) | done | |
| `CisumButtonStyle` prominent/secondary (capsule, press 0.97 scale, 0.8 opacity, easeOut 0.15) | `UI/DesignTokens.swift` | `ui/components/CisumButton.kt` | done | |
| iOS type ramp | system Dynamic Type | `ui/theme/Type.kt` (`IOSFont`) | done | Fixed sizes. No Dynamic Type scaling beyond the system font scale. |
| Skeleton box + shimmer (linear 1.15 s, repeat forever) | `UI/Skeleton/SkeletonBox.swift`, `Shimmer.swift` | `ui/components/Skeleton.kt` | done | |
| Glass surfaces (tab bar, mini player, circles) | `UI/Components/CisumGlass.swift`, `CisumBackdropGlassView.swift` | `ui/components/TabBar.kt` `BarSurface` (Material 3 `Surface`) | done | By design not glass on Android: capsule `Surface` in the system-material colour with an 8 dp shadow and a 0.5 dp hairline. Kyant backdrop removed. |
| Glass press spring (response 0.3, damping 1) | `CisumGlass.swift:94` | `ui/components/Motion.kt` `glassPress` | partial | 0.96 dip on spring (0.3, 1), used by the Animated Artwork pills, the mini player and the bar circles. No 4 % brightness lift. |
| Glass segmented control, matched selection pill | `CisumGlassControls.swift` | `SearchScreen.kt` `SegmentedControl` | partial | Sliding pill on a spring (0.8 damping, stiffness 500); not glass and not iOS's values. |
| Liquid glass slider and switch | `LiquidGlassKit/LiquidGlassSlider.swift`, `LiquidGlassSwitch.swift` | `ui/components/Form.kt` `CisumSlider`, Material `Switch` | partial | Material 3 `Slider` restyled as UISlider: 4 dp track, no gap or stop dot, 28 dp white thumb with shadow (screenshot 02). Switch is Material's, tinted green. No stretch. |
| Stretchy slider / music scrubber | `Slider/StretchySlider.swift`, `MusicProgressScrubber.swift` | `NowPlayingView.kt` `MusicProgressScrubber` | partial | Material 3 `Slider` with `SliderConfig.playbackProgress` values: no thumb, 7 dp track growing to 17 dp on spring (0.3, 1) while scrubbing, solid white fill under the finger (screenshot 06). No rubber-band stretch past the ends. |
| Marquee text (linear, width/30 s) | `Components/MarqueeText.swift` | — | done | Only used in its own `#Preview` on iOS. Nothing to port. |
| Navigation bar, large title collapse (spring 0.5/0.9) | `Navigationbar/*` | `CisumComponents.kt` `NavigationBarView` | partial | Built before this pass; motion values not yet checked against iOS. |
| Variable blur under nav bar | `VariableBlur/*` | — | missing | Plan: `RenderEffect` blur masked by a gradient (API 31+). |
| Palette scroll view (hero art, palette background, easeOut 0.35) | `Media/PaletteScrollView.swift` | `ui/components/PaletteScrollView.kt` | partial | Held hero, dim to 0.3, palette page colour (easeOut 0.35), 48 dp seam fade. No pull-down stretch (Android stretch overscroll instead). |
| Image palette extraction | `ImageColorExtractor.swift` | `ui/components/Palette.kt` | done | `ImageColorExtractor` ported as is: 36×36 thumbnail, edge background, YUV buckets, W3C contrast, dark/light regulation. |
| Profile button, profile menu, matched "PROFILE" morph (smooth 0.3/0.32/0.2) | `Components/ProfileButton.swift` | `CisumComponents.kt` `ProfileButton` | partial | Button exists. The morph into the profile sheet is not ported. |
| Tab bar and its Search states | `Tabbar/iOSTabView.swift`, `Tabbar/iOS26TabBar.swift`, `Config/ResponsiveLayout.swift` (AccessoryOffsets) | `ui/components/TabBar.kt` `TabBar` | done | Pill of three tabs (item clamp(w/3, 60·s, 90·s) × 56·s, 3·s padding) and a 62·s Search circle, 21·s in, 12 apart, on `.bouncy`. Tabs tinted textPrimary / textSecondary as Aesthetics. Search: pill collapses to a 45·s circle with the last tab, the circle opens into the field ("Search music", clear button). Keyboard: circle goes, 45·s close button on the right (closes Search, as iOS 27 does), mini player hides, bar 10·s above the keyboard (`adjustResize`). Bottom: 21 dp, or the nav bar + 8. Measured against the iOS 27 sim within 1–3 dp. Release: lens drag 7.4 ms median, 0 jank. |
| iOS 26 tab bar lens | `Tabbar/iOS26TabBar.swift` | `ui/components/TabBar.kt` `TabPill` | partial | Faint capsule behind the selected tab; press lifts it 1.2× into a brighter wash, drag moves it across the pill and magnifies the tab under it 1.15×, release springs to the nearest tab and selects it. ponytail: no velocity squash. |
| Card open transition | `Cards/CardOpenTransition.swift`, `TransitionConfig.swift` (smooth 0.3) | — | missing | Destinations exist now; the zoom from the card is phase 6. |
| Player zoom transition (mini → full) | `Overlays/PlayerZoomTransition.swift`, `RootView.swift` (`.navigationTransition(.zoom)` on the cover) | `ui/components/PlayerZoomTransition.kt` `PlayerZoomCover` | done | Matched frame by frame to an iOS 27 sim recording: a rounded card grows out of the mini player's frame to the screen (pill radius → 48 dp → square), the player coming out of a grey wash while the pill's face fades over the first third (ponytail: iOS blurs it; a full-screen blur cost 38–90 ms a frame on the emulator); the page behind dims 22 % and stays put; the tab bar stays under the cover and the pill hides while it is up. Close runs it backwards. Drag down shrinks the card under the finger; past a fifth of the screen or a flick it zooms back into the pill. Spring response 0.3 s, damping 0.9. Measured from screen recordings: iOS open 317 ms; Android open 358 ms, close 225 ms, 21 ms frames with no stalls. |
| Vinyl disk, grooves, label | `Components/Player/Vinyl.swift`, `VinylBackdrop.swift` | `NowPlayingView.kt` `VinylDisk` | partial | Built before this pass; motion values not yet checked against iOS. |
| Vinyl spin (33⅓ rpm, eases to stop on pause) | `Components/Player/VinylSpin.swift` | `NowPlayingView.kt` `rememberVinylRotation` | partial | Built before this pass; motion values not yet checked against iOS. |
| Vinyl backdrop inset (smooth 0.25) | `VinylBackdrop.swift:65` | `NowPlayingView.kt` | partial | Built before this pass; motion values not yet checked against iOS. |
| ASCII artwork shader | `UI/Shaders/ASCIIArt.swift` | `ui/screens/player/CoverEffects.kt` | done | `ASCIIArt.metal` ported line for line to AGSL (`RuntimeShader`). Android 13+; 12/12L show the plain cover. |
| Cover motion: breathing, warm/cool light, film grain | `UI/Shaders/CoverMotion.swift` | `ui/screens/player/CoverEffects.kt`, `CoverHero.kt` | done | `CoverMotion.metal` ported to AGSL: breath, warm/cool light, grain, 20 fps clock, speed change without a jump. Android 13+. |
| Looping video (Canvas / motion artwork) | `UI/Video/LoopingVideo.swift` | — | blocked | Its only source on iOS is Apple Music motion artwork (`MotionArtworkStore`), which Android can't reach. Spotify Canvas (`spotify.canvas` is exported) would be the Android source; not started. |
| Pull to refresh | `Modifiers/PullToRefresh.swift` | `HomeScreen.kt` (Material `PullToRefreshBox`) | partial | Home only, as iOS. Native Android indicator instead of iOS's ProgressView, no 40 pt content push. |
| macOS window chrome, split view | `UI/Window/*` | — | blocked | macOS only. Not applicable to Android. |
| Tab bar geometry debug probes | `Tabbar/Debug/*` | — | blocked | iOS debug tooling. Not shipped. |

## Screens and features

| Feature | iOS file | Android | Status | Notes |
|---|---|---|---|---|
| Home feed (charts, recents, sections) | `Features/Home/HomeView.swift`, `HomeCore/HomeViewModel.swift` | `ui/screens/home/*` | partial | Top Songs, Trending, "Recommended for You" (YouTube Music sections + main feed, paged 4 times) and the 6-hour cache all come from Swift's `HomeViewModel` over `home.*` (Swift branch `android-core`); charts follow the device country. Fixes the artists-as-songs charts bug. Left: tapping an album, artist or playlist card does nothing (those screens are phase 4); main-feed videos have no thumbnail (the SDK returns none, iOS too); grid and cards not yet matched frame by frame (phase 6). Screenshots 13, 14. |
| Discover | `Features/Discover/DiscoverView.swift` | `ui/screens/discover/*` | partial | Built before this pass; layout not compared screen by screen. |
| Search: results, top result, sections | `Features/Search/SearchView.swift`, `SearchResultsList.swift`, `SearchViewModel.swift` | `ui/screens/search/*` | partial | One federated search from Swift's SearchCore (`search.federated`, 1.3–5 s on the emulator): Spotify, YouTube Music, YouTube and Apple Music fetched at once, ranked by `SearchRanking`, and the list's choices (named artist card and its songs, artist bubbles, playlist shelf) from `SearchSelection`, all shared with iOS. Debounce 0.4 s suggestions / 0.6 s search, and a completed query is not searched again, as on iOS. Phase 6 layout pass against the iOS 27 simulator (same query, light mode): Recent Searches list (headline header, 52 pt rows, outlined clock, inset separators, swipe to delete), loading skeleton (7:6 card + 4 rows, 72 pt down), empty and error states, top-artist card, Artists / Songs / In Your Library / Playlists sections, song row menu (Save, Add to Playlist). Playlists are `PlaylistCard`s (see below). Left: Spotify playlists (iOS imports them on tap). Spotify and Apple Music songs are matched to YouTube Music when played (`match.youtube`). Screenshot 20. |
| Search suggestions | `Search/SuggestionRanker.swift` | `SearchViewModel.kt` | partial | Built before this pass; ranking not compared to `SuggestionRanker`. |
| Search history | `Search/SearchHistoryStore.swift` | `SearchViewModel.kt` | done | Swift keeps it (`search.*`: SQLite behind `SearchHistoryStoring`, same normalisation and ranking as the SwiftData store: most played from, most searched, newest). The 15 top entries show when the field is empty, as on iOS. Old AppSettings list moved over once. |
| Track card / list item / skeletons | `Features/Tracks/*` | `CisumComponents.kt` | partial | Built before this pass; motion values not yet checked against iOS. |
| Track card "out" animation (easeOut 0.6, delay 0.1) | `Tracks/TrackCard.swift:95` | `CisumComponents.kt` `TrackCard` | partial | Built before this pass; motion values not yet checked against iOS. |
| Album page | `Features/Albums/AlbumView.swift`, `AlbumCover.swift` | `ui/screens/album/AlbumScreen.kt` | partial | Layout, palette, cover hero, Play/Shuffle, numbered rows match. Tracks come from Swift's `Catalog` (`catalog.albumTracks`: YouTube Music album, or Apple's catalogue for iTunes-only releases), filled with the album's artist and artwork as `RemoteAlbum` does. Opened from Home cards, artist shelves and Go to Album; an album known only by name still falls back to a filtered song search. iTunes rows are matched to YouTube Music when played (`match.youtube`). Screenshots 10, 19. |
| Album card (extrusion shape) | `Albums/AlbumCard.swift`, `ExtrusionShape.swift` | — | missing | |
| Artist page | `Features/Artists/ArtistView.swift`, `ArtistCatalogSections.swift` | `ui/screens/artist/ArtistScreen.kt` | partial | From Swift's `Catalog` (`catalog.artist`, ~1.3 s): wide photo hero (max(260, 56%)), name and Shuffle / Play lifted 80 over it, Top Songs, Albums / Singles & EPs (iTunes years merged), Playlists, Fans Also Like, About with More/Less, skeleton while loading. Opened from search artists, Home cards and similar artists. Left: Follow and Saved Songs row (need the `Artist` model, 3c), toolbar hand-over, legibleForeground. Screenshot 18. |
| Artist page reveal (easeOut 0.35) | `ArtistView.swift:115,199` | `ArtistScreen.kt` | done | Skeleton → sections crossfade, easeOut 0.35. |
| Playlist card and its open transition | `Aesthetics/Cards/CardOpenTransition.swift`, `CardStyle.swift`, `Media/DetailPage.swift`, `Playlists/PlaylistCard.swift`, `PlaylistCover.swift` | `ui/components/CardOpenTransition.kt`, `DetailPage.kt`, `ui/screens/playlists/PlaylistCard.kt` | partial | 175·s cover with the palette-tinted fan (offset, rotate, scale 0.8 as SwiftUI composes them) and paper label; press dips to 0.95. Tap: the hero grows from the card to width × (width + 50) on smooth 0.3, drawn over the pages and under the tab bar; title and date (device locale) blend in, then song count, Play / Shuffle and inked rows (skeleton crossfaded in, easeOut 0.3). Pull down at the top, swipe from the left 60 dp, or Back closes it. Search uses it. Left: header "…" menu (Share, Add to Library), Spotify Blend / history buttons, mixes; Library and Home still use the album-page layout. Measured with the host GPU: open 22 ms median, 0 janky frames. |
| Playlist page (remote) | `Features/Playlists/PlaylistCard.swift` | `ui/screens/album/AlbumScreen.kt` | partial | Tracks from `catalog.playlistTracks`; drawn with the album page's layout for now, not `PlaylistCard`'s. Opened from search playlists, Home cards and artist shelves. |
| Playlist tracks reveal (easeOut 0.3) | `PlaylistCard.swift:193` | — | missing | Comes with a `PlaylistCard`-faithful page (phase 6). |
| Library playlists (local, create, add to) | `Playlists/PlaylistLibraryStore.swift`, `Library/PlaylistDetailView.swift`, `Player/UI/AddToPlaylistSheet.swift` | `data/repository/LibraryRepository.kt`, `ui/screens/library/*`, `player/SongActionButtons.kt` | partial | Swift keeps playlists (`library.*`: SQLite behind `PlaylistStoring`, the protocol iOS's `PlaylistLibraryStore` also conforms to; Save is the shared `toggleSaved`). Create, add (sheet as on iOS), remove (with a confirm), delete (long-press a tile). Left: rename UI, reorder, the full PlaylistDetail page (cover, mix, share). Screenshot 16. |
| Mix editor | `Playlists/MixEditorView.swift` | — | blocked | Needs AutoMix (`analysis.track`) to be meaningful. |
| Playlist share link | `Playlists/PlaylistShareLink.swift`, `ShareSheet.swift` | — | missing | |
| Library home (categories, saved songs) | `Features/Library/LibraryView.swift`, `LibraryCollections.swift` | `ui/screens/library/*` | partial | Playlists / Songs / Albums / Saved rows, Recently Added grid, empty state and New Playlist, all from Swift's `LibraryIndex` (`library.state`). Songs page has search and the three sorts; Albums grid and album page; Play / Shuffle pill. Left: Artists row (iOS lists followed artists, needs `Artist` in 3c), Import. Screenshot 15. |
| Library import: Apple Music, local files | `Library/Importing/AppleMusicImportService.swift`, `LocalFileImportService.swift` | — | blocked | Apple Music is iOS only. Local files: Android has MediaStore; not started. |
| Library import: Spotify, YouTube | `Importing/SpotifyImportService.swift`, `YouTubeImportService.swift` | — | blocked | Needs `spotify.session.*` / `youtube.library`. |
| Import progress toast | `Importing/UI/ImportProgressToastView.swift` | — | blocked | Comes with import. |
| Now Playing (vinyl theme) | `Player/UI/Default/*` | `ui/screens/player/NowPlayingView.kt` | partial | Built before this pass; motion values not yet checked against iOS. |
| Now Playing footer: lyrics/queue toggles (spring 0.5/0.85) | `Default/Controls/NowPlayingFooter.swift` | `NowPlayingView.kt` `FooterControls` | done | |
| Artwork ↔ lyrics/queue mode (spring 0.6/0.8) | `Default/Stage/NowPlayingArtwork.swift` | `NowPlayingView.kt` | done | |
| Transport buttons bounce (easeOut 0.2) | `Components/Buttons/*` | `NowPlayingView.kt` | partial | Built before this pass; motion values not yet checked against iOS. |
| Synced lyrics: scroll to active (spring 0.6/0.8), distance blur/scale/opacity (spring 0.6/0.75), syllable fill, estimated word timing, tap to seek | `Default/Stage/SyncedLyricsView.swift` | `ui/screens/player/LyricsView.kt` | done | Blur uses `Modifier.blur` (API 31+); older devices get opacity and scale only. |
| Plain lyrics | `Default/Stage/PlainLyricsView.swift` | `LyricsView.kt` | done | |
| Lyrics skeleton (8 lines, shimmer, edge fade) | `Default/Stage/LyricsView.swift` | `LyricsView.kt` | done | |
| Lyrics unavailable state | `LyricsView.swift` | `LyricsView.kt` | done | |
| Queue: Playing Next, reorder, remove, shuffle/repeat | `Default/Stage/NowPlayingQueueView.swift`, `PlaybackCore/Queue/PlaybackQueue.swift` | `ui/screens/player/QueueView.kt`, `service/PlaybackController.kt` | done | Order, shuffle and mode come from Swift's `PlaybackQueue` over `queue.*` (needs Swift branch `android-core`); Media3's playlist mirrors it with its own shuffle off. The artwork transport cycles iOS's single mode (off → shuffle → repeat all → repeat one). Screenshot 12. |
| Mini player | `Player/UI/DynamicPlayerIsland.swift`, `ResponsiveLayout.swift` | `ui/components/TabBar.kt` `MiniPlayer` | done | 48 dp capsule, 21 in (28 in Search), 8 above the bar (18 over the field): 38 dp round cover, semibold title, back / play / forward in 44 dp targets 14 apart, back and forward at 0.35 when there is nothing to skip to. Tap or swipe up opens the player; a sideways swipe past 50 skips. |
| Player expand/collapse pan | `ExpandablePlayer.swift:161,177` | `ui/components/PlayerZoomTransition.kt` | done | iOS 26+ path is the zoom cover above; the iOS 17/18 hand-rolled pan is not ported (Android follows the iOS 26 look). |
| Player background: palette (easeInOut 0.5), cover (smooth 0.45), video blur (smooth 0.5) | `Components/PlayerBackground.swift` | `ui/screens/player/CoverHero.kt` | partial | Cover hero (palette edge easeInOut 0.5, cover smooth 0.45) done. Video layer missing with Animated Artwork. |
| Animated Artwork theme (Spotify Canvas) | `UI/AnimatedArtwork/ArtworkNowPlayingView.swift` | `ui/screens/player/ArtworkNowPlayingView.kt` | partial | Layout, CoverHero (breathing/ASCII), lyrics-left/queue-right strip, title/capsule swap. No motion video (Apple Music only on iOS); pills are translucent fills, not glass; capsule actions are Share only. Screenshots 06–08. |
| Animated Artwork mode spring (0.42/1) | `ArtworkNowPlayingView.swift:36` | `ArtworkNowPlayingView.kt` | done | `IOSMotion.spring(0.42, 1)` on stage, title and capsule. |
| Theme picker (Vinyl / Animated Artwork) | `UI/PlayerTheme.swift`, `PlayerThemeSettings.swift` | `data/settings/AppSettings.kt`, `PlayerAppearanceScreen.kt` | done | Saved in Player Appearance; `PlayerScreen` switches between Vinyl and Animated Artwork. |
| Player Appearance (live preview, ASCII detail, grain, breathing speed, Save/Cancel/discard) | `UI/PlayerAppearanceView.swift` | `ui/screens/settings/PlayerAppearanceScreen.kt` | done | Draft + Save/Cancel/discard dialog, 393×560 preview at 0.4, reversed detail slider, grain %, breathing ×, Reset. Screenshots 03, 04. ASCII section hidden below API 33, where its shader can't run. |
| Active stream label | `Components/ActiveStreamLabel.swift` | `NowPlayingView.kt` `InfoBadge` | partial | Built before this pass; motion values not yet checked against iOS. |
| Song action buttons (like, add to playlist, share) | `Components/SongActionButtons.swift` | `ui/screens/player/SongActionButtons.kt` | partial | Star (saved state from Swift, haptic), Add to Playlist, more menu (Share, Add to Playlist) in both themes; the artwork pill picks the airy or tight layout like `ViewThatFits`. Left: menu's mode and Equalizer items. Screenshot 17. |
| Volume slider | `Components/Slider/VolumeSlider.swift` | `NowPlayingView.kt` `VolumeSlider` | partial | Built before this pass; motion values not yet checked against iOS. |
| AirPlay button | `Components/Buttons/AirPlayButton.swift` | `ArtworkNowPlayingView.kt` `OutputSwitcherButton` | partial | System output switcher (`MediaRouter2`, Android 14+) in the Animated Artwork theme. Vinyl theme has no button yet. |
| Lock screen / now playing center | `Player/NowPlayingCenter.swift` | `service/MediaPlaybackService.kt` | done | |
| Dynamic Island / Live Activity | `UI/DynamicPlayerIsland.swift` | — | blocked | iOS only. The media notification covers it. |
| macOS player bar, island | `PlayerBar+macOS.swift`, `DynamicPlayerIsland+macOS.swift` | — | blocked | macOS only. |
| Settings screen | `Features/Profile/SettingsView.swift` | `ui/screens/settings/SettingsScreen.kt` | partial | Player, Prefetch, Playback, AirPods, Network, Diagnostics sections. Head Gestures and volume-button rows omitted (no Android API). |
| Prefetch settings (adaptive, mode, Wi-Fi 1–10, cellular 1–5, suggestion pipeline) | `SettingsView.swift`, `Caching` | `SettingsScreen.kt`, `MediaPlaybackService.kt` | done | Wi-Fi/cellular counts choose how many upcoming tracks the service resolves; Metadata Only skips the byte pre-cache. Suggestion pipeline toggle stored only. |
| Song transitions (Off/Crossfade/AutoMix, 0–12 s) | `Player/PlaybackControlSettings.swift`, `PlaybackCore/Engine/Crossfade.swift` | `SettingsScreen.kt` | partial | Setting stored and shown. Crossfade needs a two-player handover in `PlaybackController`; not wired. AutoMix needs `analysis.track`. |
| Equalizer | `UI/EqualizerView.swift`, `Player/EqualizerSettings.swift`, `Engine/Equalizer.swift` | `ui/screens/settings/EqualizerScreen.kt` | partial | UI matches (10 bands, presets, Custom). Audio goes through `audiofx.Equalizer`, whose 5-ish device bands sample the iOS curve on a log axis. |
| Spatialize stereo | `SettingsView.swift` | `SettingsScreen.kt` | partial | Toggle sets Media3 spatialization behaviour (Android 12L+ spatializer). No AirPods head tracking. |
| Head gestures | `Player/HeadGestures.swift`, `PlaybackCore/Motion/HeadGestureDetector.swift` | — | blocked | CoreMotion `CMHeadphoneMotionManager` (AirPods) has no Android API. |
| Network diagnostics | `SettingsView.swift` (Network) | `SettingsScreen.kt` | done | |
| Hold volume buttons to skip | `Player/SystemVolumeController.swift` | — | blocked | Android can't intercept hardware volume keys from a background media app without an accessibility service. |
| Diagnostics: active stream | `PlaybackCore/Diagnostics/ActiveStreamDiagnostics.swift` | `SettingsScreen.kt` | done | |
| Profile screen | `Features/Profile/ProfileView.swift` | `ui/screens/profile/*` | partial | Existing Material card UI plus a Settings link. Not restyled to `ProfileView`. |
| Listening history | `Profile/ListeningHistoryStore.swift`, `Player/PlayerViewModel.swift` | `data/repository/ListeningHistory.kt` | done | Swift keeps it (`listen.*`, `history.*`: SQLite behind `ListeningHistoryStoring`). A play counts the seconds actually heard from playhead ticks (`ListenTally`, shared with iOS) and is recorded when the next begins, if a second or more. Jump Back In reads `history.jumpBackIn`. Old JSON file moved over once. |
| Rechords recap (staggered bars, linear 3 s count-up) | `Features/Rechords/RechordsView.swift` | — | done | Nothing in iOS 2.1 imports the Rechords module or presents `RechordsView` (only its `#Preview`). Nothing to port until iOS ships it. |
| Radio (world stations) | `Features/Radio/Radio.swift` | — | done | iOS 2.1 ships Radio as an empty module (a header comment, no views). Nothing to port. |
| Song radio (endless queue) | `Core/StationMixer` | — | missing | |
| Plugins list, detail, sort | `Features/Plugins/UI/*` | — | blocked | Needs `plugins.registry` / `plugins.install`. ProviderSDK modules are Swift. |
| Onboarding | `Features/Onboarding/OnboardingView.swift` | — | done | iOS `OnboardingView` is a two-line placeholder that no screen presents. Nothing to port. |
| Sign in (steps, spring 0.4/0.85 & 0.45/0.85, disabled easeInOut 0.2) | `Authentication/LoginView.swift` | `ProfileScreen.kt` `GoogleSignInWebView` | partial | Google sign-in WebView works. Apple sign-in is iOS only. The stepped flow and its springs aren't ported. |
| Spotify connect | `Profile/SpotifyLoginView.swift`, `Authentication/Streaming/*` | — | blocked | Needs `spotify.session.*`. |
| Streaming provider settings | `Authentication/Streaming/StreamingProviderSettings.swift` | — | blocked | Comes with Spotify connect. |
| Playback resolution (candidates, ranking, fallback ladder) | `PlaybackCore/Resolution/*`, `Matching/SongMatcher.swift` | `service/stream/StreamUrlResolver.kt` | partial | YouTube streams via `youtube.resolve`. A Spotify or Apple Music song (search, album rows) stays in the queue as itself and is matched when the player opens it: `match.youtube` runs iOS's `SongMatcher` against YouTube Music (variants kept apart, user uploads refused, official audio first) and keeps the answer in SQLite, so it runs once per song (~1 s, then a lookup). Not ported: ranking streams across providers and the cached-URL step, since Android plays only YouTube and Media3 caches the audio. |
| Audio cache, range chunking, next-track pre-cache | `PlaybackCore/Cache/*` | `service/stream/*` | done | |
