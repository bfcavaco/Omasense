import QtQuick
import Quickshell
import Quickshell.Io

// The entry point the shell loads. The shell keeps compiled QML by file
// URL, and QML cannot clear that cache, so a plugin reloaded after an
// update would run its old code. This loads the plugin itself (Service.qml
// and everything it imports) through a link with a new name each time, a
// path Qt has not seen, so every load compiles the files on disk. Only
// this small file can stay cached, and it rarely changes.
Item {
  id: entry
  visible: false

  // Set by the shell, handed on to the service.
  property var shell: null
  property var manifest: null

  readonly property string pluginDir: String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "").replace(/\/$/, "")
  readonly property string runtimeDir: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
  readonly property string linkRoot: runtimeDir + "/omasense-live"
  readonly property string tag: String(Date.now())
  // Where Service.qml is loaded from: the fresh link, or the plugin folder
  // itself if the link could not be made.
  property string loadDir: ""

  // Links from earlier loads go: the service they served is gone.
  Process {
    running: true
    command: ["sh", "-c", 'mkdir -p "$1" && find "$1" -mindepth 1 -maxdepth 1 -type l ! -name "$3" -delete && ln -sfn "$2" "$1/$3"',
              "omasense-link", entry.linkRoot, entry.pluginDir, entry.tag]
    onExited: (code, status) => entry.loadDir = code === 0 ? entry.linkRoot + "/" + entry.tag : entry.pluginDir
  }

  Loader {
    active: entry.loadDir !== ""
    source: active ? "file://" + entry.loadDir + "/Service.qml" : ""
    onLoaded: {
      item.shell = Qt.binding(function() { return entry.shell })
      item.manifest = Qt.binding(function() { return entry.manifest })
    }
  }
}
