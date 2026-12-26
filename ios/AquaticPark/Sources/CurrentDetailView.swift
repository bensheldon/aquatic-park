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

    /// The time shown. Derived from whichever scroll view is moving.
    /// This screen's own copy of the time, so hidden tabs don't redraw on every frame while another
    /// tab scrubs. It's written through to the shared Scrub, and picked up from it on appear.
    @State private var localTime: Date

    init(store: DashboardStore, scrub: Scrub, panel: Panel) {
        self.store = store
        self.scrub = scrub
        self.panel = panel
        // Start from the shared time. The charts' onAppear runs before this view's, so starting
        // from now would overwrite a time that the user had selected.
        _localTime = State(initialValue: scrub.timeToShow)
    }
    @Environment(\.scenePhase) private var scenePhase
    private var time: Date {
        get { localTime }
        nonmutating set { localTime = newValue; scrub.select(newValue) }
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

    /// Hours visible in each chart, centered on the selected time.
    static let spanHours = 24.0


    /// Showing a time other than now.
    private var traveling: Bool { !scrub.followsNow && Scrub.isTraveling(time, now: AppClock.now()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The top of the first box. The current chart or the values below draw the rest of it.
            header(time)
                .padding(.horizontal, BoxStyle.padding)
                .box(.top, top: 2, bottom: 12)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { toggleNow() }
            if panel == .conditions {
                // In a GeometryReader, which is never taller than the room it has: content taller than the
                // screen centers itself, which pushed the date and time up into the title on a small iPhone.
                GeometryReader { geo in
                    VStack(alignment: .leading, spacing: 12) {
                        // The values at the selected time, one per line, then the chart.
                        conditionsReadout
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
                        timePanel
                            .frame(minHeight: 120, maxHeight: 290)
                            .accessibilityLabel("Water and weather chart. Scroll left or right to change the time.")
                            // The hours are under the box.
                            .box(top: BoxStyle.gap, bottom: -TideScale.axis, coversCorners: true)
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
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(panel == .tide ? "Current and tide" : panel == .weather ? "Current and weather" : panel == .conditions ? "Weather and water" : "Current and water")
        .navigationBarTitleDisplayMode(.inline)
        // Time travel takes over the screen: the tab bar's readouts are for now, so hide it
        // until we're back at now.
        .animation(.easeInOut(duration: 0.25), value: traveling)
        .backToNowBar(traveling: traveling, time: time) { jumpToNow() }
        // Follow the clock while parked at now.
        .onReceive(Timer.publish(every: AppClock.tick, on: .main, in: .common).autoconnect()) { _ in
            if !traveling && !scrolling && !jumping { scroll(to: AppClock.now(), animated: false) }
        }
        // New data moves the scrollable range; keep showing the same time.
        .onChange(of: store.current.first?.t) { resync() }
        // Near the end of the data, the next day loads, so the charts keep scrolling ahead.
        .onChange(of: time) { _, t in store.loadAhead(scrolledTo: t) }
        .onAppear {
            let t = scrub.timeToShow
            if abs(localTime.timeIntervalSince(t)) > 1 { scroll(to: t, animated: false); localTime = t }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, scrub.followsNow, !scrolling, !jumping { scroll(to: AppClock.now(), animated: false) }
        }
        .onChange(of: scrub.reselect) {
            // The water and weather screen sits behind two tabs.
            let mine: [Tab] = panel == .tide ? [.current] : [.water, .weather]
            guard let t = scrub.reselectedTab, mine.contains(t) else { return }
            // Re-tapping the selected tab means "back to now" (scroll-to-top is turned off).
            if traveling { jumpToNow() }
        }
        .sensoryFeedback(.selection, trigger: jumping ? -1 : Int(time.timeIntervalSince1970 / 3600))
    }

    /// The current chart, with the tide, weather or water panel under it.
    @ViewBuilder private func currentAndPanel(panelHeight: CGFloat) -> some View {
            currentChart
                .accessibilityLabel("Current chart. Scroll up or down to change the time.")
                .box(.bottom, top: 1, coversCorners: true)
            // The current always shows; the panel below switches between tide, weather and water.
            VStack(alignment: .leading, spacing: 6) {
                // Same header row and height for every panel, so switching tabs moves nothing.
                HStack {
                    SectionLabel(panel == .tide ? "Tide · Pier 41" : panel == .weather ? "Weather" : "Water quality")
                    if panel == .weather, let aqi = airQuality(time) {
                        Text("AQI \(Int(aqi.rounded()))")
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(Palette.aqi(AirQualityCategory(aqi: aqi)))
                            .accessibilityLabel("Air quality index \(Int(aqi.rounded())), \(AirQualityCategory(aqi: aqi).name)")
                    }
                    Spacer()
                    panelReadout
                }
                .frame(height: 22)
                .padding(.horizontal, BoxStyle.padding)
                Group {
                    if panel == .water {
                        VStack(spacing: 6) {
                            timePanel.accessibilityLabel("Water temperature chart. Scroll left or right to change the time.")
                            WaterQualityRow(store: store, time: time)
                        }
                    } else {
                        timePanel.accessibilityLabel("\(panel == .tide ? "Tide" : "Weather") chart. Scroll left or right to change the time.")
                    }
                }
                .frame(height: panelHeight)
                .clipped()
            }
            // Fills all but a gap of the 12 points under the current's box. The hours are under the box.
            .box(top: 12 - BoxStyle.gap, bottom: -TideScale.axis, coversCorners: true)
    }

    /// The water and weather values at the selected time, one per line: the water first, then the air.
    private var conditionsReadout: some View {
        let hour = store.hours.last(where: { $0.t <= time })
        // Left out where the data doesn't reach, so "Forecast" is never said of a time with no forecast.
        let water = Temperature.at(time, in: store.waterTempHistory, grace: 3 * 3600)
        let air = Temperature.at(time, in: store.tempF)
        let ahead = Scrub.isAhead(time, now: AppClock.now())
        let rain = store.rainPct.isEmpty ? nil : Parsers.interp(store.rainPct, at: time)
        let wind = store.windMph.isEmpty ? nil : Parsers.knots(Parsers.interp(store.windMph, at: time))
        // NWS gives the direction the wind blows FROM.
        let dir = hour?.wind.split(separator: " ").first.map(String.init) ?? ""
        let aqi = airQuality(time)
        return VStack(alignment: .leading, spacing: 5) {
            if let hour {
                HStack(spacing: 6) {
                    Text("Weather").foregroundStyle(Palette.secondary)
                    Spacer()
                    Image(systemName: symbol(for: hour.sky, at: time)).symbolRenderingMode(.multicolor)
                    Text(hour.sky).fontWeight(.semibold).foregroundStyle(Palette.primary)
                }
            }
            if let air { row("Air temperature", Text(Temperature.text(air, fahrenheit: fahrenheit, ahead: ahead)), Palette.tempLabel) }
            if let wind {
                HStack(spacing: 4) {
                    Text("Wind").foregroundStyle(Palette.secondary)
                    Spacer()
                    // "5 kt NNW ↘": the speed, where it comes from, and an arrow for where it blows.
                    Text("\(wind) kt \(dir)".trimmingCharacters(in: .whitespaces)).fontWeight(.semibold).monospacedDigit()
                    if let from = Parsers.compassDegrees(dir) {
                        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).rotationEffect(.degrees(from + 180))
                    }
                }
                .foregroundStyle(Palette.wind)
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Wind from \(dir) at \(wind) knots")
            }
            if let rain { row("Rain", Text("\(Int(rain.rounded()))% chance"), Palette.rainLabel) }
            if let clouds = store.skyCover.isEmpty ? nil : Parsers.interp(store.skyCover, at: time) {
                row("Cloud cover", Text("\(Int(clouds.rounded()))%"), Palette.primary)
            }
            if let aqi {
                let category = AirQualityCategory(aqi: aqi)
                row("Air quality", Text("\(QualitySymbol.image(QualitySymbol.air)) AQI \(Int(aqi.rounded())) · \(category.name)")
                    .accessibilityLabel("AQI \(Int(aqi.rounded())), \(category.name)"), Palette.aqi(category))
            }
            if let water {
                row("Water temperature", Text(Temperature.text(water, digits: 1, fahrenheit: fahrenheit, ahead: ahead)), Palette.waterTemp)
                    .padding(.top, 10)
            }
            qualityRows
        }
        .font(.system(size: 15))
    }

    /// The most recent water quality sample at the selected time, from SFPUC or Surfrider, and how
    /// old it was then.
    @ViewBuilder private var qualityRows: some View {
        let beach = BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: time, now: AppClock.now()), warning = beach.warning
        // A sample that passed is only green while the city says the beach is safe.
        let passed = beach.safe ? Palette.green : Palette.primary
        let city = QualityBand.sample(store.citySamples, at: time) ?? (store.citySamples.isEmpty ? store.citySample : nil)
        let surfrider: (value: Double, date: String, color: Color)? = {
            guard let s = store.surfrider, let v = s.value, let date = s.date,
                  QualityBand.sample([CitySample(value: "", date: date, over: s.over)], at: time) != nil else { return nil }
            return (v, date, s.stale ? Palette.secondary : s.over ? Palette.red : s.caution ? Palette.amber : passed)
        }()
        if let warning {
            // "Unsafe: sewage discharge", with "as of today" on the line below, like the sample's.
            HStack(alignment: .firstTextBaseline) {
                Text("Beach warning").foregroundStyle(Palette.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text(warning.name).fontWeight(.semibold).foregroundStyle(warning.color)
                    if let asOf = BeachStatus.asOf(beach.days) { Text(asOf).font(.system(size: 13)).foregroundStyle(Palette.secondary) }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(beach.sentence ?? warning.sentence)
        }
        // Dates are yyyy-MM-dd, so they compare as text.
        if let s = surfrider, s.date.prefix(10) > (city?.date.prefix(10) ?? "") {
            sampleRow("Surfrider", value: "\(Int(s.value.rounded()))", date: s.date, color: s.color, first: true, icon: warning == nil)
        } else if let city {
            sampleRow("SFPUC", value: city.value, date: city.date, color: city.over ? Palette.red : passed, first: true, icon: warning == nil)
        }
    }

    /// `first`: only the first sample's line says "Water quality". `icon`: left out during a beach
    /// warning, whose own line comes first.
    private func sampleRow(_ label: String, value: String, date: String, color: Color, first: Bool, icon: Bool) -> some View {
        // "<10" is below what the test can measure: "under 10".
        let shown = value.hasPrefix("<") ? "under " + value.dropFirst().trimmingCharacters(in: .whitespaces) : value
        let ago = Parsers.sampledAgo(date, now: time)?.replacingOccurrences(of: "Sampled ", with: "") ?? ""
        // "Water quality    < 10 MPN", with "5d ago · SFPUC" on the line below.
        return HStack(alignment: .firstTextBaseline) {
            Text(first ? "Water quality" : "").foregroundStyle(Palette.secondary)
            Spacer()
            VStack(alignment: .trailing, spacing: 1) {
                (icon ? Text("\(QualitySymbol.image(QualitySymbol.water)) \(shown) MPN") : Text("\(shown) MPN"))
                    .accessibilityLabel("\(shown) MPN").fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
                Text("\(ago) · \(label)").font(.system(size: 13)).foregroundStyle(Palette.secondary)
            }
        }
    }

    private func row(_ label: String, _ value: Text, _ color: Color) -> some View {
        HStack {
            Text(label).foregroundStyle(Palette.secondary)
            Spacer()
            value.fontWeight(.semibold).monospacedDigit().foregroundStyle(color)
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


    enum Panel: String { case tide, weather, water, conditions }

    private var panelReadout: some View { readout(panel) }

    /// A section's label and readout, for the stacked conditions screen.
    private func sectionHeader(_ p: Panel) -> some View {
        HStack {
            SectionLabel(p == .weather ? "Weather" : "Water")
            if p == .weather, let aqi = airQuality(time) {
                Text("AQI \(Int(aqi.rounded()))")
                    .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Palette.aqi(AirQualityCategory(aqi: aqi)))
            }
            Spacer()
            readout(p)
        }
        .frame(height: 22)
    }

    @ViewBuilder private func readout(_ p: Panel) -> some View {
        switch p {
        case .conditions:
            EmptyView()
        case .tide:
            if let ft = tideFeet(time) {
                Text(String(format: "%.1f ft", ft)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.tideLabel)
            }
        case .weather:
            if !store.tempF.isEmpty {
                let sky = store.hours.last(where: { $0.t <= time })?.sky
                if let sky { Text(sky).font(.system(size: 13)).foregroundStyle(Palette.primary).lineLimit(1) }
                let temp = Temperature.degrees(Parsers.interp(store.tempF, at: time), fahrenheit: fahrenheit)
                let wind = store.windMph.isEmpty ? nil : Parsers.knots(Parsers.interp(store.windMph, at: time))
                // NWS gives the direction the wind blows FROM (meteorological convention).
                let dir = store.hours.last(where: { $0.t <= time })?.wind.split(separator: " ").first.map(String.init) ?? ""
                Text(temp).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.tempLabel)
                if let wind {
                    HStack(spacing: 4) {
                        // Arrow points where the wind is going (north is up), the opposite of
                        // the "from" direction in the label.
                        if let from = Parsers.compassDegrees(dir) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 13, weight: .bold))
                                .rotationEffect(.degrees(from + 180))
                        }
                        Text("\(dir) \(wind) kt".trimmingCharacters(in: .whitespaces))
                    }
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Palette.wind)
                    .accessibilityLabel("Wind from \(dir) at \(wind) knots")
                }
            }
        case .water:
            // The temperature at the scrubbed time. From the API it is NOAA's model at Pier 41, which runs 48
            // hours ahead; past its end, the last value shows.
            let h = store.waterTempHistory
            if let last = h.last {
                let v = time >= last.t ? last.v : Parsers.interp(h, at: time)
                // A reading over 3 hours old is shown grey, with its age.
                let old = AppClock.now().timeIntervalSince(last.t) > 3 * 3600
                Text(Temperature.degrees(v, digits: 1, fahrenheit: fahrenheit) + " water" + (old ? " · \(Int(AppClock.now().timeIntervalSince(last.t) / 3600))h old" : (store.waterTempWhere.map { " · \($0)" } ?? "")))
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(old ? Palette.secondary : Palette.waterTemp)
            }
        }
    }

    /// Tide or weather, scrolled sideways in sync with the current.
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
                    case .weather:
                        WeatherChart(tempF: store.tempF, rainPct: store.rainPct, windMph: store.windMph, skyCover: store.skyCover,
                                     hours: store.hours, marker: time, range: window(time), markerColor: color)
                    case .water:
                        WaterTempChart(history: store.waterTempHistory, samples: store.citySamples,
                                       safe: BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: time, now: AppClock.now()).safe, marker: time, range: window(time), markerColor: color)
                    case .conditions:
                        // Water temperature on the weather chart, on the air temperature's scale.
                        WeatherChart(tempF: store.tempF, rainPct: store.rainPct, windMph: store.windMph, skyCover: store.skyCover,
                                     hours: store.hours, waterTempF: store.waterTempHistory, marker: time, range: window(time),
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
        if let back = returnTo {
            returnTo = nil
            stop()
            scroll(to: back, animated: true)
        } else {
            jumpToNow()
        }
    }

    private func jumpToNow() {
        guard traveling else { return }
        returnTo = time
        stop()
        scroll(to: AppClock.now(), animated: true)
    }

    /// Ends any momentum first, so the charts stay where they're about to be moved.
    private func stop() {
        scrolling = false
        currentStopper.stop()
        tideStopper.stop()
    }

    private func header(_ selected: Date) -> some View {
        let v = Parsers.interp(store.current, at: selected)
        let slack = abs(v) < 0.05
        let color = slack ? Color.white : v >= 0 ? Palette.flood : Palette.ebb
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(Self.dayFormatter.string(from: selected))
                Spacer()
                if panel != .conditions { SectionLabel("Current · Alcatraz SW") }
            }
            .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.secondary)
            // The time's top level with the top of the current's speed.
            HStack(alignment: .top, spacing: 0) {
                Text(Self.timeFormatter.string(from: selected)).font(.system(size: 34, weight: .bold)).monospacedDigit()
                    // Never a second line, which would move the chart: "12:10 AM" beside "building flood" just
                    // fits on a small iPhone.
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .foregroundStyle(Scrub.isTraveling(selected, now: AppClock.now()) ? Palette.travel : Palette.primary)
                Spacer(minLength: 4)
                // The water and weather tab leaves the current to the Current tab.
                if panel != .conditions {
                    // The tab bar's arrow, tilted for where the current is in its cycle at the selected time.
                    // Any current at all shows its direction, even at slack. Only 0.0 kt has no head.
                    let dir = abs(v) < 0.05 ? 0 : (v >= 0 ? 1 : -1)
                    let tilt = dir == 0 ? 0 : CurrentTilt.degrees(at: selected, events: store.currentEvents)
                    // The speed over "building flood", "max ebb" or "dying ebb", together no taller than the time.
                    let kind = CurrentTilt.kindAfterSpeed(v, at: selected, events: store.currentEvents)
                    // The arrow centered beside the two lines.
                    HStack(alignment: .center, spacing: 12) {
                        Image(uiImage: TabPreview.cachedArrow(direction: dir, color: color, size: 34, tilt: tilt,
                                                               length: CurrentTilt.length(speed: v, at: selected, events: store.currentEvents)))
                            .accessibilityHidden(true)
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(String(format: "%.1f kt", abs(v))).font(.system(size: 22, weight: .bold)).monospacedDigit()
                            Text(kind).font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(color)
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    /// Fixed knot scale over all loaded data, so the chart doesn't rescale while scrubbing.
    private var maxKt: Int { max(1, Int(ceil(store.current.map { abs($0.v) }.max() ?? 0))) }

    /// The AQI at a time, if the forecast covers it.
    private func airQuality(_ t: Date) -> Double? {
        guard let first = store.airQuality.first, let last = store.airQuality.last, t >= first.t, t <= last.t else { return nil }
        return Parsers.interp(store.airQuality, at: t)
    }

    private func tideFeet(_ selected: Date) -> Double? {
        guard let first = store.tide.first, let last = store.tide.last, selected >= first.t, selected <= last.t else { return nil }
        return Parsers.interp(store.tide, at: selected)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "EEEE, MMM d"; return f
    }()
    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter(); f.timeZone = sfTimeZone; f.locale = Locale(identifier: "en_US"); f.dateFormat = "h:mm a"; return f
    }()
}

/// One line of water quality under the water temperature chart: a colored dot per source. It
/// follows the scrubbed time: the city sample shown is the one in effect then, and "ago" counts from
/// that time.
struct WaterQualityRow: View {
    let store: DashboardStore
    let time: Date

    var body: some View {
        let city = QualityBand.sample(store.citySamples, at: time) ?? (store.citySamples.isEmpty ? store.citySample : nil)
        let surfrider = store.surfrider.flatMap { s in QualityBand.sample([CitySample(value: "", date: s.date ?? "", over: s.over)], at: time).map { _ in s } }
        // Green only while the city says the beach is safe.
        let passed = BeachStatus(status: store.cityStatus, date: store.cityStatusDate, at: time, now: AppClock.now()).safe ? Palette.green : Palette.primary
        HStack(spacing: 14) {
            item(color: city.map { $0.over ? Palette.red : passed } ?? Palette.secondary,
                 text: "SFPUC " + (city?.value ?? "—"), ago: city?.date)
            item(color: surfrider.map { _ in surfriderColor(passed) } ?? Palette.secondary,
                 text: "Surfrider " + (surfrider?.value.map { "\(Int($0.rounded()))" } ?? "—"), ago: surfrider?.date)
            Spacer()
        }
        .font(.system(size: 13))
    }

    private func surfriderColor(_ passed: Color) -> Color {
        guard let s = store.surfrider, s.value != nil, !s.stale else { return .gray }
        return s.over ? Palette.red : s.caution ? Palette.amber : passed
    }

    private func item(color: Color, text: String, ago: String?) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text).foregroundStyle(Palette.primary)
            if let ago = Parsers.sampledAgo(ago, now: time)?.replacingOccurrences(of: "Sampled ", with: "") {
                Text(ago).foregroundStyle(Palette.secondary)
            }
        }
    }
}
