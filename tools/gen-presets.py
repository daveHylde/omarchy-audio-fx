#!/usr/bin/env python3
"""Generate the Audio FX presets into a dir.

Mic: Meeting, Dictation, Podcast, Singing. Output: Speakers, Headphones.
Usage: gen-presets.py <outdir> [meeting dictation podcast singing makeup dB]
"""
import json, os, sys

out = sys.argv[1]
mk = [float(x) for x in sys.argv[2:6]] + [None] * 4
meeting_makeup = mk[0] if mk[0] is not None else 6.5
dictation_makeup = mk[1] if mk[1] is not None else 5.0
podcast_makeup = mk[2] if mk[2] is not None else 9.5
singing_makeup = mk[3] if mk[3] is not None else 8.5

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


def preset(pipe, chain):
    return {pipe: {"blocklist": [], "plugins_order": [k for k, _ in chain], **dict(chain)}}


presets = {
    # Mic presets: one per use, same skeleton, as few blocks as possible.
    # clean (low cut, denoise) -> correct (EQ) -> level (compressor)
    # -> polish (de-esser / reverb) -> limiter last.

    # Meetings: the call app runs its own noise suppression and auto gain, so
    # stay light. Turn off the app's noise suppression to avoid denoising twice.
    ("input", "Meeting"): preset("input", [
        ("filter#0", hpf(90.0, "x2")),
        ("deepfilternet#0", dfn(30.0)),
        ("equalizer#0", eq([("Bell", 180.0, -3.0, 0.8),       # proximity boom
                            ("Bell", 3500.0, 1.5, 1.0)])),    # intelligibility
        ("compressor#0", comp(-26.0, 2.5, 15.0, 150.0, -6.0, meeting_makeup)),
        ("limiter#0", limiter(-3.0)),                         # headroom for the app
    ]),
    # Dictation: speech recognition wants a clean, steady, natural voice.
    # Light denoise (artifacts hurt recognition more than noise), no tone shaping.
    ("input", "Dictation"): preset("input", [
        ("filter#0", hpf(80.0, "x2")),
        ("deepfilternet#0", dfn(20.0)),
        ("compressor#0", comp(-28.0, 2.0, 20.0, 200.0, -6.0, dictation_makeup)),
        ("limiter#0", limiter(-3.0)),
    ]),
    # Podcast: the broadcast voice. Full cleanup, mud cut, presence and air,
    # firmer levelling, de-esser after the boosts, -1 dBTP ceiling.
    ("input", "Podcast"): preset("input", [
        ("filter#0", hpf(80.0, "x3")),
        ("deepfilternet#0", dfn(40.0)),
        ("equalizer#0", eq([("Bell", 180.0, -3.0, 0.8),       # boom
                            ("Bell", 350.0, -2.0, 1.4),       # mud
                            ("Bell", 4000.0, 2.0, 1.0),       # presence
                            ("Hi-shelf", 11000.0, 2.5, 0.7)])),  # air
        ("compressor#0", comp(-28.0, 3.0, 10.0, 120.0, -6.0, podcast_makeup)),
        ("deesser#0", deesser(-24.0, 4.0)),
        ("limiter#0", limiter(-1.0)),
    ]),
    # Singing: no AI denoiser (it chews sustained notes and vibrato), slower
    # compressor attack so the voice keeps its life, de-esser, a short plate-like
    # reverb that puts the voice in a space.
    ("input", "Singing"): preset("input", [
        ("filter#0", hpf(80.0, "x3")),
        ("equalizer#0", eq([("Bell", 250.0, -2.5, 1.0),       # mud
                            ("Bell", 5000.0, 1.5, 0.8),       # presence
                            ("Hi-shelf", 12000.0, 2.0, 0.7)])),  # air
        ("compressor#0", comp(-26.0, 3.0, 25.0, 150.0, -8.0, singing_makeup)),
        ("deesser#0", deesser(-26.0, 3.0)),
        ("reverb#0", {**GAINS, "room-size": "Medium", "decay-time": 1.4, "hf-damp": 6000.0,
                      "diffusion": 0.6, "amount": -14.0, "dry": 0.0, "predelay": 25.0,
                      "bass-cut": 300.0, "treble-cut": 8000.0}),
        ("limiter#0", limiter(-1.0)),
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
