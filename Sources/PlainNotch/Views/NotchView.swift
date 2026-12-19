import SwiftUI

struct NotchView: View {
    @ObservedObject var model: NotchViewModel
    @ObservedObject var store: SessionStore
    @ObservedObject var media: NowPlaying

    private var spring: Animation { .spring(response: 0.42, dampingFraction: 0.74) }

    var body: some View {
        let size = model.size
        let shape = NotchShape(topRadius: model.topRadius, bottomRadius: model.bottomRadius)

        ZStack(alignment: .top) {
            shape
                .fill(Color.black)
                .shadow(color: glowColor.opacity(glowOpacity), radius: 14)
                .shadow(color: .black.opacity(model.presentation == .hidden ? 0 : 0.35), radius: 10, y: 4)

            content
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(shape)
        }
        .frame(width: size.width, height: size.height)
        .opacity(model.presentation == .hidden && !model.hasPhysicalNotch ? 0 : 1)
        .modifier(ShakeEffect(animatableData: model.shakes))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(spring, value: model.presentation)
        .animation(spring, value: store.sessions.count)
        .animation(spring, value: media.track == nil)
        .animation(.linear(duration: 0.55), value: model.shakes)
    }

    // MARK: - Glow

    private var glowColor: Color {
        switch model.presentation {
        case .attention: return Theme.amber
        case .dropZone: return Theme.lavender
        case .notice: return model.noticeGlow
        case .failed: return Theme.danger
        case .limitReset: return model.limitReset?.agent.color ?? Theme.success
        case .media: return media.accent
        case .celebrating: return Theme.success
        default: return model.compactSession?.accent ?? .clear
        }
    }

    private var glowOpacity: Double {
        switch model.presentation {
        case .attention, .celebrating, .failed, .limitReset, .dropZone: return 0.55
        case .notice: return 0.45
        case .compact: return store.hasWaiting ? 0.45 : 0.18
        case .media: return 0.22
        default: return 0
        }
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        VStack(spacing: 0) {
            header
                .frame(height: model.notchSize.height)

            switch model.presentation {
            case .expanded:
                VStack(spacing: 0) {
                    if model.showsClock {
                        ClockCard(zone: model.clockZone)
                            .transition(.blurFade)
                    }
                    if let meeting = model.upcomingMeeting {
                        CalendarRow(meeting: meeting)
                    }
                    if model.hasMedia {
                        MediaPlayerCard(media: media)
                            .padding(.top, 2)
                    }
                    if model.showsSessionList {
                        SessionList(store: store, queued: model.replyQueue.items, onChat: { model.openChat($0) },
                                    ports: { model.showsPorts ? model.ports.ports(for: $0) : [] })
                    }
                    if model.showsShelf {
                        ShelfRow(shelf: model.shelf)
                    }
                    if model.showsPorts {
                        PortsRow(monitor: model.ports)
                    }
                    let usageRows = model.usageRows
                    if !usageRows.isEmpty {
                        UsageBars(rows: usageRows)
                            .padding(.top, 8)
                    }
                }
                .transition(.blurFade.combined(with: .move(edge: .top)))
            case .celebrating:
                if let celebration = model.celebration {
                    CelebrationView(celebration: celebration,
                                    live: store.sessions[celebration.session.id],
                                    onReply: { model.openChat($0) },
                                    onTap: { model.dismissFlash() },
                                    onDismiss: { model.dismissFlash() })
                        .id(celebration.id)
                        .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
                }
            case .attention:
                if let session = model.attention {
                    AttentionView(session: store.sessions[session.id] ?? session,
                                  approval: model.attentionApproval,
                                  head: model.head,
                                  onDecide: { approval, decision in model.decide(approval, decision) },
                                  onDismiss: { model.dismissFlash() })
                        .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
                }
            case .failed:
                if let session = model.failure {
                    FailureView(session: store.sessions[session.id] ?? session, onDismiss: { model.dismissFlash() })
                        .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
                }
            case .limitReset:
                if let reset = model.limitReset {
                    LimitResetView(reset: reset, onDismiss: { model.dismissFlash() })
                        .id(reset.id)
                        .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
                }
            case .chat:
                if let session = model.chatSession {
                    ChatView(session: session, messages: model.chatMessages,
                             status: model.replyQueue.problems[session.id] ?? model.chatStatus,
                             queued: model.replyQueue.items[session.id] ?? [],
                             onRemoveQueued: { model.replyQueue.remove($0, from: session.id) },
                             onSend: { model.sendReply($0) },
                             onOpenApp: { TerminalActivator.activate(session) },
                             onClose: { model.closeChat() })
                        .id(session.id)
                        .transition(.blurFade.combined(with: .scale(scale: 0.9, anchor: .top)))
                }
            case .notice:
                if let item = model.notice {
                    NoticeView(notice: item.notice, onAction: model.noticeAction(for: item.notice),
                               onDismiss: { model.dismissNotice() })
                        .id(item.id)
                        .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
                }
            case .dropZone:
                DropZoneView(onShelf: { urls in model.shelf.add(urls); model.fileDragNear = false },
                             onAirDrop: { urls in model.fileDragNear = false; AirDrop.send(urls) })
                    .transition(.blurFade.combined(with: .scale(scale: 0.85, anchor: .top)))
            case .hidden, .compact, .media, .timer, .clock:
                EmptyView()
            }
        }
        .padding(.horizontal, model.topRadius)
    }

