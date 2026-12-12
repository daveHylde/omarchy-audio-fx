# Signal Chain for Omarchy

A bar widget for the [Omarchy](https://omarchy.org) shell that turns your
[EasyEffects](https://github.com/wwmm/easyeffects) chains into signal chains you
can see and control from the bar: input (your mic) and output (your speakers),
block by block. Pick a block, turn its knobs, reorder, add or remove blocks,
bypass one effect or a whole chain, and switch devices and presets. Record a take from the mic and
loop it through the chain while you tweak by ear.

![Signal Chain popover](preview.png)

## Features

- **Bar icon is a live mini spectrum and the volume control:** five wide,
  translucent bars show the output chain (speakers), and, if you opt in, thin
  accent lines on top show the input chain (mic; see below). Scroll changes the volume (with the OSD),
  right-click mutes or unmutes everything, middle-click opens EasyEffects. A
  muted output shows the muted-speaker glyph; a muted mic shows red stubs.
  When both sides are silent it settles into a fixed equalizer glyph.
  It replaces Omarchy's volume icon, so take `omarchy.audio` off the bar.
- **Two signal chains, one tab each:** Input is MIC → … → OUT (EasyEffects
  input), Output is APPS → … → SPKR (EasyEffects output), read from the loaded
  presets.
- **Device picker:** the device name at the top right of each tab is the mic
  the input chain records from, or the output the output chain plays to.
  Click it to pick another one. The same list also sets the system output or
  input (where apps play to and record from, as Omarchy's audio panel does,
  virtual devices included): that is instant. EasyEffects only switches devices on restart,
  so this restarts it and loads your presets again: about a second of silence
  on both chains. Unsaved knob changes are dropped.
- **Response graph:** the footer shows the chain's live spectrum after
  processing (shaded), with the curve of its active EQ bands and low cut on
  top (accent line, ±18 dB, dashed 0 dB). Turn an EQ knob and the curve moves;
  loop a take and you see what the chain does to it.
- **Blocks:** click to select. Click the dot or right-click to bypass; the
  block dims.
- **Rearrange the chain:** drag a block left or right; a bar marks where it
  will land. **+** at the end of the chain adds a block (gate, de-esser,
  reverb, a second EQ, …). The trash icon next to the block's switch deletes
  it (click twice).
- **Knobs:** drag up/down or scroll. Hold Shift for fine steps. Double-click
  resets to the value it had when the popover opened. Changes apply live.
- **Chain bypass:** each chain has its own switch, so you can bypass the input
  chain without touching the output chain (or the other way round). Switching it back
  restores each block's on/off state, even after a restart. The bar tooltip
  says what's bypassed.
- **Looper (Input tab):** **● Rec** records up to 15 s of the raw mic. Stop
  early and it starts looping right away. **▶ Loop** plays the take through
  the input chain to your speakers, so every knob change is heard on the same
  take.
- **Mic gain and level meter (Input tab):** the knob at the bottom right sets
  your microphone's capture level, the input *before* the chain (the device
  EasyEffects records from, not its virtual mic). The meter next to it shows
  the raw mic level: aim for speech peaks in the shaded band (−12 to −6 dB),
  and keep out of the red at the top (clipping). Set the gain first, then
  tune the chain, because the gate, noise reduction and compressor
  thresholds all depend on it.
- **Master volume (Output tab):** the same knob sets the system output
  volume, the one the volume keys and Omarchy's audio panel control (the
  real device behind EasyEffects).
- Drag or scroll either knob; double-click mutes and unmutes.
- **Mixer tab:** the master volume, then one knob per app playing sound,
  added and removed live, named after the app or its media player (the one
  playing media is in accent). The knobs work like the chain's: drag or scroll
  (Shift: fine), 0 to 150%; double-click sets 100%; the dot or right-click
  mutes.
