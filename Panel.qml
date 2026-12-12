import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Signal Chain: the EasyEffects input (mic) and output (speakers) chains, block by block.
// https://github.com/daveHylde/omarchy-audio-fx
// The chain comes from the loaded input preset's plugins_order; values are read
// and set live over EasyEffects' local socket ($XDG_RUNTIME_DIR/EasyEffectsServer),
// one socat connection while the panel is open. Moving, adding and removing blocks
// (and "Save to preset") go through fx-chain, which rewrites the preset and reloads it.
Panel {
  id: root
  moduleName: "davehylde.audio-fx"
  ipcTarget: "davehylde.audio-fx"
  // The bar sizes widgets from their implicit size; without this the slot is 0 wide.
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color background: bar ? bar.background : Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color dim: Qt.darker(foreground, 1.6)
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // Knobs per block type. log: knob travel is logarithmic (frequencies, times).
  // eq: one knob set per band, written to both channels.
  readonly property var blockTypes: ({
    "filter": { name: "Low cut", short: "CUT", params: [
      { prop: "frequency", label: "Freq", min: 20, max: 1000, step: 1, unit: "Hz", log: true },
      { prop: "quality", label: "Q", min: 0.1, max: 4, step: 0.01, unit: "" } ] },
    "equalizer": { name: "Equalizer", short: "EQ", eq: true, params: [
      { prop: "Frequency", label: "Freq", min: 20, max: 20000, step: 1, unit: "Hz", log: true },
      { prop: "Gain", label: "Gain", min: -15, max: 15, step: 0.1, unit: "dB" },
      { prop: "Q", label: "Q", min: 0.2, max: 6, step: 0.01, unit: "" } ] },
    "deepfilternet": { name: "Noise removal", short: "NR", params: [
      { prop: "attenuationLimit", label: "Amount", min: 0, max: 100, step: 1, unit: "dB" },
      { prop: "postFilterBeta", label: "Post", min: 0, max: 0.05, step: 0.001, unit: "" } ] },
    "rnnoise": { name: "RNNoise", short: "RNN", params: [] },
    "gate": { name: "Gate", short: "GATE", params: [
      { prop: "curveThreshold", label: "Thresh", min: -60, max: 0, step: 0.5, unit: "dB" },
      { prop: "reduction", label: "Range", min: -60, max: 0, step: 0.5, unit: "dB" },
      { prop: "attack", label: "Attack", min: 0.1, max: 100, step: 0.1, unit: "ms", log: true },
      { prop: "hold", label: "Hold", min: 0, max: 500, step: 1, unit: "ms" },
      { prop: "release", label: "Release", min: 5, max: 1000, step: 1, unit: "ms", log: true } ] },
    "expander": { name: "Expander", short: "EXP", params: [
      { prop: "threshold", label: "Thresh", min: -60, max: 0, step: 0.5, unit: "dB" },
      { prop: "ratio", label: "Ratio", min: 1, max: 10, step: 0.1, unit: ":1" },
      { prop: "knee", label: "Knee", min: -24, max: 0, step: 0.5, unit: "dB" },
      { prop: "attack", label: "Attack", min: 0.1, max: 100, step: 0.1, unit: "ms", log: true },
      { prop: "release", label: "Release", min: 5, max: 1000, step: 1, unit: "ms", log: true } ] },
    "deesser": { name: "De-esser", short: "DESS", params: [
      { prop: "threshold", label: "Thresh", min: -60, max: 0, step: 0.5, unit: "dB" },
      { prop: "ratio", label: "Ratio", min: 1, max: 20, step: 0.1, unit: ":1" },
      { prop: "f1Freq", label: "Split", min: 2000, max: 12000, step: 10, unit: "Hz", log: true },
      { prop: "f2Freq", label: "Peak", min: 2000, max: 12000, step: 10, unit: "Hz", log: true },
      { prop: "f2Level", label: "Peak dB", min: -24, max: 24, step: 0.5, unit: "dB" },
      { prop: "makeup", label: "Makeup", min: 0, max: 12, step: 0.1, unit: "dB" } ] },
    "autogain": { name: "Auto gain", short: "AGC", params: [
      { prop: "target", label: "Target", min: -40, max: -6, step: 0.5, unit: "LUFS" } ] },
    "maximizer": { name: "Maximizer", short: "MAX", params: [
      { prop: "threshold", label: "Thresh", min: -30, max: 0, step: 0.1, unit: "dB" },
      { prop: "release", label: "Release", min: 1, max: 100, step: 0.5, unit: "ms", log: true } ] },
    "loudness": { name: "Loudness", short: "LOUD", params: [
      { prop: "volume", label: "Volume", min: -60, max: 7, step: 0.5, unit: "dB" } ] },
    "exciter": { name: "Exciter", short: "EXC", params: [
      { prop: "amount", label: "Amount", min: -30, max: 20, step: 0.1, unit: "dB" },
      { prop: "harmonics", label: "Harm", min: 0.1, max: 10, step: 0.1, unit: "" },
      { prop: "scope", label: "Freq", min: 2000, max: 12000, step: 10, unit: "Hz", log: true },
      { prop: "blend", label: "Blend", min: -10, max: 10, step: 0.1, unit: "" } ] },
    "bass_enhancer": { name: "Bass enhancer", short: "BASS", params: [
      { prop: "amount", label: "Amount", min: -30, max: 20, step: 0.1, unit: "dB" },
      { prop: "harmonics", label: "Harm", min: 0.1, max: 10, step: 0.1, unit: "" },
      { prop: "scope", label: "Freq", min: 10, max: 250, step: 1, unit: "Hz", log: true },
      { prop: "blend", label: "Blend", min: -10, max: 10, step: 0.1, unit: "" } ] },
    "crystalizer": { name: "Crystalizer", short: "CRYS", params: [] },
    "crossfeed": { name: "Crossfeed", short: "XFD", params: [
      { prop: "fcut", label: "Cutoff", min: 300, max: 2000, step: 1, unit: "Hz", log: true },
      { prop: "feed", label: "Feed", min: 1, max: 15, step: 0.1, unit: "dB" } ] },
    "stereo_tools": { name: "Stereo tools", short: "ST", params: [
      { prop: "stereoBase", label: "Width", min: -1, max: 1, step: 0.01, unit: "" },
      { prop: "delay", label: "Delay", min: -20, max: 20, step: 0.1, unit: "ms" },
      { prop: "balanceOut", label: "Balance", min: -1, max: 1, step: 0.01, unit: "" } ] },
    "delay": { name: "Delay", short: "DLY", params: [
      { prop: "timeL", label: "Left", min: 0, max: 50, step: 0.1, unit: "ms" },
      { prop: "timeR", label: "Right", min: 0, max: 50, step: 0.1, unit: "ms" } ] },
    "reverb": { name: "Reverb", short: "VERB", params: [
      { prop: "amount", label: "Wet", min: -60, max: 6, step: 0.5, unit: "dB" },
      { prop: "dry", label: "Dry", min: -60, max: 6, step: 0.5, unit: "dB" },
      { prop: "decayTime", label: "Decay", min: 0.4, max: 15, step: 0.05, unit: "s", log: true },
      { prop: "predelay", label: "Predelay", min: 0, max: 200, step: 1, unit: "ms" },
      { prop: "hfDamp", label: "Damp", min: 2000, max: 20000, step: 10, unit: "Hz", log: true },
      { prop: "bassCut", label: "Bass cut", min: 20, max: 1000, step: 1, unit: "Hz", log: true } ] },
    "pitch": { name: "Pitch", short: "PITCH", params: [] },
    "speex": { name: "Speex", short: "SPX", params: [] },
    "compressor": { name: "Compressor", short: "COMP", params: [
      { prop: "threshold", label: "Thresh", min: -60, max: 0, step: 0.1, unit: "dB" },
      { prop: "ratio", label: "Ratio", min: 1, max: 20, step: 0.1, unit: ":1", log: true },
      { prop: "attack", label: "Attack", min: 0.1, max: 200, step: 0.1, unit: "ms", log: true },
      { prop: "release", label: "Release", min: 5, max: 1000, step: 1, unit: "ms", log: true },
      { prop: "knee", label: "Knee", min: -24, max: 0, step: 0.1, unit: "dB" },
      { prop: "makeup", label: "Makeup", min: 0, max: 24, step: 0.1, unit: "dB" } ] },
    "limiter": { name: "Limiter", short: "LIM", params: [
      { prop: "threshold", label: "Ceiling", min: -24, max: 0, step: 0.1, unit: "dB" },
      { prop: "attack", label: "Attack", min: 0.25, max: 20, step: 0.05, unit: "ms", log: true },
      { prop: "release", label: "Release", min: 0.25, max: 20, step: 0.05, unit: "ms", log: true },
      { prop: "lookahead", label: "Look", min: 0.1, max: 20, step: 0.05, unit: "ms", log: true } ] }
  })

  // A new equalizer starts with three flat bands instead of EasyEffects' 32.
  readonly property var seeds: ({
    "equalizer": { "num-bands": 3,
      "left": { band0: { frequency: 100, gain: 0, q: 0.7 }, band1: { frequency: 1000, gain: 0, q: 0.7 }, band2: { frequency: 8000, gain: 0, q: 0.7 } },
      "right": { band0: { frequency: 100, gain: 0, q: 0.7 }, band1: { frequency: 1000, gain: 0, q: 0.7 }, band2: { frequency: 8000, gain: 0, q: 0.7 } } }
  })

  readonly property var pipes: ["input", "output"]
  property var presetNames: ({ input: "", output: "" })
  property string error: ""
  // pipe -> [{ pipe, id: "compressor#0", type, inst, bands }]
  property var chains: ({ input: [], output: [] })
  // Active tab, and the selected pedal per tab so switching back keeps your place.
  property string selPipe: "input"
  property var selIdx: ({ input: 0, output: 0 })
  property bool globalBypass: false
  property bool missingSocat: false
  // "input:compressor:0:threshold" -> number, "input:compressor:0:bypass" -> bool
  property var values: ({})
  property var defaults: ({})
  property var getQueue: []
  property var pending: ({})

  readonly property var flat: chains.input.concat(chains.output)
  readonly property var block: {
    var c = chains[selPipe] || []
    return c.length ? c[Math.min(selIdx[selPipe] || 0, c.length - 1)] : null
  }

  function prefix(b) { return b.pipe + ":" + b.type + ":" + b.inst }

  function select(b) {
    // Repeater delegates get copies of the chain entries, so match by id.
    var c = chains[b.pipe] || []
    for (var i = 0; i < c.length; i++)
      if (c[i].id === b.id) {
        var s = Object.assign({}, selIdx)
        s[b.pipe] = i
        selIdx = s
        selPipe = b.pipe
        return
      }
  }

  // Tabs: the two chains, then the Mixer (one knob per app).
  readonly property var tabOrder: ["input", "output", "mixer"]
  function showTab(pipe) { selPipe = pipe; refreshMix() }
  function cycleTab(d) {
    var i = tabOrder.indexOf(selPipe)
    choosingDevice = ""
    showTab(tabOrder[(i + d + tabOrder.length) % tabOrder.length])
  }

  // Keyboard: walk the pedals of the current tab.
  function step(dx) {
    var c = chains[selPipe] || []
    if (!c.length) return
    var i = Math.min(selIdx[selPipe] || 0, c.length - 1)
    select(c[(i + dx + c.length) % c.length])
  }

  // Knobs of a block: [{ key, label, min, max, step, unit, log }]
  function knobsFor(b) {
    if (!b) return []
    var t = blockTypes[b.type]
    if (!t) return []
    var out = []
    if (t.eq) {
      for (var band = 0; band < b.bands; band++)
        for (var i = 0; i < t.params.length; i++) {
          var p = t.params[i]
          out.push(Object.assign({}, p, { key: prefix(b) + ":band" + band + p.prop,
                                          label: "B" + (band + 1) + " " + p.label }))
        }
    } else {
      for (var j = 0; j < t.params.length; j++)
        out.push(Object.assign({}, t.params[j], { key: prefix(b) + ":" + t.params[j].prop }))
    }
    return out
  }

  // "input:equalizer:0:band0Gain" -> "input:equalizer:0:left:band0Gain" (EQ bands are per channel)
  function address(key, channel) {
    var parts = key.split(":")
    if (parts[1] === "equalizer" && parts[3].indexOf("band") === 0)
      return parts.slice(0, 3).join(":") + ":" + channel + ":" + parts[3]
    return key
  }

  function send(line) {
    if (sock.running) sock.write(line + "\n")
  }

  function get(key) {
    getQueue.push(key)
    send("get_property:" + address(key, "left"))
  }

  function setGlobalBypass(on) {
    globalBypass = on
    send("global_bypass:" + (on ? 1 : 0))
  }

  // ---- Master volume: the output Omarchy's volume keys control -------------
  // With EasyEffects the default sink is its virtual sink; omarchy-audio-output-sink
  // resolves the real device behind it, so this slider, the volume keys and the
  // Omarchy audio panel all move the same volume.
  property string volumeSinkName: ""
  readonly property var volumeSink: {
    var fallback = Pipewire.defaultAudioSink
    if (!volumeSinkName) return fallback
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.isSink && !n.isStream && n.audio && String(n.name) === volumeSinkName) return n
    }
    return fallback
  }
  readonly property real volume: volumeSink && volumeSink.audio ? volumeSink.audio.volume : 0
  readonly property bool volumeMuted: volumeSink && volumeSink.audio ? volumeSink.audio.muted : false

  function setVolume(v) {
    if (volumeSink && volumeSink.audio) volumeSink.audio.volume = Math.max(0, Math.min(1, v))
  }
  function toggleMute() {
    if (volumeSink && volumeSink.audio) volumeSink.audio.muted = !volumeSink.audio.muted
  }

  PwObjectTracker { objects: root.volumeSink ? [root.volumeSink] : [] }

  Connections {
    target: Pipewire
    function onDefaultAudioSinkChanged() { volumeSinkProc.running = true }
  }

  Process {
    id: volumeSinkProc
    command: ["omarchy-audio-output-sink"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.volumeSinkName = text.trim()
    }
  }

  // ---- Mic gain: the real mic EasyEffects records from ------------------------
  // The default source is EasyEffects' virtual mic (the chain's output), so its
  // volume is the level *after* processing. Gain belongs before the chain, on the
  // hardware mic: EasyEffects' configured inputDevice, else the default source if
  // it is a real device, else the first hardware source.
  property string micSourceName: ""
  // If apps record straight from a real mic (system input set to it, bypassing
  // the chain), the gain follows that mic instead.
  readonly property var micSource: {
    var d0 = Pipewire.defaultAudioSource
    if (d0 && d0.audio && String(d0.name).indexOf("easyeffects_") !== 0 && String(d0.name).indexOf(".monitor") < 0) return d0
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    var first = null
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.isSink || n.isStream || !n.audio) continue
      var name = String(n.name)
      if (name === "easyeffects_source" || name.indexOf(".monitor") >= 0) continue
      if (micSourceName && name === micSourceName) return n
      if (!first) first = n
    }
    var d = Pipewire.defaultAudioSource
    if (d && d.audio && String(d.name) !== "easyeffects_source") return d
    return first
  }
  readonly property real micGain: micSource && micSource.audio ? micSource.audio.volume : 0
  readonly property bool micMuted: micSource && micSource.audio ? micSource.audio.muted : false
  function setMicGain(v) { if (micSource && micSource.audio) micSource.audio.volume = Math.max(0, Math.min(1, v)) }
  function toggleMicMute() { if (micSource && micSource.audio) micSource.audio.muted = !micSource.audio.muted }

  PwObjectTracker { objects: root.micSource ? [root.micSource] : [] }

  // Level of the raw mic, i.e. what enters the chain. peak is linear 0..1.
  PwNodePeakMonitor {
    id: micPeak
    node: root.micSource
    enabled: root.opened && root.selPipe === "input" && !!root.micSource
  }
  readonly property real micDb: micPeak.peak > 0 ? 20 * Math.log(micPeak.peak) / Math.LN10 : -100
  property real micHoldDb: -100
  onMicDbChanged: if (micDb > micHoldDb) { micHoldDb = micDb; micHoldTimer.restart() }
  Timer { id: micHoldTimer; interval: 1500; onTriggered: root.micHoldDb = -100 }

  Process {
    id: micSourceProc
    // Two lines: EasyEffects' input device, then its output device.
    command: ["sh", "-c", "f=\"${XDG_CONFIG_HOME:-$HOME/.config}/easyeffects/db/easyeffectsrc\"; i=$(sed -n '/^\\[StreamInputs\\]/,/^\\[/s/^inputDevice=//p' \"$f\" 2>/dev/null | head -1); o=$(sed -n '/^\\[StreamOutputs\\]/,/^\\[/s/^outputDevice=//p' \"$f\" 2>/dev/null | head -1); printf '%s\\n%s\\n' \"$i\" \"$o\""]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var l = text.split("\n")
        root.micSourceName = (l[0] || "").trim()
        root.outDeviceName = (l[1] || "").trim()
      }
    }
  }

  // ---- Devices: which mic feeds the input chain, which output the output chain plays to ----
  // EasyEffects can only change these on restart; fx-device does that and puts
  // the presets back (about a second without sound).
  property string outDeviceName: ""
  property string choosingDevice: ""     // pipe whose device picker is open
  property bool switchingDevice: false
  property var rebypass: []               // chains to bypass again after the restart
  readonly property string fxDevice: decodeURIComponent(Qt.resolvedUrl("fx-device").toString().replace(/^file:\/\//, ""))

  function devicesFor(pipe) {
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : [], out = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.isStream || !n.audio || n.isSink !== (pipe === "output")) continue
      var name = String(n.name)
      if (name.indexOf("easyeffects_") === 0 || name.indexOf(".monitor") >= 0) continue
      out.push({ name: name, label: String(n.description || n.nickname || name) })
    }
    return out
  }
  function deviceName(pipe) { return pipe === "input" ? micSourceName : outDeviceName }
  function deviceLabel(pipe) {
    var name = deviceName(pipe), list = devicesFor(pipe)
    for (var i = 0; i < list.length; i++) if (list[i].name === name) return list[i].label
    return name ? name + " (not connected)" : "Default device"
  }

  // ---- System defaults: where apps play to and record from -------------------
  // What Omarchy's own audio panel picks. Separate from the chain's device above:
  // apps usually play to and record from EasyEffects' sink and source (through
  // the chain), and the chain plays to and records from a real device.
  property var deviceAvailability: ({ output: {}, input: {} })
  function systemDevicesFor(pipe) {
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : [], names = [], out = []
    var current = pipe === "output" ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
    var avail = deviceAvailability[pipe] || {}
    for (var i = 0; i < nodes.length; i++) if (nodes[i] && nodes[i].name) names.push(String(nodes[i].name))
    for (i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.isStream || n.isSink !== (pipe === "output")) continue
      var name = String(n.name || "")
      if (!name || name === "quickshell" || name.indexOf(".monitor") >= 0 || AudioNodes.platformHides(name, names)) continue
      if (avail[name] === false && !(current && current.id === n.id)) continue
      out.push({ id: n.id, name: name, label: String(n.description || n.nickname || name) })
    }
    return out
  }
  function systemDefault(pipe) {
    var d = pipe === "output" ? Pipewire.defaultAudioSink : Pipewire.defaultAudioSource
    return d ? String(d.name || "") : ""
  }
  function setSystemDefault(pipe, dev) {
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.id !== dev.id || String(n.name) !== dev.name) continue
      if (pipe === "output") Pipewire.preferredDefaultAudioSink = n
      else if (n.audio) Pipewire.preferredDefaultAudioSource = n
      Quickshell.execDetached([pipe === "output" ? "omarchy-audio-output-set-default" : "omarchy-audio-input-set-default", String(n.id), dev.name])
      return
    }
  }
  Process {
    id: availProc
    // Unplugged ports (an HDMI output with no screen, a jack with nothing in it) are hidden, as Omarchy's panel does.
    command: ["sh", "-c", "omarchy-audio-sink-availability; echo ---; omarchy-audio-sink-availability sources"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var parts = text.split("---"), r = { output: {}, input: {} }
        ;["output", "input"].forEach(function(k, j) {
          (parts[j] || "").split("\n").forEach(function(l) {
            var f = l.trim().split(/\s+/)
            if (f.length >= 2) r[k][f[0]] = f[1] !== "0"
          })
        })
        root.deviceAvailability = r
      }
    }
  }
  Timer {
    interval: 5000
    repeat: true
    triggeredOnStart: true
    running: root.opened && root.choosingDevice !== ""
    onTriggered: if (!availProc.running) availProc.running = true
  }

  // ---- Mixer: one knob per app playing sound ------------------------------------
  // Tiles hold { id, name } snapshots, never PwNodes: a delegate holding a node
  // PipeWire has removed can take the shell down. Each tile looks its node up.
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var mediaService: bar && bar.shell && typeof bar.shell.firstPartyServiceFor === "function"
    ? bar.shell.firstPartyServiceFor("omarchy.media") : null
  readonly property var activePlayer: {
    if (mediaService && mediaService.activePlayer) return mediaService.activePlayer
    for (var i = 0; i < mprisPlayers.length; i++) if (mprisPlayers[i].isPlaying) return mprisPlayers[i]
    return null
  }
  function prop(n, k) { return n && n.properties ? String(n.properties[k] || "") : "" }
  readonly property var liveStreams: {
    var nodes = Pipewire.nodes ? Pipewire.nodes.values : [], out = [], names = []
    for (var i = 0; i < nodes.length; i++) if (nodes[i] && nodes[i].name) names.push(String(nodes[i].name))
    for (i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isStream || !n.isSink || !n.audio) continue
      var name = String(n.name || "")
      if (name.indexOf("omarchy_speaker_tuning") === 0 || name.indexOf("ee_") === 0 || AudioNodes.platformHides(name, names)) continue
      if (prop(n, "application.id") === "com.github.wwmm.easyeffects") continue
      out.push(n)
    }
    return out
  }
  PwObjectTracker { objects: root.selPipe === "mixer" && root.opened ? root.liveStreams : [] }
  function streamApp(n) { return prop(n, "application.name") || prop(n, "application.process.binary") || String(n.description || n.name || "App") }
  // The app's MPRIS player, matched on its name or binary.
  function playerFor(n) {
    var keys = [streamApp(n), prop(n, "application.process.binary")].map(function(s) { return s.toLowerCase() }).filter(function(s) { return s })
    for (var i = 0; i < mprisPlayers.length; i++) {
      var p = mprisPlayers[i]
      var ids = [String(p.identity || ""), String(p.desktopEntry || "")].map(function(s) { return s.toLowerCase() })
      for (var j = 0; j < keys.length; j++)
        for (var k = 0; k < ids.length; k++)
          if (ids[k] && (ids[k] === keys[j] || ids[k].indexOf(keys[j]) === 0 || keys[j].indexOf(ids[k]) === 0)) return p
    }
    return null
  }
  property var mixRows: []
  function refreshMix() {
    if (!opened || selPipe !== "mixer") { mixRows = []; return }
    var rows = [], seen = {}
    for (var i = 0; i < liveStreams.length; i++) {
      var n = liveStreams[i], p = playerFor(n)
      var label = p && p.identity ? String(p.identity) : streamApp(n)
      seen[label] = (seen[label] || 0) + 1
      rows.push({ id: n.id, name: String(n.name || ""), label: label, media: prop(n, "media.name") })
    }
    // Two streams from one app: tell them apart by what they play.
    for (i = 0; i < rows.length; i++)
      if (seen[rows[i].label] > 1 && rows[i].media && rows[i].media !== rows[i].label) rows[i].label += " · " + rows[i].media
    mixRows = rows
    if (mixSel >= rows.length + 1) mixSel = rows.length
  }
  onLiveStreamsChanged: mixRefresh.restart()
  Timer { id: mixRefresh; interval: 75; onTriggered: root.refreshMix() }
  function streamNode(row) {
    if (!row) return null
    for (var i = 0; i < liveStreams.length; i++)
      if (liveStreams[i].id === row.id && String(liveStreams[i].name || "") === row.name) return liveStreams[i]
    return null
  }
  function streamIsActive(row) {
    var n = streamNode(row)
    return !!n && !!activePlayer && playerFor(n) === activePlayer && !!activePlayer.isPlaying
  }
  // Tile 0 is the master volume, 1.. the apps.
  property int mixSel: 0
  function mixStep(dx) { var c = mixRows.length + 1; mixSel = (mixSel + dx + c) % c }
  function mixToggleMute(i) {
    if (i === 0) { toggleMute(); return }
    var n = streamNode(mixRows[i - 1])
    if (n && n.audio) n.audio.muted = !n.audio.muted
  }
  function mixNudge(i, d) {
    if (i === 0) { setVolume(volume + d); return }
    var n = streamNode(mixRows[i - 1])
    if (n && n.audio) n.audio.volume = Math.max(0, Math.min(1.5, Math.round((n.audio.volume + d) * 100) / 100))
  }

  function switchDevice(pipe, name) {
    choosingDevice = ""
    if (busy || switchingDevice || name === deviceName(pipe)) return
    if (loopState !== "idle") loop("stop")
    flushPending()
    rebypass = pipes.filter(function(p) { return root.chainBypassed(p) })
    switchingDevice = true
    sock.running = false
    deviceProc.command = [fxDevice, pipe, name]
    deviceProc.running = true
  }

  Process {
    id: deviceProc
    stderr: StdioCollector { id: deviceErr; waitForEnd: true }
    onExited: function(code) {
      root.switchingDevice = false
      root.dirty = {}
      root.error = code === 0 ? "" : (deviceErr.text.trim() || "Could not switch device")
      micSourceProc.running = true
      volumeSinkProc.running = true
      if (root.opened) sock.running = true
      root.restartSpectrum()
    }
  }

  // ---- Response graph: the chain's EQ + low-cut curve over a live spectrum ----
  readonly property real gLo: 30       // graph range in Hz; fx-spectrum uses the same
  readonly property real gHi: 15000
  readonly property real gDb: 18       // EQ curve: ±gDb across the full height
  property var spectrum: []            // dBFS per band, from fx-spectrum
  readonly property string fxSpectrum: decodeURIComponent(Qt.resolvedUrl("fx-spectrum").toString().replace(/^file:\/\//, ""))
  readonly property string specWant: opened && !switchingDevice && selPipe !== "mixer" ? selPipe : ""
  onSpecWantChanged: restartSpectrum()

  function restartSpectrum() {
    specProc.running = false
    spectrum = []
    if (specWant) Qt.callLater(function() {
      if (!root.specWant || specProc.running) return
      specProc.command = [root.fxSpectrum, root.specWant]
      specProc.running = true
    })
  }

  Process {
    id: specProc
    stdout: SplitParser {
      onRead: function(line) {
        var v = line.split(" ")
        for (var i = 0; i < v.length; i++) v[i] = Number(v[i])
        root.spectrum = v
      }
    }
    // The capture ends when EasyEffects restarts; try again shortly.
    onExited: if (root.specWant) specRetry.restart()
  }
  Timer { id: specRetry; interval: 1500; onTriggered: if (!specProc.running) root.restartSpectrum() }

  // Gain in dB of one RBJ biquad at f (48 kHz). Unknown types are flat.
  function biquadDb(t, f0, g, q, f) {
    var fs = 48000, w0 = 2 * Math.PI * Math.min(f0, fs * 0.45) / fs
    var cw = Math.cos(w0), al = Math.sin(w0) / (2 * Math.max(q, 0.05))
    var A = Math.pow(10, g / 40), sa = 2 * Math.sqrt(A) * al
    var b0, b1, b2, a0, a1, a2
    if (t === "Bell") { b0 = 1 + al * A; b1 = -2 * cw; b2 = 1 - al * A; a0 = 1 + al / A; a1 = -2 * cw; a2 = 1 - al / A }
    else if (t === "Lo-shelf") {
      b0 = A * ((A + 1) - (A - 1) * cw + sa); b1 = 2 * A * ((A - 1) - (A + 1) * cw); b2 = A * ((A + 1) - (A - 1) * cw - sa)
      a0 = (A + 1) + (A - 1) * cw + sa; a1 = -2 * ((A - 1) + (A + 1) * cw); a2 = (A + 1) + (A - 1) * cw - sa
    } else if (t === "Hi-shelf") {
      b0 = A * ((A + 1) + (A - 1) * cw + sa); b1 = -2 * A * ((A - 1) + (A + 1) * cw); b2 = A * ((A + 1) + (A - 1) * cw - sa)
      a0 = (A + 1) - (A - 1) * cw + sa; a1 = 2 * ((A - 1) - (A + 1) * cw); a2 = (A + 1) - (A - 1) * cw - sa
    } else if (t === "High-pass" || t === "Hi-pass") { b0 = (1 + cw) / 2; b1 = -(1 + cw); b2 = b0; a0 = 1 + al; a1 = -2 * cw; a2 = 1 - al }
    else if (t === "Low-pass" || t === "Lo-pass") { b0 = (1 - cw) / 2; b1 = 1 - cw; b2 = b0; a0 = 1 + al; a1 = -2 * cw; a2 = 1 - al }
    else return 0
    var w = 2 * Math.PI * f / fs, c1 = Math.cos(w), s1 = Math.sin(w), c2 = Math.cos(2 * w), s2 = Math.sin(2 * w)
    var nr = b0 + b1 * c1 + b2 * c2, ni = b1 * s1 + b2 * s2
    var dr = a0 + a1 * c1 + a2 * c2, di = a1 * s1 + a2 * s2
    return 10 * Math.log(Math.max(1e-12, (nr * nr + ni * ni) / (dr * dr + di * di))) / Math.LN10
  }

  // The active (not bypassed) EQ bands and low/high cuts of a chain, as a curve.
  readonly property var eqCurve: responseCurve(selPipe, values, chains)
  function responseCurve(pipe, vals, chs) {
    var c = chs[pipe] || [], st = [], i, s
    for (i = 0; i < c.length; i++) {
      var b = c[i], p = prefix(b)
      if (vals[p + ":bypass"] === true) continue
      if (b.type === "equalizer") {
        for (var k = 0; k < b.bands; k++) {
          var f0 = vals[p + ":band" + k + "Frequency"]
          if (f0 === undefined) continue
          st.push({ t: (b.bandTypes || [])[k] || "Bell", f0: f0, g: vals[p + ":band" + k + "Gain"] || 0, q: vals[p + ":band" + k + "Q"] || 0.7 })
        }
      } else if (b.type === "filter" && vals[p + ":frequency"] !== undefined) {
        // Each slope step (x1, x2, ...) is another 12 dB/octave section.
        for (s = 0; s < (b.slope || 1); s++)
          st.push({ t: b.ftype, f0: vals[p + ":frequency"], g: 0, q: vals[p + ":quality"] || 0.707 })
      }
    }
    var pts = 96, db = []
    for (i = 0; i < pts; i++) {
      var f = gLo * Math.pow(gHi / gLo, i / (pts - 1)), sum = 0
      for (s = 0; s < st.length; s++) sum += biquadDb(st[s].t, st[s].f0, st[s].g, st[s].q, f)
      db.push(sum)
    }
    return { active: st.length > 0, db: db }
  }

  // ---- Presets: list per pipeline, switch with load_preset --------------------
  property var presetList: ({ input: [], output: [] })
  property string choosingPreset: ""      // pipe whose preset picker is open
  property var dirty: ({})                 // pipe -> knobs changed since load/save

  function loadPreset(pipe, name) {
    choosingPreset = ""
    if (busy || name === presetNames[pipe]) return
    flushPending()
    var keep = {}
    for (var key in values) if (key.indexOf(pipe + ":") !== 0) keep[key] = values[key]
    values = keep
    for (var d in defaults) if (d.indexOf(pipe + ":") === 0) delete defaults[d]
    var dd = Object.assign({}, dirty); dd[pipe] = false; dirty = dd
    pendingSelect = null
    var sel = Object.assign({}, selIdx); sel[pipe] = 0; selIdx = sel
    send("load_preset:" + pipe + ":" + name)
    reloadSoon.restart()
  }

  Timer { id: reloadSoon; interval: 500; onTriggered: chainProc.running = true }

  Process {
    id: presetListProc
    command: ["sh", "-c", "for t in input output; do echo \"@@$t\"; for f in \"$HOME/.local/share/easyeffects/$t\"/*.json; do [ -e \"$f\" ] && basename \"$f\" .json; done; done"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var out = { input: [], output: [] }, cur = ""
        text.split("\n").forEach(function(l) {
          if (l.indexOf("@@") === 0) cur = l.slice(2)
          else if (l && out[cur]) out[cur].push(l)
        })
        root.presetList = out
      }
    }
  }

  // ---- Chain bypass: every block of one pipeline off, then back as it was ----
  // EasyEffects' own global bypass covers mic and speakers at once, so a chain
  // bypass turns off each block instead. The blocks' previous on/off states are
  // kept in a state file so switching back restores them, even after a restart.
  readonly property string bypassStatePath: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy-audio-fx/bypass.json"
  property var savedBypass: ({})

  function chainBypassed(pipe) {
    var c = chains[pipe] || []
    if (!c.length) return false
    for (var i = 0; i < c.length; i++) if (!bypassed(c[i])) return false
    return true
  }

  function setChainBypass(pipe, on) {
    var c = chains[pipe] || [], saved = Object.assign({}, savedBypass), i
    if (on) {
      var was = {}
      for (i = 0; i < c.length; i++) was[c[i].id] = bypassed(c[i])
      saved[pipe] = was
      for (i = 0; i < c.length; i++) set(prefix(c[i]) + ":bypass", true)
    } else {
      var prev = saved[pipe] || {}, any = false
      for (i = 0; i < c.length; i++) if (prev[c[i].id] === false) any = true
      // Nothing saved, or everything was already off: bring the whole chain back.
      for (i = 0; i < c.length; i++) set(prefix(c[i]) + ":bypass", any ? prev[c[i].id] !== false : false)
      delete saved[pipe]
    }
    savedBypass = saved
    bypassFile.setText(JSON.stringify(saved) + "\n")
  }

  Process { id: mkState; running: true; command: ["mkdir", "-p", root.bypassStatePath.replace(/\/[^\/]*$/, "")] }

  FileView {
    id: bypassFile
    path: root.bypassStatePath
    atomicWrites: true
    printErrors: false
    onLoaded: { try { root.savedBypass = JSON.parse(text()) || {} } catch (e) { root.savedBypass = {} } }
  }

  function set(key, value) {
    var pipe = key.split(":")[0]
    if (!dirty[pipe]) { var dd = Object.assign({}, dirty); dd[pipe] = true; dirty = dd }
    var v = values
    v[key] = value
    values = Object.assign({}, v)
    pending[key] = value
    flush.restart()
  }

  function flushPending() {
    for (var key in pending) {
      var val = pending[key]
      var txt = typeof val === "boolean" ? String(val) : String(Number(val.toFixed(4)))
      send("set_property:" + address(key, "left") + ":" + txt)
      if (address(key, "left") !== key) send("set_property:" + address(key, "right") + ":" + txt)
    }
    pending = {}
  }

  function onReply(line) {
    if (line === "@@nosocat") { missingSocat = true; error = "socat is not installed (sudo pacman -S socat)"; return }
    var key = getQueue.shift()
    if (key !== undefined && line.indexOf("error") !== 0) {
      var v = values
      v[key] = line === "true" ? true : line === "false" ? false : Number(line)
      values = Object.assign({}, v)
      if (defaults[key] === undefined) defaults[key] = v[key]
    }
    // After a device switch restarted EasyEffects, bypass the chains that were bypassed.
    if (!getQueue.length && rebypass.length) {
      var r = rebypass
      rebypass = []
      for (var p = 0; p < r.length; p++) {
        var c = chains[r[p]] || []
        for (var i = 0; i < c.length; i++) set(prefix(c[i]) + ":bypass", true)
      }
    }
  }

  // chainProc output: per pipeline a "@@<pipe> <preset>" line, then the preset JSON.
  function loadChains(text) {
    var parts = text.split(/^@@/m).filter(function(s) { return s.length })
    var names = {}, out = { input: [], output: [] }
    for (var i = 0; i < parts.length; i++) {
      var nl = parts[i].indexOf("\n")
      var head = (nl < 0 ? parts[i] : parts[i].slice(0, nl)).split(" ")
      var pipe = head[0], name = head.slice(1).join(" ").trim()
      names[pipe] = name
      if (!name) continue
      try {
        var cfg = JSON.parse(parts[i].slice(nl + 1))[pipe]
        for (var j = 0; j < cfg.plugins_order.length; j++) {
          var id = cfg.plugins_order[j], idp = id.split("#"), conf = cfg[id] || {}
          // Band types and filter shape don't have knobs; the response graph needs them.
          var types = []
          for (var bi = 0; bi < (conf["num-bands"] || 0); bi++)
            types.push(((conf.left || {})["band" + bi] || {}).type || "Bell")
          out[pipe].push({ pipe: pipe, id: id, type: idp[0], inst: idp[1] || "0",
                           bands: conf["num-bands"] || 0, bandTypes: types,
                           ftype: conf.type || "", slope: parseInt(String(conf.slope || "x1").slice(1)) || 1 })
        }
      } catch (e) {
        error = "Could not read preset " + name
      }
    }
    presetNames = names
    chains = out
    if (!flat.length && !error) error = "EasyEffects is not running"
    if (pendingSelect) {
      var c = chains[pendingSelect.pipe]
      for (var s = 0; s < c.length; s++) if (c[s].id === pendingSelect.id) select(c[s])
      pendingSelect = null
    }
    if (!block && flat.length) select(flat[0])
    refresh()
  }

  function refresh() {
    getQueue = []
    // The socket's get_global_bypass reply has no newline, so ask the CLI (1 = bypassed).
    bypassProc.running = true
    for (var i = 0; i < flat.length; i++) {
      get(prefix(flat[i]) + ":bypass")
      var ks = knobsFor(flat[i])
      for (var k = 0; k < ks.length; k++) get(ks[k].key)
    }
  }

  // ---- Chain editing (fx-chain rewrites the preset and reloads it) ----------
  property bool busy: false
  property bool adding: false
  property string confirmRemove: ""
  property string savedNote: ""
  property var pendingSelect: null
  // While a pedal is dragged: the gap it would drop into, { pipe, gap }.
  property var dropGap: null
  readonly property string fxChain: decodeURIComponent(Qt.resolvedUrl("fx-chain").toString().replace(/^file:\/\//, ""))

  // Live values of one pipeline in preset-file form, so a reload keeps them.
  function presetValues(pipe) {
    var out = {}
    for (var key in values) {
      var p = key.split(":")
      if (p[0] !== pipe) continue
      var id = p[1] + "#" + p[2], v = values[key]
      var o = out[id] || (out[id] = {})
      var m = /^band(\d+)(\w+)$/.exec(p[3])
      if (p[1] === "equalizer" && m) {
        var chans = ["left", "right"]
        for (var c = 0; c < 2; c++) {
          var ch = o[chans[c]] || (o[chans[c]] = {})
          var band = ch["band" + m[1]] || (ch["band" + m[1]] = {})
          band[m[2].toLowerCase()] = v
        }
      } else {
        o[p[3].replace(/[A-Z]/g, function(s) { return "-" + s.toLowerCase() })] = v
      }
    }
    return out
  }

  function chainIds(pipe) { return (chains[pipe] || []).map(function(b) { return b.id }) }

  function editChain(pipe, ids, extra, selectId) {
    if (busy || !presetNames[pipe]) return
    flushPending()
    var v = presetValues(pipe)
    for (var k in extra) v[k] = extra[k]
    // Forget cached values of blocks that leave, or of a fresh id that reuses an old one.
    var keep = {}
    for (var key in values) {
      var p = key.split(":"), id = p[1] + "#" + p[2]
      if (p[0] === pipe && (ids.indexOf(id) < 0 || extra[id])) { delete defaults[key]; continue }
      keep[key] = values[key]
    }
    values = keep
    busy = true
    adding = false
    confirmRemove = ""
    pendingSelect = selectId ? { pipe: pipe, id: selectId } : null
    chainOp.command = [fxChain, pipe, presetNames[pipe], JSON.stringify(v)].concat(ids)
    chainOp.running = true
  }

  function moveBlock(b, to) {
    var ids = chainIds(b.pipe), from = ids.indexOf(b.id)
    if (from < 0 || to === from) return
    ids.splice(from, 1)
    ids.splice(to, 0, b.id)
    editChain(b.pipe, ids, {}, b.id)
  }

  function addBlock(pipe, type) {
    var ids = chainIds(pipe), n = 0
    for (var i = 0; i < ids.length; i++) {
      var idp = ids[i].split("#")
      if (idp[0] === type) n = Math.max(n, Number(idp[1]) + 1)
    }
    var id = type + "#" + n, extra = {}
    extra[id] = seeds[type] ? JSON.parse(JSON.stringify(seeds[type])) : { bypass: false }
    editChain(pipe, ids.concat([id]), extra, id)
  }

  function removeBlock(b) {
    if (confirmRemove !== b.pipe + b.id) { confirmRemove = b.pipe + b.id; return }
    var ids = chainIds(b.pipe), i = ids.indexOf(b.id)
    ids.splice(i, 1)
    editChain(b.pipe, ids, {}, ids.length ? ids[Math.max(0, i - 1)] : "")
  }

  // Write the live knob values into the preset file.
  function savePreset(pipe) {
    editChain(pipe, chainIds(pipe), {}, block ? block.id : "")
    var dd = Object.assign({}, dirty); dd[pipe] = false; dirty = dd
    savedNote = "Saved to " + presetNames[pipe]
  }

  Process {
    id: chainOp
    stderr: StdioCollector { id: chainErr; waitForEnd: true }
    onExited: function(code) {
      root.busy = false
      if (code !== 0) { root.error = chainErr.text.trim() || "fx-chain failed"; root.savedNote = "" }
      chainProc.running = true
    }
  }

  Timer { interval: 2500; running: root.savedNote !== ""; onTriggered: root.savedNote = "" }

  function bypassed(b) { return b ? values[prefix(b) + ":bypass"] === true : false }
  function toggleBypass(b) { set(prefix(b) + ":bypass", !bypassed(b)) }

  function fmt(v, p) {
    if (v === undefined || isNaN(v)) return "–"
    var d = p.step >= 1 ? 0 : p.step >= 0.1 ? 1 : p.step >= 0.01 ? 2 : 3
    var s = Math.abs(v) >= 1000 ? (v / 1000).toFixed(1) + "k" : v.toFixed(d)
    return s + (p.unit ? (p.unit === ":1" ? ":1" : " " + p.unit) : "")
  }

  Process {
    id: sock
    stdinEnabled: true
    command: ["sh", "-c", "command -v socat >/dev/null || { echo @@nosocat; exit 1; }; exec socat - UNIX-CONNECT:\"$XDG_RUNTIME_DIR/EasyEffectsServer\""]
    stdout: SplitParser { onRead: function(line) { root.onReply(line) } }
    onRunningChanged: if (running) chainProc.running = true
    onExited: if (root.opened && !root.missingSocat && !root.switchingDevice) root.error = "EasyEffects is not running"
  }

  Process {
    id: chainProc
    command: ["sh", "-c", "for t in input output; do p=$(easyeffects -a $t 2>/dev/null | head -n1); echo \"@@$t $p\"; [ -n \"$p\" ] && cat \"$HOME/.local/share/easyeffects/$t/$p.json\" 2>/dev/null; echo; done"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.loadChains(text) }
  }

  Process {
    id: bypassProc
    command: ["easyeffects", "-b", "3"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.globalBypass = text.trim() === "1" }
  }

  Timer { id: flush; interval: 40; onTriggered: root.flushPending() }

  // ---- Looper (fx-loop): record the raw mic, replay it through the chain ----
  property string loopState: "idle"   // idle | rec | play
  property real loopSecs: 0

  // The looper script ships next to this file.
  readonly property string fxLoop: decodeURIComponent(Qt.resolvedUrl("fx-loop").toString().replace(/^file:\/\//, ""))

  function loop(cmd) {
    loopCmd.command = [fxLoop, cmd]
    loopCmd.running = true
    if (cmd === "rec") loopState = "rec"
    else if (cmd === "stop") loopState = "idle"
  }
  function recPressed() { loopState === "rec" ? loopCmd.next("stop", "play") : loop("rec") }
  function playPressed() { loopState === "play" ? loop("stop") : loop("play") }

  Process {
    id: loopCmd
    property string then: ""
    function next(a, b) { then = b; command = [root.fxLoop, a]; running = true; root.loopState = "idle" }
    onExited: {
      if (then) { var t = then; then = ""; root.loop(t) }
      loopStatus.running = true
    }
  }

  Process {
    id: loopStatus
    command: [root.fxLoop, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var l = text.trim().split("\n")
        if (l.length < 2) return
        // A finished recording (timeout) rolls straight into the loop.
        if (root.loopState === "rec" && l[0] === "idle" && !loopCmd.running) root.loop("play")
        else if (!loopCmd.running) root.loopState = l[0]
        root.loopSecs = Number(l[1])
      }
    }
  }

  Timer {
    interval: 400
    repeat: true
    running: root.opened
    triggeredOnStart: true
    onTriggered: if (!loopStatus.running) loopStatus.running = true
  }

  // Plugin unloaded or reloaded: stop the loop so the mic goes back into the chain.
  // (If the shell itself exits, fx-loop notices its owner is gone and cleans up.)
  Component.onDestruction: if (loopState !== "idle") Quickshell.execDetached([fxLoop, "stop"])

  onOpenedChanged: {
    refreshMix()
    if (opened) { defaults = {}; error = ""; adding = false; confirmRemove = ""; choosingPreset = ""; choosingDevice = ""; presetListProc.running = true; volumeSinkProc.running = true; micSourceProc.running = true; sock.running = true }
    else { flushPending(); sock.running = false; if (loopState !== "idle") loop("stop") }
  }

  // ---- Bar icon: a live mini spectrum of both chains, overlaid ----------------
  // fx-meter prints "<out bands>|<in bands>" (digits 0..9) only when they change,
  // and only captures a side while something plays or records, so a quiet
  // desktop costs nothing. Output draws as wide bars, input as thin accent bars.
  // This icon is also the volume control (scroll, right-click mute), so it
  // replaces Omarchy's own volume icon in the bar.
  readonly property int meterBands: 5
  readonly property var meterZero: [0, 0, 0, 0, 0]
  property var meterOut: meterZero
  property var meterIn: meterZero
  readonly property string fxMeter: decodeURIComponent(Qt.resolvedUrl("fx-meter").toString().replace(/^file:\/\//, ""))

  function parseMeter(s) {
    var v = s.trim().split(" ")
    var r = []
    for (var i = 0; i < meterBands; i++) r.push(Math.max(0, Math.min(9, Number(v[i]) || 0)) / 9)
    return r
  }

  // The icon only meters the mic when the user opts in ("micMeter": true on this
  // widget's entry in shell.json), and even then only while another app is
  // already recording from the processed mic.
  readonly property bool micMeter: !!(settings && settings.micMeter === true)
  onMicMeterChanged: {
    meterProc.running = false
    Qt.callLater(function() { if (!meterProc.running) meterProc.running = true })
  }

  Process {
    id: meterProc
    running: true
    command: root.micMeter ? [root.fxMeter, "--input"] : [root.fxMeter]
    stdout: SplitParser {
      onRead: function(line) {
        var parts = line.split("|")
        if (parts.length !== 2) return
        root.meterOut = root.parseMeter(parts[0])
        root.meterIn = root.parseMeter(parts[1])
      }
    }
    onExited: { root.meterOut = root.meterZero; root.meterIn = root.meterZero; meterRetry.restart() }
  }
  Timer { id: meterRetry; interval: 5000; onTriggered: if (!meterProc.running) meterProc.running = true }

  // The default source (EasyEffects' virtual mic) can be muted apart from the hardware mic.
  readonly property var defaultSource: Pipewire.defaultAudioSource
  PwObjectTracker { objects: root.defaultSource ? [root.defaultSource] : [] }
  readonly property bool inputMuted: micMuted || !!(defaultSource && defaultSource.audio && defaultSource.audio.muted)
  readonly property bool hasOutput: !!(volumeSink && volumeSink.audio)
  readonly property bool hasInput: !!(micSource && micSource.audio) || !!(defaultSource && defaultSource.audio)

  // Right click, as the stock volume icon: mute everything, or unmute everything.
  function toggleAllMuted() {
    var mute = (hasOutput && !volumeMuted) || (hasInput && !inputMuted)
    if (hasOutput) volumeSink.audio.muted = mute
    if (micSource && micSource.audio) micSource.audio.muted = mute
    if (defaultSource && defaultSource.audio) defaultSource.audio.muted = mute
  }

  // Volume glyphs as the stock volume icon uses them (OSD and muted state).
  function volumeGlyph(v) {
    if (volumeMuted || v <= 0) return ""
    return v >= 0.67 ? "" : v >= 0.34 ? "" : ""
  }

  property real wheelAccumulator: 0

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    // Muted output: the muted-speaker glyph instead of the spectrum.
    hasVisualContent: true
    text: root.volumeMuted ? "" : ""
    readonly property var off: [root.chainBypassed("input") ? "input" : "", root.chainBypassed("output") ? "output" : ""].filter(function(x) { return x })
    tooltipText: "Signal Chain · " + (root.volumeMuted ? "Muted" : "Volume " + Math.round(root.volume * 100) + "%")
      + (root.inputMuted ? " · Mic muted" : "")
      + (root.globalBypass ? " · all bypassed" : off.length ? " · " + off.join(" + ") + " bypassed" : "")
    opacity: root.globalBypass || off.length === 2 ? 0.5 : 1
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.toggleAllMuted()
      else if (mouseButton === Qt.MiddleButton) root.bar.run("easyeffects")
      else root.toggle()
    }
    onWheelMoved: function(delta) {
      if (!root.hasOutput) return
      var wheel = Util.wheelSteps(root.wheelAccumulator, delta)
      root.wheelAccumulator = wheel.remainder
      if (wheel.steps === 0) return
      var v = Math.max(0, Math.min(1, root.volume + wheel.steps * 0.05))
      root.setVolume(v)
      Quickshell.execDetached(["omarchy-osd", "-i", root.volumeGlyph(v), "-p", String(Math.round(v * 100))])
    }
  }

  // Drawn over the button rather than as its iconComponent: the icon slot scales
  // content to a square, and bars want whole pixels to stay crisp.
  // Wide translucent bars: output (speakers after the chain). Thin accent bars on
  // top: input (mic after the chain); a muted mic leaves them as urgent stubs.
  Item {
    id: spectrumIcon
    visible: !root.volumeMuted
    readonly property int barW: 3
    readonly property int gap: 1
    readonly property int stub: 2
    // Idle (both sides silent for a moment): a fixed equalizer glyph in the bar
    // color, so the icon reads as sound rather than as empty stubs. The hold
    // keeps gaps between tracks from flickering to it.
    readonly property var idleShape: [0.4, 0.7, 1.0, 0.6, 0.35]
    readonly property bool silent: root.meterOut.every(function(v) { return v === 0 }) && root.meterIn.every(function(v) { return v === 0 })
    property bool idle: true
    // Heights animate only while switching between idle and live, not per frame.
    property bool settling: false
    onSilentChanged: if (silent) idleHold.restart(); else { idleHold.stop(); if (idle) { idle = false; settle() } }
    function settle() { settling = true; settleTimer.restart() }
    Timer { id: idleHold; interval: 1500; onTriggered: { spectrumIcon.idle = true; spectrumIcon.settle() } }
    Timer { id: settleTimer; interval: Style.duration(200) + 20; onTriggered: spectrumIcon.settling = false }
    width: root.meterBands * (barW + gap) - gap
    height: Math.round(Style.bar.iconSize * 1.1)
    x: Math.round((button.width - width) / 2)
    y: Math.round((button.height - height) / 2)
    scale: button.pressScale
    opacity: button.opacity

    Repeater {
      model: root.meterBands
      Item {
        required property int index
        x: index * (spectrumIcon.barW + spectrumIcon.gap)
        width: spectrumIcon.barW
        height: spectrumIcon.height

        Rectangle {
          anchors.bottom: parent.bottom
          width: parent.width
          height: spectrumIcon.idle
            ? Math.round(parent.height * spectrumIcon.idleShape[parent.index])
            : Math.round(spectrumIcon.stub + (parent.height - spectrumIcon.stub) * (root.meterOut[parent.index] || 0))
          color: button.foreground
          opacity: spectrumIcon.idle ? 1 : 0.55
          Behavior on height { enabled: spectrumIcon.settling; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
          Behavior on opacity { enabled: spectrumIcon.settling; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
        }
        Rectangle {
          readonly property real level: root.inputMuted ? 0 : (root.meterIn[parent.index] || 0)
          visible: level > 0 || root.inputMuted
          anchors.bottom: parent.bottom
          anchors.horizontalCenter: parent.horizontalCenter
          width: 1
          height: Math.round(spectrumIcon.stub + (parent.height - spectrumIcon.stub) * level)
          color: root.inputMuted ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : root.accent
        }
      }
    }
  }

  // ---- Components ------------------------------------------------------------

  component Txt: Text {
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
    textFormat: Text.PlainText
  }

  // A pedal in the chain: click selects, the dot (or right-click) bypasses, drag reorders.
  component Pedal: Rectangle {
    id: pedal
    required property var modelData
    property int index: 0
    property int count: 0
    property real slot: width          // distance between neighbouring pedals
    property real dragDx: 0
    property bool dragging: false
    transform: Translate { x: pedal.dragDx }
    readonly property bool isSelected: root.block !== null && root.block.pipe === modelData.pipe && root.block.id === modelData.id
    readonly property bool off: root.globalBypass || root.bypassed(modelData)
    readonly property var info: root.blockTypes[modelData.type]

    width: Style.space(56)
    height: Style.space(56)
    radius: Style.cornerRadius
    color: isSelected ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : "transparent"
    border.width: isSelected ? 2 : 1
    border.color: isSelected ? root.accent : root.dim
    opacity: dragging ? 0.8 : off ? 0.45 : 1

    // Gap 0..count the pedal would land in; its own two edges mean "stay".
    function gap() {
      return Math.max(0, Math.min(count, Math.round(index + 0.5 + dragDx / slot)))
    }

    Rectangle {
      id: led
      width: Style.space(8); height: width; radius: width / 2
      anchors.top: parent.top; anchors.topMargin: Style.space(6)
      anchors.horizontalCenter: parent.horizontalCenter
      color: pedal.off ? root.dim : root.accent
    }

    Txt {
      anchors.horizontalCenter: parent.horizontalCenter
      anchors.bottom: parent.bottom; anchors.bottomMargin: Style.space(8)
      text: (pedal.info ? pedal.info.short : pedal.modelData.type.toUpperCase().slice(0, 5))
            + (pedal.modelData.inst !== "0" ? " " + (Number(pedal.modelData.inst) + 1) : "")
      font.bold: true
      font.pixelSize: Style.font.caption
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: pedal.dragging ? Qt.ClosedHandCursor : Qt.PointingHandCursor
      preventStealing: true
      property real startX: 0
      property bool dragged: false   // a drag's release must not also count as a click
      onPressed: function(m) { startX = mapToItem(null, m.x, 0).x; dragged = false }
      onPositionChanged: function(m) {
        if (!(m.buttons & Qt.LeftButton) || root.busy || pedal.count < 2) return
        var dx = mapToItem(null, m.x, 0).x - startX
        if (!pedal.dragging && Math.abs(dx) > Style.space(6)) pedal.dragging = true
        if (!pedal.dragging) return
        pedal.dragDx = dx
        var g = pedal.gap()
        root.dropGap = (g === pedal.index || g === pedal.index + 1) ? null : { pipe: pedal.modelData.pipe, gap: g }
      }
      onReleased: {
        if (!pedal.dragging) return
        dragged = true
        var g = pedal.gap()
        pedal.dragging = false
        pedal.dragDx = 0
        root.dropGap = null
        if (g !== pedal.index && g !== pedal.index + 1) root.moveBlock(pedal.modelData, g > pedal.index ? g - 1 : g)
      }
      onCanceled: { pedal.dragging = false; pedal.dragDx = 0; root.dropGap = null }
      onClicked: function(m) {
        if (dragged) return
        var onLed = m.y < led.y + led.height + Style.space(6)
        if (m.button === Qt.RightButton || onLed) root.toggleBypass(pedal.modelData)
        else root.select(pedal.modelData)
      }
    }
  }

  // The arrow between pedals; turns into an insert marker while dragging.
  component Arrow: Item {
    id: arrow
    property string pipe
    property int gap
    readonly property bool marked: root.dropGap !== null && root.dropGap.pipe === pipe && root.dropGap.gap === gap
    width: arrowText.implicitWidth
    height: Style.space(56)
    Txt { id: arrowText; anchors.centerIn: parent; text: "→"; color: root.dim; visible: !arrow.marked }
    Rectangle {
      visible: arrow.marked
      anchors.centerIn: parent
      width: 3; height: parent.height
      radius: 1.5
      color: root.accent
    }
  }

  // Small text button for the looper footer.
  component LoopButton: Rectangle {
    id: lb
    property string label
    property bool active: false
    property color tint: root.accent
    signal clicked()
    width: lbText.implicitWidth + Style.space(20)
    height: lbText.implicitHeight + Style.space(10)
    radius: Style.cornerRadius
    color: active ? Qt.rgba(tint.r, tint.g, tint.b, 0.25) : "transparent"
    border.width: 1
    border.color: active ? tint : root.dim
    opacity: enabled ? 1 : 0.4
    Txt { id: lbText; anchors.centerIn: parent; text: lb.label; font.bold: true; font.pixelSize: Style.font.caption }
    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: lb.clicked() }
  }

  // One pipeline: caption with preset name, then source → pedals → sink.
  component ChainRow: Column {
    id: chainCol
    property string pipe
    property string label
    property string from
    property string to
    width: parent.width
    spacing: Style.space(4)

    Item {
      width: parent.width
      height: chainSwitch.implicitHeight
      readonly property bool off: root.chainBypassed(chainCol.pipe)
      Txt {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        text: (root.presetNames[chainCol.pipe] ? "Preset  ·  " + root.presetNames[chainCol.pipe] : "No preset loaded")
            + (root.dirty[chainCol.pipe] ? "  •" : "") + "  ▾"
        color: root.choosingPreset === chainCol.pipe || presetArea.containsMouse ? root.foreground : root.dim
        font.pixelSize: Style.font.caption
        MouseArea {
          id: presetArea
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: { root.adding = false; root.choosingDevice = ""; root.choosingPreset = root.choosingPreset === chainCol.pipe ? "" : chainCol.pipe }
        }
      }
      Txt {
        anchors.right: chainSwitch.left
        anchors.rightMargin: Style.space(6)
        anchors.verticalCenter: parent.verticalCenter
        text: parent.off ? chainCol.label.toUpperCase() + " CHAIN BYPASSED" : "Bypass " + chainCol.label.toLowerCase() + " chain"
        color: parent.off ? Commons.Color.urgent : root.dim
        font.pixelSize: Style.font.caption
        font.bold: parent.off
      }
      ToggleSwitch {
        id: chainSwitch
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        visible: (root.chains[chainCol.pipe] || []).length > 0
        checked: parent.off
        foreground: root.foreground
        accent: Commons.Color.urgent
        onToggled: root.setChainBypass(chainCol.pipe, !parent.off)
      }
    }
    // Preset picker (click the preset name).
    Column {
      visible: root.choosingPreset === chainCol.pipe
      width: parent.width
      spacing: Style.space(4)
      Flow {
        width: parent.width
        spacing: Style.space(6)
        Repeater {
          model: root.presetList[chainCol.pipe] || []
          delegate: LoopButton {
            required property var modelData
            label: modelData
            active: modelData === root.presetNames[chainCol.pipe]
            onClicked: root.loadPreset(chainCol.pipe, modelData)
          }
        }
      }
      Txt {
        visible: !!root.dirty[chainCol.pipe]
        text: "Unsaved knob changes (•) are dropped when you switch. Save to preset first to keep them."
        color: root.dim
        font.pixelSize: Style.font.caption
      }
    }

    Flickable {
      width: parent.width
      height: chainRow.height
      contentWidth: chainRow.width
      clip: true
      boundsBehavior: Flickable.StopAtBounds
      Row {
        id: chainRow
        spacing: Style.space(4)
        Txt { text: chainCol.from; color: root.dim; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
        Repeater {
          id: pedals
          model: root.chains[chainCol.pipe]
          delegate: Row {
            id: slotRow
            required property var modelData
            required property int index
            spacing: Style.space(4)
            z: slotPedal.dragging ? 10 : 0
            Arrow { pipe: chainCol.pipe; gap: slotRow.index }
            Pedal {
              id: slotPedal
              modelData: slotRow.modelData
              index: slotRow.index
              count: pedals.count
              slot: slotRow.width + chainRow.spacing
            }
          }
        }
        Arrow { pipe: chainCol.pipe; gap: pedals.count }
        // Add a block at the end of the chain.
        Rectangle {
          width: Style.space(28); height: Style.space(56)
          radius: Style.cornerRadius
          color: root.adding ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : "transparent"
          border.width: 1
          border.color: root.adding ? root.accent : root.dim
          visible: !!root.presetNames[chainCol.pipe]
          opacity: root.busy ? 0.4 : 1
          Txt { anchors.centerIn: parent; text: "+"; font.bold: true; color: root.adding ? root.accent : root.dim }
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: if (!root.busy) { root.choosingPreset = ""; root.adding = !root.adding }
          }
        }
        Txt { text: "→  " + chainCol.to; color: root.dim; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
      }
    }

    // Block picker for the + tile.
    Flow {
      visible: root.adding
      width: parent.width
      spacing: Style.space(6)
      topPadding: Style.space(4)
      Repeater {
        model: Object.keys(root.blockTypes)
        delegate: LoopButton {
          required property var modelData
          label: root.blockTypes[modelData].name
          onClicked: root.addBlock(chainCol.pipe, modelData)
        }
      }
    }
  }

  // Response graph: the live spectrum of the chain's output (filled), with the
  // curve of its active EQ bands and low cut on top (accent line, ±gDb).
  component ResponseGraph: Item {
    id: rg
    readonly property var spec: root.spectrum
    readonly property var curve: root.eqCurve
    onSpecChanged: cv.requestPaint()
    onCurveChanged: cv.requestPaint()
    function xOf(f) { return width * Math.log(f / root.gLo) / Math.log(root.gHi / root.gLo) }
    function css(c, a) { return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + "," + Math.round(c.b * 255) + "," + a + ")" }

    Rectangle {
      anchors.fill: parent
      radius: Style.cornerRadius
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
      border.width: 1
      border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
    }

    Canvas {
      id: cv
      anchors.fill: parent
      anchors.margins: 1
      onWidthChanged: requestPaint()
      onHeightChanged: requestPaint()
      onPaint: {
        var ctx = getContext("2d"), w = width, h = height, i
        ctx.reset()
        // Grid: 100 Hz, 1 kHz, 10 kHz and the 0 dB line of the EQ curve.
        ctx.strokeStyle = rg.css(root.foreground, 0.10)
        ctx.lineWidth = 1
        ctx.beginPath()
        var grid = [100, 1000, 10000]
        for (i = 0; i < grid.length; i++) { var gx = Math.round(rg.xOf(grid[i])) + 0.5; ctx.moveTo(gx, 0); ctx.lineTo(gx, h) }
        for (var dx = 0; dx < w; dx += 6) { ctx.moveTo(dx, Math.round(h / 2) + 0.5); ctx.lineTo(dx + 3, Math.round(h / 2) + 0.5) }
        ctx.stroke()

        // Live spectrum, -80..0 dBFS bottom to top.
        var s = rg.spec
        if (s.length) {
          ctx.beginPath()
          ctx.moveTo(0, h)
          for (i = 0; i < s.length; i++) {
            var t = Math.max(0, Math.min(1, (s[i] + 80) / 80))
            ctx.lineTo(w * (i + 0.5) / s.length, h * (1 - t))
          }
          ctx.lineTo(w, h)
          ctx.closePath()
          ctx.fillStyle = rg.css(root.foreground, 0.16)
          ctx.fill()
        }

        // EQ curve.
        var c = rg.curve.db
        ctx.beginPath()
        for (i = 0; i < c.length; i++) {
          var y = h / 2 - Math.max(-1, Math.min(1, c[i] / root.gDb)) * (h / 2 - 2)
          if (i === 0) ctx.moveTo(0, y); else ctx.lineTo(w * i / (c.length - 1), y)
        }
        ctx.strokeStyle = rg.curve.active ? rg.css(root.accent, 0.95) : rg.css(root.foreground, 0.25)
        ctx.lineWidth = 2
        ctx.stroke()
      }
    }

    Repeater {
      model: [{ f: 100, t: "100" }, { f: 1000, t: "1k" }, { f: 10000, t: "10k" }]
      delegate: Txt {
        required property var modelData
        x: rg.xOf(modelData.f) + Style.space(3)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Style.space(1)
        text: modelData.t
        color: root.dim
        opacity: 0.7
        font.pixelSize: Style.font.caption * 0.8
      }
    }
    // Top left: what the looper is doing. Top right: what's drawn.
    Txt {
      anchors.left: parent.left; anchors.top: parent.top
      anchors.margins: Style.space(4)
      visible: root.selPipe === "input" && root.loopState !== "idle"
      text: root.loopState === "rec" ? "● REC  " + root.loopSecs.toFixed(1) + " / 15 s" : "LOOP · mic muted"
      color: root.loopState === "rec" ? Commons.Color.urgent : root.accent
      font.pixelSize: Style.font.caption * 0.85
      font.bold: true
    }
    Txt {
      anchors.right: parent.right; anchors.top: parent.top
      anchors.margins: Style.space(4)
      text: rg.curve.active ? "EQ" : "FLAT"
      color: rg.curve.active ? root.accent : root.dim
      opacity: 0.8
      font.pixelSize: Style.font.caption * 0.8
      font.bold: true
    }
  }

  // Vertical input meter, -60..0 dBFS. Shaded band = speech target (-12..-6 dB),
  // red top = near clipping. The thin line holds the recent peak.
  component MicMeter: Item {
    id: meter
    width: Style.space(30)
    function t(db) { return Math.max(0, Math.min(1, (db + 60) / 60)) }
    readonly property real barH: height - dbLabel.height - Style.space(2)

    Rectangle {
      id: track
      width: Style.space(8); height: meter.barH
      anchors.horizontalCenter: parent.horizontalCenter
      color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.12)
      radius: 2
      opacity: root.micMuted ? 0.35 : 1

      // Target band
      Rectangle {
        width: parent.width; x: 0
        y: parent.height * (1 - meter.t(-6))
        height: parent.height * (meter.t(-6) - meter.t(-12))
        color: Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.22)
      }
      // Clip zone
      Rectangle {
        width: parent.width; y: 0
        height: parent.height * (1 - meter.t(-3))
        color: Qt.rgba(Commons.Color.urgent.r, Commons.Color.urgent.g, Commons.Color.urgent.b, 0.25)
        radius: 2
      }
      // Level
      Rectangle {
        width: parent.width; radius: 2
        anchors.bottom: parent.bottom
        height: parent.height * meter.t(root.micDb)
        color: root.micDb > -3 ? Commons.Color.urgent : root.accent
        Behavior on height { NumberAnimation { duration: 60 } }
      }
      // Peak hold
      Rectangle {
        visible: root.micHoldDb > -60
        width: parent.width; height: 2
        y: parent.height * (1 - meter.t(root.micHoldDb)) - 1
        color: root.micHoldDb > -3 ? Commons.Color.urgent : root.foreground
      }
    }
    // Tick labels for the target band
    Txt {
      anchors.right: track.left; anchors.rightMargin: 2
      y: track.height * (1 - meter.t(-12)) - height / 2
      text: "-12"; color: root.dim; font.pixelSize: Style.font.caption * 0.8
    }
    Txt {
      id: dbLabel
      anchors.top: track.bottom; anchors.topMargin: Style.space(2)
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.micHoldDb > -60 ? Math.round(root.micHoldDb) + " dB" : "– dB"
      color: root.micHoldDb > -3 ? Commons.Color.urgent : root.dim
      font.pixelSize: Style.font.caption
    }
  }

  // Adjustment wheel: drag up/down or scroll; Shift for fine; double-click resets.
  // A Mixer tile: a pedal-like frame with a mute dot, a knob and the app's name.
  // The selected tile has the accent frame; the app playing media is in accent.
  component MixKnob: Rectangle {
    id: mk
    property int tile: 0
    property string label
    property bool active: false
    property bool ready: true
    property real level: 0
    property bool muted: false
    property int maxPct: 150
    signal setTo(real v)
    signal reset()
    readonly property bool isSelected: root.mixSel === tile
    width: Style.space(84)
    height: mkCol.implicitHeight + Style.space(12)
    radius: Style.cornerRadius
    color: isSelected ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : "transparent"
    border.width: isSelected ? 2 : 1
    border.color: isSelected ? root.accent : root.dim
    opacity: ready ? 1 : 0.4

    // Clicks on the frame select it; right-click mutes.
    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: function(m) {
        root.mixSel = mk.tile
        if (m.button === Qt.RightButton && mk.ready) root.mixToggleMute(mk.tile)
      }
    }
    Column {
      id: mkCol
      anchors.top: parent.top
      anchors.topMargin: Style.space(6)
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: Style.space(2)
      Rectangle {
        width: Style.space(8); height: width; radius: width / 2
        anchors.horizontalCenter: parent.horizontalCenter
        color: mk.muted ? Commons.Color.urgent : root.accent
        MouseArea {
          anchors.fill: parent
          anchors.margins: -Style.space(6)
          cursorShape: Qt.PointingHandCursor
          onClicked: { root.mixSel = mk.tile; if (mk.ready) root.mixToggleMute(mk.tile) }
        }
      }
      Knob {
        modelData: ({ key: "", label: "", min: 0, max: mk.maxPct, step: 1, unit: "%" })
        external: true
        externalValue: Math.round(mk.level * 100)
        readoutText: mk.muted ? "Muted" : Math.round(mk.level * 100) + "%"
        opacity: mk.muted ? 0.5 : 1
        enabled: mk.ready
        onSetTo: function(v) { root.mixSel = mk.tile; mk.setTo(v) }
        onReset: { root.mixSel = mk.tile; mk.reset() }
        onRightClicked: { root.mixSel = mk.tile; root.mixToggleMute(mk.tile) }
      }
      Txt {
        width: mk.width - Style.space(8)
        horizontalAlignment: Text.AlignHCenter
        text: mk.label
        color: mk.active ? root.accent : root.foreground
        font.bold: mk.active
        font.pixelSize: Style.font.caption
      }
    }
  }

  component Knob: Item {
    id: knob
    required property var modelData
    readonly property var p: modelData
    // external: the value lives outside EasyEffects (e.g. system volume).
    // The knob shows externalValue and emits setTo / reset instead of root.set.
    property bool external: false
    property real externalValue: 0
    property string readoutText: ""
    signal setTo(real v)
    signal reset()
    signal rightClicked()
    readonly property real value: external ? externalValue : (root.values[p.key] !== undefined ? root.values[p.key] : p.min)

    width: Style.space(72)
    height: dial.height + label.height + readout.height + Style.space(4)

    function norm(v) {
      v = Math.max(p.min, Math.min(p.max, v))
      return p.log ? Math.log(Math.max(v, 1e-6) / p.min) / Math.log(p.max / p.min) : (v - p.min) / (p.max - p.min)
    }
    function denorm(t) {
      t = Math.max(0, Math.min(1, t))
      var v = p.log ? p.min * Math.pow(p.max / p.min, t) : p.min + t * (p.max - p.min)
      return Math.max(p.min, Math.min(p.max, Math.round(v / p.step) * p.step))
    }
    function apply(v) { if (external) setTo(v); else root.set(p.key, v) }
    function moveTo(t) { apply(denorm(t)) }

    onValueChanged: dial.requestPaint()

    Canvas {
      id: dial
      width: Style.space(48); height: width
      anchors.horizontalCenter: parent.horizontalCenter
      onPaint: {
        var ctx = getContext("2d")
        ctx.reset()
        var c = width / 2, r = c - 4, a0 = 0.75 * Math.PI, sweep = 1.5 * Math.PI
        var a = a0 + sweep * knob.norm(knob.value)
        ctx.lineWidth = 4
        ctx.lineCap = "round"
        ctx.strokeStyle = root.dim
        ctx.beginPath(); ctx.arc(c, c, r, a0, a0 + sweep); ctx.stroke()
        ctx.strokeStyle = root.accent
        ctx.beginPath(); ctx.arc(c, c, r, a0, a); ctx.stroke()
        ctx.lineWidth = 2
        ctx.strokeStyle = root.foreground
        ctx.beginPath(); ctx.moveTo(c, c); ctx.lineTo(c + (r - 6) * Math.cos(a), c + (r - 6) * Math.sin(a)); ctx.stroke()
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.SizeVerCursor
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        property real startY: 0
        property real startT: 0
        onPressed: function(m) { startY = m.y; startT = knob.norm(knob.value) }
        onClicked: function(m) { if (m.button === Qt.RightButton) knob.rightClicked() }
        onPositionChanged: function(m) {
          if (!(m.buttons & Qt.LeftButton)) return
          var span = (m.modifiers & Qt.ShiftModifier) ? 600 : 150
          knob.moveTo(startT + (startY - m.y) / span)
        }
        onDoubleClicked: function(m) {
          if (m.button !== Qt.LeftButton) return
          if (knob.external) knob.reset()
          else if (root.defaults[knob.p.key] !== undefined) root.set(knob.p.key, root.defaults[knob.p.key])
        }
        onWheel: function(w) {
          var stepT = (w.modifiers & Qt.ShiftModifier) ? 0.002 : 0.01
          var t = knob.norm(knob.value) + (w.angleDelta.y > 0 ? stepT : -stepT)
          var next = knob.denorm(t)
          // Make sure a notch always moves at least one step.
          if (next === knob.value) next = Math.max(knob.p.min, Math.min(knob.p.max, knob.value + (w.angleDelta.y > 0 ? knob.p.step : -knob.p.step)))
          knob.apply(next)
        }
      }
    }

    Txt {
      id: readout
      anchors.top: dial.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      text: knob.readoutText || root.fmt(knob.value, knob.p)
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Txt {
      id: label
      anchors.top: readout.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      text: knob.p.label
      height: text ? implicitHeight : 0
      color: root.dim
      font.pixelSize: Style.font.caption
    }
  }

  // ---- Panel -------------------------------------------------------------------

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: panel.loadedContent
    contentWidth: panel.fittedContentWidth(Style.space(520))
    contentHeight: panel.fittedContentHeight(panel.loadedContentHeight, Style.space(640))

    content: PanelKeyCatcher {
      implicitHeight: column.implicitHeight
      anchors.fill: parent
      onCloseRequested: root.close()
      onMoveRequested: function(dx, dy) {
        if (dx !== 0 && root.selPipe === "mixer") root.mixStep(dx)
        else if (dx !== 0) root.step(dx)
        else if (dy !== 0) root.cycleTab(dy)
      }
      onActivateRequested: {
        if (root.selPipe === "mixer") root.mixToggleMute(root.mixSel)
        else if (root.block) root.toggleBypass(root.block)
      }
      onTabRequested: function(direction) { root.cycleTab(direction) }
      // Mixer: + and - nudge the selected knob by 5%, m mutes it.
      onTextKey: function(t) {
        // d opens the device picker of the Input or Output tab.
        if ((t === "d" || t === "D") && root.selPipe !== "mixer" && !root.switchingDevice) {
          root.adding = false; root.choosingPreset = ""
          root.choosingDevice = root.choosingDevice === root.selPipe ? "" : root.selPipe
          return
        }
        if (root.selPipe !== "mixer") return
        if (t === "+" || t === "=") root.mixNudge(root.mixSel, 0.05)
        else if (t === "-" || t === "_") root.mixNudge(root.mixSel, -0.05)
        else if (t === "m" || t === "M") root.mixToggleMute(root.mixSel)
      }

      Column {
        id: column
        width: parent.width
        spacing: Style.space(12)

        Item {
          width: parent.width
          height: title.implicitHeight
          Txt {
            id: title
            anchors.left: parent.left
            text: "Signal Chain"
            font.bold: true
          }
          // Only shown if EasyEffects' own global bypass (mic and speakers) is on.
          Txt {
            visible: root.globalBypass
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            text: "EasyEffects bypassed  ·  turn on"
            color: Commons.Color.urgent
            font.pixelSize: Style.font.caption
            font.bold: true
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: root.setGlobalBypass(false)
            }
          }
          Txt {
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            text: "Open EasyEffects"
            color: root.dim
            font.pixelSize: Style.font.caption
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: { root.bar.run("easyeffects"); root.close() }
            }
          }
        }

        Txt {
          visible: root.error !== ""
          width: parent.width
          text: root.error
          color: Commons.Color.urgent
        }

        // Tabs: one signal chain each. Input: MIC → pedals → OUT, Output: APPS → pedals → SPKR.
        // On the right, the device the shown chain records from or plays to.
        Item {
          width: parent.width
          height: tabs.implicitHeight
          ButtonGroup {
            id: tabs
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            options: [{ value: "input", label: "Input" }, { value: "output", label: "Output" }, { value: "mixer", label: "Mixer" }]
            value: root.selPipe
            foreground: root.foreground
            accent: root.accent
            fontFamily: root.fontFamily
            fontSize: Style.font.caption
            focusable: false
            onChanged: function(v) { root.choosingDevice = ""; root.showTab(v) }
          }
          Txt {
            visible: root.selPipe !== "mixer"
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, parent.width - tabs.width - Style.space(16))
            horizontalAlignment: Text.AlignRight
            text: (root.selPipe === "input" ? "  " : "  ") + root.deviceLabel(root.selPipe) + "  ▾"
            color: root.choosingDevice === root.selPipe || deviceArea.containsMouse ? root.foreground : root.dim
            font.pixelSize: Style.font.caption
            opacity: root.switchingDevice ? 0.4 : 1
            MouseArea {
              id: deviceArea
              anchors.fill: parent
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: if (!root.switchingDevice) {
                root.adding = false; root.choosingPreset = ""
                root.choosingDevice = root.choosingDevice === root.selPipe ? "" : root.selPipe
              }
            }
          }
        }

        // Device picker (click the device name).
        Column {
          visible: root.choosingDevice === root.selPipe
          width: parent.width
          spacing: Style.space(4)
          Txt {
            text: root.selPipe === "input" ? "Apps record from (system input)" : "Apps play to (system output)"
            color: root.dim
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          Flow {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.choosingDevice ? root.systemDevicesFor(root.choosingDevice) : []
              delegate: LoopButton {
                required property var modelData
                label: modelData.label
                active: modelData.name === root.systemDefault(root.selPipe)
                onClicked: root.setSystemDefault(root.selPipe, modelData)
              }
            }
          }
          Txt {
            topPadding: Style.space(6)
            text: root.selPipe === "input" ? "Chain records from (EasyEffects)" : "Chain plays to (EasyEffects)"
            color: root.dim
            font.pixelSize: Style.font.caption
            font.bold: true
          }
          Flow {
            width: parent.width
            spacing: Style.space(6)
            Repeater {
              model: root.choosingDevice ? root.devicesFor(root.choosingDevice) : []
              delegate: LoopButton {
                required property var modelData
                label: modelData.label
                active: modelData.name === root.deviceName(root.selPipe)
                onClicked: root.switchDevice(root.selPipe, modelData.name)
              }
            }
          }
          Txt {
            width: parent.width
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: "Picking a system device is instant. Switching the chain's device restarts EasyEffects: about a second of silence on both chains."
                + (root.dirty.input || root.dirty.output ? " Unsaved knob changes (•) are dropped." : "")
            color: root.dim
            font.pixelSize: Style.font.caption
          }
        }

        ChainRow { visible: root.selPipe === "input"; pipe: "input"; label: "Input"; from: "MIC"; to: "OUT" }
        ChainRow { visible: root.selPipe === "output"; pipe: "output"; label: "Output"; from: "APPS"; to: "SPKR" }

        // Mixer tab: the master volume, then one knob per app playing sound.
        Flow {
          visible: root.selPipe === "mixer"
          width: parent.width
          spacing: Style.space(6)
          MixKnob {
            tile: 0
            label: "Master"
            ready: root.hasOutput
            level: root.volume
            muted: root.volumeMuted
            maxPct: 100
            onSetTo: function(v) { root.setVolume(v / 100) }
            onReset: root.setVolume(1)
          }
          Repeater {
            model: root.mixRows
            delegate: MixKnob {
              required property var modelData
              required property int index
              readonly property var node: root.streamNode(modelData)
              tile: index + 1
              label: modelData.label
              active: root.streamIsActive(modelData)
              ready: !!node && !!node.audio
              level: ready ? node.audio.volume : 0
              muted: ready && node.audio.muted
              maxPct: 150
              onSetTo: function(v) { if (node && node.audio) node.audio.volume = v / 100 }
              onReset: if (node && node.audio) node.audio.volume = 1
            }
          }
        }
        Txt {
          visible: root.selPipe === "mixer" && root.mixRows.length === 0
          text: "No app is playing sound."
          color: root.dim
          font.pixelSize: Style.font.caption
        }

        PanelSeparator { foreground: root.foreground; visible: root.block !== null }

        Item {
          visible: root.block !== null
          width: parent.width
          height: Math.max(blockTitle.implicitHeight, blockSwitch.implicitHeight)
          Txt {
            id: blockTitle
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: root.block ? (root.blockTypes[root.block.type] ? root.blockTypes[root.block.type].name : root.block.type) : ""
            font.bold: true
          }
          // Trash: first click arms it (turns red), second click removes the block.
          Row {
            readonly property bool confirming: root.block !== null && root.confirmRemove === root.block.pipe + root.block.id
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(8)
            opacity: root.busy ? 0.4 : 1
            Txt {
              visible: parent.confirming
              anchors.verticalCenter: parent.verticalCenter
              text: "Remove?"
              color: Commons.Color.urgent
              font.pixelSize: Style.font.caption
              font.bold: true
            }
            Txt {
              anchors.verticalCenter: parent.verticalCenter
              text: "\uf1f8"
              font.pixelSize: Style.font.caption * 1.9
              color: parent.confirming || trashArea.containsMouse ? Commons.Color.urgent : root.dim
              MouseArea {
                id: trashArea
                anchors.fill: parent
                anchors.margins: -Style.space(4)
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: if (!root.busy && root.block) root.removeBlock(root.block)
              }
            }
          }
          ToggleSwitch {
            id: blockSwitch
            anchors.left: blockTitle.right
            anchors.leftMargin: Style.space(12)
            anchors.verticalCenter: parent.verticalCenter
            checked: root.block ? !root.bypassed(root.block) : false
            foreground: root.foreground
            accent: root.accent
            onToggled: root.toggleBypass(root.block)
          }
        }

        Flow {
          width: parent.width
          spacing: Style.space(8)
          visible: root.block !== null
          Repeater {
            model: root.knobsFor(root.block)
            delegate: Knob {}
          }
        }

        Txt {
          visible: root.block !== null && root.knobsFor(root.block).length === 0
          text: "No knobs for this block here. Use EasyEffects."
          color: root.dim
          font.pixelSize: Style.font.caption
        }

        Item {
          width: parent.width
          height: hint.implicitHeight
          Txt {
            id: hint
            anchors.left: parent.left
            anchors.right: saveLink.left
            anchors.rightMargin: Style.space(12)
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            text: root.selPipe === "mixer" ? "Drag or scroll a knob (Shift: fine), double-click sets 100%. Dot or right-click mutes. ←/→ selects, + and − nudge, Enter mutes."
                : root.switchingDevice ? "Switching device: restarting EasyEffects…"
                : root.busy ? "Updating chain…"
                : "Drag or scroll a knob (Shift: fine), double-click resets. Dot or right-click bypasses. Drag a block to move it, + adds one."
            color: root.dim
            font.pixelSize: Style.font.caption
          }
          Txt {
            id: saveLink
            anchors.right: parent.right
            anchors.top: parent.top
            text: root.savedNote || "Save to preset"
            color: root.savedNote ? root.accent : root.dim
            font.pixelSize: Style.font.caption
            visible: root.selPipe !== "mixer" && !!root.presetNames[root.selPipe]
            MouseArea {
              anchors.fill: parent
              cursorShape: Qt.PointingHandCursor
              onClicked: if (!root.busy) root.savePreset(root.selPipe)
            }
          }
        }

        PanelSeparator { foreground: root.foreground; visible: root.selPipe !== "mixer" }

        // Footer: looper buttons stacked on the left (Input tab), the response
        // graph in the middle, then the mic meter + gain or the master volume.
        Item {
          visible: root.selPipe !== "mixer"
          width: parent.width
          height: Math.max(volKnob.height, loopCol.visible ? loopCol.implicitHeight : 0)
          Column {
            id: loopCol
            visible: root.selPipe === "input"
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            // Both buttons as wide as the widest label they can show.
            readonly property real bw: loopMetrics.width + Style.space(20)
            TextMetrics { id: loopMetrics; font.family: root.fontFamily; font.pixelSize: Style.font.caption; font.bold: true; text: "▶  Loop 15.0 s" }
            LoopButton {
              width: loopCol.bw
              label: root.loopState === "rec" ? "■  " + root.loopSecs.toFixed(1) + " s" : "●  Rec"
              active: root.loopState === "rec"
              tint: Commons.Color.urgent
              onClicked: root.recPressed()
            }
            LoopButton {
              width: loopCol.bw
              label: root.loopState === "play" ? "■  Stop"
                   : root.loopSecs > 0 ? "▶  Loop " + root.loopSecs.toFixed(1) + " s" : "▶  Loop"
              active: root.loopState === "play"
              enabled: root.loopSecs > 0 && root.loopState !== "rec"
              onClicked: root.playPressed()
            }
          }

          ResponseGraph {
            anchors.left: loopCol.visible ? loopCol.right : parent.left
            anchors.leftMargin: loopCol.visible ? Style.space(10) : 0
            anchors.right: micMeter.visible ? micMeter.left : volKnob.left
            anchors.rightMargin: micMeter.visible ? Style.space(18) : Style.space(10)
            anchors.top: parent.top
            anchors.bottom: parent.bottom
          }

          // Input tab: input meter + mic gain (before the chain).
          // Output tab: master volume (the output the volume keys control).
          // Double-click either knob to mute.
          MicMeter {
            id: micMeter
            visible: root.selPipe === "input"
            anchors.right: volKnob.left
            anchors.rightMargin: Style.space(6)
            anchors.top: parent.top
            height: volKnob.height - Style.space(4)
          }

          Knob {
            id: volKnob
            readonly property bool mic: root.selPipe === "input"
            readonly property real level: mic ? root.micGain : root.volume
            readonly property bool muted: mic ? root.micMuted : root.volumeMuted
            readonly property bool ready: mic ? !!root.micSource : !!root.volumeSink
            anchors.right: parent.right
            modelData: ({ key: "", label: mic ? "Mic gain" : "Volume", min: 0, max: 100, step: 1, unit: "%" })
            external: true
            externalValue: Math.round(level * 100)
            readoutText: muted ? "Muted" : Math.round(level * 100) + "%"
            opacity: muted ? 0.5 : (ready ? 1 : 0.4)
            enabled: ready
            onSetTo: function(v) { if (mic) root.setMicGain(v / 100); else root.setVolume(v / 100) }
            onReset: if (mic) root.toggleMicMute(); else root.toggleMute()
          }
        }
      }
    }
  }
}
