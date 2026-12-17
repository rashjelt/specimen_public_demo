// Body → Progress photos (step 8b1):
// the photos by day with a pose filter, a full-screen viewer with Delete,
// and Compare. Images come from the phone's copies (PhotoFiles), fetched
// through short-lived signed links when missing; the thumbnail shows while
// a full photo loads. Taking photos (step 8b2): PhotoCameraView, opened
// from here, Today's photo-day row and the reminder.
import HealthCore
import HealthData
import SwiftUI

/// Today's "Progress photo day": opens the
/// camera; swipe left for Skip (nothing due until the next photo day) and
/// Tomorrow (a full swipe). The row is gone at once.
struct PhotoDayRow: View {
  let session: UserSession
  let today: String
  let due: PhotoDayDue
  let write: ((LocalDatabase) throws -> Void) -> Void

  var body: some View {
    Section {
      Button {
        session.cameraOpen = true
      } label: {
        Label {
          Text("Progress photo day\(due.late > 0 ? " (\(due.late) day\(due.late == 1 ? "" : "s") late)" : "")")
            .fontWeight(.semibold)
            .foregroundStyle(Color.primary)
        } icon: {
          Image(systemName: "camera.fill").foregroundStyle(.tint)
        }
      }
      .accessibilityIdentifier("today.photoDay")
      // Skip, then Tomorrow at the edge: a long swipe moves it to tomorrow,
      // the milder of the two (your order, 2026-11-16).
      .swipeButtons(
        [SwipeButton("Skip", tint: .orange) { write { try $0.postponePhotoDay(today: today, skip: true) } }]
          + (due.canPostpone
            ? [SwipeButton("Tomorrow", tint: .blue) { write { try $0.postponePhotoDay(today: today, skip: false) } }] : []),
        fullSwipe: true)
    }
  }
}

/// Body's row into the photos.
struct ProgressPhotosLink: View {
  let session: UserSession

  var body: some View {
    Section {
      // Medium as Body's openers (10a, 2026-11-24; semibold since 2026-11-11).
      NavigationLink { PhotosView(session: session) } label: { Text("Progress photos").fontWeight(.medium) }
        .accessibilityIdentifier("body.photos")
    }
  }
}

struct PhotosView: View {
  let session: UserSession
  @State private var pose: String?
  @State private var open: ProgressPhoto?

  var body: some View {
    Observed(values: session.readouts.photos) { home in
      PhotoGallery(home: home, files: session.photoFiles, pose: pose) { open = $0 }
        .toolbar {
          ToolbarItem(placement: .topBarTrailing) {
            if !home.photos.isEmpty {
              Menu {
                Picker("Pose", selection: $pose) {
                  Text("All").tag(String?.none)
                  ForEach(home.allPoses, id: \.self) { Text(Photos.poseLabel($0)).tag(Optional($0)) }
                }
              } label: {
                Label(pose.map(Photos.poseLabel) ?? "All", systemImage: "line.3.horizontal.decrease.circle")
                  .labelStyle(.titleAndIcon)
              }
            }
          }
          ToolbarItem(placement: .topBarTrailing) {
            NavigationLink("Compare") { PhotoCompareView(session: session) }
          }
          ToolbarItem(placement: .topBarTrailing) {
            Button("Take photos", systemImage: "camera") { session.cameraOpen = true }
          }
        }
    }
    .inlineTitle("Photos")
    .fullScreenCover(item: $open) { photo in
      PhotoViewer(photo: photo, files: session.photoFiles) {
        try session.deletePhoto(id: photo.id)
        open = nil
      } close: {
        open = nil
      }
    }
  }
}

/// The photos grouped by day, newest first, four to a row.
private struct PhotoGallery: View {
  let home: PhotosHome
  let files: PhotoFiles
  let pose: String?
  let open: (ProgressPhoto) -> Void

  private var days: [(day: String, photos: [ProgressPhoto])] {
    var out: [(day: String, photos: [ProgressPhoto])] = []
    for p in home.photos where pose == nil || p.pose == pose {
      if out.last?.day == p.day { out[out.count - 1].photos.append(p) } else { out.append((p.day, [p])) }
    }
    return out
  }

