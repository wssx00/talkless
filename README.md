# Talkless

App nativa de dictado para macOS (Swift 6 + SwiftUI + AppKit + CoreML), con soporte directo para tu modelo local **NVIDIA Parakeet Ultra (CoreML / Apple Neural Engine)** y slots preparados para agregar post-procesamiento con IA más adelante.

## Arquitectura

- **Barra de menú + Ventana principal** (`Sources/Talkless/App/TalklessApp.swift`, `Sources/Talkless/UI/MainWindowView.swift`)
- **Indicador flotante HUD sin robar foco** (`Sources/Talkless/UI/FloatingHUDController.swift`): `NSPanel` con onda de audio en tiempo real.
- **Motor NVIDIA Parakeet Ultra CoreML** (`Sources/Talkless/Engines/ParakeetUltraEngine.swift`):
  - Carga directamente los 4 modelos compilados de `~/Library/Application Support/FluidAudio/Models/parakeet-ultra`:
    - `Preprocessor.mlmodelc`
    - `Encoder.mlmodelc` (Apple Neural Engine)
    - `Decoder.mlmodelc`
    - `JointDecisionv3.mlmodelc` (decodificador TDT v3)
    - `parakeet_v3_vocab.json`
- **Servicios macOS** (`Sources/Talkless/Services/`):
  - `AudioCaptureService`: grabación de micrófono en WAV 16 kHz mono PCM + medidor RMS en vivo.
  - `GlobalHotkeyService`: atajo global `⌥ + Espacio`.
  - `TextInsertionService`: copia y pegado automático (`⌘V`) en la app activa.
  - `PermissionManager` y `StorageService`: permisos de macOS y persistencia en `~/Library/Application Support/Talkless/`.
- **Extensión futura de IA** (`Sources/Talkless/Engines/AIPostProcessor.swift`):
  - `PassthroughAIProcessor` activo por defecto + `PendingAIProcessor` listo para conectar OpenAI, Gemini u Ollama.

## Compilar y ejecutar

```bash
./scripts/build_app.sh
open build/Talkless.app
```
