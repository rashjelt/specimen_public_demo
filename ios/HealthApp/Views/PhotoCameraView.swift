// Step 8b2: taking progress photos. The live camera in a 3:4 frame
// with the last photo of the same pose laid over it (the ghost, its
// strength on a slider), a self-timer, front or back camera, and a photo
// from the library instead. Retake or Save; saving keeps the photo on the
// phone at once (shown in the gallery, uploaded by the next sync, offline
// too) and moves on to the next pose not taken today; after the last one
// the camera closes.
import AVFoundation
import HealthCore
import HealthData
import PhotosUI
import SwiftUI

struct PhotoCameraView: View {
  let session: UserSession
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      // Observed is two views (its loader row, then the content) made for a
      // List; outside one, a frame on it went to each, and the loader row took
      // half the screen and squeezed the viewer (2026-12-09). The stack takes
      // the frame as one, and the 1 pt row only starts the readout.
      VStack(spacing: 0) {
        Observed(values: session.readouts.photos, gap: 1) { home in
          CameraScreen(session: session, home: home, close: { dismiss() })
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(.black)
    }
    .preferredColorScheme(.dark)
  }
}

/// The camera's choices kept on this phone (Restore defaults clears them).
enum PhotoCameraSettings {
  static let timerKey = "photos.cameraTimer"
}

/// A photo made and waiting for Retake or Save.
private struct Shot {
  let jpegs: PhotoJpegs
  let takenAt: Date
  let preview: UIImage?
}

private struct CameraScreen: View {
  let session: UserSession
  let home: PhotosHome
  let close: () -> Void

  @State private var camera = PhotoCamera()
  @State private var running = false
  @State private var unavailable = false
  @State private var front = true
  @State private var pose: String?
  // Off unless chosen, and the last choice kept: a 3 s wait on every
  // photo held up a photo taken straight away (2026-12-09).
  @AppStorage(PhotoCameraSettings.timerKey) private var timer = 0
  @State private var ghostStrength = 0.35
  @State private var ghost: UIImage?
  @State private var countdown: Int?
  @State private var shot: Shot?
  @State private var working = false
  @State private var status: String?
  @State private var picked: PhotosPickerItem?

  private static let timers = [0, 3, 5, 10]

  private var today: String { FoodDay.dayKey(Date()) }
  /// Poses with a photo today (✓ in the picker; the camera starts at the first without).
  private var takenToday: Set<String> { Set(home.photos.filter { $0.day == today }.map(\.pose)) }
  private var poses: [String] { home.settings.poses }
  private var current: String { pose ?? poses.first { !takenToday.contains($0) } ?? poses.first ?? "front" }
  /// The newest full photo of this pose: the ghost.
  private var ghostPath: String? { home.photos.first { $0.pose == current }?.path }

  var body: some View {
    VStack(spacing: 14) {
      frame
      if let status { Text(status).font(.sm).foregroundStyle(.secondary) }
      if let shot { review(shot) } else { controls }
      Spacer(minLength: 0)
    }
    .padding(.horizontal)
    .padding(.top, 8)
    .toolbar {
      ToolbarItem(placement: .cancellationAction) { Button("Close", action: close) }
      ToolbarItem(placement: .principal) { posePicker }
      ToolbarItemGroup(placement: .primaryAction) {
        PhotosPicker(selection: $picked, matching: .images) { Label("Import from Photos", systemImage: "photo.on.rectangle") }
          .disabled(shot != nil || countdown != nil)
        Button("Switch camera", systemImage: "arrow.triangle.2.circlepath.camera") {
          front.toggle()
          Task { unavailable = await !camera.start(front: front) }
        }
        .disabled(shot != nil || countdown != nil || !running)
      }
    }
    .navigationBarTitleDisplayMode(.inline)
    .task {
      guard await PhotoCamera.allowed() else { return unavailable = true }
      unavailable = await !camera.start(front: front)
      running = !unavailable
    }
    .onDisappear { camera.stop() }
    .task(id: ghostPath) {
      ghost = nil
      if let ghostPath, let url = await session.photoFiles.url(ghostPath) { ghost = await PhotoImage.decode(url) }
    }
    .onChange(of: picked) { _, item in
      guard let item else { return }
      picked = nil
      Task { await importPhoto(item) }
    }
  }

  // MARK: - Pieces

  private var frame: some View {
    Color.black
      .aspectRatio(3 / 4, contentMode: .fit)
      .overlay {
        if let shot {
          if let image = shot.preview { Image(uiImage: image).resizable().scaledToFill() }
        } else {
          if running { CameraPreview(session: camera.session) }
          if let ghost, ghostStrength > 0 {
            Image(uiImage: ghost).resizable().scaledToFill().opacity(ghostStrength).allowsHitTesting(false)
          }
          if let countdown {
            Text("\(countdown)").font(.system(size: 120, weight: .bold)).foregroundStyle(.white).shadow(radius: 8)
          }
          if unavailable {
            Text("Camera not available. Allow camera access in the iPhone's Settings, or import a photo.")
              .multilineTextAlignment(.center).foregroundStyle(.white).padding(24)
          }
        }
        if working { ProgressView().tint(.white) }
      }
      .clipShape(RoundedRectangle(cornerRadius: 16))
  }

