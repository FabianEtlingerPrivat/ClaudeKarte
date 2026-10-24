import AppKit
import KarteCore
import SwiftUI

/// Was die Karte gerade zeigt.
enum CardDisplay: Equatable {
    case pending(PendingItem, index: Int, total: Int)
    case finished(FinishedCard, modConnected: Bool)
    case overview([SessionInfo], now: Date)
    case notice(Notice)
    /// „Bildschirm an Claude": Feld „Was soll Claude sich ansehen?".
    case shot(ShotDraft)

    var pendingID: UUID? {
        if case .pending(let item, _, _) = self { return item.id }
        return nil
    }

    var key: String {
        switch self {
        case .pending(let item, _, _): "p-\(item.id)"
        case .finished(let card, _): "f-\(card.id)"
        case .overview: "overview"
        case .notice(let n): "n-\(n.title)"
        case .shot(let draft): "s-\(draft.url.lastPathComponent)"
        }
    }
}

/// Ob die Sitzungs-Übersicht gezeigt werden soll (aus dem Menü).
@MainActor
@Observable
final class PresentationState {
    var showOverview = false
    var notice: Notice?
    /// Die Karte hat den Tastatur-Fokus (nur über das globale Kürzel).
    var keyboardFocus = false
    /// Anzeige des Kürzels, z. B. „⌃⌥␣"; `nil`, wenn es nicht aktiv ist.
    var hotKeyDisplay: String?
    /// Ein Bildschirmfoto wartet auf „Was soll Claude sich ansehen?".
    var shot: ShotDraft?
    /// „Nicht stören" ist gerade an: Karten klappen nicht von selbst auf (v3).
    var quiet = false
    /// Trotz „Nicht stören" zeigen (Klick im Menü oder Kürzel), bis keine Karte mehr offen ist.
    var revealed = false
    /// Fertig-Karte, die gezeigt werden darf (das Fenster der Sitzung ist nicht schon vorn).
    var allowedFinishedID: UUID?
    /// Erinnerung: Der Rand leuchtet gerade orange (v3).
    var pulse = false
    /// „Bewegung reduzieren": nur Farbwechsel, kein weiches Pulsieren.
    var reduceMotion = false
}

/// Hinweis der App selbst (bleibt stehen, bis er geschlossen wird, außer `autoHide`).
struct Notice: Equatable {
    var title: String
    var message: String
    /// Knopf, z. B. „Einstellungen öffnen".
    var action: NoticeAction?
    /// Blendet sich nach 8 s selbst aus (z. B. „In der Zwischenablage").
    var autoHide = false
}

struct NoticeAction: Equatable {
    var title: String
    var url: URL
}

/// Ein Bildschirmfoto, das gleich über den Mod in die Sitzung `sessionID` geht.
struct ShotDraft: Equatable {
    var url: URL
    var sessionID: String
    var project: String
    /// Vorschau (aus dem gespeicherten PNG); in der Demo keine.
    var preview: NSImage?
    var isDemo = false
}

/// Kurzlebiger Zustand außerhalb der offenen Karten („Fertig"-Karte, Maus). Wird je Anzeige zurückgesetzt.
/// Auswahl und eigener Text offener Karten liegen je Karte in `CardInteraction`.
@MainActor
@Observable
final class CardUIState {
    var itemKey: String = ""
    var replyText = ""
    var isHovering = false
    var isEditing = false

    func reset(for key: String) {
        guard key != itemKey else { return }
        itemKey = key
        replyText = ""
        isEditing = false
    }
}

/// Aktionen der Karte (vom App-Controller bereitgestellt).
@MainActor
struct CardActions {
    /// Entscheidung (mit Klicksperre) oder Blättern für die Karte `id`.
    var perform: (UUID, CardKeyboard.Command) -> Void
    var dismissFinished: () -> Void
    var reply: (String, String) -> Void
    var closeOverview: () -> Void
    var closeNotice: () -> Void
    /// Knopf eines Hinweises (z. B. Systemeinstellungen öffnen).
    var openURL: (URL) -> Void
    /// Bildschirmfoto mit dem Text aus dem Feld schicken bzw. verwerfen.
    var sendShot: (String) -> Void
    var cancelShot: () -> Void
    /// Fenster der Sitzung nach vorn holen (Klick auf den Projektnamen).
    var jump: (String) -> Void
}

/// Geometrie, die die Ansicht braucht.
@MainActor
@Observable
final class CardGeometry {
    var notchSize = CGSize(width: 180, height: 32)
    var hasNotch = true
    /// Höhe des Bildschirms mit der Notch (die Plan-Karte darf bis 70 % davon hoch werden).
    var screenHeight: CGFloat = 900
}

// MARK: - Wurzel

struct CardRootView: View {
    let display: () -> CardDisplay?
    let ui: CardUIState
    let interaction: CardInteraction
    let presentation: PresentationState
    let geometry: CardGeometry
    let actions: CardActions

    @Namespace private var ns

