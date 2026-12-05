# DuoPlayer

A multi-pane media player for iPhone Duo (and any iPhone or iPad). It plays 1–9 videos at once, and each pane has its own controls. Any pane can also be a harmony instrument, and a hidden set of drum pads plays from an Xbox controller. It runs on VLC's playback engine (MobileVLCKit / libVLC), so it opens the same formats VLC does: MKV, AVI, HEVC, AV1, FLAC, and network streams.

## What it does

- **1–9 panes.** Use the grid button at the left of the toolbar to set how many panes are on screen. Past about 6 panes of 1080p video, the phone's decoder may start dropping frames; use lower-resolution sources for more. On very small panes, only play/pause and the seek bar are shown.
- **Separate controls for each pane.** Every pane has its own play/pause, ±10 s skip, seek bar, volume (up to 150 % boost), mute, speed (0.5×–2×), loop, and its own source (a file or a stream URL).
- **Layout that adapts to the screen.** For each screen shape, the app picks the row arrangement that gives the smallest pane the most 16:9 picture. On the narrow outer display, panes stack vertically. On the wide inner display or in landscape, they form a grid. When you fold, unfold, or rotate, the layout switches without restarting playback, because each pane's video surface moves to its new spot instead of being rebuilt.
- **Audio mixer.** By default you hear every pane at once. The mixer button in the toolbar opens a panel with a volume slider (0–150 %) and a mute button for each pane, so you can balance the videos against each other. **Reset** puts every pane back to 100 % and unmuted. Choose "Focused only" in the mixer to hear only the pane you last tapped. The 🎧 button in a pane makes it the only one you hear.
- **Clean screen.** The 👁 button in the toolbar hides every icon on screen: the toolbar, each pane's controls, and the focus border. Long-press any video to bring them back. Long-press again to hide them.
- **Zoom (dolly in).** Each pane has its own digital zoom, up to 100×. Pinch on a video to zoom around your fingers, and drag to move around a zoomed picture. In the pane's controls, hold **+** to dolly in or **−** to dolly out. The zoom readout between them opens presets (1×, 2×, 5×, 10×, 20×, 50×, 100×), which glide smoothly to that zoom, and a **Dolly speed** setting (slow, medium, fast). **Match all panes** sets every pane to the same zoom. Zoom enlarges the decoded picture, so it gets soft at high zoom.
- **Chordfield instrument.** Tap **Instrument** in an empty pane (or **Play an instrument here** in a pane's ⋯ menu). Drag up and down to play a melody over two octaves. Drag right to add harmony voices underneath: 1 voice at the left edge, up to 4 at the right. Every note stays in the chosen scale and key (pentatonic, major, minor, dorian, blues, whole tone or chromatic), so it always fits together. The ⋯ menu on the instrument picks the scale, key and sound, or goes **Back to video**. The instrument has its own row in the mixer, and mute and 🎧 solo work on it like on a video. Long-press the strip above the playing surface to hide or show controls.
- **Hidden drum pads.** With an Xbox controller connected (Elite Series 2 works over Bluetooth), **A, B, X, Y** play four drum pads at any time. **Hold View + Menu for 1 second** to show or hide the drum panel: a 16-step pattern for the four pads. Tap a pad to play it, tap a step to turn it on or off. **RB** starts and stops the pattern, **LB** turns recording on and off (hits land on the nearest step), **D-pad up/down** changes the tempo by 5 BPM. Once you've opened the panel, the drums get their own row in the mixer. They stay audible in "Focused only" mode. The pattern and tempo are saved.
- **Your own sounds.** Put recordings in the `Sounds` folder before building: instrument notes in `Sounds/Instruments/<name>/`, drum hits in `Sounds/Drums/`. See [Sounds/README.md](Sounds/README.md) for file names. Without any, the instrument uses built-in chip-style waves and the pads use synthesized drums. Windows VST plugins can't run on iPhone, so render a few notes from your DAW to WAV first.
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
- The instrument and drums run on one small AVAudioEngine next to VLC, and add very little load.
- Each pane is a full libVLC player, and every pane keeps decoding until you pause it or close its media.
- iOS stops video when the app goes to the background. That's normal for video players.

## Files

| File | Role |
|---|---|
| `Sources/PlayerPane.swift` | One VLC player: media, transport, audio state, and delegate callbacks |
| `Sources/VLCVideoView.swift` | SwiftUI host that moves a pane's persistent video surface into place, and the zoom transform |
| `Sources/Wall.swift` | Pane list, focus, audio routing, and the layout chooser (any pane count) |
| `Sources/WallView.swift` | The grid, the toolbar, and the shared file picker / URL prompt |
| `Sources/PaneView.swift` | Overlay controls, zoom gestures, and dolly buttons for each pane |
| `Sources/MixerView.swift` | The audio mixer panel |
| `Sources/AudioHub.swift` | The shared audio engine for the instrument and drums, and the sample player and step sequencer |
| `Sources/SoundBank.swift` | Loads your sounds from `Sounds/`, plus the built-in waves and drums |
| `Sources/HarmonyInstrument.swift` | Chordfield: scales, keys, and how a touch becomes melody and harmony notes |
| `Sources/InstrumentView.swift` | The instrument's playing surface and settings |
| `Sources/DrumMachine.swift` | Drum pads, the 16-step pattern, and the Xbox controller buttons |
| `Sources/DrumPanelView.swift` | The hidden drum panel |
| `Sounds/` | Your instrument and drum recordings, copied into the app |
| `project.yml`, `Podfile` | Project generation and the MobileVLCKit dependency |

## License

MobileVLCKit is LGPL-2.1. That's fine for personal sideloading. If you distribute the app, read the LGPL terms first.
