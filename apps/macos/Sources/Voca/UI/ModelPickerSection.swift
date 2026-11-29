import SwiftUI

/// Раздел настроек с выбором модели распознавания.
///
/// Живёт отдельным файлом, а не внутри SettingsView: у него своя логика
/// загрузки, удаления и подтверждений, и в общем файле настроек она тонула.
struct ModelPickerSection: View {
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var recognizer = SpeechRecognizer.shared

    /// Размеры установленных моделей. Считаются вне главного актора: обход
    /// каталога на полгигабайта при каждой перерисовке подвесил бы окно.
    @State private var installedSizes: [RecognitionModel: Int64] = [:]
    /// Модели, у которых на диске лежат все файлы манифеста. Размер есть и у
    /// оборванной загрузки, а она должна получить кнопку «Загрузить».
    @State private var completeModels: Set<RecognitionModel> = []
    @State private var pendingDownload: RecognitionModel?
    @State private var pendingDeletion: RecognitionModel?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(RecognitionModel.allCases.enumerated()), id: \.element.id) { index, model in
                if index > 0 { Divider() }
                row(for: model)
            }
            Divider()
            footer
        }
        .task { await refreshSizes() }
        .alert(
            "Загрузить модель?",
            isPresented: Binding(
                get: { pendingDownload != nil },
                set: { if !$0 { pendingDownload = nil } }
            )
        ) {
            Button("Загрузить") {
                guard let model = pendingDownload else { return }
                pendingDownload = nil
                // Загружается та модель, которой будет пользоваться диктовка:
                // иначе загрузка невыбранной вытесняла бы выбранную из памяти.
                prefs.recognitionModel = model
                Task {
                    await recognizer.prepare(model, allowDownload: true)
                    await refreshSizes()
                }
            }
            Button("Отмена", role: .cancel) { pendingDownload = nil }
        } message: {
            Text(downloadPrompt)
        }
        .alert(
            "Удалить модель?",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            )
        ) {
            Button("Удалить", role: .destructive) {
                guard let model = pendingDeletion else { return }
                pendingDeletion = nil
                Task {
                    await recognizer.delete(model)
                    await refreshSizes()
                }
            }
            Button("Отмена", role: .cancel) { pendingDeletion = nil }
        } message: {
            Text(deletionPrompt)
        }
    }

    // MARK: - Строка модели

    private func row(for model: RecognitionModel) -> some View {
        let isSelected = prefs.recognitionModel == model
        let installed = installedSizes[model]

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: VocaTheme.space3) {
                Button {
                    select(model)
                } label: {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? VocaTheme.accent : .secondary)
                        .font(.system(size: 15))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Выбрать \(model.displayName)")

                VStack(alignment: .leading, spacing: 3) {
                    Text(model.displayName).font(.body.weight(.medium))
                    Text(model.summary).font(.caption).foregroundStyle(.secondary)
                    Text("\(sizeLabel(for: model, installed: installed)), \(model.languagesDescription)")
                        .font(.caption)
                        .foregroundStyle(VocaTheme.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                actions(for: model, installed: completeModels.contains(model), partial: installed != nil)
            }
            if isSelected { status }
        }
        .padding(14)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func actions(for model: RecognitionModel, installed: Bool, partial: Bool) -> some View {
        if installed {
            Button("Удалить", role: .destructive) { pendingDeletion = model }
                .buttonStyle(.bordered)
                .controlSize(.small)
        } else {
            HStack(spacing: VocaTheme.space2) {
                // Оборванная загрузка занимает место, и удалить её можно, не докачивая.
                if partial {
                    Button("Удалить", role: .destructive) { pendingDeletion = model }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                Button("Загрузить") { pendingDownload = model }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
    }

    @ViewBuilder
    private var status: some View {
        switch recognizer.state {
        case .notDownloaded:
            EmptyView()
        case .downloading(let fraction):
            HStack(spacing: 8) {
                ProgressView(value: fraction).controlSize(.small).frame(width: 140)
                Text("Загрузка, \(Int(fraction * 100))%").font(.caption).foregroundStyle(.secondary)
            }
        case .preparing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Готовится").font(.caption).foregroundStyle(.secondary)
            }
        case .ready:
            Label("Готова к работе", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(VocaTheme.success)
        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(VocaTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                // Через reload, а не prepare: после расхождения контрольных
                // сумм повторная загрузка заперта до явной просьбы человека.
                Button("Загрузить заново") {
                    Task {
                        await recognizer.reloadAfterIntegrityFailure(prefs.recognitionModel)
                        await refreshSizes()
                    }
                }
                .controlSize(.small)
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Занято моделями: \(totalSizeLabel)")
                .font(.caption)
        }
        .padding(14)
    }

    // MARK: - Действия

    private func select(_ model: RecognitionModel) {
        prefs.recognitionModel = model
        guard completeModels.contains(model) else {
            pendingDownload = model
            return
        }
        Task { await recognizer.prepare(model) }
    }

    private func refreshSizes() async {
        let (sizes, complete) = await Task.detached(priority: .utility) {
            () -> ([RecognitionModel: Int64], Set<RecognitionModel>) in
            var sizes: [RecognitionModel: Int64] = [:]
            var complete: Set<RecognitionModel> = []
            for model in RecognitionModel.allCases {
                if let size = await SpeechRecognizer.shared.installedSizeBytes(model) {
                    sizes[model] = size
                }
                if await SpeechRecognizer.shared.isInstalled(model) { complete.insert(model) }
            }
            return (sizes, complete)
        }.value
        installedSizes = sizes
        completeModels = complete
    }

    // MARK: - Тексты

    private func sizeLabel(for model: RecognitionModel, installed: Int64?) -> String {
        if let installed, completeModels.contains(model) { return Self.format(installed) }
        return "~\(Self.format(model.approximateSizeBytes))"
    }

    private var totalSizeLabel: String {
        let total = installedSizes.values.reduce(0, +)
        return total > 0 ? Self.format(total) : "ничего"
    }

    private var downloadPrompt: String {
        guard let model = pendingDownload else { return "" }
        return
            "\(model.displayName) занимает примерно \(Self.format(model.approximateSizeBytes)). Загрузка идёт из интернета один раз, дальше модель работает без сети."
    }

    private var deletionPrompt: String {
        guard let model = pendingDeletion else { return "" }
        let size = installedSizes[model].map(Self.format) ?? Self.format(model.approximateSizeBytes)
        if prefs.recognitionModel == model {
            return
                "\(model.displayName) выбрана для диктовки. После удаления распознавание перестанет работать, пока вы не выберете другую модель или не загрузите эту заново. Освободит \(size)."
        }
        return "Освободит \(size). Загрузить заново можно в любой момент."
    }

    private static func format(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .file
        formatter.allowedUnits = [.useMB, .useGB]
        return formatter.string(fromByteCount: bytes)
    }
}