    /// The strip at notch height: activity on the left wing, status on the right wing.
    @ViewBuilder
    private var header: some View {
        if model.presentation == .media {
            mediaHeader
        } else if let usage = model.closedUsage, [.compact, .expanded].contains(model.presentation) {
            UsageHeader(usage: usage, session: model.compactSession, notchWidth: model.notchSize.width)
        } else {
            claudeHeader
        }
    }

    /// Cover on the left wing, equalizer on the right.
    private var mediaHeader: some View {
        HStack(spacing: 0) {
            MediaArtwork(image: media.artwork)
                .frame(width: 20, height: 20)
                .overlay(alignment: .topTrailing) {
                    if !store.unseen.isEmpty {
                        UnseenDot(size: 7).offset(x: 3, y: -3)
                    }
                }
                .id(media.track?.id)
                .transition(.scale(scale: 0.2).combined(with: .opacity))
                .frame(width: Self.wingContent, alignment: .center)
                .onTapGesture { media.openPlayer() }
            Spacer(minLength: model.notchSize.width)
            EqualizerBars(color: media.accent, playing: media.isPlaying,
                          live: Preferences.liveEqualizer, spectrum: model.spectrum)
                .frame(width: Self.wingContent, alignment: .center)
                .transition(.scale(scale: 0.2).combined(with: .opacity))
        }
        .padding(.horizontal, 4)
    }

    @ViewBuilder
    private var claudeHeader: some View {
        let primary = model.compactSession
        let visible = model.presentation != .hidden
        HStack(spacing: 0) {
            ZStack {
                if visible, let primary {
                    AgentGlyph(agent: primary.agent,
                               mode: model.presentation == .celebrating ? .done : SparkMode(primary.state),
                                color: model.presentation == .celebrating ? Theme.success : primary.accent)
                        .frame(width: 18, height: 18)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else if model.presentation == .clock {
                    ClockDayWing()
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .frame(width: Self.wingContent, alignment: .center)

            Spacer(minLength: model.notchSize.width)

            ZStack {
                if model.presentation == .timer {
                    FocusRing(timer: model.focus)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else if model.presentation == .clock {
                    ClockWing(dimmed: model.isAsleep, meeting: model.upcomingMeeting)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                } else if visible, let primary {
                    if model.presentation == .expanded, store.sessions.count > 1 {
                        Text("\(store.sessions.count)")
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.7))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(.white.opacity(0.12)))
                    } else if primary.turnStartedAt != nil, model.presentation == .expanded {
                        ElapsedText(since: primary.turnStartedAt)
                    } else if model.showsUnseenDot {
                        UnseenDot(count: store.unseen.count)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    } else if primary.state.isActive, primary.todos.total > 0 {
                        TodoWing(session: primary)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    } else {
                        StatusIndicator(session: primary)
                            .transition(.scale(scale: 0.2).combined(with: .opacity))
                    }
                }
            }
            .frame(width: Self.wingContent, alignment: .center)
        }
        .padding(.horizontal, 4)
    }

    private static let wingContent: CGFloat = NotchViewModel.wingWidth - 14
}

/// "1:23" ticking up from a date.
struct ElapsedText: View {
    let since: Date?

