import SwiftUI

/// Habillage de l'app : couleurs de l'icône (nuit → violet → corail), verre dépoli, animations douces.
enum Theme {
    static let night = Color(red: 0.08, green: 0.06, blue: 0.20)
    static let violet = Color(red: 0.36, green: 0.14, blue: 0.52)
    static let coral = Color(red: 0.93, green: 0.36, blue: 0.42)
    static let mint = Color(red: 0.30, green: 0.85, blue: 0.70)
    static let accent = LinearGradient(colors: [Color(red: 0.98, green: 0.45, blue: 0.45), Color(red: 0.72, green: 0.30, blue: 0.95)],
                                       startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// Fond dégradé qui dérive lentement (quelques halos colorés).
struct AppBackground: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            GeometryReader { g in
                ZStack {
                    LinearGradient(colors: [Theme.night, Color(red: 0.16, green: 0.08, blue: 0.32)], startPoint: .top, endPoint: .bottom)
                    blob(Theme.violet, size: g.size.width * 0.9,
                         x: g.size.width * (0.25 + 0.10 * sin(t / 9)), y: g.size.height * (0.30 + 0.08 * cos(t / 11)))
                    blob(Theme.coral.opacity(0.55), size: g.size.width * 0.7,
                         x: g.size.width * (0.85 + 0.08 * cos(t / 13)), y: g.size.height * (0.85 + 0.06 * sin(t / 7)))
                    blob(Color.blue.opacity(0.35), size: g.size.width * 0.6,
                         x: g.size.width * (0.75 + 0.07 * sin(t / 10)), y: g.size.height * (0.15 + 0.05 * cos(t / 8)))
                }
            }
        }
        .ignoresSafeArea()
    }

    private func blob(_ c: Color, size: CGFloat, x: CGFloat, y: CGFloat) -> some View {
        Circle().fill(c).frame(width: size, height: size).blur(radius: size / 4).position(x: x, y: y)
    }
}

/// Carte en verre dépoli.
struct GlassCard: ViewModifier {
    var padding: CGFloat = 12
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.white.opacity(0.12), lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }
}

extension View {
    func glassCard(padding: CGFloat = 12) -> some View { modifier(GlassCard(padding: padding)) }
}

/// Grand bouton rond lumineux (action principale), avec un halo qui respire.
struct BigActionButton: View {
    let title: String
    let systemImage: String
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            ZStack {
                PulseHalo(color: Theme.coral, size: 170)
                Circle().fill(Theme.accent).frame(width: 150, height: 150)
                    .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 2))
                    .shadow(color: Theme.coral.opacity(0.6), radius: hover ? 30 : 18)
                VStack(spacing: 6) {
                    Image(systemName: systemImage).font(.system(size: 34, weight: .semibold))
                    Text(L(title)).font(.headline)
                }
                .foregroundStyle(.white)
            }
            .scaleEffect(hover ? 1.05 : 1)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { hover = h } }
    }
}

/// Halo qui grossit et s'estompe en boucle.
struct PulseHalo: View {
    let color: Color
    let size: CGFloat
    @State private var on = false

    var body: some View {
        Circle().stroke(color.opacity(0.6), lineWidth: 3)
            .frame(width: size, height: size)
            .scaleEffect(on ? 1.35 : 0.95)
            .opacity(on ? 0 : 0.9)
            .onAppear { withAnimation(.easeOut(duration: 1.8).repeatForever(autoreverses: false)) { on = true } }
    }
}

/// Anneau de progression avec deux bobines de cassette qui tournent au centre.
struct ProgressRing: View {
    let progress: Double
    var subtitle: String?

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.12), lineWidth: 14)
            Circle().trim(from: 0, to: max(0.01, progress))
                .stroke(AngularGradient(colors: [Theme.coral, Color.purple, Theme.mint, Theme.coral], center: .center),
                        style: StrokeStyle(lineWidth: 14, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeInOut(duration: 0.4), value: progress)
            VStack(spacing: 8) {
                SpinningReels().frame(width: 92, height: 38)
                Text("\(Int(progress * 100)) %").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.default, value: Int(progress * 100))
                if let subtitle { Text(L(subtitle)).font(.caption).foregroundStyle(.secondary) }
            }
            .foregroundStyle(.white)
        }
        .frame(width: 220, height: 220)
    }
}

/// Deux bobines qui tournent (comme une cassette en lecture).
struct SpinningReels: View {
    var body: some View {
        TimelineView(.animation) { ctx in
            let a = ctx.date.timeIntervalSinceReferenceDate * 140
            HStack(spacing: 16) {
                reel(angle: a)
                reel(angle: a * 1.25)
            }
        }
    }

    private func reel(angle: Double) -> some View {
        ZStack {
            Circle().fill(Color(red: 0.30, green: 0.20, blue: 0.15))
            Circle().fill(.white.opacity(0.9)).padding(9)
            ForEach(0..<3) { k in
                Capsule().fill(Color(white: 0.3)).frame(width: 3, height: 12)
                    .rotationEffect(.degrees(Double(k) * 60))
            }
            .rotationEffect(.degrees(angle))
        }
        .frame(width: 38, height: 38)
    }
}

/// Pastille d'état colorée.
struct StatusPill: View {
    let text: String
    let color: Color
    var systemImage: String?

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Image(systemName: systemImage) }
            Text(L(text))
        }
        .font(.caption2.weight(.bold))
        .padding(.horizontal, 8).padding(.vertical, 3)
        .background(color.opacity(0.22), in: Capsule())
        .foregroundStyle(color)
    }
}

/// Petite explosion de réussite (export terminé).
struct SuccessBurst: View {
    @State private var on = false

    var body: some View {
        ZStack {
            ForEach(0..<12) { k in
                Circle().fill([Theme.coral, Theme.mint, Color.yellow, Color.purple][k % 4])
                    .frame(width: 10, height: 10)
                    .offset(y: on ? -70 : 0)
                    .rotationEffect(.degrees(Double(k) * 30))
                    .opacity(on ? 0 : 1)
            }
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.white, Theme.mint)
                .scaleEffect(on ? 1 : 0.3)
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.55)) { on = true } }
    }
}
