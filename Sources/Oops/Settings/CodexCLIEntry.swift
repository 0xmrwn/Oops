import AppKit
import SwiftUI

struct CodexCLIEntry: View {
    let store: ProviderStore

    var body: some View {
        HStack(spacing: 12) {
            Image("CodexMark", bundle: .main).renderingMode(.template).resizable().interpolation(.high)
                .frame(width: 18, height: 18).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Codex CLI").fontWeight(.semibold)
                Text(store.codexProblem == nil ? "Sign in with codex login in Terminal." : "Install Codex to run it from Actions.")
                    .secondaryText()
            }
            Spacer(minLength: 8)
            if let problem = store.codexProblem { StatusBadge(problem, ok: false) }
            Button("Setup") {
                if let url = URL(string: "https://developers.openai.com/codex/cli") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.settingsGlass)
        }
        .padding(.vertical, 8)
    }
}
