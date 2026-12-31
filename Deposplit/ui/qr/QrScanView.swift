import hexagon
import SwiftUI
import Vision
import VisionKit

struct QrScanView: View {
    @State private var viewModel: QrScanViewModel
    @Environment(\.dismiss) private var dismiss

    init(contactManagement: any ContactManagement) {
        _viewModel = State(initialValue: QrScanViewModel(contactManagement: contactManagement))
    }

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    DataScannerRepresentable(
                        onScan: { string in
                            if !viewModel.hasScanned {
                                viewModel.handleScan(string)
                            }
                        }
                    )
                    .ignoresSafeArea()
                    .overlay(alignment: .bottom) {
                        QrScanStatus(error: viewModel.error, progress: viewModel.progress)
                    }
                } else {
                    ContentUnavailableView("Camera unavailable",
                                          systemImage: "camera.slash",
                                          description: Text("Camera access is required to scan QR codes."))
                }
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
            .onChange(of: viewModel.didSave) { _, saved in
                if saved { dismiss() }
            }
        }
    }
}

@Observable
final class QrScanViewModel {
    var hasScanned = false
    var error: String?
    var progress: QrScanProgress?
    var didSave = false

    private var collector = QrFrameCollector()
    private var wasRefused = false
    private let contactManagement: any ContactManagement

    init(contactManagement: any ContactManagement) {
        self.contactManagement = contactManagement
    }

    func handleScan(_ string: String) {
        guard !hasScanned else { return }
        switch collector.accept(string) {
        case .notAFrame:
            error = String(localized: "Not a valid Deposplit QR code.")
        case .collecting(let collected, let count):
            progress = QrScanProgress(collected: collected, count: count)
            // What was wrong with a code read in full stays on screen: that same code keeps looping.
            if !wasRefused { error = nil }
        case .complete(let json):
            progress = nil
            error = nil
            handlePayload(json)
            wasRefused = !hasScanned
        }
    }

    private func handlePayload(_ json: String) {
        // No version gate: `v` stays at 1 permanently (pre-launch, never decodes an old shape —
        // see QrPayload.swift). A payload missing a required field like cipherSuite
        // already fails to decode on its own; checking `v` would add nothing.
        guard let payload = QrPayload.decode(json) else {
            error = String(localized: "Not a valid Deposplit QR code.")
            return
        }
        guard let verifyKey = Data(base64URLEncoded: payload.verifyKey), let encKey = Data(base64URLEncoded: payload.encKey) else {
            error = String(localized: "Invalid keys in QR payload.")
            return
        }
        guard let cipherSuite = CipherSuite(rawValue: payload.cipherSuite) else {
            error = String(localized: "This QR code uses an encryption scheme this app version doesn't support.")
            return
        }
        // The relay is the other device's default, so a bad one is fixed in its Settings, not here.
        guard payload.relay.map({ RelayBaseUrl.parse($0) != nil }) ?? true else {
            error = String(localized: "This QR code names a relay whose address is not valid.")
            return
        }
        do {
            // A QR scan defaults to in-person co-presence, the strongest assurance the current
            // scan flow can claim. A remote/video-call scan is a weaker claim, but there's no UI
            // step here to downgrade it yet — the user can always edit the contact's level later
            // once on-device level editing exists.
            try contactManagement.addFromQr(pseudonym: payload.pseudonym, verifyKey: verifyKey, encKey: encKey, cipherSuite: cipherSuite, verificationLevel: .veryHigh, relayBaseUrl: payload.relay, nickname: nil)
            hasScanned = true
            didSave = true
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// How many parts of the other device's looping code have been read.
struct QrScanProgress: Equatable {
    let collected: Int
    let count: Int
}

/// What the scanner has to say, over the bottom of the camera picture.
struct QrScanStatus: View {
    let error: String?
    let progress: QrScanProgress?

    var body: some View {
        if let error {
            Text(error)
                .font(.caption)
                .foregroundStyle(.white)
                .padding(8)
                .background(.red, in: RoundedRectangle(cornerRadius: 8))
                .padding()
        } else if let progress {
            Text("\(progress.collected) of \(progress.count) parts read")
                .font(.body.monospacedDigit())
                .padding(12)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding()
        }
    }
}

struct DataScannerRepresentable: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_ uiViewController: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            report(addedItems)
        }

        /// The other device's code changes in place, which the scanner may take for the same item with
        /// new contents rather than for a new item.
        func dataScanner(_ dataScanner: DataScannerViewController, didUpdate updatedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            report(updatedItems)
        }

        private func report(_ items: [RecognizedItem]) {
            for item in items {
                if case let .barcode(barcode) = item, let string = barcode.payloadStringValue {
                    onScan(string)
                }
            }
        }
    }
}
