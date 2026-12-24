import Cocoa
import ApplicationServices
import IOKit.pwr_mgt

// MARK: - Key Code to Single Keycap (row, col) Mapping
struct KeyPos: Equatable {
    let row: Int
    let col: Int
}

private let keyCodeToPos: [UInt16: KeyPos] = [
    // Top row (row 2)
    53: KeyPos(row: 2, col: 0), 48: KeyPos(row: 2, col: 0), 18: KeyPos(row: 2, col: 0), 12: KeyPos(row: 2, col: 0),
    19: KeyPos(row: 2, col: 1), 13: KeyPos(row: 2, col: 1),
    20: KeyPos(row: 2, col: 2), 14: KeyPos(row: 2, col: 2),
    21: KeyPos(row: 2, col: 3), 15: KeyPos(row: 2, col: 3),
    23: KeyPos(row: 2, col: 4), 22: KeyPos(row: 2, col: 4), 17: KeyPos(row: 2, col: 4), 16: KeyPos(row: 2, col: 4),
    26: KeyPos(row: 2, col: 5), 32: KeyPos(row: 2, col: 5),
    28: KeyPos(row: 2, col: 6), 34: KeyPos(row: 2, col: 6),
    25: KeyPos(row: 2, col: 7), 31: KeyPos(row: 2, col: 7),
    29: KeyPos(row: 2, col: 8), 35: KeyPos(row: 2, col: 8), 51: KeyPos(row: 2, col: 8),

    // Home row (row 1)
    57: KeyPos(row: 1, col: 0), 0: KeyPos(row: 1, col: 0),
    1: KeyPos(row: 1, col: 1),
    2: KeyPos(row: 1, col: 2),
    3: KeyPos(row: 1, col: 3),
    5: KeyPos(row: 1, col: 4), 4: KeyPos(row: 1, col: 4),
    38: KeyPos(row: 1, col: 5),
    40: KeyPos(row: 1, col: 6),
    37: KeyPos(row: 1, col: 7),
    41: KeyPos(row: 1, col: 8), 39: KeyPos(row: 1, col: 8), 36: KeyPos(row: 1, col: 8),

    // Bottom row (row 0)
    56: KeyPos(row: 0, col: 0), 6: KeyPos(row: 0, col: 0),
    7: KeyPos(row: 0, col: 1),
    8: KeyPos(row: 0, col: 2),
    9: KeyPos(row: 0, col: 3),
    49: KeyPos(row: 0, col: 4), 11: KeyPos(row: 0, col: 4),
    45: KeyPos(row: 0, col: 5),
    46: KeyPos(row: 0, col: 6),
    43: KeyPos(row: 0, col: 7), 47: KeyPos(row: 0, col: 7),
    44: KeyPos(row: 0, col: 8), 60: KeyPos(row: 0, col: 8),
    123: KeyPos(row: 0, col: 8), 124: KeyPos(row: 0, col: 8), 125: KeyPos(row: 0, col: 8), 126: KeyPos(row: 0, col: 8),
]

enum HolidayMode: Int {
    case auto = 0
    case none = 1
    case christmas = 2
    case newYear = 3
    case chineseNewYear = 4
}

// MARK: - Pomeranian Canvas View
final class BongoPomView: NSView {
    var leftPawDown = false
    var rightPawDown = false
    var leftPawProgress: CGFloat = 0
    var rightPawProgress: CGFloat = 0
    var rightPawMouseBlend: CGFloat = 0
    var activeLeftKey: KeyPos?
    var activeRightKey: KeyPos?
    var isBlinking = false
    var breathPhase: CGFloat = 0
    var bounceOffset: CGFloat = 0
    var recentTapTimes: [TimeInterval] = []
    var lastKeyboardTime: TimeInterval = ProcessInfo.processInfo.systemUptime
    var lastMouseActivityTime: TimeInterval = 0
    var isUsingMouse = false
    var targetMouseOffset = NSPoint.zero
    var mouseOffset = NSPoint.zero
    var mouseButtonLit = false
    var isMusicPlaying = false
    var needsPermissionBadge = false
    var holidayMode: HolidayMode = .auto

    private var leftTimer: Timer?
    private var rightTimer: Timer?
    private var animTimer: Timer?
    private var blinkTimer: Timer?
    private var audioCheckTimer: Timer?
    private var nextAlternatingLeft = true

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.clear.cgColor
        startAmbientAnimations()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func startAmbientAnimations() {
        animTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.breathPhase += 0.042
            if self.bounceOffset > 0.08 {
                self.bounceOffset *= 0.82
            } else {
                self.bounceOffset = 0
            }

            let now = ProcessInfo.processInfo.systemUptime
            let cutoff = now - 1.0
            if !self.recentTapTimes.isEmpty {
                self.recentTapTimes.removeAll { $0 < cutoff }
            }
            if self.isUsingMouse && (now - self.lastMouseActivityTime) > 1.5 {
                self.isUsingMouse = false
            }

            // Smooth 60fps interpolation for paws, mouse glide, and cursor offset
            let leftTarget: CGFloat = self.leftPawDown ? 1.0 : 0.0
            let rightTarget: CGFloat = self.rightPawDown ? 1.0 : 0.0
            self.leftPawProgress += (leftTarget - self.leftPawProgress) * 0.38
            self.rightPawProgress += (rightTarget - self.rightPawProgress) * 0.38

            let blendTarget: CGFloat = self.isUsingMouse ? 1.0 : 0.0
            self.rightPawMouseBlend += (blendTarget - self.rightPawMouseBlend) * 0.22

            self.mouseOffset.x += (self.targetMouseOffset.x - self.mouseOffset.x) * 0.32
            self.mouseOffset.y += (self.targetMouseOffset.y - self.mouseOffset.y) * 0.32

            self.needsDisplay = true
        }

