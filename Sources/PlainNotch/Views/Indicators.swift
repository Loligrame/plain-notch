import SwiftUI

/// The right-hand wing in the compact notch.
/// A tinted symbol that softly pulses – on the (possibly virtual) clock, so recordings show it too.
struct PulsingSymbol: View {
    let name: String
    var size: CGFloat
    var color: Color

    var body: some View {
        ClockTimeline(minimumInterval: 1.0 / 30.0) { now in
            let t = now.timeIntervalSinceReferenceDate
            TintedSymbol(name: name, size: size, color: color)
                .opacity(0.55 + 0.45 * (0.5 + 0.5 * cos(t * 3.4)))
        }
    }
}

struct StatusIndicator: View {
    let session: Session

    var body: some View {
        Group {
            switch session.state {
            case .thinking:
                WaveDots(color: session.accent)
            case .tool(let tool):
                PulsingSymbol(name: tool.symbol, size: 12, color: session.accent)
                    .id(tool.name)
                    .transition(.scale.combined(with: .opacity))
            case .waiting:
                PulsingSymbol(name: "exclamationmark.bubble.fill", size: 13, color: session.accent)
            case .compacting:
                PulsingSymbol(name: "arrow.down.right.and.arrow.up.left", size: 12, color: session.accent)
            case .error:
                PulsingSymbol(name: "exclamationmark.triangle.fill", size: 12, color: session.accent)
            case .done:
                TintedSymbol(name: "checkmark", size: 12, weight: .bold, color: session.accent)
            case .idle:
                Circle().fill(session.accent).frame(width: 5, height: 5)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: session.state)
    }
}

/// "3/7" – how far the agent is through its task list.
struct TodoCount: View {
    let todos: TodoProgress
    var color: Color

    var body: some View {
        HStack(spacing: 0) {
            Text("\(todos.done)")
                .foregroundStyle(color)
                .contentTransition(.numericText())
            Text("/\(todos.total)")
                .foregroundStyle(.white.opacity(0.5))
                .contentTransition(.numericText())
        }
        .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: todos)
        .lineLimit(1)
        .fixedSize()
    }
}

/// The right wing while an agent works through a list: the tool's icon (if there's room) and the count.
struct TodoWing: View {
    let session: Session

    var body: some View {
        HStack(spacing: 3) {
            if case .tool(let tool) = session.state, session.todos.total < 10 {
                PulsingSymbol(name: tool.symbol, size: 10, color: session.accent)
                    .id(tool.name)
                    .transition(.scale.combined(with: .opacity))
            }
            TodoCount(todos: session.todos, color: session.accent)
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: session.state)
    }
}

/// Three dots bouncing in a wave – "thinking".
struct WaveDots: View {
    var color: Color

    var body: some View {
        ClockTimeline(minimumInterval: 1.0 / 60.0) { now in
            let t = now.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = sin(t * 6 - Double(i) * 0.9)
                    Circle()
                        .fill(color)
                        .frame(width: 4.5, height: 4.5)
                        .offset(y: CGFloat(-wave * 2.5))
                        .opacity(0.55 + 0.45 * (wave + 1) / 2)
                }
            }
        }
    }
}

/// A moving highlight across text while Claude is busy.
struct Shimmer: ViewModifier {
    var active: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if active {
            content.overlay {
                ClockTimeline(minimumInterval: 1.0 / 30.0) { now in
                    let t = now.timeIntervalSinceReferenceDate
                    let progress = CGFloat((t.truncatingRemainder(dividingBy: 1.8)) / 1.8)
                    GeometryReader { geo in
                        LinearGradient(colors: [.clear, .white.opacity(0.85), .clear],
                                       startPoint: .leading, endPoint: .trailing)
                            .frame(width: geo.size.width * 0.5)
                            .offset(x: -geo.size.width * 0.5 + progress * geo.size.width * 1.5)
                    }
                }
                .mask { content }
                .allowsHitTesting(false)
            }
        } else {
            content
        }
    }
}

extension View {
    func shimmer(_ active: Bool) -> some View { modifier(Shimmer(active: active)) }
}

/// Circle + checkmark that draw themselves in.
struct DrawnCheckmark: View {
    var color: Color = Theme.success
    @State private var circle: CGFloat = 0
    @State private var check: CGFloat = 0
    @State private var pop: CGFloat = 0.6

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.15))
                .scaleEffect(pop)
            Circle()
                .trim(from: 0, to: circle)
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            CheckShape()
                .trim(from: 0, to: check)
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                .padding(10)
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.45)) { circle = 1 }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.5).delay(0.1)) { pop = 1 }
            withAnimation(.easeOut(duration: 0.3).delay(0.35)) { check = 1 }
        }
    }
}

struct CheckShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX + rect.width * 0.12, y: rect.midY + rect.height * 0.02))
        p.addLine(to: CGPoint(x: rect.minX + rect.width * 0.4, y: rect.maxY - rect.height * 0.15))
        p.addLine(to: CGPoint(x: rect.maxX - rect.width * 0.08, y: rect.minY + rect.height * 0.2))
        return p
    }
}

private struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View { content.blur(radius: radius) }
}

extension AnyTransition {
    /// Fade + blur, used when the notch content morphs between states.
    static var blurFade: AnyTransition {
        .modifier(active: BlurModifier(radius: 10), identity: BlurModifier(radius: 0)).combined(with: .opacity)
    }
}
