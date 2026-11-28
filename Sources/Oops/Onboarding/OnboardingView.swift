import AppKit
import OopsCore
import SwiftUI

struct OnboardingView: View {
    typealias Step = OnboardingStep
    let close: () -> Void
    let presentation: WelcomePresentation
    let turningOn: OnboardingFeature?
    /// A first run not finished yet: it remembers its step. Show welcome replays from Hello and remembers nothing.
    private let resumable: Bool
    /// The step an unfinished onboarding left off at, which it reopens at instead of Hello.
    private let resume: Step?
    @State private var director = HelloDirector()
    @State private var features: FeaturesStep
    @State private var speech: OnboardingSpeechModel
    /// The step to come back to once the Provider step, opened from the pill, has set up an OpenAI key.
    @State private var detour: Step?
    @State private var wantsOpenAI = false
    @State private var providers: ProviderStep
    @State private var shortcut: ShortcutStep
    @State private var dictateShortcut: ShortcutStep
    @State private var actionsShortcut: ShortcutStep
    @State private var microphone: MicrophoneStep
    @State private var accessibility = AccessibilityStep()
    @State private var tryIt: TryItStep
    @State private var dictateTry: DictateTryStep
    @State private var actionsTry: ActionsTryStep
    /// Try it has moved from Fix's beat to the spoken one, or on to the wheel's.
    @State private var speaking = false
    @State private var shortening = false
    @State private var home: HomeStep
    @State private var step = Step.hello
    /// The companion drop has left Hello's finale for the step's header.
    @State private var dropAtStep = false
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    private var reduceMotion: Bool { systemReduceMotion || DebugFlags.brandReduceMotion }

    init(preferences: Preferences?, presentation: WelcomePresentation, turningOn: OnboardingFeature?, close: @escaping () -> Void) {
        self.presentation = presentation; self.turningOn = turningOn
        _features = State(initialValue: FeaturesStep(saves: preferences != nil, only: turningOn))
        let speech = OnboardingSpeechModel(providers: preferences?.providers)
        _speech = State(initialValue: speech)
        _providers = State(initialValue: ProviderStep(preferences: preferences))
        let shortcut = ShortcutStep(saves: preferences != nil)
        _shortcut = State(initialValue: shortcut)
        let dictateShortcut = ShortcutStep(saves: preferences != nil, action: .dictate)
        _dictateShortcut = State(initialValue: dictateShortcut)
        let actionsShortcut = ShortcutStep(saves: preferences != nil, action: .actions)
        _actionsShortcut = State(initialValue: actionsShortcut)
        _actionsTry = State(initialValue: ActionsTryStep(preferences: preferences, keys: actionsShortcut))
        _dictateTry = State(initialValue: DictateTryStep(preferences: preferences, keys: dictateShortcut, speech: speech))
        _microphone = State(initialValue: MicrophoneStep(saves: preferences != nil))
        // Try it's Change records with the Shortcut step's own recorder.
        _tryIt = State(initialValue: TryItStep(preferences: preferences, shortcuts: shortcut))
        _home = State(initialValue: HomeStep(saves: preferences != nil))
        self.close = close
        resumable = preferences != nil && !OnboardingWindow.finished && turningOn == nil
        resume = resumable ? UserDefaults.standard.string(forKey: OnboardingWindow.resumeKey).flatMap(Step.init(rawValue:)) : nil
    }

    /// The steps after Hello, which the dots count: the ones the chosen features need.
    private var setup: [Step] { turningOn == nil ? Step.setup(for: features.chosen) : [.shortcut, .tryIt] }

    /// Whether the steps cover `feature`: all of today's flow is Fix's, and the choice decides once it is asked.
    private func asksFor(_ feature: OnboardingFeature) -> Bool {
        if let turningOn { return feature == turningOn }
        return setup.contains(.features) ? features.chosen.contains(feature) : feature == .fix
    }

