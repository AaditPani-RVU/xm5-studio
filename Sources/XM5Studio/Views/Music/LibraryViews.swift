import SwiftUI
import XM5Core
import XM5Music

enum LibraryTab: String, CaseIterable { case recentPlayed, recentAdded, albums, artists, favourites, search
    var title: String {
        switch self {
        case .recentPlayed: "Recently played"
        case .recentAdded: "Recently added"
        case .albums: "Albums"
        case .artists: "Artists"
        case .favourites: "Favourites"
        case .search: "Search"
        }
    }
}

struct LibraryView: View {
    @Environment(MusicController.self) private var music
    @ViewState private var tab: LibraryTab = .recentPlayed
    @ViewState private var query = ""
    @ViewState private var selectedAlbum: AlbumSummary?
    @ViewState private var selectedArtist: String?

    var body: some View {
        MusicGate {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    SegmentedSwitch(selection: $tab, options: LibraryTab.allCases.map { ($0, $0.title) })
                    Spacer()
                    LibraryStatus()
                }
                Panel(title: tab.title, annotation: annotation) {
                    content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
            .onAppear { if music.library.isEmpty && !music.libraryLoading { music.refreshLibrary() } }
        }
    }

    private var annotation: String {
        "\(music.library.count) TRACKS IN YOUR LOCAL MUSIC LIBRARY"
    }

    @ViewBuilder private var content: some View {
        let lib = music.library
        switch tab {
        case .recentPlayed: TrackTable(tracks: LibraryAnalytics.recentlyPlayed(lib), detail: .played)
        case .recentAdded:
            VStack(alignment: .leading, spacing: 10) {
                AlbumStrip(albums: LibraryAnalytics.recentlyAddedAlbums(lib)) { selectedAlbum = $0; tab = .albums }
                TrackTable(tracks: LibraryAnalytics.recentlyAdded(lib), detail: .added)
            }
        case .albums:
            HSplitList(left: {
                List(LibraryAnalytics.albums(lib), selection: Binding(get: { selectedAlbum?.id }, set: { id in selectedAlbum = LibraryAnalytics.albums(lib).first { $0.id == id } })) { a in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.album).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Text("\(a.artist)\(a.year > 0 ? " · \(a.year)" : "") · \(a.trackCount) tracks").font(.system(size: 10)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    .tag(a.id)
                }
            }, right: {
                if let a = selectedAlbum {
                    TrackTable(tracks: lib.filter { $0.album == a.album && $0.displayArtist == a.artist }, detail: .album)
                } else { Placeholder(text: "Select an album") }
            })
        case .artists:
            HSplitList(left: {
                List(LibraryAnalytics.artists(lib), selection: $selectedArtist) { a in
                    HStack {
                        Text(a.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        Spacer()
                        Text("\(a.trackCount)").font(Theme.lcd(10)).foregroundStyle(Theme.textTertiary)
                    }
                    .tag(a.name)
                }
            }, right: {
                if let n = selectedArtist {
                    TrackTable(tracks: lib.filter { ($0.displayArtist.isEmpty ? "Unknown Artist" : $0.displayArtist) == n }, detail: .album)
                } else { Placeholder(text: "Select an artist") }
            })
        case .favourites: TrackTable(tracks: LibraryAnalytics.favourites(lib), detail: .album)
        case .search:
            VStack(alignment: .leading, spacing: 10) {
                TextField("Search title, artist, album or genre", text: $query).textFieldStyle(.roundedBorder)
                TrackTable(tracks: LibraryAnalytics.search(lib, query), detail: .album)
            }
        }
    }
}

struct LibraryStatus: View {
    @Environment(MusicController.self) private var music
    var body: some View {
        HStack(spacing: 8) {
            if music.libraryLoading { ProgressView().controlSize(.small); Text("Reading library…").font(.system(size: 11)).foregroundStyle(Theme.textSecondary) }
            else if let t = music.libraryLoadedAt {
                Text("Read \(t.formatted(date: .omitted, time: .shortened)) · in memory only").font(.system(size: 10.5)).foregroundStyle(Theme.textTertiary)
            }
            if let e = music.libraryError { Text(e).font(.system(size: 10.5)).foregroundStyle(Theme.violet).lineLimit(1) }
            Button { music.refreshLibrary() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(HardwareButtonStyle(compact: true)).disabled(music.libraryLoading)
        }
    }
}

struct HSplitList<L: View, R: View>: View {
    @ViewBuilder var left: L
    @ViewBuilder var right: R
    var body: some View {
        HStack(spacing: 12) {
            left.scrollContentBackground(.hidden).frame(width: 300)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.2)))
            right.frame(maxWidth: .infinity)
        }
    }
}

struct Placeholder: View {
    var text: String
    var body: some View {
        Text(text).font(.system(size: 12)).foregroundStyle(Theme.textTertiary).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct AlbumStrip: View {
    var albums: [AlbumSummary]
    var onSelect: (AlbumSummary) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(albums) { a in
                    Button { onSelect(a) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(a.album).font(.system(size: 11.5, weight: .semibold)).lineLimit(1)
                            Text(a.artist).font(.system(size: 10)).foregroundStyle(Theme.textSecondary).lineLimit(1)
                        }
                        .frame(width: 150, alignment: .leading)
                    }
                    .buttonStyle(HardwareButtonStyle(compact: true))
                }
            }
        }
    }
}

