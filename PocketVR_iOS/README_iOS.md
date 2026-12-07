# PocketVR OS для iOS (Unsigned .IPA)

Отдельный нативный Swift/Xcode-проект PocketVR OS для iPhone (Android APK не затронут).

## Возможности
- **Bundle ID**: `com.pocketvr.os`, Deployment Target: `iOS 15.0+` (arm64).
- **Стерео VR + AR Passthrough**: двойной стерео-рендер `SCNView` с IPD 64 мм, переключением VR/Моно и дальностью отрисовки `4000 м`.
- **6DoF + Чёрные 3D-руки FeelTheVR**: совместный поток камеры из `ARKit` (`ARSession`) + `CoreMotion` fallback и распознавание 21 точки кисти через Apple `Vision` (`VNDetectHumanHandPoseRequest`) со сглаживанием 1-Euro, сплошной чёрной ладонью и лазером прицеливания.
- **Экран загрузки**: `LaunchScreen.storyboard` + видеозаставка `pocketvr_loading.mp4` (`AVPlayer`).
- **Движок `.NVR` + `.GLB` + Lua 5.4 (`CLua`)**: встроенные движки (`vr.world.createCity`, `vr.sky`, `vr.prefabs`, `vr.npc`, `vr.loadGlb`, `vr.useEngine`) и загрузка своих `.lua`/`.nvr` через приложение **Файлы** (`PocketVR OS/games` и `PocketVR OS/engines`).

## Как получить готовый `.ipa` (без платного Apple Developer аккаунта)
1. Загрузите папку `PocketVR_iOS` в репозиторий GitHub (например, через `git init && git add . && git commit -m "iOS" && git push`).
2. Откройте вкладку **Actions** -> **Build Unsigned iOS IPA (PocketVR OS)** (запустится автоматически на `macos-latest` или вручную кнопкой **Run workflow**).
3. Скачайте артефакт **`PocketVR_OS_unsigned_ipa`** (`PocketVR_OS_unsigned.ipa`).
4. Установите на iPhone через **Sideloadly**, **AltStore**, **Scarlet** или **TrollStore**.
