import SwiftUI
import UniformTypeIdentifiers

// Als Bild teilen: Workout- und Tageskarte, gerendert mit ImageRenderer direkt
// auf dem Gerät. Nichts verlässt die App, bis man im System-Share-Sheet selbst
// ein Ziel wählt (Instagram, Nachrichten, „Bild sichern“ …). Zwei Formen:
// volle Story-Karte (1080 × 1920 px, dunkler Hintergrund) und Sticker
// (transparentes PNG, das man in Instagram über ein eigenes Foto legt).

// MARK: - Daten

enum ShareSubject: Hashable {
    case day
    case workout(id: String)
}

enum ShareCardStyle: Hashable {
    case card
    case sticker
}

/// Werte für die Workout-Karte. Die Karten bekommen reine Werte statt des
/// AppModels, damit ImageRenderer sie ohne Environment rendern kann.
struct WorkoutShareData {
    let name: String
    let dayKey: String
    let start: Date
    let end: Date
    let strain: Double?
    let avgHR: Double?
    let peakHR: Double?
    let calories: Double?
    /// Minuten je Intensitätszone, nil ohne Intraday-Puls im Workout-Fenster.
    let zoneMinutes: [Double]?

    var durationMinutes: Double {
        max(0, end.timeIntervalSince(start) / 60)
    }
}

struct DayShareData {
    struct WorkoutLine {
        let name: String
        let minutes: Double
        let strain: Double?
    }

    let dayKey: String
    let recovery: Int?
    let recoveryZone: RecoveryZone?
    let strain: Double?
    let strainTarget: Double?
    let sleepPerformance: Double?
    let sleptMinutes: Double?
    let hrv: Double?
    let restingHR: Double?
    let steps: Int?
    let workouts: [WorkoutLine]
}

extension AppModel {
    func workoutShareData(dayKey: String, workoutID: String) -> WorkoutShareData? {
        guard let record = record(for: dayKey),
              let workout = record.workouts.first(where: { $0.id == workoutID }) else { return nil }
        // Gleiche Regel wie StrainEngine.workoutStrain: ab 3 Samples im
        // Workout-Fenster zählt der Intraday-Puls.
        let slice = record.hrSamples.filter { $0.t >= workout.start && $0.t <= workout.end }
        let acc = slice.count >= 3
            ? StrainEngine.accumulate(samples: slice, restingHR: record.restingHR ?? 62, maxHR: strainConfig.maxHR)
            : nil
        return WorkoutShareData(
            name: workout.name,
            dayKey: dayKey,
            start: workout.start,
            end: workout.end,
            strain: workout.strain,
            avgHR: workout.averageHR ?? acc?.avgHR,
            peakHR: acc?.peakHR,
            calories: workout.calories,
            zoneMinutes: acc?.zones
        )
    }

    func dayShareData(dayKey: String) -> DayShareData {
        let record = self.record(for: dayKey)
        let rec = self.recovery(for: dayKey)
        let sleepResult = self.sleep(for: dayKey).flatMap { $0.hasData ? $0 : nil }
        return DayShareData(
            dayKey: dayKey,
            recovery: rec?.score,
            recoveryZone: rec?.zone,
            strain: self.strain(for: dayKey)?.strain,
            strainTarget: rec.map { StrainEngine.targetStrain(forRecovery: $0.score) },
            sleepPerformance: sleepResult?.performance,
            sleptMinutes: sleepResult?.sleptMinutes,
            hrv: record?.hrvRmssd,
            restingHR: record?.restingHR,
            steps: record?.steps,
            workouts: (record?.workouts ?? []).map {
                DayShareData.WorkoutLine(name: $0.name, minutes: $0.durationMinutes, strain: $0.strain)
            }
        )
    }
}

// MARK: - Karten

/// Kartentexte folgen der App-Sprache (die Karten haben kein AppModel).
private func shareLoc(_ de: String, _ en: String) -> String {
    Fmt.language == .de ? de : en
}

/// Minuten → "45 min" bzw. "1:15 h".
private func shareDuration(_ minutes: Double) -> String {
    let m = Int(minutes.rounded())
    if m < 60 { return "\(m) min" }
    return "\(Fmt.hm(minutes)) h"
}

private struct PulseMark: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.green)
            Text("PULSE")
                .font(.system(size: 14, weight: .heavy, design: .rounded))
                .kerning(3)
                .foregroundStyle(Theme.textPrimary)
        }
    }
}

