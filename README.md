# Audio FX for Omarchy

A bar widget for the [Omarchy](https://omarchy.org) shell that turns your
[EasyEffects](https://github.com/wwmm/easyeffects) chains into a pedalboard.
It shows the mic chain and the speaker chain side by side. Pick a pedal, turn
its knobs, bypass one effect or all of them. Record a take from the mic and
loop it through the chain while you tweak by ear.

![Audio FX popover](preview.png)

## Features

- **Two signal chains:** MIC → … → OUT (EasyEffects input) and APPS → … → SPKR
  (EasyEffects output), read from the loaded presets.
- **Pedals:** click to select. Click the dot or right-click to bypass; the
  pedal dims.
- **Rearrange the chain:** drag a pedal left or right; a bar marks where it
  will land. **+** at the end of the chain adds a block (gate, de-esser,
  reverb, a second EQ, …). The trash icon next to the block's switch deletes
  it (click twice).
- **Knobs:** drag up/down or scroll. Hold Shift for fine steps. Double-click
  resets to the value it had when the popover opened. Changes apply live.
- **Chain bypass:** each chain has its own switch, so you can bypass the mic
  without touching the speakers (or the other way round). Switching it back
  restores each block's on/off state, even after a restart. The bar tooltip
  says what's bypassed.
- **Looper:** **● Rec** records up to 15 s of the raw mic. Stop early and it
  starts looping right away. **▶ Loop** plays the take through the mic chain
  to your speakers, so every knob change is heard on the same take.
- **Mic gain and level meter (Mic tab):** the knob at the bottom right sets
  your microphone's capture level, the input *before* the chain (the device
  EasyEffects records from, not its virtual mic). The meter next to it shows
  the raw mic level: aim for speech peaks in the shaded band (−12 to −6 dB),
  and keep out of the red at the top (clipping). Set the gain first, then
  tune the chain, because the gate, noise reduction and compressor
  thresholds all depend on it.
- **Master volume (Speakers tab):** the same knob sets the system output
  volume, the one the volume keys and Omarchy's audio panel control (the
  real device behind EasyEffects).
- Drag or scroll either knob; double-click mutes and unmutes.
- **Keyboard:** ←/→ walks the pedals, Enter bypasses, Esc closes.
- Right-click the bar icon to open EasyEffects.

Knobs are wired for these EasyEffects blocks:

| Block | Knobs |
|---|---|
| Filter (low cut) | Freq, Q |
| Equalizer | Freq, Gain, Q per band |
| Noise removal (DeepFilterNet) | Amount, Post |
| Compressor | Threshold, Ratio, Attack, Release, Knee, Makeup |
| Limiter | Ceiling, Attack, Release, Lookahead |

Other blocks show up as pedals you can bypass. Use EasyEffects for their
settings. PRs adding more are welcome; see `blockTypes` in `Panel.qml`.

## Requirements

- Omarchy with the Quickshell-based shell (plugins via `omarchy plugin`)
- EasyEffects 8 (Qt) running in the background, with a preset loaded for the
  input and/or output
- PipeWire (`pw-link`, `pw-record`, `pw-play`), `pactl`, `socat` and `jq`
- `lsp-plugins-lv2` for the filter, EQ, compressor, de-esser, limiter and most
  other blocks
- `deepfilternet-ladspa` for the noise removal block used by the Meeting,
  Dictation and Podcast presets. Without it EasyEffects passes the audio
  through that block unchanged and logs "the selected model is not
  installed". Restart EasyEffects after installing it.

```sh
sudo pacman -S easyeffects lsp-plugins-lv2 deepfilternet-ladspa socat jq
```

Start EasyEffects hidden at login, e.g. in your Hyprland autostart:
`easyeffects --service-mode --hide-window`.

## Install

```sh
omarchy plugin add https://github.com/daveHylde/omarchy-audio-fx.git --enable
```

The widget lands in the right side of the bar. Update with
`omarchy plugin update davehylde.audio-fx`.

To get the presets, copy them into EasyEffects' preset folders:

```sh
d=~/.config/omarchy/plugins/davehylde.audio-fx/presets
cp -n "$d"/input/*.json ~/.local/share/easyeffects/input/
cp -n "$d"/output/*.json ~/.local/share/easyeffects/output/
```

## Remove

```sh
omarchy plugin remove davehylde.audio-fx
```

