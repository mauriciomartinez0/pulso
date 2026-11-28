import SwiftUI

/// Three-page introduction shown once (design spec §4.6).
struct OnboardingView: View {
    let onFinish: () -> Void

    private struct Page {
        let symbol: String
        let title: LocalizedStringKey
        let body: LocalizedStringKey
        let button: LocalizedStringKey
    }

    private let pages: [Page] = [
        Page(
            symbol: "waveform.path.ecg",
            title: "Tus gastos, al día",
            body: "Registra un gasto en segundos y mira cuánto llevas en el mes.",
            button: "Siguiente"
        ),
        Page(
            symbol: "lock.shield",
            title: "Tus datos no salen de tu iPhone",
            body: "Pulso funciona sin internet y sin cuenta. Nadie más ve tus movimientos.",
            button: "Siguiente"
        ),
        Page(
            symbol: "message.badge",
            title: "Pronto, automático",
            body: "Muy pronto Pulso registrará tus compras a partir de los mensajes de tu banco. Mientras tanto, toca + para agregar un gasto.",
            button: "Empezar"
        ),
    ]

    @State private var index = 0
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .largeTitle) private var symbolSize: CGFloat = 72

    var body: some View {
        NavigationStack {
            VStack(spacing: Theme.Space.l) {
                TabView(selection: $index) {
                    ForEach(pages.indices, id: \.self) { i in
                        pageView(pages[i], isFirst: i == 0)
                            .tag(i)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
                .indexViewStyle(.page(backgroundDisplayMode: .always))

                Button {
                    if index < pages.count - 1 {
                        if reduceMotion { index += 1 } else { withAnimation { index += 1 } }
                    } else {
                        onFinish()
                    }
                } label: {
                    Text(pages[index].button)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, Theme.Space.l)
            }
            .toolbar {
                if index < pages.count - 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Omitir") { onFinish() }
                    }
                }
            }
        }
        .onAppear {
            if !reduceMotion { pulse.toggle() }
        }
    }

    private func pageView(_ page: Page, isFirst: Bool) -> some View {
        VStack(spacing: Theme.Space.l) {
            Spacer(minLength: 0)
            Image(systemName: page.symbol)
                .font(.system(size: symbolSize))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Theme.accent)
                .symbolEffect(.pulse, options: .nonRepeating, value: isFirst && pulse)
                .accessibilityHidden(true)
            Text(page.title)
                .font(.largeTitle.bold())
            Text(page.body)
                .font(.body)
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 340)
        .padding(.horizontal, Theme.Space.l)
        .padding(.bottom, Theme.Space.xxxl)
    }
}