enum TrackDetail { case played, added, album }

struct TrackTable: View {
    @Environment(MusicController.self) private var music
    var tracks: [LibraryTrack]
    var detail: TrackDetail

    var body: some View {
        if tracks.isEmpty {
            Placeholder(text: music.libraryLoading ? "Reading your library…" : "No tracks")
        } else {
            Table(tracks) {
                TableColumn("") { t in
                    Button { music.monitor.perform { try $0.play(trackID: t.persistentID) } } label: { Image(systemName: "play.fill").font(.system(size: 9)) }
                        .buttonStyle(.plain).foregroundStyle(Theme.cyan).accessibilityLabel("Play \(t.title)")
                }
                .width(22)
                TableColumn("Title") { t in
                    HStack(spacing: 4) {
                        if t.favorited { Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.cyan) }
                        Text(t.title)
                    }
                }
                TableColumn("Artist", value: \.artist)
                TableColumn("Album", value: \.album)
                TableColumn("Genre", value: \.genre).width(min: 60, ideal: 90)
                TableColumn("Time") { t in Text(timeString(t.duration)).font(Theme.lcd(11)) }.width(48)
                TableColumn(detail == .added ? "Added" : (detail == .played ? "Last played" : "Plays")) { t in
                    switch detail {
                    case .added: Text(t.dateAdded.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "—")
                    case .played: Text(t.playedDate.map { $0.formatted(.relative(presentation: .named)) } ?? "—")
                    case .album: Text("\(t.playedCount)").font(Theme.lcd(11))
                    }
                }
                .width(min: 50, ideal: 100)
            }
            .scrollContentBackground(.hidden)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.black.opacity(0.2)))
        }
    }
}

// MARK: - Playlists

struct PlaylistsView: View {
    @Environment(MusicController.self) private var music
    @ViewState private var selected: String?
    @ViewState private var showNew = false

    var body: some View {
        MusicGate {
            HStack(alignment: .top, spacing: 14) {
                Panel(title: "Playlists", annotation: "\(music.playlists.count)") {
                    VStack(spacing: 10) {
                        List(music.playlists, selection: $selected) { p in
                            HStack {
                                Image(systemName: p.isSmart ? "gearshape" : (p.specialKind == "none" ? "music.note.list" : "sparkles"))
                                    .foregroundStyle(Theme.cyan).font(.system(size: 11))
                                Text(p.name).lineLimit(1)
                                Spacer()
                                Text("\(p.trackCount)").font(Theme.lcd(10)).foregroundStyle(Theme.textTertiary)
                            }
                            .tag(p.id)
                        }
                        .scrollContentBackground(.hidden)
                        HStack {
                            Button { showNew = true } label: { Label("New playlist", systemImage: "plus") }.buttonStyle(HardwareButtonStyle(compact: true))
                            Spacer()
                            Button { music.refreshPlaylists() } label: { Image(systemName: "arrow.clockwise") }
                                .buttonStyle(HardwareButtonStyle(compact: true)).accessibilityLabel("Refresh playlists")
                        }
                    }
                }
                .frame(width: 320)

                Panel(title: currentPlaylist?.name ?? "Tracks",
                      annotation: currentPlaylist.map { "\($0.trackCount) TRACKS · \(timeString($0.duration))" }) {
                    if let p = currentPlaylist {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Button { music.monitor.perform { try $0.play(playlistID: p.id) } } label: { Label("Play playlist", systemImage: "play.fill") }
                                    .buttonStyle(HardwareButtonStyle(lit: true, compact: true))
                                if !p.isSmart, p.specialKind == "none", music.snapshot.track != nil {
                                    Button { music.monitor.perform { try $0.addCurrentTrack(toPlaylist: p.id) }; music.loadTracks(for: p, force: true) } label: {
                                        Label("Add current track", systemImage: "text.badge.plus")
                                    }
                                    .buttonStyle(HardwareButtonStyle(compact: true))
                                }
                                Spacer()
                            }
                            TrackTable(tracks: music.playlistTracks[p.id] ?? [], detail: .album)
                        }
                        .onAppear { music.loadTracks(for: p) }
                        .onChange(of: p.id) { _, _ in music.loadTracks(for: p) }
                    } else {
                        Placeholder(text: music.playlistsLoading ? "Reading playlists…" : "Select a playlist")
                    }
                }
            }
            .onAppear { if music.playlists.isEmpty { music.refreshPlaylists() } }
            .sheet(isPresented: $showNew) {
                NameSheet(title: "New playlist in Music", initial: "XM5 Studio Mix", confirm: "Create") { music.createPlaylist(named: $0) }
            }
        }
    }

    private var currentPlaylist: PlaylistInfo? { music.playlists.first { $0.id == selected } }
}
