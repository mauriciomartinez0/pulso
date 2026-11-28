import SwiftUI

/// Three-page introduction shown once (design spec §4.6).
struct OnboardingView: View {
    /// The argument is true when the user chose to connect Gmail now.
    let onFinish: (_ connectsGmail: Bool) -> Void

    @Environment(GmailController.self) private var gmail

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
            symbol: "envelope.badge",
            title: "Nequi, automático",
            body: "Si conectas tu Gmail, Pulso registra tus movimientos a partir de los correos de Nequi. Es opcional y puedes hacerlo después en Ajustes.",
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
                        onFinish(false)
                    }
                } label: {
                    Text(pages[index].button)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.horizontal, Theme.Space.l)
                .padding(.bottom, offersGmail ? 0 : Theme.Space.l)

                if offersGmail {
                    Button("Conectar Gmail") { onFinish(true) }
                        .frame(minHeight: Theme.Size.minTarget)
                        .padding(.bottom, Theme.Space.l)
                }
            }
            .toolbar {
                if index < pages.count - 1 {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Omitir") { onFinish(false) }
                    }
                }
            }
        }
        .onAppear {
            if !reduceMotion { pulse.toggle() }
        }
    }

    /// On the last page, when this build can connect Gmail and it isn't connected yet.
    private var offersGmail: Bool {
        guard index == pages.count - 1 else { return false }
        return switch gmail.status {
        case .disconnected, .expired: true
        case .loading, .notConfigured, .connected: false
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
