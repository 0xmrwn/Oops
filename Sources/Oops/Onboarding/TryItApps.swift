import SwiftUI

// Try it's windows, one per feature, in Hello's visual language: Fix in a team chat, Dictate in a note, Actions in
// an email. No app or people's names, no logos: grey bars stand where names would be. Always light, as Hello's apps
// are. Each takes the beat's composer, the real text view the feature acts on, and dresses only what is around it.

/// A window the size of the step's column.
struct TryItWindow<Content: View>: View {
    let label: String
    var background = Color.white
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: 620, height: 330, alignment: .topLeading)
            .background(background)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.black.opacity(0.18), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.35), radius: 26, y: 18)
            .environment(\.colorScheme, .light)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(label)
    }
}

/// Where a name would be.
private func nameBar(_ width: CGFloat, _ color: Color = .black.opacity(0.18), height: CGFloat = 8) -> some View {
    Capsule().fill(color).frame(width: width, height: height).accessibilityHidden(true)
}

private func squareAvatar(warm: Bool, size: CGFloat) -> some View {
    RoundedRectangle(cornerRadius: size * 0.22)
        .fill(LinearGradient(colors: warm ? [Color(red: 0.96, green: 0.64, blue: 0.42), Color(red: 0.88, green: 0.44, blue: 0.29)]
                                          : [Color(red: 0.42, green: 0.66, blue: 0.85), Color(red: 0.25, green: 0.5, blue: 0.71)],
                             startPoint: .top, endPoint: .bottom))
        .frame(width: size, height: size).accessibilityHidden(true)
}

/// Fix's window: a direct message in a team chat, a colleague's question above the composer.
struct TryItTeamChat<Composer: View>: View {
    let messages: [(text: String, me: Bool)]
    @ViewBuilder let composer: Composer

    var body: some View {
        TryItWindow(label: "Team chat") {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 9) {
                    TrafficLights().padding(.init(top: 13, leading: 0, bottom: 4, trailing: 0))
                    nameBar(70, .white.opacity(0.85), height: 10).padding(.bottom, 6)
                    nameBar(48, .white.opacity(0.3), height: 6)
                    nameBar(84, .white.opacity(0.5)); nameBar(66, .white.opacity(0.5))
                    nameBar(60, .white.opacity(0.3), height: 6).padding(.top, 6)
                    HStack(spacing: 7) { squareAvatar(warm: false, size: 16); nameBar(58, .white.opacity(0.9)) }
                        .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.07, green: 0.39, blue: 0.64)))
                        .padding(.horizontal, -6)
                    HStack(spacing: 7) { squareAvatar(warm: false, size: 16).opacity(0.6); nameBar(72, .white.opacity(0.5)) }
                    Spacer()
                }
                .padding(.horizontal, 14).frame(width: 150).background(HelloChatApp.aubergine)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 9) { squareAvatar(warm: false, size: 22); nameBar(80, .black.opacity(0.24), height: 10) }
                        .padding(.init(top: 12, leading: 16, bottom: 11, trailing: 16))
                    Divider()
                    VStack(alignment: .leading, spacing: 12) {
                        Spacer(minLength: 0)
                        ForEach(Array(messages.enumerated()), id: \.offset) { _, message in row(message.text, me: message.me) }
                    }
                    .padding(.horizontal, 16).padding(.vertical, 10)
                    composer
                        .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color(white: 0.73)))
                        .padding(.init(top: 2, leading: 14, bottom: 14, trailing: 14))
                }
            }
        }
    }

    private func row(_ text: String, me: Bool) -> some View {
        HStack(alignment: .top, spacing: 10) {
            squareAvatar(warm: me, size: 30)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) { nameBar(me ? 44 : 62, .black.opacity(0.24)); Text(verbatim: me ? "10:23" : "10:22").font(.system(size: 10.5)).foregroundStyle(.secondary) }
                    .padding(.top, 2)
                Text(verbatim: text).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Dictate's window: standup notes, one bullet written and the caret on the next.
struct TryItNotes<Composer: View>: View {
    @ViewBuilder let composer: Composer
    private let yellow = Color(red: 0.84, green: 0.64, blue: 0)

    var body: some View {
        TryItWindow(label: "Note", background: Color(red: 1, green: 1, blue: 0.98)) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    TrafficLights().padding(.init(top: 13, leading: 8, bottom: 10, trailing: 0))
                    note("Standup, Tuesday", "Upload retries: fix is in…", selected: true)
                    note("Ideas for Q1", "Offline mode, faster sync")
                    note("Reading list", "3 articles")
                    Spacer()
                }
                .padding(.horizontal, 7).frame(width: 178).background(Color(red: 0.96, green: 0.96, blue: 0.95))
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 15) {
                        Spacer()
                        ForEach(["checklist", "tablecells", "photo", "square.and.pencil"], id: \.self) {
                            Image(systemName: $0).font(.system(size: 13, weight: .medium)).foregroundStyle(yellow)
                        }
                    }
                    .accessibilityHidden(true)
                    Text(verbatim: "Tuesday 09:41").font(.system(size: 11)).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
                    Text(verbatim: "Standup, Tuesday").font(.system(size: 21, weight: .bold)).padding(.top, 4)
                    HStack(alignment: .top, spacing: 0) {
                        bullet
                        Text(verbatim: "Upload retries: fix is in review").font(.system(size: 14)).padding(.leading, 5)
                    }
                    .padding(.top, 4)
                    // The editor's own inset puts its first line under the bullet's.
                    HStack(alignment: .top, spacing: 0) {
                        bullet.padding(.top, 8)
                        composer.padding(.leading, -8)
                    }
                    .padding(.top, -8)
                    Spacer(minLength: 0)
                }
                .padding(.init(top: 12, leading: 26, bottom: 14, trailing: 16))
            }
        }
    }

    private var bullet: some View {
        Text(verbatim: "•").font(.system(size: 14)).frame(width: 12, alignment: .leading).accessibilityHidden(true)
    }

    private func note(_ title: String, _ preview: String, selected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: title).font(.system(size: 12, weight: .semibold))
            Text(verbatim: preview).font(.system(size: 11)).foregroundStyle(selected ? Color(red: 0.42, green: 0.35, blue: 0.1) : .secondary).lineLimit(1)
        }
        .padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Color(red: 0.98, green: 0.83, blue: 0.3) : .clear))
    }
}

