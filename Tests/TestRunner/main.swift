import CoreGraphics
import Foundation
import JumpCallKit

// Minimal assert-based test runner. Deliberately framework-free: the Xcode
// Command Line Tools ship neither XCTest nor a working Swift Testing runner,
// and this project's promise is "no Xcode required". Run via `make test`.

var passed = 0
var failed = 0

@MainActor func expect(_ condition: Bool, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
    if condition {
        passed += 1
    } else {
        failed += 1
        print("FAIL  \(label)  (\(file):\(line))")
    }
}

@MainActor func expectEqual<T: Equatable>(_ a: T, _ b: T, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
    if a == b {
        passed += 1
    } else {
        failed += 1
        print("FAIL  \(label): \(a) != \(b)  (\(file):\(line))")
    }
}

// MARK: - KeySpec

@MainActor func keySpecTests() {
    let spec = KeySpec.parse("ctrl+alt+cmd+m")
    expect(spec != nil, "default chord parses")
    expectEqual(spec?.keyCode, 46, "M keycode") // kVK_ANSI_M
    expectEqual(spec?.flags, [.maskControl, .maskAlternate, .maskCommand], "default chord flags")
    expectEqual(spec?.display, "⌃⌥⌘M", "default chord display")

    expectEqual(
        KeySpec.parse("Control+Option+Command+M"), KeySpec.parse("ctrl+opt+cmd+m"),
        "modifier aliases and case-insensitivity")

    let f5 = KeySpec.parse("shift+f5")
    expectEqual(f5?.keyCode, 96, "f5 keycode")
    expectEqual(f5?.flags, [.maskShift], "shift+f5 flags")
    expectEqual(f5?.display, "⇧f5", "shift+f5 display")

    expect(KeySpec.parse("ctrl+alt") == nil, "modifiers without key invalid")
    expect(KeySpec.parse("") == nil, "empty string invalid")
    expect(KeySpec.parse("ctrl+banana") == nil, "unknown key invalid")
    expect(KeySpec.parse("ctrl+m+j") == nil, "two keys invalid")

    let bare = KeySpec.parse("f13")
    expectEqual(bare?.keyCode, 105, "bare f13 keycode")
    expectEqual(bare?.flags, [], "bare key has no modifiers")

    expectEqual(KeySpec.default, KeySpec.parse("ctrl+alt+cmd+m"), "default constant")
}

// MARK: - Meet URL matching

@MainActor func meetURLTests() {
    let accepted = [
        "https://meet.google.com/abc-defg-hij",
        "https://meet.google.com/abc-defg-hij?authuser=1",
        "https://meet.google.com/abc-defg-hij#config",
        "https://meet.google.com/abc-defg-hij/",
        "https://meet.google.com/meet/abc-defg-hij",
        "https://meet.google.com/meet/iui-xhtk-wep?authuser=0", // field report, Safari, Nov 2026
        "https://meet.google.com/lookup/abc123",
        "https://meet.google.com/lookup/Abc-123?hs=180",
    ]
    for url in accepted {
        expect(MeetMatcher.isMeetingURL(url), "accepts \(url)")
    }
    let rejected = [
        "https://meet.google.com/",
        "https://meet.google.com/landing",
        "https://meet.google.com/new",
        "https://meet.google.com/meet/",
        "https://meet.google.com/meet/new",
        "https://meet.google.com/meet/ABC-DEFG-HIJ",
        "https://meet.google.com",
        "https://evil.example.com/meet.google.com/abc-defg-hij",
        "https://notmeet.google.com/abc-defg-hij",
        "http://meet.google.com/abc-defg-hij", // https only
        "https://meet.google.com/ab-cdef-ghi", // 2-4-3
        "https://meet.google.com/ABC-DEFG-HIJ", // uppercase
        "https://meet.google.com/abc-defg", // missing part
    ]
    for url in rejected {
        expect(!MeetMatcher.isMeetingURL(url), "rejects \(url)")
    }

    let gotoAccepted = [
        // field report, Safari, Dec 2026 (listen-only attendee: no mic)
        "https://app.gotowebinar.com/unified/index.html#/webinar/2931087353075600985/attend/1210821147541923676",
        "https://app.gotowebinar.com/unified/index.html?lang=en#/webinar/1/attend/2",
        "https://app.gotowebinar.com/unified/index.html#/webinar/1/attend/2/",
        "https://app.gotowebinar.com/unified/index.html#/webinar/1/attend/2?x=y",
    ]
    for url in gotoAccepted {
        expectEqual(MeetMatcher.webCallPlatform(for: url), "GoTo Webinar", "accepts \(url)")
    }
    let gotoRejected = [
        "https://app.gotowebinar.com/",
        "https://app.gotowebinar.com/unified/index.html#/webinar/2931087353075600985",
        "https://register.gotowebinar.com/register/2931087353075600985",
        "https://app.gotowebinar.com/unified/index.html#/webinar/abc/attend/123",
        "http://app.gotowebinar.com/unified/index.html#/webinar/1/attend/2",
        "https://evil.example.com/app.gotowebinar.com/unified/index.html#/webinar/1/attend/2",
    ]
    for url in gotoRejected {
        expect(MeetMatcher.webCallPlatform(for: url) == nil, "rejects \(url)")
    }
    expectEqual(MeetMatcher.webCallPlatform(for: "https://meet.google.com/abc-defg-hij"),
                "Google Meet", "meet URL names Google Meet")

    for id in ["safari", "chrome", "brave", "edge", "arc"] {
        expect(Browser.known[id] != nil, "browser registry has \(id)")
    }
    expectEqual(Browser.known["safari"]?.isChromium, false, "safari not chromium")
    expectEqual(Browser.known["chrome"]?.isChromium, true, "chrome is chromium")
}

