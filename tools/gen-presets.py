#!/usr/bin/env python3
"""Generate the Signal Chain presets into a dir.

Presets are named for how they sound, not where they are used.
Mic: Natural, Clear, Studio, Compressed, Warm, Bright, Room, Hall, Quiet.
Speakers: Flat, Warm, Punchy, Night, Spatial.

Every mic preset assumes the same gain staging: mic gain set so speech peaks
land at -12..-6 dBFS on the panel's meter (about -30 LUFS raw, the
DCMT USB condenser at 100% gain, talking at normal distance). The makeup
gains below were measured against that level.

Usage: gen-presets.py <outdir>
"""
import json, os, sys

out = sys.argv[1]

GAINS = {"bypass": False, "input-gain": 0.0, "output-gain": 0.0}


def band(type_, freq, gain, q):
    return {"type": type_, "mode": "RLC (BT)", "slope": "x1", "solo": False, "mute": False,
            "gain": gain, "frequency": freq, "q": q}


def eq(bands):
    b = {f"band{i}": band(*x) for i, x in enumerate(bands)}
    return {**GAINS, "mode": "IIR", "split-channels": False, "num-bands": len(bands),
            "left": b, "right": json.loads(json.dumps(b))}


def hpf(freq, slope):
    return {**GAINS, "type": "High-pass", "mode": "RLC (BT)", "equal-mode": "IIR", "slope": slope,
            "frequency": freq, "quality": 0.707, "gain": 0.0, "balance": 0.0}


def comp(threshold, ratio, attack, release, knee, makeup):
    return {**GAINS, "mode": "Downward", "threshold": threshold, "ratio": ratio, "attack": attack,
            "release": release, "knee": knee, "makeup": makeup,
            "sidechain": {"type": "Feed-forward", "mode": "RMS", "source": "Middle",
                          "stereo-split-source": "Left/Right", "preamp": 0.0, "reactivity": 10.0,
                          "lookahead": 0.0}}


def limiter(ceiling):
    return {**GAINS, "mode": "Herm Thin", "oversampling": "True Peak/24 bit", "dithering": "None",
            "sidechain-type": "Internal", "sidechain-preamp": 0.0, "threshold": ceiling,
            "lookahead": 5.0, "attack": 5.0, "release": 20.0, "gain-boost": False, "stereo-link": 100.0}


def dfn(atten):
    return {**GAINS, "attenuation-limit": atten, "min-processing-threshold": -15.0,
            "max-erb-processing-threshold": 35.0, "max-df-processing-threshold": 20.0,
            "min-processing-buffer": 0, "post-filter-beta": 0.0}


def deesser(threshold, ratio):
    return {**GAINS, "detection": "RMS", "mode": "Split", "threshold": threshold, "ratio": ratio,
            "laxity": 15, "makeup": 0.0, "f1-freq": 5500.0, "f2-freq": 6500.0,
            "f1-level": 0.0, "f2-level": 12.0, "f2-q": 1.0, "sc-listen": False}


def exciter(amount, scope, harmonics=7.0, blend=0.0):
    return {**GAINS, "amount": amount, "harmonics": harmonics, "scope": scope,
            "ceil": 16000.0, "blend": blend, "ceil-active": False}


def expander(threshold, ratio, release=150.0):
    return {**GAINS, "mode": "Downward", "threshold": threshold, "ratio": ratio, "knee": -6.0,
            "attack": 3.0, "release": release, "hold": 10.0, "release-threshold": -80.01}


def reverb(size, decay, predelay, amount, damp=6000.0, bass_cut=300.0, treble_cut=8000.0):
    return {**GAINS, "room-size": size, "decay-time": decay, "hf-damp": damp, "diffusion": 0.6,
            "amount": amount, "dry": 0.0, "predelay": predelay,
            "bass-cut": bass_cut, "treble-cut": treble_cut}


def preset(pipe, chain):
    return {pipe: {"blocklist": [], "plugins_order": [k for k, _ in chain], **dict(chain)}}


# Shared mic building blocks.
STUDIO_EQ = [("Bell", 180.0, -3.0, 0.8),        # boom
             ("Bell", 350.0, -2.0, 1.4),        # mud
             ("Bell", 4000.0, 2.0, 1.0),        # presence
             ("Hi-shelf", 11000.0, 2.5, 0.7)]   # air