    var body: some View {
        if let since {
            Text(since, style: .timer)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.6))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
    }
}

// MARK: - Expanded list

struct SessionList: View {
    @ObservedObject var store: SessionStore
    var queued: [String: [ReplyQueue.Item]] = [:]
    var onChat: ((Session) -> Void)?
    /// The ports each session's agent started.
    var ports: ((Session) -> [ListeningPort])?

    var body: some View {
        let sessions = Array(store.ordered.prefix(NotchViewModel.maxRows))
        VStack(spacing: 0) {
            if sessions.isEmpty {
                Text("No active Claude Code or Codex sessions")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(height: NotchViewModel.rowHeight)
            }
            ForEach(sessions) { session in
                SessionRow(session: session, queued: queued[session.id]?.count ?? 0, onDismiss: { store.dismiss(session.id) },
                           onChat: { onChat?(session) }, ports: ports?(session) ?? [])
                    .frame(height: NotchViewModel.rowHeight)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.top, 10)
        .padding(.horizontal, 14)
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: sessions.map(\.id))
    }
}

struct SessionRow: View {
    let session: Session
    var queued = 0
    var onDismiss: () -> Void
    var onChat: (() -> Void)?
    var ports: [ListeningPort] = []
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            AgentGlyph(agent: session.agent, mode: SparkMode(session.state), color: session.accent)
                .frame(width: 22, height: 22)
                .overlay(alignment: .topTrailing) {
                    if session.isUnseen { UnseenDot(size: 7).offset(x: 3, y: -2) }
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(session.name)
                        .layoutPriority(-1)   // a long title gives way to what is next to it
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                    AgentBadge(agent: session.agent)
                    Text(session.statusTitle)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(session.accent)
                        .shimmer(session.state.isActive)
                        .contentTransition(.interpolate)
                }
                .lineLimit(1)

                if let detail = session.statusDetail {
                    Text(detail)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .contentTransition(.opacity)
                }
            }

            Spacer(minLength: 8)

            if queued > 0 {
                HStack(spacing: 3) {
                    Image(systemName: "clock.fill").font(.system(size: 9))
                    Text("\(queued)").font(.system(size: 11, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(session.agent.color)
                .help(queued == 1 ? "1 prompt waiting" : "\(queued) prompts waiting")
            }

            if !ports.isEmpty {
                SessionPorts(ports: ports)
            }

            if session.todos.total > 0 {
                TodoCount(todos: session.todos, color: session.accent)
            }

            if Preferences.contextEnabled, let context = session.contextPercent {
                ContextRing(percent: context)
            }

            if hovering, let onChat {
                Button(action: onChat) {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
                .help("Open the conversation")
                .transition(.opacity)
            }
            if hovering {
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            } else if session.state.isActive {
                ElapsedText(since: session.turnStartedAt)
            }
        }
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.white.opacity(hovering ? 0.08 : 0))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { TerminalActivator.activate(session) }
        .animation(.easeOut(duration: 0.15), value: hovering)
        .animation(.spring(response: 0.3, dampingFraction: 0.8), value: session.state)
    }
}

/// A softly breathing green dot: something finished that you haven't looked at yet.
struct UnseenDot: View {
    var size: CGFloat = 8
    var count = 1

