import Cocoa
import ApplicationServices
import IOKit.pwr_mgt

// MARK: - Key Code to Single Keycap (row, col) Mapping
struct KeyPos: Equatable {
    let row: Int
    let col: Int
}

private let keyCodeToPos: [UInt16: KeyPos] = [
    // Number / Esc row (row 0, farthest from Pomeranian)
    53: KeyPos(row: 0, col: 0), 48: KeyPos(row: 0, col: 0), 18: KeyPos(row: 0, col: 0), 12: KeyPos(row: 0, col: 0),
    19: KeyPos(row: 0, col: 1), 13: KeyPos(row: 0, col: 1),
    20: KeyPos(row: 0, col: 2), 14: KeyPos(row: 0, col: 2),
    21: KeyPos(row: 0, col: 3), 15: KeyPos(row: 0, col: 3),
    23: KeyPos(row: 0, col: 4), 22: KeyPos(row: 0, col: 4), 17: KeyPos(row: 0, col: 4), 16: KeyPos(row: 0, col: 4),
    26: KeyPos(row: 0, col: 5), 32: KeyPos(row: 0, col: 5),
    28: KeyPos(row: 0, col: 6), 34: KeyPos(row: 0, col: 6),
    25: KeyPos(row: 0, col: 7), 31: KeyPos(row: 0, col: 7),
    29: KeyPos(row: 0, col: 8), 35: KeyPos(row: 0, col: 8), 51: KeyPos(row: 0, col: 8),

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

    // Spacebar / bottom row (row 2, closest to Pomeranian)
    56: KeyPos(row: 2, col: 0), 6: KeyPos(row: 2, col: 0),
    7: KeyPos(row: 2, col: 1),
    8: KeyPos(row: 2, col: 2),
    9: KeyPos(row: 2, col: 3),
    49: KeyPos(row: 2, col: 4), 11: KeyPos(row: 2, col: 4),
    45: KeyPos(row: 2, col: 5),
    46: KeyPos(row: 2, col: 6),
    43: KeyPos(row: 2, col: 7), 47: KeyPos(row: 2, col: 7),
    44: KeyPos(row: 2, col: 8), 60: KeyPos(row: 2, col: 8),
    123: KeyPos(row: 2, col: 8), 124: KeyPos(row: 2, col: 8), 125: KeyPos(row: 2, col: 8), 126: KeyPos(row: 2, col: 8),
]

enum HolidayMode: Int {
    case auto = 0
    case none = 1
    case christmas = 2
    case newYear = 3
    case chineseNewYear = 4
    case halloween = 5
}

enum RenderStyle: Int {
    case pixel = 0
    case vector = 1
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
    var happyUntil: TimeInterval = 0
    var isAntiTouchEnabled = false
    var needsPermissionBadge = false
    var holidayMode: HolidayMode = .auto
    var renderStyle: RenderStyle = .pixel

    private var leftTimer: Timer?
    private var rightTimer: Timer?
    private var animTimer: Timer?
    private var blinkTimer: Timer?
    private var audioCheckTimer: Timer?
    private var nextAlternatingLeft = true
    private var lastHeadPatX: CGFloat?
    private var lastHeadPatDir: Int = 0
    private var headPatScore: Int = 0
    private var lastHeadPatMoveTime: TimeInterval = 0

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

        audioCheckTimer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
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

    func cancelHappy() {
        happyUntil = 0
        lastHeadPatX = nil
        lastHeadPatDir = 0
        headPatScore = 0
    }

    func wakeFromIdle(updateMousePosition: Bool = false, windowFrame: NSRect? = nil) {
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

            // Head-patting detection (disabled when anti-touch / click-through mode is active)
            if !isAntiTouchEnabled, let wf = windowFrame, wf.width > 0, wf.height > 0 {
                if now - lastHeadPatMoveTime > 0.55 {
                    headPatScore = 0
                }
                lastHeadPatMoveTime = now
                let ux = (loc.x - wf.minX) / wf.width
                let uy = (loc.y - wf.minY) / wf.height // AppKit: 0 = bottom, 1 = top
                let onHead = ux >= 0.26 && ux <= 0.74 && uy >= 0.40 && uy <= 0.88
                if onHead {
                    if let prevX = lastHeadPatX {
                        let dx = loc.x - prevX
                        if abs(dx) > 3.0 {
                            let dir = dx > 0 ? 1 : -1
                            if lastHeadPatDir != 0 && dir != lastHeadPatDir {
                                headPatScore += 1
                                if headPatScore >= 2 {
                                    happyUntil = now + 1.6
                                }
                            }
                            lastHeadPatDir = dir
                            lastHeadPatX = loc.x
                        }
                    } else {
                        lastHeadPatX = loc.x
                    }
                } else {
                    lastHeadPatX = nil
                    lastHeadPatDir = 0
                    headPatScore = 0
                }
            } else if isAntiTouchEnabled {
                cancelHappy()
            }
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

        let now = ProcessInfo.processInfo.systemUptime
        let isHappy = !isAntiTouchEnabled && now < happyUntil
        let isSleeping = !isHappy && (now - lastKeyboardTime) >= 20.0
        let activeHoliday = resolvedHoliday()

        ctx.saveGState()
        ctx.scaleBy(x: bounds.width / 260.0, y: bounds.height / 210.0)

        if renderStyle == .pixel {
            drawPixelScene(in: ctx, holiday: activeHoliday, sleeping: isSleeping, happy: isHappy)
        } else {
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)

            let breathY = isSleeping ? sin(breathPhase * 0.65) * 1.8 : sin(breathPhase) * 1.4
            let headBobY = isHappy ? sin(breathPhase * 4.0) * 1.5 : (isSleeping ? (breathY - 2.0) : (breathY - bounceOffset * 0.65))

            if activeHoliday == .newYear {
                drawFireworks(in: ctx)
            }

            drawFrostedDesk(in: ctx)
            drawPomeranianBody(in: ctx, breathY: breathY, headBobY: headBobY, holiday: activeHoliday, sleeping: isSleeping, happy: isHappy)
            drawMechanicalKeyboard(in: ctx)
            drawDeskOrnaments(in: ctx)
            drawPaws(in: ctx, breathY: breathY)

            if isHappy {
                drawHappyHearts(in: ctx)
            }
            if isSleeping {
                drawSleepingZzz(in: ctx)
            }
            if isMusicPlaying {
                drawMusicNotes(in: ctx)
            }
        }

