# Квартира 3D — Android

Нативная Android-игра на **Godot 4.7** (рендер Mobile/Vulkan, автоматический откат на OpenGL ES 3 на старых устройствах).
Свободная прогулка по реалистичному 3D-скану квартиры. В главной роли — Владимир Путин (стилизованный 3D-персонаж).

**Скачать APK:** раздел [Releases](https://github.com/pupkinartem1221-lab/3D/releases/latest)

![Геймплей](screenshots/gameplay.jpg)

## Что нового в 1.1
- Эпичная заставка: анимированный экран загрузки с фоновой (поточной) загрузкой ресурсов и музыкой, затем кинематографический пролёт камеры по квартире с титрами и «ударом» музыки (можно пропустить касанием; повтор — Настройки → Звук → «Показать заставку»)
- Персонаж — Владимир Путин: тёмно-синий костюм, белая рубашка, бордовый галстук, седые волосы с залысинами
- Реалистичные анимации (Quaternius Universal Animation Library, CC0, ретаргетинг на скелет MakeHuman): деловая походка, бег, прыжок с приседанием, падение, приземление с амортизацией, idle с «разговорными» жестами, наклон корпуса в поворотах и при разгоне, скорость шагов привязана к скорости — ноги не скользят
- Камера больше не выходит за пределы квартиры: sweep-тест сферой по коллизии скана + маска внутренней области квартиры + ограничение по потолку и полу (во всех режимах, включая «с высоты»)
- Настройки переделаны: компактная панель с вкладками (Графика / Камера / Управление / Звук), крупный читаемый шрифт, сегментированные переключатели

| Загрузка | Заставка | Настройки |
|---|---|---|
| ![](screenshots/loading.jpg) | ![](screenshots/intro_title.jpg) | ![](screenshots/settings.jpg) |

## Возможности
- Скан квартиры в полном разрешении: 4 текстуры 4K (ETC2), ~90 тыс. полигонов, точная коллизия по геометрии скана
- Персонаж на базе MakeHuman (CC0), 53 кости, анимации Quaternius UAL (CC0) с блендингом idle → шаг → бег
- Динамические мягкие тени от персонажа, физика Jolt, интерполяция физики
- Камеры: от 3-го лица (с коллизией стен), от 1-го лица (покачивание головы), вид «с высоты»; камера всегда остаётся внутри квартиры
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
- `tools/build_character.mjs` — сборка персонажа из ассетов MakeHuman/CharacterCreator (`character_putin.json`)
- `tools/putin_post.mjs` — костюм, галстук, причёска
- `tools/retarget_ual.mjs` — перенос анимаций Quaternius UAL на скелет персонажа
- `tools/make_music.py` — синтез музыки заставки (numpy/scipy)

## Лицензии ассетов
Персонаж — MakeHuman / [kblood/CharacterCreator](https://github.com/kblood/CharacterCreator) (CC0). Анимации — [Quaternius Universal Animation Library](https://quaternius.com) (CC0). Музыка заставки синтезирована скриптом `tools/make_music.py`. Шрифт Montserrat — OFL (`assets/fonts/OFL.txt`). Движок Godot — MIT.
