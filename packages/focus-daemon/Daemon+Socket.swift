import AppKit
import Foundation

extension Daemon {
  func handle(_ msg: String) {
    let key = msg.trimmingCharacters(in: .whitespacesAndNewlines)
    if key.isEmpty { return }
    if key == "--recheck-bar" {
      reconcileFirefox()
      scheduleRefresh()
      return
    }
    let parts = key.split(separator: "\n").map(String.init)
    if parts.first == "--probe" {
      probe(parts.dropFirst().joined(separator: " "))
      return
    }
    var appNames = parts
    var trigger: CGKeyCode? = nil
    if appNames.first == "--key", appNames.count > 2 {
      trigger = KEYCODE_FOR_DIGIT[appNames[1]]
      appNames.removeFirst(2)
    }
    if let code = trigger, isKeyRepeat(code) {
      dbg("drop repeat \(appNames)")
      return
    }
    dbg("recv \(appNames)")
    enqueue(appNames)
  }

  // One switch per physical press. skhd runs the hotkey command on every OS
  // key-repeat, and the first repeat (~210ms) is as fast as a deliberate
  // double-tap, so timing alone can't tell them apart. Each hotkey passes its
  // digit (--key), and focusd reads that key's physical state (Input
  // Monitoring): a command whose key is still down since its last accepted
  // command is a repeat. Per key, so a repeat of a held 1 that lands after 2 is
  // pressed can't claim 2's press. Repeats still in flight (skhd → sh → client
  // → socket) when the key comes up arrive with it released, so those are
  // dropped for REPEAT_GRACE after its release. Commands without --key
  // (scripts) always pass.
  func isKeyRepeat(_ code: CGKeyCode) -> Bool {
    if keyDown(code) {
      if latchedKeys.contains(code) { return true }
      latchedKeys.insert(code)
      pollLatchedKeys()
      return false
    }
    // Still latched: released since the last poll.
    if latchedKeys.contains(code) { return true }
    if let t = lastRelease[code], Date().timeIntervalSince(t) < REPEAT_GRACE { return true }
    // A tap released before its command arrived.
    return false
  }

  private func keyDown(_ code: CGKeyCode) -> Bool {
    CGEventSource.keyState(.hidSystemState, key: code)
  }

  // Unlatch keys as they are released; polls only while one is held.
  private func pollLatchedKeys() {
    if latchPolling { return }
    latchPolling = true
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.016) {
      self.latchPolling = false
      let now = Date()
      for code in self.latchedKeys where !self.keyDown(code) {
        self.latchedKeys.remove(code)
        self.lastRelease[code] = now
      }
      if !self.latchedKeys.isEmpty { self.pollLatchedKeys() }
    }
  }

  func probe(_ appName: String) {
    let front = NSWorkspace.shared.frontmostApplication
    fputs("focusd probe: \(appName) matchingPids=\(matchingPids(appName))\n", stderr)
    fputs(
      "  frontmost: pid=\(front?.processIdentifier ?? -1) bundle=\(front?.bundleIdentifier ?? "nil")\n",
      stderr)
    fputs("  logical: pid=\(logicalPid ?? -1) wid=\(logicalWid ?? 0)\n", stderr)
    fputs("  all org.mozilla.firefox processes:\n", stderr)
    for a in NSWorkspace.shared.runningApplications
    where a.bundleIdentifier == "org.mozilla.firefox" {
      let p = a.processIdentifier
      fputs(
        "   pid=\(p) policy=\(a.activationPolicy.rawValue) name=\(a.localizedName ?? "") exe=\(a.executableURL?.lastPathComponent ?? "")\n",
        stderr)
      let axApp = AXUIElementCreateApplication(p)
      var wv: CFTypeRef?
      AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &wv)
      for w in (wv as? [AXUIElement]) ?? [] {
        let wid = axWindowID(w).map(String.init) ?? "nil"
        let t = axString(w, kAXTitleAttribute as String) ?? ""
        fputs("      [win] wid=\(wid) title=\(t)\n", stderr)
      }
      if let f = axElement(axApp, kAXFocusedWindowAttribute as String) {
        fputs("      [focused] wid=\(axWindowID(f).map(String.init) ?? "nil")\n", stderr)
      }
    }
  }

  func startSocketServer() {
    unlink(SOCK_PATH)
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
      fputs("socket() failed\n", stderr)
      exit(1)
    }
    var addr = makeSockaddr(SOCK_PATH)
    let len = socklen_t(MemoryLayout<sockaddr_un>.size)
    let bound = withUnsafePointer(to: &addr) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, len) }
    }
    guard bound == 0 else {
      fputs("bind() failed\n", stderr)
      exit(1)
    }
    guard listen(fd, 64) == 0 else {
      fputs("listen() failed\n", stderr)
      exit(1)
    }

    DispatchQueue.global(qos: .userInteractive).async {
      while true {
        let client = accept(fd, nil, nil)
        if client < 0 { continue }
        var buf = [UInt8](repeating: 0, count: 1024)
        let n = read(client, &buf, buf.count)
        close(client)
        if n > 0 {
          let msg = String(decoding: buf[0..<n], as: UTF8.self)
          DispatchQueue.main.async { self.handle(msg) }
        }
      }
    }
  }

  func start() {
    // Every AX read runs on the main queue inside a hotkey switch, so an app
    // that stops answering (Firefox's AX tree with a PiP open) must fail fast.
    AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.2)
    let nc = NSWorkspace.shared.notificationCenter
    nc.addObserver(
      forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      if let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication {
        self?.onFront(app.processIdentifier)
      }
    }
    nc.addObserver(
      forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.onSpaceChanged()
    }
    if let f = NSWorkspace.shared.frontmostApplication { onFront(f.processIdentifier) }
    scheduleRefresh()
    startSocketServer()
    startPinchCapture()
    startChromeShareBarWatch()
  }
}
