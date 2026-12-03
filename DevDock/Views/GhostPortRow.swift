import SwiftUI

/// One port in the list: a line-drawn status glyph, the name, and an
/// on/off switch. Rename and favourite appear on hover. Sliding the row
/// to the left uncovers a red delete button on the right.
struct GhostPortRow: View {
    let model: PortRowModel
    var customName: String? = nil
    var isFavourite: Bool = false
    var isActive: Bool = false
    var isPendingStop: Bool = false
    var isStarting: Bool = false
    var stopDelay: TimeInterval = 3
    var onSwitch: () -> Void = {}
    var onToggleFavourite: () -> Void = {}
    var onDelete: () -> Void = {}
var onRename: (String) -> Void = { _ in }
    var onOpen: () -> Void = {}

    @State private var isHovered = false
    @State private var isRenaming = false
    @State private var draftName = ""
    @FocusState private var nameFieldFocused: Bool
    @StateObject private var swipe = SwipeTracker()
    @State private var dragBase: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isListening: Bool { model.listener != nil }
    private var isOn: Bool { isListening || isStarting }
    private var canSwitch: Bool { isListening || model.stopped != nil }
    private var displayName: String { customName ?? model.processName ?? "Not running" }

    var body: some View {
        ZStack(alignment: .trailing) {
            deleteButton

            rowContent
                .offset(x: swipe.offset)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .onHover { hovering in
            isHovered = hovering
            if hovering {
                swipe.startListening()
            } else {
                // Leaving the row puts it back, so no row is left half open
                swipe.stopListening()
                swipe.settle(open: false, animated: !reduceMotion)
            }
        }
        .onDisappear {
            swipe.stopListening()
        }
        .gesture(
            // Click and drag works too, for a mouse without a trackpad
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    guard !isRenaming, abs(value.translation.width) > abs(value.translation.height) else { return }
                    if dragBase == nil { dragBase = swipe.offset }
                    swipe.move(to: (dragBase ?? 0) + value.translation.width)
                }
                .onEnded { _ in
                    dragBase = nil
                    swipe.settle(animated: !reduceMotion)
                }
        )
    }

    /// Sits behind the row and shows as the row slides away
    private var deleteButton: some View {
        Button {
            swipe.settle(open: false, animated: false)
            onDelete()
        } label: {
            Image(systemName: "trash.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundColor(.white)
                .scaleEffect(0.6 + 0.4 * swipe.progress)
                .frame(width: swipe.openWidth - 8)
                .frame(maxHeight: .infinity)
                .background(
                    RoundedRectangle(cornerRadius: 8).fill(Color.red)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, 2)
        .opacity(Double(swipe.progress))
        .allowsHitTesting(swipe.isOpen)
        .help("Remove this port from the list (bring it back with Restore above the list)")
        .accessibilityLabel("Remove from list")
    }

    private var rowContent: some View {
        HStack(spacing: 10) {
            PortGlyph(state: glyphState)
                .frame(width: 18, height: 18)
                .help(glyphHelp)

            // Name and details
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(":\(String(model.port))")
                        .font(.system(.subheadline, design: .rounded))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(isActive ? .green : .secondary)

                    if isRenaming {
                        TextField(model.processName ?? "Name", text: $draftName)
                            .textFieldStyle(.roundedBorder)
                            .font(.body)
                            .focused($nameFieldFocused)
                            .onSubmit { commitRename() }
                            .onExitCommand { isRenaming = false }
                    } else {
                        Text(displayName)
                            .font(.body)
                            .fontWeight(customName == nil ? .regular : .semibold)
                            .foregroundColor(isListening ? .primary : .secondary)
                            .lineLimit(1)
                    }
                }

                detailLine
            }

            Spacer(minLength: 4)

            if isRenaming {
                RowIconButton(symbol: "checkmark", help: "Save name (leave empty to reset)", tint: .accentColor) {
                    commitRename()
                }
                RowIconButton(symbol: "xmark", help: "Cancel") {
                    isRenaming = false
                }
            } else {
                // Secondary actions stay out of the way until the pointer arrives
                if isHovered && !isPendingStop {
                    RowIconButton(symbol: "pencil", help: "Rename") {
                        draftName = customName ?? ""
                        isRenaming = true
                        nameFieldFocused = true
                    }
}

                // The star stays visible on favourites so the state is readable at rest
                if isFavourite || (isHovered && !isPendingStop) {
                    RowIconButton(symbol: isFavourite ? "star.fill" : "star",
                                  help: isFavourite ? "Remove from Favourites" : "Add to Favourites",
                                  tint: isFavourite ? .accentColor : nil) {
                        onToggleFavourite()
                    }
                    .scaleEffect(isFavourite ? 1 : 0.9)
                    .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.45), value: isFavourite)
                }

                HairlineSwitch(isOn: isOn,
                               isPending: isPendingStop,
                               pendingDuration: stopDelay,
                               isEnabled: canSwitch,
                               action: onSwitch)
                    .help(switchHelp)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .contentShape(Rectangle())
        .onTapGesture {
            if swipe.offset != 0 {
                // A click on a slid-open row just closes it
                swipe.settle(open: false, animated: !reduceMotion)
            } else if !isRenaming {
                // Clicking the row opens its activity log
                onOpen()
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(isHovered ? 0.07 : 0))
        )
    }

