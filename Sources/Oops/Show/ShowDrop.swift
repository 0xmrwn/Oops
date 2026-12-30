import AppKit
import OopsCore
import SwiftUI

/// What Show's capsule says.
enum ShowDropState: Equatable, Sendable {
    /// Asked for, and nothing is recording yet.
    case starting
    case recording
    case finalizing
    /// Written, and its handoff is on the clipboard. It may lack something it should have.
    case copied(ShowShortfall?)
    /// Written, and the clipboard was left alone.
    case ready(ShowShortfall?)
    /// The walkthrough to copy again was deleted since.
    case gone
    case cancelled
    case need(ShowNeed)
    /// What was missing was just allowed, at a press that recorded nothing.
    case allowed
    case failed(ShowFailure)

    var isReady: Bool {
        switch self {
        case .copied, .ready: true
        default: false
        }
    }

    /// The words in the capsule. A recording shows its voice, time and marks instead, after a moment of these.
    func text(marks: Int) -> String {
        switch self {
        case .starting: "Starting"
        case .recording: "Recording this display"
        case .finalizing: switch marks {
            case 0: "Preparing"
            case 1: "Preparing 1 mark"
            default: "Preparing \(marks) marks"
            }
        case .copied(nil): "Walkthrough copied"
        case .copied(let shortfall?): "Copied, " + shortfall.text
        case .ready(nil): "Walkthrough ready"
        case .ready(let shortfall?): "Ready, " + shortfall.text
        case .gone: "Walkthrough deleted"
        case .cancelled: "Discarded"
        case .need(let need): need.text
        case .allowed: "Ready, press again"
        case .failed(let failure): failure.message
        }
    }
}

private extension ShowShortfall {
    var text: String {
        switch self {
        case .transcript: "without a transcript"
        case .voice: "some voice is missing"
        case .pictures: "some pictures are missing"
        }
    }
}

extension ShowNeed {
    var text: String {
        switch self {
        case .screen: "To record this display, allow it"
        case .microphone: "To record your voice, allow it"
        case .microphoneSettings: "Microphone access is off"
        case .relaunch: "Relaunch Oops to record"
        }
    }

    /// What the button beside it does, and the menu's item.
    var action: String {
        switch self {
        case .screen: "Allow Screen Recording"
        case .microphone: "Allow the microphone"
        case .microphoneSettings: "Open Microphone settings"
        case .relaunch: "Relaunch Oops"
        }
    }

    var symbol: String {
        switch self {
        case .screen, .microphone: "arrow.right"
        case .microphoneSettings: "gearshape"
        case .relaunch: "arrow.clockwise"
        }
    }
}

extension ShowFailure {
    var message: String {
        switch self {
        case .turnedOff(let app): "Off in " + app.name
        case .appDenied: "Can’t record this app"
        case .noDisplay: "No display to record"
        case .screen: "Couldn’t record the screen"
        case .microphone: "No microphone"
        case .saving: "Couldn’t save the recording"
        }
    }

    /// For the log, which never names an app.
    var name: String {
        switch self {
        case .turnedOff: "turnedOff"
        case .appDenied: "appDenied"
        case .noDisplay: "noDisplay"
        case .screen: "screen"
        case .microphone: "microphone"
        case .saving: "saving"
        }
    }
}

/// The capsule as a walkthrough sees it: claimed for the recording, told each state, and let go.
@MainActor protocol ShowDrop: AnyObject {
    /// Takes the capsule; false while another feature holds it. `busy` keeps it held while the walkthrough is at work.
    func claim(busy: @escaping () -> Bool) -> Bool
    /// Shows `state` on `target`'s display, with `action` to press beside it or none. A state that isn't work under way
    /// leaves by itself after a while.
    func show(_ state: ShowDropState, action: DropAction?, on target: ShowTarget?)
    /// A mark was made; `count` so far.
    func marked(_ count: Int)
    func leave()
}

@MainActor @Observable final class ShowDropModel {
    var state = ShowDropState.starting
    var action: DropAction?
    var marks = 0
    var startedAt: Date?
    /// The recording just began, and the capsule still says what it records.
    var introducing = false
    /// Where the eyes look, -1 to 1 each way, y down.
    var look = CGSize.zero
    let loudness: DictationLoudnessFeed
    init(loudness: DictationLoudnessFeed) { self.loudness = loudness }
}