    /// Fix's try is done: its reply is sent, and Léa's next question waits for a spoken answer.
    private func speak() {
        dictateTry.earlier = tryIt.conversation.messages + [(tryIt.sentText, true)]
        // The replay's thread is Hello's cinema, the live one dinner plans.
        if !tryIt.isLive { dictateTry.question = "want me to grab you a drink?" }
        withAnimation(.easeInOut(duration: 0.45)) { speaking = true }
    }

    /// The last beat's reply is sent, and Léa asks for a lift: the reply Oops wrote waits for the wheel.
    private func shorten(after beat: OnboardingFeature) {
        actionsTry.earlier = beat == .dictate ? dictateTry.thread : tryIt.conversation.messages + [(tryIt.sentText, true)]
        // The beat leaving gives the hotkeys back as it stops: now, not as its view fades out after the wheel's has
        // appeared, or a played wheel beat would never hear its shortcut.
        if beat == .dictate { dictateTry.stop() } else { tryIt.stop() }
        withAnimation(.easeInOut(duration: 0.45)) { shortening = true }
    }

    /// Try it's beats as things stand: Dictate's and the wheel's need their shortcuts saved, which a run that saves
    /// nothing only plays.
    private var tries: [OnboardingFeature] {
        Step.tries(for: Set(OnboardingFeature.allCases.filter(asksFor)),
                   dictateShortcut: !dictateShortcut.saves || ShortcutSettings.shared.shortcut(.dictate) != nil,
                   actionsShortcut: !actionsShortcut.saves || ShortcutSettings.shared.shortcut(.actions) != nil)
    }

    private func advance() {
        // The short run a new-feature card opens ends with its last step.
        guard let next = step.next(in: setup, tries: tries) else { return turningOn == nil ? () : close() }
        withAnimation(.easeInOut(duration: 0.45)) { step = next }
    }

