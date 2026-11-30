import Foundation

/// 재생목록(`yt-dlp -J --flat-playlist`). 영상 정보는 목록에 나오는 만큼만 있다(썸네일·채널 없음).
struct Playlist: Sendable, Equatable {
    /// 한 번에 불러오는 영상 수 상한(`YtDlpArguments`의 `--playlist-end`). 아주 큰 재생목록이 화면을 멈추지 않게 한다.
    static let maxEntries = 500

    var id: String
    var title: String
    var entries: [PlaylistEntry]
    /// 재생목록 전체 영상 수(yt-dlp `playlist_count`). 상한 때문에 일부만 불러왔으면 `entries.count`보다 크다.
    var totalCount: Int? = nil
    /// 이 목록을 만든 yt-dlp 추출기(예: `YoutubeTab`, `BandcampAlbum`, `SoundcloudSet`, `SoundcloudUser`)
    var extractorKey: String? = nil

    /// 사용자·아티스트 전체 목록(SoundCloud 단축 주소가 프로필로 이어진 경우 등). 주소만으로는 미리 거를 수 없어
    /// 불러온 뒤 추출기 이름으로 거부한다. 유튜브 채널은 주소 단계에서 거르므로 여기서 보지 않는다.
    var isArtistCatalog: Bool {
        guard let extractorKey, !extractorKey.hasPrefix("Youtube") else { return false }
        return ["User", "Related", "Artist", "Channel"].contains { extractorKey.hasSuffix($0) }
    }

    var isTruncated: Bool { (totalCount ?? 0) > entries.count }
}

/// 재생목록(앨범·세트) 안의 항목 하나.
struct PlaylistEntry: Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    var duration: TimeInterval?
    /// 이 항목의 주소. 유튜브는 목록의 `url` 대신 ID로 만들고(형식이 다른 주소가 섞이지 않게), 다른 사이트는 목록의 `url`.
    var url: URL
    /// 목록에 제목이 없어 주소로 임시 제목을 만들었다(SoundCloud 세트). 받을 때 사이트가 알려 준 제목으로 저장한다.
    var isTitlePlaceholder = false

    /// 유튜브 영상 항목.
    init(id: String, title: String, duration: TimeInterval?) {
        self.init(id: id, title: title, duration: duration, url: Self.youTubeURL(id: id))
    }

    init(id: String, title: String, duration: TimeInterval?, url: URL, isTitlePlaceholder: Bool = false) {
        self.id = id
        self.title = title
        self.duration = duration
        self.url = url
        self.isTitlePlaceholder = isTitlePlaceholder
    }

    static func youTubeURL(id: String) -> URL {
        URL(string: "https://www.youtube.com/watch?v=\(id)")!
    }

    /// yt-dlp가 비공개·삭제된 영상에 붙이는 제목. 기본 선택에서 뺀다.
    var isUnavailable: Bool {
        title.hasPrefix("[Private") || title.hasPrefix("[Deleted") || title.hasPrefix("[Unavailable")
    }

    /// 유튜브 영상 ID 형식: 영문·숫자·`-`·`_` 11자. 재생목록(`PL…`)·채널(`UC…`) ID는 길이가 달라 걸러진다.
    static func isValidID(_ id: String) -> Bool {
        id.count == 11 && id.unicodeScalars.allSatisfy {
            ("a"..."z").contains($0) || ("A"..."Z").contains($0) || ("0"..."9").contains($0) || $0 == "-" || $0 == "_"
        }
    }
}

/// 주소를 조회한 결과: 영상 하나 또는 재생목록.
enum FetchedMedia: Sendable, Equatable {
    case video(VideoMetadata)
    case playlist(Playlist)
}

extension FetchedMedia: Decodable {
    private enum CodingKeys: String, CodingKey {
        case type = "_type"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decodeIfPresent(String.self, forKey: .type) {
        case nil, "video":
            self = .video(try VideoMetadata(from: decoder))
        case "playlist":
            self = .playlist(try Playlist(from: decoder))
        default:
            throw EngineError.unsupportedURL
        }
    }
}

