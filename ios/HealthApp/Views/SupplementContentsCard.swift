// "One dose contains" on a supplement's edit card (2026-11-26, your pick
// 1A): one card where there were two (the strength, then "+ Paste contents
// from the label"). A switch, Several ingredients, shows the one input that
// counts: the strength (off) or the label box (on). A pasted label always
// replaced the strength in the micronutrients; the two cards didn't say so.
import HealthCore
import SwiftUI

struct SupplementContentsCard: View {
  @Binding var several: Bool
  @Binding var strength: String
  @Binding var unit: String
  @Binding var label: String
  /// The label's lines left to fix (Micros.parseMicroText).
  let skipped: [String]
  let twice: [String]
  /// The strength's own message (too many decimals).
  let strengthError: String?
  /// The strength can't be saved as typed: said under the switch while the
  /// switch hides the field, since Save waits for it.
  let strengthUnsaved: Bool
  /// What a dose adds to the micronutrients, in words.
  let counts: String

  var body: some View {
    Section {
      // One row: the switch's content opens inside it, so no animation on
      // the switch and Motion.appear on what it shows (DESIGN.md "Motion").
      VStack(alignment: .leading, spacing: 0) {
        Toggle(isOn: $several) {
          VStack(alignment: .leading, spacing: 2) {
            Text("Several ingredients").font(.base)
            Text("A multivitamin or a blend: paste its label.").font(.xs).foregroundStyle(.primary.opacity(0.7))
          }
        }
        .frame(minHeight: BoxFieldMetrics.rowHeight)
        Hairline()
        if several {
          VStack(alignment: .leading, spacing: 6) {
            TextEditor(text: $label)
              .font(.sm)
              .frame(minHeight: 100)
              .scrollContentBackground(.hidden)
              .padding(.horizontal, 6)
              .padding(.vertical, 2)
              .chipBackground(radius: 12)
              .accessibilityLabel("Contents of one dose from the label")
            LabelLinesNote(skipped: skipped, twice: twice)
            Text("One per line, as on the label (Folic acid 200 µg).").font(.xs).foregroundStyle(.primary.opacity(0.7))
            if strengthUnsaved {
              Text("The strength can't be saved as typed: switch off Several ingredients to fix it.")
                .font(.xs).foregroundStyle(.red)
            }
          }
          .padding(.top, 4)
          .transition(Motion.appear)
        } else {
          HStack(spacing: 8) {
            Text("Strength").font(.base)
            Spacer(minLength: 0)
            BoxField(text: $strength, width: BoxFieldMetrics.strengthWidth, label: "Strength per dose")
            Picker("Unit", selection: $unit) {
              ForEach(Intake.supplementUnits, id: \.self) { Text($0) }
            }
            .labelsHidden()
            .fixedSize()
          }
          .frame(minHeight: BoxFieldMetrics.rowHeight)
          .transition(Motion.appear)
        }
      }
    } header: {
      CardHeader {
        Text("One dose contains")
      }
    } footer: {
      CardFooter {
        VStack(alignment: .leading, spacing: 6) {
          if !several, let strengthError { Text(strengthError).foregroundStyle(.red) }
          Text(counts)
        }
      }
    }
  }
}
