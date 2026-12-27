import AppKit
import ApplicationServices
import ServiceManagement
import os

let args = CommandLine.arguments
let debugEnabled = args.contains("--debug")

private let logger = Logger(subsystem: "local.magicpinch", category: "app")

/// Goes to the system log always (see README), and to stderr with --debug.
func debugLog(_ message: @autoclosure () -> String) {
    let text = message()
    logger.notice("\(text, privacy: .public)")
    guard debugEnabled else { return }
    FileHandle.standardError.write((text + "\n").data(using: .utf8)!)
}

let logFrames = debugEnabled && args.contains("--frames")
let recognizer = PinchRecognizer()

/// Runs on the multitouch thread once per touch frame.
let contactCallback: MTContactCallback = { device, touches, count, _, _ in
    guard let device else { return 0 }
    var points: [TouchPoint] = []
    if let touches, count > 0 {
        for i in 0..<Int(count) {
            let p = touches + i * MT.touchStride
            let state = p.load(fromByteOffset: MT.offState, as: Int32.self)
            guard (3...5).contains(state) else { continue }     // finger is down
            points.append(TouchPoint(
                id: p.load(fromByteOffset: MT.offIdentifier, as: Int32.self),
                x: Double(p.load(fromByteOffset: MT.offX, as: Float.self)),
                y: Double(p.load(fromByteOffset: MT.offY, as: Float.self))))
        }
        if logFrames {
            debugLog("frame n=\(count) down=" + points.map {
                String(format: "#%d(%.2f,%.2f)", $0.id, $0.x, $0.y)
            }.joined(separator: " "))
        }
    }
    recognizer.process(device: device, touches: points)
    return 0
}

let devices = DeviceManager(callback: contactCallback)

// MARK: - Command-line diagnostics

if args.contains("--list-devices") {
    guard MT.available, let (_, infos) = devices.allDevices() else {
        print("MultitouchSupport is not available on this system."); exit(1)
    }
    if infos.isEmpty { print("No multitouch devices found.") }
    for d in infos {
        print("id=\(d.id) family=\(d.family) builtIn=\(d.builtIn) "
              + "surface=\(d.widthMM)x\(d.heightMM)mm magicMouse=\(d.isMagicMouse)")
    }
    print("mouse battery: " + (MouseBattery.percent().map { "\($0)%" } ?? "not reported"))
    exit(0)
}

if let i = args.firstIndex(of: "--render-icons"), i + 1 < args.count {
    exit(Icons.render(to: args[i + 1]) ? 0 : 1)
}

if args.contains("--selftest") {
    // Checks that the synthesized event is what AppKit apps see as a pinch.
    guard let cg = ZoomEvent.make(magnification: 0.25, phase: ZoomEvent.changed),
          let ns = NSEvent(cgEvent: cg) else { print("FAIL: could not build event"); exit(1) }
    let ok = ns.type == .magnify && abs(ns.magnification - 0.25) < 1e-6 && ns.phase == .changed
    print("type=\(ns.type.rawValue) magnification=\(ns.magnification) phase=\(ns.phase.rawValue)")
    print(ok ? "PASS" : "FAIL")
    exit(ok ? 0 : 1)
}

// MARK: - Scroll suppression tap

