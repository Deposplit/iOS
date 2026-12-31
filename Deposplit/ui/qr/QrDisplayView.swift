import hexagon
import SwiftUI

struct QrDisplayView: View {
    @State private var viewModel: QrDisplayViewModel
    @Environment(\.dismiss) private var dismiss

    init(auth: Identity, relaySettings: any RelaySettings) {
        _viewModel = State(initialValue: QrDisplayViewModel(auth: auth, relaySettings: relaySettings))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                if !viewModel.frames.isEmpty {
                    LoopingQrCode(frames: viewModel.frames)
                        .frame(maxWidth: 400, maxHeight: 400)
                        .padding()
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .shadow(radius: 4)
                } else {
                    ProgressView()
                        .frame(width: 300, height: 300)
                }
                if !viewModel.pseudonym.isEmpty {
                    Text(viewModel.pseudonym).font(.title2.weight(.semibold))
                }
                Text("This code keeps changing. Let contacts scan it until every part is read.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .navigationTitle("My QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .onAppear { viewModel.generate() }
        }
    }
}

private struct LoopingQrCode: View {
    let frames: [UIImage]

    var body: some View {
        TimelineView(.periodic(from: .now, by: QrFrames.frameDuration)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / QrFrames.frameDuration)
            Image(uiImage: frames[step % frames.count])
                .interpolation(.none)
                .resizable()
                .scaledToFit()
        }
        .accessibilityElement()
        .accessibilityLabel("My QR Code")
    }
}
