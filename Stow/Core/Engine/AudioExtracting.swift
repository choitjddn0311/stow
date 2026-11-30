import Foundation

/// 영상 정보 조회와 오디오 추출. 앱은 `YtDlpClient`를, 테스트는 가짜 구현을 쓴다.
protocol AudioExtracting: Sendable {
    /// 영상 하나 또는 재생목록(영상 목록)을 조회한다.
    func fetchMedia(for url: URL) async throws -> FetchedMedia

    /// `fileName`은 저장할 파일 이름(확장자 없이). nil이면 사이트가 알려 준 제목을 쓴다.
    func extract(
        _ url: URL,
        options: ExtractOptions,
        fileName: String?,
        progress: @escaping @Sendable (ExtractProgress) -> Void
    ) async throws -> URL
}

extension YtDlpClient: AudioExtracting {}