    var body: some View {
        let current = display()
        let expanded = current != nil
        VStack(spacing: 0) {
            Color.clear.frame(height: geometry.notchSize.height)
            if let current {
                CardContent(display: current, ui: ui, interaction: interaction, presentation: presentation, geometry: geometry,
                            actions: actions, ns: ns)
                    .id(current.key)
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)).animation(.easeOut(duration: 0.22).delay(0.08)),
                        removal: .opacity.animation(.easeIn(duration: 0.12))))
                    .padding(.horizontal, Layout.padding + Layout.earRadius)
                    .padding(.top, 6)
                    .padding(.bottom, Layout.padding)
            }
        }
        .frame(width: expanded ? Layout.cardWidth : max(geometry.notchSize.width - 12, 40),
               height: expanded ? nil : max(geometry.notchSize.height - 4, 10), alignment: .top)
        .background(
            CardShape(ear: expanded ? Layout.earRadius : 0, bottom: expanded ? Layout.bottomRadius : 8)
                .fill(Color.black)
                .shadow(color: .black.opacity(expanded ? 0.5 : 0), radius: 16, y: 8)
        )
        .overlay {
            // Leuchtrand: die Karte hat den Tastatur-Fokus.
            if presentation.keyboardFocus, current?.pendingID != nil {
                let shape = CardShape(ear: Layout.earRadius, bottom: Layout.bottomRadius)
                shape.stroke(FocusGlow.color.opacity(0.35), lineWidth: 9).blur(radius: 3)
                shape.stroke(FocusGlow.color, lineWidth: 3)
            }
        }
        .overlay {
            // Erinnerung (v3): Eine Karte wartet seit 2 min, der Rand leuchtet 1 s orange.
            if presentation.pulse, current?.pendingID != nil {
                let shape = CardShape(ear: Layout.earRadius, bottom: Layout.bottomRadius)
                shape.stroke(StatusTone.waiting.color.opacity(0.4), lineWidth: 10).blur(radius: 4)
                shape.stroke(StatusTone.waiting.color, lineWidth: 3)
            }
        }
        .animation(presentation.reduceMotion ? nil : Animation.easeInOut(duration: 0.3), value: presentation.pulse)
        .clipShape(CardShape(ear: expanded ? Layout.earRadius : 0, bottom: expanded ? Layout.bottomRadius : 8))
        .opacity(expanded || geometry.hasNotch ? 1 : 0)
        .onHover { ui.isHovering = $0 }
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: current?.key)
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: current?.pendingID.map { interaction[$0].page })
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }
}

/// Schwarze Form: oben bündig mit der Notch (mit weichen „Ohren"), unten abgerundet.
struct CardShape: Shape {
    var ear: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(ear, bottom) }
        set { ear = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let e = min(ear, r.width / 4)
        let b = min(bottom, (r.width - 2 * e) / 2, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e, y: r.minY + e), control: CGPoint(x: r.maxX - e, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - e, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.maxX - e - b, y: r.maxY), control: CGPoint(x: r.maxX - e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + e + b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + e, y: r.maxY - b), control: CGPoint(x: r.minX + e, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + e, y: r.minY + e))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.minY), control: CGPoint(x: r.minX + e, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct CardContent: View {
    let display: CardDisplay
    let ui: CardUIState
    let interaction: CardInteraction
    let presentation: PresentationState
    let geometry: CardGeometry
    let actions: CardActions
    let ns: Namespace.ID

    var body: some View {
        switch display {
        case .pending(let item, let index, let total):
            VStack(alignment: .leading, spacing: 12) {
                CardHeader(project: item.projectName, agent: item.agentType, status: .waiting, ns: ns,
                           pager: total > 1 ? Pager(index: index, total: total,
                                                    previous: { actions.perform(item.id, .previous) },
                                                    next: { actions.perform(item.id, .next) }) : nil,
                           jump: { actions.jump(item.sessionID) }, branch: item.branch)
                let keys = KeyHints(focused: presentation.keyboardFocus, hotKey: presentation.hotKeyDisplay, canPage: total > 1)
                switch item.kind {
                case .permission(let card):
                    PermissionView(item: item, card: card, interaction: interaction, actions: actions, keys: keys)
                case .question(let card):
                    QuestionView(item: item, card: card, interaction: interaction, actions: actions, keys: keys)
                case .plan(let card):
                    PlanView(item: item, card: card, interaction: interaction, actions: actions, keys: keys,
                             maxHeight: NotchGeometry.planScrollHeight(screenHeight: geometry.screenHeight))
                }
            }
        case .finished(let card, let modConnected):
            FinishedView(card: card, modConnected: modConnected, ui: ui, actions: actions, ns: ns)
        case .overview(let sessions, let now):
            OverviewView(sessions: sessions, now: now, actions: actions)
        case .notice(let notice):
            NoticeView(notice: notice, actions: actions)
        case .shot(let draft):
            ShotView(draft: draft, actions: actions)
        }
    }
}

// MARK: - Bausteine

enum StatusTone {
    case waiting, done, working

    var color: Color {
        switch self {
        case .waiting: Color(red: 1.0, green: 0.62, blue: 0.2)
        case .done: Color(red: 0.25, green: 0.84, blue: 0.45)
        case .working: Color(red: 0.4, green: 0.6, blue: 1.0)
        }
    }
}

/// Blättern zwischen offenen Karten: „‹ 1 von 3 ›".
struct Pager {
    var index: Int
    var total: Int
    var previous: () -> Void
    var next: () -> Void
}

struct CardHeader: View {
    let project: String
    let agent: String?
    let status: StatusTone
    let ns: Namespace.ID
    var pager: Pager?
    /// Klick auf den Projektnamen holt das Fenster der Sitzung nach vorn (v3).
    var jump: (() -> Void)?
    /// Git-Branch neben dem Projekt (v3).
    var branch: String?

    var body: some View {
        HStack(spacing: 7) {
            Circle().fill(status.color).frame(width: 7, height: 7)
                .matchedGeometryEffect(id: "status-dot", in: ns)
            ProjectLink(project: project, jump: jump)
                .matchedGeometryEffect(id: "project", in: ns)
            if let branch {
                BranchLabel(branch: branch)
            }
            if let agent {
                Text("· \(agent)")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.5))
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            if let pager {
                HStack(spacing: 0) {
                    pagerButton("chevron.left", enabled: pager.index > 0, help: "Vorige Karte (←)", action: pager.previous)
                    Text("\(pager.index + 1) von \(pager.total)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                        .padding(.horizontal, 2)
                    pagerButton("chevron.right", enabled: pager.index + 1 < pager.total, help: "Nächste Karte (→)", action: pager.next)
                }
                .padding(.horizontal, 2).padding(.vertical, 1)
                .background(Capsule().fill(Color.white.opacity(0.1)))
            }
        }
    }

    private func pagerButton(_ symbol: String, enabled: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(enabled ? 0.85 : 0.25))
                .frame(width: 20, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }
}

/// Git-Branch klein und grau neben dem Projekt.
struct BranchLabel: View {
    let branch: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "arrow.triangle.branch").font(.system(size: 9.5, weight: .semibold))
            Text(branch).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
        }
        .foregroundStyle(.white.opacity(0.45))
        .help("Git-Branch")
    }
}

