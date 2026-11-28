import SwiftUI

// Hello's desktop: seven kinds of apps, each recognisable by its colours and layout alone. No app or
// people's names, no logos. Always light, like most people's apps, whatever the system appearance.

/// Hello's desktop is laid out at the camera's closest zoom, in the window's own points, and only ever
/// scaled down: the close-up is drawn 1:1. Scaled up, SwiftUI would magnify layers it already
/// rasterized; scaled by a fraction, every frame is resampled soft.
enum HelloZoom {
    static let factor: CGFloat = 1.85
    /// Window points per design point (the desktop is designed at 1200 × 750); set once, before Hello
    /// is built, by the window that shows it.
    nonisolated(unsafe) static var window: CGFloat = 0.9
    /// The stage, in window points.
    static var stage: CGSize { CGSize(width: HelloDraft.canvas.width * window, height: HelloDraft.canvas.height * window) }
}
/// A size in design points, in the zoomed layout's points.
func u(_ points: CGFloat) -> CGFloat { points * HelloZoom.factor * HelloZoom.window }

/// An app window on Hello's desktop.
struct HelloAppWindow<Content: View>: View {
    var background = Color.white
    @ViewBuilder let content: Content
    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: u(14), style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: u(14), style: .continuous).strokeBorder(.black.opacity(0.18), lineWidth: u(0.5)))
            .shadow(color: .black.opacity(0.35), radius: u(26), y: u(18))
            .environment(\.colorScheme, .light)
    }
}

struct TrafficLights: View {
    var body: some View {
        HStack(spacing: u(7)) {
            ForEach([Color(red: 1, green: 0.37, blue: 0.34), Color(red: 1, green: 0.74, blue: 0.18), Color(red: 0.16, green: 0.78, blue: 0.25)], id: \.self) {
                Circle().fill($0).frame(width: u(11), height: u(11))
            }
        }
    }
}

extension View {
    /// The draft field reports where it is; HelloScene floats its drop above the trailing corner at
    /// native size, outside the scaled desktop, like the real drop's panel above a composer.
    func helloDrop(_ state: HelloWindowState) -> some View {
        anchorPreference(key: HelloFieldsKey.self, value: .bounds) { [state.id: $0] }
    }
}

