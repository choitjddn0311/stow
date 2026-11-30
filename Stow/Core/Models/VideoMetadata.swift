import Foundation

/// `yt-dlp -J` 출력에서 필요한 값만 읽은 영상 정보.
struct VideoMetadata: Sendable, Equatable {
    var id: String
    var title: String
    /// 초 단위 길이. 알 수 없으면 nil.
    var duration: TimeInterval?
    var thumbnailURL: URL?
    var uploader: String?
    var webpageURL: URL?
    /// yt-dlp `live_status`: `not_live`, `is_live`, `is_upcoming`, `was_live`, `post_live` 등.
    var liveStatus: String? = nil
    /// 기본으로 고른 형식의 오디오 비트레이트(kbps)와 코덱. 원본 음질 안내에 쓴다.
    var audioBitrate: Double? = nil
    var audioCodec: String? = nil
    /// 기본으로 고른 형식의 ID. 미리 듣기 전용 트랙(SoundCloud Go+)이면 `*_preview`다.
    var formatID: String? = nil

    /// 미리 듣기(30초)만 받을 수 있는 트랙.
    var isPreviewOnly: Bool { formatID?.localizedCaseInsensitiveContains("preview") == true }

    /// 원본이 손실 압축(MP3·AAC·Opus 등)이고 비트레이트를 알면 그 값(kbps). 무손실 원본이나 모르면 nil.
    var lossySourceBitrate: Int? {
        guard let audioBitrate, audioBitrate > 0 else { return nil }
        let lossless = ["alac", "flac", "pcm", "wav"]
        if let codec = audioCodec?.lowercased(), lossless.contains(where: codec.hasPrefix) { return nil }
        return Int(audioBitrate.rounded())
    }
}

extension VideoMetadata: Decodable {
    private enum CodingKeys: String, CodingKey {
        case id, title, duration, thumbnail, uploader, channel
        case webpageURL = "webpage_url"
        case liveStatus = "live_status"
        case audioBitrate = "abr"
        case audioCodec = "acodec"
        case formatID = "format_id"
    }

    /// 영상 하나의 정보. 재생목록과의 구분은 `FetchedMedia`가 한다.
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeFlexibleID(forKey: .id)
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? id
        duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        // URL 값이 잘못되어도 전체 해석이 실패하지 않도록 문자열로 읽는다.
        thumbnailURL = try container.decodeIfPresent(String.self, forKey: .thumbnail).flatMap(URL.init(string:))
        uploader = try container.decodeIfPresent(String.self, forKey: .uploader)
            ?? container.decodeIfPresent(String.self, forKey: .channel)
        webpageURL = try container.decodeIfPresent(String.self, forKey: .webpageURL).flatMap(URL.init(string:))
        liveStatus = try container.decodeIfPresent(String.self, forKey: .liveStatus)
        // 형식 정보는 안내에만 쓰므로 값이 이상해도 해석을 멈추지 않는다.
        audioBitrate = (try? container.decodeIfPresent(Double.self, forKey: .audioBitrate)) ?? nil
        audioCodec = (try? container.decodeIfPresent(String.self, forKey: .audioCodec)) ?? nil
        formatID = (try? container.decodeIfPresent(String.self, forKey: .formatID)) ?? nil
    }
}

extension KeyedDecodingContainer {
    /// ID는 사이트에 따라 문자열이나 숫자로 온다(yt-dlp는 보통 문자열로 주지만 숫자도 받는다).
    func decodeFlexibleID(forKey key: Key) throws -> String {
        if let number = try? decode(Int.self, forKey: key) { return String(number) }
        return try decode(String.self, forKey: key)
    }
}
