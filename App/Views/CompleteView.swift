import SwiftUI

/// RF-407: a calm summary where the rain gauge fills to the focus time studied.
struct CompleteView: View {
    var gaugeNamespace: Namespace.ID

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var fill: Double = 0
    @State private var rain: Double = 1
    @State private var shareImage: Image?
    @State private var startedAt = Date()

    private let palette = ScenePalette.day(0.86)

    var body: some View {
        if let session = model.session {
            let scale = GaugeScale(focusSeconds: session.focusSeconds,
                                   plannedFocus: session.plan.plannedFocusSeconds)
            ZStack {
                SkyView(moment: SceneMoment(palette: palette, arc: 0.9, celestialOpacity: 0,
                                            starOpacity: 0.7, rain: 0, rainTime: 0))
                    .ignoresSafeArea()

                VStack(spacing: 0) {
                    HStack {
                        Spacer()
                        if let shareImage {
                            ShareLink(item: shareImage, preview: SharePreview("My Rainfall", image: shareImage)) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.title3.weight(.light))
                                    .frame(width: 44, height: 44)
                            }
                            .accessibilityLabel("Share rain gauge")
                            .transition(.opacity)
                        }
                    }
                    .frame(height: 44)

                    Text(Greeting.complete(name: model.profile.name))
                        .font(.title2.weight(.light))
                        .padding(.top, 4)

                    ZStack {
                        RainGauge(level: scale.level * fill, ticks: scale.ticks, tickLabels: scale.labels,
                                  tint: Palette.cloud, lineWidth: 1.6)
                            .frame(width: 118, height: 280)
                            .matchedGeometryEffect(id: "gauge", in: gaugeNamespace)
                        // Rain pours into the gauge as it fills.
                        TimelineView(.animation(paused: rain < 0.01)) { context in
                            RainView(amount: rain * 0.9, time: context.date.timeIntervalSince(startedAt),
                                     reduceMotion: reduceMotion, dropCount: 70)
                        }
                        .frame(width: 220, height: 300)
                        .mask(LinearGradient(colors: [.clear, .black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    }
                    .padding(.vertical, 28)
                    .accessibilityElement()
                    .accessibilityLabel("Rain gauge")
                    .accessibilityValue("\(Format.duration(session.focusSeconds)) of focus")

                    Text(Format.duration(session.focusSeconds))
                        .font(.system(size: 44, weight: .light, design: .rounded).monospacedDigit())
                    Text(detailLine(session))
                        .font(.subheadline)
                        .opacity(0.8)
                        .padding(.top, 4)
                    Text(model.profile.summary)
                        .font(.footnote.monospacedDigit())
                        .opacity(0.65)
                        .padding(.top, 14)

                    Spacer()

                    VStack(spacing: 10) {
                        Button("Start another session") { model.startAnother() }
                            .buttonStyle(PrimaryButtonStyle(fill: Palette.cloud, text: Palette.deepNight))
                        Button("Done") { model.finish() }
                            .buttonStyle(SecondaryButtonStyle(tint: Palette.cloud))
                    }
                }
                .foregroundStyle(Palette.cloud.color)
                .padding(.horizontal, 24)
                .padding(.bottom, 16)
            }
            .preferredColorScheme(.dark)
            .onAppear {
                startedAt = Date()
                withAnimation(reduceMotion ? Motion.standard : Motion.gaugeFill) { fill = 1 }
                withAnimation(.easeInOut(duration: 2.4).delay(2.4)) { rain = 0 }
            }
            .task {
                try? await Task.sleep(for: .seconds(0.5))
                renderShareImage(session: session, scale: scale)
            }
        }
    }

    private func detailLine(_ session: ActiveSession) -> String {
        let loops = session.loopsCompleted
        let loopText = "\(loops) \(loops == 1 ? "loop" : "loops")"
        let how = session.ending == .endedEarly ? "ended early" : "complete"
        return "\(loopText) · \(session.plan.preset.label) · \(how)"
    }

    /// RF-407: the completed gauge can be saved or shared as an image.
    private func renderShareImage(session: ActiveSession, scale: GaugeScale) {
        let card = ShareCard(focus: Format.duration(session.focusSeconds),
                             detail: detailLine(session), scale: scale, palette: palette)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 3
        if let image = renderer.uiImage {
            withAnimation(Motion.standard) { shareImage = Image(uiImage: image) }
        }
    }
}

private struct ShareCard: View {
    var focus: String
    var detail: String
    var scale: GaugeScale
    var palette: ScenePalette

    var body: some View {
        VStack(spacing: 18) {
            Text("Rainfall")
                .font(.system(.headline, design: .rounded).weight(.light))
                .tracking(3)
            RainGauge(level: scale.level, ticks: scale.ticks, tickLabels: scale.labels, tint: Palette.cloud, lineWidth: 1.6)
                .frame(width: 100, height: 230)
            Text(focus)
                .font(.system(size: 36, weight: .light, design: .rounded))
            Text(detail)
                .font(.subheadline)
                .opacity(0.8)
        }
        .foregroundStyle(Palette.cloud.color)
        .padding(40)
        .frame(width: 360, height: 520)
        .background(LinearGradient(colors: [palette.skyTop.color, palette.skyBottom.color], startPoint: .top, endPoint: .bottom))
    }
}
