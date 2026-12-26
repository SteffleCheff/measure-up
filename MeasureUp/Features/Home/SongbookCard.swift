import SwiftUI

/// The songbook as a card at the foot of home. Closed, it shows its top: the switch between songs and games, and the first songs of the list, the song being played and the next one on the path. The card itself
/// follows the finger up until it fills the screen, and back down; nothing else is presented over home.
///
/// The card always has its open size and only moves, so dragging it never lays out the list again.
struct SongbookCard: View {
    /// Whether the card is open, as home sees it. Changes when the card settles, not while it is dragged.
    @Binding var isOpen: Bool
    @Binding var shelf: SongbookView.Shelf
    /// How much of the card shows above the bottom safe area while closed.
    let closedHeight: CGFloat
    /// The header's height: the grabber's strip and the switch. Grows with the text size.
    let headerHeight: CGFloat
    /// The card's height, from under the status bar to the bottom of the screen.
    let openHeight: CGFloat
    /// The status bar's height above the open card. A song or game played inside fills it with its stage too.
    let statusBarHeight: CGFloat
    let compactCover: Bool
    /// 0 closed, 1 open, between while dragged.
    @State private var openness: CGFloat
    @State private var dragStart: CGFloat?
    /// The finger has moved in this drag, so lifting it is no tap, also when it came back to where it went down.
    @State private var hasMoved = false
    /// Resets by itself when a drag is cancelled, so a cancelled drag still settles and the next one starts afresh.
    @GestureState private var isDragging = false
    /// A song is being practised inside: the card stays open.
    @State private var isBusy = false
    /// What is played inside is on the dark stage, not on paper like a song's setup.
    @State private var isOnStage = false

    @Namespace private var switchSpace

    init(isOpen: Binding<Bool>, shelf: Binding<SongbookView.Shelf>, closedHeight: CGFloat, headerHeight: CGFloat, openHeight: CGFloat, statusBarHeight: CGFloat, compactCover: Bool = false) {
        _isOpen = isOpen
        _shelf = shelf
        self.closedHeight = closedHeight
        self.headerHeight = headerHeight
        self.openHeight = openHeight
        self.statusBarHeight = statusBarHeight
        self.compactCover = compactCover
        _openness = State(initialValue: isOpen.wrappedValue ? 1 : 0)
    }

    /// The strip above the switch, where the grabber shows while the card is open.
    static let grabberStrip: CGFloat = 16

    private var travel: CGFloat { max(openHeight - closedHeight, 1) }