def studio(makeup, tail=()):
    return [("filter#0", hpf(80.0, "x3")),
            ("deepfilternet#0", dfn(40.0)),
            ("equalizer#0", eq(STUDIO_EQ)),
            ("compressor#0", comp(-34.0, 3.0, 10.0, 120.0, -6.0, makeup)),
            ("deesser#0", deesser(-30.0, 4.0)),
            *tail,
            ("limiter#0", limiter(-1.0))]


# Measured: your voice at the target level through each chain, 10 s loops.
# Natural -20, Clear -19, Studio/Room/Bright -16, Warm/Hall -17, Quiet -19,
# Compressed -14 LUFS (integrated); every one at or under its ceiling.
MAKEUP = {"Natural": 12.5, "Clear": 13.5, "Studio": 18.0, "Compressed": 22.5, "Warm": 16.5,
          "Bright": 18.0, "Room": 18.0, "Hall": 16.0, "Quiet": 14.0}
MAKEUP.update(json.loads(os.environ.get("MAKEUP", "{}")))   # for re-tuning runs

presets = {
    # Natural: sounds like you, just cleaner. Light denoise (artifacts hurt
    # speech recognition more than noise), no tone shaping, gentle levelling.
    ("input", "Natural"): preset("input", [
        ("filter#0", hpf(80.0, "x2")),
        ("deepfilternet#0", dfn(20.0)),
        ("compressor#0", comp(-34.0, 2.0, 20.0, 200.0, -6.0, MAKEUP["Natural"])),
        ("limiter#0", limiter(-2.0)),
    ]),
    # Clear: words cut through. Mud cut, presence lift, de-esser, light
    # compression. Leaves headroom for call apps' own processing.
    ("input", "Clear"): preset("input", [
        ("filter#0", hpf(90.0, "x2")),
        ("deepfilternet#0", dfn(30.0)),
        ("equalizer#0", eq([("Bell", 180.0, -3.0, 0.8),       # proximity boom
                            ("Bell", 3500.0, 2.0, 1.0)])),    # intelligibility
        ("compressor#0", comp(-32.0, 2.5, 15.0, 150.0, -6.0, MAKEUP["Clear"])),
        ("deesser#0", deesser(-30.0, 4.0)),
        ("limiter#0", limiter(-2.0)),
    ]),
    # Studio: the broadcast voice. Full cleanup, boom/mud cut, presence and
    # air, 3:1 levelling, de-esser after the boosts, -1 dBTP. ~-16 LUFS.
    ("input", "Studio"): preset("input", studio(MAKEUP["Studio"])),
    # Compressed: radio voice. Fast, heavy compression and an exciter: every
    # word at the same level, up front and loud (~-14 LUFS).
    ("input", "Compressed"): preset("input", [
        ("filter#0", hpf(90.0, "x3")),
        ("deepfilternet#0", dfn(40.0)),
        ("equalizer#0", eq([("Bell", 200.0, -2.5, 0.8),
                            ("Bell", 3000.0, 2.0, 1.0)])),
        ("compressor#0", comp(-38.0, 6.0, 3.0, 60.0, -3.0, MAKEUP["Compressed"])),
        ("exciter#0", exciter(6.0, 6000.0)),
        ("deesser#0", deesser(-28.0, 5.0)),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Warm: close and soft. Low-mid body, rounded highs, slow gentle
    # compression. Late-night radio.
    ("input", "Warm"): preset("input", [
        ("filter#0", hpf(70.0, "x2")),
        ("deepfilternet#0", dfn(30.0)),
        ("equalizer#0", eq([("Lo-shelf", 160.0, 2.5, 0.7),    # body
                            ("Bell", 400.0, -1.5, 1.2),       # boxiness
                            ("Hi-shelf", 8000.0, -2.5, 0.7)])),  # round off the top
        ("compressor#0", comp(-36.0, 2.5, 30.0, 250.0, -9.0, MAKEUP["Warm"])),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Bright: airy and crisp. Mud cut, presence and air, exciter for sheen,
    # de-esser last to keep the S's in check.
    ("input", "Bright"): preset("input", [
        ("filter#0", hpf(100.0, "x3")),
        ("deepfilternet#0", dfn(30.0)),
        ("equalizer#0", eq([("Bell", 200.0, -3.0, 0.8),
                            ("Bell", 350.0, -2.0, 1.4),
                            ("Bell", 5000.0, 2.5, 1.0),
                            ("Hi-shelf", 12000.0, 4.0, 0.7)])),
        ("compressor#0", comp(-34.0, 3.0, 10.0, 120.0, -6.0, MAKEUP["Bright"])),
        ("exciter#0", exciter(4.0, 6000.0)),
        ("deesser#0", deesser(-32.0, 5.0)),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Room: Studio in a small, real space. A short, low reverb so the voice
    # stops sounding glued to the mic. The lifelike one.
    ("input", "Room"): preset("input", studio(MAKEUP["Room"], [
        ("reverb#0", reverb("Small", 0.5, 5.0, -20.0, damp=5000.0)),
    ])),
    # Hall: big and lush. Slower compression so sustained notes breathe, no AI
    # denoiser (it chews vibrato), a long smooth reverb. For singing.
    ("input", "Hall"): preset("input", [
        ("filter#0", hpf(80.0, "x3")),
        ("equalizer#0", eq([("Bell", 250.0, -2.5, 1.0),
                            ("Bell", 5000.0, 1.5, 0.8),
                            ("Hi-shelf", 12000.0, 2.0, 0.7)])),
        ("compressor#0", comp(-32.0, 3.0, 25.0, 150.0, -8.0, MAKEUP["Hall"])),
        ("deesser#0", deesser(-32.0, 3.0)),
        ("reverb#0", reverb("Large/smooth", 2.6, 35.0, -11.0, damp=7000.0, treble_cut=9000.0)),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Quiet: for noisy places. Strong denoise, then an expander pulls the
    # room down between words (fans, keys), steep low cut for rumble.
    ("input", "Quiet"): preset("input", [
        ("filter#0", hpf(110.0, "x3")),
        ("deepfilternet#0", dfn(70.0)),
        ("expander#0", expander(-56.0, 3.0)),
        ("equalizer#0", eq([("Bell", 3500.0, 1.5, 1.0)])),
        ("compressor#0", comp(-32.0, 2.5, 15.0, 150.0, -6.0, MAKEUP["Quiet"])),
        ("limiter#0", limiter(-2.0)),
    ]),

    # ---- Speakers / headphones --------------------------------------------
    # Flat: untouched, just a safety ceiling.
    ("output", "Flat"): preset("output", [
        ("limiter#0", limiter(-1.0)),
    ]),
    # Warm: gentle bass lift, softer treble. Easy on long sessions.
    ("output", "Warm"): preset("output", [
        ("equalizer#0", {**eq([("Lo-shelf", 120.0, 3.0, 0.7),
                               ("Bell", 3000.0, -1.0, 1.0),
                               ("Hi-shelf", 8000.0, -2.5, 0.7)]), "input-gain": -3.0}),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Punchy: harmonic bass enhancer plus a low/presence lift.
    ("output", "Punchy"): preset("output", [
        ("equalizer#0", {**eq([("Lo-shelf", 80.0, 2.0, 0.7),
                               ("Bell", 3000.0, 1.5, 1.0)]), "input-gain": -3.0}),
        ("bass_enhancer#0", {**GAINS, "amount": 4.0, "harmonics": 8.5, "scope": 120.0,
                             "floor": 20.0, "blend": 0.0, "floor-active": False}),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Night: quiet and loud parts evened out (dialogue up, explosions down)
    # plus equal-loudness so low volume still has bass and treble.
    ("output", "Night"): preset("output", [
        ("compressor#0", comp(-30.0, 4.0, 10.0, 250.0, -6.0, 6.0)),
        ("loudness#0", {**GAINS, "mode": "IIR", "std": "ISO226-2023", "fft": "4096",
                        "volume": -20.0, "clipping": False, "clipping-range": 6.0}),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Spatial: bs2b crossfeed. Headphones sound like speakers in front of you
    # instead of inside your head.
    ("output", "Spatial"): preset("output", [
        ("crossfeed#0", {**GAINS, "fcut": 700, "feed": 4.5}),
        ("limiter#0", limiter(-1.0)),
    ]),
}

for (pipe, name), data in presets.items():
    os.makedirs(os.path.join(out, pipe), exist_ok=True)
    with open(os.path.join(out, pipe, name + ".json"), "w") as f:
        json.dump(data, f, indent=4)
        f.write("\n")
    print(pipe, name, " -> ".join(data[pipe]["plugins_order"]))
