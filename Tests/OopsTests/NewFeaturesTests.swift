@testable import Oops
import OopsCore
import Testing

/// What first run offers, and so marks announced: every feature, Actions with Fix and Dictate.
@MainActor struct NewFeaturesTests {
    @Test func `first run offers fix, dictate and actions`() {
        #expect(NewFeatures.offered == [.fix, .dictate, .actions])
    }

    @Test func `after first run no card comes`() {
        let announced = Set(NewFeatures.offered)
        for on in [Set<OnboardingFeature>(), [.fix], [.fix, .dictate]] {
            #expect(FeatureAnnouncement.pending(offered: NewFeatures.offered, on: on, announced: announced) == nil)
        }
    }

    @Test func `someone updating with actions off hears of it once`() {
        #expect(FeatureAnnouncement.pending(offered: NewFeatures.offered, on: [.fix, .dictate], announced: [.dictate]) == .actions)
        #expect(FeatureAnnouncement.pending(offered: NewFeatures.offered, on: [.fix, .dictate], announced: [.dictate, .actions]) == nil)
        #expect(FeatureAnnouncement.pending(offered: NewFeatures.offered, on: [.fix, .dictate, .actions], announced: [.dictate]) == nil)
    }
}
