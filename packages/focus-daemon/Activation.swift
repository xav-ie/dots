import AppKit
import CoreGraphics
import Foundation

// Window activation through SkyLight, the way yabai and AltTab do it.
//
// NSRunningApplication.activate() is cooperative since macOS 14: a request from
// a background process (focusd never activates itself) may be delayed or dropped,
// and when it lands it fronts the app's own key window, which can be a PiP.
// _SLPSSetFrontProcessWithOptions fronts the process with a specific window and
// the two synthesized event records make that window key. Resolved with dlsym so
// the build doesn't need SkyLight's private headers or tbd.

private typealias SetFrontFn =
  @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>, UInt32, UInt32
  ) -> Int32
private typealias PostEventFn =
  @convention(c) (
    UnsafeMutablePointer<ProcessSerialNumber>, UnsafeMutablePointer<UInt8>
  ) -> Int32
private typealias GetPSNFn =
  @convention(c) (pid_t, UnsafeMutablePointer<ProcessSerialNumber>)
  -> Int32

private let skylight = dlopen(
  "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
private let appServices = dlopen(
  "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY)

private func sym<T>(_ lib: UnsafeMutableRawPointer?, _ name: String, _: T.Type) -> T? {
  guard let lib, let p = dlsym(lib, name) else { return nil }
  return unsafeBitCast(p, to: T.self)
}

private let setFront = sym(skylight, "_SLPSSetFrontProcessWithOptions", SetFrontFn.self)
private let postEvent = sym(skylight, "SLPSPostEventRecordTo", PostEventFn.self)
private let getPSN = sym(appServices, "GetProcessForPID", GetPSNFn.self)

// kCPSUserGenerated: treated like a user click, so it isn't subject to the
// cooperative-activation checks.
private let CPS_USER_GENERATED: UInt32 = 0x200

// Fronts `pid` with `wid` as its key window. Returns false if SkyLight refused
// (or the symbols are missing), so callers can fall back to AppKit.
@discardableResult
func frontWindow(_ pid: pid_t, _ wid: CGWindowID) -> Bool {
  guard let setFront, let postEvent, let getPSN else { return false }
  var psn = ProcessSerialNumber()
  guard getPSN(pid, &psn) == 0, setFront(&psn, wid, CPS_USER_GENERATED) == 0 else {
    return false
  }
  var bytes = [UInt8](repeating: 0, count: 0xf8)
  bytes[0x04] = 0xf8
  bytes[0x3a] = 0x10
  withUnsafeBytes(of: wid.littleEndian) { bytes.replaceSubrange(0x3c..<0x40, with: $0) }
  for i in 0x20..<0x30 { bytes[i] = 0xff }
  bytes[0x08] = 0x01
  _ = postEvent(&psn, &bytes)
  bytes[0x08] = 0x02
  _ = postEvent(&psn, &bytes)
  return true
}