/// Show's capsule in the panel the features share, low and centred on the display being recorded. With nothing to press
/// in it, it follows the pointer with its eyes, clears as the pointer comes near and never takes a click.
@MainActor final class ShowDropOwner: ShowDrop {
    private static let size = CGSize(width: DropShelf.width + 28, height: CapsulePanel.standard.height)
    private let owner: DropOwner
    private let model: ShowDropModel
    private let outline = ShowOutline()
    private let pin = ShowPinFlash()
    private let follower: ShowPointerFollower
    private let pointer: () -> CGPoint
    /// The display the capsule was last placed on, until it leaves.
    private var placed: ShowTarget?
    private var introduction: Task<Void, Never>?
    private var panel: CapsulePanel { owner.panel }

    init(owner: DropOwner, loudness: DictationLoudnessFeed, pointer: @escaping () -> CGPoint = { NSEvent.mouseLocation }) {
        self.owner = owner; self.pointer = pointer
        let model = ShowDropModel(loudness: loudness)
        self.model = model
        follower = ShowPointerFollower(panel: owner.panel, pointer: pointer) { model.look = $0 }
    }

    func claim(busy: @escaping () -> Bool) -> Bool {
        // Once nothing is at work its words only tell of what happened: another feature may take the capsule over.
        owner.claim(.show, busy: busy, passive: { !busy() }, released: { [weak self] in self?.released() }, size: Self.size,
                    centred: true) { [model, capsule = owner.panel.model] in
            AnyView(ShowDropView(model: model, capsule: capsule))
        }
    }

    func show(_ state: ShowDropState, action: DropAction?, on target: ShowTarget?) {
        introduction?.cancel(); introduction = nil
        if state == .starting { model.marks = 0; model.startedAt = nil }
        model.introducing = state == .recording
        if state == .recording { model.startedAt = Date(); introduce(target) }
        model.state = state
        model.action = action
        if placed != target || !panel.isShown {
            panel.fly(geometry: nil, fixed: .bottom, anchor: target?.frame)
            placed = target
        }
        panel.present()
        panel.panel.ignoresMouseEvents = action == nil
        if action == nil { follower.start() } else { follower.stop(); panel.panel.alphaValue = 1 }
        settle()
        announce(state == .recording ? target.map { "Recording " + $0.name } ?? state.text(marks: 0) : state.text(marks: model.marks))
    }

    func marked(_ count: Int) {
        model.marks = count
        // A pointer on another display marks no place.
        let pointer = pointer()
        if let screen = placed?.screen, NSMouseInRect(pointer, screen.frame, false) { pin.flash(count, at: pointer, on: screen) }
        announce("Mark \(count)")
    }

    /// Another feature may have taken the capsule over since: it stays.
    func leave() { if owner.claimant == .show { panel.hide() } }

    /// Says which display is recorded, in the capsule and around the display itself, then makes room for the voice.
    private func introduce(_ target: ShowTarget?) {
        if let screen = target?.screen { outline.flash(on: screen) }
        introduction = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled else { return }
            self?.model.introducing = false
        }
    }

    /// How long each state stays, as the other drops' do: something to press for longer than something to read.
    private func settle() {
        switch model.state {
        case .starting, .recording, .finalizing: panel.cancelTimedHide()
        case .cancelled: panel.hide(after: 0.9)
        case .copied, .gone, .allowed: panel.hide(after: ResultTiming.seconds)
        case .need: panel.hide(after: 12)
        case .ready, .failed: panel.hide(after: model.action == nil ? ResultTiming.seconds : 8)
        }
    }

    /// The capsule is leaving, or another feature has taken it: the panel goes back as it was found. One that leaves
    /// stays as clear as it is and lets clicks through, and comes back whole once it has gone.
    private func released() {
        introduction?.cancel(); introduction = nil
        placed = nil
        follower.stop()
        DispatchQueue.main.async { [owner, panel] in
            guard panel.isShown, owner.claimant != .show else { return }
            panel.panel.alphaValue = 1; panel.panel.ignoresMouseEvents = false
        }
    }

    private func announce(_ text: String) {
        NSAccessibility.post(element: panel.panel, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
    }
}