/// Projektname; mit `jump` ein Knopf, der das Fenster der Sitzung nach vorn holt (entscheidet nie etwas).
struct ProjectLink: View {
    let project: String
    var jump: (() -> Void)?
    @State private var hover = false

    var body: some View {
        let label = Text(project)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white.opacity(hover ? 1 : 0.85))
            .underline(hover && jump != nil)
            .lineLimit(1)
        if let jump {
            Button(action: jump) { label }
                .buttonStyle(.plain)
                .onHover { hover = $0 }
                .help("Fenster dieser Sitzung nach vorn holen")
        } else {
            label
        }
    }
}

enum FocusGlow {
    static let color = Color(red: 0.42, green: 0.66, blue: 1.0)
}

/// Was die Fußzeile zur Tastatur sagt.
struct KeyHints {
    var focused: Bool
    var hotKey: String?
    var canPage: Bool

    func text(_ parts: [String]) -> String? {
        guard focused else { return hotKey.map { "\($0) Tastatur" } }
        return (parts + (canPage ? ["← → blättern"] : [])).joined(separator: " · ")
    }
}

/// Fußzeile: links Knöpfe ohne Entscheidung über den Befehl, rechts die Tasten.
struct CardFooter<Leading: View>: View {
    let hint: String?
    @ViewBuilder let leading: () -> Leading

    var body: some View {
        HStack(spacing: 8) {
            leading()
            Spacer(minLength: 6)
            if let hint {
                Text(hint)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.42))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
    }
}

/// Ring um die per Tastatur markierte Wahl (für Ansichten, die kein `Button` sind).
struct KeyboardMark: ViewModifier {
    var active: Bool
    func body(content: Content) -> some View {
        content.overlay {
            if active {
                Capsule(style: .circular).inset(by: 1.25).stroke(FocusGlow.color, lineWidth: 2.5)
            }
        }
    }
}

enum PillKind { case primary, secondary, danger, stop, quiet }

struct PillButtonStyle: ButtonStyle {
    var kind: PillKind
    /// Per Tastatur markiert (Ring im Knopf; außerhalb würde macOS ihn abschneiden).
    var marked = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: kind == .quiet ? .regular : .semibold))
            .padding(.horizontal, kind == .quiet ? 6 : 14)
            .padding(.vertical, 7)
            .foregroundStyle(foreground)
            .background(Capsule().fill(background.opacity(configuration.isPressed ? 0.75 : 1)))
            .overlay { if marked { Capsule(style: .circular).inset(by: 1.25).stroke(FocusGlow.color, lineWidth: 2.5) } }
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
    }

    private var foreground: Color {
        switch kind {
        case .primary: .black
        case .secondary: .white
        case .danger: .white
        case .stop: Color(red: 1.0, green: 0.42, blue: 0.38)
        case .quiet: .white.opacity(0.55)
        }
    }

    private var background: Color {
        switch kind {
        case .primary: .white
        case .secondary: .white.opacity(0.14)
        case .danger: Color(red: 0.92, green: 0.22, blue: 0.2)
        case .stop: Color(red: 0.92, green: 0.22, blue: 0.2).opacity(0.18)
        case .quiet: .clear
        }
    }
}

/// Erlauben bei gefährlichen Befehlen: Knopf gedrückt halten, bis der Balken voll ist.
struct HoldToConfirmButton: View {
    let title: String
    let duration: Double
    /// Enter wird gerade gehalten (Tastatur); füllt den Balken wie die gedrückte Maus.
    var keyHolding = false
    let action: () -> Void
    @State private var progress: CGFloat = 0
    @State private var fired = false