/// Nebentexte: auf der dunklen Karte grau, auf einem Foto (Sticker) weiß.
private func shareSecondary(_ style: ShareCardStyle) -> Color {
    style == .sticker ? Color.white.opacity(0.9) : Theme.textSecondary
}

private struct ShareStat: View {
    let value: String
    let label: String
    let style: ShareCardStyle

    var body: some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 22, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .kerning(1)
                .foregroundStyle(shareSecondary(style))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
    }
}

/// Gemeinsamer Rahmen. Karte: 360 × 640 pt (bei Skalierung 3 genau
/// 1080 × 1920 px) mit Hintergrund, Pulse-Zeichen und Datum. Sticker: nur der
/// Inhalt plus Zeichen, ohne Hintergrund, mit Schatten für helle Fotos.
private struct ShareCardFrame<Content: View>: View {
    let style: ShareCardStyle
    let dayKey: String
    @ViewBuilder var content: Content

    var body: some View {
        switch style {
        case .card:
            VStack(spacing: 0) {
                HStack {
                    PulseMark()
                    Spacer()
                    Text(Fmt.dayLong(dayKey))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 16)
                content
                Spacer(minLength: 16)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 40)
            .frame(width: 360, height: 640)
            .background {
                ZStack {
                    Theme.bg
                    RadialGradient(
                        colors: [Theme.strainBlue.opacity(0.22), .clear],
                        center: .top,
                        startRadius: 0,
                        endRadius: 440
                    )
                }
            }
        case .sticker:
            VStack(spacing: 16) {
                content
                PulseMark()
            }
            .padding(20)
            .frame(width: 360)
            .shadow(color: .black.opacity(0.45), radius: 8, y: 2)
        }
    }
}

struct WorkoutShareCard: View {
    let data: WorkoutShareData
    let style: ShareCardStyle

    var body: some View {
        ShareCardFrame(style: style, dayKey: data.dayKey) {
            VStack(spacing: 24) {
                VStack(spacing: 6) {
                    Text(data.name)
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text("\(Fmt.clock(data.start))–\(Fmt.clock(data.end))")
                        .font(.system(size: 14, weight: .medium, design: .rounded))
                        .foregroundStyle(shareSecondary(style))
                }

                if let strain = data.strain {
                    ArcGauge(fraction: strain / 21, color: Theme.strainBlue, lineWidth: 18) {
                        VStack(spacing: 0) {
                            Text(String(format: "%.1f", strain))
                                .font(.system(size: 58, weight: .bold, design: .rounded))
                                .foregroundStyle(Theme.textPrimary)
                            Text("STRAIN")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .kerning(2)
                                .foregroundStyle(style == .sticker ? Color.white : Theme.strainBlue)
                        }
                    }
                    .frame(width: 210, height: 210)
                }

                HStack(spacing: 8) {
                    ShareStat(value: shareDuration(data.durationMinutes), label: shareLoc("Dauer", "Duration"), style: style)
                    if let avg = data.avgHR {
                        ShareStat(value: "\(Int(avg.rounded()))", label: shareLoc("Ø Puls", "Avg HR"), style: style)
                    }
                    if let peak = data.peakHR {
                        ShareStat(value: "\(Int(peak.rounded()))", label: shareLoc("Max. Puls", "Max HR"), style: style)
                    }
                    if let kcal = data.calories, kcal > 0 {
                        ShareStat(value: "\(Int(kcal.rounded()))", label: "kcal", style: style)
                    }
                }

                // Die Zonenbalken haben dunkle Spuren, auf einem Foto (Sticker) stören sie.
                if style == .card, let zones = data.zoneMinutes, zones.reduce(0, +) >= 1 {
                    ZoneBarsView(zoneMinutes: zones)
                }
            }
        }
    }
}

struct DayShareCard: View {
    let data: DayShareData
    let style: ShareCardStyle