extension Playlist: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, title, entries
        case totalCount = "playlist_count"
        case extractorKey = "extractor_key"
    }

    /// 항목 하나를 해석하지 못해도 나머지는 살린다. 영상·트랙이 아닌 항목(하위 재생목록, 채널 탭)은 뺀다.
    /// - 유튜브 항목(`ie_key: Youtube`, 또는 추출기 표시 없이 11자 ID): ID로 주소를 만든다.
    /// - 다른 사이트 항목(Bandcamp 앨범 `ie_key: Bandcamp`, SoundCloud 세트 `ie_key: Soundcloud` 등): 목록의 `url`.
    ///   SoundCloud 세트 항목에는 제목이 없어(`url_transparent`) 주소 끝부분을 임시 제목으로 쓴다.
    private struct LenientEntry: Decodable {
        let entry: PlaylistEntry?

        private enum CodingKeys: String, CodingKey {
            case id, title, duration, url
            case type = "_type"
            case extractor = "ie_key"
        }

        /// 재생목록·채널·사용자를 가리키는 추출기(하위 목록이라 항목으로 받지 않는다).
        private static let listExtractorWords = ["Tab", "Playlist", "Set", "Album", "User", "Channel"]

        init(from decoder: any Decoder) throws {
            let container = try? decoder.container(keyedBy: CodingKeys.self)
            let type = (try? container?.decodeIfPresent(String.self, forKey: .type)) ?? nil
            let extractor = (try? container?.decodeIfPresent(String.self, forKey: .extractor)) ?? nil
            let id = try? container?.decodeFlexibleID(forKey: .id)
            let title = (try? container?.decodeIfPresent(String.self, forKey: .title)) ?? nil
            let duration = (try? container?.decodeIfPresent(Double.self, forKey: .duration)) ?? nil
            let url = ((try? container?.decodeIfPresent(String.self, forKey: .url)) ?? nil).flatMap(URL.init(string:))
            guard type == nil || type == "url" || type == "url_transparent" || type == "video" else {
                entry = nil
                return
            }
            // 추출기 표시가 없는 항목은 자기 주소가 유튜브가 아닐 때만 다른 사이트 항목으로 본다.
            let ownsOtherURL = url.flatMap { MediaSite(url: $0) }.map { $0 != .youTube } ?? false
            switch extractor {
            case nil where ownsOtherURL:
                guard let url else {
                    entry = nil
                    return
                }
                entry = Self.otherSiteEntry(id: id, title: title, duration: duration, url: url)
            case "Youtube", nil where id.map(PlaylistEntry.isValidID) == true:
                guard let id, PlaylistEntry.isValidID(id) else {
                    entry = nil
                    return
                }
                entry = PlaylistEntry(id: id, title: title ?? "제목 없음", duration: duration)
            case let extractor?:
                guard !extractor.hasPrefix("Youtube"),
                      !Self.listExtractorWords.contains(where: extractor.contains),
                      let url
                else {
                    entry = nil
                    return
                }
                entry = Self.otherSiteEntry(id: id, title: title, duration: duration, url: url)
            default:
                entry = nil
            }
        }

        /// 다른 사이트 항목. 웹 주소가 아니면 뺀다. 제목이 없으면 트랙 주소 끝부분(예: world-on-fire-1)을 임시 제목으로,
        /// API 주소(api-v2.soundcloud.com/tracks/<숫자>)처럼 읽을 이름이 없으면 "제목 없음"으로 둔다.
        private static func otherSiteEntry(id: String?, title: String?, duration: TimeInterval?, url: URL) -> PlaylistEntry? {
            guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else { return nil }
            let slug = url.lastPathComponent
            let readable = !slug.isEmpty && slug != "/" && !slug.allSatisfy(\.isNumber)
            return PlaylistEntry(
                id: id ?? url.absoluteString, title: title ?? (readable ? slug : "제목 없음"), duration: duration,
                url: url, isTitlePlaceholder: title == nil
            )
        }
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleID(forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? id
        // 같은 영상이 두 번 들어 있으면 처음 것만 남긴다(선택·화면이 ID로 구분하므로).
        var seen = Set<String>()
        entries = (try container.decodeIfPresent([LenientEntry].self, forKey: .entries) ?? [])
            .compactMap(\.entry)
            .filter { seen.insert($0.id).inserted }
        totalCount = try container.decodeIfPresent(Int.self, forKey: .totalCount)
        extractorKey = try? container.decodeIfPresent(String.self, forKey: .extractorKey)
    }
}