    var body: some View {
        Text(title)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 14).padding(.vertical, 7)
            .foregroundStyle(.white)
            .background(
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(red: 0.92, green: 0.22, blue: 0.2).opacity(0.35))
                    GeometryReader { g in
                        Capsule().fill(Color(red: 0.92, green: 0.22, blue: 0.2))
                            .frame(width: max(g.size.height, g.size.width * progress))
                            .opacity(progress > 0 ? 1 : 0)
                    }
                }
            )
            .clipShape(Capsule())
            .contentShape(Capsule())
            .onLongPressGesture(minimumDuration: duration, maximumDistance: 30) {
                guard !fired else { return }
                fired = true
                action()
            } onPressingChanged: { pressing in
                withAnimation(pressing ? .linear(duration: duration) : .easeOut(duration: 0.2)) {
                    progress = pressing ? 1 : 0
                }
            }
            .onChange(of: keyHolding) { _, holding in
                withAnimation(holding ? .linear(duration: duration) : .easeOut(duration: 0.2)) {
                    progress = holding ? 1 : 0
                }
            }
            .accessibilityLabel(Text(title))
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Freigabe

/// Gemessene Höhe eines Inhalts (für Rollfelder, die nie still abschneiden).
struct SummaryHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PreviewHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

struct PermissionView: View {
    let item: PendingItem
    let card: PermissionCard
    let interaction: CardInteraction
    let actions: CardActions
    let keys: KeyHints
    @State private var summaryHeight: CGFloat = 0
    @State private var previewHeight: CGFloat = 0

    static let red = Color(red: 0.92, green: 0.22, blue: 0.2)
    static let summaryMax: CGFloat = 170
    static let previewMax: CGFloat = 120

    /// Der gemessene Inhalt ist höher als sichtbar (unabhängig von der Schätzung im Modell).
    private var summaryOverflows: Bool { summaryHeight > Self.summaryMax + 0.5 }
    private var previewOverflows: Bool { previewHeight > Self.previewMax + 0.5 }
    private var measuredOverflow: Bool { summaryOverflows || (card.previewIsDecisive && previewOverflows) }
    private var mustHold: Bool { card.requiresHold || measuredOverflow }

    var icon: String {
        switch card.toolName {
        case "Bash": "terminal.fill"
        case "Write", "Edit", "MultiEdit", "NotebookEdit": "doc.text.fill"
        case "WebFetch", "WebSearch": "globe"
        default: "wrench.and.screwdriver.fill"
        }
    }

