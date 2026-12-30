import Foundation
import OopsCore

extension ProviderStore {
    /// The model that transcribes a walkthrough: the one `chosen` for it while it is installed, else Dictate's. Its voice
    /// never leaves this Mac, so where Dictate uses OpenAI this is the first installed model. Nil when there is none.
    func narrator(_ local: LocalModels, chosen: String?) -> SpeechModel? {
        let installed = local.installed
        if let model = installed.first(where: { $0.id == chosen }) { return model }
        if dictatesWithOpenAI(local) { return installed.first }
        return installed.first { dictateModel(local) == .local($0.id) }
    }

    /// What transcribes a walkthrough: Dictate's model with its language and vocabulary, or another one on its own terms.
    func narrationModel(_ local: LocalModels, chosen: String? = nil, override: String?, entries: [VocabularyEntry])
        -> (file: URL, language: String?, vocabulary: VocabularyDelivery?)? {
        if override?.isEmpty != false {
            guard let model = narrator(local, chosen: chosen), let file = local.fileURL(model.id) else { return nil }
            if dictateModel(local) == .local(model.id) {
                return (file, dictationLanguageHint(local, override: nil), dictationVocabulary(local, override: nil, entries: entries))
            }
            return (file, model.runtimeLanguageHint(for: model.automaticLanguage), VocabularyRouting.delivery(of: entries, to: .local(model.architecture)))
        }
        guard let file = DictationSession.modelURL(dictationModelPath(local, override: override)) else { return nil }
        return (file, dictationLanguageHint(local, override: override), dictationVocabulary(local, override: override, entries: entries))
    }
}
