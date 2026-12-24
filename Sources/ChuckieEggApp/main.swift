import AppKit
import BBCAppShell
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
        if event.isARepeat { return }   // a key still held is not a new press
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

        window = BBCAppShell.makeWindow(BBCWindowConfig(title: "Chuckie Egg"))
        let rect = window.contentRect(forFrameRect: window.frame)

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

    func updateDisplayModeMenu() {}

    private func buildMenu() {
        BBCAppShell.installStandardMenu(BBCMenuConfig(
            appName: "Chuckie Egg",
            onPauseResume: { [weak self] in self?.scene?.pressKey(2) },
            onEndGame: { [weak self] in self?.scene?.pressKey(11) },
            onToggleDisplayMode: { [weak self] in self?.scene?.cycleDisplayMode() },
            onToggleFullScreen: { [weak self] in self?.toggleFullScreen() }
        ))
    }
}

// CLI dispatch (--icon, --snapshot)
if BBCAppShell.handleStandardCLI(
    onIcon: { IconRenderer.render(to: $0) },
    onSnapshot: { SnapshotRunner.run(outputDir: $0) }
) {
    exit(0)
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