        if needsPermissionBadge {
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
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

        // 2. Coffee mug on upper-right side of desk
        ctx.saveGState()
        let mugShadow = NSBezierPath(ovalIn: NSRect(x: 203, y: 40, width: 18, height: 7))
        NSColor.black.withAlphaComponent(0.28).setFill()
        mugShadow.fill()

        // Mug handle
        let handle = NSBezierPath()
        handle.lineWidth = 2.0
        handle.lineCapStyle = .round
        handle.move(to: NSPoint(x: 218, y: 55))
        handle.curve(to: NSPoint(x: 218, y: 47),
                     controlPoint1: NSPoint(x: 224, y: 55),
                     controlPoint2: NSPoint(x: 224, y: 47))
        NSColor(calibratedRed: 0.90, green: 0.92, blue: 0.95, alpha: 1.0).setStroke()
        handle.stroke()

        // Mug body
        let mugBody = NSBezierPath(roundedRect: NSRect(x: 204, y: 42, width: 15, height: 16), xRadius: 3.5, yRadius: 3.5)
        NSColor(calibratedRed: 0.92, green: 0.94, blue: 0.97, alpha: 1.0).setFill()
        mugBody.fill()
        NSColor(calibratedRed: 0.70, green: 0.76, blue: 0.84, alpha: 0.6).setStroke()
        mugBody.lineWidth = 0.8
        mugBody.stroke()

        // Coffee rim & crema
        let rim = NSBezierPath(ovalIn: NSRect(x: 204, y: 54, width: 15, height: 5.5))
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1.0).setFill()
        rim.fill()
        let coffee = NSBezierPath(ovalIn: NSRect(x: 206, y: 55, width: 11, height: 3.8))
        NSColor(calibratedRed: 0.30, green: 0.17, blue: 0.10, alpha: 1.0).setFill()
        coffee.fill()
        let foam = NSBezierPath(ovalIn: NSRect(x: 208, y: 56, width: 6, height: 1.8))
        NSColor(calibratedRed: 0.76, green: 0.56, blue: 0.38, alpha: 0.85).setFill()
        foam.fill()

        // Gentle animated rising steam
        for idx in 0..<2 {
            let xOff = CGFloat(idx) * 4.0
            let drift = sin(breathPhase * 1.4 + CGFloat(idx) * 1.8) * 1.5
            let steam = NSBezierPath()
            steam.lineWidth = 1.1
            steam.lineCapStyle = .round
            steam.move(to: NSPoint(x: 209.5 + xOff, y: 61))
            steam.curve(to: NSPoint(x: 209.5 + xOff + drift, y: 70),
                        controlPoint1: NSPoint(x: 207.5 + xOff - drift, y: 64),
                        controlPoint2: NSPoint(x: 211.5 + xOff + drift, y: 67))
            NSColor(calibratedWhite: 0.96, alpha: 0.48).setStroke()
            steam.stroke()
        }
        ctx.restoreGState()

        // 3. Mousepad & real-time moving mouse close to shoulder so arm stays short & cute
        ctx.saveGState()
        let padPath = NSBezierPath(roundedRect: NSRect(x: 177, y: 44, width: 21, height: 20), xRadius: 4, yRadius: 4)
        NSColor(calibratedRed: 0.18, green: 0.22, blue: 0.28, alpha: 0.78).setFill()
        padPath.fill()
        NSColor(calibratedRed: 0.75, green: 0.82, blue: 0.90, alpha: 0.28).setStroke()
        padPath.lineWidth = 0.8
        padPath.stroke()

        let mx = 182.0 + mouseOffset.x
        let my = 47.0 + mouseOffset.y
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
        // Keyboard centered directly in front of Pomeranian, positioned higher for cute short paws
        let kbPath = NSBezierPath()
        kbPath.move(to: NSPoint(x: 76, y: 38))
        kbPath.line(to: NSPoint(x: 174, y: 38))
        kbPath.line(to: NSPoint(x: 168, y: 65))
        kbPath.line(to: NSPoint(x: 82, y: 65))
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
            let yBottom = 40.5 + t0 * 22
            let yTop = 40.5 + (t1 - 0.06) * 22
            let leftInset = 84 - t0 * 5.0
            let rightInset = 166 + t0 * 5.0
            let rowWidth = rightInset - leftInset
            let keyW = rowWidth / CGFloat(cols)

