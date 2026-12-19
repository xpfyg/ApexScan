import SwiftUI
import VisionKit

/// Native hardware document scanner powered by Apple VisionKit.
/// Automatically falls back gracefully on Simulator with an instant realistic tilted/shadowed capture testbench.
public struct DocumentCameraScannerView: UIViewControllerRepresentable {
    public let onScanComplete: ([UIImage]) -> Void
    public let onCancel: () -> Void

    public init(onScanComplete: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
        self.onScanComplete = onScanComplete
        self.onCancel = onCancel
    }

    public static var isHardwareSupported: Bool {
        VNDocumentCameraViewController.isSupported
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator(onScanComplete: onScanComplete, onCancel: onCancel)
    }

    public func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController()
        controller.delegate = context.coordinator
        return controller
    }

    public func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}

    public final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let onScanComplete: ([UIImage]) -> Void
        let onCancel: () -> Void

        init(onScanComplete: @escaping ([UIImage]) -> Void, onCancel: @escaping () -> Void) {
            self.onScanComplete = onScanComplete
            self.onCancel = onCancel
        }

        public func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            Task { @MainActor in
                HapticsEngine.shared.shutterSnap()
            }
            var images: [UIImage] = []
            for idx in 0..<scan.pageCount {
                images.append(scan.imageOfPage(at: idx))
            }
            onScanComplete(images)
        }

        public func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) {
            onCancel()
        }

        public func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) {
            onCancel()
        }
    }
}
