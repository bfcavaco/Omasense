import QtQuick
import Quickshell
import Quickshell.Io

// The entry point the shell loads, kept small and stable: it finds the
// version to run and loads its Service.qml, and loads it again in place
// after an update, without the shell reloading any plugin.
//
// The version is the newest of the installed checkout and the release an
// update left in dataDir/releases (see Service.qml). Either way it is
// loaded through a link with a new name: the shell keeps compiled QML by
// path and QML cannot clear that, so a path Qt has not seen is what makes
// it compile the files on disk.
Item {
  id: entry
  visible: false

  // Set by the shell, handed on to the service.
  property var shell: null
  property var manifest: null

  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string dataDir: (Quickshell.env("XDG_DATA_HOME") || Quickshell.env("HOME") + "/.local/share") + "/omasense"
  readonly property string linkRoot: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/omasense-live"
  property string loadDir: ""

  // Pick the version again and load it in place of the running one.
  function reload() { if (!resolver.running) resolver.running = true }

  Process {
    id: resolver
    running: true
    command: ["bash", "-c", [
      "root=$1; dir=$2; data=$3; tag=$(date +%s%N)",
      "src=$dir",
      "cur=$(cat \"$data/current\" 2>/dev/null || true)",
      "if [ -n \"$cur\" ] && [ -f \"$data/releases/$cur/Service.qml\" ] && git -C \"$dir\" merge-base --is-ancestor HEAD \"$cur\" 2>/dev/null; then src=$data/releases/$cur; fi",
      // Links from earlier loads go: the service they served is gone or
      // about to be.
      "if mkdir -p \"$root\" && find \"$root\" -mindepth 1 -maxdepth 1 -type l -delete && ln -sfn \"$src\" \"$root/$tag\"; then echo \"$root/$tag\"; else echo \"$src\"; fi"
    ].join("\n"), "omasense-resolve", entry.linkRoot, entry.pluginDir, entry.dataDir]
    stdout: StdioCollector {
      onStreamFinished: { var d = text.trim(); entry.loadDir = d || entry.pluginDir }
    }
  }

  Loader {
    active: entry.loadDir !== ""
    source: active ? "file://" + entry.loadDir + "/Service.qml" : ""
    onLoaded: {
      item.shell = Qt.binding(function() { return entry.shell })
      item.manifest = Qt.binding(function() { return entry.manifest })
      if ("host" in item) item.host = entry
    }
  }
}