            for c in 0..<cols {
                // On row 2 (closest to Pomeranian), merge cols 3..5 into a wider spacebar
                if r == 2 && (c == 4 || c == 5) { continue }
                let spanCols: CGFloat = (r == 2 && c == 3) ? 3.0 : 1.0
                let x0 = leftInset + CGFloat(c) * keyW + 1.2
                let x1 = leftInset + (CGFloat(c) + spanCols) * keyW - 1.2
                let keyRect = NSRect(x: x0, y: yBottom, width: x1 - x0, height: yTop - yBottom)
                let keyPath = NSBezierPath(roundedRect: keyRect, xRadius: 2.0, yRadius: 2.0)

                let curPos = KeyPos(row: r, col: c)
                let spaceLit = (r == 2 && c == 3) && (activeLeftKey == KeyPos(row: 2, col: 4) || activeRightKey == KeyPos(row: 2, col: 4))
                let isLit = (activeLeftKey == curPos) || (activeRightKey == curPos) || spaceLit
                let isAccentKey = (r == 0 && c == 0) || (r == 1 && c == 8)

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
        // Halloween: Oct 30 - Nov 1
        if (gm == 10 && gd >= 30) || (gm == 11 && gd == 1) {
            return .halloween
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
        let scarfDark = NSColor(calibratedRed: 0.60, green: 0.07, blue: 0.11, alpha: 1.0)
        let goldTrim = NSColor(calibratedRed: 0.95, green: 0.77, blue: 0.30, alpha: 1.0)

        // Hanging scarf tail draping down the chest
        let tail = NSBezierPath(roundedRect: NSRect(x: 136, y: 54 + breathY * 0.5, width: 17, height: 28), xRadius: 4, yRadius: 4)
        scarfDark.setFill()
        tail.fill()

        let tailTrim = NSBezierPath()
        tailTrim.lineWidth = 1.6
        tailTrim.move(to: NSPoint(x: 138, y: 59 + breathY * 0.5))
        tailTrim.line(to: NSPoint(x: 151, y: 59 + breathY * 0.5))
        goldTrim.setStroke()
        tailTrim.stroke()

        // Full wrap-around neck band hugging both outer sides of the neck
        let wrap = NSBezierPath()
        wrap.move(to: NSPoint(x: 74, y: 92 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 186, y: 92 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 96, y: 72 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 164, y: 72 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 182, y: 105 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 190, y: 98 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 188, y: 104 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 78, y: 105 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 160, y: 86 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 100, y: 86 + breathY * 0.5))
        wrap.curve(to: NSPoint(x: 74, y: 92 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 72, y: 104 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 70, y: 98 + breathY * 0.5))
        wrap.close()
        scarfRed.setFill()
        wrap.fill()

        // Subtle shadow fold along the lower edge of the wrap
        let fold = NSBezierPath()
        fold.lineWidth = 1.4
        fold.move(to: NSPoint(x: 77, y: 92 + breathY * 0.5))
        fold.curve(to: NSPoint(x: 183, y: 92 + breathY * 0.5),
                   controlPoint1: NSPoint(x: 98, y: 75 + breathY * 0.5),
                   controlPoint2: NSPoint(x: 162, y: 75 + breathY * 0.5))
        scarfDark.setStroke()
        fold.stroke()

        // Center knot
        let knot = NSBezierPath(roundedRect: NSRect(x: 134, y: 76 + breathY * 0.5, width: 20, height: 14), xRadius: 6, yRadius: 6)
        scarfRed.setFill()
        knot.fill()
        goldTrim.withAlphaComponent(0.78).setStroke()
        knot.lineWidth = 1.0
        knot.stroke()
    }

    private func drawVampireCape(in ctx: CGContext, breathY: CGFloat) {
        let capeOuter = NSColor(calibratedRed: 0.08, green: 0.07, blue: 0.11, alpha: 1.0)
        let capeRed = NSColor(calibratedRed: 0.72, green: 0.09, blue: 0.17, alpha: 1.0)
        let goldColor = NSColor(calibratedRed: 0.92, green: 0.74, blue: 0.28, alpha: 1.0)

        // Wide billowing cape drape behind body & shoulders
        let capeDrape = NSBezierPath()
        capeDrape.move(to: NSPoint(x: 78, y: 108 + breathY * 0.4))
        capeDrape.curve(to: NSPoint(x: 50, y: 68 + breathY * 0.3),
                        controlPoint1: NSPoint(x: 62, y: 92 + breathY * 0.4),
                        controlPoint2: NSPoint(x: 54, y: 78 + breathY * 0.3))
        capeDrape.line(to: NSPoint(x: 210, y: 68 + breathY * 0.3))
        capeDrape.curve(to: NSPoint(x: 182, y: 108 + breathY * 0.4),
                        controlPoint1: NSPoint(x: 206, y: 78 + breathY * 0.3),
                        controlPoint2: NSPoint(x: 198, y: 92 + breathY * 0.4))
        capeDrape.close()
        capeOuter.setFill()
        capeDrape.fill()

        // Left & right tall, wide Dracula collars flaring out past the headphones
        for isLeft in [true, false] {
            let collar = NSBezierPath()
            let inner = NSBezierPath()
            if isLeft {
                collar.move(to: NSPoint(x: 82, y: 74 + breathY * 0.5))
                collar.curve(to: NSPoint(x: 52, y: 148 + breathY * 0.4),
                             controlPoint1: NSPoint(x: 62, y: 96 + breathY * 0.4),
                             controlPoint2: NSPoint(x: 52, y: 124 + breathY * 0.4))
                collar.line(to: NSPoint(x: 88, y: 132 + breathY * 0.4))
                collar.close()

                inner.move(to: NSPoint(x: 82, y: 78 + breathY * 0.5))
                inner.curve(to: NSPoint(x: 58, y: 141 + breathY * 0.4),
                            controlPoint1: NSPoint(x: 66, y: 98 + breathY * 0.4),
                            controlPoint2: NSPoint(x: 58, y: 122 + breathY * 0.4))
                inner.line(to: NSPoint(x: 86, y: 128 + breathY * 0.4))
                inner.close()
            } else {
                collar.move(to: NSPoint(x: 178, y: 74 + breathY * 0.5))
                collar.curve(to: NSPoint(x: 208, y: 148 + breathY * 0.4),
                             controlPoint1: NSPoint(x: 198, y: 96 + breathY * 0.4),
                             controlPoint2: NSPoint(x: 208, y: 124 + breathY * 0.4))
                collar.line(to: NSPoint(x: 172, y: 132 + breathY * 0.4))
                collar.close()

                inner.move(to: NSPoint(x: 178, y: 78 + breathY * 0.5))
                inner.curve(to: NSPoint(x: 202, y: 141 + breathY * 0.4),
                            controlPoint1: NSPoint(x: 194, y: 98 + breathY * 0.4),
                            controlPoint2: NSPoint(x: 202, y: 122 + breathY * 0.4))
                inner.line(to: NSPoint(x: 174, y: 128 + breathY * 0.4))
                inner.close()
            }
            capeOuter.setFill()
            collar.fill()
            capeRed.setFill()
            inner.fill()
        }

        // Cape shoulder clasp & ruby brooch
        let strap = NSBezierPath()
        strap.lineWidth = 2.6
        strap.move(to: NSPoint(x: 92, y: 78 + breathY * 0.5))
        strap.curve(to: NSPoint(x: 168, y: 78 + breathY * 0.5),
                    controlPoint1: NSPoint(x: 112, y: 69 + breathY * 0.5),
                    controlPoint2: NSPoint(x: 148, y: 69 + breathY * 0.5))
        capeRed.setStroke()
        strap.stroke()

        let brooch = NSBezierPath(ovalIn: NSRect(x: 125.5, y: 68 + breathY * 0.5, width: 9, height: 9))
        capeRed.setFill()
        brooch.fill()
        goldColor.setStroke()
        brooch.lineWidth = 1.4
        brooch.stroke()
    }

    private func drawVampireFangs(in ctx: CGContext) {
        NSColor.white.setFill()
        for fx in [123.5, 134.5] {
            let fang = NSBezierPath()
            fang.move(to: NSPoint(x: fx - 1.6, y: 98.5))
            fang.line(to: NSPoint(x: fx + 1.6, y: 98.5))
            fang.line(to: NSPoint(x: fx, y: 93.8))
            fang.close()
            fang.fill()
        }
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

    private func drawHappyHearts(in ctx: CGContext) {
        let lift = CGFloat((breathPhase * 12.0).truncatingRemainder(dividingBy: 18.0))
        for (hx, hy) in [(CGFloat(72), CGFloat(158) + lift * 0.7), (CGFloat(182), CGFloat(162) + ((lift + 8).truncatingRemainder(dividingBy: 18)) * 0.7)] {
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .bold),
                .foregroundColor: NSColor(calibratedRed: 0.98, green: 0.44, blue: 0.52, alpha: 0.95)
            ]
            NSAttributedString(string: "♥", attributes: attrs).draw(at: NSPoint(x: hx, y: hy))
        }
    }

