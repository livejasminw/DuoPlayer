# Sounds

Everything in this folder is copied into the app. Rebuild after adding or changing files.

```
Sounds/
  Instruments/
    <Sound name>/        one folder per instrument sound
      C2.wav  C3.wav  C4.wav  C5.wav ...
    Lead.wav             a single loose file is also its own sound
  Drums/
    1 Kick.wav  2 Snare.wav  3 Hat.wav  4 Clap.wav
```

## Instruments

- Formats: WAV, AIFF, CAF, M4A or MP3. WAV is best.
- Each file is one note. Put the note in the file name: `C4`, `F#3`, `Eb5`, `Bass C2`, or a MIDI number like `60`. C4 = middle C = MIDI 60. (Some DAWs call middle C "C3": if your notes come out an octave off, rename the files.)
- The app plays every note from the nearest recorded one, so one note per octave is enough. More notes = more natural.
- Keep each note 1–4 seconds. Longer files are cut at 8 seconds.
- A file with no note in its name is treated as C4.

## Drums

- The first four audio files in `Drums/`, in name order, become pads A, B, X and Y. Number them to set the order.
- The pad's name is the file name without its leading number.
- Any pad without a file uses a built-in synthesized drum (kick, snare, hat, clap).

## Making these from VST plugins

iPhone can't run Windows VST plugins, so record them first. In your DAW, load the plugin, play one note per octave (C1, C2, ... C6) for about two seconds each, and export each note as its own WAV (44.1 or 48 kHz). For drums, export one hit per file.

These sounds are for your own copy of the app. Check the sound's license before you share the app with anyone.
