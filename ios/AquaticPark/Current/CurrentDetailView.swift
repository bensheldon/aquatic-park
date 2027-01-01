import SwiftUI

/// Full-screen current + tide at a chosen time. The charts sit under real (invisible) ScrollViews:
/// scrolling the current up/down or the tide left/right uses native iOS scroll physics, and the
/// scroll offset is the time. Both charts, the readouts and the other scroll view follow along.
struct CurrentDetailView: View {
    /// Redraws when the °F/°C toggle changes.
    @AppStorage(Temperature.key) private var temperatureUnit = ""
    /// Reading it here, in the view, is what makes the view redraw when it changes.
    private var fahrenheit: Bool { Temperature.fahrenheit(saved: temperatureUnit) }
    let store: DashboardStore
    let scrub: Scrub
    /// Which panel sits under the current; chosen by the tab bar.
    let panel: Panel
    /// iOS keeps the other tabs' views running. Only the one on screen may set the shared time: another's
    /// clock would put it back to now while the user scrolls.
    let isShown: Bool

    /// The time shown. Derived from whichever scroll view is moving.
    /// This screen's own copy of the time, so hidden tabs don't redraw on every frame while another
    /// tab scrubs. It's written through to the shared Scrub, and picked up from it on appear.
    @State private var localTime: Date

