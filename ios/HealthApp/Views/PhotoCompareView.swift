// Body → Progress photos → Compare (step 8b1): two
// dates of one pose, as a before/after
// slider or side by side, with each day's weight as Photos shows it and
// the change between them. The first photo against the latest by default.
import HealthCore
import HealthData
import SwiftUI

struct PhotoCompareView: View {
  let session: UserSession

  var body: some View {
    Observed(values: session.readouts.photos) { home in
      CompareContent(home: home, files: session.photoFiles)
    }
    .inlineTitle("Compare")
  }
}

private struct CompareContent: View {
  let home: PhotosHome
  let files: PhotoFiles
  @State private var pose: String?
  @State private var beforeId: String?
  @State private var afterId: String?
  @State private var sideBySide = false
  @State private var split = 0.5

  /// Poses with at least two photos.
  private var available: [String] {
    home.allPoses.filter { pose in home.photos.filter { $0.pose == pose }.count >= 2 }
  }

  var body: some View {
    let shownPose = pose.flatMap { available.contains($0) ? $0 : nil } ?? available.first
    let list = home.photos.filter { $0.pose == shownPose }.sorted { ($0.takenAt ?? .distantPast) < ($1.takenAt ?? .distantPast) }
    if let shownPose, let pair = Photos.defaultPair(list, day: \.day) {
      let before = list.first { $0.id == beforeId } ?? pair.before
      let after = list.first { $0.id == afterId } ?? pair.after
      CardList {
        Section {
          Picker("Pose", selection: Binding(get: { shownPose }, set: { p in still { pose = p; beforeId = nil; afterId = nil } })) {
            ForEach(available, id: \.self) { Text(Photos.poseLabel($0)).tag($0) }
          }
          Picker("Before", selection: Binding(get: { before.id }, set: { id in still { beforeId = id } })) {
            ForEach(list) { Text(Format.dayLabel($0.day)).tag($0.id) }
          }
          Picker("After", selection: Binding(get: { after.id }, set: { id in still { afterId = id } })) {
            ForEach(list) { Text(Format.dayLabel($0.day)).tag($0.id) }
          }
          WebSegmented(selection: $sideBySide, options: [(false, "Slider"), (true, "Side by side")], inCard: true)
        }
        Section {
          if sideBySide {
            HStack(spacing: 6) {
              PhotoImage(files: files, path: before.path, fallback: before.thumbPath)
              PhotoImage(files: files, path: after.path, fallback: after.thumbPath)
            }
            .clipShape(RoundedRectangle(cornerRadius: 12))
          } else {
            BeforeAfterSlider(before: before, after: after, files: files, split: $split)
          }
        }
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        WeightSection(trend: home.trend, before: before.day, after: after.day)
      }
    } else {
      ContentUnavailableView(
        "Nothing to compare yet", systemImage: "rectangle.split.2x1",
        description: Text("Compare needs at least two photos of the same pose."))
    }
  }

  /// A new pose or date set without animation: animated, the changed row
  /// jumped out of line with the rows around it for a moment.
  private func still(_ change: () -> Void) {
    var t = Transaction()
    t.disablesAnimations = true
    withTransaction(t, change)
  }
}

/// The after photo, with the before photo over it up to the handle.
private struct BeforeAfterSlider: View {
  let before: ProgressPhoto
  let after: ProgressPhoto
  let files: PhotoFiles
  @Binding var split: Double

  var body: some View {
    PhotoImage(files: files, path: after.path, fallback: after.thumbPath)
      .overlay {
        GeometryReader { geo in
          let x = geo.size.width * split
          ZStack(alignment: .leading) {
            PhotoImage(files: files, path: before.path, fallback: before.thumbPath)
              .mask(alignment: .leading) { Rectangle().frame(width: x) }
            Rectangle().fill(.white).frame(width: 2).shadow(radius: 2).offset(x: x - 1)
            Image(systemName: "arrow.left.and.right")
              .font(.xs.weight(.semibold))
              .foregroundStyle(.black)
              .frame(width: 36, height: 36)
              .background(.white, in: Circle())
              .shadow(radius: 2)
              .position(x: x, y: geo.size.height / 2)
          }
          .contentShape(Rectangle())
          .gesture(
            DragGesture(minimumDistance: 0).onChanged { split = min(1, max(0, $0.location.x / max(1, geo.size.width))) })
        }
      }
      .overlay(alignment: .topLeading) { tag("Before") }
      .overlay(alignment: .topTrailing) { tag("After") }
      .clipShape(RoundedRectangle(cornerRadius: 16))
      .accessibilityElement()
      .accessibilityLabel("Before and after")
      .accessibilityValue("\(Int(jsRound(split * 100))) percent before")
      .accessibilityAdjustableAction { direction in
        split = min(1, max(0, split + (direction == .increment ? 0.1 : -0.1)))
      }
  }

  private func tag(_ text: String) -> some View {
    Text(text)
      .font(.xs)
      .foregroundStyle(.white)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(.black.opacity(0.5), in: RoundedRectangle(cornerRadius: 4))
      .padding(8)
  }
}

/// Each day's weight as Photos shows it (`Photos.dayWeight`), and the
/// change between those two.
private struct WeightSection: View {
  let trend: [TrendPoint]
  let before: String
  let after: String

  var body: some View {
    let wB = Photos.dayWeight(trend, on: before)
    let wA = Photos.dayWeight(trend, on: after)
    Section {
      LabeledContent(Format.dayLabel(before), value: wB.map { "\(Format.num($0, 1)) kg" } ?? "—")
      LabeledContent(Format.dayLabel(after), value: wA.map { "\(Format.num($0, 1)) kg" } ?? "—")
    } footer: {
      CardFooter {
        if let wA, let wB {
          let weeks = Int(jsRound(Double(WeightTrend.daysBetween(before, after)) / 7))
          Text("\(Format.signed(wA - wB, 1)) kg over \(weeks) week\(weeks == 1 ? "" : "s")").monospacedDigit()
        }
      }
    }
    .monospacedDigit()
  }
}
