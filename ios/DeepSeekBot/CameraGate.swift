// The camera's permission before TailPocket's scanner. Through the bridge its scanner reports a denied camera as no
// camera ("unsupported": DataScannerViewController.isAvailable is false either way), so the app would say the phone has
// none. This scanner tells the three apart: not asked yet → asks; denied or restricted → "camera-denied" (the app offers
// Open Settings); no camera → "unsupported". `camera.status` and `camera.openSettings` let the app check again on return.
import AVFoundation
import NativeShell
import TailPocket
import TailPocketUI
import UIKit
import VisionKit

@MainActor
enum CameraGate {
    static func status() -> String {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: return "authorized"
        case .notDetermined: return "not-determined"
        case .denied: return "denied"
        case .restricted: return "restricted"
        @unknown default: return "denied"
        }
    }

    /// The scanner for TailPocketNsh.attach.
    static func scanner(_ view: NshAppView) -> @Sendable ([String]) async throws -> String {
        { [weak view] prefixes in
            // the permission first: every iPhone has a camera, and a denied one is the reason to give even where the
            // scanner is not supported (and on a simulator, which has none)
            switch await status() {
            case "authorized": break
            case "not-determined":
                guard await AVCaptureDevice.requestAccess(for: .video) else { throw TailPocketError(code: "camera-denied") }
            default: throw TailPocketError(code: "camera-denied")
            }
            guard #available(iOS 16.0, *), await DataScannerViewController.isSupported else { throw TailPocketError(code: "unsupported") }
            return try await TailPocketQRScanner.scan(from: view?.window?.rootViewController, prefixes: prefixes)
        }
    }

    static func attach(_ view: NshAppView) {
        view.handle("camera.status") { _ -> Any in await status() }
        view.handle("camera.openSettings") { _ -> Any in
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
            return await UIApplication.shared.open(url)
        }
    }
}