    init(store: DashboardStore, scrub: Scrub, panel: Panel, isShown: Bool) {
        self.store = store
        self.scrub = scrub
        self.panel = panel
        self.isShown = isShown
        // Start from the shared time. The charts' onAppear runs before this view's, so starting
        // from now would overwrite a time that the user had selected.
        _localTime = State(initialValue: scrub.timeToShow)
    }
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.screenLayout) private var layout
    private var time: Date {
        get { localTime }
        nonmutating set { localTime = newValue; if isShown { scrub.select(newValue) } }
    }
    @State private var currentScroll = ScrollPosition()
    /// Where each scroll view actually is. What's drawn over a track (labels, dot) follows its own
    /// scroll view, not the selected time: when one chart drives, the other's scroll view catches
    /// up a frame or more later, and drawing from the time made the overlay drift off the curve.
    @State private var currentOffsetY: CGFloat?
    @State private var tideOffsetX: CGFloat?
    @State private var tideScroll = ScrollPosition()
    @State private var currentStopper = ScrollStopper()
    @State private var tideStopper = ScrollStopper()
    /// Points per hour in each scroll view (chart size / 24 h).
    @State private var currentPPH: CGFloat = 0
    @State private var tidePPH: CGFloat = 0
    /// Which scroll view's offset drives `time`; the other is kept in sync.
    @State private var driver = Driver.current
    enum Driver { case current, tide }
    /// The user's finger is on a chart, or it's still decelerating.
    @State private var scrolling = false
    /// A double tap / Back to now animation is running; haptics stay quiet.
    @State private var jumping = false
    /// Where a double tap jumped from. Cleared by scrolling.
    private var returnTo: Date? {
        get { scrub.returnTo }
        nonmutating set { scrub.returnTo = newValue }
    }

    /// The day the user tapped, while the days up to it load.
    @State private var pickedDay: Date?
    @State private var picking: Task<Void, Never>?
    /// Where to go on that day, once it has loaded.
    @State private var arrival: Date?
    /// How far each scroll view can scroll.
    @State private var currentEnd: CGFloat = 0
    @State private var tideEnd: CGFloat = 0

    /// Hours visible in each chart, centered on the selected time.
    static let spanHours = 24.0


    /// Showing a time other than now.
    private var traveling: Bool { !scrub.followsNow && Scrub.isTraveling(time, now: AppClock.now()) }

    var body: some View {
        VStack(spacing: 0) {
            DayPicker(today: PickerDays.day(of: AppClock.now()), selected: pickedDay ?? PickerDays.day(of: time), loading: pickedDay != nil,
                      available: availableDays, pick: pick)
                .equatable()
            if layout.isWide { wideCharts } else { charts }
        }
        .background(Color.black.ignoresSafeArea())
        // Time travel takes over the screen: the tab bar's readouts are for now, so hide it
        // until we're back at now.
        .animation(.easeInOut(duration: 0.25), value: traveling)
        .backToNowBar(traveling: traveling, time: time) { jumpToNow() }
        // Follow the clock while parked at now.
        .onReceive(Timer.publish(every: AppClock.tick, on: .main, in: .common).autoconnect()) { _ in
            if isShown, !traveling, !scrolling, !jumping { scroll(to: AppClock.now(), animated: false) }
        }
        // New data moves the scrollable range; keep showing the same time.
        .onChange(of: store.current.first?.t) { resync() }
        // Near the end of the data, the next day loads, so the charts keep scrolling ahead.
        .onChange(of: time) { _, t in store.loadAhead(scrolledTo: t) }
        .onAppear {
            let t = scrub.timeToShow
            if abs(localTime.timeIntervalSince(t)) > 1 { scroll(to: t, animated: false); localTime = t }
        }
        // Another tab shows the same time, so it mustn't jump from here.
        .onDisappear { cancelPick() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, scrub.followsNow, !scrolling, !jumping { scroll(to: AppClock.now(), animated: false) }
        }
        .onChange(of: scrub.reselect) {
            // The water and weather screen sits behind two tabs.
            let mine: [Tab] = panel == .tide ? [.current] : [.water, .weather]
            guard let t = scrub.reselectedTab, mine.contains(t) else { return }
            cancelPick()
            // Re-tapping the selected tab means "back to now" (scroll-to-top is turned off).
            if traveling { jumpToNow() }
        }
        .sensoryFeedback(.selection, trigger: jumping ? -1 : Int(time.timeIntervalSince1970 / 3600))
    }

    /// The readout and the charts, under the day picker.
    private var charts: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The top of the first box. The current chart or the values below draw the rest of it.
            header.box(.top, top: 2, bottom: 12)
            if panel == .conditions {
                // In a GeometryReader, which is never taller than the room it has: content taller than the
                // screen centers itself, which pushed the date and time up into the title on a small iPhone.
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 12) {
                        // The values at the selected time, one per line, then the chart.
                        ConditionsReadout(store: store, time: time, now: AppClock.now(), fahrenheit: fahrenheit)
                            .padding(.horizontal, BoxStyle.padding)
                            // Room for the box's bottom corners when there's no data.
                            .frame(maxWidth: .infinity, minHeight: 12, alignment: .top)
                            // The chart shrinks to fit, never the values.
                            .fixedSize(horizontal: false, vertical: true)
                            // At least 24 points above the chart: 8 in each box and the gap between them.
                            .box(.bottom, top: 1, bottom: 8)
                        // The chart sits at the bottom, just above the tab bar, where the thumb scrubs on
                        // every tab with a sideways scroll. Up to 290 points, shrinking to fit.
                        Spacer(minLength: 0)
                        weatherPanel(maxHeight: 290)
                    }
                    .frame(height: geo.size.height, alignment: .top)
                }
            } else {
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 12) { currentAndPanel(panelHeight: CurrentLayout.panelHeight(available: geo.size.height)) }
                }
            }
        }
        .padding(.horizontal, BoxStyle.margin)
        .padding(.bottom, 8)
    }

    private var header: some View {
        SelectedTimeHeader(store: store, time: time, now: AppClock.now(), showsCurrent: panel != .conditions)
            .padding(.horizontal, BoxStyle.padding)
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { toggleNow() }
    }

    private func weatherPanel(maxHeight: CGFloat) -> some View {
        timePanel
            .frame(minHeight: 120, maxHeight: maxHeight)
            .accessibilityLabel("Water and weather chart. Scroll left or right to change the time.")
            // The hours are under the box.
            .box(top: BoxStyle.gap, bottom: -TideScale.axis, coversCorners: true)
    }

    /// The current chart, with the tide panel under it.
    @ViewBuilder private func currentAndPanel(panelHeight: CGFloat) -> some View {
        currentBox
        tideBox(panelHeight: panelHeight)
    }

    private var currentBox: some View {
            currentChart
                .accessibilityLabel("Current chart. Scroll up or down to change the time.")
                .box(.bottom, top: 1, coversCorners: true)
    }

    private func tideBox(panelHeight: CGFloat) -> some View {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    SectionLabel("Tide · Pier 41")
                    Spacer()
                    panelReadout
                }
                .frame(height: 22)
                .padding(.horizontal, BoxStyle.padding)
                Group {
                    timePanel.accessibilityLabel("Tide chart. Scroll left or right to change the time.")
                }
                .frame(height: panelHeight)
                .clipped()
            }
            // Fills all but a gap of the 12 points under the current's box. The hours are under the box.
            .box(top: 12 - BoxStyle.gap, bottom: -TideScale.axis, coversCorners: true)
    }

    // MARK: - A wide window

    /// The same boxes, across a wide window. The time chart is still at the bottom.
    private var wideCharts: some View {
        GeometryReader { geo in
            let room = WideCharts(height: geo.size.height, fold: geo.fold)
            VStack(spacing: 0) {
                Group {
                    if panel == .conditions { wideConditions(room, width: geo.size.width) } else { wideCurrent(room, width: geo.size.width) }
                }
                // The first box reaches 2 points past the header.
                .padding(.top, 2)
            }
            .frame(height: geo.size.height, alignment: .top)
        }
        .padding(.horizontal, BoxStyle.margin)
        .padding(.bottom, 8)
    }

    @ViewBuilder private func wideCurrent(_ room: WideCharts, width: CGFloat) -> some View {
        let current = VStack(spacing: 12) {
            header.box(.top, top: 2, bottom: 12)
            currentBox
        }
        Group {
            // A fold leaves the upper half too short for the values to go under the chart.
            if layout == .sideBySide || room.isFolded {
                HStack(spacing: BoxStyle.gap) {
                    current
                    readout(columns: false).frame(maxHeight: .infinity, alignment: .top).box(top: 2)
                        .frame(width: max(300, (width * 0.34).rounded()))
                }
            } else {
                VStack(spacing: BoxStyle.gap) {
                    current
                    readout(columns: true).fixedSize(horizontal: false, vertical: true).box()
                }
            }
        }
        .frame(height: room.top - 2)
        Spacer(minLength: 0)
        tideBox(panelHeight: room.tidePanel)
    }

    @ViewBuilder private func wideConditions(_ room: WideCharts, width: CGFloat) -> some View {
        let beside = layout == .sideBySide
        let values = readout(columns: true, padding: beside ? 12 : 0)
        Group {
            if beside {
                HStack(alignment: .top, spacing: 0) {
                    header.fixedSize()
                    values.padding(.leading, 24)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    values.padding(.bottom, 12)
                }
            }
        }
        // Down to the fold, or only as tall as the values.
        .frame(height: room.isFolded ? room.top - 2 : nil, alignment: .top)
        .fixedSize(horizontal: false, vertical: !room.isFolded)
        .box(top: 2)
        if room.isFolded { Spacer(minLength: 0) } else { Spacer().frame(height: 2 * BoxStyle.gap) }
        weatherPanel(maxHeight: .infinity)
            .frame(height: room.isFolded ? room.lowerChart : nil)
    }

    /// The values, as large and as far apart as their box has room for.
    private func readout(columns: Bool, padding: CGFloat = BoxStyle.padding) -> some View {
        func values(_ size: CGFloat, _ spacing: CGFloat) -> some View {
            ConditionsReadout(store: store, time: time, now: AppClock.now(), fahrenheit: fahrenheit, columns: columns, size: size, spacing: spacing)
                .padding(.horizontal, BoxStyle.padding).padding(.vertical, padding)
        }
        return ViewThatFits(in: .vertical) {
            // Only the box beside the current or above a fold has a set height to fill.
            values(17, columns ? 12 : 16)
            values(17, 10)
            values(16, 8)
            values(15, 5)
            ScrollView { values(15, 5) }.scrollIndicators(.hidden)
        }
    }

    // MARK: - Charts over scroll views

    private var currentChart: some View {
        GeometryReader { geo in
            // The track scrolls under the speed scale. 24 hours fill the track's height, so the
            // curve moves exactly with the finger. Whole points: SwiftUI can report sizes that
            // differ by rounding errors between layouts, and a change here moves the scroll view,
            // which stops a fling.
            let viewport = max(1, geo.size.height.rounded() - CurrentLayout.header)
            let pph = viewport / Self.spanHours
            let markerY = (viewport / 2).rounded()
            ZStack(alignment: .top) {
                ScrollView(.vertical) {
                    ZStack(alignment: .top) {
                        // Drawn once; the scroll view moves it.
                        CurrentTrack(curve: store.current, events: store.currentEvents, start: bounds.lowerBound,
                                     y0: markerY, pph: pph, maxKt: maxKt)
                            .equatable()
                            .allowsHitTesting(false)
                        scrollSurface(currentStopper)
                    }
                    .frame(width: geo.size.width, height: contentLength(pph: pph, viewport: viewport))
                }
                .scrollIndicators(.hidden)
                .scrollPosition($currentScroll)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y }) { _, y in
                    currentOffsetY = y
                    // Only the user scrolling (or a jump) moves time; ignore offsets set while the tab appears.
                    guard driver == .current, pph > 0, scrolling || jumping else { return }
                    time = date(offset: y, pph: pph)
                    tideScroll.scrollTo(x: offset(time, pph: tidePPH))
                }
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.height - $0.containerSize.height }) { _, end in currentEnd = end; arrive() }
                .onScrollPhaseChange { _, phase in phaseChanged(phase, driver: .current) }
                .frame(height: viewport)
                .clipped()
                .padding(.top, CurrentLayout.header)
                CurrentOverlay(curve: store.current, marker: currentOffsetY.map { date(offset: $0, pph: pph) } ?? time,
                               maxKt: maxKt, markerY: markerY, pph: pph,
                               markerColor: traveling ? Palette.travel : .white, events: store.currentEvents)
            }
            .onAppear { currentPPH = pph; resync() }
            .onChange(of: pph) { currentPPH = pph; resync() }
        }
    }


    enum Panel: String { case tide, conditions }

    /// The tide's height at the selected time.
    @ViewBuilder private var panelReadout: some View {
        if let ft = tideFeet(time) {
            Text(String(format: "%.1f ft", ft)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.tideLabel)
        }
    }

    /// The tide, or the weather and water, scrolled sideways in sync with the current.
    private var timePanel: some View {
        GeometryReader { geo in
            // Whole points, for the same reason as the current chart.
            let pph = geo.size.width.rounded() / Self.spanHours
            let color = traveling ? Palette.travel : Color.white
            ZStack {
                Group {
                    switch panel {
                    case .tide:
                        // The tide itself is drawn once, inside the scroll view below; only the marker and
                        // the high and low labels here.
                        ZStack {
                            TideLabels(hilo: store.tideHiLo, curve: store.tide,
                                       marker: tideOffsetX.map { date(offset: $0, pph: pph) } ?? time, pph: pph)
                            TrackMarker(marker: time, pph: pph, markerColor: color)
                        }
                    case .conditions:
                        // Water temperature on the weather chart, on the air temperature's scale.
                        WeatherChart(tempF: store.tempF, rainPct: store.rainPct, windMph: store.windMph, gustMph: store.gustMph, skyCover: store.skyCover,
                                     advisories: store.advisories, hours: store.hours, waterTempF: store.waterTempHistory, marker: time, range: window(time),
                                     markerColor: color, axisLabels: true)
                    }
                }
                .allowsHitTesting(false)
                // The marker goes over the tide track, which lives in the scroll view.
                .zIndex(panel == .tide ? 1 : 0)
                ScrollView(.horizontal) {
                    ZStack {
                        if panel == .tide {
                            // Drawn once; the scroll view moves it. The marker sits at the middle.
                            TideTrack(hilo: store.tideHiLo, curve: store.tide, start: bounds.lowerBound,
                                      x0: (geo.size.width / 2).rounded(), pph: pph)
                                .equatable()
                                .allowsHitTesting(false)
                        }
                        scrollSurface(tideStopper)
                    }
                    .frame(width: contentLength(pph: pph, viewport: geo.size.width), height: geo.size.height)
                }
                .scrollIndicators(.hidden)
                .scrollPosition($tideScroll)
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.x }) { _, x in
                    tideOffsetX = x
                    guard driver == .tide, pph > 0, scrolling || jumping else { return }
                    time = date(offset: x, pph: pph)
                    if currentPPH > 0 { currentScroll.scrollTo(y: offset(time, pph: currentPPH)) }
                }
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.width - $0.containerSize.width }) { _, end in tideEnd = end; arrive() }
                .onScrollPhaseChange { _, phase in phaseChanged(phase, driver: .tide) }
            }
            .onAppear { tidePPH = pph; resync() }
            .onChange(of: pph) { tidePPH = pph; resync() }
        }
    }

    /// Invisible, hit-testable content for the scroll views; double tap toggles now.
    private func scrollSurface(_ stopper: ScrollStopper) -> some View {
        Color.clear.contentShape(Rectangle()).onTapGesture(count: 2) { toggleNow() }
            .background(DisableScrollToTop())
            .background(stopper.finder)
    }

    private func phaseChanged(_ phase: ScrollPhase, driver d: Driver) {
        if phase == .interacting {
            // The user grabbed this chart: it drives, and any jump in progress is abandoned.
            driver = d
            returnTo = nil
            jumping = false
            cancelPick()
        }
        // Only the user's own scrolling counts; .animating also fires for layout-time scrollTo calls,
        // which made the app open away from now.
        if d == driver { scrolling = phase == .interacting || phase == .decelerating }
    }

    // MARK: - Time <-> offset

    /// Scrollable data range: the loaded current predictions.
    private var bounds: ClosedRange<Date> {
        guard let a = store.current.first?.t, let b = store.current.last?.t, a < b else { return AppClock.now()...AppClock.now() }
        return a...b
    }

    /// Content long enough that the center marker can reach both ends of the data.
    private func contentLength(pph: CGFloat, viewport: CGFloat) -> CGFloat {
        let hours = bounds.upperBound.timeIntervalSince(bounds.lowerBound) / 3600
        return CGFloat(hours) * pph + viewport
    }

    private func date(offset: CGFloat, pph: CGFloat) -> Date {
        bounds.lowerBound.addingTimeInterval(Double(offset / pph) * 3600)
    }

    private func offset(_ t: Date, pph: CGFloat) -> CGFloat {
        let clamped = min(max(t, bounds.lowerBound), bounds.upperBound)
        return CGFloat(clamped.timeIntervalSince(bounds.lowerBound) / 3600) * pph
    }

    private func window(_ t: Date) -> ClosedRange<Date> {
        let half = Self.spanHours / 2 * 3600
        return t.addingTimeInterval(-half)...t.addingTimeInterval(half)
    }

    /// Moves both scroll views to `t`. Animated moves are driven by the current chart's scroll
    /// view (its offset updates `time` every frame, and the tide follows).
    private func scroll(to t: Date, animated: Bool) {
        guard currentPPH > 0 || tidePPH > 0 else { time = t; return }
        // The conditions screen has no current chart; its sideways scroll drives.
        driver = currentPPH > 0 ? .current : .tide
        // Snap: set the time first (so the charts and readouts update even if a scroll view is
        // mid-fling), then move both scroll views there without animation. The animated version
        // could be interrupted by momentum and stop partway.
        _ = animated
        scrolling = false
        jumping = false
        // Keep the time inside the data. Before the data loads there are no limits yet.
        time = store.current.isEmpty ? t : min(max(t, bounds.lowerBound), bounds.upperBound)
        if currentPPH > 0 { currentScroll.scrollTo(y: offset(t, pph: currentPPH)) }
        if tidePPH > 0 { tideScroll.scrollTo(x: offset(t, pph: tidePPH)) }
    }

    /// Moves the scroll views back into line after a layout or data change: to now if the
    /// user left the charts at now, otherwise to the time they selected. Using the stored time
    /// while following now would count as scrolling away from now if that time had gone stale. It goes
    /// stale on a phone, which stops a hidden tab's clock. The simulator doesn't, so no UI test can
    /// catch that bug: the Back to now bar appearing after switching tabs.
    private func resync() {
        scroll(to: scrub.followsNow ? AppClock.now() : time, animated: false)
    }

    /// Double tap: jump to now; double tap again (without scrolling in between) to go back.
    private func toggleNow() {
        cancelPick()
        if let back = returnTo {
            returnTo = nil
            stop()
            scroll(to: back, animated: true)
        } else {
            jumpToNow()
        }
    }

    private func jumpToNow() {
        cancelPick()
        guard traveling else { return }
        returnTo = time
        stop()
        scroll(to: AppClock.now(), animated: true)
    }

    // MARK: - Day picker

    /// The days that have data at this time of day. The weather's forecast ends long before the tide's.
    private var availableDays: ClosedRange<Date>? {
        guard let start = store.current.first?.t else { return nil }
        let today = PickerDays.day(of: AppClock.now())
        if panel == .tide { return PickerDays.available(at: time, today: today, dataStart: start, dataEnd: nil) }
        guard let first = store.tempF.first?.t, let last = store.tempF.last?.t else { return nil }
        return PickerDays.available(at: time, today: today, dataStart: max(start, first), dataEnd: last)
    }

    /// Goes to the same time on another day, once the days up to it have loaded. If they can't load, the
    /// charts stay where they are.
    private func pick(_ day: Date) {
        cancelPick()
        stop()
        returnTo = nil
        guard day != PickerDays.day(of: time) else { return }
        let t = PickerDays.time(on: day, sameTimeAs: time)
        if t <= bounds.upperBound { scroll(to: t, animated: false); return }
        pickedDay = day
        picking = Task {
            let loaded = await store.load(through: t)
            guard !Task.isCancelled else { return }
            if loaded { arrival = t; arrive() } else { pickedDay = nil }
        }
    }

    /// Finishes the jump to a day that has loaded, once the scroll views have grown enough to reach it.
    /// Before that, they would stop at the end of the old data while the date said otherwise.
    private func arrive() {
        func reaches(_ t: Date, end: CGFloat, pph: CGFloat) -> Bool { pph == 0 || end >= offset(t, pph: pph) - 1 }
        guard let t = arrival, t <= bounds.upperBound, reaches(t, end: currentEnd, pph: currentPPH), reaches(t, end: tideEnd, pph: tidePPH) else { return }
        cancelPick()
        scroll(to: t, animated: false)
    }

    private func cancelPick() {
        picking?.cancel()
        picking = nil
        arrival = nil
        if pickedDay != nil { pickedDay = nil }
    }

    /// Ends any momentum first, so the charts stay where they're about to be moved.
    private func stop() {
        scrolling = false
        currentStopper.stop()
        tideStopper.stop()
    }

    /// Fixed knot scale over all loaded data, so the chart doesn't rescale while scrubbing.
    private var maxKt: Int { max(1, Int(ceil(store.current.map { abs($0.v) }.max() ?? 0))) }

    private func tideFeet(_ selected: Date) -> Double? {
        guard let first = store.tide.first, let last = store.tide.last, selected >= first.t, selected <= last.t else { return nil }
        return Parsers.interp(store.tide, at: selected)
    }
}
