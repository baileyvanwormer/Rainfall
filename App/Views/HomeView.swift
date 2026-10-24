import SwiftUI

/// RF-401: interval, length, genre, and one Start button on one calm screen.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var showSettings = false
    @Namespace private var selection

    private let ink = Palette.deepNight

    var body: some View {
        @Bindable var settings = model.settings

        ZStack(alignment: .bottom) {
            SkyView(moment: .home).ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 30) {
                    header
                    section("Interval") {
                        HStack(spacing: 10) {
                            ForEach(IntervalPreset.all) { preset in
                                presetChip(preset, selected: settings.preset == preset) {
                                    settings.preset = preset
                                }
                            }
                        }
                    }
                    section("Session length") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(SessionLength.all) { length in
                                    lengthChip(length, selected: settings.length == length) {
                                        settings.length = length
                                    }
                                }
                            }
                            .padding(.horizontal, 20)
                        }
                        .padding(.horizontal, -20)
                    }
                    section("Music") {
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                            ForEach(Genre.allCases) { genre in
                                genreCard(genre, selected: settings.genre == genre) {
                                    settings.genre = genre
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 170)
            }
            .scrollIndicators(.hidden)

            startBar
        }
        .foregroundStyle(ink.color)
        .sheet(isPresented: $showSettings) {
            SettingsView()
        }
        .task { await model.refreshCatalog() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Rainfall")
                    .font(.system(.largeTitle, design: .rounded).weight(.light))
                // RF-1204: re-checked every minute so a new time period crossfades in.
                TimelineView(.everyMinute) { context in
                    let greeting = Greeting.home(at: context.date, name: model.profile.name)
                    Text(greeting)
                        .font(.subheadline)
                        .foregroundStyle(ink.color.opacity(0.65))
                        .contentTransition(.opacity)
                        .animation(Motion.standard, value: greeting)
                }
            }
            Spacer()
            Button {
                showSettings = true
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.title2.weight(.light))
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Profile and settings")
        }
        .padding(.top, 8)
    }

    private var startBar: some View {
        VStack(spacing: 12) {
            TimelineView(.everyMinute) { context in
                Text(model.setupSummary(at: context.date))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(ink.color.opacity(0.75))
                    .contentTransition(.numericText())
                    .animation(Motion.quick, value: model.setupSummary(at: context.date))
            }
            Button {
                model.startSession()
            } label: {
                Label("Start focus", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(PrimaryButtonStyle())
        }
        .padding(.horizontal, 20)
        .padding(.top, 28)
        .padding(.bottom, 12)
        .background(
            LinearGradient(colors: [Palette.cloud.color.opacity(0), Palette.cloud.color.opacity(0.85), Palette.cloud.color],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        )
    }

    // MARK: Pieces

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(1.6)
                .foregroundStyle(ink.color.opacity(0.55))
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    private func chipBackground(selected: Bool, id: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Palette.cloud.color.opacity(0.6))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(ink.color.opacity(0.08)))
            if selected {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(ink.color)
                    .matchedGeometryEffect(id: id, in: selection)
            }
        }
    }

    private func select(_ action: @escaping () -> Void) {
        Haptics.selection()
        withAnimation(Motion.spring, action)
    }

    private func presetChip(_ preset: IntervalPreset, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { select(action) } label: {
            VStack(spacing: 2) {
                Text(preset.label)
                    .font(.system(.title3, design: .rounded).weight(.medium).monospacedDigit())
                Text("focus / break")
                    .font(.caption2)
                    .opacity(0.7)
            }
            .foregroundStyle(selected ? Palette.cloud.color : ink.color)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(chipBackground(selected: selected, id: "preset"))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(preset.focusMinutes) minutes focus, \(preset.breakMinutes) minutes break")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func lengthChip(_ length: SessionLength, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { select(action) } label: {
            Text(length.label)
                .font(.subheadline.weight(.medium).monospacedDigit())
                .foregroundStyle(selected ? Palette.cloud.color : ink.color)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(chipBackground(selected: selected, id: "length"))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func genreCard(_ genre: Genre, selected: Bool, action: @escaping () -> Void) -> some View {
        Button { select(action) } label: {
            HStack(spacing: 12) {
                Image(systemName: genre.symbol)
                    .font(.title3.weight(.light))
                    .frame(width: 28)
                Text(genre.displayName)
                    .font(.subheadline.weight(.medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(selected ? Palette.cloud.color : ink.color)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(chipBackground(selected: selected, id: "genre"))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
