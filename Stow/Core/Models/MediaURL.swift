import Foundation

/// 주소가 가리키는 사이트. 공식 지원 사이트는 직접 시험해 보증하고, 그 밖의 사이트(`other`)는
/// 설정 "다른 사이트도 시도(실험적)"를 켰을 때만 받는다.
enum MediaSite: Hashable, Sendable {
    case youTube
    case soundCloud
    case bandcamp
    /// 공식 지원이 아닌 사이트. 앞의 `www.`를 뗀 호스트 이름.
    case other(host: String)

    /// 공식 지원 사이트(설정 화면 목록 순서).
    static let official: [MediaSite] = [.youTube, .soundCloud, .bandcamp]

    /// 호스트 이름으로 사이트를 고른다(하위 도메인 포함, 대소문자 무시).
    init(host: String) {
        let host = host.lowercased()
        func matches(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        if matches("youtube.com") || matches("youtu.be") {
            self = .youTube
        } else if matches("soundcloud.com") {
            self = .soundCloud
        } else if matches("bandcamp.com") {
            self = .bandcamp
        } else {
            self = .other(host: host.hasPrefix("www.") ? String(host.dropFirst(4)) : host)
        }
    }

    /// 주소의 사이트. 호스트가 없으면 nil.
    init?(url: URL) {
        guard let host = url.host(), !host.isEmpty else { return nil }
        self.init(host: host)
    }

    /// 화면에 보이는 사이트 이름. 예: "YouTube", "SoundCloud", "vimeo.com"
    var name: String {
        switch self {
        case .youTube: "YouTube"
        case .soundCloud: "SoundCloud"
        case .bandcamp: "Bandcamp"
        case .other(let host): host
        }
    }

    /// 문장 안에서 부르는 이름. 유튜브는 지금까지처럼 한글로 쓴다. 예: "유튜브가 요청을 막았습니다"
    var messageName: String {
        self == .youTube ? "유튜브" : name
    }

    var isOfficial: Bool { MediaSite.official.contains(self) }

    /// 영상 없이 오디오만 제공하는 사이트. 알 수 없는 사이트는 영상도 시도해 본다.
    var isAudioOnly: Bool {
        switch self {
        case .soundCloud, .bandcamp: true
        case .youTube, .other: false
        }
    }

    /// 썸네일이 정사각형 앨범 아트인 사이트.
    var hasSquareArtwork: Bool { isAudioOnly }

    /// 항목 하나를 부르는 말. 예: "영상 12개", "트랙 4개"
    var itemNoun: String { isAudioOnly ? "트랙" : "영상" }

    /// 재생목록 화면의 목록 제목. 예: "재생목록 영상", "앨범 트랙"
    var playlistEntriesTitle: String {
        switch self {
        case .soundCloud: "세트 트랙"
        case .bandcamp: "앨범 트랙"
        case .youTube, .other: "재생목록 영상"
        }
    }

    /// 설정 화면에 보이는 "이 사이트에서 되는 것"(공식 사이트만).
    var capabilities: String {
        switch self {
        case .youTube: "영상 · 오디오 · 재생목록"
        case .soundCloud: "오디오 · 세트(재생목록)"
        case .bandcamp: "오디오 · 앨범 · 무료 트랙은 무손실 원본"
        case .other: ""
        }
    }

    /// 채널·사용자 전체 페이지를 넣었을 때의 안내.
    var channelMessage: String {
        switch self {
        case .youTube, .other: "채널 주소는 지원하지 않습니다. 영상이나 재생목록 주소를 입력해 주세요."
        case .soundCloud: "사용자 페이지는 지원하지 않습니다. 트랙이나 세트 주소를 입력해 주세요."
        case .bandcamp: "아티스트 페이지는 지원하지 않습니다. 앨범이나 트랙 주소를 입력해 주세요."
        }
    }

    /// 차단 문구의 주어. 예: "유튜브가", "vimeo.com 사이트가"(공식 사이트 이름은 모두 받침 없이 끝난다)
    var blockedSubject: String {
        isOfficial ? "\(messageName)가" : "\(messageName) 사이트가"
    }

    /// 요청 차단 알림창 제목. 예: "유튜브가 요청을 막았습니다"
    var blockedTitle: String { "\(blockedSubject) 요청을 막았습니다" }

    /// 공식 지원 사이트 이름을 이은 문구: "유튜브·SoundCloud·Bandcamp"
    static var officialNames: String {
        official.map(\.messageName).joined(separator: "·")
    }
}

/// 사용자가 붙여 넣은 문자열을 받을 수 있는 주소인지 확인한다(PROJECT.md 데이터 흐름 1단계).
/// 영상 ID 형식 등 세부 검증은 yt-dlp에 맡긴다.
struct MediaURL: Equatable, Sendable {
    let url: URL
    let site: MediaSite