        blinkTimer = Timer.scheduledTimer(withTimeInterval: 3.4, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.isBlinking = true
            self.needsDisplay = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
                self.isBlinking = false
                self.needsDisplay = true
            }
        }

        audioCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refreshMusicPlayingStatus()
        }
        refreshMusicPlayingStatus()
    }

    private static let mediaBundlePrefixes: [String] = [
        "com.apple.Music",
        "com.spotify.client",
        "com.tencent.QQMusicMac",
        "com.netease.163music",
        "com.apple.Safari",
        "com.google.Chrome",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
        "com.colliderli.iina",
        "org.videolan.vlc",
    ]

    private func refreshMusicPlayingStatus() {
        let playing = Self.checkActiveMediaPlayback()
        if playing != isMusicPlaying {
            isMusicPlaying = playing
            needsDisplay = true
        }
    }

    private static func checkActiveMediaPlayback() -> Bool {
        var dictRef: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsByProcess(&dictRef) == kIOReturnSuccess,
              let dict = dictRef?.takeRetainedValue() as? [Int: [[String: Any]]] else {
            return false
        }

        let mediaPIDs = Set(
            NSWorkspace.shared.runningApplications.compactMap { app -> Int? in
                guard let bid = app.bundleIdentifier else { return nil }
                return mediaBundlePrefixes.contains(where: { bid.hasPrefix($0) }) ? Int(app.processIdentifier) : nil
            }
        )

        for (_, list) in dict {
            for item in list {
                let name = item[kIOPMAssertionNameKey as String] as? String ?? ""
                if name == "com.apple.Music.playback" || name.localizedCaseInsensitiveContains("Playing audio") {
                    return true
                }
                if name.contains(".context.preventuseridlesleep"),
                   let resources = item["Resources"] as? [String],
                   resources.contains(where: { $0.hasPrefix("audio-out") }),
                   let onBehalfPID = item["OnBehalfOfPID"] as? Int,
                   mediaPIDs.contains(onBehalfPID) {
                    return true
                }
            }
        }
        return false
    }

    func triggerKeyTap(keyCode: UInt16) {
        lastKeyboardTime = ProcessInfo.processInfo.systemUptime
        isUsingMouse = false
        let pos = keyCodeToPos[keyCode] ?? KeyPos(row: Int(keyCode) % 3, col: Int(keyCode) % 9)
        let useLeft: Bool
        if keyCode == 49 { // Spacebar alternates
            useLeft = nextAlternatingLeft
            nextAlternatingLeft.toggle()
        } else {
            useLeft = pos.col <= 4
        }
        tapPaw(left: useLeft, keyPos: pos)
    }

    func wakeFromIdle(updateMousePosition: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        lastKeyboardTime = now
        if updateMousePosition {
            lastMouseActivityTime = now
            isUsingMouse = true
            let loc = NSEvent.mouseLocation
            let screenFrame = NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let nx = ((loc.x - screenFrame.minX) / max(1, screenFrame.width)) * 2.0 - 1.0
            let ny = ((loc.y - screenFrame.minY) / max(1, screenFrame.height)) * 2.0 - 1.0
            targetMouseOffset = NSPoint(x: max(-1, min(1, nx)) * 4.5, y: max(-1, min(1, ny)) * 3.0)
        }
    }

    func triggerMouseTap() {
        wakeFromIdle(updateMousePosition: true)
        mouseButtonLit = true
        tapPaw(left: false, keyPos: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.11) { [weak self] in
            self?.mouseButtonLit = false
            self?.needsDisplay = true
        }
    }

    private func tapPaw(left: Bool, keyPos: KeyPos?) {
        bounceOffset = 3.2
        let now = ProcessInfo.processInfo.systemUptime
        recentTapTimes.append(now)
        let cutoff = now - 1.0
        recentTapTimes.removeAll { $0 < cutoff }

        if left {
            leftPawDown = true
            activeLeftKey = keyPos
            leftTimer?.invalidate()
            leftTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: false) { [weak self] _ in
                self?.leftPawDown = false
                self?.activeLeftKey = nil
                self?.needsDisplay = true
            }
        } else {
            rightPawDown = true
            activeRightKey = keyPos
            rightTimer?.invalidate()
            rightTimer = Timer.scheduledTimer(withTimeInterval: 0.11, repeats: false) { [weak self] _ in
                self?.rightPawDown = false
                self?.activeRightKey = nil
                self?.needsDisplay = true
            }
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)
        ctx.setAllowsAntialiasing(true)
        ctx.setShouldAntialias(true)

        let isSleeping = (ProcessInfo.processInfo.systemUptime - lastKeyboardTime) >= 20.0
        let breathY = isSleeping ? sin(breathPhase * 0.65) * 1.8 : sin(breathPhase) * 1.4
        let headBobY = isSleeping ? (breathY - 2.0) : (breathY - bounceOffset * 0.65)

        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / 260.0, y: bounds.height / 210.0)

        let activeHoliday = resolvedHoliday()
        if activeHoliday == .newYear {
            drawFireworks(in: ctx)
        }

        drawFrostedDesk(in: ctx)
        drawPomeranianBody(in: ctx, breathY: breathY, headBobY: headBobY, holiday: activeHoliday, sleeping: isSleeping)
        drawMechanicalKeyboard(in: ctx)
        drawDeskOrnaments(in: ctx)
        drawPaws(in: ctx, breathY: breathY)

        if isSleeping {
            drawSleepingZzz(in: ctx)
        }

        if isMusicPlaying {
            drawMusicNotes(in: ctx)
        }

        if needsPermissionBadge {
            drawPermissionHint(in: ctx)
        }

        ctx.restoreGState()
    }

    var onScaleDelta: ((CGFloat) -> Void)?

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY * 0.005
        if abs(delta) > 0.001 {
            onScaleDelta?(delta)
        }
    }

    // MARK: - Frosted Glass Desk
    private func drawFrostedDesk(in ctx: CGContext) {
        // Desk polygon (perspective trapezoid)
        let deskPath = NSBezierPath()
        deskPath.move(to: NSPoint(x: 16, y: 12))
        deskPath.line(to: NSPoint(x: 244, y: 12))
        deskPath.line(to: NSPoint(x: 226, y: 74))
        deskPath.line(to: NSPoint(x: 34, y: 74))
        deskPath.close()

        // Soft shadow under desk
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 8, color: NSColor.black.withAlphaComponent(0.32).cgColor)
        NSColor(calibratedRed: 0.13, green: 0.16, blue: 0.21, alpha: 0.62).setFill()
        deskPath.fill()
        ctx.restoreGState()

        // Subtle cool-gray glass sheen
        ctx.saveGState()
        deskPath.addClip()
        let sheen = NSGradient(colors: [
            NSColor(calibratedRed: 0.78, green: 0.85, blue: 0.94, alpha: 0.16),
            NSColor(calibratedRed: 0.55, green: 0.63, blue: 0.75, alpha: 0.04),
            NSColor(calibratedRed: 0.82, green: 0.88, blue: 0.96, alpha: 0.12)
        ])
        sheen?.draw(in: deskPath, angle: -22)
        ctx.restoreGState()

        // Frosted glass rim highlight
        NSColor(calibratedRed: 0.88, green: 0.92, blue: 0.97, alpha: 0.42).setStroke()
        deskPath.lineWidth = 1.25
        deskPath.stroke()
    }

    // MARK: - Desk Ornaments (Hongtashan Pack & Coffee Mug)
    private func drawDeskOrnaments(in ctx: CGContext) {
        // 1. Classic Hongtashan (红塔山) cigarette pack tilted on left side, covering headphone wire end
        ctx.saveGState()
        ctx.translateBy(x: 39, y: 26)
        ctx.rotate(by: -24 * .pi / 180)
        ctx.translateBy(x: -38, y: -33)

        let packShadow = NSBezierPath(roundedRect: NSRect(x: 31, y: 19, width: 17, height: 24), xRadius: 2, yRadius: 2)
        NSColor.black.withAlphaComponent(0.28).setFill()
        packShadow.fill()

        // White pack body
        let packRect = NSRect(x: 30, y: 21, width: 16, height: 24)
        let packBody = NSBezierPath(roundedRect: packRect, xRadius: 1.8, yRadius: 1.8)
        NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.93, alpha: 1.0).setFill()
        packBody.fill()

        // Crimson-red top cap band
        let redCap = NSBezierPath(roundedRect: NSRect(x: 30, y: 38, width: 16, height: 7), xRadius: 1.6, yRadius: 1.6)
        NSColor(calibratedRed: 0.78, green: 0.11, blue: 0.16, alpha: 1.0).setFill()
        redCap.fill()

        // Gold trim line
        let goldLine = NSBezierPath()
        goldLine.lineWidth = 1.0
        goldLine.move(to: NSPoint(x: 30.5, y: 38))
        goldLine.line(to: NSPoint(x: 45.5, y: 38))
        NSColor(calibratedRed: 0.84, green: 0.68, blue: 0.25, alpha: 1.0).setStroke()
        goldLine.stroke()

        // Iconic red pagoda/mountain emblem in center
        let emblem = NSBezierPath()
        emblem.move(to: NSPoint(x: 38, y: 34.5))
        emblem.line(to: NSPoint(x: 34, y: 27.5))
        emblem.line(to: NSPoint(x: 42, y: 27.5))
        emblem.close()
        NSColor(calibratedRed: 0.78, green: 0.11, blue: 0.16, alpha: 0.92).setFill()
        emblem.fill()

        // Subtle pack outline
        NSColor(calibratedWhite: 0.72, alpha: 0.6).setStroke()
        packBody.lineWidth = 0.7
        packBody.stroke()
        ctx.restoreGState()

        // 2. Coffee mug on right side of desk (beside mousepad)
        ctx.saveGState()
        let mugShadow = NSBezierPath(ovalIn: NSRect(x: 193, y: 27, width: 19, height: 7))
        NSColor.black.withAlphaComponent(0.28).setFill()
        mugShadow.fill()

        // Mug handle
        let handle = NSBezierPath()
        handle.lineWidth = 2.2
        handle.lineCapStyle = .round
        handle.move(to: NSPoint(x: 209, y: 43))
        handle.curve(to: NSPoint(x: 209, y: 34),
                     controlPoint1: NSPoint(x: 216, y: 43),
                     controlPoint2: NSPoint(x: 216, y: 34))
        NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0).setStroke()
        handle.stroke()

        // Mug body
        let mugBody = NSBezierPath(roundedRect: NSRect(x: 194, y: 29, width: 16, height: 17), xRadius: 3.5, yRadius: 3.5)
        NSColor(calibratedRed: 0.92, green: 0.94, blue: 0.97, alpha: 1.0).setFill()
        mugBody.fill()
        NSColor(calibratedRed: 0.70, green: 0.76, blue: 0.84, alpha: 0.6).setStroke()
        mugBody.lineWidth = 0.8
        mugBody.stroke()

        // Coffee rim & crema
        let rim = NSBezierPath(ovalIn: NSRect(x: 194, y: 42, width: 16, height: 6))
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).setFill()
        rim.fill()
        let coffee = NSBezierPath(ovalIn: NSRect(x: 196, y: 43, width: 12, height: 4))
        NSColor(calibratedRed: 0.30, green: 0.17, blue: 0.10, alpha: 1.0).setFill()
        coffee.fill()
        let foam = NSBezierPath(ovalIn: NSRect(x: 198.5, y: 44, width: 6.5, height: 2.0))
        NSColor(calibratedRed: 0.76, green: 0.56, blue: 0.38, alpha: 0.85).setFill()
        foam.fill()

        // Gentle animated rising steam
        for idx in 0..<2 {
            let xOff = CGFloat(idx) * 4.5
            let drift = sin(breathPhase * 1.4 + CGFloat(idx) * 1.8) * 1.6
            let steam = NSBezierPath()
            steam.lineWidth = 1.1
            steam.lineCapStyle = .round
            steam.move(to: NSPoint(x: 199.5 + xOff, y: 49))
            steam.curve(to: NSPoint(x: 199.5 + xOff + drift, y: 58),
                        controlPoint1: NSPoint(x: 197.5 + xOff - drift, y: 52),
                        controlPoint2: NSPoint(x: 201.5 + xOff + drift, y: 55))
            NSColor(calibratedWhite: 0.96, alpha: 0.48).setStroke()
            steam.stroke()
        }
        ctx.restoreGState()

        // 3. Mousepad & real-time moving mouse right next to the keyboard (oriented for the Pomeranian)
        ctx.saveGState()
        let padPath = NSBezierPath(roundedRect: NSRect(x: 159, y: 23, width: 24, height: 22), xRadius: 4, yRadius: 4)
        NSColor(calibratedRed: 0.18, green: 0.22, blue: 0.28, alpha: 0.78).setFill()
        padPath.fill()
        NSColor(calibratedRed: 0.75, green: 0.82, blue: 0.90, alpha: 0.28).setStroke()
        padPath.lineWidth = 0.8
        padPath.stroke()

        let mx = 165.5 + mouseOffset.x
        let my = 26.5 + mouseOffset.y
        ctx.translateBy(x: mx + 5.5, y: my + 7)
        ctx.rotate(by: -10 * .pi / 180)
        ctx.translateBy(x: -(mx + 5.5), y: -(my + 7))

        let mouseShadow = NSBezierPath(ovalIn: NSRect(x: mx + 1, y: my - 1.5, width: 11, height: 14))
        NSColor.black.withAlphaComponent(0.30).setFill()
        mouseShadow.fill()

        let mouseBody = NSBezierPath(roundedRect: NSRect(x: mx, y: my, width: 11, height: 14), xRadius: 5, yRadius: 5.5)
        NSColor(calibratedRed: 0.86, green: 0.89, blue: 0.94, alpha: 1.0).setFill()
        mouseBody.fill()
        NSColor(calibratedRed: 0.45, green: 0.52, blue: 0.62, alpha: 0.8).setStroke()
        mouseBody.lineWidth = 0.8
        mouseBody.stroke()

        // Buttons at the front/bottom (under Pomeranian's fingertips)
        if mouseButtonLit {
            let clickGlow = NSBezierPath(roundedRect: NSRect(x: mx + 1, y: my + 1, width: 9, height: 5.5), xRadius: 2.5, yRadius: 2.5)
            NSColor(calibratedRed: 0.56, green: 0.68, blue: 0.84, alpha: 0.9).setFill()
            clickGlow.fill()
        }
        let splitLine = NSBezierPath()
        splitLine.lineWidth = 0.7
        splitLine.move(to: NSPoint(x: mx + 5.5, y: my + 0.5))
        splitLine.line(to: NSPoint(x: mx + 5.5, y: my + 6))
        splitLine.move(to: NSPoint(x: mx + 1, y: my + 6))
        splitLine.line(to: NSPoint(x: mx + 10, y: my + 6))
        NSColor(calibratedRed: 0.45, green: 0.52, blue: 0.62, alpha: 0.65).setStroke()
        splitLine.stroke()
        ctx.restoreGState()
    }

    // MARK: - Cool Gray Frosted Mechanical Keyboard
    private func drawMechanicalKeyboard(in ctx: CGContext) {
        // Keyboard outer aluminum-frosted chassis (shifted slightly left to leave room for mouse right beside it)
        let kbPath = NSBezierPath()
        kbPath.move(to: NSPoint(x: 48, y: 24))
        kbPath.line(to: NSPoint(x: 155, y: 24))
        kbPath.line(to: NSPoint(x: 148, y: 56))
        kbPath.line(to: NSPoint(x: 55, y: 56))
        kbPath.close()

        NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.25, alpha: 0.88).setFill()
        kbPath.fill()

        NSColor(calibratedRed: 0.75, green: 0.82, blue: 0.90, alpha: 0.35).setStroke()
        kbPath.lineWidth = 1.0
        kbPath.stroke()

        // 3 rows of keycaps
        let rows = 3
        let cols = 9
        for r in 0..<rows {
            let t0 = CGFloat(r) / CGFloat(rows)
            let t1 = CGFloat(r + 1) / CGFloat(rows)
            let yBottom = 27 + t0 * 26
            let yTop = 27 + (t1 - 0.06) * 26
            let leftInset = 57 - t0 * 6
            let rightInset = 146 + t0 * 6
            let rowWidth = rightInset - leftInset
            let keyW = rowWidth / CGFloat(cols)

            for c in 0..<cols {
                let x0 = leftInset + CGFloat(c) * keyW + 1.2
                let x1 = leftInset + CGFloat(c + 1) * keyW - 1.2
                let keyRect = NSRect(x: x0, y: yBottom, width: x1 - x0, height: yTop - yBottom)
                let keyPath = NSBezierPath(roundedRect: keyRect, xRadius: 2.0, yRadius: 2.0)

                let curPos = KeyPos(row: r, col: c)
                let isLit = (activeLeftKey == curPos) || (activeRightKey == curPos)
                let isAccentKey = (r == 2 && c == 0) || (r == 0 && c == 8)

                if isLit {
                    NSColor(calibratedRed: 0.56, green: 0.68, blue: 0.84, alpha: 0.92).setFill()
                } else if isAccentKey {
                    NSColor(calibratedRed: 0.48, green: 0.58, blue: 0.72, alpha: 0.80).setFill()
                } else {
                    NSColor(calibratedRed: 0.25, green: 0.29, blue: 0.36, alpha: 0.88).setFill()
                }
                keyPath.fill()

                NSColor(calibratedRed: 0.85, green: 0.90, blue: 0.96, alpha: isLit ? 0.65 : 0.22).setStroke()
                keyPath.lineWidth = 0.6
                keyPath.stroke()
            }
        }
    }

    private func resolvedHoliday() -> HolidayMode {
        if holidayMode != .auto { return holidayMode }
        let now = Date()
        let greg = Calendar(identifier: .gregorian)
        let gm = greg.component(.month, from: now)
        let gd = greg.component(.day, from: now)

        // Christmas: Dec 24 - Dec 26
        if gm == 12 && (24...26).contains(gd) {
            return .christmas
        }
        // New Year: Dec 31 - Jan 2
        if (gm == 12 && gd == 31) || (gm == 1 && (1...2).contains(gd)) {
            return .newYear
        }
        // Chinese New Year: Lunar 12/29-30 through 1/7
        let lunar = Calendar(identifier: .chinese)
        let lm = lunar.component(.month, from: now)
        let ld = lunar.component(.day, from: now)
        if (lm == 12 && ld >= 29) || (lm == 1 && (1...7).contains(ld)) {
            return .chineseNewYear
        }
        return .none
    }

    // MARK: - Holiday Decorations
    private func drawFireworks(in ctx: CGContext) {
        let bursts: [(cx: CGFloat, cy: CGFloat, color: NSColor, offset: CGFloat, maxR: CGFloat)] = [
            (46, 168, NSColor(calibratedRed: 0.99, green: 0.80, blue: 0.35, alpha: 1.0), 0.0, 26),
            (214, 164, NSColor(calibratedRed: 0.98, green: 0.48, blue: 0.65, alpha: 1.0), 1.4, 24),
            (132, 186, NSColor(calibratedRed: 0.45, green: 0.86, blue: 0.98, alpha: 1.0), 2.7, 20),
        ]
        for b in bursts {
            let cycle = (breathPhase * 0.45 + b.offset).truncatingRemainder(dividingBy: 3.6)
            let progress = min(1.0, cycle / 2.2)
            let alpha = progress < 0.75 ? 0.92 : max(0.0, (1.0 - progress) / 0.25) * 0.92
            guard alpha > 0.03 else { continue }

            let rays = 12
            let r = 4.0 + progress * b.maxR
            for i in 0..<rays {
                let angle = (CGFloat(i) / CGFloat(rays)) * (.pi * 2)
                let x0 = b.cx + cos(angle) * (r * 0.35)
                let y0 = b.cy + sin(angle) * (r * 0.35)
                let x1 = b.cx + cos(angle) * r
                let y1 = b.cy + sin(angle) * r

                let ray = NSBezierPath()
                ray.lineWidth = 1.6
                ray.lineCapStyle = .round
                ray.move(to: NSPoint(x: x0, y: y0))
                ray.line(to: NSPoint(x: x1, y: y1))
                b.color.withAlphaComponent(alpha).setStroke()
                ray.stroke()

                let spark = NSBezierPath(ovalIn: NSRect(x: x1 - 1.3, y: y1 - 1.3, width: 2.6, height: 2.6))
                NSColor.white.withAlphaComponent(alpha * 0.9).setFill()
                spark.fill()
            }
        }
    }

    private func drawSantaHat(in ctx: CGContext) {
        // Red felt cone tilted jauntily to the right
        let hat = NSBezierPath()
        hat.move(to: NSPoint(x: 92, y: 158))
        hat.curve(to: NSPoint(x: 162, y: 192),
                  controlPoint1: NSPoint(x: 108, y: 196),
                  controlPoint2: NSPoint(x: 142, y: 204))
        hat.curve(to: NSPoint(x: 176, y: 176),
                  controlPoint1: NSPoint(x: 170, y: 188),
                  controlPoint2: NSPoint(x: 175, y: 182))
        hat.curve(to: NSPoint(x: 166, y: 158),
                  controlPoint1: NSPoint(x: 170, y: 168),
                  controlPoint2: NSPoint(x: 168, y: 162))
        hat.close()
        NSColor(calibratedRed: 0.84, green: 0.15, blue: 0.18, alpha: 1.0).setFill()
        hat.fill()

        // Fluffy white brim
        let brim = NSBezierPath(roundedRect: NSRect(x: 88, y: 152, width: 84, height: 14), xRadius: 7, yRadius: 7)
        NSColor(calibratedRed: 0.97, green: 0.98, blue: 0.99, alpha: 1.0).setFill()
        brim.fill()
        NSColor(calibratedRed: 0.82, green: 0.86, blue: 0.90, alpha: 0.7).setStroke()
        brim.lineWidth = 0.8
        brim.stroke()

        // Fluffy white pom-pom
        let pom = NSBezierPath(ovalIn: NSRect(x: 169, y: 170, width: 14, height: 14))
        NSColor(calibratedRed: 0.98, green: 0.98, blue: 1.0, alpha: 1.0).setFill()
        pom.fill()
    }

    private func drawRedScarf(in ctx: CGContext, breathY: CGFloat) {
        let scarfRed = NSColor(calibratedRed: 0.80, green: 0.11, blue: 0.16, alpha: 1.0)
        let scarfDark = NSColor(calibratedRed: 0.62, green: 0.08, blue: 0.12, alpha: 1.0)
        let goldTrim = NSColor(calibratedRed: 0.95, green: 0.77, blue: 0.30, alpha: 1.0)

        // Hanging scarf tail on the right chest
        let tail = NSBezierPath(roundedRect: NSRect(x: 138, y: 54 + breathY * 0.5, width: 16, height: 28), xRadius: 4, yRadius: 4)
        scarfDark.setFill()
        tail.fill()

        let tailTrim = NSBezierPath()
        tailTrim.lineWidth = 1.6
        tailTrim.move(to: NSPoint(x: 140, y: 59 + breathY * 0.5))
        tailTrim.line(to: NSPoint(x: 152, y: 59 + breathY * 0.5))
        goldTrim.setStroke()
        tailTrim.stroke()

        // Main neck wrap
        let wrap = NSBezierPath()
        wrap.move(to: NSPoint(x: 86, y: 84 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 174, y: 84 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 108, y: 72 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 152, y: 72 + breathY * 0.5))
        wrap.line(to: NSPoint(x: 170, y: 95 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 90, y: 95 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 150, y: 84 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 110, y: 84 + breathY * 0.5))
        wrap.close()
        scarfRed.setFill()
        wrap.fill()

        // Center knot
        let knot = NSBezierPath(roundedRect: NSRect(x: 136, y: 74 + breathY * 0.5, width: 18, height: 13), xRadius: 5, yRadius: 5)
        scarfRed.setFill()
        knot.fill()
        goldTrim.withAlphaComponent(0.75).setStroke()
        knot.lineWidth = 0.9
        knot.stroke()
    }

    private func drawMusicNotes(in ctx: CGContext) {
        let notes: [(symbol: String, xBase: CGFloat, yBase: CGFloat, phaseOffset: CGFloat, color: NSColor)] = [
            ("♪", 54, 126, 0.0, NSColor(calibratedRed: 0.58, green: 0.78, blue: 0.98, alpha: 1.0)),
            ("♫", 40, 134, 1.3, NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.42, alpha: 1.0)),
            ("♪", 204, 128, 2.2, NSColor(calibratedRed: 0.96, green: 0.65, blue: 0.82, alpha: 1.0)),
        ]
        for n in notes {
            let cycle = (breathPhase * 0.55 + n.phaseOffset).truncatingRemainder(dividingBy: 3.2)
            let t = cycle / 3.2
            let alpha = t < 0.2 ? (t / 0.2) : (t > 0.72 ? max(0.0, (1.0 - t) / 0.28) : 1.0)
            guard alpha > 0.02 else { continue }

            let y = n.yBase + t * 38
            let x = n.xBase + sin(t * .pi * 2.5) * 4.5
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13.5, weight: .bold),
                .foregroundColor: n.color.withAlphaComponent(alpha * 0.95)
            ]
            NSAttributedString(string: n.symbol, attributes: attrs).draw(at: NSPoint(x: x, y: y))
        }
    }

    private func drawSleepingZzz(in ctx: CGContext) {
        let items: [(char: String, size: CGFloat, phaseOffset: CGFloat, xBase: CGFloat)] = [
            ("z", 10.5, 0.0, 174),
            ("z", 13.0, 1.1, 183),
            ("Z", 15.5, 2.2, 193),
        ]
        for item in items {
            let cycle = (breathPhase * 0.42 + item.phaseOffset).truncatingRemainder(dividingBy: 3.3)
            let t = cycle / 3.3
            let alpha = t < 0.2 ? (t / 0.2) : (t > 0.75 ? max(0.0, (1.0 - t) / 0.25) : 1.0)
            guard alpha > 0.02 else { continue }

            let y = 154 + t * 34
            let x = item.xBase + sin(t * .pi * 2) * 2.5
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: item.size, weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.78, green: 0.87, blue: 0.98, alpha: alpha * 0.92)
            ]
            NSAttributedString(string: item.char, attributes: attrs).draw(at: NSPoint(x: x, y: y))
        }
    }

    // MARK: - Black & Gold Pomeranian + Wired Headphones
    private func drawPomeranianBody(in ctx: CGContext, breathY: CGFloat, headBobY: CGFloat, holiday: HolidayMode, sleeping: Bool) {
        let furBlack = NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.14, alpha: 1.0)
        let furCharcoal = NSColor(calibratedRed: 0.17, green: 0.17, blue: 0.21, alpha: 1.0)
        let furGold = NSColor(calibratedRed: 0.87, green: 0.62, blue: 0.27, alpha: 1.0)
        let furGoldLight = NSColor(calibratedRed: 0.94, green: 0.75, blue: 0.43, alpha: 1.0)

        // Fluffy body behind desk
        let bodyRect = NSRect(x: 78, y: 52 + breathY * 0.5, width: 104, height: 74)
        let bodyPath = NSBezierPath(ovalIn: bodyRect)
        furBlack.setFill()
        bodyPath.fill()

        // Fluffy golden-tan chest ruff
        let ruffPath = NSBezierPath()
        ruffPath.move(to: NSPoint(x: 96, y: 74 + breathY * 0.5))
        ruffPath.curve(to: NSPoint(x: 130, y: 58 + breathY * 0.5),
                       controlPoint1: NSPoint(x: 105, y: 60 + breathY * 0.5),
                       controlPoint2: NSPoint(x: 118, y: 56 + breathY * 0.5))
        ruffPath.curve(to: NSPoint(x: 164, y: 74 + breathY * 0.5),
                       controlPoint1: NSPoint(x: 142, y: 56 + breathY * 0.5),
                       controlPoint2: NSPoint(x: 155, y: 60 + breathY * 0.5))
        ruffPath.curve(to: NSPoint(x: 96, y: 74 + breathY * 0.5),
                       controlPoint1: NSPoint(x: 145, y: 86 + breathY * 0.5),
                       controlPoint2: NSPoint(x: 115, y: 86 + breathY * 0.5))
        furGold.setFill()
        ruffPath.fill()

        // Head group with subtle bob
        ctx.saveGState()
        ctx.translateBy(x: 0, y: headBobY)

        // Pointed fluffy Pomeranian ears (drawn behind head)
        drawEar(left: true, furBlack: furBlack, furGold: furGoldLight)
        drawEar(left: false, furBlack: furBlack, furGold: furGoldLight)

        // Fluffy round Pomeranian head (with cheek tufts)
        let headPath = NSBezierPath(ovalIn: NSRect(x: 78, y: 82, width: 104, height: 86))
        furBlack.setFill()
        headPath.fill()

        // Left & right fluffy cheek puffs
        let leftTuft = NSBezierPath(ovalIn: NSRect(x: 70, y: 92, width: 32, height: 34))
        let rightTuft = NSBezierPath(ovalIn: NSRect(x: 158, y: 92, width: 32, height: 34))
        furCharcoal.setFill()
        leftTuft.fill()
        rightTuft.fill()

        // Subtle head fur highlight
        let crownHighlight = NSBezierPath(ovalIn: NSRect(x: 98, y: 146, width: 64, height: 16))
        NSColor(calibratedWhite: 1.0, alpha: 0.05).setFill()
        crownHighlight.fill()

        // Signature Black & Tan golden-tan cheek markings
        let leftCheek = NSBezierPath(ovalIn: NSRect(x: 84, y: 93, width: 24, height: 22))
        let rightCheek = NSBezierPath(ovalIn: NSRect(x: 152, y: 93, width: 24, height: 22))
        furGold.setFill()
        leftCheek.fill()
        rightCheek.fill()

        // Golden-tan muzzle
        let muzzle = NSBezierPath(ovalIn: NSRect(x: 112, y: 90, width: 36, height: 25))
        furGoldLight.setFill()
        muzzle.fill()

        // Signature Black & Tan eyebrow dots! (八字眉 when typing super fast)
        let recentCount = recentTapTimes.count
        let isSweating = recentCount >= 8
        if isSweating {
            ctx.saveGState()
            let leftBrow = NSBezierPath(ovalIn: NSRect(x: -6, y: -3.5, width: 12, height: 7))
            var tLeft = AffineTransform(translationByX: 107, byY: 136)
            tLeft.rotate(byDegrees: 24)
            leftBrow.transform(using: tLeft)
            furGold.setFill()
            leftBrow.fill()

            let rightBrow = NSBezierPath(ovalIn: NSRect(x: -6, y: -3.5, width: 12, height: 7))
            var tRight = AffineTransform(translationByX: 153, byY: 136)
            tRight.rotate(byDegrees: -24)
            rightBrow.transform(using: tRight)
            furGold.setFill()
            rightBrow.fill()
            ctx.restoreGState()
        } else {
            let leftBrow = NSBezierPath(ovalIn: NSRect(x: 101, y: 132, width: 12, height: 8))
            let rightBrow = NSBezierPath(ovalIn: NSRect(x: 147, y: 132, width: 12, height: 8))
            furGold.setFill()
            leftBrow.fill()
            rightBrow.fill()
        }

        // Eyes
        drawEye(cx: 107, cy: 121, blinking: isBlinking, sleeping: sleeping)
        drawEye(cx: 153, cy: 121, blinking: isBlinking, sleeping: sleeping)

        // Cute shiny button nose
        let nose = NSBezierPath(ovalIn: NSRect(x: 125.5, y: 105, width: 9, height: 7))
        NSColor(calibratedRed: 0.06, green: 0.06, blue: 0.08, alpha: 1.0).setFill()
        nose.fill()
        let noseShine = NSBezierPath(ovalIn: NSRect(x: 127.5, y: 109, width: 3, height: 2))
        NSColor(calibratedWhite: 1.0, alpha: 0.55).setFill()
        noseShine.fill()

        // Mouth (:3 or excited open mouth when typing fast)
        NSColor(calibratedRed: 0.14, green: 0.09, blue: 0.07, alpha: 1.0).setStroke()
        let mouth = NSBezierPath()
        mouth.lineWidth = 1.6
        mouth.lineCapStyle = .round
        mouth.move(to: NSPoint(x: 130, y: 105))
        mouth.line(to: NSPoint(x: 130, y: 101))
        mouth.move(to: NSPoint(x: 122, y: 100))
        mouth.curve(to: NSPoint(x: 130, y: 101),
                    controlPoint1: NSPoint(x: 124, y: 97),
                    controlPoint2: NSPoint(x: 128, y: 97))
        mouth.curve(to: NSPoint(x: 138, y: 100),
                    controlPoint1: NSPoint(x: 132, y: 97),
                    controlPoint2: NSPoint(x: 136, y: 97))
        mouth.stroke()

        if recentCount >= 4 {
            let tongue = NSBezierPath(ovalIn: NSRect(x: 126.5, y: 92.5, width: 7, height: 6))
            NSColor(calibratedRed: 0.94, green: 0.48, blue: 0.52, alpha: 1.0).setFill()
            tongue.fill()
        }

        // Sweat drops when typing super fast
        if isSweating {
            drawSweatDrop(x: 168, y: 144 - abs(sin(breathPhase * 2.2)) * 5, scale: 1.0)
            drawSweatDrop(x: 90, y: 148 - abs(cos(breathPhase * 2.0)) * 4, scale: 0.8)
        }

        // Wired Headphones
        drawWiredHeadphones(in: ctx)

        if holiday == .christmas {
            drawSantaHat(in: ctx)
        }

        ctx.restoreGState()

        if holiday == .chineseNewYear {
            drawRedScarf(in: ctx, breathY: breathY)
        }
    }

    private func drawSweatDrop(x: CGFloat, y: CGFloat, scale: CGFloat) {
        let drop = NSBezierPath()
        drop.move(to: NSPoint(x: x, y: y + 9 * scale))
        drop.curve(to: NSPoint(x: x + 5 * scale, y: y - 2 * scale),
                   controlPoint1: NSPoint(x: x + 3.5 * scale, y: y + 4 * scale),
                   controlPoint2: NSPoint(x: x + 5 * scale, y: y + 0.5 * scale))
        drop.curve(to: NSPoint(x: x - 5 * scale, y: y - 2 * scale),
                   controlPoint1: NSPoint(x: x + 5 * scale, y: y - 6 * scale),
                   controlPoint2: NSPoint(x: x - 5 * scale, y: y - 6 * scale))
        drop.curve(to: NSPoint(x: x, y: y + 9 * scale),
                   controlPoint1: NSPoint(x: x - 5 * scale, y: y + 0.5 * scale),
                   controlPoint2: NSPoint(x: x - 3.5 * scale, y: y + 4 * scale))
        drop.close()

        NSColor(calibratedRed: 0.49, green: 0.83, blue: 0.98, alpha: 0.92).setFill()
        drop.fill()
        NSColor(calibratedWhite: 1.0, alpha: 0.75).setStroke()
        drop.lineWidth = 0.8
        drop.stroke()

        let shine = NSBezierPath(ovalIn: NSRect(x: x - 2.2 * scale, y: y - 1.5 * scale, width: 2.0 * scale, height: 3.0 * scale))
        NSColor.white.setFill()
        shine.fill()
    }

    private func drawEar(left: Bool, furBlack: NSColor, furGold: NSColor) {
        let outer = NSBezierPath()
        let inner = NSBezierPath()
        if left {
            outer.move(to: NSPoint(x: 84, y: 146))
            outer.curve(to: NSPoint(x: 92, y: 186),
                        controlPoint1: NSPoint(x: 78, y: 165),
                        controlPoint2: NSPoint(x: 83, y: 184))
            outer.curve(to: NSPoint(x: 114, y: 158),
                        controlPoint1: NSPoint(x: 101, y: 186),
                        controlPoint2: NSPoint(x: 110, y: 172))
            outer.close()

            inner.move(to: NSPoint(x: 90, y: 152))
            inner.line(to: NSPoint(x: 93, y: 176))
            inner.line(to: NSPoint(x: 107, y: 158))
            inner.close()
        } else {
            outer.move(to: NSPoint(x: 176, y: 146))
            outer.curve(to: NSPoint(x: 168, y: 186),
                        controlPoint1: NSPoint(x: 182, y: 165),
                        controlPoint2: NSPoint(x: 177, y: 184))
            outer.curve(to: NSPoint(x: 146, y: 158),
                        controlPoint1: NSPoint(x: 159, y: 186),
                        controlPoint2: NSPoint(x: 150, y: 172))
            outer.close()

            inner.move(to: NSPoint(x: 170, y: 152))
            inner.line(to: NSPoint(x: 167, y: 176))
            inner.line(to: NSPoint(x: 153, y: 158))
            inner.close()
        }
        furBlack.setFill()
        outer.fill()
        furGold.setFill()
        inner.fill()
    }

    private func drawEye(cx: CGFloat, cy: CGFloat, blinking: Bool, sleeping: Bool) {
        if sleeping {
            let sleepEye = NSBezierPath()
            sleepEye.lineWidth = 2.0
            sleepEye.lineCapStyle = .round
            sleepEye.move(to: NSPoint(x: cx - 6, y: cy + 1))
            sleepEye.curve(to: NSPoint(x: cx + 6, y: cy + 1),
                           controlPoint1: NSPoint(x: cx - 3, y: cy - 4),
                           controlPoint2: NSPoint(x: cx + 3, y: cy - 4))
            NSColor(calibratedWhite: 0.92, alpha: 0.92).setStroke()
            sleepEye.stroke()
            return
        }

        if blinking {
            let blink = NSBezierPath()
            blink.lineWidth = 2.0
            blink.lineCapStyle = .round
            blink.move(to: NSPoint(x: cx - 6, y: cy))
            blink.curve(to: NSPoint(x: cx + 6, y: cy),
                        controlPoint1: NSPoint(x: cx - 3, y: cy + 4),
                        controlPoint2: NSPoint(x: cx + 3, y: cy + 4))
            NSColor(calibratedWhite: 0.92, alpha: 0.9).setStroke()
            blink.stroke()
            return
        }

        let eye = NSBezierPath(ovalIn: NSRect(x: cx - 6.5, y: cy - 6.5, width: 13, height: 13))
        NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.06, alpha: 1.0).setFill()
        eye.fill()

        // Subtle rim so black eye stands out cleanly against black fur
        NSColor(calibratedRed: 0.35, green: 0.32, blue: 0.30, alpha: 0.5).setStroke()
        eye.lineWidth = 0.7
        eye.stroke()

        let shineBig = NSBezierPath(ovalIn: NSRect(x: cx - 3.2, y: cy + 1.0, width: 4.5, height: 4.5))
        NSColor.white.setFill()
        shineBig.fill()

        let shineSmall = NSBezierPath(ovalIn: NSRect(x: cx + 1.6, y: cy - 3.2, width: 2.2, height: 2.2))
        NSColor(calibratedWhite: 1.0, alpha: 0.85).setFill()
        shineSmall.fill()
    }

    private func drawWiredHeadphones(in ctx: CGContext) {
        // Crisp white headband curving over the head
        let band = NSBezierPath()
        band.lineWidth = 4.2
        band.lineCapStyle = .round
        band.move(to: NSPoint(x: 74, y: 122))
        band.curve(to: NSPoint(x: 186, y: 122),
                   controlPoint1: NSPoint(x: 78, y: 178),
                   controlPoint2: NSPoint(x: 182, y: 178))
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.98).setStroke()
        band.stroke()

        // White earcups with soft cool-gray outline
        let leftCup = NSBezierPath(roundedRect: NSRect(x: 68, y: 102, width: 14, height: 28), xRadius: 6, yRadius: 6)
        let rightCup = NSBezierPath(roundedRect: NSRect(x: 178, y: 102, width: 14, height: 28), xRadius: 6, yRadius: 6)
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).setFill()
        leftCup.fill()
        rightCup.fill()

        NSColor(calibratedRed: 0.72, green: 0.77, blue: 0.84, alpha: 0.85).setStroke()
        leftCup.lineWidth = 1.2
        rightCup.lineWidth = 1.2
        leftCup.stroke()
        rightCup.stroke()

        // White wired cable draping from left earcup down to desk
        let wire = NSBezierPath()
        wire.lineWidth = 1.8
        wire.lineCapStyle = .round
        wire.move(to: NSPoint(x: 73, y: 103))
        wire.curve(to: NSPoint(x: 42, y: 42),
                   controlPoint1: NSPoint(x: 64, y: 82),
                   controlPoint2: NSPoint(x: 48, y: 66))
        wire.curve(to: NSPoint(x: 36, y: 18),
                   controlPoint1: NSPoint(x: 38, y: 30),
                   controlPoint2: NSPoint(x: 36, y: 24))
        NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.98, alpha: 0.94).setStroke()
        wire.stroke()
    }

    // MARK: - Fluffy Black & Gold Paws
    private func drawPaws(in ctx: CGContext, breathY: CGFloat) {
        drawSinglePaw(isLeft: true, progress: leftPawProgress, mouseBlend: 0, breathY: breathY)
        drawSinglePaw(isLeft: false, progress: rightPawProgress, mouseBlend: rightPawMouseBlend, breathY: breathY)
    }

    private func drawSinglePaw(isLeft: Bool, progress: CGFloat, mouseBlend: CGFloat, breathY: CGFloat) {
        let furBlack = NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.15, alpha: 1.0)
        let furGold = NSColor(calibratedRed: 0.90, green: 0.67, blue: 0.34, alpha: 1.0)

        let startX: CGFloat = isLeft ? 94 : 166
        let startY: CGFloat = 76 + breathY * 0.5

        let kbTipX: CGFloat = isLeft ? (88 + progress * 7) : (144 - progress * 6)
        let kbTipY: CGFloat = (63 + breathY) - progress * 20

        let mouseTipX: CGFloat = 171 + mouseOffset.x
        let mouseTipY: CGFloat = (36.5 - progress * 4.5) + mouseOffset.y

        let tipX = kbTipX + (mouseTipX - kbTipX) * mouseBlend
        let tipY = kbTipY + (mouseTipY - kbTipY) * mouseBlend

        // Arm/paw stroke
        let arm = NSBezierPath()
        arm.lineWidth = 15.0
        arm.lineCapStyle = .round
        arm.move(to: NSPoint(x: startX, y: startY))
        arm.line(to: NSPoint(x: tipX, y: tipY))
        furBlack.setStroke()
        arm.stroke()

        // Golden-tan fluffy paw mitten tip
        let tipRect = NSRect(x: tipX - 8.5, y: tipY - 7.5, width: 17, height: 15)
        let tip = NSBezierPath(ovalIn: tipRect)
        furGold.setFill()
        tip.fill()

        // Subtle paw outline
        NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.10, alpha: 0.35).setStroke()
        tip.lineWidth = 0.8
        tip.stroke()
    }

    private func drawPermissionHint(in ctx: CGContext) {
        let badgeRect = NSRect(x: 42, y: 186, width: 176, height: 18)
        let badge = NSBezierPath(roundedRect: badgeRect, xRadius: 9, yRadius: 9)
        NSColor(calibratedRed: 0.12, green: 0.15, blue: 0.20, alpha: 0.85).setFill()
        badge.fill()
        NSColor(calibratedRed: 0.90, green: 0.67, blue: 0.34, alpha: 0.7).setStroke()
        badge.lineWidth = 0.8
        badge.stroke()

        let text = "请在「辅助功能」中授权以监听按键"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 9.5, weight: .medium),
            .foregroundColor: NSColor(calibratedWhite: 0.95, alpha: 0.95)
        ]
        let str = NSAttributedString(string: text, attributes: attrs)
        let size = str.size()
        str.draw(at: NSPoint(x: badgeRect.midX - size.width / 2, y: badgeRect.midY - size.height / 2))
    }
}