  private var posePicker: some View {
    Menu {
      Picker("Pose", selection: Binding(get: { current }, set: { pose = $0 })) {
        ForEach(poses, id: \.self) { p in
          Label(Photos.poseLabel(p), systemImage: takenToday.contains(p) ? "checkmark.circle.fill" : "circle").tag(p)
        }
      }
    } label: {
      HStack(spacing: 4) {
        Text(Photos.poseLabel(current)).font(.base.weight(.semibold))
        Image(systemName: "chevron.down").font(.xs.weight(.semibold))
      }
      .foregroundStyle(.white)
    }
    .disabled(shot != nil || countdown != nil)
    .accessibilityLabel("Pose: \(Photos.poseLabel(current))")
  }

  private var controls: some View {
    VStack(spacing: 14) {
      Button(action: take) {
        Text(timer > 0 ? "Take in \(timer) s" : "Take photo").font(.base.weight(.semibold)).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
      .controlSize(.large)
      .disabled(!running || countdown != nil || working)
      LabeledContent("Timer") {
        Picker("Timer", selection: $timer) {
          ForEach(Self.timers, id: \.self) { Text($0 > 0 ? "\($0) s" : "Off").tag($0) }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 220)
      }
      LabeledContent("Ghost") {
        Slider(value: $ghostStrength, in: 0...0.7).frame(maxWidth: 220).disabled(ghost == nil)
      }
      .accessibilityLabel("Ghost overlay strength")
      Text(
        ghostPath == nil
          ? "No earlier \(Photos.poseLabel(current).lowercased()) photo yet; the ghost appears from next time."
          : "Same place, light and time each time; line yourself up with the ghost."
      )
      .font(.xs).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
  }

  private func review(_ shot: Shot) -> some View {
    HStack(spacing: 12) {
      Button {
        self.shot = nil
      } label: {
        Text("Retake").font(.base.weight(.semibold)).frame(maxWidth: .infinity)
      }
      .buttonStyle(.bordered)
      Button {
        save(shot)
      } label: {
        Text("Save \(Photos.poseLabel(current))").font(.base.weight(.semibold)).frame(maxWidth: .infinity)
      }
      .buttonStyle(.borderedProminent)
    }
    .controlSize(.large)
  }

  // MARK: - Actions

  private func take() {
    status = nil
    Task {
      for n in stride(from: timer, to: 0, by: -1) {
        countdown = n
        try? await Task.sleep(for: .seconds(1))
      }
      countdown = nil
      working = true
      defer { working = false }
      do {
        let data = try await camera.capture()
        let mirror = front
        let jpegs = try await Task.detached(priority: .userInitiated) { try PhotoEncoding.make(from: data, mirror: mirror) }.value
        shot = Shot(jpegs: jpegs, takenAt: Date(), preview: await PhotoImage.decode(jpegs.full))
      } catch {
        status = "Couldn't take the photo, try again."
      }
    }
  }

  private func importPhoto(_ item: PhotosPickerItem) async {
    status = nil
    working = true
    defer { working = false }
    do {
      guard let data = try await item.loadTransferable(type: Data.self) else { throw PhotoCamera.Failure.noPhoto }
      let jpegs = try await Task.detached(priority: .userInitiated) { try PhotoEncoding.make(from: data, mirror: false) }.value
      // A library photo keeps the day it was taken.
      shot = Shot(jpegs: jpegs, takenAt: jpegs.takenAt ?? Date(), preview: await PhotoImage.decode(jpegs.full))
    } catch {
      status = "Couldn't read that photo."
    }
  }

  private func save(_ shot: Shot) {
    let saved = current
    do {
      try session.savePhoto(shot.jpegs, pose: saved, takenAt: shot.takenAt)
    } catch {
      status = "Couldn't save the photo on the phone, try again."
      return
    }
    self.shot = nil
    let done = takenToday.union([saved])
    if let next = poses.first(where: { !done.contains($0) }) {
      pose = next
      status = "\(Photos.poseLabel(saved)) saved, next: \(Photos.poseLabel(next))"
    } else {
      close()
    }
  }
}

extension PhotoImage {
  /// A JPEG made on the phone, for the screen, decoded off the main thread.
  static func decode(_ data: Data) async -> UIImage? {
    await UIImage(data: data)?.byPreparingForDisplay()
  }
}
