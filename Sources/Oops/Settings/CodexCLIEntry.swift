import AppKit
import OopsCore
import SwiftUI

struct CodexCLIEntry: View {
    let store: ProviderStore

    var body: some View {
        HStack(spacing: 12) {
            Image("CodexMark", bundle: .main).renderingMode(.template).resizable().interpolation(.high)
                .frame(width: 18, height: 18).frame(width: 24).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("Codex CLI").fontWeight(.semibold)
                Text(store.codexProblem == nil ? "Use Oops’s sign-in command in Terminal." : "Install Codex to run it from Actions.")
                    .secondaryText()
            }
            Spacer(minLength: 8)
            if let problem = store.codexProblem { StatusBadge(problem, ok: false) }
            if let executable = CodexAgent.locate(), let launcher = Bundle.main.executableURL {
                Button("Copy Sign-in Command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(CodexLogin.command(launcher: launcher, executable: executable), forType: .string)
                }
                .buttonStyle(.settingsGlass)
            }
            Button("Setup") {
                if let url = URL(string: "https://developers.openai.com/codex/cli") { NSWorkspace.shared.open(url) }
            }
            .buttonStyle(.settingsGlass)
        }
        .padding(.vertical, 8)
    }
}
