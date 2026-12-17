// Step 8b2: what a user can't see go wrong when taking a photo: the image
// files (sizes, crop, mirroring, upright, no EXIF or GPS), the date an
// imported photo keeps, and the row saved on the phone.
import CoreGraphics
import Foundation
import GRDB
import HealthCore
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import HealthData

/// A JPEG `w`×`h`, left half red and right half blue, with an orientation
/// tag, a GPS position and an EXIF date: what a phone camera file carries.
private func cameraFile(_ w: Int, _ h: Int, orientation: Int = 1, date: String? = "2026:11:10 08:15:02", offset: String? = "+02:00")
  -> Data
{
  let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
  ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
  ctx.fill(CGRect(x: 0, y: 0, width: w / 2, height: h))
  ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
  ctx.fill(CGRect(x: w / 2, y: 0, width: w - w / 2, height: h))
  let data = NSMutableData()
  let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
  var exif: [CFString: Any] = [:]
  if let date { exif[kCGImagePropertyExifDateTimeOriginal] = date }
  if let offset { exif[kCGImagePropertyExifOffsetTimeOriginal] = offset }
  let props: [CFString: Any] = [
    kCGImagePropertyOrientation: orientation,
    kCGImagePropertyExifDictionary: exif,
    kCGImagePropertyGPSDictionary: [kCGImagePropertyGPSLatitude: 60.17, kCGImagePropertyGPSLatitudeRef: "N"],
  ]
  CGImageDestinationAddImage(dest, ctx.makeImage()!, props as CFDictionary)
  CGImageDestinationFinalize(dest)
  return data as Data
}

private struct Decoded {
  let width, height: Int
  let props: [CFString: Any]
  let image: CGImage

  init(_ data: Data) {
    let source = CGImageSourceCreateWithData(data as CFData, nil)!
    #expect(CGImageSourceGetType(source) as String? == UTType.jpeg.identifier)
    props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [CFString: Any]
    image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
    width = image.width
    height = image.height
  }

  /// "red" / "blue" / "?" at a point (x, y from the top left, 0–1).
  func color(_ x: Double, _ y: Double) -> String {
    var px = [UInt8](repeating: 0, count: 4)
    let ctx = CGContext(
      data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Draw the image so the asked pixel lands on (0, 0); CG's y goes up.
    let px0 = Int(x * Double(width)), py0 = Int(y * Double(height))
    ctx.draw(image, in: CGRect(x: -px0, y: -(height - 1 - py0), width: width, height: height))
    if px[0] > 200 && px[2] < 60 { return "red" }
    if px[2] > 200 && px[0] < 60 { return "blue" }
    return "?"
  }
}

@Suite struct PhotoEncodingTests {
  @Test func landscapeIsCroppedTo3by4AndSized() throws {
    let out = try PhotoEncoding.make(from: cameraFile(4000, 3000), mirror: false)
    let full = Decoded(out.full), thumb = Decoded(out.thumb)
    // 4000×3000 → the centre 2250×3000 → 1200×1600 and 270×360.
    #expect((full.width, full.height) == (1200, 1600) && (out.width, out.height) == (1200, 1600))
    #expect((thumb.width, thumb.height) == (270, 360))
    // The crop is centred: red is left of the middle, blue right of it.
    #expect(full.color(0.05, 0.5) == "red" && full.color(0.95, 0.5) == "blue")
  }

  @Test func frontCameraIsMirrored() throws {
    let out = try PhotoEncoding.make(from: cameraFile(4000, 3000), mirror: true)
    let full = Decoded(out.full), thumb = Decoded(out.thumb)
    #expect(full.color(0.05, 0.5) == "blue" && full.color(0.95, 0.5) == "red")
    #expect(thumb.color(0.05, 0.5) == "blue")
  }

  @Test func turnedUprightByItsOrientationTag() throws {
    // Stored 4000×3000 with "rotate 90° clockwise" (6), as the iPhone camera
    // stores a portrait photo: upright it's 3000×4000, red on top.
    let out = try PhotoEncoding.make(from: cameraFile(4000, 3000, orientation: 6), mirror: false)
    let full = Decoded(out.full)
    #expect((full.width, full.height) == (1200, 1600))
    #expect(full.color(0.5, 0.05) == "red" && full.color(0.5, 0.95) == "blue")
  }

  @Test func noExifGpsOrOrientationIsKept() throws {
    let out = try PhotoEncoding.make(from: cameraFile(4000, 3000, orientation: 6), mirror: false)
    for data in [out.full, out.thumb] {
      let props = Decoded(data).props
      #expect(props[kCGImagePropertyGPSDictionary] == nil)
      let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
      #expect(exif?[kCGImagePropertyExifDateTimeOriginal] == nil)
      #expect((props[kCGImagePropertyOrientation] as? Int) ?? 1 == 1)
    }
    // Small enough for the bucket's 5 MB cap, and the thumbnail is small.
    #expect(out.full.count < 5_242_880 && out.thumb.count < out.full.count)
  }

  @Test func smallPhotosAreNotEnlarged() throws {
    let out = try PhotoEncoding.make(from: cameraFile(300, 400), mirror: false)
    #expect((out.width, out.height) == (300, 400))
    #expect((Decoded(out.thumb).width, Decoded(out.thumb).height) == (270, 360))
  }

