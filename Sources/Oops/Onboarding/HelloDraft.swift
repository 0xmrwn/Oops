import Foundation
import OopsCore

/// A draft Hello corrects. Every `after` is what the real pipeline returned for its `before` (Claude
/// Haiku, low effort, through `oops-eval run` with the shipping prompt), never an answer written by
/// hand: rerun design/onboarding/hello-drafts.jsonl after a prompt change and paste the outputs back.
struct HelloDraft: Identifiable {
    enum App: CaseIterable { case chat, mail, doc, page, tracker, note, messenger }
    let app: App
    let before: String
    let after: String
    /// Its window on Hello's 1200 × 750 desktop.
    let frame: CGRect
    var rightToLeft = false
    var language = "en"
    var id: App { app }

    /// The same diff, count and highlights as a real correction.
    var diff: WordDiff { WordDiff(before: before, after: after) }
    @MainActor var label: String { TestEditorModel.fixesLabel(diff.changes) }
}

extension HelloDraft {
    static let canvas = CGSize(width: 1200, height: 750)

    /// Typed live, close up, before the camera pulls back.
    static let typed = HelloDraft(app: .chat, before: "can you reveiw my PR befor standup? need it merged tody",
                                  after: "can you review my PR before standup? need it merged today",
                                  frame: CGRect(x: 380, y: 240, width: 440, height: 270))

    /// The message the typed draft answers, already in the thread.
    static let opener = "morning! anything blocking you today?"
    /// The spoken beat, once that draft is sent: the colleague's next message, and the reply dictated to it. `spoken`
    /// is what the speech engine returned (Parakeet Unified English) for a clip of that sentence in macOS's Samantha
    /// voice (`say -v Samantha -o … --data-format=LEI16@16000 --channels=1`), never text written by hand: transcribe
    /// the clip again after an engine change and paste the output back.
    static let question = "sure. what changed since yesterday?"
    static let spoken = "I moved the retry logic into its own file and added two tests."

    /// Unsent drafts waiting in other apps, clockwise from the top left: the wave and its rising notes
    /// travel round the screen.
    static let waiting: [HelloDraft] = [
        HelloDraft(app: .mail, before: "Bonjour, je vous envoi le devis demain matin, désolé pour le retart. Bonne journé",
                   after: "Bonjour, je vous envoie le devis demain matin, désolé pour le retard. Bonne journée",
                   frame: CGRect(x: 28, y: 44, width: 336, height: 296), language: "fr"),
        HelloDraft(app: .doc, before: "El informe trimestral esta casi listo, solo falta revisar las sifras de ventas y añadir las conclusiones.",
                   after: "El informe trimestral está casi listo, solo falta revisar las cifras de ventas y añadir las conclusiones.",
                   frame: CGRect(x: 384, y: 32, width: 432, height: 194), language: "es"),
        HelloDraft(app: .page, before: "我现在再开会，等一下在给你打电话", after: "我现在在开会，等一下再给你打电话",
                   frame: CGRect(x: 836, y: 44, width: 336, height: 236), language: "zh-Hans"),
        HelloDraft(app: .tracker, before: "can someone take a look at teh PR before tonite? the fix is in `RetryPolicy.swift`",
                   after: "can someone take a look at the PR before tonight? the fix is in `RetryPolicy.swift`",
                   frame: CGRect(x: 836, y: 300, width: 336, height: 318)),
        HelloDraft(app: .note, before: "ricordarsi di inviare il preventivo, e prenotare la salla per la riunione di venerdi",
                   after: "ricordarsi di inviare il preventivo, e prenotare la sala per la riunione di venerdì",
                   frame: CGRect(x: 384, y: 528, width: 432, height: 198), language: "it"),
        HelloDraft(app: .messenger, before: "الاجتماغ غدا الساعه العاشرة، لا تتاخر من فضلك", after: "الاجتماع غدا الساعة العاشرة، لا تتأخر من فضلك",
                   frame: CGRect(x: 28, y: 362, width: 336, height: 346), rightToLeft: true, language: "ar")
    ]
}