    var body: some View {
        ClockTimeline(minimumInterval: 1.0 / 30.0) { now in
            let t = now.timeIntervalSinceReferenceDate
            let breath = 0.5 + 0.5 * sin(t * 2.2)
            ZStack {
                Circle()
                    .fill(Theme.success.opacity(0.25 * breath))
                    .frame(width: size * 2.2, height: size * 2.2)
                Circle()
                    .fill(Theme.success)
                    .frame(width: size, height: size)
                    .shadow(color: Theme.success.opacity(0.8), radius: 3 + 2 * breath)
                if count > 1 {
                    Text("\(count)")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.success)
                        .offset(x: size + 5)
                }
            }
        }
        .frame(width: size, height: size)
    }
}

/// Tiny "Claude" / "Codex" label so mixed session lists stay readable.
struct AgentBadge: View {
    let agent: Agent

    var body: some View {
        Text(agent.name)
            .font(.system(size: 9, weight: .semibold, design: .rounded))
            .foregroundStyle(agent.color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Capsule().fill(agent.color.opacity(0.16)))
            .fixedSize()
    }
}

// MARK: - Done

struct CelebrationView: View {
    let celebration: NotchViewModel.Celebration
    /// Latest state of the session (the summary may arrive a moment after the Stop event).
    let live: Session?
    var onReply: ((Session) -> Void)?
    var onTap: () -> Void
    var onDismiss: () -> Void

    @State private var appeared = false

    var body: some View {
        let session = live ?? celebration.session
        HStack(alignment: .center, spacing: 16) {
            DrawnCheckmark()
                .frame(width: 46, height: 46)
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Done")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(session.name)
                        .layoutPriority(-1)   // a long title gives way to what is next to it
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.success)
                    if session.agent != .claude { AgentBadge(agent: session.agent) }
                    if let d = session.lastTurnDuration {
                        Text("· \(Format.duration(d))")
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                .lineLimit(1)

                Text(session.lastSummary ?? summaryFallback(session))
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.75))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .animation(.easeOut, value: session.lastSummary)
            }
            .offset(y: appeared ? 0 : 8)
            .opacity(appeared ? 1 : 0)

            Spacer(minLength: 0)

            // Part of the row (not an overlay), so a long answer wraps before it instead of running under it.
            if let onReply {
                NotchButton(title: "Reply", style: .quiet) { onReply(session) }
                    .fixedSize()
                    .padding(.top, 24)
                    .opacity(appeared ? 1 : 0)
            }
        }
        .padding(.horizontal, 22)
        .padding(.top, 14)
        .contentShape(Rectangle())
        .onTapGesture {
            TerminalActivator.activate(session)
            onTap()
        }
        .overlay(alignment: .topTrailing) {
            DismissButton(action: onDismiss).padding(.top, 8).padding(.trailing, 14)
        }
        .onAppear {
            withAnimation(.spring(response: 0.45, dampingFraction: 0.8).delay(0.15)) { appeared = true }
        }
    }

    private func summaryFallback(_ s: Session) -> String {
        let waiting = "\(s.agent.name) is waiting for your next message."
        return s.toolCount > 0 ? "\(Format.toolCalls(s.toolCount)) – \(waiting)" : waiting
    }
}

// MARK: - API error

struct FailureView: View {
    let session: Session
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.danger.opacity(0.18))
                ClockTimeline(minimumInterval: 1.0 / 60.0) { now in
                    let t = now.timeIntervalSinceReferenceDate
                    // A short "glitch" jitter every couple of seconds.
                    let cycle = t.truncatingRemainder(dividingBy: 2.2)
                    let jitter = cycle < 0.35 ? sin(cycle * 90) * 2.5 : 0
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.danger)
                        .offset(x: jitter)
                        .opacity(cycle < 0.35 ? 0.65 + 0.35 * abs(sin(cycle * 40)) : 1)
                }
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(session.agent.name) hit a snag")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(session.name)
                        .layoutPriority(-1)   // a long title gives way to what is next to it
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.danger)
                }
                .lineLimit(1)
                if case .error(let message) = session.state {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .contentShape(Rectangle())
        .onTapGesture { TerminalActivator.activate(session) }
        .overlay(alignment: .topTrailing) {
            DismissButton(action: onDismiss).padding(.top, 8).padding(.trailing, 14)
        }
    }
}