    var body: some View {
        ShareCardFrame(style: style, dayKey: data.dayKey) {
            VStack(spacing: 28) {
                if style == .sticker {
                    Text(Fmt.dayLong(data.dayKey))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                }

                HStack(alignment: .top, spacing: 12) {
                    gaugeColumn("Recovery") {
                        if let recovery = data.recovery {
                            RingGauge(
                                progress: Double(recovery) / 100,
                                color: data.recoveryZone.map { Theme.recoveryColor(zone: $0) } ?? Theme.textSecondary,
                                lineWidth: 10
                            ) {
                                gaugeValue("\(recovery)%")
                            }
                        } else {
                            emptyGauge
                        }
                    }
                    gaugeColumn("Strain") {
                        if let strain = data.strain {
                            ArcGauge(
                                fraction: strain / 21,
                                color: Theme.strainBlue,
                                lineWidth: 10,
                                marker: data.strainTarget.map { $0 / 21 }
                            ) {
                                gaugeValue(String(format: "%.1f", strain))
                            }
                        } else {
                            emptyGauge
                        }
                    }
                    gaugeColumn(shareLoc("Schlaf", "Sleep")) {
                        if let performance = data.sleepPerformance {
                            RingGauge(
                                progress: performance / 100,
                                color: Theme.sleepPurple,
                                lineWidth: 10
                            ) {
                                gaugeValue("\(Int(performance.rounded()))%")
                            }
                        } else {
                            emptyGauge
                        }
                    }
                }

                if style == .card {
                    statsRow
                    if !data.workouts.isEmpty {
                        workoutsList
                    }
                }
            }
        }
    }

    private func gaugeColumn<G: View>(_ label: String, @ViewBuilder gauge: () -> G) -> some View {
        VStack(spacing: 10) {
            gauge()
                .frame(width: 96, height: 96)
            Text(label.uppercased())
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .kerning(1.2)
                .foregroundStyle(shareSecondary(style))
        }
        .frame(maxWidth: .infinity)
    }

    /// Ohne Wert nur die leere Spur: RingGauge zeigt sonst einen Punkt-Stummel.
    private var emptyGauge: some View {
        ZStack {
            Circle()
                .stroke(Theme.textSecondary.opacity(0.14), lineWidth: 10)
            gaugeValue("–")
        }
        .padding(5)
    }

    private func gaugeValue(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 24, weight: .bold, design: .rounded))
            .foregroundStyle(Theme.textPrimary)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }

    @ViewBuilder
    private var statsRow: some View {
        let stats: [(String, String)] = [
            data.sleptMinutes.map { (Fmt.hm($0), shareLoc("Schlaf", "Slept")) },
            data.hrv.map { ("\(Int($0.rounded()))", "HRV ms") },
            data.restingHR.map { ("\(Int($0.rounded()))", shareLoc("Ruhepuls", "Resting HR")) },
            data.steps.map { ("\($0)", shareLoc("Schritte", "Steps")) },
        ].compactMap { $0 }
        if !stats.isEmpty {
            HStack(spacing: 8) {
                ForEach(Array(stats.enumerated()), id: \.offset) { _, stat in
                    ShareStat(value: stat.0, label: stat.1, style: style)
                }
            }
        }
    }

    private var workoutsList: some View {
        VStack(spacing: 10) {
            ForEach(Array(data.workouts.prefix(3).enumerated()), id: \.offset) { _, workout in
                HStack(spacing: 10) {
                    Image(systemName: "figure.run")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.strainBlue)
                        .frame(width: 22)
                    Text(workout.name)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(shareDuration(workout.minutes))
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                    if let strain = workout.strain {
                        Text(String(format: "%.1f", strain))
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundStyle(Theme.strainBlue)
                            .frame(width: 38, alignment: .trailing)
                    }
                }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
    }
}

// MARK: - Rendern

/// PNG für das Share-Sheet. Eigener Typ statt `Image`, damit garantiert PNG
/// mit Transparenz exportiert wird (wichtig für den Sticker).
struct SharePNG: Transferable {
    let data: Data
    let fileName: String

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { $0.data }
            .suggestedFileName { $0.fileName }
    }
}

struct RenderedShare {
    let image: UIImage
    let png: SharePNG
}

enum ShareRenderer {
    /// Rendert mit Faktor 3: aus der 360 × 640-pt-Karte werden 1080 × 1920 px.
    @MainActor
    static func render<V: View>(_ view: V, fileName: String) -> RenderedShare? {
        let renderer = ImageRenderer(content: view
            .environment(\.colorScheme, .dark)
            .environment(\.dynamicTypeSize, .large))
        renderer.scale = 3
        renderer.isOpaque = false
        guard let image = renderer.uiImage, let data = image.pngData() else { return nil }
        return RenderedShare(image: image, png: SharePNG(data: data, fileName: fileName))
    }
}

// MARK: - Sheet