    /// 유튜브 채널·피드 페이지 경로. 영상 수가 많고 재생목록과 달리 범위가 정해지지 않아 받지 않는다.
    /// 재생목록(`/playlist?list=`)은 받는다.
    private static let youTubeChannelPrefixes = ["/@", "/channel/", "/c/", "/user/", "/feed/"]
    /// SoundCloud 사용자 페이지의 하위 탭(`/<사용자>/<탭>`). yt-dlp도 이 이름들은 트랙이 아니라 사용자 목록으로 본다
    /// (`SoundcloudUserIE`). 트랙은 `/<사용자>/<트랙>`, 세트는 `/<사용자>/sets/<세트>`.
    /// 단축 주소(on.soundcloud.com)가 프로필로 이어지는 경우는 불러온 뒤 `Playlist.isArtistCatalog`로 거른다.
    private static let soundCloudUserTabs: Set<String> = [
        "tracks", "albums", "sets", "reposts", "likes", "spotlight", "comments",
    ]

    /// 받을 수 있는 주소면 정규화한 URL과 사이트를 돌려준다.
    /// - 스킴이 없으면(예: `youtu.be/abc`) https로 본다.
    /// - 웹 주소가 아니면 `.invalidURL`, 채널·사용자·아티스트 전체 페이지면 `.channelNotSupported`를 던진다.
    /// - 공식 지원이 아닌 사이트는 `allowsOtherSites`가 true일 때만 받고, 아니면 `.unsupportedSite`를 던진다.
    static func parse(_ input: String, allowsOtherSites: Bool = false) throws(EngineError) -> MediaURL {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // 스킴은 문자열 맨 앞에서만 찾는다(쿼리 안의 "https://"는 스킴이 아니다).
        let hasScheme = trimmed.range(of: #"^[A-Za-z][A-Za-z0-9+.-]*://"#, options: .regularExpression) != nil
        let candidate = hasScheme ? trimmed : "https://" + trimmed
        guard
            !trimmed.contains(where: \.isWhitespace),
            let components = URLComponents(string: candidate),
            let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http",
            let host = components.host?.lowercased(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix("."),
            let url = components.url
        else {
            throw .invalidURL
        }
        let site = MediaSite(host: host)
        let path = components.path.lowercased()
        let segments = path.split(separator: "/").map(String.init)
        switch site {
        case .youTube:
            guard !segments.isEmpty else { throw .invalidURL }
            if host != "youtu.be", youTubeChannelPrefixes.contains(where: { path.hasPrefix($0) }) {
                throw .channelNotSupported(site)
            }
        case .soundCloud:
            // 단축 주소(on.soundcloud.com/…)는 yt-dlp가 따라간다.
            guard !segments.isEmpty else { throw .invalidURL }
            if host != "on.soundcloud.com",
               segments.count == 1 || (segments.count == 2 && soundCloudUserTabs.contains(segments[1])) {
                throw .channelNotSupported(site)
            }
        case .bandcamp:
            // 아티스트 주소(<아티스트>.bandcamp.com/…)의 트랙·앨범만 받는다. 홈·음악 목록은 아티스트 전체 페이지이고,
            // bandcamp.com 자체(둘러보기·팬 페이지)도 트랙·앨범이 아니다.
            let artistHost = host != "bandcamp.com" && host != "www.bandcamp.com"
            guard artistHost, segments.count >= 2, segments[0] == "track" || segments[0] == "album" else {
                throw .channelNotSupported(site)
            }
        case .other(let name):
            guard allowsOtherSites else { throw .unsupportedSite(name) }
        }
        return MediaURL(url: url, site: site)
    }
}
