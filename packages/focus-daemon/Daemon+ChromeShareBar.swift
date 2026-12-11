import AppKit
import ApplicationServices
import Foundation

// Chrome's "<site> is sharing your screen." bar floats bottom-center over every
// app for the whole share, and Chrome has no switch or policy to turn it off.
// It has no close control either, only "Stop sharing" and a "Hide" link that
// minimizes it into the Dock, so focusd watches Chrome for the bar via AX and
// presses Hide. Stop/switch sharing stays in the calling site itself.

private let CHROME_BUNDLE = "com.google.Chrome"
// Main-queue only.
private var shareBarObservers: [pid_t: AXObserver] = [:]

// The bar's buttons and links by title (or description).
private func collectControls(
  _ el: AXUIElement, depth: Int, into out: inout [String: AXUIElement]
) {
  guard depth > 0 else { return }
  var v: CFTypeRef?
  guard AXUIElementCopyAttributeValue(el, kAXChildrenAttribute as CFString, &v) == .success,
    let kids = v as? [AXUIElement]
  else { return }
  for k in kids {
    let role = axString(k, kAXRoleAttribute as String)
    if role == (kAXButtonRole as String) || role == "AXLink" {
      for attr in [kAXTitleAttribute, kAXDescriptionAttribute] {
        if let t = axString(k, attr as String), !t.isEmpty { out[t] = k }
      }
    }
    collectControls(k, depth: depth - 1, into: &out)
  }
}

// Recognised by its title ("$1 is sharing your screen." / "a window." / "a
// Chrome tab.", with or without "and audio") or by its "Stop sharing" +
// "Hide" pair; minimizes it with its own Hide link.
private func hideIfShareBar(_ win: AXUIElement) {
  if axBool(win, kAXMinimizedAttribute as String) { return }
  var controls: [String: AXUIElement] = [:]
  collectControls(win, depth: 8, into: &controls)
  let title = axString(win, kAXTitleAttribute as String) ?? ""
  let titled =
    title.range(
      of: #" is sharing (your screen|a window|a Chrome tab)"#, options: .regularExpression)
    != nil
  guard titled || controls["Stop sharing"] != nil, let hide = controls["Hide"] else { return }
  let err = AXUIElementPerformAction(hide, kAXPressAction as CFString)
  fputs("focusd: hid Chrome share bar (ax \(err.rawValue))\n", stderr)
}

// The bar's title and buttons are laid out just after creation, so check a
// couple of times.
private func checkSoon(_ win: AXUIElement) {
  for delay in [0.1, 0.5] {
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { hideIfShareBar(win) }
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
      for w in wins { hideIfShareBar(w) }
    }
  }
}
