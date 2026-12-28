import SwiftUI
import ZapasCore

/// A new version, on top of everything else on the panel.
struct UpdateCard: View {
    @ObservedObject var updater: Updater
    @State private var isOpen = CommandLine.arguments.contains("--news")
    @Environment(\.openURL) private var openURL

    var body: some View {
        Unfold(updater.isOffered ? updater.release : nil, gap: 12) { release in
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 34, height: 34).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title(release)).fontWeight(.semibold)
                        line(release).font(.subheadline).foregroundStyle(Theme.quiet).lineLimit(2)
                    }
                    Spacer(minLength: 4)
                    controls
                }
                if isOpen, updater.stage == .waiting { news(release) }
            }
            .font(.callout)
            .padding(.vertical, 9).padding(.leading, 9).padding(.trailing, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.plate, in: .rect(cornerRadius: 14))
            .padding(.horizontal, -4)
        }
    }

    private func title(_ release: Release) -> String {
        switch updater.stage {
        case .waiting: t("Вийшов «Запас» \(release.version)", "Zapas \(release.version) is out")
        case .downloading: t("Завантажую «Запас» \(release.version)", "Downloading Zapas \(release.version)")
        case .installing: t("Встановлюю «Запас» \(release.version)", "Installing Zapas \(release.version)")
        case .failed: t("Не вдалося оновити", "The update did not work")
        }
    }

    @ViewBuilder private func line(_ release: Release) -> some View {
        switch updater.stage {
        case .waiting:
            if release.news.isEmpty {
                Link(t("Що нового", "What’s new"), destination: Project.releases)
            } else {
                Button { withAnimation(Theme.unfolding) { isOpen.toggle() } } label: {
                    HStack(spacing: 4) {
                        Text(t("Що нового", "What’s new"))
                        Image(systemName: "chevron.down").imageScale(.small).rotationEffect(.degrees(isOpen ? 180 : 0))
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        case .downloading(let done): ProgressView(value: done ?? 0).tint(Theme.plenty).controlSize(.small).padding(.top, 3)
        case .installing: Text(t("Програма перезапуститься сама.", "The app will start again by itself."))
        case .failed(let why): Text(why).help(why)
        }
    }

    @ViewBuilder private var controls: some View {
        switch updater.stage {
        case .waiting:
            Button(t("Пізніше", "Later")) { updater.later() }.buttonStyle(CardButton())
            Button(t("Оновити", "Update")) { updater.install() }.buttonStyle(CardButton(isMain: true))
        case .downloading(let done): Text(done.map(Format.percent) ?? "").monospacedDigit().fontWeight(.semibold)
        case .installing: ProgressView().controlSize(.small)
        case .failed:
            Button(t("Завантажити", "Download")) { openURL(Project.releases) }.buttonStyle(CardButton())
            Button(t("Ще раз", "Try again")) { updater.install() }.buttonStyle(CardButton(isMain: true))
        }
    }

    private func news(_ release: Release) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(release.news, id: \.self) { text in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•").foregroundStyle(Theme.quiet)
                    Text(text).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.leading, 44).padding(.bottom, 2)
    }
}

/// Glass buttons go pale as soon as the panel is not the active window. These look the same all the time.
struct CardButton: ButtonStyle {
    var isMain = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(isMain ? .semibold : .regular)
            .foregroundStyle(isMain ? .white : .primary)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, 11).padding(.vertical, 5)
            .background(isMain ? Theme.action : Theme.plate, in: .capsule)
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(.capsule)
    }
}

/// The rows of the general settings about new versions.
struct UpdateSettings: View {
    @ObservedObject var updater: Updater

    var body: some View {
        LabeledContent(t("Версія", "Version")) {
            HStack(spacing: 8) {
                if updater.isLooking { ProgressView().controlSize(.mini) }
                if let release = updater.release {
                    Text(t("є \(release.version)", "\(release.version) is out")).foregroundStyle(Theme.warning)
                    Button(t("Оновити", "Update")) { updater.install() }.disabled(updater.stage != .waiting)
                } else {
                    if let answer = updater.answer { Text(answer) }
                    Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
                    Button(t("Перевірити", "Check now")) { updater.look(byHand: true) }.disabled(updater.isLooking)
                }
            }
        }
        Toggle(t("Повідомляти про нові версії", "Tell me about new versions"), isOn: $updater.looksByItself)
        Toggle(t("Встановлювати їх без запитань", "Install them without asking"), isOn: $updater.installsByItself).disabled(!updater.looksByItself)
    }
}
