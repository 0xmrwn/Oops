import AppKit
import Carbon
@testable import Oops
import OopsCore
import SwiftUI
import Testing

/// Show's capsule in the panel the features share, and the chords it takes while it is up.
@MainActor struct ShowDropTests {
    private func drop() -> (DropOwner, ShowDropOwner) {
        let owner = DropOwner()
        return (owner, ShowDropOwner(owner: owner, loudness: DictationLoudnessFeed()))
    }

    @Test func `the other features wait for a walkthrough, and take over what it says afterwards`() {
        let (owner, show) = drop()
        defer { owner.panel.hide() }
        var busy = true
        #expect(show.claim(busy: { busy }))
        show.show(.finalizing, action: nil, on: nil)
        for feature in [DropFeature.fix, .dictate, .agent] {
            #expect(!owner.claim(feature, busy: { true }) { AnyView(EmptyView()) })
        }
        #expect(!owner.hold(.actions, busy: { true }))
        #expect(owner.holder == .show)
        busy = false
        show.show(.copied(nil), action: nil, on: nil)
        #expect(owner.claim(.dictate, busy: { true }) { AnyView(EmptyView()) })
        #expect(!show.claim(busy: { true }), "and Show waits for them")
        owner.panel.present()
        show.leave()
        #expect(owner.panel.isShown, "the drop is no longer Show's to close")
    }

    @Test func `clicks pass through it unless it has something to press`() {
        let (owner, show) = drop()
        defer { owner.panel.hide() }
        #expect(show.claim(busy: { false }))
        show.show(.recording, action: nil, on: nil)
        #expect(owner.panel.panel.ignoresMouseEvents)
        show.show(.need(.screen), action: DropAction(symbol: "arrow.right", label: "Allow") {}, on: nil)
        #expect(!owner.panel.panel.ignoresMouseEvents)
        show.show(.cancelled, action: nil, on: nil)
        #expect(owner.panel.panel.ignoresMouseEvents)
        #expect(!owner.panel.panel.canBecomeKey)
    }

    @Test func `the next feature finds the panel whole and taking clicks`() async throws {
        let (owner, show) = drop()
        defer { owner.panel.hide() }
        #expect(show.claim(busy: { false }))
        show.show(.copied(nil), action: nil, on: nil)
        owner.panel.panel.alphaValue = 0
        #expect(owner.claim(.fix, busy: { true }) { AnyView(EmptyView()) })
        try await Task.sleep(for: .milliseconds(80))
        #expect(owner.panel.panel.alphaValue == 1)
        #expect(!owner.panel.panel.ignoresMouseEvents)
    }

    @Test func `clicks go through the capsule until it has left`() async throws {
        let (owner, show) = drop()
        #expect(show.claim(busy: { false }))
        show.show(.ready(nil), action: nil, on: nil)
        owner.panel.hide()
        try await Task.sleep(for: .milliseconds(80))
        #expect(owner.panel.panel.ignoresMouseEvents, "it is still leaving")
        for _ in 0..<100 where owner.panel.panel.isVisible { try await Task.sleep(for: .milliseconds(20)) }
        #expect(!owner.panel.panel.isVisible && !owner.panel.panel.ignoresMouseEvents)
    }

    @Test func `the capsule clears under the pointer, comes back after it and looks at it`() {
        let (owner, show) = drop()
        defer { owner.panel.hide() }
        #expect(show.claim(busy: { false }))
        show.show(.recording, action: nil, on: nil)
        var look = CGSize.zero
        let follower = ShowPointerFollower(panel: owner.panel) { look = $0 }
        let frame = owner.panel.dropFrame
        for _ in 0..<60 { follower.step(pointer: CGPoint(x: frame.midX, y: frame.midY), dt: 1 / 60) }
        #expect(owner.panel.panel.alphaValue == 0)
        for _ in 0..<120 { follower.step(pointer: CGPoint(x: frame.midX, y: frame.maxY + 600), dt: 1 / 60) }
        #expect(owner.panel.panel.alphaValue == 1)
        #expect(look.height < -0.5, "up, where the pointer is")
    }