  @Test func notAPhotoIsRefused() {
    #expect(throws: InputError.self) { try PhotoEncoding.make(from: Data("hello".utf8), mirror: false) }
  }

  @Test func anImportedPhotoKeepsItsDate() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let out = try PhotoEncoding.make(from: cameraFile(400, 300), mirror: false, now: now)
    #expect(out.takenAt.map(Stored.iso) == "2026-11-10T06:15:02.000Z")
    // Without an offset: Helsinki time (EET, +02:00 in November).
    #expect(PhotoEncoding.takenAt(original: "2026:11:10 08:15:02", offset: nil, now: now).map(Stored.iso) == "2026-11-10T06:15:02.000Z")
    #expect(PhotoEncoding.takenAt(original: "2026:11:10 08:15:02", offset: "-05:30", now: now).map(Stored.iso) == "2026-11-10T13:45:02.000Z")
    // A camera clock in the future: now.
    #expect(PhotoEncoding.takenAt(original: "2031:01:01 00:00:00", offset: "+00:00", now: now) == now)
    #expect(PhotoEncoding.takenAt(original: nil, offset: nil, now: now) == nil)
    #expect(try PhotoEncoding.make(from: cameraFile(400, 300, date: nil, offset: nil), mirror: false).takenAt == nil)
  }
}

@Suite struct SavePhotoTests {
  private let at = Date(timeIntervalSince1970: 1_794_000_000)

  @Test func savedOnThePhone() throws {
    let database = try memoryDatabase()
    let takenAt = try #require(Timestamp.parse("2026-11-10T23:30:02.123Z"))
    let paths = database.newPhotoPaths(pose: "Face front", takenAt: takenAt)
    #expect(paths.path.range(of: #"^00000000-0000-0000-0000-000000000001/face_front/20261110T233002Z-[a-z0-9]{6}\.jpg$"#, options: .regularExpression) != nil)
    #expect(paths.thumbPath == paths.path.replacingOccurrences(of: ".jpg", with: "_thumb.jpg"))

    let id = try database.savePhoto(
      pose: "Face front", takenAt: takenAt, path: paths.path, thumbPath: paths.thumbPath, width: 1200, height: 1600, now: at)
    let photos = try database.writer.read { try Readouts.progressPhotos($0) }
    #expect(photos.count == 1)
    let p = try #require(photos.first)
    // Shown at once, in Helsinki's day.
    #expect(p.id == id && p.pose == "face_front" && p.day == "2026-11-11")
    #expect((p.path, p.thumbPath, p.width, p.height) == (paths.path, paths.thumbPath, 1200, 1600))
    let takenStored = try database.writer.read { try String.fetchOne($0, sql: "SELECT taken_at FROM progress_photos") }
    #expect(takenStored == "2026-11-10T23:30:02.123Z")
    // The photo day it was due on is done.
    #expect(try database.writer.read { try Readouts.lastPhotoDay($0) } == "2026-11-11")
  }

  @Test func deletedAtOnceWithItsFilesNamed() throws {
    let database = try memoryDatabase()
    let id = try database.savePhoto(pose: "front", takenAt: at, path: "u/front/a.jpg", thumbPath: "u/front/a_thumb.jpg", width: 3, height: 4)
    #expect(try database.deletePhoto(id: id) == ["u/front/a.jpg", "u/front/a_thumb.jpg"])
    #expect(try database.writer.read { try Readouts.progressPhotos($0) }.isEmpty)
  }

  @Test func badInputIsRefused() throws {
    let database = try memoryDatabase()
    #expect(throws: InputError.self) { try database.savePhoto(pose: "!", takenAt: at, path: "a", thumbPath: "b", width: 3, height: 4) }
    #expect(throws: InputError.self) { try database.savePhoto(pose: "front", takenAt: at, path: "a", thumbPath: "b", width: 0, height: 4) }
  }

  @Test func reminderTimeIsSavedAndRead() throws {
    let database = try memoryDatabase()
    #expect(throws: InputError.self) {
      try database.savePhotoSettings(poses: ["front"], weekday: 1, frequency: .weekly, secondWeekday: 4, cycleStart: nil, reminderTime: "7:30")
    }
    try database.savePhotoSettings(poses: ["front"], weekday: 1, frequency: .weekly, secondWeekday: 4, cycleStart: nil, reminderTime: "07:30")
    let s = try database.writer.read { try Readouts.photoSettings($0) }
    #expect(s.reminderTime == "07:30")
    let inputs = PhotoReminderInputs(settings: s, lastPhotoDay: nil)
    #expect(inputs.time == (7, 30))
    #expect(inputs.days(today: "2026-11-10", count: 2) == ["2026-11-16", "2026-11-23"])
    // A later change without a time keeps it.
    try database.savePhotoSettings(poses: ["front"], weekday: 2, frequency: .weekly, secondWeekday: 4, cycleStart: nil)
    #expect(try database.writer.read { try Readouts.photoSettings($0) }.reminderTime == "07:30")
  }
}