    var body: some View {
        // The first step waits for Hello's finale to clear.
        let entrance = AnyTransition.opacity.animation(.easeOut(duration: 0.45).delay(0.3))
        ZStack {
            HelloScene(director: director, handedOff: step != .hello, visible: presentation.visible) { begin() }
                .disabled(step != .hello)
                // Behind a setup step Hello is wallpaper: VoiceOver reads the step, not Hello's drops.
                .accessibilityHidden(step != .hello)
            switch step {
            case .hello: EmptyView()
            case .features:
                FeaturesStepView(step: features) {
                    features.commit()
                    if features.chosen.contains(.dictate) { speech.start() }
                    advance()
                }
                .transition(entrance)
            case .provider:
                ProviderStepView(step: providers, next: leaveProvider).transition(setup.first == .provider ? entrance : .opacity)
            case .shortcut:
                ShortcutStepView(fix: asksFor(.fix) ? shortcut : nil, dictate: asksFor(.dictate) ? dictateShortcut : nil,
                                 actions: asksFor(.actions) ? actionsShortcut : nil, microphone: microphone, next: advance)
                    .transition(.opacity)
            case .accessibility:
                AccessibilityStepView(step: accessibility, next: advance).transition(.opacity)
            case .tryIt:
                if shortening || tries.first == .actions {
                    ActionsTryView(step: actionsTry, fix: tryIt, next: advance).transition(.opacity)
                } else if speaking || !asksFor(.fix) {
                    DictateTryView(step: dictateTry, fix: tryIt, next: { tries.contains(.actions) ? shorten(after: .dictate) : advance() },
                                   change: changeDictateShortcut).transition(.opacity)
                } else {
                    TryItStepView(step: tryIt, next: { tries.contains(.dictate) ? speak() : tries.contains(.actions) ? shorten(after: .fix) : advance() })
                        .transition(.opacity)
                }
            case .home:
                HomeStepView(step: home).transition(.opacity)
            }
            if step != .hello {
                OnboardingProgress(steps: setup.count, current: setup.firstIndex(of: step) ?? 0)
                    .onboardingFooterRow(.center)
                    .transition(.opacity)
            }
            // Escape skips Hello to Set up, then closes. Out of the Tab loop: an invisible stop that Space
            // pressed would close onboarding.
            Button("") { if step == .provider, providers.showingAPI { providers.backFromAPI() }
                else if step == .hello, director.stage != .finale { director.skip() }
                else { close() }
            }
                .keyboardShortcut(.cancelAction).focusable(false).opacity(0).accessibilityHidden(true)
        }
        .overlay(alignment: .topTrailing) {
            ZStack {
                if speech.started, !speech.dismissed, step != .hello, step != .home, features.chosen.contains(.dictate) {
                    SpeechModelPill(speech: speech, useOpenAIKey: useOpenAIKey)
                        .padding(.top, 16).padding(.trailing, 20)
                        .transition(.scale(scale: 0.7, anchor: .trailing).combined(with: .opacity))
                        .environment(\.colorScheme, .dark)
                }
            }
            // The pill's own: on the whole window it would also animate the first layout of a run that starts
            // with the download, and the scene would grow from a corner.
            .animation(reduceMotion ? nil : .spring(duration: 0.5, bounce: 0.3), value: speech.started && !speech.dismissed)
        }
        .overlayPreferenceValue(OnboardingDropKey.self) { anchors in
            GeometryReader { proxy in
                // Try it has the real drop, over its composer.
                if step != .hello, step != .tryIt, let anchor = anchors[dropAtStep ? "step" : "finale"] { companion(in: proxy[anchor]) }
            }
            .allowsHitTesting(false)
        }
        .onAppear {
            OnboardingWindow.shared.tryIt = tryIt
            if let turningOn {
                director.settle(); step = .shortcut; dropAtStep = true
                if turningOn == .dictate { speech.start() }
                return
            }
            #if DEBUG
            if DebugFlags.setupFirst { director.settle(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { begin() }; return }
            if let name = DebugFlags.onboardingStep, let target = Step(rawValue: name) {
                director.settle(); step = target; dropAtStep = true
                if DebugFlags.onboardingDefaultShortcut, let chord = ShortcutSettings.shared.defaultShortcut(.correct) { shortcut.seed(chord, phase: .waiting) }
                // After the step's own start, which listens the way the step needs.
                if DebugFlags.onboardingRecording { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { if target == .tryIt { tryIt.change() } else { shortcut.change() } } }
                return
            }
            if DebugFlags.brandReview { director.settle(); return }
            #endif
            if let resume {
                // A Try it left with nothing to try (Dictate alone, its shortcut gone since) reopens past it.
                director.settle(); step = resume == .tryIt && tries.isEmpty ? resume.next(in: setup, tries: []) ?? resume : resume; dropAtStep = true
                // A relaunch mid-way picks the download up where it stopped.
                if resume != .features, setup.contains(.features), features.chosen.contains(.dictate) { speech.start() }
                return
            }
            director.play()
        }
        .onChange(of: step) { _, now in
            if resumable, now != .hello { UserDefaults.standard.set(now.rawValue, forKey: OnboardingWindow.resumeKey) }
        }
        .environment(\.onboardingEffectsVisible, presentation.visible)
        .onDisappear { director.stop(); providers.stop(); shortcut.stop(); dictateShortcut.stop(); actionsShortcut.stop(); accessibility.stop(); tryIt.stop()
            dictateTry.stop(); actionsTry.stop()
        }
    }

    /// The pill's "Use an OpenAI key": the Provider step's own API setup, opened on OpenAI, from whichever step this is.
    private func useOpenAIKey() {
        speech.pause()
        wantsOpenAI = true
        if step != .provider { detour = step; withAnimation(.easeInOut(duration: 0.45)) { step = .provider } }
        providers.openAPI(preset: ProviderPreset(id: "openai"))
    }

    /// Past the Provider step: a key set up for dictation makes OpenAI its model; without one the download resumes.
    private func leaveProvider() {
        if wantsOpenAI {
            wantsOpenAI = false
            if let reference = OnboardingWindow.shared.preferences?.providers.openAIDictateReference { speech.useOpenAI(reference) } else { speech.resume() }
        }
        guard let back = detour else { return advance() }
        detour = nil
        withAnimation(.easeInOut(duration: 0.45)) { step = back }
    }

    /// Try it's way back when nothing reached Oops: the Shortcut step, recording Dictate's keys again.
    private func changeDictateShortcut() {
        dictateShortcut.change()
        withAnimation(.easeInOut(duration: 0.45)) { step = .shortcut }
    }

    /// Set up: the drop appears exactly over the finale's own, which hides, then flies to the step.
    private func begin() {
        if reduceMotion {
            dropAtStep = true
            withAnimation(.easeOut(duration: 0.2)) { step = setup[0] }
            return
        }
        step = setup[0]
        DispatchQueue.main.async {
            withAnimation(.spring(duration: 0.85 * DebugFlags.brandTransitionScale, bounce: 0.18)) { dropAtStep = true }
        }
    }

    /// The eyes follow whichever recorder is on stage: the first not in yet (Dictate's until the microphone is too),
    /// else the last.
    private var shortcutEyes: (CGSize, Double, Double) {
        let order = [(OnboardingFeature.fix, shortcut), (.dictate, dictateShortcut), (.actions, actionsShortcut)].filter { asksFor($0.0) }.map(\.1)
        let keys = order.first { $0.phase != .accepted || ($0 === dictateShortcut && microphone.state != .granted) } ?? order.last ?? shortcut
        let refused = microphone.state == .refused
        return (keys.look, refused ? 0.55 : keys.lid, refused ? 0 : keys.check)
    }

    private func companion(in rect: CGRect) -> some View {
        let eyes: (CGSize, Double, Double) = if !dropAtStep { (BrandWordmark.characterLook(director.finaleLook), director.finaleLid, 0) }
            else if step == .shortcut { shortcutEyes }
            else if step == .accessibility { (accessibility.look, accessibility.lid, accessibility.check) }
            else if step == .home { (home.look, 0, 0) }
            else if step == .features { (features.look, 0, 0) }
            else if providers.showingAPI {
                (CGSize(width: providers.api.enteringKey ? -0.65 : 0, height: providers.api.passed ? 0 : providers.api.enteringKey ? -0.25 : 0.65), providers.api.busy ? 0.25 : providers.api.error == nil ? 0 : 0.55,
                 providers.api.passed ? 1 : 0)
            } else { (providers.look, providers.lid, providers.check) }
        // On the Accessibility step the drop is what gets dragged: it lifts under the pointer and
        // steps aside while the pointer carries it.
        let lifted = step == .accessibility && accessibility.hovering && !accessibility.carried
        let carried = step == .accessibility && accessibility.carried
        return Color.clear.frame(width: rect.width, height: rect.height)
            .glassEffect(.clear, in: .circle)
            .overlay {
                BrandCharacterRim().fill(.white, style: FillStyle(eoFill: true))
                    .opacity(dropAtStep ? 0 : 1)
            }
            .overlay { DashEyes(look: eyes.0, lid: eyes.1, check: eyes.2, ink: .white, halo: .black.opacity(0.35)) }
            .animation(reduceMotion ? nil : .spring(duration: 0.35), value: providers.api.phase)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: providers.api.enteringKey)
            .scaleEffect(carried ? 0.6 : lifted ? 1.08 : 1)
            .opacity(carried ? 0 : 1)
            .shadow(color: .black.opacity(lifted ? 0.25 : 0), radius: 18, y: 10)
            .position(x: rect.midX, y: rect.midY)
            .accessibilityHidden(true)
    }
}
