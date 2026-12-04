import AppKit
import OopsCore
import SwiftUI

/// Debug tools → Dictation log, beside Fix's debug log and with its own switch: Fix's never turns it on.
struct DictationDebugLogRow: View {
    @AppStorage(DictationDebugLog.key) private var recording = false
    @State private var size = 0
    @State private var confirmingDelete = false
    @State private var deleteError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Text("Dictation log").fontWeight(.medium)
                    InfoTip("Keeps every dictation on this Mac: its audio as the speech model heard it (about 4 MB a minute), the model’s transcript and the text written, to train a transcriber. Nothing leaves this Mac.")
                }
                Spacer()
                if size > 0 {
                    Text(Int64(size).formatted(.byteCount(style: .file))).secondaryText().monospacedDigit()
                    Button { reveal() } label: { Label("Log", systemImage: "doc.text.magnifyingglass") }
                        .buttonStyle(.settingsGlass).help("Show the dictation log and its audio in Finder")
                    Button { confirmingDelete = true } label: { Label("Delete", systemImage: "trash") }.buttonStyle(.settingsGlass)
                }
                Toggle("Dictation log", isOn: $recording).settingsSwitch().labelsHidden()
            }
            if let deleteError {
                Label(deleteError, systemImage: "exclamationmark.triangle").font(.callout).secondaryText()
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .onAppear(perform: measure)
        .onChange(of: recording) { measure() }
        .confirmationDialog("Delete the dictation log?", isPresented: $confirmingDelete) {
            Button("Delete Log", role: .destructive) {
                do { try DictationDebugLog.store.deleteAll(); deleteError = nil } catch { deleteError = "Couldn’t delete the log. \(error.localizedDescription)" }
                measure()
            }
        } message: {
            Text("Every recorded dictation and its audio are removed. This can’t be undone.")
        }
    }

    private func reveal() {
        let store = DictationDebugLog.store
        let audio = FileManager.default.fileExists(atPath: store.audioDirectory.path) ? [store.audioDirectory] : []
        NSWorkspace.shared.activateFileViewerSelecting(store.files() + audio)
    }

    private func measure() { size = DictationDebugLog.store.size }
}
