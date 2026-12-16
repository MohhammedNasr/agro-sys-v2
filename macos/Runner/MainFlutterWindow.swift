import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let controller = FlutterViewController()
    contentViewController = controller
    registerArabicSystemFont(on: controller.engine.binaryMessenger)
    RegisterGeneratedPlugins(registry: controller)

    // Open on the laptop workspace and remember subsequent resizes.
    if !setFrameUsingName("AgroNovaWorkspace"), let visible = (screen ?? NSScreen.main)?.visibleFrame {
      setContentSize(NSSize(width: min(1280, visible.width * 0.92),
                            height: min(850, visible.height * 0.86)))
      center()
    }
    setFrameAutosaveName("AgroNovaWorkspace")
    super.awakeFromNib()
  }
}