    var body: some View {
        let danger = card.danger != nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: danger ? "exclamationmark.triangle.fill" : icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(danger ? Color(red: 1, green: 0.35, blue: 0.3) : .white.opacity(0.8))
                Text(card.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                if let reason = card.danger {
                    Text("Gefährlich · \(reason)")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(Capsule().fill(Self.red))
                }
            }
            summaryBox(danger: danger)
            if card.isLong || card.hiddenCharacters > 0 || summaryOverflows {
                Label(card.hiddenCharacters > 0
                      ? "Gekürzt: \(card.hiddenCharacters) Zeichen nicht angezeigt. Erlauben nur per Gedrückthalten."
                      : "Langer Inhalt: bitte ganz lesen (rollen). Erlauben nur per Gedrückthalten.",
                      systemImage: "eye.trianglebadge.exclamationmark")
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color(red: 1, green: 0.62, blue: 0.2))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let preview = card.preview {
                VStack(alignment: .leading, spacing: 4) {
                    // Nie still abschneiden: immer im Rollfeld, so hoch wie gemessen, höchstens 120 pt.
                    ScrollView(.vertical) {
                        Text(preview)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { g in Color.clear.preference(key: PreviewHeightKey.self, value: g.size.height) })
                    }
                    .scrollIndicators(.visible)
                    .onPreferenceChange(PreviewHeightKey.self) { previewHeight = $0 }
                    .frame(height: min(max(previewHeight, 14), Self.previewMax))
                    if let info = card.previewInfo {
                        Text(card.previewHiddenCharacters > 0 ? "\(info) · Ausschnitt" : info)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
            }
            if let detail = card.detail {
                (Text("Claudes Beschreibung: ").foregroundStyle(.white.opacity(0.4)) + Text(detail).foregroundStyle(.white.opacity(0.6)))
                    .font(.system(size: 12))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let state = interaction[item.id]
            let marked = keys.focused ? state.choice : nil
            if let offer = card.alwaysAllow, !mustHold {
                alwaysAllowRow(offer, state: state, marked: marked == .alwaysAllow)
            }
            HStack(spacing: 8) {
                Button("Stoppen") { actions.perform(item.id, .stop) }
                    .buttonStyle(PillButtonStyle(kind: .stop, marked: marked == .stop))
                    .help("Ablehnen und Claude anhalten")
                Spacer()
                Button("Ablehnen") { actions.perform(item.id, .deny) }
                    .buttonStyle(PillButtonStyle(kind: .secondary, marked: marked == .deny))
                if mustHold {
                    HoldToConfirmButton(title: "Halten zum Erlauben", duration: CardKeyboard.holdDuration,
                                        keyHolding: state.isHolding && state.holdChoice == .allow) { actions.perform(item.id, .allow) }
                        .modifier(KeyboardMark(active: marked == .allow))
                } else {
                    Button("Erlauben") { actions.perform(item.id, .allow) }
                        .buttonStyle(PillButtonStyle(kind: .primary, marked: marked == .allow))
                }
            }
            .padding(.top, 2)
            let holds = (state.choice == .allow && mustHold) || state.choice == .alwaysAllow
            let enterHint = holds
                ? (state.holdReady ? "jetzt ↵ loslassen = erlauben" : "↵ 1,2 s halten, dann loslassen") : "↵ bestätigen"
            CardFooter(hint: keys.text(["↑↓ wählen", enterHint, "esc stoppen"])) {
                Button("Im Terminal") { actions.perform(item.id, .terminal) }
                    .buttonStyle(PillButtonStyle(kind: .quiet, marked: marked == .terminal))
                    .help("Karte schließen und in Claude Code selbst entscheiden")
            }
        }
        // Die Tastatur muss wissen, ob der gemessene Inhalt höher ist als sichtbar (dann nur Halten).
        .onChange(of: measuredOverflow, initial: true) { _, overflow in
            if interaction[item.id].measuredOverflow != overflow { interaction[item.id].measuredOverflow = overflow }
        }
    }

    /// „Immer erlauben (Projekt)": die Regel von Claude Code wörtlich, dauerhaft nur per Halten.
    private func alwaysAllowRow(_ offer: AlwaysAllowOffer, state: CardKeyboard, marked: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Dauerhaft in \(AlwaysAllowOffer.fileName):")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.45))
                Text(offer.rules.joined(separator: "\n"))
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 6)
            HoldToConfirmButton(title: "Immer erlauben", duration: CardKeyboard.holdDuration,
                                keyHolding: state.isHolding && state.holdChoice == .alwaysAllow) {
                actions.perform(item.id, .alwaysAllow)
            }
            .modifier(KeyboardMark(active: marked))
            .help("Erlauben und diese Regel ins Projekt übernehmen (Claude Code fragt dann nicht mehr). Rückgängig: Regel aus \(AlwaysAllowOffer.fileName) löschen.")
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    /// Befehl immer im Rollfeld: so hoch wie gemessen, höchstens 170 pt. Ist er höher, wird gerollt,
    /// der Hinweis erscheint und Erlauben verlangt Gedrückthalten.
    private func summaryBox(danger: Bool) -> some View {
        ScrollView(.vertical) {
            Text(card.summary)
                .font(.system(size: 12.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.92))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .background(GeometryReader { g in Color.clear.preference(key: SummaryHeightKey.self, value: g.size.height) })
        }
        .scrollIndicators(.visible)
        .onPreferenceChange(SummaryHeightKey.self) { summaryHeight = $0 }
        .frame(height: min(max(summaryHeight, 36), Self.summaryMax))
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(danger ? Color(red: 0.35, green: 0.05, blue: 0.05) : Color.white.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .strokeBorder(danger ? Self.red : .clear, lineWidth: 1))
    }
}

// MARK: - Plan

struct PlanHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// „Plan von Claude" (`ExitPlanMode`): der Plan formatiert und rollbar. *Umsetzen* per Klick erst, wenn bis zum
/// Ende gerollt wurde (oder alles sichtbar ist), sonst per Halten; per Tastatur immer per Halten.
/// *Überarbeiten …* schickt Feedback als `deny`, Claude bleibt im Plan-Modus.
struct PlanView: View {
    let item: PendingItem
    let card: PlanCard
    let interaction: CardInteraction
    let actions: CardActions
    let keys: KeyHints
    let maxHeight: CGFloat
    @State private var contentHeight: CGFloat = 0
    @State private var reachedEnd = false
    @FocusState private var feedbackFocused: Bool

    private var fits: Bool { contentHeight > 0 && contentHeight <= maxHeight + 0.5 }
    private var canClick: Bool { (reachedEnd || fits) && card.hiddenCharacters == 0 }

