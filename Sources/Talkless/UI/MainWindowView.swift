import AppKit
import SwiftUI
import TalklessCore
import UniformTypeIdentifiers

/// Configura la ventana con barra de título oculta y apariencia sincronizada con el tema.
private struct WindowThemeStyler: NSViewRepresentable {
    let theme: AppTheme

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            applyTheme(to: view.window)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        applyTheme(to: nsView.window)
    }

    private func applyTheme(to window: NSWindow?) {
        guard let window else { return }
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.styleMask.insert(.fullSizeContentView)
        window.styleMask.remove(.resizable)
        window.standardWindowButton(.zoomButton)?.isEnabled = false
        let fixedSize = NSSize(width: 1040, height: 700)
        window.minSize = fixedSize
        window.maxSize = fixedSize

        let desired: NSAppearance?
        switch theme {
        case .system: desired = nil
        case .dark: desired = NSAppearance(named: .darkAqua)
        case .light: desired = NSAppearance(named: .aqua)
        }
        if window.appearance?.name != desired?.name {
            window.appearance = desired
        }
    }
}

/// Fondo de vidrio esmerilado nativo para la barra lateral (sin desalineaciones ni lag).
private struct SidebarGlassView: NSViewRepresentable {
    let theme: AppTheme

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        applyTheme(to: view)
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        applyTheme(to: nsView)
    }

    private func applyTheme(to view: NSVisualEffectView) {
        switch theme {
        case .system: view.appearance = nil
        case .dark: view.appearance = NSAppearance(named: .darkAqua)
        case .light: view.appearance = NSAppearance(named: .aqua)
        }
    }
}

enum SidebarTab: String, CaseIterable, Identifiable {
    case home = "Inicio"
    case statistics = "Estadísticas"
    case history = "Historial"
    case files = "Archivos"
    case enginesAI = "Motores e IA"
    case settings = "Ajustes"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .home: return "house"
        case .statistics: return "chart.bar.xaxis"
        case .history: return "clock.arrow.circlepath"
        case .files: return "doc.badge.plus"
        case .enginesAI: return "cpu"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class MainWindowState: ObservableObject {
    @Published var selectedTab: SidebarTab = .home
    @Published var searchQuery: String = ""
    @Published var showFavoritesOnly: Bool = false
    @Published var isDropTargeted: Bool = false
    @Published var newDictSpoken: String = ""
    @Published var newDictReplacement: String = ""
    @Published var newSnippetTrigger: String = ""
    @Published var newSnippetExpansion: String = ""
    @Published var newRuleAppName: String = ""
    @Published var newRuleMode: AIModePreset = .formalEmail
}

struct MainWindowView: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var controller: AppController
    @ObservedObject var permissions: PermissionManager
    @StateObject private var uiState = MainWindowState()

    init(controller: AppController) {
        self.controller = controller
        self.permissions = controller.permissions
    }