- **Keyboard:** ←/→ walks the blocks (Mixer: the knobs), Enter bypasses
  (Mixer: mutes), ↑/↓ and Tab switch tabs, Esc closes. On the Mixer tab + and
  − nudge the selected knob by 5% and m mutes it. d opens the device picker. Super+Ctrl+A opens the
  popup if you bind it (see Install).
- Middle-click the bar icon to open EasyEffects.

Knobs are wired for these EasyEffects blocks:

| Block | Knobs |
|---|---|
| Filter (low cut) | Freq, Q |
| Equalizer | Freq, Gain, Q per band |
| Noise removal (DeepFilterNet) | Amount, Post |
| Compressor | Threshold, Ratio, Attack, Release, Knee, Makeup |
| Limiter | Ceiling, Attack, Release, Lookahead |

Other blocks show up in the chain; you can bypass and move them. Use EasyEffects for their
settings. PRs adding more are welcome; see `blockTypes` in `Panel.qml`.

## Requirements

- Omarchy with the Quickshell-based shell (plugins via `omarchy plugin`)
- EasyEffects 8 (Qt) running in the background, with a preset loaded for the
  input and/or output
- PipeWire (`pw-link`, `pw-record`, `pw-play`), `pactl`, `parec`, `socat`,
  `jq` and `python3` (standard library only)
- `lsp-plugins-lv2` for the filter, EQ, compressor, de-esser, limiter and most
  other blocks
- `deepfilternet-ladspa` for the noise removal block used by every mic
  preset except Hall. Without it EasyEffects passes the audio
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

It replaces Omarchy's volume icon, so drop `omarchy.audio` from the bar, and
point Omarchy's audio key at it in `~/.config/hypr/bindings.lua`:

```lua
hl.unbind("SUPER + CTRL + A")
o.bind("SUPER + CTRL + A", "Audio", { panel = "davehylde.audio-fx" })
```

The mic side of the bar icon is off by default. To show it, add
`"micMeter": true` to the widget's entry in `~/.config/omarchy/shell.json`:

```json
{ "id": "davehylde.audio-fx", "micMeter": true }
```

Even then the icon only listens to the processed mic while another app is
already recording from it, so it never opens your microphone on its own.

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

**Mic:** named for how they sound, not where you use them. They share one
order (low cut → denoise → EQ → compressor → polish → limiter) and only carry
the blocks that sound needs.

**Set the mic gain first.** All mic presets assume speech peaks in the
meter's shaded band (−12 to −6 dB). That is about −30 LUFS raw, which is
what the reference mic (a USB condenser) gives at 100% gain when you talk
at normal distance. Loudness below was measured by looping a real voice at
that level through each preset.

| Preset | Sound | Chain | Level |
|---|---|---|---|
| `Natural` | You, just cleaner. Best for dictation. | low cut 80 Hz → DeepFilterNet 20 dB → compressor 2:1 → limiter −2 dB | −20 LUFS |
| `Clear` | Words cut through. Best for calls. | low cut 90 Hz → DeepFilterNet 30 dB → EQ (−3 dB boom, +2 dB presence) → compressor 2.5:1 → de-esser → limiter −2 dB | −19 LUFS |
| `Studio` | The broadcast voice. | low cut 80 Hz → DeepFilterNet 40 dB → EQ (boom, mud, presence, air) → compressor 3:1 → de-esser → limiter −1 dBTP | −16 LUFS |
| `Compressed` | Radio: every word the same level, up front. | low cut 90 Hz → DeepFilterNet 40 dB → EQ → compressor 6:1, fast → exciter → de-esser → limiter −1 dBTP | −14 LUFS |
| `Warm` | Close and soft, late-night radio. | low cut 70 Hz → DeepFilterNet 30 dB → EQ (+2.5 dB body, −2.5 dB top) → compressor 2.5:1, slow → limiter −1 dBTP | −17 LUFS |
| `Bright` | Airy and crisp. Good on dull mics. | low cut 100 Hz → DeepFilterNet 30 dB → EQ (mud cut, presence, +4 dB air) → compressor 3:1 → exciter → de-esser → limiter −1 dBTP | −16 LUFS |
| `Room` | Studio in a small real space. The lifelike one. | Studio + reverb (small, 0.5 s, low mix) before the limiter | −16 LUFS |
| `Hall` | Big and lush. For singing. | low cut 80 Hz → EQ (mud, presence, air) → compressor 3:1, slow attack → de-esser → reverb (large, 2.6 s) → limiter −1 dBTP | −17 LUFS |
| `Quiet` | For noisy places: the room disappears between words. | low cut 110 Hz → DeepFilterNet 70 dB → expander 3:1 → EQ (presence) → compressor 2.5:1 → limiter −2 dB | −19 LUFS |