    var body: some View {
        let state = interaction[item.id]
        let marked = keys.focused ? state.choice : nil
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "list.bullet.clipboard")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text("Plan von Claude")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer(minLength: 4)
                if !canClick {
                    Text(card.hiddenCharacters > 0 ? "gekürzt" : "bis zum Ende lesen")
                        .font(.system(size: 11))
                        .foregroundStyle(StatusTone.waiting.color)
                }
            }
            ScrollView(.vertical) {
                PlanBlocksView(blocks: card.blocks)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { g in Color.clear.preference(key: PlanHeightKey.self, value: g.size.height) })
            }
            .scrollIndicators(.visible)
            .onPreferenceChange(PlanHeightKey.self) { contentHeight = $0 }
            .onScrollGeometryChange(for: Bool.self) { g in
                g.contentOffset.y + g.containerSize.height >= g.contentSize.height - 8
            } action: { _, atEnd in
                if atEnd { reachedEnd = true }
            }
            .frame(height: min(max(contentHeight, 60), maxHeight))
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.06)))
            if card.hiddenCharacters > 0 {
                Label("Gekürzt: \(card.hiddenCharacters) Zeichen nicht angezeigt. Umsetzen nur per Gedrückthalten.",
                      systemImage: "eye.trianglebadge.exclamationmark")
                    .font(.system(size: 11.5))
                    .foregroundStyle(StatusTone.waiting.color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if state.isFeedbackActive {
                feedbackField
            }
            HStack(spacing: 8) {
                Button("Stoppen") { actions.perform(item.id, .stop) }
                    .buttonStyle(PillButtonStyle(kind: .stop, marked: marked == .stop))
                    .help("Ablehnen und Claude anhalten")
                Spacer()
                Button("Überarbeiten …") { interaction[item.id].openFeedback() }
                    .buttonStyle(PillButtonStyle(kind: .secondary, marked: marked == .deny))
                    .help("Feedback schreiben; Claude bleibt im Plan-Modus und überarbeitet den Plan")
                if canClick {
                    Button("Umsetzen") { actions.perform(item.id, .allow) }
                        .buttonStyle(PillButtonStyle(kind: .primary, marked: marked == .allow))
                } else {
                    HoldToConfirmButton(title: "Halten zum Umsetzen", duration: CardKeyboard.holdDuration,
                                        keyHolding: state.isHolding) { actions.perform(item.id, .allow) }
                        .modifier(KeyboardMark(active: marked == .allow))
                }
            }
            .padding(.top, 2)
            CardFooter(hint: hint(state)) {
                Button("Im Terminal") { actions.perform(item.id, .terminal) }
                    .buttonStyle(PillButtonStyle(kind: .quiet, marked: marked == .terminal))
                    .help("Karte schließen und in Claude Code selbst entscheiden")
            }
        }
    }

    private var feedbackField: some View {
        let empty = interaction[item.id].feedbackText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return HStack(spacing: 8) {
            TextField("Was soll Claude ändern?", text: Binding(
                get: { interaction[item.id].feedbackText },
                set: { interaction[item.id].feedbackText = $0 }))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(.white)
                .focused($feedbackFocused)
                .onSubmit(submitFeedback)
                .onExitCommand { interaction[item.id].closeFeedback() }
            Button(action: submitFeedback) {
                Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                    .foregroundStyle(empty ? Color.white.opacity(0.25) : Color.white)
            }
            .buttonStyle(.plain)
            .disabled(empty)
        }
        .padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
        // Wie „Eigene Antwort": nur mit Kürzel-Fokus gleich ins Feld (v3, Fehler A).
        .onAppear { if FocusPolicy.autoFocusTextField(keyboardFocus: keys.focused) { feedbackFocused = true } }
    }

    private func submitFeedback() {
        let command = interaction[item.id].submitFeedback()
        if command.isDecision { actions.perform(item.id, command) }
    }

    private func hint(_ state: CardKeyboard) -> String? {
        if keys.focused, state.isFeedbackActive { return "↵ schicken · esc Feld verlassen" }
        let enter = state.choice == .allow
            ? (state.holdReady ? "jetzt ↵ loslassen = umsetzen" : "↵ 1,2 s halten, dann loslassen") : "↵ bestätigen"
        return keys.text(["↑↓ wählen", enter, "esc stoppen"])
    }
}

/// Die Blöcke eines Plans. Inline-Markdown über `AttributedString`; Links bleiben reiner Text.
struct PlanBlocksView: View {
    let blocks: [PlanBlock]

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
    }

    @ViewBuilder
    private func blockView(_ block: PlanBlock) -> some View {
        switch block {
        case .heading(let level, let text):
            Text(Self.inline(text))
                .font(.system(size: level == 1 ? 15 : (level == 2 ? 13.5 : 12.5), weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, level <= 2 ? 4 : 1)
        case .paragraph(let text):
            Text(Self.inline(text))
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        case .listItem(let depth, let marker, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(marker)
                    .font(.system(size: 12.5).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.5))
                    .frame(minWidth: 16, alignment: .trailing)
                Text(Self.inline(text))
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.leading, CGFloat(depth) * 16)
        case .code(_, let text):
            // Umbrechen statt waagerecht rollen: nichts darf rechts unbemerkt außer Sicht liegen.
            Text(text)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.07)))
        case .table(let header, let rows):
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                        Text(Self.inline(cell)).font(.system(size: 11.5, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    GridRow {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                            // Zellen umbrechen, nie mit „…" kürzen.
                            Text(Self.inline(cell)).font(.system(size: 11.5))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.white.opacity(0.05)))
        case .quote(let text):
            HStack(alignment: .top, spacing: 8) {
                Rectangle().fill(Color.white.opacity(0.3)).frame(width: 2)
                Text(Self.inline(text))
                    .italic()
                    .font(.system(size: 12.5))
                    .foregroundStyle(.white.opacity(0.7))
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .rule:
            Rectangle().fill(Color.white.opacity(0.2)).frame(height: 1)
        }
    }

    static func inline(_ text: String) -> AttributedString {
        var result = (try? AttributedString(markdown: text, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(text)
        // Links nur als Text: ein Klick in den Plan soll nie etwas öffnen.
        let linked = result.runs.filter { $0.link != nil }.map(\.range)
        for range in linked { result[range].link = nil }
        return result
    }
}

// MARK: - Frage

struct QuestionView: View {
    let item: PendingItem
    let card: QuestionCard
    let interaction: CardInteraction
    let actions: CardActions
    let keys: KeyHints

    var body: some View {
        let state = interaction[item.id]
        let index = min(state.page, card.questions.count - 1)
        let q = card.questions[index]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let header = q.header, !header.isEmpty {
                    Text(TextTools.display(header, maxChars: 24, maxLines: 1).uppercased())
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(0.6)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Color(red: 0.75, green: 0.68, blue: 1.0)))
                }
                if card.questions.count > 1 {
                    Text("Frage \(index + 1) von \(card.questions.count)")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
                if q.multiSelect {
                    Text("Mehrfachauswahl").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                }
            }
            Text(TextTools.display(q.question, maxChars: 300, maxLines: 4))
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                ForEach(Array(q.options.enumerated()), id: \.offset) { n, option in
                    OptionRow(option: option, multi: q.multiSelect, selected: state.isSelected(option.label, page: index),
                              number: keys.focused ? n + 1 : nil, marked: keys.focused && state.cursor == n) {
                        run(interaction[item.id].clickOption(n, card: card, now: Date()))
                    }
                }
            }
            CustomAnswerField(item: item, card: card, interaction: interaction, index: index,
                              marked: keys.focused && state.cursor == q.options.count, autoFocus: keys.focused) {
                run(interaction[item.id].submitCustom(card: card, now: Date()))
            }
            if q.multiSelect {
                HStack {
                    Spacer()
                    let empty = !q.options.contains { state.isSelected($0.label, page: index) }
                    Button(index + 1 < card.questions.count ? "Weiter" : "Senden") {
                        run(interaction[item.id].submitSelection(card: card, now: Date()))
                    }
                    .buttonStyle(PillButtonStyle(kind: .primary))
                    .disabled(empty)
                    .opacity(empty ? 0.4 : 1)
                }
            }
            CardFooter(hint: hint(q, state: state, index: index)) {
                Button("Im Terminal") { actions.perform(item.id, .terminal) }
                    .buttonStyle(PillButtonStyle(kind: .quiet))
                    .help("Karte schließen und in Claude Code selbst antworten")
                Button("Abbrechen") { actions.perform(item.id, .cancel) }
                    .buttonStyle(PillButtonStyle(kind: .secondary))
                    .help("Frage abbrechen und Claude anhalten (wie Esc)")
            }
        }
    }

    private func hint(_ q: Question, state: CardKeyboard, index: Int) -> String? {
        if keys.focused, state.isCustomActive(page: index) { return "↵ senden · esc Feld verlassen" }
        let n = q.options.count
        return keys.text(["↑↓", n > 1 ? "1–\(n)" : "1"] + (q.multiSelect ? ["␣ umschalten"] : []) + ["↵ senden", "esc abbrechen"])
    }

    private func run(_ command: CardKeyboard.Command) {
        if command.isDecision { actions.perform(item.id, command) }
    }
}