/// Actions' window: a reply to a client in a mail compose window, the client's question quoted beneath.
struct TryItMail<Composer: View>: View {
    @ViewBuilder let composer: Composer
    static var subject: String { "Re: Thursday delivery" }
    static var quoted: String { "Are we still on for Thursday? The team is asking." }

    var body: some View {
        TryItWindow(label: "Email") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    TrafficLights()
                    Text(verbatim: Self.subject).font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    HStack(spacing: 5) { Image(systemName: "paperplane.fill").font(.system(size: 10)); Text(verbatim: "Send") }
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 11).padding(.vertical, 5)
                        .background(Capsule().fill(Color(red: 0.04, green: 0.52, blue: 1)))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14).padding(.vertical, 10).background(Color(red: 0.96, green: 0.96, blue: 0.97))
                Divider()
                field("To:") {
                    HStack(spacing: 5) { Circle().fill(Color(red: 0.49, green: 0.67, blue: 0.97)).frame(width: 16, height: 16); nameBar(78) }
                        .padding(.init(top: 2, leading: 2, bottom: 2, trailing: 9))
                        .background(Capsule().fill(.black.opacity(0.06)))
                }
                field("Subject:") { Text(verbatim: Self.subject) }
                composer.padding(.horizontal, 2).padding(.top, 4)
                Text(verbatim: Self.quoted).font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .padding(.leading, 9)
                    .overlay(alignment: .leading) { Rectangle().fill(.black.opacity(0.18)).frame(width: 2) }
                    .padding(.init(top: 6, leading: 15, bottom: 0, trailing: 15))
                Spacer(minLength: 0)
            }
        }
    }

    private func field(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        HStack(spacing: 7) { Text(verbatim: name).foregroundStyle(.secondary); value(); Spacer() }
            .font(.system(size: 12.5)).frame(height: 32)
            .padding(.horizontal, 15)
            .overlay(alignment: .bottom) { Rectangle().fill(.black.opacity(0.1)).frame(height: 0.5).padding(.horizontal, 15) }
    }
}