struct HelloFieldsKey: PreferenceKey {
    static var defaultValue: [HelloDraft.App: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [HelloDraft.App: Anchor<CGRect>], nextValue: () -> [HelloDraft.App: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

func helloSymbol(_ name: String, _ size: CGFloat, _ color: Color = .secondary) -> some View {
    Image(systemName: name).font(.system(size: size, weight: .medium)).foregroundStyle(color)
}

// MARK: Team chat, typed live: a direct message, aubergine sidebar, flat messages

/// No names anywhere: grey bars stand where names would be, and the messages carry the story.
func helloNameBar(_ width: CGFloat, _ color: Color = .black.opacity(0.16), height: CGFloat = 7) -> some View {
    Capsule().fill(color).frame(width: u(width), height: u(height))
}

struct HelloChatApp: View {
    let state: HelloWindowState
    static let aubergine = Color(red: 0.25, green: 0.05, blue: 0.25)
    var body: some View {
        HelloAppWindow {
            HStack(spacing: u(0)) {
                VStack(alignment: .leading, spacing: u(7)) {
                    TrafficLights().padding(.init(top: u(12), leading: u(0), bottom: u(4), trailing: u(0)))
                    helloNameBar(52, .white.opacity(0.85), height: 8).padding(.bottom, u(4))
                    helloNameBar(36, .white.opacity(0.3), height: 5)
                    helloNameBar(58, .white.opacity(0.5)); helloNameBar(46, .white.opacity(0.5))
                    helloNameBar(44, .white.opacity(0.3), height: 5).padding(.top, u(4))
                    HStack(spacing: u(5)) { avatar(warm: false, size: 12); helloNameBar(40, .white.opacity(0.9)) }
                        .padding(u(4)).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: u(5)).fill(Color(red: 0.07, green: 0.39, blue: 0.64)))
                    HStack(spacing: u(5)) { avatar(warm: false, size: 12).opacity(0.6); helloNameBar(50, .white.opacity(0.5)) }.padding(.horizontal, u(4))
                    Spacer()
                }
                .padding(.horizontal, u(9)).frame(width: u(104)).background(Self.aubergine)
                VStack(alignment: .leading, spacing: u(0)) {
                    HStack(spacing: u(7)) { avatar(warm: false, size: 18); helloNameBar(60, .black.opacity(0.22), height: 8) }
                        .padding(.init(top: u(10), leading: u(12), bottom: u(9), trailing: u(12)))
                    Divider()
                    VStack(alignment: .leading, spacing: u(8)) {
                        message(HelloDraft.opener, me: false)
                        if state.sent { message(state.draft.after, me: true).transition(.move(edge: .bottom).combined(with: .opacity)) }
                        if state.answered { message(HelloDraft.question, me: false).transition(.move(edge: .bottom).combined(with: .opacity)) }
                    }
                    .padding(.horizontal, u(12)).padding(.vertical, u(8))
                    // The thread sits on the composer and scrolls up under the header as it grows.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).clipped()
                    HelloDraftText(state: state, size: u(13))
                        .padding(.horizontal, u(10)).padding(.vertical, u(7)).frame(minHeight: u(32))
                        .helloDrop(state)
                        .overlay(RoundedRectangle(cornerRadius: u(8)).strokeBorder(Color(white: 0.73)))
                        .padding(.init(top: u(2), leading: u(10), bottom: u(12), trailing: u(10)))
                }
            }
        }
    }
    private func avatar(warm: Bool, size: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: u(size * 0.22)).fill(LinearGradient(colors: warm ? [Color(red: 0.96, green: 0.64, blue: 0.42), Color(red: 0.88, green: 0.44, blue: 0.29)]
                                                                           : [Color(red: 0.42, green: 0.66, blue: 0.85), Color(red: 0.25, green: 0.5, blue: 0.71)],
                                                                    startPoint: .top, endPoint: .bottom))
            .frame(width: u(size), height: u(size))
    }
    private func message(_ text: String, me: Bool) -> some View {
        HStack(alignment: .top, spacing: u(8)) {
            avatar(warm: me, size: 24)
            VStack(alignment: .leading, spacing: u(4)) {
                HStack(spacing: u(5)) { helloNameBar(me ? 34 : 48, .black.opacity(0.24)); Text(me ? "10:23" : "10:22").font(.system(size: u(9.5))).foregroundStyle(.secondary) }
                    .padding(.top, u(2))
                Text(text).font(.system(size: u(12.5))).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: Mail compose

struct HelloMailApp: View {
    let state: HelloWindowState
    var body: some View {
        HelloAppWindow {
            VStack(alignment: .leading, spacing: u(0)) {
                HStack {
                    Text("Nouveau message").font(.system(size: u(12.5), weight: .medium))
                    Spacer()
                    HStack(spacing: u(10)) { helloSymbol("minus", u(10)); helloSymbol("arrow.up.left.and.arrow.down.right", u(10)); helloSymbol("xmark", u(10)) }
                }
                .padding(.horizontal, u(12)).padding(.vertical, u(9)).background(Color(red: 0.95, green: 0.96, blue: 0.99))
                row {
                    Text("À").foregroundStyle(.secondary)
                    HStack(spacing: u(5)) {
                        Circle().fill(Color(red: 0.49, green: 0.67, blue: 0.97)).frame(width: u(17), height: u(17))
                        helloNameBar(64)
                    }
                    .padding(.init(top: u(1), leading: u(2), bottom: u(1), trailing: u(8))).overlay(Capsule().strokeBorder(.black.opacity(0.2), lineWidth: u(0.5)))
                    Spacer()
                    Text("Cc Cci").foregroundStyle(.secondary)
                }
                row { Text("Devis, refonte du site") }
                HelloDraftText(state: state, size: u(13)).padding(.horizontal, u(12)).padding(.top, u(9)).helloDrop(state)
                Spacer()
                HStack(spacing: u(11)) {
                    HStack(spacing: u(0)) {
                        Text("Envoyer").fixedSize().padding(.horizontal, u(14)).padding(.vertical, u(7))
                        Image(systemName: "chevron.down").font(.system(size: u(9), weight: .bold)).padding(.horizontal, u(8)).padding(.vertical, u(7))
                            .overlay(alignment: .leading) { Rectangle().fill(.white.opacity(0.35)).frame(width: u(0.5)) }
                    }
                    .font(.system(size: u(12.5), weight: .semibold)).foregroundStyle(.white)
                    .background(Capsule().fill(Color(red: 0.04, green: 0.34, blue: 0.82)))
                    Text("A").font(.system(size: u(13), weight: .semibold, design: .serif)).underline().foregroundStyle(.secondary)
                    ForEach(["paperclip", "link", "face.smiling", "photo", "lock", "pencil"], id: \.self) { helloSymbol($0, u(12)) }
                    Spacer()
                    helloSymbol("trash", u(12))
                }
                .padding(u(12))
            }
        }
    }
    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: u(7), content: content).font(.system(size: u(12))).padding(.vertical, u(6))
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.1)).frame(height: u(0.5)) }
            .padding(.horizontal, u(12))
    }
}
