import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Keeps a conversation image at its natural size until it reaches the
/// available preview bounds. The view applies these values as maximums, so a
/// narrow chat column can still shrink the preview without stretching a small
/// image up to the cap.
nonisolated enum ChatImageDisplay {
    static let maximumWidth: CGFloat = 320
    static let maximumHeight: CGFloat = 280

    static func fittedSize(
        for size: CGSize,
        maximumWidth: CGFloat = ChatImageDisplay.maximumWidth,
        maximumHeight: CGFloat = ChatImageDisplay.maximumHeight
    ) -> CGSize {
        guard size.width > 0, size.height > 0,
              maximumWidth > 0, maximumHeight > 0 else { return .zero }
        let scale = min(1, maximumWidth / size.width, maximumHeight / size.height)
        return CGSize(
            width: max(1, (size.width * scale).rounded(.down)),
            height: max(1, (size.height * scale).rounded(.down))
        )
    }
}

nonisolated enum ChatImageThumbnail {
    static func make(data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return make(source: source)
    }
    static func make(url: URL) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        return make(source: source)
    }
    private static func make(source: CGImageSource) -> Data? {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 720,
            kCGImageSourceShouldCacheImmediately: true]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
