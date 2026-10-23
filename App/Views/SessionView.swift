import SwiftUI

/// RF-402: only what matters during a session — the scene, the time, and quiet controls.
struct SessionView: View {
    var gaugeNamespace: Namespace.ID

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var timerSize: CGFloat = 92

    @State private var controlsVisible = true
    @State private var lastTouch = Date()
    @State private var showEndSheet = false
    @State private var showMix = false
    @State private var showGaugeDetail = false

    /// How long the latest Focus credit takes to pour into the gauge during Break (RF-406).
    private let pourDuration: TimeInterval = 40

    var body: some View {
        if let session = model.session {
            TimelineView(.animation(minimumInterval: 1 / 60, paused: session.isPaused)) { _ in
                let now = model.now
                let moment = SceneMoment.make(session: session, now: now, reduceMotion: reduceMotion)
                content(session: session, now: now, moment: moment)
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: revealControls)
            .task(id: lastTouch) {
                try? await Task.sleep(for: .seconds(Motion.controlsIdle))
                guard !Task.isCancelled, model.session?.isPaused == false, !showEndSheet, !showMix else { return }
                withAnimation(Motion.standard) { controlsVisible = false }
            }
            .sheet(isPresented: $showEndSheet, onDismiss: revealControls) {
                EndSessionSheet(focusSoFar: Format.duration(session.focusSeconds + (session.kind == .focus ? session.elapsed(at: model.now) : 0))) {
                    showEndSheet = false
                } onEnd: {
                    showEndSheet = false
                    model.end()
                }
            }
            .sheet(isPresented: $showMix, onDismiss: revealControls) {
                MixSheet()
            }
        }
    }

    @ViewBuilder
    private func content(session: ActiveSession, now: Date, moment: SceneMoment) -> some View {
        let palette = moment.palette
        let text = palette.text
        let scrim = ScenePalette.scrim(for: text, on: palette.skyMid)
        let remaining = session.remaining(at: now)

        ZStack {
            SkyView(moment: moment).ignoresSafeArea()

            // Keeps the timer at WCAG AA contrast as the palette passes mid-tones (RF-403).
            RadialGradient(colors: [scrim.color.color.opacity(scrim.opacity), scrim.color.color.opacity(0)],
                           center: .center, startRadius: 0, endRadius: 280)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    gauge(session: session, now: now, tint: text)
                }
                .padding(.horizontal, 22)
                .padding(.top, 8)

                Spacer()

                VStack(spacing: 8) {
                    Text(session.isPaused ? "\(session.blockLabel) · Paused" : session.blockLabel)
                        .font(.subheadline.weight(.medium))
                        .textCase(.uppercase)
                        .tracking(4)
                        .contentTransition(.opacity)
                        .animation(Motion.standard, value: session.blockLabel)
                        .animation(Motion.standard, value: session.isPaused)

                    Text(Format.clock(remaining))
                        .font(Typography.timer(size: min(max(timerSize, 72), 124)))
                        .contentTransition(.numericText(countsDown: true))
                        .animation(Motion.quick, value: Int(remaining.rounded(.up)))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityLabel("\(Format.spoken(remaining)) remaining in \(session.blockLabel)")

                    Text(progressLine(session: session, now: now))
                        .font(.footnote.monospacedDigit())
                        .opacity(0.8)
                }
                .foregroundStyle(text.color)
                .accessibilityElement(children: .combine)

                Spacer()

                controls(session: session, tint: palette.groundText)
                    .opacity(controlsVisible ? 1 : 0)
                    .allowsHitTesting(controlsVisible)
                    .padding(.bottom, 28)

                credit(session: session)
                    .foregroundStyle(palette.groundText.color.opacity(0.7))
                    .padding(.bottom, 10)
            }
            .padding(.horizontal, 20)