This removes the widget and its scripts. EasyEffects, its presets and its
settings are left alone. Delete any presets you copied from
`~/.local/share/easyeffects/{input,output}/` yourself. The looper keeps
its last take in `$XDG_RUNTIME_DIR/fx-loop`, which is cleared at logout.

## Presets

Click the preset name above a chain to switch presets. A `•` after the name
means you changed knobs since the preset was loaded or saved. **Save to
preset** writes them into the file; switching presets drops them.

`presets/` follows common broadcast and podcast practice: clean up first,
then correct, level, de-ess, add tone, catch peaks, and limit last. Every
value is a starting point to adjust by ear.

**Mic**: one preset per use. They share the same order (low cut → denoise →
EQ → compressor → polish → limiter) and only carry the blocks that use needs.
Loudness was measured on a real take through each preset.

| Preset | Chain | Level |
|---|---|---|
| `Meeting` | low cut 90 Hz → DeepFilterNet 30 dB → EQ (−3 dB boom, +1.5 dB presence) → compressor 2.5:1 → limiter −3 dB | −18 LUFS |
| `Dictation` | low cut 80 Hz → DeepFilterNet 20 dB → compressor 2:1 → limiter −3 dB | −20 LUFS |
| `Podcast` | low cut 80 Hz → DeepFilterNet 40 dB → EQ (boom, mud, presence, air) → compressor 3:1 → de-esser → limiter −1 dBTP | −16 LUFS |
| `Singing` | low cut 80 Hz → EQ (mud, presence, air) → compressor 3:1, slow attack → de-esser → reverb 1.4 s → limiter −1 dBTP | −16 LUFS |

- **Meeting:** turn off the call app's noise suppression, so your voice isn't denoised twice. The app also runs
  its own auto gain, so this chain stays light and leaves −3 dB of headroom.
- **Dictation:** it has no tone shaping and only light denoising. Denoiser artifacts hurt speech recognition
  more than background noise does.
- **Singing:** it has no AI denoiser, because denoisers chew up sustained notes and vibrato. The compressor's
  slow attack keeps the voice lively.

Levels depend on your mic gain. If a preset is too quiet or too loud, use the compressor's **Makeup** knob.

**Output**

- `Speakers`: three room-mode EQ bands at 60, 120 and 250 Hz, all 0 dB. Use
  them only for cuts, and only below about 300 Hz. ISO 226 loudness
  compensation for low-volume listening and a bass enhancer are both bypassed
  by default. A true-peak limiter at −1 dB protects the drivers.
- `Headphones`: a tone EQ (put your model's
  [AutoEQ](https://github.com/jaakkopasanen/AutoEq) numbers here), bs2b
  crossfeed (700 Hz, 4.5 dB), optional loudness compensation and a limiter.
- `Listen`: a flat 3-band EQ and a limiter.

Install them as shown under [Install](#install). The presets are
generated by `tools/gen-presets.py`, which has the reasoning for each block.

**Things not in these presets:** Haas delay and other fake stereo on a mono
voice cause comb filtering when calls are mixed down to mono. Reverb is only
in Singing: on speech in an untreated room it adds to the room's own
reflections. Crystalizer
and maximizer on a voice bring up sibilance and room noise. These blocks have
knobs in the popover, so you can still try them.

## Chain editing details

EasyEffects' socket can't reorder, add or remove blocks, so `fx-chain` (next
to `Panel.qml`) rewrites the loaded preset and loads it again. Before it does,
the popover's live knob values are merged in, so nothing you tweaked is lost.
Settings changed only in the EasyEffects window and not saved there are reset
by the reload. A symlinked preset (e.g. from dotfiles) stays a symlink.

```
fx-chain <input|output> <preset> '<values-json>' [block-id...]
fx-chain input Podcast '{}' gate#0 filter#0 equalizer#0 limiter#0
```

## Looper details

The looper is `fx-loop`, a small shell script next to `Panel.qml`. It also
works from a terminal:

```
fx-loop rec [secs]   record the raw mic (default max 15 s)
fx-loop play         loop the take through the mic chain to the speakers
fx-loop stop         stop and give the chain back to the mic
fx-loop status       idle | rec | play, then the take length in seconds
```

While it loops, the mic is unplugged from the chain, so apps recording from
"Easy Effects Source" hear the loop instead of you. The take is
linked straight to your hardware output, skipping the speaker chain, so you
hear the mic the way others do. Closing the popover stops the loop.

## License

MIT
