#!/usr/bin/env python3
"""Generate the Audio FX presets (Call, Studio, Speakers, Headphones) into a dir.

Usage: gen-presets.py <outdir> [call_makeup] [studio_makeup]
"""
import json, os, sys

out = sys.argv[1]
call_makeup = float(sys.argv[2]) if len(sys.argv) > 2 else 16.0
studio_makeup = float(sys.argv[3]) if len(sys.argv) > 3 else 17.0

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


def preset(pipe, chain):
    return {pipe: {"blocklist": [], "plugins_order": [k for k, _ in chain], **dict(chain)}}


presets = {
    # Calls: light touch. The call app re-processes (its own AGC / suppression),
    # so no gate, no autogain, no stereo or reverb. One denoiser only.
    ("input", "Call"): preset("input", [
        ("filter#0", hpf(90.0, "x2")),                       # 12 dB/oct rumble + plosive cut
        ("deepfilternet#0", dfn(30.0)),                      # gentle; turn off the app's suppression
        ("equalizer#0", eq([("Bell", 180.0, -3.0, 0.8),      # proximity boom / mud (measured on this mic)
                            ("Bell", 3500.0, 1.5, 1.0)])),   # a little presence for intelligibility
        ("compressor#0", comp(-26.0, 2.5, 15.0, 150.0, -6.0, call_makeup)),  # 3-5 dB of levelling
        ("limiter#0", limiter(-3.0)),                        # headroom for the app's own processing
    ]),
    # Recording / streaming: the broadcast chain. Clean -> correct -> level ->
    # de-ess -> sweeten -> catch peaks -> (loudness) -> true-peak ceiling.
    ("input", "Studio"): preset("input", [
        ("filter#0", hpf(80.0, "x3")),                       # 18 dB/oct, before any dynamics
        ("deepfilternet#0", dfn(40.0)),
        ("expander#0", {**GAINS, "mode": "Downward", "threshold": -45.0, "ratio": 2.0, "knee": -6.0,
                        "attack": 3.0, "release": 200.0, "hold": 0.0, "release-threshold": -80.01}),
        ("equalizer#0", eq([("Bell", 180.0, -3.0, 0.8),      # boom
                            ("Bell", 350.0, -2.0, 1.4),      # mud
                            ("Bell", 700.0, -1.5, 2.0)])),   # boxiness
        ("compressor#0", comp(-28.0, 3.0, 20.0, 120.0, -6.0, studio_makeup)),  # levelling, 4-6 dB
        ("deesser#0", {**GAINS, "detection": "RMS", "mode": "Split", "threshold": -24.0, "ratio": 4.0,
                       "laxity": 15, "makeup": 0.0, "f1-freq": 5500.0, "f2-freq": 6500.0,
                       "f1-level": 0.0, "f2-level": 12.0, "f2-q": 1.0, "sc-listen": False}),
        ("equalizer#1", eq([("Bell", 4000.0, 2.0, 1.0),      # presence
                            ("Hi-shelf", 11000.0, 2.5, 0.7)])),  # air
        ("compressor#1", comp(-14.0, 5.0, 4.0, 70.0, -3.0, 1.0)),  # peak control, 2-3 dB
        ("autogain#0", {**GAINS, "bypass": True, "target": -16.0, "reference": "Shortterm",
                        "silence-threshold": -55.0, "maximum-history": 15, "force-silence": False}),
        ("limiter#0", limiter(-1.0)),                        # -1 dBTP
    ]),
    # Speakers: correction cuts below ~300 Hz only (dial them in on room modes),
    # optional loudness / bass enhancer, limiter last to protect the drivers.
    ("output", "Speakers"): preset("output", [
        ("equalizer#0", eq([("Bell", 60.0, 0.0, 4.0),
                            ("Bell", 120.0, 0.0, 4.0),
                            ("Bell", 250.0, 0.0, 4.0)])),
        ("loudness#0", {**GAINS, "bypass": True, "mode": "IIR", "std": "ISO226-2023", "fft": "4096",
                        "volume": -10.0, "clipping": False, "clipping-range": 6.0}),
        ("bass_enhancer#0", {**GAINS, "bypass": True, "amount": 3.0, "harmonics": 8.5, "scope": 100.0,
                             "floor": 20.0, "blend": 0.0, "floor-active": False}),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Headphones: tonal EQ (load your model's AutoEQ numbers), bs2b crossfeed,
    # optional loudness, limiter last.
    ("output", "Headphones"): preset("output", [
        ("equalizer#0", eq([("Lo-shelf", 105.0, 0.0, 0.7),
                            ("Bell", 3000.0, 0.0, 1.0),
                            ("Hi-shelf", 10000.0, 0.0, 0.7)])),
        ("crossfeed#0", {**GAINS, "fcut": 700, "feed": 4.5}),
        ("loudness#0", {**GAINS, "bypass": True, "mode": "IIR", "std": "ISO226-2023", "fft": "4096",
                        "volume": -10.0, "clipping": False, "clipping-range": 6.0}),
        ("limiter#0", limiter(-1.0)),
    ]),
}

for (pipe, name), data in presets.items():
    os.makedirs(os.path.join(out, pipe), exist_ok=True)
    with open(os.path.join(out, pipe, name + ".json"), "w") as f:
        json.dump(data, f, indent=4)
        f.write("\n")
    print(pipe, name, " -> ".join(data[pipe]["plugins_order"]))
