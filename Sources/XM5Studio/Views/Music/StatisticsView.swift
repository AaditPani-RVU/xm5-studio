import Charts
import SwiftUI
import XM5Music

/// Two clearly separated sources: play counts the Music app keeps itself, and the opt-in
/// listening log XM5 Studio records locally.
struct StatisticsView: View {
    @Environment(MusicController.self) private var music

    var body: some View {
        MusicGate {
            ScrollView {
                VStack(spacing: 14) {
                    AppleStatsPanel()
                    LocalStatsPanel()
                }
            }
            .onAppear { if music.library.isEmpty && !music.libraryLoading { music.refreshLibrary() } }
        }
    }
}

private struct AppleStatsPanel: View {
    @Environment(MusicController.self) private var music

    var body: some View {
        let lib = music.library
        Panel(title: "From the Music app", annotation: "PLAY COUNTS KEPT BY MUSIC · NOT COLLECTED BY XM5 STUDIO") {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    StatTile(label: "Tracks in library", value: "\(lib.count)")
                    StatTile(label: "Total plays", value: "\(lib.reduce(0) { $0 + $1.playedCount })")
                    StatTile(label: "Est. listening (plays × length)", value: hours(LibraryAnalytics.estimatedListeningSeconds(lib)))
                    StatTile(label: "Favourites", value: "\(lib.filter(\.favorited).count)")
                    Spacer()
                    LibraryStatus()
                }
                HStack(alignment: .top, spacing: 14) {
                    RankList(title: "Most played tracks", rows: LibraryAnalytics.topTracks(lib).map { ("\($0.title) — \($0.displayArtist)", Double($0.playedCount)) }, unit: "plays")
                    RankList(title: "Most played artists", rows: LibraryAnalytics.topArtists(lib).map { ($0.0, Double($0.1)) }, unit: "plays")
                    RankList(title: "Most played albums", rows: LibraryAnalytics.topAlbums(lib).map { ($0.0, Double($0.1)) }, unit: "plays")
                }
                GenreBars(rows: LibraryAnalytics.genreDistribution(lib).map { ($0.0, Double($0.1)) }, unit: "plays")
            }
        }
    }
}

private struct LocalStatsPanel: View {
    @Environment(MusicController.self) private var music
    @ViewState private var confirmClear = false

    var body: some View {
        let _ = music.historyRevision
        let r = music.history.records
        Panel(title: "Collected by XM5 Studio", annotation: "OPT-IN · STORED ONLY ON THIS MAC") {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Toggle("Record my listening locally", isOn: Binding(get: { music.settings.historyEnabled }, set: { v in music.update { $0.historyEnabled = v } }))
                        .toggleStyle(.switch).controlSize(.small)
                    Text("Logs title, artist, album, genre and seconds listened for tracks played ≥ 30 s in Music. Never sent anywhere.")
                        .font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
                    Spacer()
                    Button("Clear history…") { confirmClear = true }.buttonStyle(HardwareButtonStyle(compact: true)).disabled(r.isEmpty)
                }
                if r.isEmpty {
                    Text(music.settings.historyEnabled ? "No sessions recorded yet. Play something in Music." : "Recording is off.")
                        .font(.system(size: 12)).foregroundStyle(Theme.textSecondary)
                } else {
                    HStack(spacing: 14) {
                        StatTile(label: "Sessions", value: "\(r.count)")
                        StatTile(label: "Listening time", value: hours(HistoryAnalytics.totalSeconds(r)))
                        Spacer()
                    }
                    Chart(HistoryAnalytics.dailySeconds(r), id: \.0) { d in
                        BarMark(x: .value("Day", d.0, unit: .day), y: .value("Minutes", d.1 / 60))
                            .foregroundStyle(LinearGradient(colors: [Theme.electric, Theme.cyan], startPoint: .bottom, endPoint: .top))
                            .cornerRadius(2)
                    }
                    .chartYAxisLabel("min")
                    .frame(height: 140)
                    HStack(alignment: .top, spacing: 14) {
                        RankList(title: "Top artists (time)", rows: HistoryAnalytics.top(r) { $0.artist }, unit: "min", scale: 1.0 / 60)
                        RankList(title: "Top tracks (time)", rows: HistoryAnalytics.top(r) { "\($0.title) — \($0.artist)" }, unit: "min", scale: 1.0 / 60)
                        RankList(title: "Genre share (time)", rows: HistoryAnalytics.genreShare(r).map { ($0.0.displayName, $0.1) }, unit: "min", scale: 1.0 / 60)
                    }
                }
            }
        }
        .confirmationDialog("Delete all listening history recorded by XM5 Studio?", isPresented: $confirmClear) {
            Button("Delete history", role: .destructive) { music.clearHistory() }
        } message: { Text("This can't be undone. Play counts kept by the Music app are not affected.") }
    }
}

private func hours(_ s: Double) -> String {
    s >= 3600 ? String(format: "%.1f h", s / 3600) : String(format: "%.0f min", s / 60)
}

private struct StatTile: View {
    var label: String
    var value: String
    var body: some View {
        LCDGlass(padding: EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12)) {
            VStack(alignment: .leading, spacing: 4) {
                InstrumentLabel(label, size: 7, color: Theme.textTertiary)
                Text(value).font(Theme.lcd(18, weight: .bold)).foregroundStyle(Theme.cyan).glow(Theme.cyan, radius: 3)
            }
        }
    }
}

private struct RankList: View {
    var title: String
    var rows: [(String, Double)]
    var unit: String
    var scale: Double = 1
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            InstrumentLabel(title, size: 8, color: Theme.ice)
            if rows.isEmpty { Text("—").foregroundStyle(Theme.textTertiary) }
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                HStack(spacing: 8) {
                    Text(String(format: "%02d", i + 1)).font(Theme.lcd(10, weight: .bold)).foregroundStyle(Theme.textTertiary)
                    Text(r.0).font(.system(size: 11.5)).foregroundStyle(Theme.white).lineLimit(1)
                    Spacer()
                    Text("\(Int((r.1 * scale).rounded())) \(unit)").font(Theme.lcd(10)).foregroundStyle(Theme.cyan)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }
}

private struct GenreBars: View {
    var rows: [(String, Double)]
    var unit: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            InstrumentLabel("Genre distribution", size: 8, color: Theme.ice)
            let maxV = rows.map(\.1).max() ?? 1
            ForEach(rows, id: \.0) { r in
                HStack(spacing: 8) {
                    Text(r.0).font(.system(size: 11)).foregroundStyle(Theme.textSecondary).frame(width: 140, alignment: .leading).lineLimit(1)
                    GeometryReader { g in
                        Capsule().fill(LinearGradient(colors: [Theme.electric, Theme.cyan], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, g.size.width * r.1 / maxV), height: 6).frame(maxHeight: .infinity)
                    }
                    .frame(height: 12)
                    Text("\(Int(r.1)) \(unit)").font(Theme.lcd(10)).foregroundStyle(Theme.cyan).frame(width: 80, alignment: .trailing)
                }
            }
        }
    }
}
