import CoreText
import Foundation
#if os(macOS)
import FlutterMacOS
#else
import Flutter
#endif

// Resolve Arabic through Core Text. Flutter can then shape the same installed
// variable face at every weight, including when it is a hidden system family.
func registerArabicSystemFont(on messenger: FlutterBinaryMessenger) {
  let channel = FlutterMethodChannel(name: "agronova/systemTypography", binaryMessenger: messenger)
  channel.setMethodCallHandler { call, result in
    guard call.method == "arabicFont" else {
      result(FlutterMethodNotImplemented)
      return
    }
    guard let systemFont = CTFontCreateUIFontForLanguage(.system, 16, "ar" as CFString) else {
      result(nil)
      return
    }
    let arabic = CTFontCreateForString(systemFont, "ع" as CFString, CFRange(location: 0, length: 1))
    guard let url = CTFontCopyAttribute(arabic, kCTFontURLAttribute) as? URL,
          url.isFileURL,
          let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
      result(nil)
      return
    }
    result(FlutterStandardTypedData(bytes: data))
  }
}
