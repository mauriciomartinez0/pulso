import PulsoCore
import SwiftUI

/// The 4×3 amount keypad (design spec §4.3, §6). Shared by Entrada manual, the edit sheet and budgets.
struct AmountKeypad: View {
    @Binding var input: AmountInput
    /// Called when a digit is refused because the maximum was reached.
    var onMaxReached: () -> Void = {}
    /// Called after any accepted key.
    var onChange: () -> Void = {}

    @ScaledMetric(relativeTo: .title) private var keyHeight: CGFloat = 64

    var body: some View {
        Grid(horizontalSpacing: Theme.Space.s, verticalSpacing: Theme.Space.s) {
            GridRow { digit(1); digit(2); digit(3) }
            GridRow { digit(4); digit(5); digit(6) }
            GridRow { digit(7); digit(8); digit(9) }
            GridRow {
                if input.allowsCents {
                    key(accessibility: Text("Coma decimal")) {
                        Text(verbatim: ",").font(.title)
                    } action: {
                        if input.appendDecimalSeparator() == .accepted { onChange() }
                    }
                } else {
                    Color.clear.frame(height: keyHeight)
                }
                digit(0)
                deleteKey
            }
        }
    }

    private func digit(_ value: Int) -> some View {
        key(accessibility: Text(verbatim: "\(value)")) {
            Text(verbatim: "\(value)").font(.title)
        } action: {
            switch input.append(digit: value) {
            case .accepted: onChange()
            case .maxReached: onMaxReached()
            case .ignored: break
            }
        }
    }

    private var deleteKey: some View {
        key(accessibility: Text("Borrar")) {
            Image(systemName: "delete.left").font(.title2)
        } action: {
            input.deleteBackward()
            onChange()
        }
        .simultaneousGesture(
            LongPressGesture(minimumDuration: 0.5).onEnded { _ in
                input.clear()
                onChange()
            }
        )
        .accessibilityAction(named: Text("Borrar todo")) {
            input.clear()
            onChange()
        }
    }

    private func key<Label: View>(
        accessibility: Text,
        @ViewBuilder label: () -> Label,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            label()
                .frame(maxWidth: .infinity, minHeight: keyHeight)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.sheetControl)
                        .fill(Theme.cardBackground)
                )
                .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.sheetControl))
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.primary)
        .accessibilityLabel(accessibility)
    }
}

/// Amount display used above the keypad.
struct AmountDisplay: View {
    let input: AmountInput
    var isIncome = false
    @ScaledMetric(relativeTo: .largeTitle) private var size: CGFloat = 56
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Text(verbatim: (isIncome ? "+" : "") + input.displayString)
            .font(.system(size: size, weight: .bold, design: .rounded).monospacedDigit())
            .foregroundStyle(input.isEmpty ? Color(uiColor: .tertiaryLabel) : (isIncome ? Theme.income : Color.primary))
            .lineLimit(1)
            .minimumScaleFactor(0.4)
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: input)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(
                input.isEmpty
                    ? Text("Monto, vacío")
                    : Text("Monto, \(MoneyFormatter.spokenString(input.money))")
            )
    }
}

/// A sheet with just the amount and the keypad, for editing an amount inside a `Form`.
struct AmountKeypadSheet: View {
    @Binding var input: AmountInput
    var isIncome = false
    @Environment(\.dismiss) private var dismiss
    @State private var maxReached = false

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                Spacer(minLength: 0)
                AmountDisplay(input: input, isIncome: isIncome)
                if maxReached {
                    Label("Monto máximo alcanzado", systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(Theme.overBudget)
                }
                Spacer(minLength: 0)
                AmountKeypad(input: $input, onMaxReached: { maxReached = true }, onChange: { maxReached = false })
            }
            .padding(Theme.Space.l)
            .background(Theme.screenBackground)
            .navigationTitle("Monto")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Listo") { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}