    @Test func `a mark widens the capsule once and a failure leaves room for its button`() {
        func width(_ state: ShowDropState, introducing: Bool = false, marks: Int = 0, action: Bool = false) -> CGFloat {
            ShowCapsuleLayout(state, introducing: introducing, marks: marks, action: action).width
        }
        #expect(width(.starting) == EyesDropView.drop)
        #expect(width(.recording, marks: 1) > width(.recording))
        #expect(width(.recording, marks: 1) == width(.recording, marks: 9))
        let failures: [ShowFailure] = [.appDenied, .noDisplay, .screen, .microphone, .saving, .turnedOff(TurnedOffApp(name: String(repeating: "Long name ", count: 9), bundleID: "a.b"))]
        let needs: [ShowNeed] = [.screen, .microphone, .microphoneSettings, .relaunch]
        for state in failures.map(ShowDropState.failed) + needs.map(ShowDropState.need) {
            let layout = ShowCapsuleLayout(state, introducing: false, marks: 0, action: true)
            #expect(layout.width <= DropShelf.width)
        }
        for need in needs { #expect(ShowCapsuleLayout(.need(need), introducing: false, marks: 0, action: true).text == need.text, "read whole") }
    }

    @Test func `its chords never take one that is in use`() throws {
        let mark = ShowCommand.mark.chord, discard = ShowCommand.discard.chord
        #expect(ShowCommand.free([.mark, .discard], taken: []) == [.mark: mark, .discard: discard])
        #expect(ShowCommand.free([.mark, .discard], taken: [mark]) == [.discard: discard])
        #expect(ShowCommand.free([.discard], taken: []) == [.discard: discard])
        #expect(ShowCommand.clash(mark, showOn: true) == .mark)
        #expect(ShowCommand.clash(mark, showOn: false) == nil)

        let toggle = try #require(ShowCommand.defaultToggle([:]))
        #expect(toggle.modifiers == UInt32(optionKey | shiftKey))
        #expect(ShowCommand.clash(toggle, showOn: true) == nil)
        #expect(ShowCommand.defaultToggle([.dictate: toggle]) == nil, "a chord the person chose for Dictate stays Dictate's")
    }

    @Test func `its chords go quiet while a shortcut is being recorded and come back after`() {
        let hotkeys = ShowHotkeys()
        defer { hotkeys.arm([:]) }
        // Chords no one presses, so the test takes nothing from the Mac it runs on.
        let mark = Shortcut(keyCode: UInt32(kVK_F19), modifiers: Shortcut.hyper), moved = Shortcut(keyCode: UInt32(kVK_F20), modifiers: Shortcut.hyper)
        hotkeys.arm([.mark: mark])
        #expect(hotkeys.registered == [.mark: mark])
        hotkeys.isSuspended = true
        #expect(hotkeys.registered.isEmpty)
        hotkeys.arm([.mark: moved])
        #expect(hotkeys.registered.isEmpty, "still being recorded")
        hotkeys.isSuspended = false
        #expect(hotkeys.registered == [.mark: moved], "where the layout has it now")
    }

    @Test func `access taken away is noticed for as long as macOS repeats its old answer`() async {
        var now = false
        let access = ShowSystemAccess(preflight: { true }, probe: { now })
        #expect(await access.current(doubted: false).screen == .granted)
        #expect(await access.current(doubted: true).screen == .off)
        #expect(await access.current(doubted: false).screen == .off, "not back to the old answer")
        now = true
        #expect(await access.current(doubted: false).screen == .granted)
        #expect(await ShowSystemAccess(preflight: { false }, probe: { true }).current(doubted: false).screen == .relaunch)
    }

    @Test func `without its flag Show has no shortcut and no place in the menu's list`() {
        #expect(!ShortcutSettings.Action.available.contains(.show))
        #expect(ShortcutSettings.shared.shortcut(.show) == nil)
        #expect(ShortcutSettings.shared.registration(.show) == .off)
    }

    @Test func `its symbols exist`() {
        let needs: [ShowNeed] = [.screen, .microphone, .microphoneSettings, .relaunch]
        for name in [ShortcutSettings.Action.show.symbol, "stop.circle", "mappin.and.ellipse", "trash"] + needs.map(\.symbol) {
            #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name)")
        }
    }
}