    private var preferredScheme: ColorScheme? {
        switch controller.settings.theme {
        case .system: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }

    private var isDark: Bool {
        switch controller.settings.theme {
        case .dark: return true
        case .light: return false
        case .system: return colorScheme == .dark
        }
    }

    private var detailBackground: Color { isDark ? Color.black : Color.white }
    private var rowBackground: Color {
        isDark
            ? Color(nsColor: NSColor(red: 0.055, green: 0.055, blue: 0.062, alpha: 1.0))
            : Color(nsColor: NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0))
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebarView
                .frame(width: 212)

            Rectangle()
                .fill(isDark ? Color.white.opacity(0.10) : Color.black.opacity(0.08))
                .frame(width: 1)
                .ignoresSafeArea()

            // Área de contenido principal fija y alineada de borde a borde
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(detailBackground)
                .ignoresSafeArea(.container, edges: .top)
        }
        .background(WindowThemeStyler(theme: controller.settings.theme))
        .preferredColorScheme(preferredScheme)
        .frame(width: 1040, height: 700)
        .onAppear {
            permissions.refresh()
        }
    }

    // MARK: - Barra lateral fija (bloqueada siempre visible)
    private var sidebarView: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Marca Talkless debajo de los semáforos de macOS
            HStack(spacing: 8) {
                Image(systemName: "waveform")
                    .font(.system(size: 16, weight: .bold))
                Text(AppInfo.name)
                    .font(.system(size: 15, weight: .bold))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 16)
            .padding(.top, 42)
            .padding(.bottom, 14)

            // Navegación
            VStack(spacing: 4) {
                ForEach(SidebarTab.allCases) { tab in
                    let isSelected = uiState.selectedTab == tab
                    Button {
                        uiState.selectedTab = tab
                        controller.activityTracker.recordTabVisit(tab.rawValue)
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                .frame(width: 18)
                            Text(tab.rawValue)
                                .font(.system(size: 13.5, weight: isSelected ? .semibold : .regular))
                            Spacer()
                        }
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .fill(isSelected
                                      ? (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08))
                                      : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)

            Spacer()

            Divider()
                .padding(.horizontal, 12)

            VStack(alignment: .leading, spacing: 2) {
                Text(AppInfo.name)
                    .font(.caption.bold())
                Text(AppInfo.fullCredit)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(SidebarGlassView(theme: controller.settings.theme).ignoresSafeArea())
        .ignoresSafeArea(.container, edges: .top)
    }

    @ViewBuilder
    private var detailContent: some View {
        switch uiState.selectedTab {
        case .home:
            HomeDashboardView(
                controller: controller,
                permissions: permissions,
                onOpenHistory: { uiState.selectedTab = .history },
                onOpenSettings: { uiState.selectedTab = .settings }
            )
            .padding(.top, 16)
        case .statistics:
            StatisticsView(
                controller: controller,
                tracker: controller.activityTracker
            )
            .padding(.top, 16)
        case .history:
            historyView
                .padding(.top, 16)
        case .files:
            filesView
                .padding(.top, 16)
        case .enginesAI:
            enginesAIView
                .padding(.top, 16)
        case .settings:
            settingsView
                .padding(.top, 16)
        }
    }

    // MARK: - Historial
    private var historyView: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Buscar en el historial...", text: $uiState.searchQuery)
                    .textFieldStyle(.roundedBorder)
                Toggle(isOn: $uiState.showFavoritesOnly) {
                    Label("Favoritos", systemImage: uiState.showFavoritesOnly ? "star.fill" : "star")
                }
                .toggleStyle(.button)
                .controlSize(.regular)

                Menu("Exportar") {
                    ForEach(HistoryExportFormat.allCases) { format in
                        Button(format.rawValue) {
                            controller.exportHistory(format: format)
                        }
                    }
                }
                .disabled(controller.history.isEmpty)
                Button("Limpiar todo", role: .destructive) {
                    controller.clearHistory()
                }
                .disabled(controller.history.isEmpty)
            }
            .padding()

            Divider()

            let filtered = controller.history.filter { rec in
                let matchesSearch = uiState.searchQuery.isEmpty || rec.finalText.localizedCaseInsensitiveContains(uiState.searchQuery)
                let matchesFav = !uiState.showFavoritesOnly || rec.isFavorite
                return matchesSearch && matchesFav
            }

            if filtered.isEmpty {
                ContentUnavailableView(
                    "Sin transcripciones",
                    systemImage: "text.bubble",
                    description: Text("Tus dictados y transcripciones aparecerán aquí.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(filtered) { record in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(record.targetAppName ?? record.sourceName)
                                .font(.caption.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15))
                                .clipShape(Capsule())
                            Text(formatSpokenDuration(record.durationSeconds))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                controller.toggleFavorite(record)
                            } label: {
                                Image(systemName: record.isFavorite ? "star.fill" : "star")
                                    .foregroundStyle(record.isFavorite ? .yellow : .secondary)
                            }
                            .buttonStyle(.borderless)
                            .help("Marcar como favorito")

                            if controller.settings.aiProvider != .disabled {
                                if controller.reprocessingRecordID == record.id {
                                    ProgressView().controlSize(.small)
                                } else {
                                    Menu {
                                        ForEach(AIModePreset.allCases.filter { $0 != .custom }) { mode in
                                            Button(mode.displayName) {
                                                controller.reprocessRecord(record, with: mode)
                                            }
                                        }
                                    } label: {
                                        Image(systemName: "sparkles")
                                    }
                                    .menuStyle(.borderlessButton)
                                    .frame(width: 24)
                                    .help("Re-procesar con IA y copiar")
                                }
                            }

                            Button {
                                controller.copyRecord(record)
                            } label: {
                                Image(systemName: "doc.on.doc")
                            }
                            .buttonStyle(.borderless)
                            .help("Copiar texto")

                            Button(role: .destructive) {
                                controller.deleteRecord(record)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                            .help("Eliminar")
                        }
                        Text(record.finalText)
                            .textSelection(.enabled)
                    }
                    .padding(.vertical, 4)
                    .listRowBackground(rowBackground)
                }
                .scrollContentBackground(.hidden)
                .background(detailBackground)
            }
        }
        .background(detailBackground)
    }

    // MARK: - Archivos y Modo Reuniones
    private var filesView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(spacing: 12) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 38))
                        .foregroundStyle(.secondary)
                    Text("Arrastra un archivo de audio o video aquí")
                        .font(.title3.bold())
                    Text("Soporta MP4, MOV, M4V, WAV, M4A, MP3 y FLAC con Parakeet Ultra en local.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)

                    Button("Elegir audio o video...") {
                        controller.pickAndTranscribeMediaFile()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(controller.isTranscribingFile)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
                .padding()
                .background(
                    RoundedRectangle(cornerRadius: 14)
                        .strokeBorder(
                            uiState.isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.35),
                            style: StrokeStyle(lineWidth: 2, dash: [8])
                        )
                )
                .onDrop(of: [.fileURL], isTargeted: $uiState.isDropTargeted) { providers in
                    guard let first = providers.first else { return false }
                    _ = first.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            controller.transcribeImportedFile(url: url)
                        }
                    }
                    return true
                }

                if controller.isTranscribingFile || !controller.fileTranscriptionStatus.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(controller.fileTranscriptionStatus)
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            if controller.isTranscribingFile {
                                Text("\(Int(round(controller.fileTranscriptionProgress * 100)))%")
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if controller.isTranscribingFile {
                            ProgressView(value: controller.fileTranscriptionProgress)
                        }
                    }
                    .padding(14)
                    .background(rowBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                }

                // Modo Reuniones (Micrófono + Audio del sistema)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Label("Modo Reuniones (Micrófono + Audio del sistema)", systemImage: "person.2.wave.2")
                                .font(.headline)
                            Text("Graba tu voz y el audio de Zoom, Meet, Teams o YouTube a la vez y transcribe toda la reunión en local.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            controller.toggleMeetingRecording()
                        } label: {
                            Label(
                                controller.isMeetingRecording
                                    ? "Detener (\(formatSpokenDuration(controller.meetingElapsedSeconds)))"
                                    : "Grabar reunión",
                                systemImage: controller.isMeetingRecording ? "stop.circle.fill" : "record.circle"
                            )
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(controller.isMeetingRecording ? .red : .accentColor)
                        .disabled(controller.isTranscribingFile)
                    }

                    if let err = controller.meetingErrorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                .padding(16)
                .background(rowBackground)
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding(24)
        }
        .background(detailBackground)
    }

    // MARK: - Motores e IA (Plug-in Ready)
    private var enginesAIView: some View {
        Form {
            Section("Motor de transcripción (TranscriptionEngine)") {
                Picker("Motor activo", selection: $controller.settings.selectedEngine) {
                    ForEach(TranscriptionEngineKind.allCases) { engine in
                        Text(engine.displayName).tag(engine)
                    }
                }
                Text(controller.settings.selectedEngine.subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if controller.settings.selectedEngine == .parakeetUltra {
                    let modelURL = URL(fileURLWithPath: controller.settings.parakeetModelPath, isDirectory: true)
                    let found = ParakeetUltraEngine.isModelAvailable(at: modelURL)
                    HStack {
                        Image(systemName: found ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(found ? .green : .orange)
                        Text(found ? "Modelo Parakeet Ultra CoreML detectado y listo" : "Modelo no encontrado en la ruta indicada")
                            .font(.subheadline)
                    }
                    TextField("Ruta del modelo Parakeet Ultra", text: $controller.settings.parakeetModelPath)
                }
            }

            Section("Mejora de texto con IA (Post-procesamiento)") {
                Picker("Proveedor de IA", selection: $controller.settings.aiProvider) {
                    ForEach(AIProviderKind.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }

                if controller.settings.aiProvider != .disabled {
                    Picker("Modo de redacción", selection: $controller.settings.aiModePreset) {
                        ForEach(AIModePreset.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }

                    if controller.settings.aiProvider != .localOllama {
                        SecureField("API Key", text: $controller.settings.aiAPIKey)
                    }

                    TextField(
                        "Modelo (por defecto: \(controller.settings.aiProvider.defaultModel))",
                        text: $controller.settings.aiModelName
                    )
                    TextField(
                        "Endpoint (por defecto: \(controller.settings.aiProvider.defaultEndpoint))",
                        text: $controller.settings.aiEndpointURL
                    )

                    if controller.settings.aiModePreset == .custom {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Instrucciones personalizadas")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextEditor(text: $controller.settings.aiSystemPrompt)
                                .frame(height: 80)
                                .font(.body)
                        }
                    }
                } else {
                    Text("Cuando está desactivado, Talkless pega exactamente lo que transcribe Parakeet Ultra sin enviar texto a ninguna IA externa.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Diccionario personal (reemplazos automáticos)") {
                HStack(spacing: 8) {
                    TextField("Cuando escuche (ej. talcules)", text: $uiState.newDictSpoken)
                        .textFieldStyle(.roundedBorder)
                    Image(systemName: "arrow.right")
                        .foregroundStyle(.secondary)
                    TextField("Escribir (ej. Talkless)", text: $uiState.newDictReplacement)
                        .textFieldStyle(.roundedBorder)
                    Button("Agregar") {
                        let s = uiState.newDictSpoken.trimmingCharacters(in: .whitespacesAndNewlines)
                        let r = uiState.newDictReplacement.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !s.isEmpty, !r.isEmpty else { return }
                        controller.settings.dictionaryReplacements.append(DictionaryReplacement(spoken: s, replacement: r))
                        uiState.newDictSpoken = ""
                        uiState.newDictReplacement = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if controller.settings.dictionaryReplacements.isEmpty {
                    Text("Agrega nombres propios, marcas o términos técnicos para corregirlos automáticamente.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(controller.settings.dictionaryReplacements) { item in
                        HStack {
                            Text(item.spoken)
                                .font(.system(.body, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Image(systemName: "arrow.right")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.replacement)
                                .font(.body.bold())
                            Spacer()
                            Button(role: .destructive) {
                                controller.settings.dictionaryReplacements.removeAll { $0.id == item.id }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.borderless)
                        }
                    }
                }
            }

            Section("Snippets / Plantillas por voz y Comandos") {
                Toggle("Comandos de formato por voz («nueva línea», «nuevo párrafo»)", isOn: $controller.settings.voiceCommandsEnabled)

                HStack(spacing: 8) {
                    TextField("Disparador (ej. firma abr)", text: $uiState.newSnippetTrigger)
                        .textFieldStyle(.roundedBorder)
                    TextField("Texto completo a pegar", text: $uiState.newSnippetExpansion)
                        .textFieldStyle(.roundedBorder)
                    Button("Agregar") {
                        let t = uiState.newSnippetTrigger.trimmingCharacters(in: .whitespacesAndNewlines)
                        let e = uiState.newSnippetExpansion.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty, !e.isEmpty else { return }
                        controller.settings.voiceSnippets.append(VoiceSnippet(trigger: t, expansion: e))
                        uiState.newSnippetTrigger = ""
                        uiState.newSnippetExpansion = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                ForEach(controller.settings.voiceSnippets) { snippet in
                    HStack {
                        Text("“\(snippet.trigger)”")
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(snippet.expansion.replacingOccurrences(of: "\n", with: " ↵ "))
                            .lineLimit(1)
                        Spacer()
                        Button(role: .destructive) {
                            controller.settings.voiceSnippets.removeAll { $0.id == snippet.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }

            Section("Modos automáticos por aplicación (App-Aware)") {
                Toggle("Cambiar modo de IA automáticamente según la app activa", isOn: $controller.settings.appModeRulesEnabled)

                HStack(spacing: 8) {
                    TextField("App (ej. Mail, WhatsApp, Cursor)", text: $uiState.newRuleAppName)
                        .textFieldStyle(.roundedBorder)
                    Picker("", selection: $uiState.newRuleMode) {
                        ForEach(AIModePreset.allCases.filter { $0 != .custom }) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .labelsHidden()
                    Button("Agregar") {
                        let app = uiState.newRuleAppName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !app.isEmpty else { return }
                        controller.settings.appModeRules.append(AppModeRule(appNameContains: app, mode: uiState.newRuleMode))
                        uiState.newRuleAppName = ""
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                ForEach(controller.settings.appModeRules) { rule in
                    HStack {
                        Text(rule.appNameContains)
                            .font(.body.bold())
                        Image(systemName: "arrow.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(rule.mode.displayName)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(role: .destructive) {
                            controller.settings.appModeRules.removeAll { $0.id == rule.id }
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(detailBackground)
        .padding(8)
    }

    // MARK: - Ajustes
    private var settingsView: some View {
        Form {
            Section("Atajo global y modo de activación") {
                HotkeyRecorderView(controller: controller)
                Picker("Modo de uso", selection: $controller.settings.triggerMode) {
                    ForEach(DictationTriggerMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                Text("Consejo: puedes pulsar Esc en cualquier momento mientras grabas para cancelar sin pegar nada.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Apariencia") {
                Picker("Tema", selection: $controller.settings.theme) {
                    ForEach(AppTheme.allCases) { theme in
                        Text(theme.displayName).tag(theme)
                    }
                }
                Text("En modo Automático, Talkless cambia entre blanco y negro siguiendo el tema de macOS.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Micrófono, Idioma y Audio") {
                HStack {
                    Picker("Micrófono", selection: $controller.settings.selectedMicrophoneUID) {
                        Text("Predeterminado del sistema").tag("")
                        ForEach(controller.availableMicrophones) { mic in
                            Text(mic.name).tag(mic.id)
                        }
                    }
                    Button {
                        controller.refreshMicrophones()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .controlSize(.small)
                    .help("Actualizar lista de micrófonos")
                }

                Picker("Idioma de reconocimiento", selection: $controller.settings.localeIdentifier) {
                    ForEach(AppSettings.supportedLocales, id: \.id) { locale in
                        Text(locale.name).tag(locale.id)
                    }
                }
                Toggle("Mostrar indicador flotante (pill) al grabar", isOn: $controller.settings.showFloatingHUD)
                Toggle("Pausar música/videos automáticamente mientras hablo", isOn: $controller.settings.pauseMediaWhileDictating)
                Toggle("Recortar silencios automáticamente (VAD)", isOn: $controller.settings.trimSilenceEnabled)
                Toggle("Detener automáticamente tras 2 s de silencio", isOn: $controller.settings.autoStopOnSilenceEnabled)
                Toggle("Abrir Talkless automáticamente al iniciar el Mac", isOn: $controller.settings.launchAtLogin)
            }

            Section("Sonidos") {
                Toggle("Reproducir sonido al invocar y al terminar de hablar", isOn: $controller.settings.soundFeedbackEnabled)
                if controller.settings.soundFeedbackEnabled {
                    HStack {
                        Picker("Sonido de invocación", selection: $controller.settings.startSoundName) {
                            ForEach(SoundFeedbackService.availableSounds, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        Button("Probar") {
                            controller.soundService.play(named: controller.settings.startSoundName, volume: 0.45)
                        }
                        .controlSize(.small)
                    }
                    HStack {
                        Picker("Sonido de salida", selection: $controller.settings.stopSoundName) {
                            ForEach(SoundFeedbackService.availableSounds, id: \.self) { name in
                                Text(name).tag(name)
                            }
                        }
                        Button("Probar") {
                            controller.soundService.play(named: controller.settings.stopSoundName, volume: 0.45)
                        }
                        .controlSize(.small)
                    }
                }
            }

            Section("Pegado automático") {
                Toggle("Pegar automáticamente en la app activa (⌘V)", isOn: $controller.settings.autoPasteEnabled)
                Toggle("Restaurar portapapeles anterior después de pegar", isOn: $controller.settings.preserveClipboard)
                HStack {
                    Image(systemName: permissions.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(permissions.accessibilityGranted ? .green : .orange)
                    Text(permissions.accessibilityGranted
                         ? "Permiso de Accesibilidad activo para esta compilación"
                         : "Accesibilidad bloqueada por macOS (requerida para pegar ⌘V)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if !permissions.accessibilityGranted {
                        Button("Abrir Accesibilidad") {
                            permissions.openSystemSettings(pane: "Privacy_Accessibility")
                        }
                        .controlSize(.small)
                    }
                    Button("Actualizar") {
                        permissions.refresh()
                    }
                    .controlSize(.small)
                }
            }

            Section("Acerca de") {
                LabeledContent("Aplicación", value: AppInfo.name)
                LabeledContent("Versión", value: AppInfo.version)
                LabeledContent("Créditos", value: AppInfo.creator)
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(detailBackground)
        .padding(8)
    }

    private func formatSpokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(1, Int(round(seconds)))
        if total < 60 {
            return "\(total) s"
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