// MARK: - Limit reset

/// "Claude is ready again" – a full gauge drains back to empty while an arrow turns once.
struct LimitResetView: View {
    let reset: NotchViewModel.LimitReset
    var onDismiss: () -> Void

    @State private var drained = false
    @State private var turns = 0.0

    var body: some View {
        let color = reset.agent.color
        HStack(spacing: 14) {
            ZStack {
                Circle().stroke(.white.opacity(0.1), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: drained ? 0.02 : 0.9)
                    .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(turns))
            }
            .frame(width: 42, height: 42)
            .shadow(color: color.opacity(0.6), radius: 6)

            VStack(alignment: .leading, spacing: 3) {
                Text("\(reset.agent.name) is ready again")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Your \(reset.window) limit just reset – back to 0 %.")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .overlay(alignment: .topTrailing) {
            DismissButton(action: onDismiss).padding(.top, 8).padding(.trailing, 14)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1).delay(0.3)) { drained = true }
            withAnimation(.spring(response: 0.9, dampingFraction: 0.7).delay(0.3)) { turns = -360 }
        }
    }
}

// MARK: - Needs attention

struct AttentionView: View {
    let session: Session
    var approval: PendingApproval?
    var head: HeadGestures?
    var onDecide: (PendingApproval, ApprovalDecision) -> Void = { _, _ in }
    var onDismiss: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            if let approval, !approval.questions.isEmpty {
                QuestionPanel(approval: approval, place: TerminalActivator.placeName(session), onDecide: onDecide,
                              onElsewhere: { TerminalActivator.activate(session); onDismiss() })
                    .id(approval.id)
                    .padding(.horizontal, 22)
                    .padding(.top, 8)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            } else if let approval {
                ApprovalButtons(approval: approval, place: TerminalActivator.placeName(session), head: head, onDecide: onDecide)
                    .padding(.horizontal, 22)
                    .padding(.top, 10)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: approval?.id)
        .overlay(alignment: .topTrailing) {
            DismissButton(action: onDismiss).padding(.top, 8).padding(.trailing, 14)
        }
    }

    private var header: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.amber.opacity(0.18))
                ClockTimeline(minimumInterval: 1.0 / 60.0) { now in
                    let t = now.timeIntervalSinceReferenceDate
                    // Wave: a quick wiggle, then a short pause.
                    let cycle = t.truncatingRemainder(dividingBy: 1.4)
                    let angle = cycle < 0.6 ? sin(cycle / 0.6 * .pi * 4) * 14 * (1 - cycle / 0.6) : 0
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(Theme.amber)
                        .rotationEffect(.degrees(angle), anchor: .bottom)
                }
            }
            .frame(width: 44, height: 44)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("\(session.agent.name) needs you")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                    Text(session.name)
                        .layoutPriority(-1)   // a long title gives way to what is next to it
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.amber)
                }
                .lineLimit(1)
                if case .waiting(let message) = session.state, approval?.questions.isEmpty ?? true {
                    Text(message)
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.7))
                        .lineLimit(2)
                        .truncationMode(.middle)   // the end of a long command matters as much as its start
                        .help(message)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 22)
        .padding(.top, 12)
        .contentShape(Rectangle())
        .onTapGesture { TerminalActivator.activate(session) }
    }
}

/// "or answer in VS Code" (the app the session runs in) – or, with head gestures on and AirPods connected, "Nod to allow".
struct ApprovalHint: View {
    let approval: PendingApproval
    let place: String
    @ObservedObject var head: HeadGestures

