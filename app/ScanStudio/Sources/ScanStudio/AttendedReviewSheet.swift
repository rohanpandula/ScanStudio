import AppKit
import SwiftUI

struct AttendedReviewButton: View {
    let count: Int
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(
                count == 1 ? "Review 1 frame…" : "Review \(count) frames…",
                systemImage: "rectangle.grid.2x2"
            )
        }
        .buttonStyle(.bordered)
        .tint(.scanStudioAmber)
        .font(.system(size: 11, weight: .medium))
        .help("Check the original batch before deciding whether to scan.")
    }
}

/// Show the uncropped, as-scanned boundaries. No simulated placeholders
/// or inferred frame range can stand in for missing review evidence.
struct AttendedReviewSheet: View {
    let frames: [Int]
    let images: [Int: NSImage]
    let isCurrent: Bool
    let cancel: () -> Void
    let confirm: () -> Void

    private var canConfirm: Bool {
        isCurrent && !frames.isEmpty && frames.allSatisfy { images[$0]?.isValid == true }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Check the frame boundaries")
                .font(.system(size: 20, weight: .semibold))
            Text(frames.count > 4
                 ? "Scroll to check all \(frames.count) previews. Cancel if a picture is cut off or shows part of the next frame."
                 : "Check every preview. Cancel if a picture is cut off or shows part of the next frame.")
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                    ForEach(frames, id: \.self) { frame in
                        VStack(spacing: 6) {
                            Group {
                                if let image = images[frame], image.isValid {
                                    Image(nsImage: image)
                                        .resizable()
                                        .scaledToFit()
                                        .accessibilityLabel("Original preview for frame \(frame)")
                                } else {
                                    Label("Preview unavailable", systemImage: "photo.badge.exclamationmark")
                                        .foregroundStyle(Color.scanStudioAmber)
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                            .background(Color.black)
                            .clipShape(RoundedRectangle(cornerRadius: 5))
                            Text("Frame \(frame)")
                                .font(.system(size: 12, weight: .medium))
                                .monospacedDigit()
                        }
                    }
                }
                .padding(.horizontal, 4)
            }
            .frame(height: frames.count > 2 ? 310 : 152)

            Group {
                if !isCurrent {
                    Text("The scan request changed. Cancel and preview the film again.")
                } else if !canConfirm {
                    Text("A preview is missing. Cancel and preview the film again.")
                } else {
                    Text("Confirming moves the film and retries this batch once.")
                }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(Color.scanStudioAmber)

            HStack {
                Button("Cancel", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button(
                    frames.count == 1 ? "Confirm & Scan 1 Frame" : "Confirm & Scan \(frames.count) Frames"
                ) {
                    guard canConfirm else { return }
                    confirm()
                }
                .buttonStyle(.borderedProminent)
                .tint(.scanStudioAmber)
                .amberProminentLabel()
                .disabled(!canConfirm)
            }
        }
        .padding(22)
        .frame(width: 560)
        .foregroundStyle(Color.scanStudioPrimaryText)
        .background(Color.scanStudioWorkspace)
    }
}