    var body: some View {
        // The settled state, not the drag's: a view that owns the drag must not go away under the finger halfway.
        let showsOpen = isOpen
        // Rounded at the top, closed and open. Square only while a song or game fills the screen, so nothing of
        // home shows at its corners.
        let corner: CGFloat = isBusy ? 0 : 22
        SongbookView(shelf: shelf)
            .equatable()
            // A picture of the header on top of each shelf's list: a song or game pushed from the list slides over it
            // with the list, while the shelf keeps its height, so nothing in it moves on its own.
            .environment(\.songbookHeader, SongbookHeader(height: headerHeight, isOpen: showsOpen, shelf: shelf,
                                                          view: AnyView(headerLook(showsOpen: showsOpen, isPicture: true)
                                                                         .allowsHitTesting(false).accessibilityHidden(true))))
            // A list pulled down past its top pulls the card down with it, as a sheet's does.
            .environment(\.pullSongbook, showsOpen ? { follow($0) } : nil)
            .allowsHitTesting(showsOpen)
            .accessibilityHidden(!showsOpen)
            .overlay {
                // Only while closed: open, even a hidden frame of it would take VoiceOver's hit test.
                if !showsOpen && !compactCover {
                    // Closed, the songs under the header are the handle: a tap opens the card, a drag pulls it up.
                    // Not a Button: a button takes over the touch once it moves and the drag stops following.
                    Color.clear.contentShape(Rectangle())
                        .gesture(drag())
                        .onTapGesture { settle(open: true) }
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { settle(open: true) }
                        .accessibilityLabel("Songbook, all songs and games")
                        .accessibilityIdentifier("openSongbook")
                        .frame(height: closedHeight - headerHeight)
                        .padding(.top, headerHeight)
                        .frame(maxHeight: .infinity, alignment: .top)
                }
            }
            // The header itself, over its picture. It stays while the shelves switch, so its rule slides. It goes
            // at once when a song or game is pushed, and comes back once the list has slid back in under it.
            .overlay(alignment: .top) {
                Group {
                    if compactCover && !showsOpen {
                        VStack(spacing: 0) {
                            Capsule().fill(Color.textSecondary.opacity(0.4)).frame(width: 38, height: 5)
                                .frame(height: Self.grabberStrip)
                            HStack {
                                Label("Songbook", systemImage: "book").font(.cardTitle)
                                Spacer()
                                Image(systemName: "chevron.up").foregroundStyle(Color.accent)
                            }
                            .padding(.horizontal, 24)
                            .frame(height: headerHeight - Self.grabberStrip)
                            .accessibilityIdentifier("songbook-shelf")
                            Spacer(minLength: 0)
                        }
                        .frame(height: closedHeight)
                        .background(Color.appBackground)
                        .contentShape(Rectangle())
                        .gesture(drag()).onTapGesture { settle(open: true) }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Songbook, all songs and games")
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { settle(open: true) }
                        .accessibilityIdentifier("openSongbook")
                    } else {
                        header(showsOpen: showsOpen)
                    }
                }
                    .opacity(isBusy ? 0 : 1)
                    .animation(isBusy ? nil : .linear(duration: 0.1).delay(0.6), value: isBusy)
                    .allowsHitTesting(!isBusy)
                    .accessibilityHidden(isBusy)
            }
        .frame(height: openHeight, alignment: .top)
        .background(Color.appBackground)
        // While busy the mask reaches up under the status bar, so the screen inside is never cut at its top edge.
        .mask {
            UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner)
                .padding(.top, isBusy ? -statusBarHeight : 0)
        }
        // One hairline along the top, like a staff line, instead of a shadow: nothing to redraw while it moves.
        .overlay {
            UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner)
                .stroke(Color.textPrimary.opacity(0.28), lineWidth: 1)
                .opacity(isBusy ? 0 : 1)
                .allowsHitTesting(false)
        }
        // A screen inside runs on up to the top of the screen, as when today opens it: its colour, the stage's or the
        // paper's, continues under the status bar, so home never shows above it.
        .background(alignment: .top) {
            if isBusy {
                Group {
                    // The stage's own colour is always the dark one.
                    if isOnStage { Color.keyBed.environment(\.colorScheme, .dark) } else { Color.appBackground }
                }
                .frame(height: statusBarHeight + 1).offset(y: -statusBarHeight)
            }
        }
        // Moved as a picture only: an offset in the layout gave the lists inside a status bar inset that grew as the card
        // neared the top, so the first song slid under the header at the end of opening.
        .visualEffect { [y = (1 - openness) * travel] content, _ in content.offset(y: y) }
        .onPreferenceChange(SongbookBusyKey.self) { isBusy = $0 }
        .onPreferenceChange(SongbookStageKey.self) { isOnStage = $0 }
        .onChange(of: isOpen) { if dragStart == nil, openness != (isOpen ? 1 : 0) { settle(open: isOpen) } }
        .onChange(of: isDragging) { if !isDragging, dragStart != nil { dragStart = nil; settle(open: openness > 0.5) } }
    }

    /// Drawn here, not in a navigation bar: a navigation bar keeps its touches, and this one is pulled. The switch is the
    /// header: two words, the shown one in ink with a brass rule under it.
    private func header(showsOpen: Bool) -> some View {
        headerLook(showsOpen: showsOpen, isPicture: false)
            .contentShape(Rectangle())
            .gesture(drag())
            .onTapGesture { if !showsOpen { settle(open: true) } }
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: showsOpen ? "Close songbook" : "Open songbook") { settle(open: !showsOpen) }
            .overlay(alignment: .top) {
                // For VoiceOver and the UI tests: the way back down to home, on the grabber.
                if showsOpen {
                    Color.clear.frame(width: 120, height: Self.grabberStrip)
                        .contentShape(Rectangle())
                        .accessibilityElement()
                        .accessibilityAddTraits(.isButton)
                        .accessibilityLabel("Home")
                        .accessibilityAction { settle(open: false) }
                        .accessibilityIdentifier("closeSongbook")
                        // Not a tap gesture: that one no longer counts once the finger has rested for about 0.8 seconds.
                        .gesture(drag(minimumDistance: 0) { settle(open: false) })
                }
            }
    }

    /// What the header shows: the grabber and the switch. Its picture on top of the lists is the same, without touches.
    private func headerLook(showsOpen: Bool, isPicture: Bool) -> some View {
        VStack(spacing: 0) {
            Capsule().fill(Color.textPrimary.opacity(0.22)).frame(width: 36, height: 5)
                .opacity(showsOpen ? 1 : 0)
                .frame(maxWidth: .infinity)
                .frame(height: Self.grabberStrip)
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                ForEach(SongbookView.Shelf.allCases) { item in
                    shelfWord(item, showsOpen: showsOpen, isPicture: isPicture)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 20)
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("songbook-shelf")
        }
        .frame(maxWidth: .infinity)
        .frame(height: headerHeight)
        // Hides its picture under it, so the words are not drawn twice.
        .background(Color.appBackground)
    }

    /// One word of the switch. Not a Button: a button takes over the touch once it moves, and the header is pulled.
    private func shelfWord(_ item: SongbookView.Shelf, showsOpen: Bool, isPicture: Bool) -> some View {
        let isShown = item == shelf
        return Text(item.rawValue)
            .font(.system(.title2, design: .serif).weight(.semibold))
            .foregroundStyle(isShown ? Color.textPrimary : Color.textSecondary)
            .lineLimit(1)
            .padding(.bottom, 7)
            .overlay(alignment: .bottom) {
                if isShown {
                    let rule = Capsule().fill(Color.accent).frame(height: 2.5)
                    // Only the header's own rule slides: a picture's would be pinned to it.
                    if isPicture { rule } else { rule.matchedGeometryEffect(id: "rule", in: switchSpace) }
                }
            }
            .padding(.vertical, 4)
            .contentShape(Rectangle())
            .onTapGesture { pick(item) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.rawValue)
            .accessibilityAddTraits(isShown ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { pick(item) }
    }

    /// Picking a shelf on the closed card opens it there, the shown one too.
    private func pick(_ item: SongbookView.Shelf) {
        if item != shelf { withAnimation(.spring(duration: 0.35, bounce: 0)) { shelf = item } }
        if !isOpen { settle(open: true) }
    }

    /// `velocity` is the finger's, in openness per second, so a fling carries on into the settle.
    private func settle(open: Bool, velocity: CGFloat = 0) {
        let target: CGFloat = open ? 1 : 0
        // Home and the lists hear of it once the card is still: what they do then, such as laying the lists out for the
        // other state and home working out its rows again, took a frame or more and stopped the card halfway down.
        withAnimation(.settle(from: openness, to: target, velocity: velocity, duration: 0.45, bounce: 0.06), completionCriteria: .logicallyComplete) {
            openness = target
        } completion: {
            // Not when a new drag or settle took the card elsewhere meanwhile.
            if dragStart == nil, openness == target, isOpen != open { isOpen = open }
        }
    }

    /// A list inside pulled down past its top: the card follows the finger from there, one to one, as when its header
    /// is pulled, and settles where the fling points.
    private func follow(_ pull: SongbookPull) {
        switch pull {
        case .changed(let down):
            let start = dragStart ?? openness
            if dragStart == nil { dragStart = start }
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { openness = min(max(start - down / travel, 0), 1) }
        case .ended(let down, let velocity):
            guard let start = dragStart else { return }
            dragStart = nil
            // About where SwiftUI's drag predicts a fling to stop.
            let predicted = down + velocity * 0.25
            settle(open: start - predicted / travel > 0.5, velocity: -velocity / travel)
        }
    }

    /// The card follows the finger one to one, and settles where the fling points. With `tapped`, a finger that lifts
    /// without having moved is a tap, however long it rested.
    private func drag(minimumDistance: CGFloat = 6, tapped: (() -> Void)? = nil) -> some Gesture {
        // Global, because the card moves under the finger.
        DragGesture(minimumDistance: minimumDistance, coordinateSpace: .global)
            .updating($isDragging) { _, dragging, _ in dragging = true }
            .onChanged { value in
                let start = dragStart ?? openness
                if dragStart == nil { dragStart = start; hasMoved = false }
                if !hasMoved, hypot(value.translation.width, value.translation.height) >= 6 { hasMoved = true }
                var transaction = Transaction()
                transaction.disablesAnimations = true
                withTransaction(transaction) { openness = min(max(start - value.translation.height / travel, 0), 1) }
            }
            .onEnded { value in
                guard let start = dragStart else { return }
                dragStart = nil
                if let tapped, !hasMoved { return tapped() }
                settle(open: start - value.predictedEndTranslation.height / travel > 0.5, velocity: -value.velocity.height / travel)
            }
    }
}

