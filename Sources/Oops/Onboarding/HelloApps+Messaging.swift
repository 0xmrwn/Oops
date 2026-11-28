import SwiftUI

// MARK: A native note: list with a yellow selection, the note on the right

struct HelloNoteApp: View {
    let state: HelloWindowState
    var body: some View {
        HelloAppWindow(background: Color(red: 1, green: 1, blue: 0.98)) {
            HStack(spacing: u(0)) {
                VStack(alignment: .leading, spacing: u(2)) {
                    TrafficLights().padding(.init(top: u(12), leading: u(7), bottom: u(8), trailing: u(0)))
                    day("Oggi")
                    note("Promemoria", "10:12  ricordarsi di inviare…", selected: true)
                    note("Riunione di team", "09:40  priorità della settimana")
                    day("Ieri")
                    note("Idee per il Q1", "modalità offline, sincronizzazione")
                    Spacer()
                }
                .padding(.horizontal, u(6)).frame(width: u(150)).background(Color(red: 0.96, green: 0.96, blue: 0.95))
                Divider()
                VStack(alignment: .leading, spacing: u(5)) {
                    HStack(spacing: u(13)) {
                        Spacer()
                        ForEach(["checklist", "tablecells", "photo", "square.and.pencil"], id: \.self) { helloSymbol($0, u(12), Color(red: 0.84, green: 0.64, blue: 0)) }
                    }
                    Text("25 ottobre 2026 alle 10:12").font(.system(size: u(10))).foregroundStyle(.tertiary).frame(maxWidth: .infinity)
                    Text("Promemoria").font(.system(size: u(18), weight: .bold))
                    HelloDraftText(state: state, size: u(13)).helloDrop(state)
                    Spacer()
                }
                .padding(.init(top: u(11), leading: u(22), bottom: u(14), trailing: u(14)))
            }
        }
    }
    private func day(_ title: String) -> some View {
        Text(title).font(.system(size: u(9.5), weight: .semibold)).foregroundStyle(.secondary).padding(.init(top: u(6), leading: u(8), bottom: u(2), trailing: u(0)))
    }
    private func note(_ title: String, _ preview: String, selected: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: u(1)) {
            Text(title).font(.system(size: u(11), weight: .semibold))
            Text(preview).font(.system(size: u(10.5))).foregroundStyle(selected ? Color(red: 0.42, green: 0.35, blue: 0.1) : .secondary).lineLimit(1)
        }
        .padding(.horizontal, u(8)).padding(.vertical, u(5)).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: u(6)).fill(selected ? Color(red: 0.98, green: 0.83, blue: 0.3) : .clear))
    }
}

// MARK: Messenger: green header, patterned wallpaper, read ticks, right to left

struct HelloMessengerApp: View {
    let state: HelloWindowState
    var body: some View {
        HelloAppWindow(background: Color(red: 0.94, green: 0.92, blue: 0.89)) {
            VStack(spacing: u(0)) {
                HStack(spacing: u(9)) {
                    Circle().fill(Color(red: 0.78, green: 0.83, blue: 0.85)).frame(width: u(28), height: u(28))
                    VStack(alignment: .leading, spacing: u(3)) { helloNameBar(52, .white.opacity(0.85), height: 8); Text("متصل الآن").font(.system(size: u(10))).opacity(0.85) }
                    Spacer()
                    HStack(spacing: u(14)) { helloSymbol("video", u(11), .white); helloSymbol("phone", u(11), .white); helloSymbol("magnifyingglass", u(11), .white) }
                    TrafficLights().environment(\.layoutDirection, .leftToRight)
                }
                .foregroundStyle(.white).padding(.horizontal, u(12)).padding(.vertical, u(9)).background(Color(red: 0, green: 0.5, blue: 0.41))
                VStack(spacing: u(5)) {
                    Spacer()
                    Text("اليوم").font(.system(size: u(10))).foregroundStyle(Color(red: 0.33, green: 0.4, blue: 0.44))
                        .padding(.horizontal, u(8)).padding(.vertical, u(2)).background(RoundedRectangle(cornerRadius: u(6)).fill(.white).shadow(color: .black.opacity(0.1), radius: u(0.5), y: u(1)))
                    bubble("صباح الخير، هل وصلت الملفات؟", time: "10:09", out: true)
                    bubble("متى الاجتماع؟", time: "10:11", out: false)
                }
                .padding(.horizontal, u(12)).padding(.vertical, u(8))
                .background(Canvas { context, size in
                    for x in stride(from: u(4), to: size.width, by: u(18)) {
                        for y in stride(from: u(4), to: size.height, by: u(18)) {
                            context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: u(2.6), height: u(2.6))), with: .color(Color(red: 0.33, green: 0.4, blue: 0.44).opacity(0.09)))
                        }
                    }
                })
                HStack(alignment: .bottom, spacing: u(7)) {
                    helloSymbol("face.smiling", u(13)).padding(.bottom, u(9))
                    helloSymbol("plus", u(13)).padding(.bottom, u(9))
                    HelloDraftText(state: state, size: u(13)).padding(.horizontal, u(12)).padding(.vertical, u(7))
                        .background(RoundedRectangle(cornerRadius: u(20)).fill(.white)).helloDrop(state)
                    Image(systemName: "mic.fill").font(.system(size: u(13))).foregroundStyle(.white).frame(width: u(34), height: u(34))
                        .background(Circle().fill(Color(red: 0, green: 0.66, blue: 0.52)))
                }
                .padding(.init(top: u(6), leading: u(10), bottom: u(11), trailing: u(10)))
            }
            .environment(\.layoutDirection, .rightToLeft)
        }
    }
    /// Right to left: the user's own messages sit on the left, the other person's on the right.
    private func bubble(_ text: String, time: String, out: Bool) -> some View {
        VStack(alignment: .trailing, spacing: u(1)) {
            Text(text).font(.system(size: u(13)))
            HStack(spacing: u(3)) {
                Text(time).font(.system(size: u(9.5))).foregroundStyle(Color(red: 0.4, green: 0.47, blue: 0.51))
                if out { Text("✓✓").font(.system(size: u(9.5), weight: .bold)).kerning(u(-3)).foregroundStyle(Color(red: 0.33, green: 0.74, blue: 0.92)) }
            }
        }
        .padding(.init(top: u(5), leading: u(8), bottom: u(3), trailing: u(8)))
        .background(RoundedRectangle(cornerRadius: u(7)).fill(out ? Color(red: 0.85, green: 0.99, blue: 0.83) : .white).shadow(color: .black.opacity(0.13), radius: u(0.5), y: u(1)))
        .frame(maxWidth: .infinity, alignment: out ? .trailing : .leading)
    }
}
