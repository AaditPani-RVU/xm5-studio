import Foundation

/// Music categories used for automatic EQ selection. Each has its own factory preset
/// (see `defaultPresetName`), so niche genres are not forced into a handful of broad buckets.
///
/// Classification is a keyword match on the *genre tag* Music reports for the track
/// (Apple's catalogue genre for streamed tracks, or whatever the user typed for local files).
/// No audio analysis is involved, so a mislabelled genre gives a mislabelled category.
///
/// Raw values of the original nine cases are persisted in `music.json`; never rename them.
public enum GenreCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    // Original categories
    case electronic, hipHop, rnb, rock, classical, jazz, acoustic, pop, other
    // Electronic
    case house, techno, trance, edm, dnb, dubstep, ambient, lofi, synthwave
    // Hip-hop, R&B, soul, funk
    case trap, soul, funkDisco
    // Rock
    case classicRock, metal, punk, indie
    // Alternative family (added in mapping version 3)
    case shoegaze, altRock, postPunk, postRock
    // Pop and world
    case asianPop, indian, latin, afrobeats, reggae
    // Acoustic, jazz, vocal
    case country, blues, lounge, opera, gospel
    // Other
    case cinematic, speech, vintage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .electronic: "Electronic / Dance"
        case .hipHop: "Hip-Hop / Rap"
        case .rnb: "R&B"
        case .rock: "Rock / Hard Rock"
        case .classical: "Classical"
        case .jazz: "Jazz"
        case .acoustic: "Acoustic / Folk"
        case .pop: "Pop"
        case .other: "Everything else"
        case .house: "House / Garage"
        case .techno: "Techno / Industrial"
        case .trance: "Trance"
        case .edm: "EDM / Festival"
        case .dnb: "Drum & Bass / Jungle"
        case .dubstep: "Dubstep / Bass Music"
        case .ambient: "Ambient / New Age"
        case .lofi: "Lo-Fi / Chill"
        case .synthwave: "Synthwave / New Wave"
        case .trap: "Trap / Drill"
        case .soul: "Soul / Motown"
        case .funkDisco: "Funk / Disco"
        case .classicRock: "Classic / Prog Rock"
        case .metal: "Metal / Industrial"
        case .punk: "Punk / Hardcore / Emo"
        case .indie: "Indie / Bedroom Pop"
        case .shoegaze: "Shoegaze / Dream Pop"
        case .altRock: "Alternative / Grunge"
        case .postPunk: "Post-Punk / Goth"
        case .postRock: "Post-Rock / Math Rock"
        case .asianPop: "K-Pop / J-Pop / Asian Pop"
        case .indian: "Indian / Bollywood"
        case .latin: "Latin / Reggaeton"
        case .afrobeats: "Afrobeats / African"
        case .reggae: "Reggae / Dub / Ska"
        case .country: "Country / Bluegrass"
        case .blues: "Blues"
        case .lounge: "Lounge / Easy Listening"
        case .opera: "Opera / Choral"
        case .gospel: "Gospel / Christian"
        case .cinematic: "Soundtrack / Score"
        case .speech: "Spoken Word / Podcast"
        case .vintage: "Oldies / Vintage"
        }
    }

    /// Section used to organise the mapping list in Settings.
    public var group: String {
        switch self {
        case .electronic, .house, .techno, .trance, .edm, .dnb, .dubstep, .ambient, .lofi, .synthwave: "Electronic"
        case .hipHop, .trap, .rnb, .soul, .funkDisco: "Hip-Hop, R&B & Funk"
        case .rock, .classicRock, .metal, .punk, .indie, .shoegaze, .altRock, .postPunk, .postRock: "Rock"
        case .pop, .asianPop, .indian, .latin, .afrobeats, .reggae: "Pop & World"
        case .acoustic, .country, .blues, .jazz, .lounge, .vintage: "Acoustic, Jazz & Roots"
        case .classical, .opera, .gospel, .cinematic: "Classical, Vocal & Screen"
        case .speech, .other: "Other"
        }
    }

    /// Name of the factory preset used by default for this category (nil = leave the device preset alone).
    public var defaultPresetName: String? {
        switch self {
        case .electronic: "Electronic"
        case .hipHop: "Hip-Hop"
        case .rnb: "R&B"
        case .rock: "Rock"
        case .classical: "Classical"
        case .jazz: "Jazz"
        case .acoustic: "Acoustic"
        case .pop: "Pop"
        case .other: nil
        case .house: "House"
        case .techno: "Techno"
        case .trance: "Trance"
        case .edm: "EDM / Festival"
        case .dnb: "Drum & Bass"
        case .dubstep: "Dubstep / Bass"
        case .ambient: "Ambient"
        case .lofi: "Lo-Fi / Chill"
        case .synthwave: "Synthwave"
        case .trap: "Trap"
        case .soul: "Soul / Motown"
        case .funkDisco: "Funk / Disco"
        case .classicRock: "Classic Rock"
        case .metal: "Metal"
        case .punk: "Punk"
        case .indie: "Indie"
        case .shoegaze: "Shoegaze / Dream Pop"
        case .altRock: "Alternative Rock"
        case .postPunk: "Post-Punk"
        case .postRock: "Post-Rock"
        case .asianPop: "Asian Pop (K/J-Pop)"
        case .indian: "Indian / Bollywood"
        case .latin: "Latin"
        case .afrobeats: "Afrobeats"
        case .reggae: "Reggae / Dub"
        case .country: "Country"
        case .blues: "Blues"
        case .lounge: "Lounge / Easy Listening"
        case .opera: "Opera / Choral"
        case .gospel: "Gospel"
        case .cinematic: "Cinematic / Soundtrack"
        case .speech: "Spoken Word"
        case .vintage: "Vintage / Oldies"
        }
    }

    /// Categories whose default preset changed when the preset set was expanded (mapping version 2).
    /// A saved mapping that still points at the *old* default is upgraded; user choices are left alone.
    public static let legacyDefaultPresetNames: [GenreCategory: String] = [
        .hipHop: "Extra Bass", .rnb: "XM5 Warm Bass", .jazz: "Warm", .acoustic: "Vocal Clarity", .pop: "Balanced",
    ]

    /// Matching rules, checked in order; the first category with a matching keyword wins, so specific
    /// phrases come before the broad terms they contain (e.g. "Pop Punk" → punk before pop,
    /// "Dancehall" → reggae before "dance", "Reggaeton" → latin before reggae).
    ///
    /// Keywords are matched against the normalised tag (lower-case, punctuation → spaces). A keyword
    /// matches from the start of a word (so "rap" does not match "therapy"); a trailing `$` also
    /// requires the end of a word ("ska$" does not match "skate").
    static let rules: [(GenreCategory, [String])] = [
        (.speech, ["spoken word", "spoken", "podcast", "audiobook", "audio book", "comedy", "speech", "talk", "news",
                   "lecture", "sermon", "interview", "stand up", "education", "language learning"]),
        (.indian, ["bollywood", "hindi", "indian", "carnatic", "hindustani", "ghazal", "qawwali", "filmi", "punjabi", "bhangra",
                   "tamil", "telugu", "malayalam", "kannada", "bengali", "marathi", "desi", "sufi", "raga", "bhajan", "kirtan"]),
        (.asianPop, ["k pop", "kpop", "j pop", "jpop", "c pop", "cpop", "t pop", "mandopop", "cantopop", "anime", "enka", "kayokyoku",
                     "city pop", "j rock", "visual kei", "vocaloid", "korean", "japanese", "chinese"]),
        (.cinematic, ["soundtrack", "score", "film", "movie", "cinematic", "video game", "videogame", "game music", "ost$", "tv$",
                      "original cast", "musical", "show tunes", "broadway", "trailer"]),
        (.gospel, ["gospel", "christian", "worship", "ccm$", "inspirational", "praise", "spiritual", "hymn"]),
        (.latin, ["latin", "latino", "urbano", "reggaeton", "reguet", "salsa", "bachata", "cumbia", "merengue", "tango$", "flamenco",
                  "samba", "mpb$", "sertanejo", "forro", "tejano", "tex mex", "mariachi", "ranchera", "banda$", "norte",
                  "corrido", "vallenato", "dembow", "mambo", "bolero", "afro cuban", "calypso", "soca$", "pagode", "baile funk",
                  "funk carioca", "brazil", "spanish", "mexican"]),
        (.afrobeats, ["afro", "amapiano", "highlife", "gqom", "kwaito", "naija", "azonto", "african", "juju$", "soukous", "mbalax"]),
        (.lofi, ["lo fi", "lofi", "chillhop", "chill hop", "chill", "downtempo", "trip hop", "study"]),
        (.ambient, ["ambient", "drone$", "new age", "newage", "meditation", "soundscape", "space music", "relaxation", "sleep",
                    "nature", "atmospheric", "binaural", "white noise", "healing", "yoga"]),
        // Pop-leaning dance genres, before the electronic family.
        (.pop, ["electropop", "electro pop", "dance pop", "dancepop", "teen pop"]),
        // Garage as a rock/punk term, before "garage" as a dance term.
        (.rock, ["garage rock"]),
        (.punk, ["garage punk"]),
        (.dubstep, ["dubstep", "brostep", "riddim", "drumstep", "bass music", "post dubstep", "uk bass", "glitch hop"]),
        (.dnb, ["drum & bass", "drum and bass", "drum n bass", "dnb", "d&b", "jungle", "liquid funk", "neurofunk", "breakbeat",
                "breakcore", "breaks"]),
        (.edm, ["edm", "big room", "electro house", "future house", "bass house", "future bass", "festival", "hardstyle", "gabber",
                "happy hardcore", "hardcore techno", "hard dance", "hands up", "eurodance", "moombahton", "fitness", "workout",
                "trap edm", "complextro", "dutch house", "brazilian bass", "melodic bass"]),
        (.metal, ["metal", "deathcore", "djent", "thrash", "doom", "sludge", "stoner", "industrial", "grindcore", "nwobhm"]),
        (.techno, ["techno", "acid techno", "ebm$", "schranz"]),
        (.trance, ["trance", "psytrance", "psy trance", "goa$", "hard trance"]),
        (.synthwave, ["synthwave", "synth wave", "vaporwave", "retrowave", "outrun", "new wave", "synth", "darkwave", "cold wave",
                      "futuresynth", "italo", "electroclash", "new romantic"]),
        (.house, ["house", "garage", "2 step", "two step", "balearic", "jackin"]),
        (.reggae, ["reggae", "dub$", "ska$", "dancehall", "rocksteady", "ragga", "lovers rock"]),
        (.trap, ["trap", "drill", "phonk", "grime", "cloud rap", "hyphy", "plugg", "rage$", "mumble rap", "emo rap", "sad rap"]),
        (.hipHop, ["hip hop", "hiphop", "rap", "boom bap", "old school", "gangsta", "g funk", "crunk", "conscious", "turntablism",
                   "dirty south", "east coast", "west coast", "jazz rap"]),
        (.rnb, ["r&b", "rnb", "r & b", "rhythm and blues", "new jack swing", "quiet storm", "pbr&b", "urban contemporary"]),
        (.soul, ["soul", "motown", "northern soul", "philly soul", "blue eyed soul"]),
        (.funkDisco, ["funk", "disco", "boogie", "p funk", "go go", "post disco", "hi nrg"]),
        (.postPunk, ["post punk", "postpunk", "goth", "gothic rock", "death rock", "batcave", "no wave"]),
        (.shoegaze, ["shoegaze", "shoegazing", "dream pop", "dreampop", "nu gaze", "blackgaze", "noise pop", "slowcore", "dream rock"]),
        (.postRock, ["post rock", "postrock", "math rock", "instrumental rock", "post metal"]),
        (.punk, ["punk", "hardcore", "emo$", "emocore", "screamo", "post hardcore", "skate", "oi$", "straight edge", "crust", "riot grrrl"]),
        (.classicRock, ["classic rock", "blues rock", "southern rock", "soft rock", "yacht rock", "folk rock", "psychedelic", "prog",
                        "arena rock", "glam", "country rock", "art rock", "heartland", "roots rock", "jam band", "space rock",
                        "krautrock", "kraut", "acid rock", "album rock", "adult album"]),
        (.country, ["country", "bluegrass", "americana", "honky tonk", "outlaw", "nashville", "western", "alt country", "red dirt",
                    "cowboy", "old time", "appalachian"]),
        (.lounge, ["lounge", "easy listening", "exotica", "smooth jazz", "vocal jazz", "traditional pop", "standards", "crooner",
                   "adult contemporary", "vocal", "cabaret", "chanson", "ballroom", "muzak", "tiki"]),
        (.jazz, ["jazz", "swing", "bossa", "bebop", "big band", "hard bop", "gypsy", "manouche", "fusion", "post bop", "modal",
                 "nu jazz", "cool jazz"]),
        (.blues, ["blues"]),
        (.opera, ["opera", "choral", "choir", "a cappella", "acapella", "gregorian", "chant", "lieder", "art song", "sacred", "requiem",
                  "oratorio", "barbershop", "vocal ensemble", "madrigal", "bel canto", "aria$"]),
        (.classical, ["classical", "orchestral", "orchestra", "baroque", "chamber", "symphon", "concerto", "sonata", "romantic era",
                      "renaissance", "medieval", "early music", "minimalism", "neoclassical", "neo classical", "post classical",
                      "string quartet", "solo piano", "piano solo", "avant garde"]),
        (.vintage, ["oldies", "vintage", "doo wop", "rock & roll", "rock and roll", "rock n roll", "rockabilly", "50s", "60s",
                    "1950s", "1960s", "rat pack", "skiffle", "british invasion", "tin pan alley", "ragtime", "dixieland", "retro",
                    "golden age"]),
        (.acoustic, ["acoustic", "folk", "singer songwriter", "indie folk", "celtic", "irish", "bard$", "unplugged", "fingerstyle",
                     "troubadour", "stripped", "shanty", "neofolk"]),
        (.indie, ["indie", "bedroom pop", "britpop", "brit pop", "twee", "slowcore", "jangle",
                  "art pop", "chamber pop", "baroque pop", "alt pop", "hyperpop"]),
        (.altRock, ["alternative", "alt rock", "grunge", "post grunge", "college rock"]),
        (.rock, ["rock"]),
        (.electronic, ["electronic", "electronica", "dance", "idm$", "electro", "glitch", "experimental electronic"]),
        (.pop, ["pop", "french pop", "german pop", "europop", "eurovision"]),
    ]

    /// Lower-cases and replaces punctuation with single spaces, keeping `&` ("R&B", "D&B").
    static func normalise(_ s: String) -> String {
        var out = ""
        var lastSpace = true
        for ch in s.lowercased() {
            if ch.isLetter || ch.isNumber || ch == "&" { out.append(ch); lastSpace = false }
            else if !lastSpace { out.append(" "); lastSpace = true }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }

    private static let normalisedRules: [(GenreCategory, [(word: String, wholeWord: Bool)])] = rules.map { cat, words in
        (cat, words.map { w in
            let whole = w.hasSuffix("$")
            return (normalise(whole ? String(w.dropLast()) : w), whole)
        })
    }

    /// Artists whose music is far more specific than the broad tag streaming services give it
    /// (Slowdive is just "Alternative" in Apple Music). Only used when the genre tag is generic.
    static let artistHints: [String: GenreCategory] = {
        var m: [String: GenreCategory] = [:]
        func add(_ c: GenreCategory, _ names: [String]) { for n in names { m[normalise(n)] = c } }
        add(.shoegaze, ["Slowdive", "My Bloody Valentine", "Ride", "Lush", "Chapterhouse", "Swervedriver", "Pale Saints",
                        "Cocteau Twins", "Beach House", "Mazzy Star", "Cigarettes After Sex", "DIIV", "Whirr", "Nothing",
                        "Drop Nineteens", "Medicine", "Jesus and Mary Chain", "A Place to Bury Strangers", "Alcest",
                        "Deafheaven", "Asobi Seksu", "Hum", "Hammock", "Wild Nothing", "Daughter", "Fazerdaze", "Sundara Karma",
                        "Ringo Deathstarr", "Pinkshinyultrablast", "Tamaryn"])
        add(.postRock, ["Explosions in the Sky", "Godspeed You! Black Emperor", "Mogwai", "Sigur Rós", "Sigur Ros",
                        "This Will Destroy You", "Russian Circles", "MONO", "Caspian", "toe", "Tortoise", "Slint",
                        "65daysofstatic", "Do Make Say Think", "Mono", "Pelican", "Isis", "Cult of Luna"])
        add(.postPunk, ["Joy Division", "The Cure", "Bauhaus", "Siouxsie and the Banshees", "Interpol", "IDLES", "Fontaines D.C.",
                        "The Fall", "Gang of Four", "Wire", "Echo & the Bunnymen", "The Sisters of Mercy", "Shame", "Protomartyr",
                        "Parquet Courts", "Preoccupations", "Viet Cong", "Savages", "Black Midi", "Dry Cleaning", "Warpaint"])
        return m
    }()

    /// Tags generic enough that an artist hint may refine them.
    private static let refinable: Set<GenreCategory> = [.rock, .altRock, .indie, .pop, .acoustic, .other]

    /// Classify a track using its genre tag and, when the tag is generic, who made it.
    public static func classify(genre: String, artist: String, albumArtist: String = "") -> GenreCategory {
        let base = classify(genre)
        guard refinable.contains(base) else { return base }
        for name in [artist, albumArtist] where !name.isEmpty {
            // "Slowdive feat. X", "Slowdive & X": test the whole name, then the leading artist.
            let whole = normalise(name)
            let lead = whole.components(separatedBy: " feat ").first?.components(separatedBy: " ft ").first?
                .components(separatedBy: " & ").first ?? whole
            for key in [whole, lead] {
                for k in [key, key.hasPrefix("the ") ? String(key.dropFirst(4)) : "the " + key] {
                    if let c = artistHints[k] { return c }
                }
            }
        }
        return base
    }

    public static func classify(_ genre: String) -> GenreCategory {
        let g = normalise(genre)
        guard !g.isEmpty else { return .other }
        let padded = " " + g + " "
        for (cat, words) in normalisedRules {
            for (w, whole) in words where padded.contains(" " + w + (whole ? " " : "")) { return cat }
        }
        return .other
    }
}

/// Decides which preset auto-EQ should apply for a track.
public struct AutoEQPolicy: Sendable {
    public var mapping: [GenreCategory: UUID]
    public var trackOverrides: [String: UUID]

    public init(mapping: [GenreCategory: UUID], trackOverrides: [String: UUID]) {
        self.mapping = mapping; self.trackOverrides = trackOverrides
    }

    public enum Reason: Equatable, Sendable {
        case trackOverride
        case genre(GenreCategory)
        case none
    }

    /// Returns the preset to use, or nil to leave the device's own preset in place.
    public func preset(for track: TrackInfo, isValid: (UUID) -> Bool) -> (UUID?, Reason) {
        if let o = trackOverrides[track.persistentID], isValid(o) { return (o, .trackOverride) }
        let cat = GenreCategory.classify(genre: track.genre, artist: track.artist, albumArtist: track.albumArtist)
        if let p = mapping[cat], isValid(p) { return (p, .genre(cat)) }
        return (nil, .none)
    }
}
