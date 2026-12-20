import AppKit
import BBCFrame
import ChuckieEggCore
import MetalKit

final class GameView: MTKView, MTKViewDelegate {
    let renderer: Renderer
    let scene: GameScene
    let input: InputManager
    private let frameData = FrameData()
    private var lastTime: CFTimeInterval = CACurrentMediaTime()
    private var layout = FrameLayout.fit(FrameLayout.logical)

    init(frame: NSRect, device: MTLDevice, renderer: Renderer, scene: GameScene, input: InputManager) {
        self.renderer = renderer
        self.scene = scene
        self.input = input
        super.init(frame: frame, device: device)
        self.colorPixelFormat = renderer.outputFormat
        self.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        self.preferredFramesPerSecond = 60
        self.delegate = self

        let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(tracking)
    }

    required init(coder: NSCoder) { fatalError("init(coder:) not implemented") }

    override var acceptsFirstResponder: Bool { true }
    override func becomeFirstResponder() -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    override func keyDown(with event: NSEvent) {
        input.keyDown(event.keyCode, characters: event.characters)
    }

    override func keyUp(with event: NSEvent) {
        input.keyUp(event.keyCode)
    }

    override func flagsChanged(with event: NSEvent) {
        input.flagsChanged(event.modifierFlags)
    }

    override func mouseMoved(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        scene.stripHover = KeyStrip.hit(layout.strip, p)
    }

    override func mouseExited(with event: NSEvent) {
        scene.stripHover = nil
    }

    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        if let f = KeyStrip.fKeyNumber(at: p, in: layout.strip) {
            scene.pressKey(f)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        let dt = min(0.05, max(0.0, now - lastTime))
        lastTime = now

        layout = FrameLayout.fit(bounds.size)
        scene.hostViewSize = bounds.size
        scene.stripRect = layout.strip
        scene.update(dt: dt, into: frameData)

        guard let drawable = currentDrawable,
              let cb = renderer.queue.makeCommandBuffer() else { return }
        frameData.picturePx = layout.picturePixels(
            viewSize: bounds.size,
            targetWidth: drawable.texture.width,
            targetHeight: drawable.texture.height
        )
        renderer.render(frame: frameData, to: drawable.texture, commandBuffer: cb)
        cb.present(drawable)
        cb.commit()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, GameSceneHost {
    var window: NSWindow!
    var scene: GameScene?
    var input: InputManager?
    private var modeMenuItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let device = MTLCreateSystemDefaultDevice(),
              let renderer = Renderer(device: device) else {
            let alert = NSAlert()
            alert.messageText = "Metal is required to run Chuckie Egg."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let input = InputManager()
        let audio = AudioEngine()
        let scene = GameScene(renderer: renderer, audio: audio, input: input)
        scene.host = self
        self.input = input
        self.scene = scene

        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 900)
        let base = FrameLayout.logical
        let scale = min(1.4, min((screen.width - 40) / base.width, (screen.height - 60) / base.height))
        let winSize = CGSize(width: floor(base.width * max(0.8, scale)), height: floor(base.height * max(0.8, scale)))

        let rect = NSRect(origin: .zero, size: winSize)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "Chuckie Egg — 2027 Hi-Res & BBC Micro (1983)"
        window.backgroundColor = .black
        window.contentMinSize = NSSize(width: 640, height: 520)
        window.contentAspectRatio = FrameLayout.logical
        window.collectionBehavior = [.fullScreenPrimary]
        window.acceptsMouseMovedEvents = true
        window.center()

        let view = GameView(frame: rect, device: device, renderer: renderer, scene: scene, input: input)
        window.contentView = view
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        buildMenu()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillResignActive(_ notification: Notification) {
        input?.clearAll()
        scene?.pauseIfPlaying()
    }

    func toggleFullScreen() {
        window?.toggleFullScreen(nil)
    }

    func updateDisplayModeMenu() {
        guard let dm = scene?.displayMode else { return }
        modeMenuItem?.title = (dm == .modern) ? "Switch to BBC Micro MODE 2 (F12)" : "Switch to 2027 Hi-Res Picture (F12)"
    }

    private func buildMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Chuckie Egg", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Chuckie Egg", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let gameItem = NSMenuItem()
        let gameMenu = NSMenu(title: "Game")
        gameMenu.addItem(withTitle: "Pause / Resume (F2)", action: #selector(menuPauseResume), keyEquivalent: "")
        gameMenu.addItem(withTitle: "End Current Game (F11)", action: #selector(menuEndGame), keyEquivalent: "")
        gameItem.submenu = gameMenu
        mainMenu.addItem(gameItem)

        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        let fsItem = viewMenu.addItem(withTitle: "Toggle Full Screen", action: #selector(menuFullScreen), keyEquivalent: "f")
        fsItem.keyEquivalentModifierMask = [.command, .control]
        let dmItem = viewMenu.addItem(withTitle: "Switch to BBC Micro MODE 2 (F12)", action: #selector(menuToggleMode), keyEquivalent: "g")
        dmItem.keyEquivalentModifierMask = [.command]
        self.modeMenuItem = dmItem
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        NSApp.mainMenu = mainMenu
        updateDisplayModeMenu()
    }

    @objc private func menuPauseResume() { scene?.pressKey(2) }
    @objc private func menuEndGame() { scene?.pressKey(11) }
    @objc private func menuFullScreen() { toggleFullScreen() }
    @objc private func menuToggleMode() { scene?.cycleDisplayMode() }
}

// CLI dispatch (--icon, --snapshot)
let args = CommandLine.arguments
if let idx = args.firstIndex(of: "--icon"), idx + 1 < args.count {
    IconRenderer.render(to: URL(fileURLWithPath: args[idx + 1]))
    exit(0)
}
if let idx = args.firstIndex(of: "--snapshot"), idx + 1 < args.count {
    SnapshotRunner.run(outputDir: URL(fileURLWithPath: args[idx + 1]))
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
