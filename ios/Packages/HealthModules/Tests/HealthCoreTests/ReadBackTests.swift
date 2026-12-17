// A saved number in a form's field (ReadBack.swift): shown rounded, saved
// in full while its text is left alone, saved as typed once typed. A slip
// here saves a rounded number with nothing on screen to show it. The
// expected values are the user's own example (0.6452 shown "0.65",
// 2026-12-08) and the typed values themselves.
import Foundation
import Testing

@testable import HealthCore

@Suite struct ReadBackTests {
  @Test func aStoredValueShowsRoundedAndSavesInFullWhenLeftAlone() {
    let f = ReadBack(0.6452)
    #expect(f.text == "0.65")
    #expect(f.value("0.65") == 0.6452)
    #expect(f.value(" 0.65 ") == 0.6452)
    #expect(Format.parseDecimal(f.saving("0.65")) == 0.6452)
  }

  @Test func anEditedValueIsSavedAsTyped() {
    let f = ReadBack(0.6452)
    #expect(f.value("0.7") == 0.7)
    #expect(f.value("0,7") == 0.7)
    #expect(f.saving("0.7") == "0.7")
    #expect(f.value("") == nil)
  }

  /// The label says 0.65: clearing the field and typing 0.65 saves 0.65.
  @Test func aFieldClearedAndRetypedIsSavedAsTyped() {
    var backs = ["sugars": ReadBack(0.6452), "fat": ReadBack(3.125)]
    backs = ReadBack.kept(backs, texts: ["sugars": "", "fat": "3.13"])
    #expect(backs.keys.sorted() == ["fat"])
    backs = ReadBack.kept(backs, texts: ["sugars": "0.65", "fat": "3.13"])
    #expect(backs["sugars"]?.value("0.65") ?? Format.parseDecimal("0.65") == 0.65)
    #expect(backs["fat"]?.value("3.13") == 3.125)
    // A label line edited and typed back.
    let label = LabelReadBack([Micros.make("Omega-3", 0.6452, "g")!])
    #expect(Micros.parseMicroText(label.kept(in: "Omega-3 0,6").saving("Omega-3 0,65 g")).micros.map(\.amount) == [0.65])
    #expect(Micros.parseMicroText(label.kept(in: label.text).saving(label.text)).micros.map(\.amount) == [0.6452])
    // A set's box cleared and typed back.
    var row = SetRow(reps: "8", kg: 22.555, isWarmup: false, rir: "", done: true, doneAt: nil, id: "r")
    row.weight = "22,5"
    row.weight = "22,56"
    #expect(row.kg == 22.56)
  }

  @Test func aTypedValueIsSavedAsTypedAndShowsRoundedAfterwards() {
    let typed = ReadBack(nil)
    #expect(typed.text == "")
    #expect(typed.value("0.6452") == 0.6452)
    // The next time the form opens, from the stored 0.6452.
    #expect(ReadBack(typed.value("0.6452")).text == "0.65")
  }

  @Test func theShownTextIsTwoDecimalsTrimmedAndNeverAFalseZero() {
    #expect(ReadBack(80.456).text == "80.46")
    #expect(ReadBack(22.5).text == "22.5")
    #expect(ReadBack(100).text == "100")
    #expect(ReadBack(1234.5).text == "1\u{a0}234.5")
    #expect(ReadBack(0).text == "0")
    // Below 0.005 two decimals would read 0: two significant digits instead.
    #expect(ReadBack(0.00125).text == "0.0013")
    #expect(ReadBack(0.004).text == "0.004")
    #expect(ReadBack(0.00125).value("0.0013") == 0.00125)
    // A set's weight and a label line: decimal comma, no group spaces.
    #expect(ReadBack(22.555, comma: true).text == "22,56")
    #expect(ReadBack(1000.25, comma: true).text == "1000,25")
    #expect(ReadBack(22.555, comma: true).value("22,56") == 22.555)
  }

  @Test func aValueWithTwoDecimalsOrFewerReadsBackExactly() {
    for x in [12.34, 333.33, 180.25, 3.25, 0.07, 1234.5, 100] {
      #expect(ReadBack(x).value(ReadBack(x).text) == x, "\(x)")
      #expect(Format.parseDecimal(ReadBack(x).text) == x, "\(x)")
    }
  }

  @Test func labelLinesShowRoundedAndUnchangedLinesSaveInFull() {
    let list = [
      Micros.make("Omega-3", 0.6452, "g")!, Micros.make("Calcium", 1200, "mg")!, Micros.make("Vitamin D", 12.345, "µg")!,
    ]
    let label = LabelReadBack(list)
    #expect(label.text == "Omega-3 0,65 g\nCalcium 1200 mg\nVitamin D 12,35 µg")
    let amounts = { (t: String) in
      Dictionary(uniqueKeysWithValues: Micros.parseMicroText(label.saving(t)).micros.map { ($0.key, $0.amount) })
    }
    #expect(amounts(label.text) == ["omega3": 0.6452, "calcium": 1200, "vitamin_d": 12.345])
    // One line edited: that line as typed, the others in full.
    let edited = label.text.replacingOccurrences(of: "Calcium 1200 mg", with: "Calcium 1100 mg")
    #expect(amounts(edited) == ["omega3": 0.6452, "calcium": 1100, "vitamin_d": 12.345])
    #expect(amounts("Omega-3 0,7 g") == ["omega3": 0.7])
  }

  @Test func aSetsRowShowsItsWeightRoundedAndSavesItInFull() {
    var row = SetRow(id: "r")
    row.setKg(22.555)
    #expect(row.weight == "22,56")
    #expect(row.kg == 22.555)
    row.reps = "8"
    #expect(SessionSets.toSetInputs(["A"], ["A": [row]]).map(\.weight_kg) == [22.555])
    row.weight = "23"
    #expect(row.kg == 23)
    #expect(SessionSets.toSetInputs(["A"], ["A": [row]]).map(\.weight_kg) == [23])
  }
}
