import AppKit
import ApplicationServices
import Foundation

// Chrome's "<site> is sharing your screen." bar floats bottom-center over every
// app for the whole share, and Chrome has no switch or policy to turn it off
// (its own Hide button just minimizes it into the Dock). Stop/switch sharing is
// still in the calling site itself, so focusd watches Chrome for the bar via AX
// and moves it past the bottom-right corner of every display.

private let CHROME_BUNDLE = "com.google.Chrome"
// Main-queue only.
private var shareBarObservers: [pid_t: AXObserver] = [:]

// Recognised by its title ("$1 is sharing your screen." / "a window." / "a
// Chrome tab.", with or without "and audio"), or failing that by its pair of
// "Stop sharing" + "Change source" buttons.
private func isShareBar(_ win: AXUIElement) -> Bool {
  let title = axString(win, kAXTitleAttribute as String) ?? ""
  if title.range(
    of: #" is sharing (your screen|a window|a Chrome tab)"#, options: .regularExpression)
    != nil
  {
    return true
  }
  var titles = Set<String>()
  collectButtonTitles(win, depth: 6, into: &titles)
  return titles.contains("Stop sharing") && titles.contains("Change source")
}

private func collectButtonTitles(_ el: AXUIElement, depth: Int, into out: inout Set<String>) {
  guard depth > 0 else { return }
  var v: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &v) == .success,
    let kids = v as? [AXUIElement]
  else { return }
  for k in kids {
    if axString(k, kAXRoleAttribute as String) == (kAXButtonRole as String) {
      for attr in [kAXTitleAttribute, kAXDescriptionAttribute] {
        if let t = axString(k, attr as String), !t.isEmpty { out.insert(t) }
      }
    }
    collectButtonTitles(k, depth: depth - 1, into: &out)
  }
}

private func banishIfShareBar(_ win: AXUIElement) {
  guard isShareBar(win) else { return }
  // AX uses top-left-origin global coordinates; the union's max corner in
  // that space is (maxX, primaryHeight - minY of the lowest screen).
  let screens = NSScreen.screens
  guard let primary = screens.first else { return }
  let maxX = screens.map { $0.frame.maxX }.max() ?? primary.frame.maxX
  let maxY = screens.map { primary.frame.height - $0.frame.minY }.max() ?? primary.frame.height
  var p = CGPoint(x: maxX + 200, y: maxY + 200)
  guard let v = AXValueCreate(.cgPoint, &p) else { return }
  let err = AXUIElementSetAttributeValue(win, kAXPositionAttribute as CFString, v)
  fputs("focusd: moved Chrome share bar off-screen (ax \(err.rawValue))\n", stderr)
}

// The bar's title and buttons are laid out just after creation, so check a
// couple of times.
private func checkSoon(_ win: AXUIElement) {
  for delay in [0.1, 0.5] {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { banishIfShareBar(win) }
  }
}

extension Daemon {
  func startChromeShareBarWatch() {
    let nc = NSWorkspace.shared.notificationCenter
    nc.addObserver(
      forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main
    ) { [weak self] note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        app.bundleIdentifier == CHROME_BUNDLE
      else { return }
      // A just-launched app may not accept AX observers yet.
      let pid = app.processIdentifier
      DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self?.watchChrome(pid) }
    }
    nc.addObserver(
      forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
    ) { note in
      guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        let obs = shareBarObservers.removeValue(forKey: app.processIdentifier)
      else { return }
      CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    }
    for app in NSRunningApplication.runningApplications(withBundleIdentifier: CHROME_BUNDLE) {
      watchChrome(app.processIdentifier)
    }
  }

  func watchChrome(_ pid: pid_t) {
    guard shareBarObservers[pid] == nil else { return }
    var obs: AXObserver?
    let created = AXObserverCreate(
      pid,
      { _, el, _, _ in checkSoon(el) },
      &obs)
    guard created == .success, let obs else { return }
    let axApp = AXUIElementCreateApplication(pid)
    guard
      AXObserverAddNotification(obs, axApp, kAXWindowCreatedNotification as CFString, nil)
        == .success
    else { return }
    CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
    shareBarObservers[pid] = obs
    // A bar that was already up when focusd started.
    var wv: CFTypeRef?
    if AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &wv) == .success,
      let wins = wv as? [AXUIElement]
    {
      for w in wins { banishIfShareBar(w) }
    }
  }
}
