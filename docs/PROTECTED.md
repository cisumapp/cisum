# Protected: important, do not delete

These are planned or load-bearing features. They may look unused to a static dead-code scan
(nothing calls them *yet*), which is exactly why they are listed. Dead-code cleanups must skip
everything here. Files carry a `// KEEP:` comment pointing back to this list.

## Named by the owner

| What | Where |
| --- | --- |
| **Rechords** (listening recap) | `Modules/Features/Rechords/` incl. `PlayTrackingInfrastructure.md`, fonts, `RechordsView`, `FontRegistration` (`printRegisteredFontName`) |
| **AirbudsKit** | `Packages/StreamingKit/AirbudsKit` (separate repo, git submodule; not editable from this repo) |
| **RadioKit** | `Packages/StreamingKit/RadioKit` (submodule) and its app-side module `Modules/Features/Radio/` |
| **ImageColorExtractor / palette code** | `Modules/Shared/Aesthetics/Sources/Aesthetics/ImageColorExtractor.swift` (`ImageColorExtractor`, `ImageColorPalette`, `dominantColor`, `paletteURL`), `UI/Components/Media/PaletteScrollView.swift`, palette use in `Playlists/PlaylistCard.swift`, `Albums`, `Artists`, `Legibility.swift` |

## Named by the owner, mid-run

| What | Rule |
| --- | --- |
| **Aesthetics module** (`Modules/Shared/Aesthetics/`) | "really important for cisum". No deletions or edits in this module. Dead-looking symbols found there are only listed in the cleanup report. |

## Same family: later-stage features that currently have no caller

Found by the dead-code scan, kept on purpose.

| What | Why it is kept | Where |
| --- | --- | --- |
| Listening history sessions (`startSession`, `finishSession`, `markScrobbled`) | the data Rechords and the scrobbler are built on | `Profile/ListeningHistoryStore.swift` |
| Last.fm connect + now-playing + history (`startConnection`, `recordNowPlaying`, `recentPlayHistory`, `clearConnection`, `LastFMConnectionFlow`, `authorizeUrl`) | scrobbling feature, half wired | `Profile/LastFM/` |
| Song radio / endless queue | radio seeding | `Core/StationMixer.swift` |
| Other StreamingKit packages (`SpotifySDK`, `YouTubeSDK`, `LyricsKit`, `iTunesKit`, `ProviderSDK`, `AndroidBridge`) | the owner's self-built SDKs | `Packages/StreamingKit/` |
| Provider cases `kuwo`, `kugou`, `qqMusic`, `tencentMusic`, `neteaseMusic` | planned providers; also part of persisted raw values | `Models/MediaProvider.swift` |
| Plugin settings API (`PluginStore.setSetting`) | plugin system | `Plugins/PluginStore.swift` |
| Mixing / AutoMix work | in progress on another branch, do not touch | `PlaybackCore` (`MixRecipe`, `TransitionPlanner`, `FilterAutomation`, Beat This!), `docs/plans/mixing.md` |

## Borderline, decision needed from the owner

See the cleanup report. Everything listed there is **kept** until the owner decides.