/// Set by a shelf while it shows more than its list, such as a song being practised or a game: the songbook header
/// squares its corners and runs the screen's colour on under the status bar, and the card stays open.
/// A picture of the songbook's header, for a shelf to show at the top of its list, under the header itself.
struct SongbookHeader: Equatable {
    let height: CGFloat
    let isOpen: Bool
    let shelf: SongbookView.Shelf
    let view: AnyView

    /// The view is built from the values compared here only. Comparing them, not the view, keeps the card's every move
    /// while it is dragged from updating the lists.
    static func == (lhs: Self, rhs: Self) -> Bool {
        (lhs.height, lhs.isOpen, lhs.shelf) == (rhs.height, rhs.isOpen, rhs.shelf)
    }
}

struct SongbookBusyKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// Set by the stage: what the songbook shows is played on the dark stage.
struct SongbookStageKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension EnvironmentValues {
    @Entry var songbookHeader: SongbookHeader? = nil
    /// Moves the open songbook card with a list pulled down past its top. Nil while the card is closed.
    @Entry var pullSongbook: ((SongbookPull) -> Void)? = nil
}

extension View {
    /// A list in the open songbook pulled down past its top closes the card, as a sheet does.
    func pullsDownToCloseSongbook() -> some View { modifier(PullDownToClose()) }