    var body: some View {
        if head.isTracking {
            HStack(spacing: 5) {
                Image(systemName: "airpodspro")
                    .font(.system(size: 11, weight: .semibold))
                    .symbolEffect(.pulse)
                Text("Nod to allow · shake to deny")
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(Theme.amber.opacity(0.85))
            .transition(.opacity)
        } else {
            Self.fallback(approval, place: place)
        }
    }

    static func fallback(_ approval: PendingApproval, place: String) -> some View {
        Text(approval.agent == .codex ? "or answer in Codex" : "or answer in \(place)")
            .font(.system(size: 11))
            .foregroundStyle(.white.opacity(0.35))
    }
}

/// Deny · (Always) · Allow for a permission request.
struct ApprovalButtons: View {
    let approval: PendingApproval
    let place: String
    var head: HeadGestures?
    var onDecide: (PendingApproval, ApprovalDecision) -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let head {
                ApprovalHint(approval: approval, place: place, head: head)
            } else {
                ApprovalHint.fallback(approval, place: place)
            }
            Spacer(minLength: 8)
            NotchButton(title: "Deny", style: .quiet) { onDecide(approval, .deny) }
            if approval.canAlwaysAllow {
                NotchButton(title: "Always allow", style: .quiet) { onDecide(approval, .alwaysAllow) }
            }
            NotchButton(title: "Allow", style: .prominent) { onDecide(approval, .allow) }
        }
    }
}

/// AskUserQuestion in the notch: the question, one button per choice, one question after the other.
/// A multi-select question gets check boxes and a Next / Send button.
struct QuestionPanel: View {
    let approval: PendingApproval
    let place: String
    var onDecide: (PendingApproval, ApprovalDecision) -> Void
    var onElsewhere: () -> Void

    @State private var step = 0
    @State private var answers: [String: String] = [:]
    @State private var picked: [String] = []

    private var question: AskedQuestion { approval.questions[min(step, approval.questions.count - 1)] }
    private var isLast: Bool { step >= approval.questions.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(question.text)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .frame(height: 34, alignment: .topLeading)   // two lines kept, so the card does not jump
                .help(question.text)
            ForEach(question.options, id: \.self) { label in
                ChoiceButton(label: label, multiSelect: question.multiSelect, checked: picked.contains(label)) {
                    question.multiSelect ? toggle(label) : answer(label)
                }
            }
            HStack(spacing: 8) {
                Button(action: onElsewhere) {
                    Text("Answer in \(place)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                        .underline()
                        .frame(minHeight: 26)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Spacer(minLength: 8)
                if approval.questions.count > 1 {
                    Text("\(step + 1) of \(approval.questions.count)")
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.4))
                }
                if question.multiSelect {
                    NotchButton(title: isLast ? "Send" : "Next", style: .prominent) { answer(picked.joined(separator: ", ")) }
                        .disabled(picked.isEmpty)
                        .opacity(picked.isEmpty ? 0.4 : 1)
                }
            }
        }
    }

    private func toggle(_ label: String) {
        if let i = picked.firstIndex(of: label) { picked.remove(at: i) } else { picked.append(label) }
    }

    private func answer(_ value: String) {
        answers[question.text] = value
        picked = []
        if isLast { onDecide(approval, .answer(answers)) } else { step += 1 }
    }
}

/// One choice of a question: a full-width row, with a check box when several can be picked.
struct ChoiceButton: View {
    let label: String
    let multiSelect: Bool
    let checked: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if multiSelect {
                    Image(systemName: checked ? "checkmark.square.fill" : "square")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(checked ? Theme.amber : .white.opacity(0.5))
                }
                Text(label)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.92))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(hovering ? 0.2 : 0.11)))
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(label)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

struct NotchButton: View {
    enum Style { case quiet, prominent }