    // MARK: - Pieces

    @ViewBuilder
    private var detailLine: some View {
        if isPendingStop {
            HStack(spacing: 6) {
                Text("Stopping…")
                    .foregroundColor(.red)
                Button("Undo") {
                    onSwitch()
                }
                .buttonStyle(.plain)
                .foregroundColor(.accentColor)
            }
            .font(.caption)
        } else {
            Text(detailText)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
    }

    private var detailText: String {
        if let listener = model.listener {
            return customName == nil ? "PID \(listener.pid)" : "\(listener.processName) · PID \(listener.pid)"
        }
        if isStarting {
            return "Starting…"
        }
        if let stopped = model.stopped {
            return customName == nil ? "Stopped · switch on to start again" : "\(stopped.processName) · stopped"
        }
        return "Not running"
    }

    private var glyphState: PortGlyph.State {
        if !isListening { return .off }
        return isActive ? .active : .idle
    }

    private var glyphHelp: String {
        switch glyphState {
        case .active: return "Traffic in the last few seconds"
        case .idle: return "Listening, no traffic right now"
        case .off: return "Nothing is listening on this port"
        }
    }

    private var switchHelp: String {
        if isPendingStop { return "Click to keep it running" }
        if isListening { return "Stop the process using this port" }
        if model.stopped != nil { return "Start it again with the same command" }
        return "PortMonte does not know how to start this one"
    }

    private func commitRename() {
        onRename(draftName)
        isRenaming = false
    }
}

// MARK: - Swipe

/// Follows a sideways slide on one row: a two-finger swipe on the
/// trackpad, or a click and drag. Up and down scrolling is left alone.
final class SwipeTracker: ObservableObject {
    @Published var offset: CGFloat = 0

    /// How far the row moves to uncover the delete button
    let openWidth: CGFloat = 56

    private var monitor: Any?
    private var isSideways: Bool?

    var progress: CGFloat { min(max(-offset / openWidth, 0), 1) }
    var isOpen: Bool { offset <= -openWidth + 0.5 }

    func startListening() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            return self.handle(event)
        }
    }

    func stopListening() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
        isSideways = nil
    }

    func move(to newOffset: CGFloat) {
        // A little give past the stop, none to the right
        offset = min(max(newOffset, -openWidth * 1.25), 0)
    }

    /// Snap fully open or fully closed
    func settle(open: Bool? = nil, animated: Bool = true) {
        let target: CGFloat = (open ?? (offset < -openWidth / 2)) ? -openWidth : 0
        guard target != offset else { return }
        if animated {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.78)) {
                offset = target
            }
        } else {
            offset = target
        }
    }

    /// Returns nil when the swipe was used here, so the list does not scroll
    private func handle(_ event: NSEvent) -> NSEvent? {
        // Only trackpad swipes; a mouse wheel keeps scrolling the list
        guard event.hasPreciseScrollingDeltas else { return event }

        // The glide after the fingers lift is not part of the gesture
        if !event.momentumPhase.isEmpty {
            return abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? nil : event
        }

        if event.phase.contains(.began) {
            isSideways = nil
        }

        let deltaX = event.scrollingDeltaX
        let deltaY = event.scrollingDeltaY
        if isSideways == nil, deltaX != 0 || deltaY != 0 {
            isSideways = abs(deltaX) > abs(deltaY)
        }

        guard isSideways == true else { return event }

        if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            isSideways = nil
            settle()
        } else {
            move(to: offset + deltaX)
        }
        return nil
    }

    deinit {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
    }
}