    /// The picture of the songbook's header above a shelf's list. Put it on the list, not around its navigation stack,
    /// so a pushed screen covers it.
    func showsSongbookHeader(_ shows: Bool = true) -> some View { modifier(ShowsSongbookHeader(shows: shows)) }
}

private struct ShowsSongbookHeader: ViewModifier {
    @Environment(\.songbookHeader) private var header
    let shows: Bool

    func body(content: Content) -> some View {
        // Above the list, not in its safe area: a split view's sidebar would ignore that inset.
        VStack(spacing: 0) {
            if shows, let header { header.view }
            content
        }
        // Closed, the card is far from the status bar, but after a song was pushed iOS can leave the shelf the status
        // bar's inset of the open card, which pushed the picture down under the header: a second header showed.
        .ignoresSafeArea(.container, edges: header?.isOpen == false ? .top : [])
    }
}

/// How far a list in the open songbook is pulled down past its top, in points, and the finger's speed when it lets go.
enum SongbookPull {
    case changed(CGFloat)
    case ended(CGFloat, velocity: CGFloat)
}

private struct PullDownToClose: ViewModifier {
    @Environment(\.pullSongbook) private var pull

    func body(content: Content) -> some View {
        content
            // Even while its rows fit, so it can be pulled.
            .scrollBounceBehavior(.always)
            .gesture(ListPull(pull: pull))
    }
}

/// Watches the list's own scrolling. Once the list is at its top and the finger goes on down, the list stays put and the
/// card follows the finger instead, so the card never hangs on the top while the list stretches first. Pushed back up,
/// the list scrolls again from where the card is open.
private struct ListPull: UIGestureRecognizerRepresentable {
    let pull: ((SongbookPull) -> Void)?

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.delegate = context.coordinator
        // Only watches: rows still highlight and take their taps.
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let coordinator = context.coordinator
        guard let list = coordinator.list, let pull else { return }
        // In the window: the list moves with the card under the finger.
        let finger = recognizer.translation(in: nil).y
        let top = -list.adjustedContentInset.top
        switch recognizer.state {
        case .began, .changed:
            if coordinator.pulledFrom == nil, list.contentOffset.y <= top + 0.5, recognizer.velocity(in: nil).y > 0 {
                coordinator.pulledFrom = finger
                coordinator.bounces = list.bounces
                // No stretch and no bounce at the top while the card is pulled, also when the finger lets go.
                list.bounces = false
            }
            guard let from = coordinator.pulledFrom else { return }
            let down = finger - from
            if down < 0 {
                // Back up past where the pull began: the card is open again and the list scrolls.
                pull(.changed(0))
                coordinator.release(list)
                pull(.ended(0, velocity: 0))
                return
            }
            list.contentOffset.y = top
            pull(.changed(down))
        default:
            guard let from = coordinator.pulledFrom else { return }
            let down = max(finger - from, 0)
            pull(.ended(down, velocity: recognizer.state == .ended ? recognizer.velocity(in: nil).y : 0))
            coordinator.release(list)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// The list's own scroll view, found through its pan.
        weak var list: UIScrollView?
        /// Where the finger was, in the window, when the card began to follow it.
        var pulledFrom: CGFloat?
        var bounces = true

        func release(_ list: UIScrollView) {
            pulledFrom = nil
            let bounces = bounces
            // After the list has taken the finger's last move, so it neither scrolls nor bounces on from the pull.
            DispatchQueue.main.async {
                list.setContentOffset(CGPoint(x: list.contentOffset.x, y: max(list.contentOffset.y, -list.adjustedContentInset.top)), animated: false)
                list.bounces = bounces
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // The list's own pan, not a sideways strip's inside a row.
            if let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer,
               scroll.contentSize.width <= scroll.bounds.width + 1 {
                list = scroll
            }
            return true
        }
    }
}