    let title: String
    var style: Style = .quiet
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(style == .prominent ? Color.black : .white.opacity(0.9))
                .padding(.horizontal, 14)
                .frame(height: 26)
                .background(
                    Capsule().fill(style == .prominent
                                   ? Theme.amber.opacity(hovering ? 1 : 0.9)
                                   : Color.white.opacity(hovering ? 0.2 : 0.11))
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

/// A small ring showing how full a session's context window is ("72% context").
struct ContextRing: View {
    let percent: Double

    private var color: Color {
        switch percent {
        case ..<60: return .white.opacity(0.55)
        case ..<85: return Theme.amber
        default: return Theme.danger
        }
    }

    var body: some View {
        HStack(spacing: 5) {
            ZStack {
                Circle().stroke(.white.opacity(0.12), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: percent / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: 13, height: 13)
            Text("\(Int(percent.rounded()))%")
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(.white.opacity(0.5))
        }
        .animation(.easeOut(duration: 0.4), value: percent)
    }
}

// MARK: - Usage limits

/// The closed notch: the agent's logo (turning while it works, green when nothing runs) and the 5-hour usage.
struct UsageHeader: View {
    let usage: AgentUsage
    let session: Session?
    let notchWidth: CGFloat

    var body: some View {
        let state = session?.state ?? .idle
        let resting = state == .idle || state == .done
        HStack(spacing: 0) {
            AgentGlyph(agent: session?.agent ?? .claude,
                       mode: resting ? .done : SparkMode(state),
                       color: resting ? Theme.success : Theme.color(for: state, agent: session?.agent ?? .claude))
                .frame(width: 18, height: 18)
                .frame(width: Self.wingContent)

            Spacer(minLength: notchWidth)

            TimelineView(.everyMinute) { _ in
                let percent = usage.fiveHour?.current.usedPercent ?? 0
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    .foregroundStyle(percent >= 85 ? Theme.danger : .white.opacity(0.85))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    // Numbers that stopped arriving must not look current.
                    .opacity(Clock.now().timeIntervalSince(usage.updatedAt) > 15 * 60 ? 0.45 : 1)
            }
            .frame(width: Self.wingContent)
        }
        .padding(.horizontal, 4)
    }

    private static let wingContent: CGFloat = NotchViewModel.wingWidth - 14
}

/// "Claude  5h ▓▓▓░░ 23%   Week ▓░░░░ 41%" – one row per agent, at the bottom of the hover view.
struct UsageBars: View {
    let rows: [(agent: Agent, usage: AgentUsage)]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.agent) { row in
                HStack(spacing: 12) {
                    AgentBadge(agent: row.agent)
                        .frame(width: 46, alignment: .leading)
                    UsageMeter(label: "5h", window: row.usage.fiveHour?.current)
                    UsageMeter(label: "Week", window: row.usage.week?.current)
                }
                .frame(height: NotchViewModel.usageRowHeight)
            }
        }
        .padding(.horizontal, 24)
    }
}

struct UsageMeter: View {
    let label: String
    let window: UsageWindow?

    private var fraction: Double { min(max((window?.usedPercent ?? 0) / 100, 0), 1) }

    private var color: Color {
        switch fraction {
        case ..<0.6: return Theme.success
        case ..<0.85: return Theme.amber
        default: return Theme.danger
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 2) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.6))
                    .frame(width: 32, alignment: .leading)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.1))
                        if window != nil {
                            Capsule().fill(color).frame(width: max(4, geo.size.width * fraction))
                        }
                    }
                }
                .frame(height: 5)
                Text(window.map { "\(Int($0.usedPercent.rounded()))%" } ?? "–")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 34, alignment: .trailing)
            }
            Text(window?.resetsAt.map { "↻ " + Self.time($0) } ?? " ")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.white.opacity(0.6))
        }
    }

    /// "14:00", or "Sun 21:00" when it isn't today. Claude sends 13:59:59.6, so round to the minute.
    static func time(_ date: Date) -> String {
        let date = Date(timeIntervalSince1970: (date.timeIntervalSince1970 / 60).rounded() * 60)
        let time = date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
        let sameDay = Calendar.current.isDate(date, inSameDayAs: Clock.now())
        return sameDay ? time : date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }
}
