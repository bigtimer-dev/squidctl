import QtQuick
import Quickshell
import Quickshell.Io

Item {
  id: root

  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")).replace(/\/$/, "")
  readonly property string helperPath: pluginDir + "/squidctl_helper.py"
  readonly property string appBin: Quickshell.env("HOME") + "/.local/bin/squidctl"

  property string state: "stopped" // "running" | "starting" | "stopped"
  property bool running: false
  property bool starting: false
  property bool isQwen4: true
  property string model: "qwen4"
  property string modelLabel: "Qwen4 · Standard"
  property int ctxK: 128
  property int port: 8080
  property string apiUrl: "http://127.0.0.1:8080/v1"
  property string activePreset: "qwen4_daily"
  property string activePresetLabel: "Daily Driver"
  property string effort: "high"
  property string speed: "dflash2"
  property bool piLora: false
  property bool loop4hc: false
  property bool vision: true
  property bool uncensor: true
  property bool hasUncensor: false
  property string ssdCache: ""
  property bool hasDflash2: false
  property bool hasLoop4hc: false
  property bool hasPiLora: false
  property bool needsRestart: false
  property bool _localModifiedWhileRunning: false

  property string freeVram: ""
  property string cachedExperts: ""
  property string lastTps: ""
  property int gpuTempC: 0
  property int gpuVramUsedMib: 0
  property int gpuVramTotalMib: 0

  property var modelOptions: []
  property var presetOptions: []
  property var effortOptions: []
  property var speedOptions: []

  property string actionStatus: ""
  property bool copied: false

  // Optimistic power transition state: -1 follows daemon, 0 stopping, 1 starting.
  property int _desiredRunning: -1
  readonly property bool powerOn: _desiredRunning === -1 ? (running || starting) : _desiredRunning === 1
  readonly property bool powerBusy: _desiredRunning !== -1 || powerProcess.running
  readonly property bool showRestartBanner: (running || starting) && (needsRestart || _localModifiedWhileRunning) && !powerBusy

  property int _snapshotSeq: 0
  property int _inFlightSnapshot: 0
  property int _settledAfter: 0
  property bool _refreshAgain: false
  property var _queue: []

  function _same(a, b) { return JSON.stringify(a) === JSON.stringify(b) }

  function flash(msg) {
    actionStatus = msg
    actionStatusTimer.restart()
  }

  function refresh() {
    if (pluginDir === "") return
    if (statusProcess.running) { _refreshAgain = true; return }
    _inFlightSnapshot = ++_snapshotSeq
    statusProcess.running = true
  }

  function _settlePower() {
    if (_desiredRunning === 1 && running) {
      _desiredRunning = -1
      _localModifiedWhileRunning = false
      powerDeadline.stop()
    } else if (_desiredRunning === 0 && !running && !starting) {
      _desiredRunning = -1
      _localModifiedWhileRunning = false
      powerDeadline.stop()
    }
  }

  function applyStatus(raw, snapshot) {
    var parsed
    try { parsed = JSON.parse(raw) } catch (e) { return }
    if (!parsed || !parsed.ok) return

    state = String(parsed.state || "stopped")
    running = parsed.running === true
    starting = parsed.starting === true
    _settlePower()

    var tel = parsed.telemetry || {}
    freeVram = String(tel.freeVram || "")
    cachedExperts = String(tel.cachedExperts || "")
    lastTps = String(tel.lastTps || "")
    gpuTempC = Number(tel.gpuTempC || 0)
    gpuVramUsedMib = Number(tel.gpuVramUsedMib || 0)
    gpuVramTotalMib = Number(tel.gpuVramTotalMib || 0)

    if (changeProcess.running || (snapshot > 0 && snapshot <= _settledAfter)) return

    isQwen4 = parsed.isQwen4 === true
    model = String(parsed.model || "")
    modelLabel = String(parsed.modelLabel || model)
    ctxK = Number(parsed.ctxK || 128)
    port = Number(parsed.port || 8080)
    apiUrl = String(parsed.apiUrl || ("http://127.0.0.1:" + port + "/v1"))
    activePreset = String(parsed.activePreset || "custom")
    activePresetLabel = String(parsed.activePresetLabel || "Custom")
    effort = String(parsed.effort || "high")
    speed = String(parsed.speed || "off")
    piLora = parsed.piLora === true
    loop4hc = parsed.loop4hc === true
    vision = parsed.vision !== false
    uncensor = parsed.uncensor === true
    hasUncensor = parsed.hasUncensor === true
    ssdCache = String(parsed.ssdCache || "")
    needsRestart = parsed.needsRestart === true

    var addons = parsed.addons || {}
    hasDflash2 = addons.hasDflash2 === true
    hasLoop4hc = addons.hasLoop4hc === true
    hasPiLora = addons.hasPiLora === true

    var opts = parsed.options || {}
    if (!_same(modelOptions, opts.model || [])) modelOptions = opts.model || []
    if (!_same(presetOptions, opts.preset || [])) presetOptions = opts.preset || []
    if (!_same(effortOptions, opts.effort || [])) effortOptions = opts.effort || []
    if (!_same(speedOptions, opts.speed || [])) speedOptions = opts.speed || []
  }

  function setPower(on) {
    if (powerBusy) return
    _desiredRunning = on ? 1 : 0
    flash(on ? "Starting server (~15 s)…" : "Stopping server…")
    powerProcess.command = ["python3", helperPath, "--power", on ? "on" : "off"]
    powerProcess.running = true
    powerDeadline.restart()
  }

  function togglePower() {
    setPower(!powerOn)
  }

  function restartServer() {
    if (powerBusy) return
    _desiredRunning = 1
    _localModifiedWhileRunning = false
    flash("Restarting server (~15 s)…")
    powerProcess.command = ["python3", helperPath, "--power", "restart"]
    powerProcess.running = true
    powerDeadline.restart()
  }

  function setSetting(key, value) {
    if (running || starting) _localModifiedWhileRunning = true
    _queue.push({ key: String(key), value: String(value) })
    if (!changeProcess.running) _runNextChange()
  }

  function _runNextChange() {
    if (_queue.length === 0) return
    var next = _queue.shift()
    changeProcess.command = ["python3", helperPath, "--set", next.key, next.value]
    changeProcess.running = true
  }

  function copyApiUrl() {
    Quickshell.execDetached(["wl-copy", "--", apiUrl])
    copied = true
    flash("Copied " + apiUrl)
    copiedTimer.restart()
  }

  function openSquidCtl() {
    Quickshell.execDetached([appBin])
  }

  Timer {
    id: copiedTimer
    interval: 1600
    onTriggered: root.copied = false
  }

  Timer {
    id: actionStatusTimer
    interval: 4000
    onTriggered: root.actionStatus = ""
  }

  Timer {
    id: powerDeadline
    interval: 35000
    onTriggered: {
      root._desiredRunning = -1
      root.refresh()
    }
  }

  // Fast poll while starting/stopping so state updates immediately.
  Timer {
    interval: 1000
    repeat: true
    running: root.powerBusy || root.starting
    onTriggered: root.refresh()
  }

  // Lightweight background poll so the bar icon reflects external start/stop.
  Timer {
    interval: 4000
    repeat: true
    running: !root.powerBusy && !root.starting
    onTriggered: root.refresh()
  }

  Process {
    id: statusProcess
    command: ["python3", root.helperPath, "--status"]
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode === 0) root.applyStatus(statusStdout.text, root._inFlightSnapshot)
      if (root._refreshAgain) { root._refreshAgain = false; root.refresh() }
    }
  }

  Process {
    id: changeProcess
    stdout: StdioCollector {
      id: changeStdout
      waitForEnd: true
    }
    onExited: function(exitCode) {
      root._settledAfter = root._snapshotSeq
      if (exitCode === 0 && changeStdout.text) {
        root.applyStatus(changeStdout.text, 0)
        if (root.running || root.starting) root.flash("Saved — restart to apply")
        else root.flash("Saved")
      }
      if (root._queue.length > 0) root._runNextChange()
      else root.refresh()
    }
  }

  Process {
    id: powerProcess
    stdout: StdioCollector {
      id: powerStdout
      waitForEnd: true
    }
    onExited: function(exitCode) {
      if (exitCode === 0 && powerStdout.text) root.applyStatus(powerStdout.text, 0)
      else if (exitCode !== 0) {
        root._desiredRunning = -1
        powerDeadline.stop()
        root.flash("Server action failed")
      }
      root.refresh()
    }
  }
}
