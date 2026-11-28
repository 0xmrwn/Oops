/// A feature first run can turn on.
public enum OnboardingFeature: String, CaseIterable, Sendable {
    case fix, dictate, actions
}

/// First run's steps. An unfinished first run saves the raw value to reopen at.
public enum OnboardingStep: String, Sendable {
    case hello, features, provider, shortcut, accessibility, tryIt, home

    /// The steps after Hello, which the dots count: first run opens by asking what Oops is for and keeps the
    /// steps `features` need.
    public static func setup(for features: Set<OnboardingFeature>) -> [OnboardingStep] {
        // Fix and Actions need a text provider (the starter actions run on Fix's model); dictation's model is
        // Oops's own download.
        let provider = features.contains(.fix) || features.contains(.actions)
        return [.features] + (provider ? [.provider] : []) + [.shortcut, .accessibility, .tryIt, .home]
    }

    /// Try it's beats, in order: Fix's, the spoken one, then the wheel. A feature with no shortcut is off, so the
    /// beats of the two without a default need theirs saved: skipped at the Shortcut step, there are no keys to press.
    public static func tries(for features: Set<OnboardingFeature>, dictateShortcut: Bool, actionsShortcut: Bool) -> [OnboardingFeature] {
        OnboardingFeature.allCases.filter { feature in
            features.contains(feature) && (feature != .dictate || dictateShortcut) && (feature != .actions || actionsShortcut)
        }
    }

    /// The step after this one in `steps`. A Try it with nothing to try is passed over.
    public func next(in steps: [OnboardingStep], tries: [OnboardingFeature]) -> OnboardingStep? {
        guard let index = steps.firstIndex(of: self) else { return nil }
        return steps.dropFirst(index + 1).first { $0 != .tryIt || !tries.isEmpty }
    }
}
