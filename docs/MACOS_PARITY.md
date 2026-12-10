# macOS parity with iOS 2.1

Audit of the macOS app (`macOS/macOS.xcodeproj`, scheme `macOS`) against iOS 2.1 build 10, written
on branch `claude/macos-parity-e7d6e1`. "Fixed" rows name the commit. Checked by running the app and
looking at it (dark; the main window is forced `.darkAqua` by design). Not pushed or merged.

## Feature table

| Feature | iOS behaviour | macOS status | Fix / reason |
|---|---|---|---|
| Home, Discover | Shelves; tapping plays or opens a page | Works (existing) | n/a |
| Search (overlay, history, scopes) | Overlay, recents, All/Artists/Songs/Playlists | Works (existing); checked on screen | n/a |
| Library page | Profile menu has New Playlist and Import Playlist | Both only in the empty state | **Fixed** `feat(macos): New Playlist and Import Playlist buttons` |
| Library import | `ImportServiceSheet` | Sheet compiles for Mac; opened from the new button | Fixed with the row above (sheet content not walked end to end: it needs signed-in services) |
| Albums list / album page | Album page with palette hero and track list | Tapping an album routed to `EmptyView` | **Fixed** `feat(macos): album detail page` (hero capped at 460pt) |
| Artists | Artist page | Works; title row restyled after the Figma desktop design | **Fixed** `feat(macos): artist title row` |
| Artist page, full Figma layout | n/a (iOS single column) | Two-column Top Songs / Latest Release, tall shelves, About, Featured Artists not built | **Not done**: only the title row (name + Play/Shuffle pill + follow star) follows the design. Follow-up |
| Playlists | Detail, rename, reorder, mix | Works; Add to Playlist and Share were missing from its menus | **Fixed** `feat(macos): add to playlist, share, Spotify connect` (Share uses `NSSharingServicePicker`) |
| Queue | Queue view with history, playing next, autoplay, reorder | Missing: the bar's queue button did nothing | **Fixed** `feat(macos): lyrics and queue panel`, then reshaped into the side player (next row) |
| Synced lyrics and skeleton | Lyrics view, skeleton while loading | Missing | **Fixed**, same commit (360pt panel right of the content; skeleton width no longer uses `containerRelativeFrame`, which resolved to the window) |
| Side player | Animated Artwork stage: cover, lyrics, queue, mode pill, title/star/more, progress, transport | Was a floating panel over the content | **Fixed** `feat(macos): side player panel`: full-height rounded panel on the right (cover at top fading into the palette colour, Lyrics / Artwork / Queue pill, AirPlay, close). Page content narrows to make room; the transport bar hides while it is open |
| Playlist page | Cover hero, Play/Shuffle, track list | Single column of iOS rows | **Fixed** `feat(macos): playlist page table`: cover beside title and summary, Play\|Shuffle pill, Search Playlist field, Song / Time / Artist / Album table with star and menu per row. Genre column and sort/filter pills not built (no genre data on `PlaylistItem`) |
| Search results | Top-result card, Artists, Songs | Plain row for the artist, one song column | **Fixed** `feat(macos): search and home layouts`: wide artist card with Shuffle/Play and their top songs inside it, larger artist circles, songs in a multi-column grid |
| Home | Shelves | Shelves only | **Fixed**, same commit: Home title and a Top Picks row of large cards over the shelves |
| Add to Playlist | Sheet from song menus, Now Playing | iOS-only sheet | **Fixed**: sheet runs on Mac; in bar "More" menu, search rows, playlist rows |
| Spotify connect / sign-in | Connect row on Profile | Showed "Unavailable" | **Fixed**: gate widened to `canImport(SpotifySDK)`; sign-in flow itself (needs an account) not exercised |
| Apple / Clerk sign-in | Sign in with Apple, email | Mac `LoginView` already had Mac branches | n/a (not exercised: needs an account) |
| Player Appearance | Settings > Player Appearance: theme, ASCII, grain, breathing | iOS-only; Settings row absent | **Fixed** `feat(macos): player appearance settings, menu bar commands and shortcuts` |
| Vinyl theme | Spinning record | Record backdrop is the Mac's window-wide design | Fixed: `Vinyl` keeps it |
| Animated Artwork theme | Cover hero with motion, ASCII, grain; Canvas/Apple motion video behind controls | Cover hero (`CoverHero`, ASCII, grain, breathing) now drives the window backdrop | **Partly fixed**: Canvas / Apple Music motion *video* (`MotionArtworkStore` + `LoopingVideo`) is not wired into the Mac backdrop. Blocked on a Mac design for where video sits; follow-up |
| Settings window | Pushes Player Appearance, Equalizer | Rows disabled: the SwiftUI `Settings` scene had no navigation stack; form was two loose columns | **Fixed** same commit (NavigationStack, grouped form, 560x620 minimum) |
| Equalizer, prefetch, transitions (`CisumSlider`), spatial audio, head gestures | Settings sections | Shared code, shows and works | n/a (Equalizer screen opened from the fixed row, not tuned) |
| Volume | Hardware buttons + `MPVolumeView` | Bar button did nothing | **Fixed** `feat(macos): wire the bar's volume button` (CoreAudio default output volume, follows external changes) |
| Hold volume buttons to skip | Playback Controls section | Hidden on Mac | **N/A**: needs hardware volume buttons |
| Miniplayer / Dynamic Island | Pill that expands to the full player | Floating transport bar (`PlayerBar+macOS`), lyrics/queue panel replaces the expanded player; `DynamicPlayerIsland+macOS` is dead code | Fixed by design; dead file left alone |
| Media keys / Now Playing | `MPRemoteCommandCenter` | Registered through the shared `NowPlayingCenter` | Wired; **not tested with a physical media key** |
| Menu bar and shortcuts | n/a | None existed | **Fixed**: Playback (next ⌘→, previous ⌘←, volume ⌘↑/⌘↓, shuffle/repeat ⌥⌘R), View (lyrics ⌥⌘L, queue ⌥⌘U, sidebar ⌥⌘S), Go (⌘1-3, search ⌘F, back ⌘[), Space plays/pauses unless a text field has focus |
| Rechords | `RechordsView` exists | Not referenced from any screen on either platform | **N/A**: not wired on iOS 2.1 either; protected code, left alone |
| Onboarding | 15-line stub | Same | **N/A**: not wired on either platform |
| Pull to refresh, haptics, orientation, lock-screen animated artwork, tab bar, zoom transitions | iOS-only | None apply | **N/A** |
| Window sizing | n/a | 1098x851 default, 860x560 minimum | Left as is; looked right |
| Hover / focus states | n/a | Bar, sidebar, pills have hover and help text | Left as is |

## Glass controls on macOS 14 and 26

`CisumSlider` (Settings) renders correctly in the Settings window on the macOS this was run on
(macOS 27 beta). `CisumGlassSegmented` and `cisumGlassControls` are not used by any Mac screen. The
transport bar deliberately uses a dark material + scrim, not Liquid Glass, because glass resolves
light grey in the forced-dark window. **macOS 14 was not run** (no second OS available), so the
macOS 14 fallback of these controls is unverified.

## Build and checks

- macOS: `xcodebuild -workspace cisum.xcworkspace -scheme macOS -destination 'platform=macOS' build` succeeds.
- iOS: `-scheme cisum -destination 'generic/platform=iOS Simulator'` builds clean on the final commit.
- Not verified: system light appearance of the Settings window (the main window is always dark),
  signed-in flows (Spotify, Clerk), a real media key press.
