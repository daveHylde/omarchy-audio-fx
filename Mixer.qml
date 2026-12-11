import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "AudioModel.js" as Model

// Mixer tab: everything Omarchy's stock audio panel (omarchy.audio) does, so the
// Signal Chain icon can replace it in the bar. Ported from Omarchy's
// shell/plugins/panels/audio/Panel.qml (MIT): mute-all switch with the volume
// mood, output volume + system output picker, input volume + level meter +
// system input picker, and per-app volume and mute. Same keyboard model:
// up/down walk the rows, left/right change the focused slider, Enter
// activates (mute or pick), m mutes the focused row.
Item {
  id: root

  property var bar: null
  property bool opened: false
  // The output the volume keys control (resolved by the Signal Chain panel
  // through omarchy-audio-output-sink, so EasyEffects is looked through).
  property var volumeSink: null
  property real maxHeight: Style.space(460)

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
  readonly property color hoverFill: Style.hoverFillFor(foreground, Commons.Color.accent)
  readonly property color selectedFill: Style.selectedFillFor(foreground, Commons.Color.accent)

  implicitHeight: Math.min(panelColumn.implicitHeight, maxHeight)

  readonly property var sink: Pipewire.defaultAudioSink
  readonly property var source: Pipewire.defaultAudioSource
  readonly property var nodes: Pipewire.nodes ? Pipewire.nodes.values : []
  readonly property var mprisPlayers: Mpris.players ? Mpris.players.values : []
  readonly property var mediaService: bar && bar.shell && typeof bar.shell.firstPartyServiceFor === "function"
    ? bar.shell.firstPartyServiceFor("omarchy.media") : null
  readonly property var activeMediaPlayer: mediaService ? mediaService.activePlayer : null

  readonly property var nodeNames: {
    var names = []
    for (var i = 0; i < nodes.length; i++)
      if (nodes[i] && nodes[i].name) names.push(String(nodes[i].name))
    return names
  }
  function platformHides(node) { return !!node && AudioNodes.platformHides(node.name, nodeNames) }

  readonly property var candidateSinks: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isSink || n.isStream || platformHides(n)) continue
      list.push(n)
    }
    return list
  }
  readonly property var candidateSources: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || n.isSink || n.isStream) continue
      if (!Model.isAudioSource(n) && !Model.isUntypedSource(n, sourceAvailability)) continue
      var name = n.name || ""
      if (name === "quickshell" || platformHides(n)) continue
      list.push(n)
    }
    return list
  }
  readonly property var candidateStreams: {
    var list = []
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (!n || !n.isStream || !Model.isPlaybackStream(n)) continue
      if (String(n.name || "").indexOf("omarchy_speaker_tuning") === 0) continue
      if (platformHides(n)) continue
      list.push(n)
    }
    return list
  }

  property var sinkAvailability: ({})
  property var sourceAvailability: ({})
  property var cachedAudioSinks: []
  property var cachedAudioSources: []
  readonly property var rawAudioSinks: Model.availableDevices(candidateSinks, sinkAvailability, sink)
  readonly property var rawAudioSources: Model.availableDevices(candidateSources, sourceAvailability, source)
  onRawAudioSinksChanged: if (rawAudioSinks.length > 0) cachedAudioSinks = rawAudioSinks
  onRawAudioSourcesChanged: if (rawAudioSources.length > 0) cachedAudioSources = rawAudioSources
  readonly property var audioSinks: rawAudioSinks.length > 0 ? rawAudioSinks : cachedAudioSinks
  readonly property var audioSources: rawAudioSources.length > 0 ? rawAudioSources : cachedAudioSources
  readonly property var audioStreams: {
    var list = []
    for (var i = 0; i < candidateStreams.length; i++)
      if (candidateStreams[i].audio) list.push(candidateStreams[i])
    return list
  }

  // Rows hold id + name snapshots, never live PwNodes (a removed node held by a
  // delegate can crash the shell); each row resolves its node through nodeFor().
  property var displayAudioSinks: []
  property var displayAudioSources: []
  property var displayAudioStreams: []
  function nodeFor(row) {
    if (!row) return null
    for (var i = 0; i < nodes.length; i++) {
      var n = nodes[i]
      if (n && n.id === row.id && String(n.name || "") === row.name) return n
    }
    return null
  }
  function refreshDisplayAudioModels() {
    if (!opened) return
    displayAudioSinks = Model.rowSnapshot(audioSinks)
    displayAudioSources = Model.rowSnapshot(audioSources)
    displayAudioStreams = Model.rowSnapshot(audioStreams)
    clampCursor()
  }
  function clearDisplayAudioModels() {
    refreshTimer.stop()
    displayAudioSinks = []
    displayAudioSources = []
    displayAudioStreams = []
  }
  onAudioSinksChanged: if (opened) refreshTimer.restart()
  onAudioSourcesChanged: if (opened) refreshTimer.restart()
  onAudioStreamsChanged: if (opened) refreshTimer.restart()
  Timer { id: refreshTimer; interval: 75; onTriggered: root.refreshDisplayAudioModels() }

  onOpenedChanged: {
    if (opened) {
      refreshDisplayAudioModels()
      focusSection = "output"
      selectedIndex = -1
      cursorActive = false
      flick.contentY = 0
    } else {
      clearDisplayAudioModels()
    }
  }

  PwObjectTracker { objects: root.opened ? root.candidateSinks : [] }
  PwObjectTracker { objects: root.opened ? root.candidateSources : [] }
  PwObjectTracker { objects: root.audioStreams }
  PwObjectTracker { objects: root.volumeSink ? [root.volumeSink] : [] }
  PwObjectTracker { objects: root.source ? [root.source] : [] }

  // ---- Volumes ----------------------------------------------------------------
  readonly property real outputVolume: volumeSink && volumeSink.audio ? volumeSink.audio.volume : 0
  readonly property bool outputMuted: volumeSink && volumeSink.audio ? volumeSink.audio.muted : false
  // A virtual source (EasyEffects' mic) is untyped in Quickshell; its volume and
  // mute go through wpctl (UntypedInput), and it has no level meter.
  readonly property bool inputViaWpctl: UntypedInput.active
  readonly property bool inputLevelKnown: !inputViaWpctl || UntypedInput.known
  readonly property real inputVolume: inputViaWpctl ? UntypedInput.volume : (source && source.audio ? source.audio.volume : 0)
  readonly property bool inputMuted: inputViaWpctl ? UntypedInput.muted : (source && source.audio ? source.audio.muted : false)
  readonly property var inputPeakNode: inputViaWpctl ? null : source
  readonly property bool inputLevelShown: !!inputPeakNode
  readonly property bool hasOutput: !!(volumeSink && volumeSink.audio)
  readonly property bool hasInput: !!(source && source.audio) || (inputViaWpctl && UntypedInput.known)
  readonly property bool anyAudible: (hasOutput && !outputMuted) || (hasInput && !inputMuted)

  PwNodePeakMonitor {
    id: inputPeakMonitor
    node: root.inputPeakNode
    enabled: root.opened && root.visible && !!root.inputPeakNode
  }

  function setOutputVolume(v) { if (hasOutput) volumeSink.audio.volume = Math.max(0, Math.min(1, v)) }
  function setInputVolume(v) {
    if (inputViaWpctl) { UntypedInput.setVolume(v); return }
    if (source && source.audio) source.audio.volume = Math.max(0, Math.min(1, v))
  }
  function toggleOutputMute() { if (hasOutput) volumeSink.audio.muted = !volumeSink.audio.muted }
  function toggleInputMute() {
    if (inputViaWpctl) { if (UntypedInput.known) UntypedInput.setMuted(!UntypedInput.muted) }
    else if (source && source.audio) source.audio.muted = !source.audio.muted
  }
  function toggleAllMuted() {
    var mute = anyAudible
    if (hasOutput) volumeSink.audio.muted = mute
    if (hasInput && inputViaWpctl) UntypedInput.setMuted(mute)
    else if (hasInput) source.audio.muted = mute
  }
  function setDefaultSink(node) {
    if (!node) return
    Pipewire.preferredDefaultAudioSink = node
    if (node.id !== undefined && node.name)
      Quickshell.execDetached(["omarchy-audio-output-set-default", String(node.id), String(node.name)])
  }
  function setDefaultSource(node) {
    if (!node) return
    if (node.audio) Pipewire.preferredDefaultAudioSource = node
    if (node.id !== undefined && node.name)
      Quickshell.execDetached(["omarchy-audio-input-set-default", String(node.id), String(node.name)])
  }
  function outputIcon() {
    if (!sink || !sink.audio) return ""
    if (Model.isHeadphones(sink)) return "\u{F02CB}"
    if (outputMuted) return ""
    if (outputVolume >= 0.67) return ""
    if (outputVolume >= 0.34) return ""
    if (outputVolume > 0) return ""
    return ""
  }
  function streamLabel(node) { return Model.streamLabel(node, mprisPlayers, audioStreams, Commons.I18n.t) }

  Process {
    id: sinkAvailabilityProc
    command: ["omarchy-audio-sink-availability"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.sinkAvailability = Model.parseSinkAvailability(text) }
  }
  Process {
    id: sourceAvailabilityProc
    command: ["omarchy-audio-sink-availability", "sources"]
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.sourceAvailability = Model.parseSinkAvailability(text) }
  }
  Timer {
    interval: 5000
    running: root.opened && root.visible
    repeat: true
    triggeredOnStart: true
    onTriggered: {
      if (!sinkAvailabilityProc.running) sinkAvailabilityProc.running = true
      if (!sourceAvailabilityProc.running) sourceAvailabilityProc.running = true
    }
  }

  // ---- Keyboard cursor (same model as the stock panel) -------------------------
  // Sections: "header" (mute-all switch), "output", "input", "streams".
  // selectedIndex -1 is a section's slider row, 0.. its device/stream rows.
  property string focusSection: "output"
  property int selectedIndex: -1
  property bool cursorActive: false

  function sectionCount(s) {
    return s === "output" ? displayAudioSinks.length : s === "input" ? displayAudioSources.length
      : s === "streams" ? displayAudioStreams.length : 0
  }
  function sectionHasSlider(s) { return s === "output" || (s === "input" && !!source) }
  readonly property var visibleSections: {
    var l = ["output"]
    if (displayAudioSources.length > 0 || !!source) l.push("input")
    if (displayAudioStreams.length > 0) l.push("streams")
    return l
  }
  function clampCursor() {
    if (focusSection === "header") return
    var sections = visibleSections
    if (sections.indexOf(focusSection) < 0) {
      focusSection = sections[0]
      selectedIndex = sectionHasSlider(focusSection) ? -1 : 0
      return
    }
    var floor = sectionHasSlider(focusSection) ? -1 : 0
    var count = sectionCount(focusSection)
    if (selectedIndex > count - 1) selectedIndex = Math.max(floor, count - 1)
    if (selectedIndex < floor) selectedIndex = floor
  }
  // Returns false when moving up from the top row, so the panel can move focus
  // back to its tabs.
  function moveCursor(delta) {
    if (!cursorActive) { cursorActive = true; focusSection = delta < 0 ? "header" : "output"; selectedIndex = -1; return true }
    var sections = visibleSections
    if (focusSection === "header") {
      if (delta > 0) { focusSection = sections[0]; selectedIndex = sectionHasSlider(sections[0]) ? -1 : 0; return true }
      cursorActive = false
      return false
    }
    var sIdx = sections.indexOf(focusSection)
    var max = sectionCount(focusSection) - 1
    var floor = sectionHasSlider(focusSection) ? -1 : 0
    if (delta > 0) {
      if (selectedIndex < max) selectedIndex++
      else if (sIdx < sections.length - 1) {
        focusSection = sections[sIdx + 1]
        selectedIndex = sectionHasSlider(focusSection) ? -1 : 0
      }
    } else {
      if (selectedIndex > floor) selectedIndex--
      else if (sIdx > 0) {
        focusSection = sections[sIdx - 1]
        var prevMax = sectionCount(focusSection) - 1
        selectedIndex = prevMax >= 0 ? prevMax : (sectionHasSlider(focusSection) ? -1 : 0)
      } else focusSection = "header"
    }
    return true
  }
  function adjustVolume(delta) {
    if (!cursorActive) return
    if (focusSection === "output" && selectedIndex === -1) setOutputVolume(outputVolume + delta)
    else if (focusSection === "input" && selectedIndex === -1) setInputVolume(inputVolume + delta)
    else if (focusSection === "streams" && selectedIndex >= 0) {
      var s = nodeFor(displayAudioStreams[selectedIndex])
      if (s && s.audio) s.audio.volume = Math.max(0, Math.min(1.5, s.audio.volume + delta))
    }
  }
  function activateCursor() {
    if (!cursorActive) return
    if (focusSection === "header") { toggleAllMuted(); return }
    if (focusSection === "output") {
      if (selectedIndex === -1) toggleOutputMute(); else setDefaultSink(nodeFor(displayAudioSinks[selectedIndex]))
      return
    }
    if (focusSection === "input") {
      if (selectedIndex === -1) toggleInputMute(); else setDefaultSource(nodeFor(displayAudioSources[selectedIndex]))
      return
    }
    if (focusSection === "streams" && selectedIndex >= 0) {
      var st = nodeFor(displayAudioStreams[selectedIndex])
      if (st && st.audio) st.audio.muted = !st.audio.muted
    }
  }
  function muteCursor() {
    if (!cursorActive) return
    if (focusSection === "streams" && selectedIndex >= 0) {
      var s = nodeFor(displayAudioStreams[selectedIndex])
      if (s && s.audio) s.audio.muted = !s.audio.muted
    } else if (focusSection === "input") toggleInputMute()
    else toggleOutputMute()
  }
  function hoverCursor(section, index) { cursorActive = true; focusSection = section; selectedIndex = index }
  function ensureVisible(item) {
    if (!item) return
    var maxY = Math.max(0, flick.contentHeight - flick.height)
    if (maxY <= 0) return
    var top = item.mapToItem(flick.contentItem, 0, 0).y
    var bottom = top + item.height
    var m = 6
    if (top < flick.contentY + m) flick.contentY = Math.max(0, top - m)
    else if (bottom > flick.contentY + flick.height - m) flick.contentY = Math.min(maxY, bottom + m - flick.height)
  }

  // ---- UI ---------------------------------------------------------------------
  component Plain: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.body
    elide: Text.ElideRight
  }

  Flickable {
    id: flick
    anchors.fill: parent
    clip: true
    contentWidth: width
    contentHeight: panelColumn.implicitHeight
    interactive: contentHeight > height
    boundsBehavior: Flickable.StopAtBounds
    ScrollBar.vertical: ScrollBar { policy: flick.contentHeight > flick.height ? ScrollBar.AsNeeded : ScrollBar.AlwaysOff }

    Column {
      id: panelColumn
      width: flick.width
      spacing: Style.space(12)

      // Hero: speaker · volume mood · mute-all switch.
      Item {
        width: parent.width
        implicitHeight: Math.max(heroIcon.implicitHeight, heroLabels.implicitHeight, powerSwitch.implicitHeight)
        Plain {
          id: heroIcon
          text: root.outputIcon()
          font.pixelSize: Style.font.display
          opacity: root.outputMuted ? 0.5 : 1
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
        }
        Column {
          id: heroLabels
          anchors.left: heroIcon.right
          anchors.leftMargin: Style.heroTitleInset(heroIcon.width)
          anchors.right: powerSwitch.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)
          Plain { width: parent.width; text: "Audio"; font.bold: true }
          Plain {
            width: parent.width
            text: Model.outputVolumeName(outputSlider.dragging ? outputSlider.liveValue : root.outputVolume, root.outputMuted, Commons.I18n.t).toUpperCase()
            color: Qt.darker(root.foreground, 1.4)
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1.2
          }
        }
        ToggleSwitch {
          id: powerSwitch
          checked: root.anyAudible
          hasCursor: root.cursorActive && root.focusSection === "header"
          foreground: root.foreground
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          onHovered: function(on) { if (on) root.hoverCursor("header", -1) }
          onToggled: root.toggleAllMuted()
          PanelToolTip {
            visible: powerSwitch.containsMouse
            text: root.anyAudible ? "Mute all" : "Unmute all"
            fontFamily: root.fontFamily
          }
        }
      }

      // Output: volume + system output device.
      PanelSeparator { foreground: root.foreground }
      Column {
        width: parent.width
        spacing: Style.space(6)
        Item {
          width: parent.width
          implicitHeight: Math.max(outHeader.implicitHeight, outPct.implicitHeight)
          PanelSectionHeader { id: outHeader; text: "Output"; foreground: root.foreground; fontFamily: root.fontFamily; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter }
          Plain {
            id: outPct
            text: Math.round((outputSlider.dragging ? outputSlider.liveValue : root.outputVolume) * 100) + "%"
            color: Qt.darker(root.foreground, 1.4)
            font.pixelSize: Style.font.caption
            font.bold: true
            opacity: root.outputMuted ? 0.5 : 1
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        CursorSurface {
          id: outputSliderRow
          width: parent.width
          height: outputSlider.implicitHeight + Style.spacing.controlGap
          hasCursor: root.cursorActive && root.focusSection === "output" && root.selectedIndex === -1
          onHasCursorChanged: if (hasCursor) root.ensureVisible(outputSliderRow)
          foreground: root.foreground
          outline: true
          PanelSlider {
            id: outputSlider
            bar: root.bar
            anchors.fill: parent
            anchors.leftMargin: Style.space(6)
            anchors.rightMargin: Style.space(6)
            minimum: 0; maximum: 1; step: 0.05
            value: root.outputVolume
            opacity: root.outputMuted ? 0.5 : 1
            enabled: root.hasOutput
            onMoved: function(v) { root.setOutputVolume(v) }
            onRightClicked: root.toggleOutputMute()
          }
          HoverHandler { onHoveredChanged: if (hovered) root.hoverCursor("output", -1) }
        }
        Repeater {
          model: root.displayAudioSinks
          DeviceRow {
            required property var modelData
            required property int index
            width: panelColumn.width
            node: root.nodeFor(modelData)
            rowIndex: index
            section: "output"
          }
        }
      }

      // Input: volume + level + system input device.
      PanelSeparator { visible: root.displayAudioSources.length > 0 || !!root.source; foreground: root.foreground }
      Column {
        width: parent.width
        spacing: Style.space(6)
        visible: root.displayAudioSources.length > 0 || !!root.source
        Item {
          width: parent.width
          implicitHeight: Math.max(inHeader.implicitHeight, inPct.implicitHeight)
          PanelSectionHeader { id: inHeader; text: "Input"; foreground: root.foreground; fontFamily: root.fontFamily; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter }
          Plain {
            id: inPct
            text: root.inputLevelKnown ? Math.round((inputSlider.dragging ? inputSlider.liveValue : root.inputVolume) * 100) + "%" : "–"
            color: Qt.darker(root.foreground, 1.4)
            font.pixelSize: Style.font.caption
            font.bold: true
            opacity: root.inputMuted ? 0.5 : 1
            anchors.right: parent.right
            anchors.rightMargin: Style.space(6)
            anchors.verticalCenter: parent.verticalCenter
          }
        }
        CursorSurface {
          id: inputSliderRow
          visible: !!root.source
          width: parent.width
          height: inputControls.implicitHeight + Style.spacing.controlGap
          hasCursor: root.cursorActive && root.focusSection === "input" && root.selectedIndex === -1
          onHasCursorChanged: if (hasCursor) root.ensureVisible(inputSliderRow)
          foreground: root.foreground
          outline: true
          Column {
            id: inputControls
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.leftMargin: Style.space(6)
            anchors.rightMargin: Style.space(6)
            anchors.topMargin: root.inputLevelShown ? 0 : Style.spacing.controlGap / 2
            spacing: Style.space(5)
            PanelSlider {
              id: inputSlider
              bar: root.bar
              width: parent.width
              minimum: 0; maximum: 1; step: 0.05
              value: root.inputVolume
              opacity: root.inputMuted ? 0.5 : 1
              enabled: !!root.source
              onMoved: function(v) { root.setInputVolume(v) }
              onRightClicked: root.toggleInputMute()
            }
            Rectangle {
              visible: root.inputLevelShown
              x: inputSlider.knobSize / 2
              width: parent.width - inputSlider.knobSize
              height: Math.max(Style.space(5), Style.spacing.xs)
              color: Util.alpha(root.foreground, 0.18)
              opacity: root.inputMuted ? 0.35 : 1
              Rectangle {
                height: parent.height
                width: parent.width * Math.max(0, Math.min(1, inputPeakMonitor.peak))
                color: root.foreground
                Behavior on width { NumberAnimation { duration: Style.duration(70) } }
              }
            }
          }
          HoverHandler { onHoveredChanged: if (hovered) root.hoverCursor("input", -1) }
        }
        Repeater {
          model: root.displayAudioSources
          DeviceRow {
            required property var modelData
            required property int index
            width: panelColumn.width
            node: root.nodeFor(modelData)
            rowIndex: index
            section: "input"
          }
        }
      }

      // Apps: per-stream volume (to 150%) and mute.
      PanelSeparator { visible: root.displayAudioStreams.length > 0; foreground: root.foreground }
      Column {
        width: parent.width
        spacing: Style.space(10)
        visible: root.displayAudioStreams.length > 0
        PanelSectionHeader { text: "Apps"; foreground: root.foreground; fontFamily: root.fontFamily }
        Repeater {
          model: root.displayAudioStreams
          StreamRow {
            required property var modelData
            required property int index
            width: panelColumn.width
            node: root.nodeFor(modelData)
            rowIndex: index
          }
        }
      }
    }
  }

  // A system output or input device; click makes it the default.
  component DeviceRow: CursorSurface {
    id: deviceRow
    required property var node
    required property int rowIndex
    property string section: "output"
    readonly property var current_: section === "output" ? root.sink : root.source
    readonly property bool isActive: !!current_ && !!node && current_.id === node.id
    hasCursor: root.cursorActive && root.focusSection === section && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureVisible(deviceRow)
    current: isActive
    foreground: root.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: deviceInner.implicitHeight + Style.spacing.xl
    Row {
      id: deviceInner
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(8)
      Plain {
        text: deviceRow.section === "output" ? Model.sinkGlyph(deviceRow.node) : Model.sourceGlyph(deviceRow.node)
        font.pixelSize: Style.font.title
        width: Style.space(22)
        horizontalAlignment: Text.AlignHCenter
        anchors.verticalCenter: parent.verticalCenter
      }
      Plain {
        text: Model.nodeLabel(deviceRow.node, Commons.I18n.t)
        font.bold: deviceRow.isActive
        width: parent.width - Style.space(30)
        anchors.verticalCenter: parent.verticalCenter
      }
    }
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      cursorShape: Qt.PointingHandCursor
      onContainsMouseChanged: if (containsMouse) root.hoverCursor(deviceRow.section, deviceRow.rowIndex)
      onClicked: deviceRow.section === "output" ? root.setDefaultSink(deviceRow.node) : root.setDefaultSource(deviceRow.node)
    }
  }

  // One app's playback stream: mute button, name, percent, slider.
  component StreamRow: CursorSurface {
    id: streamRow
    required property var node
    required property int rowIndex
    readonly property real streamVolume: node && node.audio ? node.audio.volume : 0
    readonly property bool streamMuted: node && node.audio ? node.audio.muted : false
    readonly property bool isActive: Model.streamRepresentsPlayer(node, root.activeMediaPlayer, root.mprisPlayers, root.audioStreams)
    hasCursor: root.cursorActive && root.focusSection === "streams" && root.selectedIndex === rowIndex
    onHasCursorChanged: if (hasCursor) root.ensureVisible(streamRow)
    current: isActive
    foreground: root.foreground
    fill: root.hoverFill
    currentFill: root.selectedFill
    implicitHeight: streamColumn.implicitHeight + Style.spacing.xl
    Column {
      id: streamColumn
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.verticalCenter: parent.verticalCenter
      anchors.leftMargin: Style.space(6)
      anchors.rightMargin: Style.space(6)
      spacing: Style.space(2)
      Row {
        width: parent.width
        spacing: Style.space(8)
        Plain {
          id: muteIcon
          text: streamRow.streamMuted ? "\u{F075F}" : "\u{F057E}"
          font.pixelSize: Style.font.title
          width: Style.space(22)
          horizontalAlignment: Text.AlignHCenter
          anchors.verticalCenter: parent.verticalCenter
          opacity: streamRow.streamMuted ? 0.5 : 1
          MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onClicked: if (streamRow.node && streamRow.node.audio) streamRow.node.audio.muted = !streamRow.node.audio.muted
          }
        }
        Plain {
          text: root.streamLabel(streamRow.node)
          font.bold: streamRow.isActive
          width: parent.width - muteIcon.width - streamPct.width - Style.space(16)
          anchors.verticalCenter: parent.verticalCenter
        }
        Plain {
          id: streamPct
          text: Math.round(streamRow.streamVolume * 100) + "%"
          color: Qt.darker(root.foreground, 1.5)
          font.pixelSize: Style.font.caption
          font.bold: true
          width: Style.space(36)
          horizontalAlignment: Text.AlignRight
          anchors.verticalCenter: parent.verticalCenter
          opacity: streamRow.streamMuted ? 0.5 : 1
        }
      }
      PanelSlider {
        bar: root.bar
        width: parent.width
        minimum: 0; maximum: 1.5; step: 0.05
        value: streamRow.streamVolume
        opacity: streamRow.streamMuted ? 0.5 : 1
        onMoved: function(v) { if (streamRow.node && streamRow.node.audio) streamRow.node.audio.volume = v }
        onRightClicked: if (streamRow.node && streamRow.node.audio) streamRow.node.audio.muted = !streamRow.node.audio.muted
      }
    }
    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      acceptedButtons: Qt.NoButton
      onContainsMouseChanged: if (containsMouse) root.hoverCursor("streams", streamRow.rowIndex)
    }
  }
}
