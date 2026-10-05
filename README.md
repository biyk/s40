# Steam40k — UI-прогон «незапущенных» игр

Единственный рабочий скрипт: **`run_ui.ps1`** → `SteamOnceUI.ps1`.
Он управляет клиентом Steam по UI: библиотека → фильтр «Незапущенные» → первая игра →
установить → запустить (с подтверждением, что запуск реально был) → погонять 60 сек → убить → удалить.
Порядок железный: **удаление только ПОСЛЕ подтверждённого запуска**.
Консоль показывает живой прогресс STEP1..STEP8.

Запускать в отдельном окне PowerShell. Steam перехватывает фокус — **во время прогона
никуда не кликать**.

## Запуск

Полный одноразовый прогон:

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\Name\Desktop\s40\run_ui.ps1"
```

Только навигация (шаги 1–4: окно/библиотека/фильтр/первая игра), без установки:

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\Name\Desktop\s40\run_ui.ps1" -NavOnly
```

Проверка диалога установки и определения appid (после — игра удаляется):

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\Name\Desktop\s40\run_ui.ps1" -InstallProbe
```

Держать игру запущенной 30 секунд вместо 60:

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\Name\Desktop\s40\run_ui.ps1" -RunSeconds 30
```

## Если упало — где смотреть

- консоль — живой лог шагов и причина остановки;
- `data\steam_ui_once_log.txt` — тот же лог файлом;
- `data\shots\` — `*PASS*_FAIL.png` / `ABORT.png` — скриншот момента ошибки;
- `working.md` — текущий статус и план отладки.

При фатальной ошибке скрипт сам делает скриншот, перезапускает Steam и повторяет прогон (до 3 попыток).

## Настройки (`steam_config.json`)

- `run_seconds` — сколько держать игру запущенной (60).
- `install_timeout_sec` / `uninstall_timeout_sec` — лимиты ожидания установки/удаления.
- `launch_settle_sec` — сколько ждать появления процесса игры (подтверждение запуска).
- `ui.dialog_scan_rect` — зона поиска синей кнопки диалога установки (в координатах окна Steam).
- `ui.uninstall_dialog` — окно диалога удаления: заголовок-подстрока и смещение кнопки относительно окна.
- `ui.shared_appids` — служебные манифесты, не считаемые игрой (228980 Steamworks).
- `ui.max_pass_attempts` — сколько прогонов с рестартом Steam.
- `ui.phases` — детекторы фаз UI (color / region / pixelSearch), эталоны в `data\refs`.

## Грабли

- **Фокус окна.** Скрипт кликает мышью по пикселям Steam: чужое активное окно ломает клик.
  Перед каждым шагом стоит проверка реального foreground (AttachThreadInput-захват). Не кликай во время прогона.
- **Диалоги Steam разные.** Установка — оверлей ВНУТРИ окна Steam (отдельного HWND нет, Enter
  игнорируется) → синяя кнопка ищется цветом. Удаление — ОТДЕЛЬНОЕ окно «Удаление» (class `SDL_app`) →
  ждём окно по заголовку, фокусим, жмём кнопку относительно его rect. Esc по нему = отмена.
- **Вылет игры допустим.** Если процесс игры появился и сам умер — запуск считается состоявшимся, прогон успешный.
- **«Установлено»** = `StateFlags==4` + `SizeOnDisk>0` в `appmanifest_*.acf`, а не наличие файла.
- **Кодировка.** `.ps1` с кириллицей в логах — только UTF-8 **с BOM** (после ручных правок
  пересохранить: `add_bom.ps1`), иначе PowerShell 5.1 читает их как ANSI и парсинг ломается.

## Старьё (не запускать!)

`SteamCycleForever.ps1`, `start_forever.ps1`, `SteamCycle.ps1`, `Monitor.ps1`, `build_queue.ps1` —
устаревшая файловая очередь, оставлена только как справочник. **Вечный цикл не нужен.**
На всякий случай: если он вдруг где-то поднялся — создай файл `data\steam_cycle.stop` или убей
процессы:

```bash
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\Users\Name\Desktop\s40\kill_old_cycle.ps1"
```
