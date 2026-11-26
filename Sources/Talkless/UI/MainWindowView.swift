import AppKit
import SwiftUI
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
    @Published var isDropTargeted: Bool = false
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
                Button("Limpiar todo", role: .destructive) {
                    controller.clearHistory()
                }
                .disabled(controller.history.isEmpty)
            }
            .padding()

            Divider()

            let filtered = controller.history.filter {
                uiState.searchQuery.isEmpty || $0.finalText.localizedCaseInsensitiveContains(uiState.searchQuery)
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

    // MARK: - Archivos
    private var filesView: some View {
        VStack(spacing: 20) {
            VStack(spacing: 12) {
                Image(systemName: "waveform.badge.plus")
                    .font(.system(size: 42))
                    .foregroundStyle(.secondary)
                Text("Arrastra un archivo de audio aquí")
                    .font(.title3.bold())
                Text("Soporta WAV, M4A, MP3 y FLAC usando el motor de transcripción seleccionado.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, maxHeight: 240)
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

            Spacer()
        }
        .padding(24)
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

            Section("Post-procesamiento con IA (AIPostProcessor — listo para conectar)") {
                Picker("Proveedor de IA", selection: $controller.settings.aiProvider) {
                    ForEach(AIProviderKind.allCases) { provider in
                        Text(provider.displayName).tag(provider)
                    }
                }
                TextField("Endpoint / Base URL (opcional)", text: $controller.settings.aiEndpointURL)
                TextField("Modelo (ej. gemini-2.5-flash, gpt-4o-mini)", text: $controller.settings.aiModelName)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Prompt de sistema")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextEditor(text: $controller.settings.aiSystemPrompt)
                        .frame(height: 80)
                        .font(.body)
                }
                Text("La interfaz AIPostProcessor ya está integrada en el pipeline. Por ahora opera en modo passthrough hasta que agregues tus credenciales o cliente LLM.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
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
            Section("Atajo global (cualquier tecla del teclado)") {
                HotkeyRecorderView(controller: controller)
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

            Section("Idioma y Dictado") {
                Picker("Idioma de reconocimiento", selection: $controller.settings.localeIdentifier) {
                    ForEach(AppSettings.supportedLocales, id: \.id) { locale in
                        Text(locale.name).tag(locale.id)
                    }
                }
                Toggle("Mostrar indicador flotante (HUD) al grabar", isOn: $controller.settings.showFloatingHUD)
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
