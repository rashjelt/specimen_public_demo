// Step 8b2: a progress photo made on the phone: turned upright, cropped to 3:4
// in the centre, mirrored for the front camera (saved as it was previewed,
// so the ghost overlay lines up), then a full JPEG (≤ 1600 px, quality 0.85)
// and a thumbnail (≤ 360 px, 0.72). Drawing into a new bitmap and encoding
// it without properties leaves out EXIF and GPS. ImageIO and Core Graphics
// only, so `swift test` checks it on the Mac.
import CoreGraphics
import Foundation
import HealthCore
import ImageIO
import UniformTypeIdentifiers

public struct PhotoJpegs: Sendable, Equatable {
  public let full: Data
  public let thumb: Data
  /// The full JPEG's size in pixels (the row's width and height).
  public let width: Int
  public let height: Int
  /// When the picture was taken, from the file (EXIF); nil when it doesn't say.
  public let takenAt: Date?
}

public enum PhotoEncoding {
  public static let fullMax = 1600
  public static let thumbMax = 360
  public static let fullQuality = 0.85
  public static let thumbQuality = 0.72

  /// The two JPEGs from a camera capture or an imported file (JPEG, HEIC, PNG…).
  public static func make(from data: Data, mirror: Bool, now: Date = Date()) throws -> PhotoJpegs {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else {
      throw InputError(description: "This file isn't a photo")
    }
    let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
    let w = (props[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue ?? 0
    let h = (props[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue ?? 0
    // The whole image, turned upright by its orientation tag.
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: max(w, h, 1),
      kCGImageSourceShouldCacheImmediately: true,
    ]
    guard let upright = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
      throw InputError(description: "This photo couldn't be read")
    }
    let crop = Photos.centerCrop(upright.width, upright.height)
    guard let cropped = upright.cropping(to: CGRect(x: crop.sx, y: crop.sy, width: crop.sw, height: crop.sh)) else {
      throw InputError(description: "This photo couldn't be read")
    }
    let full = Photos.fitWithin(crop.sw, crop.sh, fullMax)
    let thumb = Photos.fitWithin(crop.sw, crop.sh, thumbMax)
    let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
    return PhotoJpegs(
      full: try jpeg(draw(cropped, full, mirror: mirror), quality: fullQuality),
      thumb: try jpeg(draw(cropped, thumb, mirror: mirror), quality: thumbQuality),
      width: full.w, height: full.h,
      takenAt: takenAt(
        original: exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
        offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String, now: now))
  }

  /// EXIF's "2026:11:10 08:15:02" with its offset ("+02:00"), or in the
  /// app's time zone without one; never later than now (a wrong clock).
  public static func takenAt(original: String?, offset: String?, now: Date) -> Date? {
    guard let original else { return nil }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy:MM:dd HH:mm:ss"
    f.timeZone = offset.flatMap(timeZone) ?? FoodDay.timeZone
    guard let date = f.date(from: original) else { return nil }
    return min(date, now)
  }

  /// "+02:00" / "-05:30" → a fixed offset.
  static func timeZone(_ offset: String) -> TimeZone? {
    let parts = offset.dropFirst().split(separator: ":").compactMap { Int($0) }
    guard let sign = offset.first, sign == "+" || sign == "-", parts.count == 2 else { return nil }
    return TimeZone(secondsFromGMT: (sign == "-" ? -1 : 1) * (parts[0] * 3600 + parts[1] * 60))
  }

  private static func draw(_ image: CGImage, _ size: Photos.Size, mirror: Bool) throws -> CGImage {
    guard
      let ctx = CGContext(
        data: nil, width: size.w, height: size.h, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw InputError(description: "Not enough memory for the photo") }
    ctx.interpolationQuality = .high
    if mirror {
      ctx.translateBy(x: CGFloat(size.w), y: 0)
      ctx.scaleBy(x: -1, y: 1)
    }
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: size.w, height: size.h))
    guard let out = ctx.makeImage() else { throw InputError(description: "Not enough memory for the photo") }
    return out
  }

  /// A JPEG with no properties: no EXIF, no GPS, no orientation tag.
  private static func jpeg(_ image: CGImage, quality: Double) throws -> Data {
    let data = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
      throw InputError(description: "The photo couldn't be saved")
    }
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else { throw InputError(description: "The photo couldn't be saved") }
    return data as Data
  }
}