struct OptionRow: View {
    let option: QuestionOption
    let multi: Bool
    let selected: Bool
    /// Ziffer für die Tastatur (nur mit Fokus).
    var number: Int?
    /// Per Tastatur markiert.
    var marked = false
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                if let number {
                    Text("\(number)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(marked ? 0.9 : 0.45))
                        .frame(width: 10)
                        .padding(.top, 2)
                }
                Image(systemName: multi ? (selected ? "checkmark.square.fill" : "square") : (selected ? "largecircle.fill.circle" : "circle"))
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Color.white : Color.white.opacity(0.45))
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(TextTools.display(option.label, maxChars: 80, maxLines: 2))
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                    if let d = option.description, !d.isEmpty {
                        Text(TextTools.display(d, maxChars: 140, maxLines: 2))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.white.opacity(0.55))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.white.opacity(selected ? 0.2 : (hover || marked ? 0.12 : 0.07))))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(marked ? FocusGlow.color : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

struct CustomAnswerField: View {
    let item: PendingItem
    let card: QuestionCard
    let interaction: CardInteraction
    let index: Int
    var marked = false
    /// Die Karte hat den Fokus über das Kürzel: dann nimmt das Feld ihn beim Öffnen gleich.
    var autoFocus = false
    let submit: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        let text = interaction[item.id].customText[index] ?? ""
        if interaction[item.id].isCustomActive(page: index) {
            HStack(spacing: 8) {
                TextField("Eigene Antwort …", text: Binding(
                    get: { interaction[item.id].customText[index] ?? "" },
                    set: { interaction[item.id].customText[index] = $0 }))
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .focused($focused)
                    .onSubmit(submit)
                let empty = text.trimmingCharacters(in: .whitespaces).isEmpty
                Button(action: submit) {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                        .foregroundStyle(empty ? Color.white.opacity(0.25) : Color.white)
                }
                .buttonStyle(.plain)
                .disabled(empty)
            }
            .padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
            // Nach einem Mausklick nie von selbst: sonst würde das Panel unbemerkt Key-Window,
            // und Tippen in der App vorn käme nicht mehr an (v3, Fehler A).
            .onAppear { if FocusPolicy.autoFocusTextField(keyboardFocus: autoFocus) { focused = true } }
        } else {
            Button {
                interaction[item.id].openCustom(card: card)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "square.and.pencil").font(.system(size: 12))
                    Text("Eigene Antwort …").font(.system(size: 12.5))
                }
                .foregroundStyle(.white.opacity(marked ? 0.9 : 0.6))
                .padding(.horizontal, 11).padding(.vertical, 6)
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(marked ? FocusGlow.color : .clear, lineWidth: 1.5))
            }
            .buttonStyle(.plain)
        }
    }
}

// MARK: - Fertig

