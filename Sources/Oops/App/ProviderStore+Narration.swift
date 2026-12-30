import Foundation
import OopsCore

extension ProviderStore {
    /// What transcribes a walkthrough: Dictate's model with its language and vocabulary. Its voice never leaves this Mac, so
    /// where Dictate uses OpenAI this is the first installed model, on its own terms. Nil when there is none.
    func narrationModel(_ local: LocalModels, override: String?, entries: [VocabularyEntry]) -> (file: URL, language: String?, vocabulary: VocabularyDelivery?)? {
        if override?.isEmpty != false, dictatesWithOpenAI(local) {
            guard let model = local.installed.first, let file = local.fileURL(model.id) else { return nil }
            return (file, model.runtimeLanguageHint(for: model.automaticLanguage), VocabularyRouting.delivery(of: entries, to: .local(model.architecture)))
        }
        guard let file = DictationSession.modelURL(dictationModelPath(local, override: override)) else { return nil }
        return (file, dictationLanguageHint(local, override: override), dictationVocabulary(local, override: override, entries: entries))
    }
}