let scrollTapCallback: CGEventTapCallBack = { _, type, event, _ in
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let tap = AppDelegate.shared?.scrollTap { CGEvent.tapEnable(tap: tap, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
    if !momentum { AppDelegate.shared?.noteScroll() }
    return recognizer.shouldSwallowScroll(isMomentum: momentum)
        ? nil : Unmanaged.passUnretained(event)
}

// MARK: - Menu bar app

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static var shared: AppDelegate?

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var timer: Timer?
    private var lastRestart = 0.0
    fileprivate var scrollTap: CFMachPort?
    private let defaults = UserDefaults.standard
    private let sensitivities: [(String, Double)] = [
        ("Low", 0.5), ("Medium", 1.0), ("High", 1.75), ("Very High", 2.5),
    ]

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        defaults.register(defaults: ["enabled": true, "sensitivity": 1.0])
        recognizer.enabled = defaults.bool(forKey: "enabled")
        recognizer.sensitivity = defaults.double(forKey: "sensitivity")
        devices.includeAllDevices = args.contains("--all-devices")

        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        updateIcon()

        // Ask for Accessibility once; it is needed to post the zoom gesture.
        let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(prompt)

        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            self?.tick()
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            devices.stopAll()
            self?.tick()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        devices.stopAll()
    }

    /// Picks up mice that connect later and installs the scroll tap as soon
    /// as Accessibility has been granted.
    private func tick() {
        devices.rescan()
        if scrollTap == nil && AXIsProcessTrusted() { installScrollTap() }
        updateIcon()
    }

    /// Watchdog. Scrolling on the mouse always produces touch frames, so a
    /// scroll with none arriving means touch reporting has silently died
    /// (it happens after some Bluetooth reconnects). Re-attach, at most once
    /// every few seconds since a trackpad scroll looks the same from here.
    fileprivate func noteScroll() {
        let now = ProcessInfo.processInfo.systemUptime
        guard devices.connectedCount > 0, now - lastRestart > 5,
              recognizer.secondsSinceLastFrame > 1.5 else { return }
        lastRestart = now
        DispatchQueue.main.async { [weak self] in
            debugLog("scroll without touch frames; re-attaching")
            devices.restart()
            self?.updateIcon()
        }
    }

    @objc private func reconnect() {
        debugLog("manual reconnect")
        devices.restart()
        updateIcon()
    }

    private func installScrollTap() {
        let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: scrollTapCallback, userInfo: nil) else { return }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        scrollTap = tap
        debugLog("scroll tap installed")
    }

    private func updateIcon() {
        let working = recognizer.enabled && AXIsProcessTrusted() && devices.connectedCount > 0
        if statusItem.button?.image == nil {
            let image = Icons.menuBar()
            image.accessibilityDescription = "MagicPinch"
            statusItem.button?.image = image
        }
        statusItem.button?.appearsDisabled = !working
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let mouse = devices.connectedCount > 0 ? "Magic Mouse connected" : "No Magic Mouse found"
        menu.addItem(disabled(mouse))
        if devices.connectedCount > 0, let percent = MouseBattery.percent() {
            let battery = disabled("Battery: \(percent)%" + (percent <= 15 ? " — charge soon" : ""))
            battery.image = NSImage(systemSymbolName: MouseBattery.symbolName(for: percent),
                                    accessibilityDescription: nil)
            menu.addItem(battery)
        }
        if !MT.available {
            menu.addItem(disabled("Multitouch framework unavailable"))
        }
        if !AXIsProcessTrusted() {
            menu.addItem(item("Grant Accessibility Access…", #selector(openAccessibility)))
        }
        menu.addItem(.separator())

        let enabled = item("Pinch to Zoom", #selector(toggleEnabled))
        enabled.state = recognizer.enabled ? .on : .off
        menu.addItem(enabled)

        let sensitivity = NSMenuItem(title: "Sensitivity", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for (index, (title, value)) in sensitivities.enumerated() {
            let entry = item(title, #selector(pickSensitivity(_:)))
            entry.tag = index
            entry.state = abs(recognizer.sensitivity - value) < 0.01 ? .on : .off
            sub.addItem(entry)
        }
        sensitivity.submenu = sub
        menu.addItem(sensitivity)

        let login = item("Launch at Login", #selector(toggleLogin))
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)

        menu.addItem(item("Reconnect Mouse", #selector(reconnect)))

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit MagicPinch",
                                action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: "")
        i.target = self
        return i
    }

    private func disabled(_ title: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    @objc private func toggleEnabled() {
        recognizer.enabled.toggle()
        defaults.set(recognizer.enabled, forKey: "enabled")
        updateIcon()
    }

    @objc private func pickSensitivity(_ sender: NSMenuItem) {
        let value = sensitivities[sender.tag].1
        recognizer.sensitivity = value
        defaults.set(value, forKey: "sensitivity")
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }

    @objc private func openAccessibility() {
        NSWorkspace.shared.open(URL(string:
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