struct FinishedView: View {
    let card: FinishedCard
    let modConnected: Bool
    let ui: CardUIState
    let actions: CardActions
    let ns: Namespace.ID
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Circle().fill(StatusTone.done.color).frame(width: 7, height: 7)
                    .matchedGeometryEffect(id: "status-dot", in: ns)
                Text("Fertig")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(StatusTone.done.color)
                ProjectLink(project: card.projectName, jump: { actions.jump(card.sessionID) })
                    .matchedGeometryEffect(id: "project", in: ns)
                if let branch = card.branch {
                    BranchLabel(branch: branch)
                }
                Spacer()
                Button { actions.dismissFinished() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Schließen")
            }
            Text(card.summary)
                .font(.system(size: 13))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)
            if let tasks = card.tasksLine {
                Label(tasks, systemImage: "checklist")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.white.opacity(0.55))
            }
            if modConnected {
                HStack(spacing: 8) {
                    TextField("Antwort an Claude …", text: Binding(get: { ui.replyText }, set: { ui.replyText = $0 }))
                        .textFieldStyle(.plain)
                        .font(.system(size: 13))
                        .focused($focused)
                        .onSubmit(send)
                        .onChange(of: focused) { _, f in ui.isEditing = f }
                    let empty = ui.replyText.trimmingCharacters(in: .whitespaces).isEmpty
                    Button(action: send) {
                        Image(systemName: "arrow.up.circle.fill").font(.system(size: 20))
                            .foregroundStyle(empty ? Color.white.opacity(0.25) : Color.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(empty)
                }
                .padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
            } else {
                Text("Antworten aus der Karte: Mod „claude-karte-send“ installieren.")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.4))
            }
        }
    }

    private func send() {
        let text = ui.replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        actions.reply(card.sessionID, text)
        ui.replyText = ""
    }
}

// MARK: - Übersicht

extension SessionPhase {
    var tone: StatusTone {
        switch self {
        case .waiting: .waiting
        case .done: .done
        case .working, .idle: .working
        }
    }
}

struct OverviewView: View {
    let sessions: [SessionInfo]
    let now: Date
    let actions: CardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Text("Sitzungen")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                Text("\(sessions.count)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.55))
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Capsule().fill(Color.white.opacity(0.1)))
                Spacer()
                Button { actions.closeOverview() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            if sessions.isEmpty {
                Text("Keine laufenden Claude-Code-Sitzungen.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.6))
            }
            ForEach(sessions.prefix(5)) { s in
                HStack(alignment: .top, spacing: 9) {
                    Circle().fill(s.phase.tone.color).frame(width: 8, height: 8).padding(.top, 5)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(s.projectName)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Text(s.statusText)
                                .font(.system(size: 12))
                                .foregroundStyle(s.phase.tone.color)
                                .lineLimit(1)
                            Spacer(minLength: 6)
                            Text(RelativeTime.text(from: s.lastActivity, now: now))
                                .font(.system(size: 11).monospacedDigit())
                                .foregroundStyle(.white.opacity(0.4))
                        }
                        if let detail = s.detailText, !detail.isEmpty {
                            Text(detail)
                                .font(.system(size: 12))
                                .foregroundStyle(.white.opacity(0.55))
                                .lineLimit(1)
                        }
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
            }
            if sessions.count > 5 {
                Text("+ \(sessions.count - 5) weitere")
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.45))
            }
        }
    }
}

// MARK: - Hinweis

struct NoticeView: View {
    let notice: Notice
    let actions: CardActions

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(StatusTone.waiting.color)
                Text(notice.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button { actions.closeNotice() } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
            }
            Text(notice.message)
                .font(.system(size: 12.5))
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)
            if let action = notice.action {
                HStack {
                    Spacer()
                    Button(action.title) { actions.openURL(action.url) }
                        .buttonStyle(PillButtonStyle(kind: .primary))
                }
            }
        }
    }
}

// MARK: - Bildschirm an Claude

struct ShotView: View {
    let draft: ShotDraft
    let actions: CardActions
    @State private var note = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "camera.viewfinder")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.8))
                Text("Bildschirm an Claude")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Text("→ \(draft.project)")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                Spacer()
                Button(action: actions.cancelShot) {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.white.opacity(0.1)))
                }
                .buttonStyle(.plain)
                .help("Nicht schicken, Foto löschen (esc)")
            }
            if let preview = draft.preview {
                Image(nsImage: preview)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            HStack(spacing: 8) {
                TextField("Was soll Claude sich ansehen?", text: $note)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .foregroundStyle(.white)
                    .focused($focused)
                    .onSubmit { actions.sendShot(note) }
                    .onExitCommand(perform: actions.cancelShot)
                Button { actions.sendShot(note) } label: {
                    Image(systemName: "arrow.up.circle.fill").font(.system(size: 20)).foregroundStyle(Color.white)
                }
                .buttonStyle(.plain)
                .help("Schicken (↵)")
            }
            .padding(.leading, 11).padding(.trailing, 6).padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.1)))
            CardFooter(hint: "↵ schicken (ohne Text nur das Bild) · esc abbrechen") {
                Text(draft.url.lastPathComponent)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.35))
                    .lineLimit(1)
            }
        }
        // Hier ausdrücklich: Der Nutzer hat das Foto eben selbst im Menü angefordert.
        .onAppear { focused = true }
    }
}
