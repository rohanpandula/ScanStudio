import ScanStudioKit
import SwiftUI

struct RollFolderRow: View {
    let hasRoll: Bool
    let location: String
    let warning: String?
    let choose: () -> Void
    let restore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(hasRoll && location.isEmpty ? "Using the roll’s saved locations." :
                    OutputLocationPresentation.summary(hasOpenProject: hasRoll, customLocation: location))
                    .font(.system(size: 11))
                    .foregroundStyle(Color.scanStudioSecondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if hasRoll {
                    Button("Change…", action: choose)
                        .controlSize(.small)
                        .help("Choose a folder for the enabled outputs")
                }
            }
            if hasRoll, let warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.scanStudioAmber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if hasRoll && !location.isEmpty {
                Button("Use saved locations", action: restore)
                    .controlSize(.small)
                    .help("Clear the custom folder for this roll")
            }
        }
    }
}