    // MARK: - Pixel Art Renderer (65 x 52 Grid, 4pt per virtual pixel)
    private func drawPixelScene(in ctx: CGContext, holiday: HolidayMode, sleeping: Bool, happy: Bool) {
        ctx.saveGState()
        // Flip Y so grid (0,0) is top-left, matching 65x52 sprite coordinates
        ctx.translateBy(x: 0, y: 208)
        ctx.scaleBy(x: 1, y: -1)
        ctx.setAllowsAntialiasing(false)
        ctx.setShouldAntialias(false)

        let S: CGFloat = 4.0
        func px(_ x: Int, _ y: Int, _ color: NSColor) {
            color.setFill()
            ctx.fill(CGRect(x: CGFloat(x) * S, y: CGFloat(y) * S, width: S, height: S))
        }
        func rect(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: NSColor) {
            color.setFill()
            ctx.fill(CGRect(x: CGFloat(x) * S, y: CGFloat(y) * S, width: CGFloat(w) * S, height: CGFloat(h) * S))
        }
        func ellipsePx(_ cx: Int, _ cy: Int, _ rx: CGFloat, _ ry: CGFloat, _ color: NSColor) {
            color.setFill()
            let maxY = Int(ceil(ry))
            let maxX = Int(ceil(rx))
            for dy in -maxY...maxY {
                for dx in -maxX...maxX {
                    let v = (CGFloat(dx * dx) / (rx * rx)) + (CGFloat(dy * dy) / (ry * ry))
                    if v <= 1.0 {
                        ctx.fill(CGRect(x: CGFloat(cx + dx) * S, y: CGFloat(cy + dy) * S, width: S, height: S))
                    }
                }
            }
        }
        func drawPixelSprite(_ rows: [String], x: Int, y: Int, color: NSColor) {
            color.setFill()
            for (dy, line) in rows.enumerated() {
                for (dx, ch) in line.enumerated() where ch == "#" {
                    ctx.fill(CGRect(x: CGFloat(x + dx) * S, y: CGFloat(y + dy) * S, width: S, height: S))
                }
            }
        }

        // 1. New Year Fireworks
        if holiday == .newYear {
            let bursts: [(cx: CGFloat, cy: CGFloat, color: NSColor, off: CGFloat)] = [
                (11, 10, NSColor(calibratedRed: 0.99, green: 0.83, blue: 0.30, alpha: 1.0), 0.0),
                (54, 11, NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.71, alpha: 1.0), 1.3),
                (33, 5,  NSColor(calibratedRed: 0.40, green: 0.91, blue: 0.98, alpha: 1.0), 2.5),
            ]
            let dirs: [(CGFloat, CGFloat)] = [(1,0),(-1,0),(0,1),(0,-1),(0.7,0.7),(-0.7,0.7),(0.7,-0.7),(-0.7,-0.7)]
            for b in bursts {
                let p = ((breathPhase * 0.45 + b.off).truncatingRemainder(dividingBy: 3.0)) / 3.0
                if p > 0.82 { continue }
                let rad = 1.5 + p * 5.0
                for (dx, dy) in dirs {
                    px(Int(round(b.cx + dx * rad)), Int(round(b.cy + dy * rad)), b.color)
                    if p > 0.2 {
                        px(Int(round(b.cx + dx * rad * 0.55)), Int(round(b.cy + dy * rad * 0.55)), NSColor.white)
                    }
                }
            }
        }

