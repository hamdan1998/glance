<div align="center">

<img src="../images/logo-mark.png" alt="Logotipo de Glance" width="96" height="96" />

# Glance

**Tu Android, de forma nativa en Mac.**

Una app nativa para macOS creada con SwiftUI y Metal para duplicar pantalla sin bordes a 120 Hz y sin dependencias externas, con control de latencia ultrabaja, reenvío de audio Opus, OCR sin conexión y transferencia de archivos mediante arrastrar y soltar para **cualquier teléfono o tablet Android** por **USB-C** o **Wi-Fi**.

![macOS 14+](https://img.shields.io/badge/macOS-14.0%2B-0A84FF?style=flat-square&logo=apple&logoColor=white)
![Universal Binary](https://img.shields.io/badge/Arch-Apple%20Silicon%20%26%20Intel-1F6FEB?style=flat-square)
![Swift 5.10](https://img.shields.io/badge/Swift-5.10%20%7C%20Metal%20%7C%20CoreAudio-F05138?style=flat-square&logo=swift&logoColor=white)
![License: MIT](https://img.shields.io/badge/License-MIT-2EA043?style=flat-square)

<br />

[English](../../README.md) · [العربية](README.ar.md) · [Türkçe](README.tr.md) · [简体中文](README.zh-CN.md) · [Русский](README.ru.md) · [Українська](README.uk.md) · **Español** · [Deutsch](README.de.md)

<br />

<img src="../images/hero.png" alt="Presentación principal de Glance" width="100%" />

</div>

---

## ¿Por qué Glance?

- **Cero dependencias externas** — Incluye binarios universales de `adb` y `scrcpy-server` integrados directamente dentro de `Glance.app`. Sin Homebrew, sin comandos en Terminal y sin instalar ninguna app en Android.
- **Canalización nativa Metal NV12 a 120 Hz** — Decodificación por hardware con `VTDecompressionSession` conectada directamente a un renderizador Metal con doble búfer sincronizado mediante `CVDisplayLink` y un sutil filtro GPU de nitidez adaptativa por contraste (CAS) de 5 pasos.
- **Latencia casi nula por USB-C y ritmo inteligente por Wi-Fi** — Respuesta interactiva instantánea de `0 ms` al hacer clic, arrastrar, escribir y desplazarse (`latency=1, max-bframes=0, complexity=0`), mejorando automáticamente la conexión lenta de Depuración inalámbrica TLS (`~4,5 Mbps`) a Wi-Fi directo TCP de alta velocidad (`30+ Mbps`).
- **Reenvío nativo de audio al MacBook (`Android → Mac`)** — Decodificación estéreo Opus a 48 kHz mediante `AudioToolbox` de Apple, colchón adaptativo contra jitter, remuestreo fraccional imperceptible al oído y ajuste CoreAudio HAL de `2,67 ms`. Elige entre **Solo Mac**, **Ambos** o **Teléfono**.
- **Ventana flotante sin bordes de extremo a extremo** — Se abre sin marco de forma predeterminada y se adapta a la relación de aspecto de cualquier teléfono, plegable o tablet en seis tamaños distintos (`S / M / L / XL / 2XL / 3XL`), con barra superior fijable (`⌥⌘P`) y arrastre completo desde el borde superior.
- **Herramientas de productividad integradas** — **OCR en vivo de pantalla** sin conexión con Apple Vision (`⇧⌘T`, detecta automáticamente códigos 2FA/OTP de 6 dígitos), **Escribir portapapeles del Mac** (`⌥⌘V` para apps bancarias que bloquean Pegar), **Selector rápido de apps** (`⌘K`), **Pantalla del teléfono apagada con encendido automático al tocarla** (`⌥⌘O`), **Arrastrar y soltar archivos e instalación de `.apk`**, **Obtención en 1 clic de la última foto de la cámara** y **Grabación de pantalla en MP4 + AAC sin recodificación** (`⇧⌘E`).
- **8 idiomas + compatibilidad completa con árabe RTL** — Cambio de idioma al instante y en vivo entre **English, العربية, Türkçe, 简体中文, Русский, Українська, Español y Deutsch** directamente desde **Ajustes → Idioma** o **Dispositivo → Idioma**, sin reiniciar la app.
- **100 % local y privado** — Sin cuentas, sin servidores intermedios en la nube y sin telemetría. Todo permanece directamente entre tu dispositivo Android y tu Mac.

<div align="center">
  <img src="../images/features-overview.png" alt="Resumen de funciones de Glance" width="100%" />
</div>

---

## Descarga e instalación (macOS 14+)

1. Abre la página de **[Versiones (Releases)](https://github.com/hamdan1998/glance/releases/latest)** y descarga **`Glance-v1.1.1-macOS-universal.dmg`** (funciona de forma nativa tanto en **Apple Silicon M1–M4** como en **Mac con Intel**).
2. Haz doble clic en el archivo `.dmg` y arrastra **Glance** a tu carpeta **Aplicaciones**.
3. Abre **Glance** desde Aplicaciones o Spotlight.

<div align="center">
  <img src="../images/guide-4-macos-install.png" alt="Guía de instalación y primer inicio en macOS" width="100%" />
</div>

> [!NOTE]
> **Aviso de Gatekeeper en macOS al abrir por primera vez**: Glance es una app independiente de código abierto con firma ad-hoc (no notarizada con un certificado de pago de Apple Developer). La primera vez que la abras, macOS puede mostrar *«Apple no ha podido verificar Glance»*. Haz clic en **Aceptar** (o **OK**), abre **Ajustes del Sistema → Privacidad y seguridad**, desplázate hacia abajo y haz clic en **Abrir igualmente** — o ejecuta:
> ```bash
> xattr -dr com.apple.quarantine /Applications/Glance.app
> ```
> Cada versión incluye un archivo `SHA256SUMS.txt` para que puedas verificar tu descarga antes de abrirla.

---

## Configuración inicial de Android (en menos de 2 minutos)

Glance funciona con **cualquier dispositivo Android 11+** (Samsung Galaxy, Google Pixel, OnePlus, Xiaomi / Redmi / POCO, Nothing, Motorola, Sony, plegables y tablets). Solo necesitas activar una vez la opción integrada de depuración en Android — no hace falta instalar ninguna app en el teléfono.

### Paso 1 — Desbloquear Opciones de desarrollador

<div align="center">
  <img src="../images/guide-1-dev-options.png" alt="Paso 1: Desbloquear Opciones de desarrollador en Android" width="100%" />
</div>

| Marca | Ruta exacta para tocar 7 veces |
|---|---|
| **Samsung Galaxy (One UI)** | `Ajustes` → `Acerca del teléfono` → `Información de software` → toca **`Número de compilación`** 7× |
| **Google Pixel / Android puro** | `Ajustes` → `Acerca del teléfono` → desplázate abajo → toca **`Número de compilación`** 7× |
| **Xiaomi / Redmi / POCO (HyperOS / MIUI)** | `Ajustes` → `Acerca del teléfono` → toca **`Versión del SO`** (o `Versión de MIUI`) 7× |
| **OnePlus / OPPO / Realme** | `Ajustes` → `Acerca del dispositivo` → `Versión` → toca **`Número de versión`** 7× |
| **Nothing / Motorola / Sony** | `Ajustes` → `Acerca del teléfono` → toca **`Número de compilación`** 7× |

---

### Paso 2 — Activar Depuración por USB y conectar por USB-C

<div align="center">
  <img src="../images/guide-2-usb-debugging.png" alt="Paso 2: Activar Depuración por USB y conectar" width="100%" />
</div>

1. Abre **`Ajustes` → `Opciones de desarrollador`** (en Pixel / Android puro: `Ajustes` → `Sistema` → `Opciones de desarrollador`).
2. Activa **`Depuración por USB`** y toca **Aceptar**.
   - **Usuarios de Xiaomi / Redmi / POCO**: Activa también **`Depuración por USB (Ajustes de seguridad)`** justo debajo para permitir los clics del ratón y la escritura con teclado.
3. Conecta tu dispositivo Android al Mac con un **cable de datos USB-C** (los cables de solo carga no funcionarán).
4. En tu teléfono, marca **`Permitir siempre desde este equipo`** y toca **Permitir**.
5. Glance detecta tu teléfono automáticamente — haz clic en **Duplicar ahora** (o deja que la conexión automática por USB se inicie al instante).

---

### Paso 3 — Pasa al modo inalámbrico por Wi-Fi (opcional)

<div align="center">
  <img src="../images/guide-3-wireless-wifi.png" alt="Paso 3: Configuración inalámbrica por Wi-Fi" width="100%" />
</div>

- **La forma más rápida (USB → Wi-Fi en 1 clic)**: Mientras esté conectado por USB-C a la misma red Wi-Fi que tu Mac, haz clic en **Usar Wi-Fi** (o en el icono de Wi-Fi de la barra superior). Glance activa el modo Wi-Fi directo TCP de alta velocidad, guarda la IP del dispositivo y te permite desconectar el cable.
- **Vinculación sin cable (Android 11+, no requiere cable)**:
  1. En tu teléfono, ve a **`Ajustes` → `Opciones de desarrollador` → `Depuración inalámbrica`** y **actívala**.
  2. Toca **`Depuración inalámbrica`** → **`Vincular dispositivo con código de vinculación`**.
  3. En Glance, pulsa **`⇧⌘W`** (o haz clic en el **icono de Wi-Fi**), cambia a **Vinculación sin cable**, introduce la `IP:Puerto` de vinculación y el código de 6 dígitos, y haz clic en **Vincular dispositivo**.
  4. Introduce la `IP:Puerto` principal de Depuración inalámbrica (o haz clic en la entrada mDNS detectada automáticamente) y haz clic en **Duplicar**.

> ¿Necesitas ayuda específica para tu marca o consejos para optimizar el Wi-Fi? Consulta la **[Guía completa de configuración y solución de problemas](../SETUP.md)**.

---

## Controles y atajos de teclado

- **Desplazamiento con dos dedos en el trackpad**: Gestos capacitivos 1:1 con bloqueo de eje (evita deslizamientos laterales accidentales en Instagram Reels y saltos múltiples de video en TikTok).
- **Pellizcar para hacer zoom en el trackpad**: Zoom multitáctil fluido con dos dedos en fotos, mapas y navegadores.
- **Mover la ventana flotante**: Mantén pulsado en cualquier zona libre sobre la barra de FPS y batería (o sobre la propia píldora de estado) para arrastrarla libremente en cualquier dirección.
- **Arrastrar y soltar**: Suelta cualquier foto, video, PDF o `.apk` directamente sobre la pantalla duplicada del teléfono para transferirlo (con indexación instantánea en la Galería de Android) o instalar archivos APK.

| Atajo | Acción |
|---|---|
| `↑` / `↓` *(o `Re Pág` / `Av Pág`)* | Desplazamiento vertical fluido en cualquier app de Android, feed, Reels o TikTok (`⌥↑`/`⌥↓` para el cursor de texto) |
| Clic derecho / `Esc` | Atrás en Android / Encender pantalla |
| `⌘+` / `⌘-` / `⌘0` | Aumentar / Reducir / Restablecer al tamaño `2XL` (`S / M / L / XL / 2XL / 3XL`) |
| `⌥⌘P` | Fijar / Desfijar barra superior y FPS siempre visibles |
| `⌘K` | Selector rápido de apps (busca y abre apps instaladas en Android) |
| `⇧⌘T` | OCR de pantalla en vivo sin conexión (copia texto de pantalla o extrae automáticamente códigos 2FA/OTP de 6 dígitos) |
| `⌥⌘V` | Escribir portapapeles del Mac como pulsaciones de teclado (funciona en apps que bloquean Pegar) |
| `⇧⌘M` | Silenciar / Activar audio reenviado al MacBook |
| `⇧⌘E` | Iniciar / Detener grabación MP4 + AAC sin recodificación (`~/Movies/Glance`) |
| `⇧⌘U` | Enviar archivos o instalar `.apk` en Android (`/sdcard/Download/Glance`) |
| `⇧⌘S` | Captura de pantalla PNG sin pérdida (se copia al portapapeles y se guarda en `~/Pictures/Glance`) |
| `⌥⌘O` | Apagar / Encender la pantalla física de Android (se vuelve a encender al instante cuando tocas físicamente el teléfono) |
| `⌘N` / `⇧⌘N` | Desplegar Notificaciones / Ajustes rápidos |
| `⌘V` / `⌘C` / `⌘X` | Pegar desde el Mac / Copiar o cortar desde Android |
| `⌘R` | Rotar pantalla |
| `⇧⌘W` | Abrir Configuración inalámbrica Wi-Fi |
| `⌘.` | Desconectar sesión de duplicación |

---

## Referencia rápida de solución de problemas

<details>
<summary><strong>Mi teléfono no se detecta al conectarlo por USB-C</strong></summary>

- Asegúrate de usar un **cable USB-C con transferencia de datos** (muchos cables de carga carecen de líneas de datos).
- Verifica que **`Depuración por USB`** esté activada en **Opciones de desarrollador** de Android.
- Desbloquea la pantalla de tu teléfono y toca **Permitir** en el cuadro *«¿Permitir depuración por USB?»* (si lo cerraste, toca **Revocar autorizaciones de depuración por USB** en Opciones de desarrollador y vuelve a conectar el cable).
- En algunos teléfonos, cambia el modo de notificación USB de *Solo carga* a **Transferencia de archivos (MTP)**.

</details>

<details>
<summary><strong>Los clics del ratón o el desplazamiento no funcionan en Xiaomi / Redmi / POCO</strong></summary>

HyperOS / MIUI de Xiaomi bloquea por defecto las pulsaciones táctiles simuladas. Abre **Ajustes → Opciones de desarrollador**, activa **`Depuración por USB (Ajustes de seguridad)`** (justo debajo de *Depuración por USB*) y vuelve a conectar.

</details>

<details>
<summary><strong>El Wi-Fi se siente un poco más lento que el cable USB-C</strong></summary>

- Conecta tanto tu Mac como tu dispositivo Android a una red **Wi-Fi de 5 GHz o 6 GHz** (evita 2,4 GHz).
- En **Ajustes → Ritmo de video**, prueba **`Inmediato (0ms)`** para eliminar el búfer de video (se aplica en vivo sin reconectar) o mantén **`Adaptativo`** (predeterminado: `0 ms` al interactuar y ritmo fluido en videos).
- Si Glance muestra `Wi-Fi TLS` en la insignia del dispositivo, haz clic en el icono **⚡ Acelerar** de la barra superior para cambiar a `Wi-Fi rápido` (TCP directo, ~6× más rápido).

</details>

<details>
<summary><strong>No hay audio en el MacBook o el audio suena en ambos dispositivos</strong></summary>

- El reenvío de audio requiere **Android 11+**.
- Abre **Ajustes → Salida de audio** para elegir **Solo Mac** (silencia el teléfono), **Ambos** (altavoces del Mac y del teléfono) o **Teléfono**.
- Nota: Algunas apps protegidas con DRM (como Netflix o ciertas apps bancarias y de llamadas) restringen la captura de audio en Android a nivel del sistema operativo.

</details>

Para guías detalladas y notas específicas de cada dispositivo, consulta **[docs/SETUP.md](../SETUP.md)**.

---

## Compilar desde el código fuente

Requiere **macOS 14+** y Swift 5.10+ (Xcode o Apple Command Line Tools).

```bash
# 1. Clonar el repositorio
git clone https://github.com/hamdan1998/glance.git
cd glance

# 2. Descargar Android Platform Tools oficiales (adb) en Resources/bin/
./scripts/fetch-tools.sh

# 3. Compilar Glance.app autocontenida y firmada (Universal arm64 + x86_64)
./scripts/build-app.sh

# Opcional: Crear DMG con diseño de arrastrar a Aplicaciones + ZIP + SHA256SUMS.txt
./scripts/build-dmg.sh

# Ejecutar pruebas unitarias
swift test
```

---

## Arquitectura

- **`Sources/GlanceCore/`** — Framework principal en Swift puro: protocolo binario `scrcpy v5.1`, sockets POSIX `TCP_NODELAY`, decodificador por hardware `VTDecompressionSession` H.264/H.265 NV12, renderizador Metal NV12 + CAS sin copias sincronizado con `CVDisplayLink` y `VideoFramePacer` adaptativo, reproductor nativo CoreAudio `AudioToolbox` para Opus/AAC/PCM con remuestreo de deriva PI, motor de gestos `TrackpadGestureEngine` con bloqueo de eje y sintetizador de deslizamientos por teclado, grabador MP4 `AVAssetWriter` en modo passthrough y Apple Vision OCR sin conexión.
- **`Sources/GlanceApp/`** — Interfaz nativa macOS en SwiftUI: ventana flotante sin bordes, barra superior arrastrable, acceso rápido en la barra de menús, Ajustes en vivo, Herramientas del dispositivo, Transferencia rápida, Selector de apps, Configuración inalámbrica y panel Acerca de.
- **`Tests/GlanceCoreTests/`** — Suite completa de pruebas unitarias que cubre serialización binaria de red, decodificación Annex-B/CoreMedia, compilación de shaders Metal, física de gestos de trackpad y teclado, decodificación Opus y remuestreo en búfer circular, extracción OCR de códigos OTP, garantías de jitter/latencia del `VideoFramePacer`, análisis de encendido por toque físico y verificación al 100 % de claves y marcadores de posición en los 8 idiomas.

---

## Licencia y créditos

Glance se distribuye bajo la **[Licencia MIT](../../LICENSE)**.

Glance se apoya en software de código abierto extraordinario — consulta **[THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md)** para ver los textos completos de las licencias:
- **[scrcpy](https://github.com/Genymobile/scrcpy)** de Genymobile (Apache License 2.0) — servidor de captura y control Android de alto rendimiento.
- **[Android SDK Platform Tools (`adb`)](https://developer.android.com/tools/releases/platform-tools)** de Google LLC (Apache License 2.0).