/// Vorschau + Teilen. Startet mit der Tageskarte oder, wenn übergeben, mit
/// einem Workout des Tages; Motiv und Form lassen sich im Sheet wechseln.
struct ShareCardSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let dayKey: String
    @State private var subject: ShareSubject
    @State private var style: ShareCardStyle = .card
    @State private var rendered: RenderedShare?

    init(dayKey: String, workoutID: String? = nil) {
        self.dayKey = dayKey
        _subject = State(initialValue: workoutID.map { .workout(id: $0) } ?? .day)
    }

    private struct RenderKey: Equatable {
        let subject: ShareSubject
        let style: ShareCardStyle
    }

    private var workouts: [Workout] {
        model.record(for: dayKey)?.workouts ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    preview
                }
                .listRowBackground(Color.clear)

                Section {
                    if !workouts.isEmpty {
                        Picker(model.loc("Motiv", "Subject"), selection: $subject) {
                            Text(model.loc("Tagesbilanz", "Day summary")).tag(ShareSubject.day)
                            ForEach(workouts, id: \.id) { workout in
                                Text("\(workout.name) · \(Fmt.clock(workout.start))")
                                    .tag(ShareSubject.workout(id: workout.id))
                            }
                        }
                    }
                    Picker(model.loc("Form", "Format"), selection: $style) {
                        Text(model.loc("Karte", "Card")).tag(ShareCardStyle.card)
                        Text("Sticker").tag(ShareCardStyle.sticker)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(style == .card
                         ? model.loc("1080 × 1920 px, passend für eine Instagram-Story. Im Teilen-Menü stehen Instagram, Nachrichten oder „Bild sichern“.",
                                     "1080 × 1920 px, sized for an Instagram Story. The share menu lists Instagram, Messages or Save Image.")
                         : model.loc("Transparentes PNG. Im Teilen-Menü „Kopieren“ wählen und in der Instagram-Story einfügen, dann liegt es über deinem eigenen Foto.",
                                     "Transparent PNG. Choose Copy in the share menu and paste it into your Instagram Story to place it on your own photo."))
                }

                Section {
                    if let rendered {
                        ShareLink(
                            item: rendered.png,
                            preview: SharePreview(shareTitle, image: Image(uiImage: rendered.image))
                        ) {
                            Label(model.loc("Teilen", "Share"), systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(model.loc("Als Bild teilen", "Share as image"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(model.loc("Fertig", "Done")) { dismiss() }
                }
            }
            .task(id: RenderKey(subject: subject, style: style)) {
                render()
            }
        }
        .preferredColorScheme(.dark)
    }

    @ViewBuilder
    private var preview: some View {
        if let rendered {
            Image(uiImage: rendered.image)
                .resizable()
                .scaledToFit()
                .background {
                    if style == .sticker {
                        CheckerboardView()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: style == .card ? 18 : 8, style: .continuous))
                .frame(maxWidth: .infinity, maxHeight: 440)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 200)
        }
    }

    private var shareTitle: String {
        switch subject {
        case .day:
            return "Pulse · \(Fmt.dayLong(dayKey))"
        case .workout(let id):
            return workouts.first(where: { $0.id == id }).map { "Pulse · \($0.name)" } ?? "Pulse"
        }
    }

    private func render() {
        let suffix = style == .sticker ? "-Sticker" : ""
        switch subject {
        case .day:
            rendered = ShareRenderer.render(
                DayShareCard(data: model.dayShareData(dayKey: dayKey), style: style),
                fileName: "Pulse-\(dayKey)\(suffix).png"
            )
        case .workout(let id):
            guard let data = model.workoutShareData(dayKey: dayKey, workoutID: id) else {
                rendered = nil
                return
            }
            rendered = ShareRenderer.render(
                WorkoutShareCard(data: data, style: style),
                fileName: "Pulse-Workout-\(dayKey)\(suffix).png"
            )
        }
    }
}

/// Schachbrett hinter der Sticker-Vorschau, damit Transparenz sichtbar ist.
private struct CheckerboardView: View {
    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 10
            for row in 0..<Int(ceil(size.height / tile)) {
                for column in 0..<Int(ceil(size.width / tile)) where (row + column).isMultiple(of: 2) {
                    let rect = CGRect(x: CGFloat(column) * tile, y: CGFloat(row) * tile, width: tile, height: tile)
                    context.fill(Path(rect), with: .color(Color.white.opacity(0.08)))
                }
            }
        }
        .background(Color(hex: 0x3A4450))
    }
}
