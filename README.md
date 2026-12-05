# DuoPlayer

A multi-pane media player for iPhone Duo (and any iPhone or iPad). It plays 1–4 videos at once, and each pane has its own controls. It runs on VLC's playback engine (MobileVLCKit / libVLC), so it opens the same formats VLC does: MKV, AVI, HEVC, AV1, FLAC, and network streams.

## What it does

- **1–4 panes.** Use the toolbar's 1 / 2 / 3 / 4 selector to set how many panes are on screen.
- **Separate controls for each pane.** Every pane has its own play/pause, ±10 s skip, seek bar, volume (up to 150 % boost), mute, speed (0.5×–2×), loop, and its own source (a file or a stream URL).
- **Layout that adapts to the screen.** For each screen shape, the app picks the row arrangement that gives the smallest pane the most 16:9 picture. On the narrow outer display, panes stack vertically. On the wide inner display or in landscape, they form a grid. When you fold, unfold, or rotate, the layout switches without restarting playback, because each pane's video surface moves to its new spot instead of being rebuilt.
- **Audio mixer.** By default you hear every pane at once. The mixer button in the toolbar opens a panel with a volume slider (0–150 %) and a mute button for each pane, so you can balance the videos against each other. **Reset** puts every pane back to 100 % and unmuted. Choose "Focused only" in the mixer to hear only the pane you last tapped. The 🎧 button in a pane makes it the only one you hear.
- **Clean screen.** The 👁 button in the toolbar hides every icon on screen: the toolbar, each pane's controls, and the focus border. Long-press any video to bring them back. Long-press again to hide them.
- **Zoom (dolly in).** Each pane has its own digital zoom, up to 100×. Pinch on a video to zoom around your fingers, and drag to move around a zoomed picture. In the pane's controls, hold **+** to dolly in or **−** to dolly out. The zoom readout between them opens presets (1×, 2×, 5×, 10×, 20×, 50×, 100×), which glide smoothly to that zoom, and a **Dolly speed** setting (slow, medium, fast). **Match all panes** sets every pane to the same zoom. Zoom enlarges the decoded picture, so it gets soft at high zoom.
- **Play all / Pause all** buttons are in the toolbar. You can collapse the toolbar to a small grid button.
- Controls hide on their own after 4 s while a pane is playing. Tap a pane to show its controls again.

## Installing without a Mac (GitHub + Sideloadly on Windows)

**1. Build the app on GitHub**
1. Sign in at github.com and create a **New repository**. Leave it empty, with no README.
   - **Public** repos get free Mac build time with no limit.
   - **Private** repos use your free monthly minutes. Mac minutes count 10×, so expect roughly 10–20 builds a month.
2. On the repo page, click **uploading an existing file**. Drag in *everything inside* the `DuoPlayer` folder, including the `.github` folder, then click **Commit changes**.
3. Open the **Actions** tab. A **Build IPA** run starts by itself. If it doesn't, click **Build IPA → Run workflow**. A build takes about 10–15 minutes.
4. When the run shows a green check, open it and download **DuoPlayer-ipa** under **Artifacts**. Unzip it to get `DuoPlayer.ipa`.

   If the run fails, open the step with the red ✗. The error message at the bottom of that step's log shows what went wrong.

**2. Install it on the phone**
1. Install **iTunes** from apple.com, not the Microsoft Store version. Sideloadly needs its drivers.
2. Install **Sideloadly** from sideloadly.io.
3. Plug in the phone with a cable and tap **Trust** on the phone.
4. In Sideloadly, drag in `DuoPlayer.ipa`, enter your Apple ID, and click **Start**. Sideloadly may ask for a two-factor code.
5. On the phone, go to **Settings → Privacy & Security** and turn on **Developer Mode**. The phone restarts. Then go to **Settings → General → VPN & Device Management** and trust your Apple ID.

With a free Apple ID, the install expires after 7 days. Reopen Sideloadly and install again; your files in the app are kept.

## Building (requires a Mac)

You can't build iOS apps on Windows, so you need a Mac with Xcode 16 or later.

```sh
brew install xcodegen cocoapods
cd DuoPlayer
xcodegen generate        # creates DuoPlayer.xcodeproj from project.yml
pod install              # downloads MobileVLCKit (~a few hundred MB)
open DuoPlayer.xcworkspace
```

In Xcode, select the DuoPlayer target and go to **Signing & Capabilities**. Choose your team, and change the bundle ID if Xcode asks you to. Plug in the phone and press Run. A free Apple ID can sideload the app, but the install expires after 7 days. A paid developer account removes that limit.

## Getting media onto the phone

- **Files app:** in a pane, tap File. iCloud Drive, On My iPhone, and connected SMB servers all work.
- **Finder:** connect the phone, open the Files tab, and drag videos onto DuoPlayer.
- **Stream:** in a pane, tap URL and enter an `http(s)`, `hls`, `rtsp`, `rtmp`, or `smb://` address.

## Performance notes

- MobileVLCKit uses VideoToolbox hardware decoding for H.264 and HEVC by default. Four 1080p streams should be fine on a current A-series chip. Four 4K HEVC streams at once can drop frames, and AV1 or VP9 in software will be heavy. If a pane stutters, use lower-resolution sources for the smaller panes.
- Each pane is a full libVLC player, and every pane keeps decoding until you pause it or close its media.
- iOS stops video when the app goes to the background. That's normal for video players.

## Files

| File | Role |
|---|---|
| `Sources/PlayerPane.swift` | One VLC player: media, transport, audio state, and delegate callbacks |
| `Sources/VLCVideoView.swift` | SwiftUI host that moves a pane's persistent video surface into place, and the zoom transform |
| `Sources/Wall.swift` | Pane list, focus, audio routing, and the layout chooser |
| `Sources/WallView.swift` | The grid, the toolbar, and the shared file picker / URL prompt |
| `Sources/PaneView.swift` | Overlay controls, zoom gestures, and dolly buttons for each pane |
| `Sources/MixerView.swift` | The audio mixer panel |
| `project.yml`, `Podfile` | Project generation and the MobileVLCKit dependency |

## License

MobileVLCKit is LGPL-2.1. That's fine for personal sideloading. If you distribute the app, read the LGPL terms first.