// MARK: - Config

@MainActor func configTests() {
    do {
        let empty = try JSONDecoder().decode(Config.self, from: Data("{}".utf8))
        expectEqual(empty.pollSeconds, Config.default.pollSeconds, "empty json: default pollSeconds")
        expectEqual(empty.hotkey, Config.default.hotkey, "empty json: default hotkey")
        expectEqual(empty.browsers, Config.default.browsers, "empty json: default browsers")
        expectEqual(empty.platforms.count, Config.default.platforms.count, "empty json: default platforms")

        let partial = try JSONDecoder().decode(
            Config.self, from: Data(#"{"pollSeconds": 2.5, "hotkeyEnabled": false}"#.utf8))
        expectEqual(partial.pollSeconds, 2.5, "partial override applies")
        expect(!partial.hotkeyEnabled, "partial override hotkeyEnabled")
        expectEqual(partial.iconStyle, Config.default.iconStyle, "partial keeps default iconStyle")
        expect(partial.autoReposition, "partial keeps default autoReposition")

        let data = try JSONEncoder().encode(Config.default)
        let decoded = try JSONDecoder().decode(Config.self, from: data)
        expectEqual(decoded.pollSeconds, Config.default.pollSeconds, "roundtrip pollSeconds")
        expectEqual(decoded.hotkey, Config.default.hotkey, "roundtrip hotkey")
        expectEqual(
            decoded.micMatchers.map(\.id), Config.default.micMatchers.map(\.id),
            "roundtrip micMatchers")

        let custom = try JSONDecoder().decode(Config.self, from: Data(#"""
            {"micMatchers": [{"id": "discord", "displayName": "Discord",
                              "bundlePrefixes": ["com.hnc.Discord"]}],
             "platforms": [{"id": "discord", "enabled": true, "priority": 1}]}
            """#.utf8))
        expectEqual(custom.micMatchers.first?.id, "discord", "custom mic matcher decodes")
        expect(custom.micMatchers.first?.activateBundleID == nil, "optional fields default nil")
        expectEqual(
            MatcherRegistry(config: custom).orderedMatchers.map(\.id), ["discord"],
            "registry builds custom mic matcher")
    } catch {
        failed += 1
        print("FAIL  config tests threw: \(error)")
    }

    var reordered = Config.default
    reordered.platforms = [
        PlatformConfig(id: "meet", enabled: true, priority: 1),
        PlatformConfig(id: "zoom", enabled: true, priority: 2),
        PlatformConfig(id: "teams", enabled: false, priority: 3),
    ]
    expectEqual(
        MatcherRegistry(config: reordered).orderedMatchers.map(\.id), ["meet", "zoom"],
        "registry respects priority and enabled")

    var unknown = Config.default
    unknown.platforms = [PlatformConfig(id: "mystery", enabled: true, priority: 1)]
    expect(
        MatcherRegistry(config: unknown).orderedMatchers.isEmpty,
        "unknown platform without mic matcher ignored")
}


// MARK: - AX window title heuristics

@MainActor func axTitleTests() {
    let calls = [
        "Meet – abc-defg-hij – Google Chrome",
        "abc-defg-hij – Meet",
        "(3) Standup | Microsoft Teams | Company – Google Chrome",
        "Webex Meeting – Google Chrome",
    ]
    for t in calls {
        expect(AXWindowProbe.titleLooksLikeCall(t), "call title: \(t)")
    }
    let notCalls = [
        "Meeting notes – Google Docs – Google Chrome",
        "[QA] Aoraki",
        "Zoom pricing – Google Chrome",
        "Inbox – you@example.com – Gmail",
    ]
    for t in notCalls {
        expect(!AXWindowProbe.titleLooksLikeCall(t), "non-call title: \(t)")
    }
}


@MainActor func axPickTests() {
    func w(_ title: String, _ area: Double) -> AXWindowInfo {
        AXWindowInfo(pid: 1, title: title, area: area, minimized: false)
    }
    let meet = w("Meet – abc-defg-hij", 1000)
    let teams = w("Standup | Microsoft Teams", 5000)
    let docs = w("Meeting notes – Google Docs", 9000)
    let aoraki = w("[QA] Aoraki", 8000)

    expectEqual(AXWindowProbe.pickCallWindow(from: [docs, teams, meet]), meet,
        "meeting-code match beats marker match regardless of size")
    expectEqual(AXWindowProbe.pickCallWindow(from: [docs, aoraki, teams]), teams,
        "marker match beats non-matches")
    expect(AXWindowProbe.pickCallWindow(from: [docs, aoraki]) == nil,
        "no call-looking window -> nil")
    let teamsBig = w("Retro | Microsoft Teams", 9000)
    expectEqual(AXWindowProbe.pickCallWindow(from: [teams, teamsBig]), teamsBig,
        "equal strength: larger window wins")
    expect(AXWindowProbe.pickCallWindow(from: []) == nil, "empty -> nil")
}


@MainActor func chordStringTests() {
    expectEqual(
        KeySpec.chordString(keyCode: 46, control: true, option: true, shift: false, command: true),
        "ctrl+alt+cmd+m", "chord string round-trips the default")
    expectEqual(
        KeySpec.chordString(keyCode: 96, control: false, option: false, shift: true, command: true),
        "shift+cmd+f5", "chord string with shift+cmd")
    expect(KeySpec.chordString(keyCode: 9999, control: true, option: false, shift: false, command: false) == nil,
        "unknown keycode -> nil")
    // Everything chordString emits must parse back.
    if let chord = KeySpec.chordString(keyCode: 38, control: true, option: true, shift: true, command: true, fn: true) {
        expect(KeySpec.parse(chord) != nil, "emitted chord parses: \(chord)")
    } else {
        failed += 1; print("FAIL  chordString returned nil for full-modifier j")
    }
}


@MainActor func micPriorityTests() {
    let safari = Browser.known["safari"]!
    let chrome = Browser.known["chrome"]!
    let brave = Browser.known["brave"]!
    let ordered = MeetMatcher.orderByMicPriority(
        [safari, chrome, brave], micBundleIDs: ["com.google.Chrome.helper"])
    expectEqual(ordered.map(\.id), ["chrome", "safari", "brave"],
        "mic-holding browser scanned first")
    let unchanged = MeetMatcher.orderByMicPriority(
        [safari, chrome, brave], micBundleIDs: [])
    expectEqual(unchanged.map(\.id), ["safari", "chrome", "brave"],
        "no mic: config order preserved")

    // Safari's mic capture lives in com.apple.WebKit.GPU — no Safari prefix.
    let webkitMic = MeetMatcher.orderByMicPriority(
        [chrome, safari, brave], micBundleIDs: ["com.apple.WebKit.GPU"])
    expectEqual(webkitMic.map(\.id), ["safari", "chrome", "brave"],
        "WebKit.GPU mic counts as Safari")
    expect(MeetMatcher.holdsMic(safari, micBundleIDs: ["com.apple.WebKit.GPU"]),
        "holdsMic: WebKit.GPU -> safari")
    expect(!MeetMatcher.holdsMic(chrome, micBundleIDs: ["com.apple.WebKit.GPU"]),
        "holdsMic: WebKit.GPU is not chrome")
    expect(MeetMatcher.holdsMic(chrome, micBundleIDs: ["com.google.Chrome.helper"]),
        "holdsMic: chrome helper -> chrome")
}

// MARK: - Install bundle resolution

@MainActor func installBundleTests() {
    let fm = FileManager.default
    let tmp = fm.temporaryDirectory.appending(path: "jumpcall-test-\(getpid())")
    defer { try? fm.removeItem(at: tmp) }

    // A fake Cellar layout: Cellar/jumpcall/0.0.0/JumpCall.app with the binary
    // inside, and bin/jumpcall symlinked to it — the Homebrew install shape.
    let app = tmp.appending(path: "Cellar/jumpcall/0.0.0/JumpCall.app")
    let macos = app.appending(path: "Contents/MacOS")
    let bin = tmp.appending(path: "bin")
    try! fm.createDirectory(at: macos, withIntermediateDirectories: true)
    try! fm.createDirectory(at: bin, withIntermediateDirectories: true)
    fm.createFile(atPath: macos.appending(path: "jumpcall").path, contents: Data("x".utf8))
    let link = bin.appending(path: "jumpcall")
    try! fm.createSymbolicLink(
        atPath: link.path, withDestinationPath: macos.appending(path: "jumpcall").path)

    let resolvedApp = app.resolvingSymlinksInPath() // /var/folders is a symlink to /private/var
    expectEqual(
        InstallCommand.appBundle(containing: link), resolvedApp,
        "CLI symlink resolves to the enclosing Cellar bundle")
    expectEqual(
        InstallCommand.appBundle(containing: app), resolvedApp,
        "bundle path resolves to itself")
    expectEqual(
        InstallCommand.appBundle(containing: macos.appending(path: "jumpcall")), resolvedApp,
        "binary inside bundle resolves to the bundle")
    expect(
        InstallCommand.appBundle(containing: tmp.appending(path: "bin/nonexistent")) == nil,
        "path outside any bundle -> nil")

    // A bare binary with no bundle around it (--from mistake) must not resolve.
    let bare = tmp.appending(path: "bare-jumpcall")
    fm.createFile(atPath: bare.path, contents: Data("x".utf8))
    expect(InstallCommand.appBundle(containing: bare) == nil, "bare binary -> nil")

    // An .app directory missing the binary must not resolve.
    let empty = tmp.appending(path: "Empty.app/Contents/MacOS")
    try! fm.createDirectory(at: empty, withIntermediateDirectories: true)
    expect(
        InstallCommand.appBundle(containing: tmp.appending(path: "Empty.app")) == nil,
        "bundle without jumpcall binary -> nil")

    // Homebrew-managed detection: the bin/jumpcall -> Cellar symlink is
    // brew's, a link into ~/Applications-style paths is ours, and a dangling
    // Cellar link is fair game to replace.
    expect(InstallCommand.isHomebrewManaged(link: link), "live Cellar symlink is brew-managed")
    let ours = bin.appending(path: "jumpcall-ours")
    try! fm.createSymbolicLink(
        atPath: ours.path,
        withDestinationPath: macos.appending(path: "jumpcall").path
            .replacingOccurrences(of: "/Cellar/jumpcall/0.0.0", with: ""))
    expect(!InstallCommand.isHomebrewManaged(link: ours), "non-Cellar symlink is not brew-managed")
    let dangling = bin.appending(path: "jumpcall-dangling")
    try! fm.createSymbolicLink(
        atPath: dangling.path,
        withDestinationPath: tmp.appending(path: "Cellar/jumpcall/9.9.9/gone").path)
    expect(!InstallCommand.isHomebrewManaged(link: dangling), "dangling Cellar symlink is not brew-managed")
    expect(!InstallCommand.isHomebrewManaged(link: bare), "regular file is not brew-managed")
}


// MARK: - Jump: bring the call window to the front

let chromePID: pid_t = 100
let editorPID: pid_t = 200
let meet = "Meet – abc-defg-hij"
let inbox = "Inbox – Gmail"

/// The user is working in another app on Space 2; Chrome lives on Space 1.
@MainActor func desktop(_ windows: [FakeDesktop.Win]) -> FakeDesktop {
    let d = FakeDesktop()
    d.bundles = ["com.google.Chrome": [chromePID]]
    d.z = [FakeDesktop.Win(pid: editorPID, title: "Editor", space: 2)] + windows
    d.front = editorPID
    d.visibleSpace = [1: 2]
    return d
}

@MainActor func chromeWin(_ title: String, script: Int?, space: Int = 1,
                          minimized: Bool = false, tabTitle: String? = nil) -> FakeDesktop.Win {
    FakeDesktop.Win(pid: chromePID, title: title, minimized: minimized, space: space,
                    scriptIndex: script, tabTitle: tabTitle)
}

@MainActor func jumpTests() {
    let chrome = Browser.known["chrome"]!

    // The reported bug: two same-size Chrome windows on one Space, the
    // Meet window entirely behind the other. Jumping switches to the right
    // Space but must also put the Meet window on top.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2)])
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "bug: Meet window hidden behind same-size Chrome window is brought to front")
    }

    // Same layout when Chrome does honor `set index` — must keep working.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2)])
        d.setIndexRaises = true
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "set index honored: Meet in front")
    }

    // Covered by a different app's window on the same Space.
    do {
        let d = desktop([chromeWin(meet, script: 1)])
        d.z.insert(FakeDesktop.Win(pid: editorPID, title: "Editor 2", space: 1), at: 0)
        _ = BrowserJump.toTab(chrome, window: 1, tab: 1, system: d)
        expect(d.userSees(meet), "Meet covered by another app's window is brought to front")
    }

    // Three Chrome windows stacked, Meet in the middle.
    do {
        let d = desktop([chromeWin("Docs", script: 1), chromeWin(meet, script: 2), chromeWin(inbox, script: 3)])
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "Meet between two other Chrome windows is brought to front")
    }

    // Meet window minimized to the Dock.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2, minimized: true)])
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "minimized Meet window is restored and in front")
    }

    // Meet in its own full-screen Space; another Chrome window is Chrome's
    // key window on a regular Space.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2, space: 5)])
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "full-screen Meet Space is the one shown")
        expect(d.visibleSpace[1] == 5, "switched to the full-screen Space, not Chrome's other Space")
    }

    // Meet on a second display, covered there by another Chrome window.
    do {
        let d = desktop([chromeWin(inbox, script: 1, space: 3), chromeWin(meet, script: 2, space: 3)])
        d.spaceDisplay = [3: 2]
        d.visibleSpace[2] = 3
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "Meet on second display brought to front there")
        expectEqual(d.visibleSpace[1], 2, "main display left alone")
    }

    // AX window title carries a profile suffix the tab title doesn't.
    do {
        let d = desktop([chromeWin(inbox, script: 1),
                         chromeWin("\(meet) - Work", script: 2, tabTitle: meet)])
        _ = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees("\(meet) - Work"), "window matched by tab title despite profile suffix")
    }

    // Activation hands focus back to the old key window once: verify and retry.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2)])
        d.restoreKeyWindow = inbox
        d.restoreCount = 1
        let ok = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(d.userSees(meet), "retry wins after focus bounced back to the covering window")
        expect(ok, "retry success reported")
    }

    // Focus never lands on the call: report failure instead of claiming success.
    do {
        let d = desktop([chromeWin(inbox, script: 1), chromeWin(meet, script: 2)])
        d.restoreKeyWindow = inbox
        d.restoreCount = 99
        let ok = BrowserJump.toTab(chrome, window: 2, tab: 1, system: d)
        expect(!ok, "jump reports failure when the call never reaches the front")
    }

    // No Accessibility permission: can't raise by window, but still bring
    // Chrome forward on the right app (old behavior), and don't crash.
    do {
        let d = desktop([chromeWin(meet, script: 1)])
        d.accessibilityGranted = false
        _ = BrowserJump.toTab(chrome, window: 1, tab: 1, system: d)
        expectEqual(d.front, chromePID, "no AX: Chrome still activated")
    }

    // AX-only path (other Chrome profile / incognito / PWA): same layout bug.
    do {
        let d = desktop([chromeWin(inbox, script: nil), chromeWin(meet, script: nil)])
        _ = BrowserJump.toWindow(chrome, title: meet, system: d)
        expect(d.userSees(meet), "AX path: hidden Meet window brought to front")
    }
    do {
        let d = desktop([chromeWin(inbox, script: nil), chromeWin(meet, script: nil, space: 5)])
        _ = BrowserJump.toWindow(chrome, title: meet, system: d)
        expect(d.userSees(meet), "AX path: full-screen Meet Space shown")
    }
    do {
        let d = desktop([chromeWin(inbox, script: nil), chromeWin(meet, script: nil)])
        d.restoreKeyWindow = inbox
        d.restoreCount = 1
        _ = BrowserJump.toWindow(chrome, title: meet, system: d)
        expect(d.userSees(meet), "AX path: retry after focus bounced back")
    }

    // Mic-only fallback (no title known): activate all Chrome windows.
    do {
        let d = desktop([chromeWin(inbox, script: nil), chromeWin(meet, script: nil)])
        _ = BrowserJump.toWindow(chrome, title: nil, system: d)
        expect(d.activations.last?.allWindows == true, "no title: activates all browser windows")
        expectEqual(d.front, chromePID, "no title: browser frontmost")
    }
}

// MARK: - Run

keySpecTests()
meetURLTests()
configTests()
axTitleTests()
axPickTests()
chordStringTests()
micPriorityTests()
installBundleTests()
jumpTests()

print("\(passed) passed, \(failed) failed")
exit(failed == 0 ? 0 : 1)