            RainView(amount: moment.rain, time: moment.rainTime, reduceMotion: reduceMotion)
                .ignoresSafeArea()
        }
        .preferredColorScheme(palette.skyTop.luminance > 0.35 ? .light : .dark)
    }

    // MARK: Pieces

    private func progressLine(session: ActiveSession, now: Date) -> String {
        if let total = session.plan.totalLoops, let left = session.sessionRemaining(at: now) {
            return "Loop \(session.loop) of \(total) · \(Format.duration(left)) left"
        }
        let focused = session.focusSeconds + (session.kind == .focus ? session.elapsed(at: now) : 0)
        return "Loop \(session.loop) · \(Format.duration(focused)) focused"
    }

    private func gauge(session: ActiveSession, now: Date, tint: RGB) -> some View {
        let focus = session.gaugeFocusSeconds(at: now, pourDuration: pourDuration)
        let scale = GaugeScale(focusSeconds: focus, plannedFocus: session.plan.plannedFocusSeconds)
        return ZStack(alignment: .topTrailing) {
            RainGauge(level: scale.level, ticks: scale.ticks, tint: tint)
                .frame(width: 34, height: 84)
                .matchedGeometryEffect(id: "gauge", in: gaugeNamespace)
                .onTapGesture {
                    withAnimation(Motion.standard) { showGaugeDetail.toggle() }
                    revealControls()
                }
                .accessibilityElement()
                .accessibilityLabel("Rain gauge")
                .accessibilityValue("\(Format.duration(focus)) focused, \(session.loopsCompleted) loops completed")
                .accessibilityAddTraits(.isButton)

            if showGaugeDetail {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(Format.duration(focus) + " focused")
                    Text("\(session.loopsCompleted) \(session.loopsCompleted == 1 ? "loop" : "loops") completed")
                        .opacity(0.75)
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(tint.color)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .offset(x: -44, y: 4)
                .transition(.opacity)
                .task {
                    try? await Task.sleep(for: .seconds(3))
                    withAnimation(Motion.standard) { showGaugeDetail = false }
                }
            }
        }
    }

    private func controls(session: ActiveSession, tint: RGB) -> some View {
        HStack(spacing: 22) {
            Button {
                showMix = true
            } label: {
                Image(systemName: "slider.horizontal.3")
            }
            .buttonStyle(GlassCircleButtonStyle(tint: tint, size: 52))
            .accessibilityLabel("Sound mix")

            Button {
                Haptics.selection()
                model.togglePause()
                revealControls()
            } label: {
                Image(systemName: session.isPaused ? "play.fill" : "pause.fill")
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(GlassCircleButtonStyle(tint: tint, size: 72))
            .accessibilityLabel(session.isPaused ? "Resume" : "Pause")

            Button {
                Haptics.selection()
                model.skip()
                revealControls()
            } label: {
                Image(systemName: "forward.end")
            }
            .buttonStyle(GlassCircleButtonStyle(tint: tint, size: 52))
            .accessibilityLabel(session.kind == .focus ? "Skip to break" : "Skip to focus")

            Button {
                showEndSheet = true
            } label: {
                Image(systemName: "stop")
            }
            .buttonStyle(GlassCircleButtonStyle(tint: tint, size: 52))
            .accessibilityLabel("End session")
        }
    }

    /// RF-402: small credit that stays visible when controls fade.
    private func credit(session: ActiveSession) -> some View {
        let line = session.kind == .focus ? (model.currentTrack?.credit ?? " ") : "Rain · Break"
        return Text(line)
            .font(.caption)
            .lineLimit(1)
            .id(line)
            .transition(.opacity)
            .animation(Motion.standard, value: line)
            .accessibilityLabel(session.kind == .focus ? "Now playing \(line)" : "Rain")
    }

    private func revealControls() {
        withAnimation(Motion.standard) { controlsVisible = true }
        lastTouch = Date()
    }
}

/// RF-408: the End confirmation is a calm sheet, not a system alert.
struct EndSessionSheet: View {
    var focusSoFar: String
    var onKeepGoing: () -> Void
    var onEnd: () -> Void

    var body: some View {
        VStack(spacing: 14) {
            Text("End this session?")
                .font(.title3.weight(.semibold))
                .padding(.top, 8)
            Text("\(focusSoFar) of focus will be saved to your totals.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 12) {
                Button("Keep going", action: onKeepGoing)
                    .buttonStyle(SecondaryButtonStyle(tint: Palette.cloud))
                Button("End session", action: onEnd)
                    .buttonStyle(PrimaryButtonStyle(fill: Palette.cloud, text: Palette.deepNight))
            }
            .padding(.top, 10)
        }
        .foregroundStyle(Palette.cloud.color)
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .presentationDetents([.height(250)])
        .presentationBackground(Palette.deepNight.color.opacity(0.92))
        .presentationCornerRadius(32)
        .environment(\.colorScheme, .dark)
    }
}

/// RF-205 / RF-207: music and rain balance plus the bell, adjustable mid-session.
struct MixSheet: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var settings = model.settings
        VStack(alignment: .leading, spacing: 22) {
            Text("Sound")
                .font(.title3.weight(.semibold))
                .padding(.top, 8)
            VolumeRow(title: "Music", symbol: "music.note", value: Binding(
                get: { settings.musicVolume }, set: { model.setMusicVolume($0) }))
            VolumeRow(title: "Rain", symbol: "cloud.rain", value: Binding(
                get: { settings.rainVolume }, set: { model.setRainVolume($0) }))
            Toggle("Bell when Focus ends", isOn: $settings.bellEnabled)
                .tint(Palette.rainBlue.color)
                .onChange(of: settings.bellEnabled) { model.settingsDidChange() }
        }
        .foregroundStyle(Palette.cloud.color)
        .padding(24)
        .presentationDetents([.height(300)])
        .presentationBackground(Palette.deepNight.color.opacity(0.92))
        .presentationCornerRadius(32)
        .environment(\.colorScheme, .dark)
    }
}

struct VolumeRow: View {
    var title: String
    var symbol: String
    @Binding var value: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.medium))
            Slider(value: $value, in: 0...1)
                .tint(Palette.mist.color)
                .accessibilityLabel("\(title) volume")
        }
    }
}