  var body: some View {
    if home.photos.isEmpty {
      ContentUnavailableView("No photos yet", systemImage: "camera")
    } else {
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 16) {
          ForEach(days, id: \.day) { group in
            VStack(alignment: .leading, spacing: 6) {
              // The day's weight on the right, the number alone (answer 8-3, 2026-11-27).
              HStack {
                Text(Format.dayLabel(group.day)).fontWeight(.medium)
                Spacer()
                if let kg = Photos.dayWeight(home.trend, on: group.day) {
                  Text("\(Format.num(kg, 1)) kg").monospacedDigit()
                }
              }
              .font(.sm)
              .foregroundStyle(.secondary)
              LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                ForEach(group.photos) { p in
                  Button { open(p) } label: {
                    PhotoImage(files: files, path: p.thumbPath)
                      .overlay(alignment: .bottom) {
                        Text(Photos.poseLabel(p.pose))
                          .font(.tiny)
                          .foregroundStyle(.white)
                          .lineLimit(1)
                          .frame(maxWidth: .infinity)
                          .padding(.vertical, 2)
                          .background(.black.opacity(0.45))
                      }
                      .clipShape(RoundedRectangle(cornerRadius: 8))
                  }
                  .buttonStyle(.plain)
                  .accessibilityLabel("\(Photos.poseLabel(p.pose)), \(Format.dayLabel(p.day))")
                }
              }
            }
          }
        }
        .padding()
      }
      .background(Theme.background)
    }
  }
}

/// One full photo on black, with Delete (and a confirm).
private struct PhotoViewer: View {
  let photo: ProgressPhoto
  let files: PhotoFiles
  let delete: () throws -> Void
  let close: () -> Void
  @State private var confirm = false
  @State private var error: String?

  var body: some View {
    NavigationStack {
      PhotoImage(files: files, path: photo.path, fallback: photo.thumbPath, fill: false)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .overlay(alignment: .bottom) {
          if let error { Text(error).foregroundStyle(.red).padding() }
        }
        .navigationTitle(Photos.poseLabel(photo.pose))
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.black, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
          ToolbarItem(placement: .principal) {
            VStack(spacing: 0) {
              Text(Photos.poseLabel(photo.pose)).font(.base.weight(.semibold))
              if let at = photo.takenAt { Text(Format.dateTime(at)).font(.xs).foregroundStyle(.secondary) }
            }
          }
          ToolbarItem(placement: .destructiveAction) {
            Button("Delete", role: .destructive) { confirm = true }.tint(.red)
          }
        }
        .confirmationDialog(
          "Delete this \(Photos.poseLabel(photo.pose).lowercased()) photo from \(Format.dayLabel(photo.day))?",
          isPresented: $confirm, titleVisibility: .visible
        ) {
          Button("Delete", role: .destructive) {
            do { try delete() } catch { self.error = "Couldn't delete, try again." }
          }
        }
    }
  }
}

/// A photo file from the phone's copy, fetched when missing; 3:4 and
/// filled by default (grid tiles), or fitted whole (`fill: false`).
struct PhotoImage: View {
  let files: PhotoFiles
  let path: String
  /// Shown until `path` arrives (the thumbnail of a full photo).
  var fallback: String?
  var fill = true
  @State private var image: UIImage?

  var body: some View {
    Group {
      if fill {
        Theme.background
          .aspectRatio(3 / 4, contentMode: .fit)
          .overlay {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
          }
          .clipped()
      } else if let image {
        Image(uiImage: image).resizable().scaledToFit()
      } else {
        ProgressView().tint(.white)
      }
    }
    .task(id: path) {
      if let fallback, files.file(path) == nil, let f = files.file(fallback) { image = await Self.decode(f) }
      if let url = await files.url(path) { image = await Self.decode(url) }
    }
  }

  /// Decoded off the main thread, so scrolling stays smooth.
  static func decode(_ url: URL) async -> UIImage? {
    await UIImage(contentsOfFile: url.path)?.byPreparingForDisplay()
  }
}
