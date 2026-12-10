import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Audio FX: the EasyEffects input (mic) and output (speakers) chains as a pedalboard.
// https://github.com/daveHylde/omarchy-audio-fx
// The chain comes from the loaded input preset's plugins_order; values are read
// and set live over EasyEffects' local socket ($XDG_RUNTIME_DIR/EasyEffectsServer),
// one socat connection while the panel is open. Changes land in EasyEffects' own
// state; save them into the preset from the EasyEffects window (right-click the icon).
Panel {
  id: root
  moduleName: "davehylde.audio-fx"
  ipcTarget: "davehylde.audio-fx"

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
    "rnnoise": { name: "Noise removal", short: "NR", params: [] },
    "gate": { name: "Gate", short: "GATE", params: [] },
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

  readonly property var pipes: ["input", "output"]
  property var presetNames: ({ input: "", output: "" })
  property string error: ""
  // pipe -> [{ pipe, id: "compressor#0", type, inst, bands }]
  property var chains: ({ input: [], output: [] })
  property string selPipe: "input"
  property int selected: 0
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
    return c.length ? c[Math.min(selected, c.length - 1)] : null
  }

  function prefix(b) { return b.pipe + ":" + b.type + ":" + b.inst }

  function select(b) {
    // Repeater delegates get copies of the chain entries, so match by id.
    var c = chains[b.pipe] || []
    for (var i = 0; i < c.length; i++)
      if (c[i].id === b.id) { selPipe = b.pipe; selected = i; return }
  }

  // Keyboard: walk input then output pedals as one row.
  function step(dx) {
    if (!flat.length) return
    var i = 0
    for (var j = 0; block && j < flat.length; j++)
      if (flat[j].pipe === block.pipe && flat[j].id === block.id) i = j
    select(flat[(i + dx + flat.length) % flat.length])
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

  function set(key, value) {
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
    if (key === undefined || line.indexOf("error") === 0) return
    var v = values
    v[key] = line === "true" ? true : line === "false" ? false : Number(line)
    values = Object.assign({}, v)
    if (defaults[key] === undefined) defaults[key] = v[key]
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
          var id = cfg.plugins_order[j], idp = id.split("#")
          out[pipe].push({ pipe: pipe, id: id, type: idp[0], inst: idp[1] || "0",
                           bands: (cfg[id] || {})["num-bands"] || 0 })
        }
      } catch (e) {
        error = "Could not read preset " + name
      }
    }
    presetNames = names
    chains = out
    if (!flat.length && !error) error = "EasyEffects is not running"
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
    onExited: if (root.opened && !root.missingSocat) root.error = "EasyEffects is not running"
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

  onOpenedChanged: {
    if (opened) { defaults = {}; error = ""; sock.running = true }
    else { flushPending(); sock.running = false; if (loopState !== "idle") loop("stop") }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: ""
    tooltipText: root.globalBypass ? "Audio FX (bypassed)" : "Audio FX"
    opacity: root.globalBypass ? 0.5 : 1
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.bar.run("easyeffects")
      else root.toggle()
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

  // A pedal in the chain: click selects, the dot (or right-click) bypasses.
  component Pedal: Rectangle {
    id: pedal
    required property var modelData
    readonly property bool isSelected: root.block !== null && root.block.pipe === modelData.pipe && root.block.id === modelData.id
    readonly property bool off: root.globalBypass || root.bypassed(modelData)
    readonly property var info: root.blockTypes[modelData.type]

    width: Style.space(64)
    height: Style.space(56)
    radius: Style.cornerRadius
    color: isSelected ? Qt.rgba(root.accent.r, root.accent.g, root.accent.b, 0.18) : "transparent"
    border.width: isSelected ? 2 : 1
    border.color: isSelected ? root.accent : root.dim
    opacity: off ? 0.45 : 1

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
      text: pedal.info ? pedal.info.short : pedal.modelData.type.toUpperCase().slice(0, 5)
      font.bold: true
      font.pixelSize: Style.font.caption
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      cursorShape: Qt.PointingHandCursor
      onClicked: function(m) {
        var onLed = m.y < led.y + led.height + Style.space(6)
        if (m.button === Qt.RightButton || onLed) root.toggleBypass(pedal.modelData)
        else root.select(pedal.modelData)
      }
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

    Txt {
      text: chainCol.label + (root.presetNames[chainCol.pipe] ? "  ·  " + root.presetNames[chainCol.pipe] : "  ·  no preset")
      color: root.dim
      font.pixelSize: Style.font.caption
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
          model: root.chains[chainCol.pipe]
          delegate: Row {
            required property var modelData
            spacing: Style.space(4)
            Txt { text: "→"; color: root.dim; anchors.verticalCenter: parent.verticalCenter }
            Pedal { modelData: parent.modelData }
          }
        }
        Txt { text: "→  " + chainCol.to; color: root.dim; font.pixelSize: Style.font.caption; anchors.verticalCenter: parent.verticalCenter }
      }
    }
  }

  // Adjustment wheel: drag up/down or scroll; Shift for fine; double-click resets.
  component Knob: Item {
    id: knob
    required property var modelData
    readonly property var p: modelData
    readonly property real value: root.values[p.key] !== undefined ? root.values[p.key] : p.min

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
    function moveTo(t) { root.set(p.key, denorm(t)) }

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
        property real startY: 0
        property real startT: 0
        onPressed: function(m) { startY = m.y; startT = knob.norm(knob.value) }
        onPositionChanged: function(m) {
          var span = (m.modifiers & Qt.ShiftModifier) ? 600 : 150
          knob.moveTo(startT + (startY - m.y) / span)
        }
        onDoubleClicked: if (root.defaults[knob.p.key] !== undefined) root.set(knob.p.key, root.defaults[knob.p.key])
        onWheel: function(w) {
          var stepT = (w.modifiers & Qt.ShiftModifier) ? 0.002 : 0.01
          var t = knob.norm(knob.value) + (w.angleDelta.y > 0 ? stepT : -stepT)
          var next = knob.denorm(t)
          // Make sure a notch always moves at least one step.
          if (next === knob.value) next = Math.max(knob.p.min, Math.min(knob.p.max, knob.value + (w.angleDelta.y > 0 ? knob.p.step : -knob.p.step)))
          root.set(knob.p.key, next)
        }
      }
    }

    Txt {
      id: readout
      anchors.top: dial.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      text: root.fmt(knob.value, knob.p)
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Txt {
      id: label
      anchors.top: readout.bottom
      anchors.horizontalCenter: parent.horizontalCenter
      text: knob.p.label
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
        if (dx !== 0) root.step(dx)
        else if (dy !== 0 && root.chains[root.selPipe === "input" ? "output" : "input"].length)
          root.select(root.chains[root.selPipe === "input" ? "output" : "input"][0])
      }
      onActivateRequested: if (root.block) root.toggleBypass(root.block)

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
            text: "Audio FX"
            font.bold: true
          }
          Row {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(6)
            Txt {
              anchors.verticalCenter: parent.verticalCenter
              text: root.globalBypass ? "BYPASSED" : "Bypass all"
              color: root.globalBypass ? Commons.Color.urgent : root.dim
              font.pixelSize: Style.font.caption
              font.bold: root.globalBypass
            }
            ToggleSwitch {
              anchors.verticalCenter: parent.verticalCenter
              checked: root.globalBypass
              foreground: root.foreground
              accent: Commons.Color.urgent
              onToggled: root.setGlobalBypass(!root.globalBypass)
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

        // Signal chains: MIC → pedals → OUT and APPS → pedals → SPKR
        ChainRow { pipe: "input"; label: "Mic"; from: "MIC"; to: "OUT" }
        ChainRow { pipe: "output"; label: "Speakers"; from: "APPS"; to: "SPKR" }

        PanelSeparator { foreground: root.foreground; visible: root.block !== null }

        Item {
          visible: root.block !== null
          width: parent.width
          height: blockTitle.implicitHeight
          Txt {
            id: blockTitle
            anchors.left: parent.left
            text: root.block ? (root.block.pipe === "input" ? "Mic  ›  " : "Speakers  ›  ") + (root.blockTypes[root.block.type] ? root.blockTypes[root.block.type].name : root.block.type) : ""
            font.bold: true
          }
          ToggleSwitch {
            anchors.right: parent.right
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

        Txt {
          width: parent.width
          wrapMode: Text.WordWrap
          elide: Text.ElideNone
          text: "Drag or scroll a knob (Shift: fine), double-click resets. Dot or right-click bypasses. Save to the preset in EasyEffects."
          color: root.dim
          font.pixelSize: Style.font.caption
        }

        PanelSeparator { foreground: root.foreground }

        // Looper: record a take, hear it looped through the mic chain while you tweak.
        Row {
          width: parent.width
          spacing: Style.space(8)
          LoopButton {
            label: root.loopState === "rec" ? "■  Stop" : "●  Rec"
            active: root.loopState === "rec"
            tint: Commons.Color.urgent
            onClicked: root.recPressed()
          }
          LoopButton {
            label: root.loopState === "play" ? "■  Stop loop" : "▶  Loop"
            active: root.loopState === "play"
            enabled: root.loopSecs > 0 && root.loopState !== "rec"
            onClicked: root.playPressed()
          }
          Txt {
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width - x
            color: root.loopState === "idle" ? root.dim : root.foreground
            font.pixelSize: Style.font.caption
            text: root.loopState === "rec" ? "Recording… " + root.loopSecs.toFixed(1) + " s (max 15)"
                : root.loopState === "play" ? "Looping " + root.loopSecs.toFixed(1) + " s take through the mic chain · mic muted"
                : root.loopSecs > 0 ? "Take: " + root.loopSecs.toFixed(1) + " s" : "Record a take, then loop it while you tweak"
          }
        }
      }
    }
  }
}