- **Calls (Clear, Natural, Quiet):** turn off the call app's noise
  suppression so your voice isn't denoised twice. These leave −2 dB of
  headroom for the app's own auto gain.
- **Hall** has no AI denoiser, because denoisers chew up sustained notes and
  vibrato.
- **A different mic or distance:** set the gain by the meter, not by the
  number. If a preset still sounds too quiet or loud, use the compressor's
  **Makeup** knob.

**Speakers**

| Preset | Sound | Chain |
|---|---|---|
| `Flat` | Untouched, with a safety ceiling. | limiter −1 dBTP |
| `Warm` | Gentle bass lift and softer treble. Easy on long sessions. | EQ (+3 dB low shelf 120 Hz, −1 dB 3 kHz, −2.5 dB high shelf 8 kHz) → limiter |
| `Punchy` | More bass and presence. | EQ (+2 dB low shelf 80 Hz, +1.5 dB 3 kHz) → bass enhancer → limiter |
| `Night` | Quiet and loud parts evened out, full sound at low volume. | compressor 4:1 → loudness compensation (ISO 226) → limiter |
| `Spatial` | Headphones that sound like speakers in front of you. | bs2b crossfeed (700 Hz, 4.5 dB) → limiter |

For headphone correction, add your model's
[AutoEQ](https://github.com/jaakkopasanen/AutoEq) numbers as an EQ block.

Install them as shown under [Install](#install). The presets are
generated by `tools/gen-presets.py`, which has the reasoning for each block.

**Things not in these presets:** Haas delay and other fake stereo on a mono
voice cause comb filtering when calls are mixed down to mono. Reverb is only
in Room (kept short and low) and Hall: on speech in an untreated room, more
of it adds to the room's own reflections. Crystalizer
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
fx-chain input Studio '{}' gate#0 filter#0 equalizer#0 limiter#0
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

## Graph and device details

The spectrum comes from `fx-spectrum`, a small Python script (no numpy)
that records the chain's output with `parec` and prints one line of 48 band
levels about 15 times a second. It runs only while the popover is open and
uses about 5% of one core. The Input tab reads "Easy Effects Source", and the
Output tab reads the monitor of EasyEffects' output device. The EQ curve is
computed in the popover from the knob values; it is a close match to what
EasyEffects does, not a measurement.

The bar icon is fed by `fx-meter` (also pure Python): 5 bands per chain from
a 256-point FFT at 12 kHz, printed only when a level changes. It follows
`pactl subscribe` and captures a side only while it is in use: the output
while an app plays (not paused). The input side runs only with `--input`
(the `micMeter` setting) and only while another app (not EasyEffects, this
plugin or the shell) is recording from `easyeffects_source` itself; it then
captures that same source and nothing else, so the icon never opens the mic
by itself. Silent frames skip the
FFT. About 1-2% of one core while music plays, nothing when idle.

Device switching is `fx-device`:

```
fx-device <input|output> <pipewire-node-name>
```

It notes the loaded presets and the global bypass, quits EasyEffects, writes
the device into `~/.config/easyeffects/db/easyeffectsrc`, starts
`easyeffects --service-mode -w` again and restores both. A bypassed chain is
bypassed again afterwards.

## License

MIT
