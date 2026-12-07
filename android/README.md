# Квартира 3D — Android

Нативная Android-игра на **Godot 4.7** (рендер Mobile/Vulkan, автоматический откат на OpenGL ES 3 на старых устройствах).
Свободная прогулка по реалистичному 3D-скану квартиры за анимированного человека.

**Скачать APK:** раздел [Releases](https://github.com/pupkinartem1221-lab/3D/releases/latest)

![Геймплей](screenshots/gameplay.jpg)

## Возможности
- Скан квартиры в полном разрешении: 4 текстуры 4K (ETC2), ~90 тыс. полигонов, точная коллизия по геометрии скана
- Реалистичный персонаж (MakeHuman, CC0): 53 кости, плавные переходы idle → шаг → бег, прыжок с приседанием, приземление, «живые» idle-анимации
- Динамические мягкие тени от персонажа, физика Jolt, интерполяция физики
- Камеры: от 3-го лица (с коллизией стен), от 1-го лица (покачивание головы), вид сверху (потолок скрывается)
- День/ночь: выключите свет — и исследуйте квартиру с фонариком
- Сенсорное управление: плавающий джойстик, свайп-обзор, щипок — зум, мультитач-кнопки, вибрация
- Настройки: качество (Низкое…Ультра), размер квартиры ×1 / ×1.6 / ×2.2, FOV, чувствительность, инверсия, громкость, FPS
- Android 7.0+ (minSdk 24), targetSdk 36 (Android 16), arm64-v8a + armeabi-v7a, полноэкранный immersive-режим, ландшафт

| Вид сверху | 1-е лицо | Ночь + фонарик |
|---|---|---|
| ![](screenshots/top_view.jpg) | ![](screenshots/first_person.jpg) | ![](screenshots/night_flashlight.jpg) |

## Сборка из исходников
1. Godot 4.7.x + Android export templates, Android SDK (build-tools 35+), JDK 17+.
2. Открыть папку `android/` в Godot → Project → Export → Android → Export Project.
   Подпись: задайте свой keystore (или переменные `GODOT_ANDROID_KEYSTORE_RELEASE_PATH/_USER/_PASSWORD`).

Из командной строки:
```
godot --headless --path android --export-release "Android" Kvartira3D.apk
```

## Структура
- `scripts/main.gd` — сборка сцены: свет, окружение, квартира, коллизии, звук, качество графики, день/ночь
- `scripts/player.gd` — персонаж: физика, AnimationTree (blend space + state machine)
- `scripts/camera_rig.gd` — камеры и фонарик
- `scripts/touch_controls.gd` — джойстик, свайпы, кнопки
- `scripts/ui.gd` — меню, пауза, настройки, HUD
- `scripts/settings.gd` — сохранение настроек
- `shaders/room.gdshader` — материал скана (запечённое освещение фото + тени + фонарик)
- `tools/build_character.mjs` — сборка персонажа из ассетов MakeHuman/CharacterCreator

## Лицензии ассетов
Персонаж — MakeHuman / [kblood/CharacterCreator](https://github.com/kblood/CharacterCreator) (CC0). Шрифт Montserrat — OFL (`assets/fonts/OFL.txt`). Движок Godot — MIT.
