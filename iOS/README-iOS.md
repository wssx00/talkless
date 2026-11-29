# Talkless para iPhone (iOS 17+)

El núcleo compartido **`TalklessCore`** (`Sources/TalklessCore/`) ya está separado y listo para compilar tanto en **macOS 14+** como en **iOS 17+**.

## Cómo compilar e instalar en tu iPhone cuando instales Xcode

1. Instala **Xcode** desde la Mac App Store.
2. Abre Xcode → **File → New → Project → iOS → App** llamado `Talkless` (Bundle ID: `app.talkless.ios`).
3. En **Package Dependencies**, agrega este paquete local (`/Users/arnold/Desktop/Gemini/Talkless`) y enlaza la librería **`TalklessCore`**.
4. Reemplaza el archivo principal por `iOS/TalklessiOSApp.swift`.
5. *(Opcional — para dictar en WhatsApp, Safari, etc.)*:
   - Agrega un target **Custom Keyboard Extension** llamado `TalklessKeyboard` y usa `iOS/TalklessKeyboardViewController.swift`.
   - En ambos targets activa **Signing & Capabilities → App Groups** con `group.app.talkless.shared`.
   - Agrega `NSMicrophoneUsageDescription` y `NSSpeechRecognitionUsageDescription` en `Info.plist`.
6. Conecta tu iPhone por USB, selecciona tu equipo de Apple ID en **Signing & Capabilities** y pulsa **Run (⌘R)**.
