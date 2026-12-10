# Audio FX for Omarchy

A bar widget for the [Omarchy](https://omarchy.org) shell that turns your
[EasyEffects](https://github.com/wwmm/easyeffects) chains into a pedalboard.
It shows the mic chain and the speaker chain side by side. Pick a pedal, turn
its knobs, bypass one effect or all of them. Record a take from the mic and
loop it through the chain while you tweak by ear.

![Audio FX popover](docs/popover.png)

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

```sh
sudo pacman -S easyeffects lsp-plugins-lv2 socat jq
```

Start EasyEffects hidden at login, e.g. in your Hyprland autostart:
`easyeffects --service-mode --hide-window`.

## Install

```sh
omarchy plugin add https://github.com/daveHylde/omarchy-audio-fx.git --enable
```

The widget lands in the right side of the bar. Update with
`omarchy plugin update davehylde.audio-fx`.

## Presets

`presets/` has the two presets from the screenshot:

- `input/Voice.json`: low cut at 120 Hz, two-band EQ, DeepFilterNet noise
  removal, compressor and limiter for a USB condenser mic
- `output/Listen.json`: a flat 3-band EQ and a limiter, as a starting point

Copy them to `~/.local/share/easyeffects/{input,output}/` and load them with
`easyeffects -l Voice` / `easyeffects -l Listen`. Knob changes are live;
**Save to preset** writes them into the preset file.

## Chain editing details

EasyEffects' socket can't reorder, add or remove blocks, so `fx-chain` (next
to `Panel.qml`) rewrites the loaded preset and loads it again. Before it does,
the popover's live knob values are merged in, so nothing you tweaked is lost.
Settings changed only in the EasyEffects window and not saved there are reset
by the reload. A symlinked preset (e.g. from dotfiles) stays a symlink.

```
fx-chain <input|output> <preset> '<values-json>' [block-id...]
fx-chain input Voice '{}' gate#0 filter#0 equalizer#0 limiter#0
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