// MARK: - App Delegate
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    var pomView: BongoPomView!
    var statusItem: NSStatusItem!
    var clickThroughItem: NSMenuItem!
    var toggleVisibleItem: NSMenuItem!
    var currentScale: CGFloat = 1.0
    var permissionTimer: Timer?
    var globalKeyMonitor: Any?
    var globalMouseMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupWindow()
        setupStatusBar()
        setupEventMonitors()
        checkAccessibilityPermission()
    }

    private func setupWindow() {
        let width: CGFloat = 260
        let height: CGFloat = 210
        let frame = defaultBottomRightFrame(width: width, height: height)

        window = NSWindow(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true

        pomView = BongoPomView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        pomView.autoresizingMask = [.width, .height]
        pomView.onScaleDelta = { [weak self] delta in
            guard let self = self else { return }
            self.applyScale(self.currentScale + delta)
        }
        window.contentView = pomView
        window.orderFrontRegardless()
    }

    private func applyScale(_ newScale: CGFloat) {
        let clamped = min(2.0, max(0.55, newScale))
        guard abs(clamped - currentScale) > 0.005 else { return }
        currentScale = clamped
        let newW = round(260.0 * currentScale)
        let newH = round(210.0 * currentScale)
        let oldFrame = window.frame
        // Anchor at bottom-right so it stays nicely in the corner
        let newFrame = NSRect(
            x: oldFrame.maxX - newW,
            y: oldFrame.minY,
            width: newW,
            height: newH
        )
        window.setFrame(newFrame, display: true)
    }

    private func defaultBottomRightFrame(width: CGFloat, height: CGFloat) -> NSRect {
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        return NSRect(
            x: visible.maxX - width - 20,
            y: visible.minY + 12,
            width: width,
            height: height
        )
    }

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.title = "🐶"
        statusItem.button?.toolTip = "My Bongo Pom (黑金博美)"

        let menu = NSMenu()
        toggleVisibleItem = NSMenuItem(title: "隐藏博美", action: #selector(toggleVisible), keyEquivalent: "h")
        toggleVisibleItem.target = self
        menu.addItem(toggleVisibleItem)

        clickThroughItem = NSMenuItem(title: "鼠标穿透（防误触）", action: #selector(toggleClickThrough), keyEquivalent: "t")
        clickThroughItem.target = self
        menu.addItem(clickThroughItem)

        let resetItem = NSMenuItem(title: "重置到右下角", action: #selector(resetPosition), keyEquivalent: "r")
        resetItem.target = self
        menu.addItem(resetItem)

        let sizeMenuItem = NSMenuItem(title: "缩放大小", action: nil, keyEquivalent: "")
        let sizeSubmenu = NSMenu()
        for (title, scale) in [("极小 (70%)", 0.70), ("小 (85%)", 0.85), ("默认 (100%)", 1.0), ("大 (125%)", 1.25), ("超大 (150%)", 1.50)] {
            let item = NSMenuItem(title: title, action: #selector(selectScale(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: scale)
            sizeSubmenu.addItem(item)
        }
        sizeMenuItem.submenu = sizeSubmenu
        menu.addItem(sizeMenuItem)

        let holidayMenuItem = NSMenuItem(title: "节日装扮", action: nil, keyEquivalent: "")
        let holidaySubmenu = NSMenu()
        let holidays: [(String, HolidayMode)] = [
            ("自动检测（当前节日）", .auto),
            ("圣诞节（圣诞帽）", .christmas),
            ("跨年（背景烟花）", .newYear),
            ("中国新年（红围巾）", .chineseNewYear),
            ("无装扮（日常）", .none),
        ]
        for (title, mode) in holidays {
            let item = NSMenuItem(title: title, action: #selector(selectHoliday(_:)), keyEquivalent: "")
            item.target = self
            item.tag = mode.rawValue
            item.state = (mode == .auto) ? .on : .off
            holidaySubmenu.addItem(item)
        }
        holidayMenuItem.submenu = holidaySubmenu
        menu.addItem(holidayMenuItem)

        menu.addItem(NSMenuItem.separator())

        let permItem = NSMenuItem(title: "打开「辅助功能」权限设置", action: #selector(openAccessibilitySettings), keyEquivalent: "")
        permItem.target = self
        menu.addItem(permItem)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(title: "退出 MyBongoPom", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func setupEventMonitors() {
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            DispatchQueue.main.async {
                self?.pomView.triggerKeyTap(keyCode: event.keyCode)
            }
        }
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.pomView.triggerMouseTap()
            }
        }
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .scrollWheel]) { [weak self] _ in
            DispatchQueue.main.async {
                self?.pomView.wakeFromIdle(updateMousePosition: true)
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            if event.type == .keyDown {
                self?.pomView.triggerKeyTap(keyCode: event.keyCode)
            } else {
                self?.pomView.triggerMouseTap()
            }
            return event
        }
    }

    private func checkAccessibilityPermission() {
        let trusted = AXIsProcessTrusted()
        pomView.needsPermissionBadge = !trusted
        pomView.needsDisplay = true

        if !trusted {
            let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            _ = AXIsProcessTrustedWithOptions(options)

            permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] timer in
                guard let self = self else { return }
                if AXIsProcessTrusted() {
                    self.pomView.needsPermissionBadge = false
                    self.pomView.needsDisplay = true
                    timer.invalidate()
                    // Re-register global monitors once trusted
                    if let km = self.globalKeyMonitor { NSEvent.removeMonitor(km) }
                    if let mm = self.globalMouseMonitor { NSEvent.removeMonitor(mm) }
                    self.setupEventMonitors()
                }
            }
        }
    }

    @objc private func toggleVisible() {
        if window.isVisible {
            window.orderOut(nil)
            toggleVisibleItem.title = "显示博美"
        } else {
            window.orderFrontRegardless()
            toggleVisibleItem.title = "隐藏博美"
        }
    }

    @objc private func toggleClickThrough() {
        window.ignoresMouseEvents.toggle()
        clickThroughItem.state = window.ignoresMouseEvents ? .on : .off
    }

    @objc private func selectHoliday(_ sender: NSMenuItem) {
        guard let mode = HolidayMode(rawValue: sender.tag) else { return }
        pomView.holidayMode = mode
        pomView.needsDisplay = true
        if let items = sender.menu?.items {
            for item in items {
                item.state = (item.tag == mode.rawValue) ? .on : .off
            }
        }
    }

    @objc private func selectScale(_ sender: NSMenuItem) {
        if let num = sender.representedObject as? NSNumber {
            applyScale(CGFloat(num.doubleValue))
        }
    }

    @objc private func resetPosition() {
        let frame = defaultBottomRightFrame(width: window.frame.width, height: window.frame.height)
        window.setFrame(frame, display: true)
    }

    @objc private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
