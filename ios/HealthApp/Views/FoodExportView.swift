// Food → Export (step 8c): a range
// (presets or two dates), JSON or CSV (per ingredient, meal or day) or Raw
// data (JSON, every logged row as stored: RawExport), the summary and size,
// Copy and Share, and the first 4000 characters. Built from the phone's
// copy (Readouts.exportDoc), so it works offline; Save to Files is in the
// share sheet.
import HealthCore
import HealthData
import SwiftUI

struct FoodExportView: View {
  let session: UserSession
  let today: String

  /// nil = Custom range.
  @State private var preset: Export.Preset? = .thisWeek
  @State private var customFrom = Date()
  @State private var customTo = Date()
  @State private var format = Output.nested
  @State private var level: Export.CsvLevel = .meal
  @State private var doc: ExportDoc?
  /// Raw data (JSON), read only while it's the chosen format.
  @State private var raw: String?
  @State private var status: String?

  private enum Output { case nested, csv, raw }

  private var range: (from: String, to: String) {
    if let preset { return Export.presetRange(preset, today: today) }
    let (a, b) = (FoodDay.dayKey(customFrom), FoodDay.dayKey(customTo))
    return (min(a, b), max(a, b))
  }

  private var text: String? {
    switch format {
    case .nested: doc.map(Export.json)
    case .csv: doc.map { Export.csv($0, level) }
    case .raw: raw
    }
  }

  private var footer: String {
    switch format {
    case .nested:
      "Days → meals → ingredients, each with kcal, macros and micronutrients, plus daily totals, meal times, Oura activity and the night's sleep after each day, period averages and targets. Best for AI."
    case .csv: "One row per \(level.rawValue), one column per nutrient. Best for spreadsheets."
    case .raw: "Every logged row exactly as saved, unrounded."
    }
  }

  var body: some View {
    let r = range
    let text = text
    CardList {
      Section {
        Picker("Range", selection: $preset) {
          ForEach(Export.Preset.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
          Text("Custom range").tag(Export.Preset?.none)
        }
        if preset == nil {
          DatePicker("From", selection: $customFrom, in: ...Date(), displayedComponents: .date)
          DatePicker("To", selection: $customTo, in: ...Date(), displayedComponents: .date)
        }
      }
      Section {
        Picker("Format", selection: $format) {
          Text("JSON (nested)").tag(Output.nested)
          Text("CSV (table)").tag(Output.csv)
          Text("Raw data (JSON)").tag(Output.raw)
        }
        if format == .csv {
          Picker("One row per", selection: $level) {
            Text("Ingredient").tag(Export.CsvLevel.ingredient)
            Text("Meal").tag(Export.CsvLevel.meal)
            Text("Day").tag(Export.CsvLevel.day)
          }
        }
      } footer: {
        CardFooter { Text(footer) }
      }
      Section {
        if let doc, let text {
          LabeledContent(
            "\(doc.daysLogged) day\(doc.daysLogged == 1 ? "" : "s") logged, avg \(Format.metric(doc.avgKcal)) kcal",
            value: "\(Format.metric(Double(text.utf8.count) / 1024)) kB")
          Button("Copy") {
            UIPasteboard.general.string = text
            status = "Copied ✓"
          }
          let name =
            format == .raw
            ? RawExport.fileName(from: r.from, to: r.to) : Export.fileName(from: r.from, to: r.to, csv: format == .csv ? level : nil)
          ShareLink(item: ExportFile(text: text, name: name), preview: SharePreview(name))
        } else if status == nil {
          ProgressView()
        }
        if let status { Text(status).font(.sm).foregroundStyle(.secondary) }
      }
      if let text {
        Section(heading: "Preview") {
          Text(text.count > 4000 ? String(text.prefix(4000)) + "\n…" : text)
            .font(.xs.monospaced())
            .textSelection(.enabled)
        }
      }
    }
    .navigationTitle("Export")
    .task(id: "\(r.from) \(r.to)") { await load(r) }
    .task(id: "\(r.from) \(r.to) \(format == .raw)") { await loadRaw(r) }
  }

  private func loadRaw(_ r: (from: String, to: String)) async {
    raw = nil
    guard format == .raw else { return }
    do {
      raw = try await session.rawExport(from: r.from, to: r.to)
    } catch {
      status = "Couldn't read this phone's data: \(error)"
    }
  }

  private func load(_ r: (from: String, to: String)) async {
    status = nil
    do {
      doc = try await session.exportDoc(from: r.from, to: r.to)
    } catch {
      doc = nil
      status = "Couldn't read this phone's data: \(error)"
    }
  }
}

/// The export as a file for the share sheet (Save to Files, AirDrop, Mail).
struct ExportFile: Transferable {
  let text: String
  let name: String

  static var transferRepresentation: some TransferRepresentation {
    FileRepresentation(exportedContentType: .plainText) { file in
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(file.name)
      try Data(file.text.utf8).write(to: url, options: .atomic)
      return SentTransferredFile(url)
    }
  }
}
