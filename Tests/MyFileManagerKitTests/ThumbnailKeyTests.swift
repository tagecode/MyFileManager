import Foundation
import Testing

@testable import MyFileManagerKit

struct ThumbnailKeyTests {
    private let url = URL(fileURLWithPath: "/tmp/Photos/sunset.png")
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func sameInputsShareAKey() {
        let first = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 16, height: 16), scale: 2)
        let second = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 16, height: 16), scale: 2)
        #expect(first == second)
        #expect(first.pixelWidth == 32)
        #expect(first.pixelHeight == 32)
        #expect(first.fileName.hasSuffix(".png"))
    }

    @Test func modificationDateChangesTheKey() {
        let first = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 16, height: 16), scale: 2)
        let second = ThumbnailKey(
            url: url,
            modified: date.addingTimeInterval(1),
            pointSize: CGSize(width: 16, height: 16),
            scale: 2
        )
        #expect(first.cacheKey != second.cacheKey)
    }

    @Test func sizeAndScaleChangeTheKey() {
        let small = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 16, height: 16), scale: 2)
        let large = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 64, height: 64), scale: 2)
        let retina = ThumbnailKey(url: url, modified: date, pointSize: CGSize(width: 16, height: 16), scale: 1)
        #expect(small.cacheKey != large.cacheKey)
        #expect(small.cacheKey != retina.cacheKey)
    }
}