// MARK: - Switch

/// An on/off switch drawn in a single stroke. The knob leans toward the
/// pointer, and while a stop is pending a line drains around the edge to
/// show how long is left to undo it.
struct HairlineSwitch: View {
    let isOn: Bool
    var isPending: Bool = false
    var pendingDuration: TimeInterval = 3
    var isEnabled: Bool = true
    let action: () -> Void

    @State private var lean: CGFloat = 0
    @State private var drain: CGFloat = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let width: CGFloat = 34
    private let height: CGFloat = 20

    private var knobOffset: CGFloat {
        let travel = (width - height) / 2
        if isPending { return 0 }  // undecided: rests in the middle
        return isOn ? travel : -travel
    }

    var body: some View {
        ZStack {
            Capsule()
                .fill(isOn ? Color.accentColor.opacity(isPending ? 0.25 : 1) : Color.primary.opacity(0.06))

            Capsule()
                .strokeBorder(Color.primary.opacity(isOn ? 0 : 0.35), lineWidth: 1)

            if isPending {
                Capsule()
                    .inset(by: 0.75)
                    .trim(from: 0, to: drain)
                    .stroke(Color.red, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            }

            Circle()
                .fill(isOn ? Color.white : Color.clear)
                .overlay(
                    Circle().strokeBorder(Color.primary.opacity(isOn ? 0 : 0.55), lineWidth: 1.2)
                )
                .frame(width: height - 6, height: height - 6)
                .shadow(color: Color.black.opacity(isOn ? 0.25 : 0), radius: 1, x: 0, y: 0.5)
                .offset(x: knobOffset + lean)
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .opacity(isEnabled ? 1 : 0.35)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.68), value: isOn)
        .animation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.68), value: isPending)
        .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.6), value: lean)
        .onContinuousHover { phase in
            guard isEnabled, !reduceMotion else { return }
            switch phase {
            case .active(let location):
                lean = (min(max(location.x / width, 0), 1) - 0.5) * 3
            case .ended:
                lean = 0
            }
        }
        .onTapGesture {
            if isEnabled {
                action()
            }
        }
        .onAppear {
            if isPending { startDrain() }
        }
        .onChange(of: isPending) { pending in
            if pending {
                startDrain()
            } else {
                drain = 1
            }
        }
        .accessibilityElement()
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel("Running")
        .accessibilityValue(isPending ? "Stopping" : (isOn ? "On" : "Off"))
    }

    private func startDrain() {
        drain = 1
        withAnimation(.linear(duration: pendingDuration)) {
            drain = 0
        }
    }
}

// MARK: - Status glyph

/// A small line drawing of a socket. Rings travel outward while data is
/// moving, it sits still when the port is only listening, and it turns
/// into a dashed outline when nothing is there.
struct PortGlyph: View {
    enum State { case active, idle, off }
    let state: State

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if state == .active && !reduceMotion {
                TimelineView(.animation) { timeline in
                    let time = timeline.date.timeIntervalSinceReferenceDate
                    ZStack {
                        ripple(phase: time.truncatingRemainder(dividingBy: 1.6) / 1.6)
                        ripple(phase: (time + 0.8).truncatingRemainder(dividingBy: 1.6) / 1.6)
                    }
                }
            }

            Circle()
                .stroke(color, style: StrokeStyle(lineWidth: 1.2, dash: state == .off ? [2, 2.5] : []))
                .frame(width: 10, height: 10)

            if state != .off {
                Circle()
                    .fill(color)
                    .frame(width: 3.5, height: 3.5)
            }
        }
    }

    private var color: Color {
        switch state {
        case .active: return .green
        case .idle: return Color.primary.opacity(0.55)
        case .off: return Color.primary.opacity(0.3)
        }
    }

    /// One ring on its way out: grows and fades, easing out as it goes
    private func ripple(phase: Double) -> some View {
        let eased = 1 - pow(1 - phase, 3)
        return Circle()
            .stroke(Color.green.opacity(0.7 * (1 - eased)), lineWidth: 1)
            .frame(width: 10, height: 10)
            .scaleEffect(1 + 0.8 * eased)
    }
}

// MARK: - Icon button

/// A row action with a hit area big enough to click without aiming
struct RowIconButton: View {
    let symbol: String
    let help: String
    var tint: Color? = nil
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(tint ?? (isHovered ? .primary : .secondary))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(Color.primary.opacity(isHovered ? 0.1 : 0))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