        // 2. Frosted Glass Pixel Desk
        let deskFill = NSColor(calibratedRed: 0.13, green: 0.16, blue: 0.21, alpha: 0.72)
        let deskRim = NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.94, alpha: 0.52)
        for row in 0..<14 {
            let y = 35 + row
            let inset = Int(floor(CGFloat(14 - row) * 0.35))
            let x0 = 4 + inset
            let w = 57 - inset * 2
            rect(x0, y, w, 1, deskFill)
            if row == 0 { rect(x0, y, w, 1, deskRim) }
            px(x0, y, deskRim)
            px(x0 + w - 1, y, deskRim)
        }
        rect(4, 49, 57, 1, deskRim)

        // 3. Left Hongtashan Pack (no phone)
        rect(8, 39, 5, 6, NSColor(calibratedRed: 0.96, green: 0.95, blue: 0.92, alpha: 1.0))
        rect(8, 39, 5, 2, NSColor(calibratedRed: 0.78, green: 0.12, blue: 0.17, alpha: 1.0))
        rect(8, 41, 5, 1, NSColor(calibratedRed: 0.92, green: 0.70, blue: 0.03, alpha: 1.0))
        px(10, 43, NSColor(calibratedRed: 0.78, green: 0.12, blue: 0.17, alpha: 1.0))

        // 4. Centered Pixel Mechanical Keyboard (3 rows x 8 cols; top row r=0 closest to Pom has wide spacebar)
        rect(19, 36, 25, 8, NSColor(calibratedRed: 0.16, green: 0.19, blue: 0.24, alpha: 0.92))
        rect(19, 36, 25, 1, NSColor(calibratedRed: 0.75, green: 0.81, blue: 0.89, alpha: 0.35))
        let leftLitPos = activeLeftKey.map { KeyPos(row: 2 - $0.row, col: min(7, $0.col)) }
        let rightLitPos = activeRightKey.map { KeyPos(row: 2 - $0.row, col: min(7, $0.col)) }
        for r in 0..<3 {
            for c in 0..<8 {
                if r == 0 && (c == 3 || c == 4) { continue }
                let kx = 20 + c * 3
                let ky = 37 + r * 2
                let kw = (r == 0 && c == 2) ? 8 : 2
                let cur = KeyPos(row: r, col: c)
                let spaceLit = (r == 0 && c == 2) && (leftLitPos == KeyPos(row: 0, col: 4) || rightLitPos == KeyPos(row: 0, col: 4))
                let isLit = (leftLitPos == cur) || (rightLitPos == cur) || spaceLit
                let isAcc = (r == 2 && c == 0) || (r == 1 && c == 7)
                let keyColor: NSColor = isLit
                    ? NSColor(calibratedRed: 0.58, green: 0.77, blue: 0.99, alpha: 1.0)
                    : (isAcc ? NSColor(calibratedRed: 0.39, green: 0.45, blue: 0.55, alpha: 1.0) : NSColor(calibratedRed: 0.28, green: 0.33, blue: 0.41, alpha: 1.0))
                rect(kx, ky, kw, 1, keyColor)
            }
        }

        // 5. Pixel Mousepad & Real-time Moving Mouse
        rect(45, 36, 6, 6, NSColor(calibratedRed: 0.18, green: 0.21, blue: 0.27, alpha: 0.85))
        let mox = Int(round(max(-1.0, min(1.0, mouseOffset.x / 3.0))))
        let moy = Int(round(max(-1.0, min(1.0, -mouseOffset.y / 2.2))))
        let mx = 47 + mox
        let my = 38 + moy
        rect(mx, my, 3, 4, NSColor(calibratedRed: 0.86, green: 0.89, blue: 0.93, alpha: 1.0))
        let mouseBtnColor = mouseButtonLit
            ? NSColor(calibratedRed: 0.49, green: 0.83, blue: 0.99, alpha: 1.0)
            : NSColor(calibratedRed: 0.58, green: 0.64, blue: 0.72, alpha: 1.0)
        rect(mx, my + 3, 3, 1, mouseBtnColor)
        px(mx + 1, my + 3, NSColor(calibratedRed: 0.39, green: 0.45, blue: 0.55, alpha: 1.0))

        // 6. Pixel Coffee Mug + Pixel Steam
        rect(53, 37, 4, 4, NSColor(calibratedRed: 0.93, green: 0.95, blue: 0.96, alpha: 1.0))
        px(57, 38, NSColor(calibratedRed: 0.80, green: 0.84, blue: 0.88, alpha: 1.0))
        px(57, 39, NSColor(calibratedRed: 0.80, green: 0.84, blue: 0.88, alpha: 1.0))
        rect(54, 37, 2, 1, NSColor(calibratedRed: 0.36, green: 0.20, blue: 0.12, alpha: 1.0))
        let steamOff = sin(breathPhase * 1.4) > 0 ? 1 : 0
        px(54 + steamOff, 35, NSColor(calibratedWhite: 1.0, alpha: 0.55))
        px(55 - steamOff, 33, NSColor(calibratedWhite: 1.0, alpha: 0.40))

        // 7. Halloween Vampire Cape behind body
        if holiday == .halloween {
            let capeBlack = NSColor(calibratedRed: 0.08, green: 0.07, blue: 0.11, alpha: 1.0)
            let capeRed = NSColor(calibratedRed: 0.72, green: 0.11, blue: 0.11, alpha: 1.0)
            for i in 0..<8 {
                let shift = i / 2
                rect(14 + shift, 14 + i, 4, 2, capeBlack)
                rect(15 + shift, 15 + i, 2, 2, capeRed)
                rect(47 - shift, 14 + i, 4, 2, capeBlack)
                rect(48 - shift, 15 + i, 2, 2, capeRed)
            }
            rect(13, 28, 39, 8, capeBlack)
        }

        // 8. Pixel Black & Gold Pomeranian
        let furBlack = NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.14, alpha: 1.0)
        let furCharcoal = NSColor(calibratedRed: 0.16, green: 0.17, blue: 0.20, alpha: 1.0)
        let furGold = NSColor(calibratedRed: 0.87, green: 0.62, blue: 0.27, alpha: 1.0)
        let furGoldLight = NSColor(calibratedRed: 0.94, green: 0.75, blue: 0.43, alpha: 1.0)

        let bob = happy ? (sin(breathPhase * 4.0) > 0 ? -1 : 0)
            : (sleeping ? (sin(breathPhase * 0.65) > 0 ? 1 : 0) : (bounceOffset > 1.2 ? 1 : 0))
        let hy = 22 + bob

        ellipsePx(32, 31, 13, 8, furBlack)
        ellipsePx(32, 32, 7, 3, furGold)

        // Ears
        for (ex, ey) in [(21, hy-10),(22, hy-11),(23, hy-12),(22, hy-9),(23, hy-10),(24, hy-11),(25, hy-9)] {
            rect(ex, ey, 2, 2, furBlack)
        }
        for (ex, ey) in [(43, hy-10),(42, hy-11),(41, hy-12),(42, hy-9),(41, hy-10),(40, hy-11),(39, hy-9)] {
            rect(ex, ey, 2, 2, furBlack)
        }
        px(23, hy - 10, furGoldLight)
        px(41, hy - 10, furGoldLight)

        // Head & side puffs
        ellipsePx(32, hy, 13, 10.5, furBlack)
        ellipsePx(20, hy + 2, 3.5, 4, furCharcoal)
        ellipsePx(44, hy + 2, 3.5, 4, furCharcoal)

        // Gold cheeks & muzzle
        ellipsePx(23, hy + 3, 3.2, 2.8, furGold)
        ellipsePx(41, hy + 3, 3.2, 2.8, furGold)
        ellipsePx(32, hy + 4, 4.5, 3.2, furGoldLight)

        // Rosy blush when happy
        if happy {
            let blush = NSColor(calibratedRed: 0.98, green: 0.44, blue: 0.52, alpha: 1.0)
            rect(22, hy + 1, 3, 2, blush)
            rect(40, hy + 1, 3, 2, blush)
        }

        // Eyebrows & Sweating
        let recentCount = recentTapTimes.count
        let isSweating = !happy && !sleeping && recentCount >= 8
        if isSweating {
            px(25, hy - 4, furGold); px(26, hy - 4, furGold); px(27, hy - 5, furGold)
            px(39, hy - 4, furGold); px(38, hy - 4, furGold); px(37, hy - 5, furGold)
            let sy = Int(round(abs(sin(breathPhase * 2.2)) * 2.0))
            let sweatColor = NSColor(calibratedRed: 0.49, green: 0.83, blue: 0.99, alpha: 1.0)
            let sweatTop = NSColor(calibratedRed: 0.73, green: 0.90, blue: 0.99, alpha: 1.0)
            rect(42, hy - 6 + sy, 2, 2, sweatColor); px(42, hy - 7 + sy, sweatTop)
            rect(20, hy - 5 + sy, 1, 2, sweatColor)
        } else {
            rect(25, hy - 5, 3, 2, furGold)
            rect(37, hy - 5, 3, 2, furGold)
        }

        // Eyes
        if happy {
            let eyeArc = NSColor(calibratedRed: 0.97, green: 0.98, blue: 0.99, alpha: 1.0)
            px(24, hy - 1, eyeArc); px(25, hy - 2, eyeArc); px(26, hy - 2, eyeArc); px(27, hy - 1, eyeArc)
            px(37, hy - 1, eyeArc); px(38, hy - 2, eyeArc); px(39, hy - 2, eyeArc); px(40, hy - 1, eyeArc)
        } else if sleeping {
            let sleepEye = NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.94, alpha: 1.0)
            rect(25, hy - 1, 3, 1, sleepEye); px(26, hy, sleepEye)
            rect(37, hy - 1, 3, 1, sleepEye); px(38, hy, sleepEye)
        } else if isBlinking {
            let blinkEye = NSColor(calibratedRed: 0.89, green: 0.91, blue: 0.94, alpha: 1.0)
            rect(25, hy - 1, 3, 1, blinkEye)
            rect(37, hy - 1, 3, 1, blinkEye)
        } else {
            let eyeBlack = NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.05, alpha: 1.0)
            rect(25, hy - 2, 3, 3, eyeBlack); px(25, hy - 2, NSColor.white)
            rect(37, hy - 2, 3, 3, eyeBlack); px(37, hy - 2, NSColor.white)
        }

        // Nose & Mouth
        rect(31, hy + 2, 3, 2, NSColor(calibratedRed: 0.04, green: 0.04, blue: 0.05, alpha: 1.0))
        px(32, hy + 2, NSColor(calibratedRed: 0.61, green: 0.64, blue: 0.69, alpha: 1.0))
        let mouthDark = NSColor(calibratedRed: 0.16, green: 0.11, blue: 0.09, alpha: 1.0)
        px(30, hy + 4, mouthDark); px(32, hy + 4, mouthDark); px(34, hy + 4, mouthDark)
        px(31, hy + 5, mouthDark); px(33, hy + 5, mouthDark)

        if holiday == .halloween {
            px(30, hy + 5, NSColor.white); px(34, hy + 5, NSColor.white)
        }
        if happy || (!sleeping && recentCount >= 4) {
            rect(31, hy + 5, 3, 2, NSColor(calibratedRed: 0.96, green: 0.45, blue: 0.71, alpha: 1.0))
        }

        // White Wireless Headphones
        let white = NSColor(calibratedRed: 0.97, green: 0.98, blue: 0.99, alpha: 1.0)
        for x in 19...45 {
            let dx = CGFloat(x - 32) / 13.0
            let yOff = Int(round(dx * dx * 10.0))
            px(x, hy - 12 + yOff, white)
        }
        rect(17, hy - 2, 3, 6, white)
        rect(45, hy - 2, 3, 6, white)

        // Christmas Santa Hat
        if holiday == .christmas {
            let hatRed = NSColor(calibratedRed: 0.86, green: 0.15, blue: 0.15, alpha: 1.0)
            rect(22, hy - 12, 20, 3, white)
            rect(24, hy - 15, 15, 3, hatRed)
            rect(27, hy - 17, 11, 2, hatRed)
            rect(34, hy - 16, 6, 3, hatRed)
            rect(40, hy - 14, 3, 3, NSColor.white)
        }

        // Chinese New Year Red Wrap Scarf
        if holiday == .chineseNewYear {
            rect(19, 29, 27, 4, NSColor(calibratedRed: 0.86, green: 0.15, blue: 0.15, alpha: 1.0))
            rect(20, 32, 25, 1, NSColor(calibratedRed: 0.60, green: 0.11, blue: 0.11, alpha: 1.0))
            rect(33, 32, 4, 6, NSColor(calibratedRed: 0.73, green: 0.11, blue: 0.11, alpha: 1.0))
            rect(33, 37, 4, 1, NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.08, alpha: 1.0))
            rect(32, 30, 5, 3, NSColor(calibratedRed: 0.94, green: 0.27, blue: 0.27, alpha: 1.0))
        }

        // Halloween ruby brooch
        if holiday == .halloween {
            rect(31, 31, 3, 3, NSColor(calibratedRed: 0.98, green: 0.80, blue: 0.08, alpha: 1.0))
            px(32, 32, NSColor(calibratedRed: 0.86, green: 0.15, blue: 0.15, alpha: 1.0))
        }

        // Short Chubby Pixel Paws
        let pawBlack = NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.15, alpha: 1.0)
        let pawGold = NSColor(calibratedRed: 0.91, green: 0.68, blue: 0.33, alpha: 1.0)
        let lTap = Int(round(leftPawProgress * 2.0))
        let rTap = Int(round(rightPawProgress * 2.0))
        rect(23, 30, 4, 4 + lTap, pawBlack)
        rect(23, 33 + lTap, 4, 3, pawGold)

        let rArmX = Int(round(38.0 + rightPawMouseBlend * CGFloat(8 + mox - 38 - 38))) // unused helper; interpolate cleanly:
        _ = rArmX
        let kbX: CGFloat = 38.0
        let kbY: CGFloat = CGFloat(33 + rTap)
        let msX: CGFloat = CGFloat(46 + mox)
        let msY: CGFloat = CGFloat(34 + moy + (rightPawProgress > 0.4 ? 1 : 0))
        let curRX = Int(round(kbX + (msX - kbX) * rightPawMouseBlend))
        let curRY = Int(round(kbY + (msY - kbY) * rightPawMouseBlend))
        rect(rightPawMouseBlend > 0.5 ? 41 : 38, 30, 4, 4, pawBlack)
        rect(curRX, curRY, 4, 3, pawGold)

        // 9. Pure Pixel Floating Hearts (when petted!)
        if happy {
            let heartSprite = [
                "##.##",
                "#####",
                "#####",
                ".###.",
                "..#.."
            ]
            let lift = Int((breathPhase * 2.2).truncatingRemainder(dividingBy: 4.0))
            let heartColor = NSColor(calibratedRed: 0.98, green: 0.44, blue: 0.52, alpha: 1.0)
            drawPixelSprite(heartSprite, x: 14, y: 9 - lift, color: heartColor)
            drawPixelSprite(heartSprite, x: 46, y: 8 - ((lift + 2) % 4), color: heartColor)
        }

        // 10. Pure Pixel Sleeping Zzz
        if sleeping {
            let zSmall = [
                "###",
                ".#.",
                "###"
            ]
            let zBig = [
                "#####",
                "...#.",
                "..#..",
                ".#...",
                "#####"
            ]
            let step = Int((breathPhase * 1.1).truncatingRemainder(dividingBy: 3.0))
            let zColor = NSColor(calibratedRed: 0.73, green: 0.90, blue: 0.99, alpha: 0.95)
            drawPixelSprite(zSmall, x: 44, y: 11, color: zColor)
            if step >= 1 { drawPixelSprite(zSmall, x: 48, y: 7, color: zColor) }
            if step >= 2 { drawPixelSprite(zBig, x: 52, y: 2, color: zColor) }
        }

        // 11. Pure Pixel Floating Music Notes (♪ & ♫)
        if isMusicPlaying {
            let singleNote = [
                "..##.",
                "..#.#",
                "..#..",
                ".##..",
                "###..",
                ".#..."
            ]
            let doubleNote = [
                "..#####",
                "..#...#",
                "..#...#",
                ".##..##",
                "###.###",
                ".#...#."
            ]
            let notes: [(sprite: [String], xBase: CGFloat, yBase: CGFloat, off: CGFloat, color: NSColor)] = [
                (singleNote, 11, 16, 0.0, NSColor(calibratedRed: 0.58, green: 0.77, blue: 0.99, alpha: 1.0)),
                (doubleNote, 7,  13, 1.3, NSColor(calibratedRed: 0.99, green: 0.83, blue: 0.30, alpha: 1.0)),
                (singleNote, 51, 15, 2.2, NSColor(calibratedRed: 0.98, green: 0.66, blue: 0.83, alpha: 1.0)),
            ]
            for n in notes {
                let t = ((breathPhase * 0.55 + n.off).truncatingRemainder(dividingBy: 2.8)) / 2.8
                let alpha: CGFloat = t < 0.15 ? (t / 0.15) : (t > 0.72 ? max(0.0, (1.0 - t) / 0.28) : 1.0)
                guard alpha > 0.05 else { continue }
                let nx = Int(round(n.xBase + sin(t * .pi * 2.5) * 1.4))
                let ny = Int(round(n.yBase - t * 9.0))
                drawPixelSprite(n.sprite, x: nx, y: ny, color: n.color.withAlphaComponent(alpha))
            }
        }

        ctx.restoreGState()
    }

    // MARK: - Black & Gold Pomeranian + Wired Headphones (Vector Style)
    private func drawPomeranianBody(in ctx: CGContext, breathY: CGFloat, headBobY: CGFloat, holiday: HolidayMode, sleeping: Bool, happy: Bool) {
        let furBlack = NSColor(calibratedRed: 0.11, green: 0.11, blue: 0.14, alpha: 1.0)
        let furCharcoal = NSColor(calibratedRed: 0.17, green: 0.17, blue: 0.21, alpha: 1.0)
        let furGold = NSColor(calibratedRed: 0.87, green: 0.62, blue: 0.27, alpha: 1.0)
        let furGoldLight = NSColor(calibratedRed: 0.94, green: 0.75, blue: 0.43, alpha: 1.0)

        // Fluffy body behind desk
        if holiday == .halloween {
            drawVampireCape(in: ctx, breathY: breathY)
        }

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

        // Rosy blush when petted
        if happy {
            let blush = NSColor(calibratedRed: 0.98, green: 0.44, blue: 0.52, alpha: 0.75)
            blush.setFill()
            NSBezierPath(ovalIn: NSRect(x: 92, y: 108, width: 12, height: 7)).fill()
            NSBezierPath(ovalIn: NSRect(x: 156, y: 108, width: 12, height: 7)).fill()
        }

        // Signature Black & Tan eyebrow dots! (八字眉 when typing super fast)
        let recentCount = recentTapTimes.count
        let isSweating = !happy && !sleeping && recentCount >= 8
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
        drawEye(cx: 107, cy: 121, blinking: isBlinking, sleeping: sleeping, happy: happy)
        drawEye(cx: 153, cy: 121, blinking: isBlinking, sleeping: sleeping, happy: happy)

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

        if holiday == .halloween {
            drawVampireFangs(in: ctx)
        }

        if happy || recentCount >= 4 {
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

    private func drawEye(cx: CGFloat, cy: CGFloat, blinking: Bool, sleeping: Bool, happy: Bool) {
        if happy {
            let happyEye = NSBezierPath()
            happyEye.lineWidth = 2.2
            happyEye.lineCapStyle = .round
            happyEye.move(to: NSPoint(x: cx - 6, y: cy - 1))
            happyEye.curve(to: NSPoint(x: cx + 6, y: cy - 1),
                           controlPoint1: NSPoint(x: cx - 3, y: cy + 5),
                           controlPoint2: NSPoint(x: cx + 3, y: cy + 5))
            NSColor(calibratedWhite: 0.96, alpha: 0.95).setStroke()
            happyEye.stroke()
            return
        }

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

        let kbTipX: CGFloat = isLeft ? (103 + progress * 3) : (152 - progress * 3)
        let kbTipY: CGFloat = (66 + breathY) - progress * 13

        let mouseTipX: CGFloat = 187.5 + mouseOffset.x
        let mouseTipY: CGFloat = (57 - progress * 4.0) + mouseOffset.y

        let tipX = kbTipX + (mouseTipX - kbTipX) * mouseBlend
        let tipY = kbTipY + (mouseTipY - kbTipY) * mouseBlend

        // Short, chubby outward-bowed paw curve
        let elbowX = (startX + tipX) * 0.5 + (isLeft ? -4.0 : 4.0)
        let elbowY = (startY + tipY) * 0.5 + 2.0

        // Arm/paw stroke
        let arm = NSBezierPath()
        arm.lineWidth = 15.0
        arm.lineCapStyle = .round
        arm.move(to: NSPoint(x: startX, y: startY))
        arm.curve(to: NSPoint(x: tipX, y: tipY),
                  controlPoint1: NSPoint(x: elbowX, y: startY - 4),
                  controlPoint2: NSPoint(x: elbowX, y: elbowY))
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
            ("万圣节（吸血鬼）", .halloween),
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

        let styleMenuItem = NSMenuItem(title: "画面风格", action: nil, keyEquivalent: "")
        let styleSubmenu = NSMenu()
        for (title, st) in [("像素风（65×52 细腻）", RenderStyle.pixel), ("原版矢量风", RenderStyle.vector)] {
            let item = NSMenuItem(title: title, action: #selector(selectRenderStyle(_:)), keyEquivalent: "")
            item.target = self
            item.tag = st.rawValue
            item.state = (st == .pixel) ? .on : .off
            styleSubmenu.addItem(item)
        }
        styleMenuItem.submenu = styleSubmenu
        menu.addItem(styleMenuItem)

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
                guard let self = self else { return }
                self.pomView.wakeFromIdle(updateMousePosition: true, windowFrame: self.window.frame)
            }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved]) { [weak self] event in
            if event.type == .keyDown {
                self?.pomView.triggerKeyTap(keyCode: event.keyCode)
            } else if event.type == .mouseMoved {
                if let wf = self?.window.frame {
                    self?.pomView.wakeFromIdle(updateMousePosition: true, windowFrame: wf)
                }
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
        pomView.isAntiTouchEnabled = window.ignoresMouseEvents
        if window.ignoresMouseEvents {
            pomView.cancelHappy()
        }
        clickThroughItem.state = window.ignoresMouseEvents ? .on : .off
    }

    @objc private func selectRenderStyle(_ sender: NSMenuItem) {
        guard let st = RenderStyle(rawValue: sender.tag) else { return }
        pomView.renderStyle = st
        pomView.needsDisplay = true
        if let items = sender.menu?.items {
            for item in items {
                item.state = (item.tag == st.rawValue) ? .on : .off
            }
        }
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
