# RE:CORE — FOUNDATION / Parts 1–8

Top-down прототип на **Godot 4.8** (2D, рендер GL Compatibility).

- **Part 1** — управление персонажем, камера и тестовая комната.
- **Part 2** — боевая система: обычная атака, уклонение, здоровье, тестовый враг.
- **Part 3** — RE:CORE System: модули ядра, энергия, комбинации способностей и меню ядра.
- **Part 4** — инвентарь игрока, лут из врагов, сундук и интерфейс инвентаря (модули, оружие, ресурсы).
- **Part 5** — процедурная генерация подземелий: библиотека комнат, seed-воспроизводимость, коридоры, типы комнат, спавн врагов/сундуков, выход через портал, мини-карта.
- **Part 6** — враги-архетипы и босс «Хранитель Руин».
- **Part 7** — прокачка, база «Убежище руин» и система сохранений.
- **Part 8** — главное меню, аудио (менеджер музыки и SFX, процедурно сгенерированные треки) и Архив с первыми сюжетными записями (см. раздел «Этап 8» в конце).

## Быстрый старт

1. Открыть `project.godot` в Godot 4.8 (проект создан и проверен на 4.8 stable).
2. Нажать **F5** — запустится главное меню `scenes/ui/main_menu.tscn`. «Новая игра» создаёт новый профиль и ведёт на базу «Убежище руин»; «Продолжить» (активна, только если есть `savegame.json`) загружает сохранение и тоже ведёт на базу. Из базы через Терминал начинается экспедиция в подземелье из 6–8 комнат.
3. Отдельная тестовая комната `scenes/rooms/test_room.tscn` по-прежнему доступна (открыть сцену и нажать **F6**); все тесты Parts 1–4 загружают её напрямую.

Запуск с фиксированным seed (аргументы после `--`):

```powershell
# одинаковый seed -> одинаковое подземелье; --dungeon-rooms=N задаёт число комнат
.tools\godot-4.8\Godot_v4.8-stable_win64.exe --path . -- --dungeon-seed=2025 --dungeon-rooms=8
```

Seed также можно закрепить в инспекторе корневого узла `Dungeon` (`initial_seed`; `0` = случайный) или программно: `manager.build_dungeon(2025)`, `manager.replay_current_seed()`.

В рабочей папке лежит портативный редактор для проверки: `.tools/godot-4.8/Godot_v4.8-stable_win64.exe` (и консольная версия `..._console.exe`). Папка `.tools/` исключена из git.

## Управление

| Ввод | Действие |
|---|---|
| **W / A / S / D** | Движение по 8 направлениям (диагонали нормализованы, 260 px/s). |
| **Мышь** | Персонаж разворачивается к курсору. |
| **ЛКМ** | Обычная атака (10 урона, 15 под «Перегрузкой»). |
| **Space** | Уклонение (рывок + кадры неуязвимости). |
| **Q / E / R** | Способности слотов 0 / 1 / 2 ядра. Комбинация всегда перехватывает **Q**. |
| **E** (или **F**) рядом с сундуком | Взаимодействие: открыть сундук (игрок в радиусе 60 px). Рядом с сундуком **E** не тратит способность слота 1. |
| **C** | Открыть/закрыть меню ядра (игра ставится на паузу). |
| **I** или **Tab** | Открыть/закрыть инвентарь (игра ставится на паузу). |
| **Esc** | Закрыть открытое меню (ядро или инвентарь). |
| Портал в комнате босса | Встать на портал (радиус 56 px) — сгенерируется новое подземелье с новым seed, игрок перенесётся в стартовую комнату. |

## RE:CORE System (Part 3)

### Энергия

- Пул энергии: **100 / 100**, восстановление **5 ед./сек**.
- Пока открыто меню ядра, `SceneTree.paused = true`, поэтому энергия **не восстанавливается**.
- Текущая энергия и то, что сейчас активируют Q / E / R, всегда видны в HUD под полосой HP.

### Базовые модули

| Ресурс | Модуль | Слот / клавиша | Стоимость | Эффект |
|---|---|---|---|---|
| `resources/core/modules/pulse.tres` | **Импульс** (Pulse) | Q | 20 | Волна урона: 15 урона всем врагам в радиусе 150 px. |
| `resources/core/modules/distortion.tres` | **Искажение** (Distortion) | E | 30 | Замедление врагов в радиусе 220 px: множитель скорости 0,4 (−60%) на 2,0 с. Урона не наносит. |
| `resources/core/modules/overload.tres` | **Перегрузка** (Overload) | R | 40 | Заряжает следующую обычную атаку: +50% урона (15 вместо 10). Заряд тратится при старте следующего взмаха (даже если он не попал). |

### Комбинации

| Рецепт (активные модули) | Комбинация | Клавиша | Стоимость | Эффект |
|---|---|---|---|---|
| Pulse + Distortion | **Временной разлом** (TimeRift) | Q | 50 (20+30) | Волна 15 урона в радиусе 170 px **и** замедление в радиусе 220 px (×0,4) на 2,5 с. |
| Pulse + Overload | **Взрывной импульс** (ExplosivePulse) | Q | 60 (20+40) | Усиленная волна: 30 урона в радиусе 190 px. Без замедления. |

Правила:

- Порядок установки модулей не важен; пустые слоты игнорируются. Дублировать один модуль в двух слотах нельзя.
- Комбинация перехватывает **Q**, даже если сам слот Q пуст, а оба модуля рецепта стоят в E и R. Базовые способности в других слотах (E, R) продолжают работать.
- Стоимость комбинации — сумма `energy_cost` её модулей (считается динамически из `.tres`).
- Если энергии не хватает на комбинацию, Q **не** откатывается к базовому «Импульсу»: способность не активируется, энергия не тратится, в консоль пишется предупреждение `[CORE] Недостаточно энергии…`.
- Эффекты применяются к врагам из группы `enemies` по расстоянию между центрами; стены области не блокируют.
- Замедление врага: множитель движения в CHASE, интервал атак не меняется; визуально враг подкрашивается холодным оттенком. Повторное замедление берёт более сильный множитель и больший остаток времени.

### Меню ядра

- `scenes/ui/core_ui.tscn` + `scripts/ui/core_ui.gd`, экземпляр `CoreUI` добавлен в `test_room.tscn`.
- Меню открывается по **C** (с Part 4 клавиши **I / Tab** принадлежат инвентарю). Меню ядра и инвентарь входят в группу `pause_menus`: открытие одного закрывает другое, два модальных окна не накладываются.
- `process_mode = ALWAYS`, поэтому кнопки и клавиши работают под паузой; при закрытии (или выгрузке сцены) пауза, поставленная меню, снимается.
- Содержимое: заголовок и числовой индикатор энергии, полоса энергии, 3 слота (Q / E / R) с иконкой-заглушкой, категорией, редкостью, стоимостью, превью способности и кнопкой «Убрать»; ряд кнопок инвентаря (установка в первый свободный слот; уже установленный модуль заблокирован); список комбинаций с пометкой `[ДОСТУПНО]`.

### Архитектура

```text
scripts/core/module_data.gd   ModuleData (Resource): name, display_name, description, energy_cost, category, rarity, icon, icon_color
scripts/core/combinator.gd    Combinator (RefCounted, статические методы): RECIPES, base/combo ability defs
scripts/core/core_system.gd   autoload "Core" (class_name CoreSystem): слоты, энергия, активация
resources/core/modules/*.tres  три базовых модуля (ModuleData)
scripts/effects/ability_burst.gd + scenes/effects/ability_burst.tscn  процедурные VFX способностей
scripts/ui/core_ui.gd + scenes/ui/core_ui.tscn                        меню ядра
```

- Автозагрузка `Core` зарегистрирована в `project.godot`: `Core="*res://scripts/core/core_system.gd"`.
- Сценарии обращаются к ядру по пути `/root/Core` (переменные `_core` / `_core_system`), поэтому работают и в обычном запуске, и в тестовых `--script` сценариях.
- `Combinator.check_combinations(active_modules)` принимает массив `ModuleData`, строк-имён или `null` и возвращает `Array[StringName]` доступных комбинаций.
- `CoreSystem.try_activate(slot)` возвращает словарь способности (`id`, `title`, `kind`, `cost`, `combo`, параметры эффекта) и списывает энергию; игрок исполняет эффект по полю `kind`.
- Состояние ядра (слоты и энергия) живёт в автозагрузке и переживает перезагрузку сцены после смерти; `Core.reset()` сбрасывает слоты и энергию.

### Консольные сообщения для проверки

- `[CORE] Комбо «Временной разлом» активировано на Q: -50 энергии (осталось 50 / 100).`
- `[CORE] «Временной разлом»: волна задела врагов — 1, замедлено — 1.`
- `[CORE] Недостаточно энергии для «Временной разлом»: нужно 50, доступно 30.`
- `[CORE UI] «Импульс» установлен в слот Q.`

## Инвентарь, лут и сундуки (Part 4)

### Стартовый набор

Инвентарь — автозагрузка `Inventory` (`scripts/inventory/inventory_system.gd`). На старте (и после `reset_to_start()`) в нём 6 занятых слотов из 20:

| Предмет | id | Категория | Редкость (рамка) | Особенности |
|---|---|---|---|---|
| Энергетический клинок | `energy_blade` | Оружие | Обычный (серый) | Урон 10, 2.857 атк/с, замах 36 px + радиус 26 px. **Активное оружие по умолчанию**; воспроизводит откалиброванную атаку Part 2. |
| Импульсный пистолет | `pulse_pistol` | Оружие | Необычный (зелёный) | Урон 7, 5.0 атк/с, замах 200 px + радиус 14 px, розовый след атаки. |
| Тяжёлый молот | `heavy_hammer` | Оружие | Эпический (фиолетовый) | Урон 24, 1.2 атк/с, замах 44 px + радиус 38 px, оранжевый широкий след. |
| Металлолом | `scrap_metal` | Ресурс | Обычный (серый) | Стакается до 99. |
| Энергоячейка | `energy_cell` | Ресурс | Необычный (зелёный) | Стакается до 99. |
| Импульс / Искажение / Перегрузка | `module_pulse`, `module_distortion`, `module_overload` | Модули | Обычный / Редкий / Эпический | Ссылаются на те же `ModuleData`, что и каталог ядра; название, описание и редкость берутся из модуля. |

Ресурсы (`scrap_metal`, `energy_cell`) в стартовый набор не входят — их дают враги и сундуки.

### Ресурсы предметов (`resources/items/`)

- `item_data.gd` — `ItemData` (`extends Resource`): `id`, `display_name`, `description`, `rarity` (`COMMON, UNCOMMON, RARE, EPIC, LEGENDARY`), `icon: Texture2D` + `icon_color` (заглушка-ColorRect, пока нет текстуры), `stackable`, `max_stack`, `category` (`MODULE, WEAPON, RESOURCE`), `module: ModuleData`. Хелперы: `get_title()`, `get_description()`, `get_rarity()` (для модулей — из `ModuleData`), `get_rarity_color()`, `get_rarity_title()`, `get_stack_limit()`.
- `weapon_data.gd` — `WeaponData extends ItemData`: `damage`, `attack_speed` (атак/сек), `reach` (px до хитбокса), `hitbox_radius`, `effect_color`; `get_attack_cooldown() = 1 / attack_speed`, `get_total_range()`.
- `weapons/energy_blade.tres`, `weapons/pulse_pistol.tres`, `weapons/heavy_hammer.tres` — три оружия.
- `resources/scrap_metal.tres`, `resources/energy_cell.tres` — два ресурса (`stackable = true`, `max_stack = 99`).
- `modules/pulse_module.tres`, `modules/distortion_module.tres`, `modules/overload_module.tres` — предметы-модули (ссылка на `resources/core/modules/*.tres`).
- Каталог: `scripts/inventory/item_database.gd` (`ItemDatabase.get_item(id)`, `get_all()`, `get_ids()`), ресурсы кэшируются и переиспользуются.

Цвета рамок редкости (`ItemData.RARITY_COLORS`): Common — серый `#9aa4b2`, Uncommon — зелёный `#4ecb71`, Rare — синий `#4a9eff`, Epic — фиолетовый `#b06cff`, Legendary — золотой `#ffb545`.

### Инвентарь (`Inventory`, автозагрузка)

- Хранение: `items: Dictionary` вида `{ item_id: quantity }`. Одна запись = один слот; `MAX_SLOTS = 20`. Ресурсы стакаются до 99, модули и оружие уникальны (лимит 1, повтор не принимается). `active_weapon_id` — выбранное оружие (по умолчанию `energy_blade`).
- API: `add_item(id, amount) -> int` (сколько реально поместилось), `remove_item(id, amount) -> bool`, `has_item(id, amount) -> bool`, `get_quantity(id)`, `get_items_by_category(category) -> Array[Dictionary]` (записи `{id, quantity, item}`), `get_all_items()`, `get_used_slots()`, `get_free_slots()`, `is_full()`, `get_addable_amount(id, amount)`, `set_active_weapon(id)`, `get_active_weapon()`, `clear()`, `reset_to_start()`.
- Сигналы: `inventory_changed`, `item_added(item_id, amount)`, `item_removed(item_id, amount)`, `active_weapon_changed(item_id)`.
- Состояние живёт в автозагрузке и переживает перезагрузку сцены после смерти. Слоты RE:CORE по-прежнему хранит `Core`; инвентарь лишь передаёт `ModuleData` в `Core.add_module()`.

### Лут (`LootTable`, `loot_drop.tscn`)

- `scripts/inventory/loot_table.gd` — таблицы выпадения:
  - враг: 1–2 стека ресурсов (`scrap_metal` ×1–3 или `energy_cell` ×1–2) и с шансом 50% один модуль (Pulse / Distortion / Overload);
  - сундук: 1–3 предмета, каждый — ресурс ×2–5 (55%) или модуль ×1 (45%).
- `scenes/effects/loot_drop.tscn` + `scripts/effects/loot_drop.gd` (`LootDrop extends Node2D`): кинематический «физический» предмет без коллайдера. При спавне получает импульс разлёта (`scatter_from(origin)`, 150–300 px/s, трение 900 px/s²), останавливается. Если живой игрок ближе **50 px** и инвентарь может принять предмет — дроп ускоряется к игроку (до 640 px/s); в радиусе 16 px добавляется в `Inventory` и исчезает. Если стак заполнен/инвентарь полон — дроп не притягивается, остаётся на полу и пишет в консоль `[LOOT] Не удалось подобрать…` (не чаще раза в 2.5 с). Частичный подбор (например, 97 + 3 → 99 и 1 остаётся) поддерживается. Визуал процедурный: свечение и рамка цвета редкости, форма по категории (ромб — модуль, квадрат — оружие, круг — ресурс), тень и покачивание.
- `scripts/enemies/test_enemy.gd`: в `_enter_death()` вызывает `_spawn_loot()` — спавнит дропы в родителя врага (комнату), поэтому они переживают исчезновение трупа. Консоль: `[LOOT] Враг повержен, выпало: …`.

### Сундук (`Chest`)

- `scenes/interactables/chest.tscn` + `scripts/interactables/chest.gd` (`Chest extends StaticBody2D`): состояния `CLOSED` / `OPENED`. Круглый коллайдер на слое World (игрок и враги не проходят сквозь), z-index ниже игрока. Экземпляр `Chest` в `test_room.tscn` стоит на `(620, 560)`.
- Взаимодействие: игрок в радиусе **60 px**; действие `interact` (физические **E** или **F**) либо **ЛКМ** по сундуку, когда игрок рядом. Над сундуком в радиусе видна подсказка `[E] Открыть`.
- `open()`: однократно. Наклоняет крышку (`Lid`, Tween 0.35 с, `TRANS_BACK`), показывает внутреннее свечение, спавнит 1–3 `loot_drop.tscn` вокруг себя с разлётом и переходит в `OPENED`. Повторные `open()` / нажатия ничего не дают.
- Приоритет **E**: плеер подавляет способность слота 1 (E), если зажата/нажата action `interact` и игрок находится в радиусе любого узла группы `interactables`. Если нажать только `ability_e` (например, из тестов), способность срабатывает как раньше. Пока игрок стоит вплотную к сундуку, физическая **E** зарезервирована под взаимодействие (у открытого сундука — просто ничего не делает); отойдите на >60 px, чтобы снова кастовать E.

### Интерфейс инвентаря

- `scenes/ui/inventory_ui.tscn` + `scripts/ui/inventory_ui.gd`, экземпляр `InventoryUI` добавлен в `test_room.tscn`. Открытие/закрытие — **I / Tab** (action `toggle_inventory`), **Esc** закрывает. Пока открыт — `SceneTree.paused = true`, слой работает в `PROCESS_MODE_ALWAYS`; при закрытии/выгрузке сцены пауза, поставленная меню, снимается. Открытие инвентаря закрывает меню ядра и наоборот.
- Содержимое: заголовок, счётчик `СЛОТЫ занято / 20`, сетка `GridContainer` 5 × 4 = 20 слотов, строка статуса, подсказка внизу.
- Слот: иконка-заглушка (или `TextureRect`, если у предмета появится `icon`), название, «Категория · Редкость», количество `×N` для стакающихся, строка состояния (`В ядре: Q`, `Активное оружие`, `Клик — установить в ядро`, `Нет свободных слотов`), рамка цвета редкости (2 px), у активного оружия — золотая рамка 3 px, у пустых слотов — тёмная рамка 1 px. Tooltip содержит описание и характеристики оружия.
- Клик по **модулю**: `Core.add_module(module)` в первый свободный слот. Если все 3 слота заняты — статус и консоль `Нет свободных слотов`; если модуль уже стоит — `«…» уже установлен в ядро (слот Q)`. Освободили слот (кнопкой «Убрать» в меню ядра или `Core.remove_module`) — модуль снова устанавливается кликом.
- Клик по **оружию**: `Inventory.set_active_weapon(id)` + `PlayerController.equip_weapon(weapon)` — меняются урон ЛКМ, скорость атаки (кулдаун = 1 / attack_speed), позиция и радиус хитбокса, геометрия и цвет следа атаки. «Перегрузка» умножает урон текущего оружия на 1.5 (клинок 10→15, пистолет 7→11, молот 24→36).
- Клик по **ресурсу**: показывает описание и количество в строке статуса.
- Консоль: `[INVENTORY UI] «Импульс» установлен в слот Q.`, `[INVENTORY UI] Активное оружие: «Импульсный пистолет» (урон 7, 5.00 атк/с, дальность 214).`, `[INVENTORY UI] Нет свободных слотов для «…».`

### Архитектура Part 4

```text
resources/items/item_data.gd                  ItemData (Resource, class_name)
resources/items/weapon_data.gd                WeaponData extends ItemData
resources/items/weapons/*.tres                3 оружия
resources/items/resources/*.tres              2 ресурса (scrap_metal, energy_cell)
resources/items/modules/*.tres                3 предмета-модуля (ссылки на ModuleData)
scripts/inventory/item_database.gd            ItemDatabase: кэш ItemData по id
scripts/inventory/inventory_system.gd         автозагрузка "Inventory"
scripts/inventory/loot_table.gd               LootTable: броски лута врага/сундука
scripts/effects/loot_drop.gd + scenes/effects/loot_drop.tscn
scripts/interactables/chest.gd + scenes/interactables/chest.tscn
scripts/ui/inventory_ui.gd + scenes/ui/inventory_ui.tscn
```

Изменения существующих файлов: `project.godot` (автозагрузка `Inventory`, действия `toggle_inventory` = I/Tab, `interact` = E/F, `toggle_core_ui` = только C), `player_controller.gd` (`current_weapon`, `equip_weapon()`, профиль атаки от оружия, группа `player`, приоритет E у интерактивных объектов), `test_enemy.gd` (лут при смерти), `core_ui.gd` (группа `pause_menus`, закрытие инвентаря при открытии), `test_room.tscn` (сундук, `InventoryUI`, подсказка HUD).

## Процедурная генерация подземелий (Part 5)

### Алгоритм (`scripts/generation/dungeon_generator.gd`, `DungeonGenerator`)

1. **Состав подземелья.** Число комнат берётся из конфига (`room_count`; `0` = случайно из `min_rooms..max_rooms`, по умолчанию 5..8) и делится на: 1 стартовую + C боевых (3..5) + T сокровищниц (1..2) + 1 босса. Так как `1 + 1 + 3 + 1 = 6`, реальный минимум — **6 комнат**: запрос `room_count = 5` поднимается до 6 (иначе нельзя одновременно соблюсти «3–5 боевых» и «1–2 сокровищницы»); значения больше 8 обрезаются до 8.
2. **Размещение на сетке тайлов (128 px).** Стартовая комната стоит в (0, 0). Каждая следующая комната крепится к случайной уже стоящей комнате через её свободную сторону двери (N/E/S/W) так, чтобы противоположная дверь новой комнаты смотрела на дверь родителя, а между полами было ровно `gap_tiles` (3) свободных тайла. Кандидат отбрасывается, если прямоугольник пола (раздутый на половину зазора) пересекается с полом любой другой комнаты или выходит за `map_extent_tiles` (±48 тайлов). Сначала делается до 96 случайных попыток, затем — полный перебор допустимых кандидатов в случайном порядке; если и он пуст, вся генерация повторяется (до 12 раз, поток RNG при этом продолжается — результат для данного seed всё равно детерминирован).
3. **Босс.** Комната босса (6×6) ставится последней и только как сосед комнаты с максимальной BFS-дистанцией от старта; из таких вариантов выбирается самый далёкий по евклидову расстоянию (ничьи — случайно). Поэтому дистанция босса строго больше дистанции любой другой комнаты. Если самая глубокая комната не может принять 6×6 (нет свободной стороны/места), попытка перезапускается.
4. **Коридоры.** Каждое ребро дерева = один прямой коридор: двери выровнены по центру стороны, поэтому пол коридора идёт от центра одной двери до центра другой (сквозь проёмы в стенах) и имеет ширину 96 px; по бокам — две стены толщиной 48 px. L-образные коридоры не нужны. Число коридоров = число комнат − 1; связность «старт → любая комната → босс» гарантирована.
5. **Данные спавна.** Для каждой комнаты формируется список `spawns` из её `RoomData`: враги (только боевые и босс; первый враг комнаты босса помечен `variant: "boss"`), сундуки (только сокровищницы), декор, `player_start` (старт) и `exit` (босс). Координаты сразу переведены в мировые пиксели. Генератор не создаёт узлы — только данные.

**Детерминизм.** Все случайные решения идут через `RandomNumberGenerator` с `seed`; глобальные `randf()/randi()/shuffle()/noise()` не используются (перемешивание — собственный Fisher–Yates на `_rng`). Один и тот же `seed` + `config` дают побитово одинаковый словарь данных в разных процессах. Конфиг не мутируется.

**API.** `DungeonGenerator.new(p_seed, p_config).generate(p_seed, p_config) -> Dictionary` (пустой словарь при ошибке, текст — в `last_error`). Ключи результата: `seed`, `config`, `attempt`, `room_count`, `room_type_counts {start, combat, treasure, boss}`, `start_room`, `boss_room`, `exit {room, tile, position, radius}`, `bounds`, `rooms[]`, `corridors[]`, `edges[]`. Комната: `index, room_id, type, size, origin, rect, center, doors [{dir, target}], data_path, scene_path, tilemap_data, spawns, player_start, exit, distance`. Коридор: `a, b, a_dir, b_dir, orientation ("vertical"/"horizontal"), floor_rect, walls [Rect2, Rect2], a_door, b_door, center`. Спавн: `{kind: "enemy"|"chest"|"decor"|"player_start", tile, position, variant?}`.

**Конфиг** (`DEFAULT_CONFIG`): `room_count` (0 = случайно), `min_rooms` 5, `max_rooms` 8, `min_combat_rooms` 3, `max_combat_rooms` 5, `min_treasure_rooms` 1, `max_treasure_rooms` 2, `gap_tiles` 3 (минимум 3), `map_extent_tiles` 48, `max_placement_attempts` 96, `max_generation_attempts` 12. Пример: `{"room_count": 7, "min_treasure_rooms": 2, "max_treasure_rooms": 2}`.

### Библиотека комнат

`resources/rooms/room_data.gd` (`RoomData extends Resource`): `room_id`, `size` (в тайлах), `doors` (разрешённые стороны N/E/S/W), `tilemap_data` (палитра пола/стен + `tile_size`), `spawn_points` (`player_start`, `enemies`, `chests`, `decor`, `exit` — координаты тайлов от левого верхнего тайла пола), `scene_path`, `allowed_types`. Константы геометрии: `TILE_SIZE = 128`, `WALL_THICKNESS = 48`, `CORRIDOR_WIDTH = 96`.

| Файлы в `scenes/rooms/library/` | Размер | Тип | Спавн |
|---|---|---|---|
| `start_room.tscn` + `start_room.tres` | 4×4 тайла (512×512 px) | стартовая (бирюзовый акцент) | `player_start (2,2)`, 4 декора, без врагов/сундуков |
| `combat_room_small.tscn` + `.tres` | 4×4 | боевая (синий акцент) | 2 точки врагов `(1,1)`, `(2,2)`, 4 декора |
| `treasure_room.tscn` + `treasure_room.tres` | 3×3 (384×384 px) | сокровищница (золотой акцент) | 1 сундук в центре `(1,1)`, 4 декора, без врагов |
| `boss_room.tscn` + `boss_room.tres` | 6×6 (768×768 px) | босс (красный акцент) | враги `(2,2)` (босс), `(4,1)` и `(1,4)` (обычные), портал выхода `(3,3)`, 4 декора |

Каждая `.tscn` — тонкая оболочка: корень `Node2D` со скриптом `scripts/rooms/library_room.gd` (`LibraryRoom`) и экспортом `room_data = <свой .tres>`. При добавлении в дерево `LibraryRoom` строит стены (`StaticBody2D` на слое World из прямоугольных коллайдеров; у каждой открытой стороны — центрированный проём 96 px), рисует пол (шахматные плиты, сетка, внутренние тени), пороги дверей в цветах коридора, декор, стартовую площадку и стены. Разрешённые стороны дверей можно ограничить в `.tres` (`doors`), а в `spawn_points` — менять точки спавна. Чтобы добавить новый вариант комнаты, достаточно положить пару `.tscn` + `.tres` и дописать путь `.tres` в `DungeonGenerator.LIBRARY_PATHS` для нужного типа.

### Сцена подземелья и менеджер

`scenes/dungeons/dungeon_scene.tscn` + `scripts/dungeons/dungeon_manager.gd` (`DungeonManager`, группа `dungeon_manager`). Постоянные узлы сцены: `Rooms`, `Corridors`, `Spawns`, `Player`, `CanvasModulate`, `HUD` (`ControlsHint`, `HealthLabel`, `EnergyLabel`, `SeedLabel`), `CoreUI`, `InventoryUI`, `MinimapUI`. `build_dungeon(seed)`:

1. `DungeonGenerator.generate(seed, config)` → данные (при ошибке текущее подземелье не трогается).
2. Очистка прошлого рантайма (`Rooms`, `Corridors`, `Spawns` и все непостоянные дети корня — искры, волны способностей, дроп).
3. Инстанцирование комнат библиотеки (`LibraryRoom.setup` через свойства `room_data` / `open_doors` до `add_child`); позиция узла = центр пола комнаты.
4. Коллайдеры коридоров: на каждый коридор `StaticBody2D` (слой World, маска 0) с двумя прямоугольными стенами; полы и стены коридоров рисует `_draw()` менеджера.
5. **Только после геометрии** — спавн: `ExitPortal` (визуал портала, скрипт `scripts/dungeons/exit_portal.gd`), враги `test_enemy.tscn` (босс: 250 HP, урон 10, скорость 95 px/s; обычные — стандартные 50 HP) и сундуки `chest.tscn` в точках из данных.
6. Игрок: `revive()` если мёртв, иначе `heal()` до полного; `teleport_to(player_start)`; камера ограничивается общими границами подземелья (`bounds`).
7. HUD (seed, число комнат по типам, подсказка) и мини-карта.
8. Консоль: `[DUNGEON] Подземелье сгенерировано: seed=…, комнат=… (старт 1, боевых …, сокровищниц …, босс 1), коридоров=…, попытка=…` и строка про старт/босса/выход.

**Переходы.** `PlayerController` (Part 5): в физическом тике живой игрок проверяет `manager.is_player_at_exit(global_position)` (расстояние до портала ≤ 56 px) и вызывает `manager.on_exit_reached()`; менеджер генерирует новое подземелье (новый seed, если `new_seed_on_regenerate = true`, иначе тот же) и телепортирует игрока в стартовую комнату. После задержки смерти `PlayerController` вызывает `manager.on_player_died()` вместо `reload_current_scene()`: новое подземелье, `revive()` с полным HP и телепорт в старт. В `test_room` менеджера нет — там сохраняется прежняя перезагрузка сцены. Публичные методы игрока: `revive()`; менеджера: `build_dungeon(seed)`, `replay_current_seed()`, `is_player_at_exit(pos)`, `get_exit_position()`, `get_start_position()`, `get_current_room_index()`, `is_room_visited(i)`, `get_visited_rooms()`. Экспорты менеджера: `initial_seed` (0 = случайный), `room_count` (0 = по умолчанию), `regenerate_on_exit`, `new_seed_on_regenerate`. Аргументы командной строки после `--`: `--dungeon-seed=N`, `--dungeon-rooms=N`.

**Мини-карта** (`scenes/ui/minimap_ui.tscn` + `scripts/ui/minimap_ui.gd`, `MinimapUI extends Control` в `CanvasLayer` слоя 5, правый нижний угол): показывает только посещённые комнаты (буквы: С — старт, Б — бой, К — сокровищница, В — босс; цвет рамки по типу, белая рамка — текущая комната) и коридоры между двумя посещёнными комнатами. Посещение фиксируется менеджером при входе игрока в пол комнаты; при новом подземелье карта сбрасывается.

### Консольные сообщения Part 5

- `[DUNGEON] Подземелье сгенерировано: seed=2025, комнат=8 (старт 1, боевых 4, сокровищниц 2, босс 1), коридоров=7, попытка=1.`
- `[DUNGEON] Старт: комната 0 (start_room). Босс: комната 7 (boss_room), расстояние от старта: 4 переходов. Выход: (3136, 1216).`
- `[DUNGEON] Посещена комната 1: combat_room_small (боевая).`
- `[DUNGEON] Выход достигнут (seed 2025). Генерируется новое подземелье...` / `[DUNGEON] Новое подземелье готово: seed 2025 -> 1435264962. Игрок в стартовой комнате.`
- `[DUNGEON] Игрок погиб в подземелье (seed …). Генерируется новое подземелье...`

### Тестирование seed

```powershell
# Автотест Part 5: библиотека, детерминизм, 200 seed, конфиг, спавн, сцена,
# проходимость (physics flood fill), выход, повтор seed, смерть, мини-карта
godot --headless --path . --fixed-fps 60 --script res://tests/dungeon_test.gd

# Скриншоты (оконный режим): 12_dungeon_start, 13_dungeon_combat, 14_dungeon_boss, 15_dungeon_overview
godot --path . --fixed-fps 60 --script res://tests/capture_dungeon.gd

# Запуск с разными seed (число комнат печатается в консоль и видно в HUD)
godot --path . -- --dungeon-seed=2025
godot --path . -- --dungeon-seed=777 --dungeon-rooms=8

# Программная проверка детерминизма (из любого скрипта/консоли редактора)
var a: Dictionary = DungeonGenerator.new().generate(2025, {})
var b: Dictionary = DungeonGenerator.new().generate(2025, {})
assert(a == b)                      # одинаковый seed -> идентичные данные
DungeonGenerator.new().generate(2026, {}) == a   # обычно false — другой seed
```

Иллюстрации: `tests/output/12_dungeon_start.png`, `13_dungeon_combat.png`, `14_dungeon_boss.png`, `15_dungeon_overview.png` (общий вид подземелья seed 2025, zoom камеры).

### Ручной чек-лист Part 5

1. **F5** — запускается подземелье; в HUD строка `SEED N · комнат: K (старт 1 · бой … · сокровищниц … · босс 1) · коридоров: K−1`, в консоли — сводка. Игрок стоит на стартовой площадке в стартовой комнате (без врагов).
2. Пройти по коридорам в боевые комнаты: двери — разрывы в стенах шириной 96 px, коридоры обрамлены стенами с коллизией; в каждой боевой комнате 2 врага, в сокровищницах — по сундуку в центре (E открывает, как в Part 4), в стартовой врагов нет.
3. Дойти до комнаты босса (6×6, красный акцент): 3 врага (один крупнее по здоровью — босс) и пульсирующий портал в центре. Встать на портал → в консоли `[DUNGEON] Выход достигнут…`, генерируется новое подземелье, игрок на новой стартовой площадке, мини-карта сброшена.
4. Умереть (несколько ударов врагов, не уклоняясь) → через ~0.6 с игрок жив с HP 100/100 в стартовой комнате нового подземелья (сцена не перезагружается).
5. Повторить запуск с тем же seed (`--dungeon-seed=2025` дважды) — совпадают число/типы комнат, их расположение, двери, коридоры, точки спавна и портал. Для повтора без смены seed: `new_seed_on_regenerate = false` или `replay_current_seed()`.
6. Мини-карта (правый нижний угол) показывает только посещённые комнаты; текущая обведена белым; при входе в коридор подсветка снимается, а посещённые комнаты остаются.
7. В консоли нет ошибок при генерации, переходах, открытии сундуков и подборе лута.

### Замечания и ограничения Part 5

- В библиотеке один шаблон боевой комнаты, поэтому все боевые комнаты — экземпляры `combat_room_small` с разными наборами дверей; сокровищницы и старт тоже переиспользуются. Добавление вариантов — через `LIBRARY_PATHS`.
- L-образные коридоры не строятся: двери соседних комнат всегда выровнены, поэтому все коридоры прямые.
- Отдельного врага-босса нет: босс — это `test_enemy` с увеличенными HP/уроном и меньшей скоростью. Портал выхода активен сразу, убивать босса для перехода не требуется (бой с ним — по желанию).
- Топология — дерево (без циклов): каждая парочка «комната → сосед» соединена одним коридором; число коридоров строго = комнат − 1.
- Границы карты — квадрат ±48 тайлов от старта; при 6–8 комнатах он заполняется лишь частично.

## Что реализовано (сводно)

- `project.godot`: 1280×720, `canvas_items`/`keep`, действия `move_*`, `attack`, `dodge`, `ability_q/e/r` (Q/E/R), `toggle_core_ui` (C), `toggle_inventory` (I и Tab), `interact` (E и F), автозагрузки `Core` и `Inventory`, слои `World` (1), `Player` (2), `Enemy` (3), `PlayerAttack` (4).
- `scenes/player/player.tscn` + `scripts/player/player_controller.gd`: движение, камера, атака с хитбоксом, уклонение, здоровье, способности Q/E/R, заряд «Перегрузки», спавн VFX, активное оружие (`current_weapon`), приоритет E у сундуков.
- `scenes/enemies/test_enemy.tscn` + `scripts/enemies/test_enemy.gd`: FSM IDLE/CHASE/ATTACK/HURT/DEATH, группа `enemies`, API замедления `apply_slow(factor, duration)` / `is_slowed()`, выпадение лута при смерти.
- `scenes/rooms/test_room.tscn` + `scripts/rooms/test_room.gd`: комната, свет, HUD (управление, HP, энергия и подписи Q/E/R), `CoreUI`, `InventoryUI`, сундук `Chest`.
- `scenes/effects/hit_spark.tscn`, `scenes/effects/ability_burst.tscn`, `loot_drop.tscn`: процедурные эффекты попадания, способностей и предметы на земле.
- `scenes/ui/core_ui.tscn` + `scripts/ui/core_ui.gd`: меню ядра; `scenes/ui/inventory_ui.tscn` + `scripts/ui/inventory_ui.gd`: инвентарь.
- `resources/core/modules/pulse.tres`, `distortion.tres`, `overload.tres`: базовые модули; `resources/items/**`: предметы Part 4.
- `scripts/inventory/*.gd`, `scripts/interactables/chest.gd`: инвентарь, каталог предметов, таблицы лута, сундук.
- Part 5: `scripts/generation/dungeon_generator.gd` (`DungeonGenerator`, seed → данные подземелья), `resources/rooms/room_data.gd` (`RoomData`), `scenes/rooms/library/*.{tscn,tres}` + `scripts/rooms/library_room.gd` (`LibraryRoom` — 4 комнаты библиотеки), `scenes/dungeons/dungeon_scene.tscn` + `scripts/dungeons/dungeon_manager.gd` (`DungeonManager`) + `scripts/dungeons/exit_portal.gd` (`ExitPortal`), `scenes/ui/minimap_ui.tscn` + `scripts/ui/minimap_ui.gd` (`MinimapUI`). Главная сцена проекта — `scenes/dungeons/dungeon_scene.tscn`; `player_controller.gd` получил `revive()` и переходы по выходу/смерти (в `test_room` без менеджера — прежняя перезагрузка сцены); `smoke_test.gd` проверяет новую главную сцену (сам тест по-прежнему грузит `test_room.tscn`).

## Проверка

Из корня проекта (`godot` = `.tools\godot-4.8\Godot_v4.8-stable_win64_console.exe`):

```powershell
# Импорт/регистрация классов (после добавления новых class_name)
godot --headless --path . --import

# Part 4: инвентарь, лут, сундук, оружие, UI инвентаря (246 проверок)
godot --headless --path . --fixed-fps 60 --script res://tests/inventory_test.gd

# Тест ядра Part 3: модули, комбинатор, CoreSystem, UI, способности (271 проверка)
godot --headless --path . --fixed-fps 60 --script res://tests/core_test.gd

# Боевая система Part 2 (205 проверок)
godot --headless --path . --fixed-fps 60 --script res://tests/combat_test.gd

# Движение/камера Part 1 (156 проверок в headless, 168 в оконном режиме)
godot --headless --path . --fixed-fps 60 --script res://tests/smoke_test.gd

# Part 5: процедурные подземелья (249 проверок: библиотека, детерминизм, 200 seed,
# конфиг, спавн, сцена, проходимость, выход, повтор seed, смерть, мини-карта)
godot --headless --path . --fixed-fps 60 --script res://tests/dungeon_test.gd

# Скриншоты (оконный режим)
godot --path . --fixed-fps 60 --script res://tests/capture_screenshots.gd
godot --path . --fixed-fps 60 --script res://tests/capture_core_ui.gd   # 06_core_ui, 07_time_rift, 08_explosive
godot --path . --fixed-fps 60 --script res://tests/capture_inventory.gd # 09_inventory_ui, 10_chest_closed, 11_chest_opened_loot
godot --path . --fixed-fps 60 --script res://tests/capture_dungeon.gd   # 12_dungeon_start, 13_dungeon_combat, 14_dungeon_boss, 15_dungeon_overview
```

Результаты прогона Part 5: headless — `dungeon_test` PASS (249), регрессия Parts 1–4: `inventory_test` PASS (246), `core_test` PASS (271), `combat_test` PASS (205), `smoke_test` PASS (156). Главная сцена `dungeon_scene.tscn` в оконном режиме запускается без ошибок (проверено с `--dungeon-seed=777 --dungeon-rooms=8`: сгенерировано 8 комнат, 7 коридоров); из посторонних сообщений — только системное сообщение Windows о корневом хранилище сертификатов.

## Ручной чек-лист Part 3

1. Запустить проект (F5), убедиться, что консоль чиста.
2. Нажать **C** — открывается меню «ЯДРО RE:CORE», игра замирает (враг и VFX не двигаются, энергия не растёт). (Клавиши **I / Tab** с Part 4 открывают инвентарь; меню ядра и инвентарь закрывают друг друга.)
3. Нажать кнопку **«Импульс»** в инвентаре — модуль встаёт в слот Q. Нажать **«Искажение»** — встаёт в слот E. В строке комбинаций «Временной разлом» получает пометку `[ДОСТУПНО]`, в слоте Q стоимость меняется на 50 эн., в HUD — `Q: Временной разлом`.
4. Закрыть меню (**C** / **Esc**). Подойти к врагу (он в ~150–220 px) и нажать **Q**: в консоли появляются строки про комбо «Временной разлом» и «волна задела врагов — 1, замедлено — 1», энергия падает 100 → 50, враг получает 15 урона, подкрашивается и визуально ползёт медленнее (48 px/s вместо 120) около 2,5 с, вокруг игрока расходится бирюзовое кольцо и фиолетовое поле замедления.
5. **E** активирует базовое «Искажение» (замедление без урона, −30), **R** — «Перегрузку» (−40, ядро игрока светится оранжевым; следующий ЛКМ-удар наносит 15).
6. Нажать **Q** несколько раз подряд: после пары кастов энергии не хватит — в консоли `[CORE] Недостаточно энергии…`, урона и замедления нет, энергия не уходит в минус. Подождать — энергия восстанавливается (5/сек).
7. Собрать **«Импульс» + «Перегрузка»** (кнопкой «Убрать» снять «Искажение» и поставить «Перегрузку»): Q запускает «Взрывной импульс» — 30 урона в радиусе 190 px, оранжевое кольцо со вспышкой.
8. **Q** при пустом слоте Q и без рецепта (например, только «Искажение» в E) ничего не делает.

## Ручной чек-лист Part 4

1. Запустить проект (F5) — консоль чиста. На старте: у игрока клинок, в инвентаре 3 оружия и 3 модуля (6 / 20 слотов), в комнате справа-снизу стоит сундук `(620, 560)`.
2. Убить врага (несколько ЛКМ, 5 ударов клинком по 10 урона): в консоли `[LOOT] Враг повержен, выпало: …` (1–2 стека ресурсов и иногда один модуль). Предметы разлетаются от места смерти цветными значками; подойдите ближе 50 px — они притягиваются и подбираются, в консоли `[LOOT] Подобрано: «…» ×N.`
3. Нажать **I** (или **Tab**) — открывается «ИНВЕНТАРЬ», игра на паузе. В сетке 20 слотов: поднятые ресурсы (например, `Металлолом ×N`, `Энергоячейка ×N`) с серой/зелёной рамкой, 3 оружия (серая/зелёная/фиолетовая рамка, у активного клинка — золотая), 3 модуля (серый/синий/фиолетовый). Счётчик `СЛОТЫ N / 20` обновился.
4. Кликнуть по модулю (например, «Импульс»): строка статуса `«Импульс» установлен в слот Q.`, в консоли `[INVENTORY UI] «Импульс» установлен в слот Q.`; закройте инвентарь (**I** / **Esc**) и нажмите **C** — модуль стоит в слоте Q. Занять все три слота и кликнуть по любому модулю — статус `Нет свободных слотов` и `[INVENTORY UI] Нет свободных слотов для «…».`
5. Кликнуть по «Импульсному пистолету»: рамка переходит на него, статус `Активное оружие: «Импульсный пистолет» — Урон 7 · 5.0 атк/с · дальность 214 px.` Закрыть инвентарь: ЛКМ бьёт на 7 урона с большой дистанции (розовый след), быстро (кулдаун 0.2 с). «Тяжёлый молот» — 24 урона, медленный, широкий оранжевый след. Урон можно проверить по числу ударов до смерти врага (50 HP: клинок 5, пистолет 8, молот 3) или по логам.
6. Подойти к сундуку: на расстоянии ≤ 60 px над ним появляется `[E] Открыть`. Нажать **E** (или кликнуть ЛКМ по сундуку): крышка наклоняется, внутри загорается золотое свечение, вокруг разлетаются 1–3 предмета, в консоли `[CHEST] Сундук открыт: …`. Подсказка исчезает, повторные **E** / клики / `open()` лут не дают. **E** рядом с сундуком не тратит способность слота E — отойдите дальше 60 px, и **E** снова кастует.
7. Собрать выпавшие ресурсы и модули, открыть инвентарь — количество стакается (до 99), новые модули появляются в сетке. Дроп, который не помещается (стак 99 или модуль уже есть), остаётся лежать и не притягивается; в консоли `[LOOT] Не удалось подобрать «…»…`.
8. Убедиться, что в консоли нет ошибок при подборе, открытии сундука, кликах по модулям/оружию и закрытии меню; при открытом инвентаре энергия и враги стоят.

## Структура

```text
project.godot
scenes/
  dungeons/dungeon_scene.tscn                  главная сцена (Part 5)
  effects/hit_spark.tscn, ability_burst.tscn, loot_drop.tscn
  enemies/test_enemy.tscn
  interactables/chest.tscn
  player/player.tscn
  rooms/test_room.tscn
  rooms/library/start_room.tscn + .tres, combat_room_small.tscn + .tres,
			   treasure_room.tscn + .tres, boss_room.tscn + .tres
  ui/core_ui.tscn, inventory_ui.tscn, minimap_ui.tscn
scripts/
  core/module_data.gd, combinator.gd, core_system.gd
  dungeons/dungeon_manager.gd, exit_portal.gd
  effects/hit_spark.gd, ability_burst.gd, loot_drop.gd
  enemies/test_enemy.gd
  generation/dungeon_generator.gd
  interactables/chest.gd
  inventory/item_database.gd, inventory_system.gd, loot_table.gd
  player/player_controller.gd
  rooms/library_room.gd, test_room.gd
  ui/core_ui.gd, inventory_ui.gd, minimap_ui.gd
resources/
  combat/combat_constants.gd
  core/modules/pulse.tres, distortion.tres, overload.tres
  items/item_data.gd, weapon_data.gd
  items/weapons/energy_blade.tres, pulse_pistol.tres, heavy_hammer.tres
  items/resources/scrap_metal.tres, energy_cell.tres
  items/modules/pulse_module.tres, distortion_module.tres, overload_module.tres
  rooms/room_data.gd                           RoomData (Part 5)
tests/
  inventory_test.gd, core_test.gd, combat_test.gd, smoke_test.gd, dungeon_test.gd
  capture_inventory.gd, capture_core_ui.gd, capture_screenshots.gd, capture_dungeon.gd
```

## Основные настройки

- Скорость, ускорение и торможение игрока — экспортируемые параметры `Player` в `scenes/player/player.tscn`.
- Камера — `Player/Camera2D`: `position_smoothing_enabled = true`, `position_smoothing_speed = 8.0`, `ignore_rotation = true`.
- Размер комнаты и толщина стен — экспорты `room_size`, `wall_thickness` в `scripts/rooms/test_room.gd`.
- Энергия — константы `MAX_ENERGY`, `START_ENERGY`, `ENERGY_REGEN_PER_SECOND`, `CATALOG_PATHS` в `scripts/core/core_system.gd`.
- Параметры способностей и комбинаций (радиусы, урон, замедление, длительность) — таблицы `BASE_ABILITIES` и `COMBOS` в `scripts/core/combinator.gd`; стоимости базовых модулей — в `.tres`.
- Part 4: число слотов (`MAX_SLOTS = 20`), лимит стака (99) и стартовый набор (`STARTING_ITEMS`) — константы в `scripts/inventory/inventory_system.gd`; шансы и диапазоны лута — константы `LootTable` в `scripts/inventory/loot_table.gd`; радиусы подбора (`PICKUP_RADIUS = 50`, `COLLECT_RADIUS = 16`) — в `scripts/effects/loot_drop.gd`; радиусы и число предметов сундука — экспорты `Chest` в `scenes/interactables/chest.tscn`; урон / скорость / дальность оружия — поля `.tres` в `resources/items/weapons/`.
- Part 5: генерация — `DEFAULT_CONFIG` и `LIBRARY_PATHS` в `scripts/generation/dungeon_generator.gd`; геометрия — `TILE_SIZE`, `WALL_THICKNESS`, `CORRIDOR_WIDTH`, `EXIT_RADIUS` там же (дублированы в `RoomData`); параметры босса (`BOSS_HEALTH = 250`, `BOSS_DAMAGE = 10`, `BOSS_SPEED = 95`) — константы `DungeonManager`; экспорты менеджера `initial_seed`, `room_count`, `regenerate_on_exit`, `new_seed_on_regenerate` — в `scenes/dungeons/dungeon_scene.tscn` (узел `Dungeon`); размеры, двери и точки спавна комнат — в `.tres` внутри `scenes/rooms/library/`; палитры — `tilemap_data` тех же `.tres`, цвета коридоров — константы `RoomData`.

---

# Этап 7 — Прокачка, база игрока и сохранения

Главная сцена проекта теперь — **база `scenes/base/base_hub.tscn`**. Игра начинается на базе; экспедиция запускается с Терминала, а смерть или выход через портал возвращают игрока на базу.

## Новые и изменённые файлы

Новое:

- `scenes/base/base_hub.tscn` + `scripts/base/base_hub.gd` — комната базы (безопасная зона, процедурный визуал, HUD, свет, коллизии стен и колонн).
- `scripts/base/hub_station.gd` — станция базы (процедурная графика, коллайдер, группа `interactables`, `is_player_in_range()`).
- `scripts/base/terminal_ui.gd` — форма Терминала (seed, размер подземелья, старт экспедиции); узел `TerminalUI` внутри `base_hub.tscn`.
- `scripts/base/hub_popup.gd` — модальное окно-заглушка для Мастерской и Архива; узел `PopupUI` внутри `base_hub.tscn`.
- `scripts/progression/progression_system.gd` — autoload **`Progression`**.
- `resources/progression/skill_data.gd` — `SkillData` (ресурс навыка).
- `resources/progression/skills/*.tres` — 12 навыков (по 4 на ветку).
- `scenes/ui/progression_ui.tscn` + `scripts/ui/progression_ui.gd` — интерфейс прокачки (клавиша **K** или станция «Ядро»).
- `scenes/ui/pause_menu.tscn` + `scripts/ui/pause_menu.gd` — меню паузы (**Esc**) с ручным сохранением.
- `scripts/save_system/save_manager.gd` — autoload **`SaveManager`**.
- `tests/stage7_test.gd` — автотест этапа (414 проверок).
- `tests/capture_stage7.gd` + `tests/output/23..27_*.png` — скриншоты для ручного просмотра.

Изменено:

- `project.godot` — `run/main_scene = res://scenes/base/base_hub.tscn`, autoload'ы `Progression` и `SaveManager`, действие `toggle_progression` (K), версия `0.7.0`.
- `scripts/player/player_controller.gd` — бонусы прокачки (урон, крит, кулдаун уклонения, урон способностей, замедление), опыт за убийство врагов и боссов (подписка на сигнал `died` всех узлов группы `enemies`).
- `scripts/dungeons/dungeon_manager.gd` — награда за завершение экспедиции (`complete_expedition()`), возврат на базу через портал и при смерти (`_go_to_base()`), запуск экспедиции с базы (`pending_launch/pending_seed/pending_room_count`), строка уровня/опыта в HUD.
- `scripts/core/core_system.gd` — `apply_progression()` (макс. энергия, регенерация, множитель стоимости), `get_effective_cost()`, `get_effective_cost_for_slot()`.
- `scripts/inventory/inventory_system.gd` — `export_state()` / `import_state()` (снимок инвентаря по id предметов).
- `scripts/enemies/base_enemy.gd`, `resources/enemies/enemy_data.gd`, `resources/enemies/*.tres` — поле `xp_reward`: Разведчик 12, Страж 22, Охотник 18, Хранитель Руин (босс) 150; `BaseEnemy.get_xp_reward()`.
- `scripts/ui/core_ui.gd` — стоимость способности в UI показывается с учётом скидки ветки «Энергия».
- `scenes/dungeons/dungeon_scene.tscn` — добавлены `ProgressionUI`, `PauseMenu`, `HUD/LevelLabel`, обновлена подсказка управления.
- `tests/dungeon_test.gd` — переходы проверяются по новой логике (портал → награды → база; смерть → база; повтор seed через `replay_current_seed()`); `tests/smoke_test.gd` — проверка главной сцены; `tests/stage6_test.gd` и остальные тесты не менялись и проходят.

## База «Убежище руин»

- Безопасная зона: врагов нет, при входе игрок получает полное HP, камера ограничена комнатой 1536×1024.
- Станции (подходите и нажимаете **E**; подсказка внизу экрана):

| Станция | Действие |
|---|---|
| Ядро | управление модулями (`CoreUI`, клавиша C) |
| Мастерская | заглушка: окно с описанием будущего крафта и числом открытых рецептов |
| Хранилище | инвентарь и снаряжение (`InventoryUI`, I/Tab) |
| Терминал | выбор seed (пусто = случайный) и размера подземелья (случайно 6–8 / 6 / 7 / 8), кнопка «Начать экспедицию» |
| Архив | заглушка: окно с описанием будущего журнала и текущим прогрессом |

- Станции входят в группу `interactables`, поэтому рядом с ними **E** не тратится на способность в слоте 1 — как у сундуков.
- Оформление: светлее и теплее подземелья — песчано-сиреневые плиты, тёплый `CanvasModulate`, окна с лучами света, ковры, фонари, колонны, светящийся кристалл Ядра, тёплые и бирюзовые `PointLight2D`.
- Управление на базе: WASD — движение, E — взаимодействие, K — прокачка, I/Tab — инвентарь, C — ядро, Esc — пауза/сохранение.

## Прокачка

Autoload `Progression` (`scripts/progression/progression_system.gd`):

- `level` (1..50), `xp`, `skill_points`, `skill_ranks { id: ранг }`.
- Опыт для перехода с уровня L на L+1: `xp_to_next(L) = 50 + (L - 1) * 30` → 50, 80, 110, 140, …
- `add_xp(amount) -> int` — начисляет опыт, при необходимости повышает уровень несколько раз; возвращает число полученных уровней.
- `level_up() -> bool` — +1 уровень и **+1 очко навыка** (`SKILL_POINTS_PER_LEVEL = 1`), XP не трогает.
- `unlock_skill(id) -> bool` — тратит 1 очко на следующий ранг; проверяет очки, уровень, навык-предусловие и максимум ранга. `get_skill_block_reason(id)` возвращает причину отказа для UI.
- `get_stat_multiplier(stat) -> float` — произведение множителей `(1 + value_per_rank * ранг)` по всем изученным навыкам ветки для данного стата (не ниже 0.1; 1.0 без навыков). `get_stat_bonus(stat)` — сумма для аддитивных статов (крит).
- `apply_to_core()` — передаёт в `Core` множители `max_energy`, `energy_regen`, `ability_cost` (вызывается при загрузке, сбросе и каждом изучении навыка).
- `to_dict()` / `from_dict()` — сохранение/загрузка (навыки по id, некорректные данные обрезаются/игнорируются). `reset()` — сброс.
- Сигналы: `xp_changed`, `level_gained`, `skill_points_changed`, `skill_unlocked`, `skills_changed`, `stats_changed`.

### Навыки (`resources/progression/skills/`)

| Ветка | ID | Название | Эффект за ранг | Макс. ранг | Уровень | Требование |
|---|---|---|---|---|---|---|
| Разрушение | `destr_sharp_edges` | Заточенные грани | урон оружием +8% | 3 | 1 | — |
| Разрушение | `destr_weak_point` | Слабое место | шанс крита +5% | 3 | 2 | — |
| Разрушение | `destr_execution` | Казнь | урон крита +20% (150% → 170% …) | 3 | 3 | Слабое место 1 |
| Разрушение | `destr_ruin_slayer` | Сокрушитель руин | урон оружием +6% | 2 | 5 | Заточенные грани 2 |
| Контроль | `ctrl_time_weaver` | Ткач времени | сила замедления +10% | 3 | 1 | — |
| Контроль | `ctrl_time_chains` | Оковы времени | длительность замедления +15% | 3 | 2 | Ткач времени 1 |
| Контроль | `ctrl_stasis` | Стазис | радиус замедления +10% | 2 | 3 | Ткач времени 1 |
| Контроль | `ctrl_rapid_shift` | Быстрый сдвиг | перезарядка уклонения −8% | 3 | 1 | — |
| Энергия | `energy_deep_reservoir` | Глубокий резервуар | макс. энергия +10% | 3 | 1 | — |
| Энергия | `energy_rapid_flow` | Быстрый ток | регенерация энергии +15% | 3 | 1 | — |
| Энергия | `energy_efficiency` | Экономное ядро | стоимость способностей −6% (мин. 1) | 3 | 2 | Глубокий резервуар 1 |
| Энергия | `energy_surge` | Импульс ядра | урон способностей и комбо +8% | 2 | 3 | Быстрый ток 1 |

Как навыки применяются:

- **Урон оружия:** `get_next_attack_damage()` = `round(damage_weapon × damage × overload)`; при старте взмаха бросается крит: `round(урон × (1.5 + бонус «Казни»))`. Базовый шанс крита — 0%, поэтому бой без навыков детерминирован (старые тесты не затронуты).
- **Уклонение:** перезарядка = `1.5 × dodge_cooldown` (не ниже 0.2 с).
- **Способности:** урон умножается на `ability_damage`; замедление — радиус × `slow_radius`, длительность × `slow_duration`, сила: `factor' = 1 − (1 − factor) × slow_power` (нижняя граница 0.05).
- **Энергия:** `max_energy = round(100 × max_energy)`, регенерация = `5.0 × energy_regen`/с, стоимость = `round(cost × ability_cost)` (не меньше 1); при потере навыков энергия обрезается до нового максимума.

Интерфейс прокачки (`K` или станция «Ядро»): уровень, полоса опыта, очки навыков, сводка характеристик, три колонки с карточками навыков (ранг `X / max`, описание, требования, кнопка «Изучить · 1 очк. (текущий → следующий бонус)» или причина блокировки). Пока окно открыто, дерево сцены на паузе; открытие любого модального окна закрывает остальные.

## Сохранения (`SaveManager`)

- Основной файл: **`user://savegame.json`** (UTF-8, pretty-print JSON). Резервная копия: **`user://savegame.json.bak`** — перед каждой записью предыдущий файл копируется туда.
- Запись атомарная по смыслу: данные пишутся в `savegame.json.tmp`, проверяются парсером, затем заменяют основной файл (при отказе rename — прямая запись). Ошибка записи не портит прежнее сохранение и сопровождается `save_failed`.
- Загрузка: основной файл → при отсутствии/повреждении/неподдерживаемой версии — `.bak`. Если не читается ни один, `load_game()` возвращает `false`, состояние не меняется, в консоль идёт предупреждение (без спама ошибок движка: используется `JSON.parse()`).
- Ресурсы сохраняются **по ID**: предметы/оружие — id из `ItemDatabase`, модули ядра — `name` (`Pulse`, `Distortion`, `Overload`, `RuinGuardian`), навыки — id (`destr_sharp_edges`, …). Пути `res://` в файл не пишутся.

Пример структуры:

```json
{
  "version": 1,
  "saved_at": "2026-12-14T20:31:49",
  "saved_at_unix": 1797269509,
  "reason": "manual",
  "inventory": { "items": { "energy_blade": 1, "scrap_metal": 7, "energy_cell": 3 } },
  "equipment": { "active_weapon": "energy_blade", "core_slots": ["Pulse", null, "Distortion"] },
  "progression": {
	"level": 3, "xp": 20, "skill_points": 0,
	"skills": { "destr_sharp_edges": 1, "ctrl_rapid_shift": 1 }
  },
  "recipes": ["recipe_alpha"],
  "settings": { "master_volume": 1.0, "music_volume": 0.8, "sfx_volume": 0.5, "screen_shake": true }
}
```

| Сохраняется | Не сохраняется |
|---|---|
| инвентарь (предметы и количества) | текущее подземелье: seed, комнаты, коридоры, враги, сундуки, портал |
| экипировка: активное оружие, слоты ядра Q/E/R | неподобранный лут на полу |
| прогресс: уровень, опыт, очки и ранги навыков | позиция/HP игрока в подземелье (на базе всегда полное HP) |
| открытые рецепты (`recipes`, API `unlock_recipe(id)`) | текущая энергия ядра и таймеры боя |

Автосохранение (только когда запущена настоящая игровая сцена, `SaveManager.can_autosave()`):

- вход на базу (в т.ч. после смерти и портала) — `base_enter`;
- старт экспедиции с Терминала — `expedition_start`;
- новый уровень — `level_up`; изучение навыка — `skill_unlocked`;
- открытие рецепта (`unlock_recipe`) — `recipe_unlocked`; изменение настройки — `settings`;
- возврат на базу из подземелья — `return_to_base`.

Ручное сохранение: **Esc → «Сохранить игру»** (`save_game("manual")`), «Выйти из игры» сохраняет с причиной `quit`. В тестовых запусках `--script` авто-загрузка при старте отключена, а автосохранение не срабатывает, пока сцена не назначена `current_scene`, поэтому тесты не трогают реальный `savegame.json`; `SaveManager.save_path` можно переназначить (так делают `stage7_test.gd` и `dungeon_test.gd`).

## Цикл «База → Подземелье → База»

1. Запуск игры → база (игрок у входа, полное HP, автосохранение `base_enter`).
2. Игрок подходит к Терминалу, жмёт **E**, при необходимости вводит seed и выбирает размер, нажимает «Начать экспедицию» (или Enter в поле seed). Прогресс сохраняется (`expedition_start`), `DungeonManager.pending_*` получает параметры, сцена меняется на подземелье, менеджер строит его и тратит pending-запрос.
3. Убийства врагов дают XP (Разведчик 12, Страж 22, Охотник 18, босс 150 — засчитываются и призванные боссом Разведчики). Каждый новый уровень даёт +1 очко навыка и автосохранение.
4. **Выход через портал в комнате босса:** `complete_expedition()` начисляет +40 XP и лут (4 металлолома, 2 энергоячейки; что не влезло в полный инвентарь — теряется и пишется в лог), затем сцена меняется на базу; вход на базу автосохраняет инвентарь и прогресс.
5. **Смерть:** через 0.6 с после 0 HP `on_player_died()` возвращает на базу; глобальный прогресс и подобранный лут остаются в autoload'ах и сохраняются при входе на базу. Неподобранный лут и состояние подземелья теряются, подземелье в следующий раз генерируется заново.
6. **Перезапуск игры:** `SaveManager._ready()` загружает `savegame.json` (или `.bak`) в `Progression`, `Inventory`, `Core`; игрок снова на базе. Закрытие игры без ручного сохранения сохраняет прогресс на всех перечисленных триггерах (вход на базу, уровень, навык, рецепт, старт экспедиции).

## Автотесты

```powershell
$godot = ".tools\godot-4.8\Godot_v4.8-stable_win64_console.exe"
& $godot --headless --path . --import
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage7_test.gd   # 414 проверок
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage7_input_check.gd  # 22 проверки: реальные нажатия E/K/Esc/I/C
& $godot --headless --path . --fixed-fps 60 --script res://tests/dungeon_test.gd  # 258 проверок (обновлён под этап 7)
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage6_test.gd   # 323
& $godot --headless --path . --fixed-fps 60 --script res://tests/inventory_test.gd # 247
& $godot --headless --path . --fixed-fps 60 --script res://tests/core_test.gd      # 280
& $godot --headless --path . --fixed-fps 60 --script res://tests/combat_test.gd    # 205
& $godot --headless --path . --fixed-fps 60 --script res://tests/smoke_test.gd     # 156
```

`stage7_test.gd` покрывает: конфигурацию проекта, каталог навыков, правила XP/уровней/очков/предусловий/рангов, все множители, сериализацию, интеграцию с `Core` (пул, регенерация, стоимость), `SaveManager` (структура снимка, `.bak`, восстановление, повреждённый файл → `.bak`, отсутствие данных подземелья, запрет автосохранения вне игровой сцены, ошибка записи), интеграцию с игроком (урон, крит, «Перегрузка», кулдаун уклонения, урон способностей, замедление на реальных врагах, опыт за Разведчика и за награду босса), цикл «база → терминал → подземелье → портал → база», смерть → база, UI прокачки, ручное сохранение из паузы, автосохранение при открытии рецепта и «перезапуск» через `load_game()`.

Скриншоты (оконный режим, не headless): `& $godot --path . --fixed-fps 60 --script res://tests/capture_stage7.gd` → `tests/output/23_base_hub_overview.png`, `24_base_terminal_prompt.png`, `25_terminal_ui.png`, `26_progression_ui.png`, `27_pause_menu_manual_save.png`.

## Ручной чек-лист этапа 7

1. Запустить проект (F5) — игрок появляется на базе; в HUD «БАЗА · УБЕЖИЩЕ РУИН», уровень 1, 0 опыта.
2. Пройтись по станциям: у Ядра открывается управление модулями (C), у Хранилища — инвентарь (I/Tab), у Мастерской и Архива — окна-заглушки, у Терминала — форма экспедиции с подсказкой «[E] Терминал — …».
3. У Терминала нажать E, ввести seed (например, 2025), выбрать «Ровно 6 комнат», нажать «Начать экспедицию» — загружается подземелье; в HUD слева внизу строка «УР. 1 · Опыт 0 / 50 · …».
4. Убить несколько врагов — в консоли `[XP] «…» повержен: +N опыта.`, при 50 XP — `[PROGRESSION] Новый уровень: 2!`, в HUD появляются очки навыков.
5. Нажать K — открыть прокачку, изучить «Заточенные грани» (кнопка «Изучить · 1 очк. (+0% → +8%)»); закрыть K/Esc; урон оружия в логе/по врагам вырос (10 → 11). В консоли — автосохранение `skill_unlocked`.
6. Дойти до портала в комнате босса — в консоли награда `[DUNGEON] Награда за экспедицию … +40 опыта, лут: Металлолом ×4, Энергоячейка ×2`, затем переход на базу и автосохранение `base_enter`.
7. Снова запустить экспедицию и погибнуть — через 0.6 с возврат на базу с полным HP; уровень, навыки, инвентарь и подобранный в подземелье лут сохранились.
8. Esc → «Сохранить игру» — в окне паузы «Сохранено: ЧЧ:ММ:СС»; закрыть и открыть игру — уровень, навыки, инвентарь, экипировка и открытые рецепты восстановлены.
9. Проверить `user://savegame.json` (Windows: `%APPDATA%\Godot\app_userdata\RE-CORE\savegame.json`) и появление `.bak` после второго сохранения; в консоли нет ошибок при сохранении/загрузке.

## Ограничения этапа

- Мастерская — заглушка (окно с описанием), Архив с Этапа 8 открывает настоящий интерфейс записей; крафта и диалогов нет. API `SaveManager.unlock_recipe(id)` и поле `recipes` в сохранении уже готовы для будущего крафта.
- «Выбор подземелья» на Терминале — это выбор seed и числа комнат (6/7/8/случайно); отдельных биомов/уровней сложности пока нет.
- `master_volume`, `music_volume`, `sfx_volume` с Этапа 8 применяются к шинам `Master` / `Music` / `SFX` и сохраняются; `screen_shake` по-прежнему только хранится в настройках.
- `regenerate_on_exit` у `DungeonManager` больше не пересоздаёт подземелье: выход с портала всегда завершает экспедицию и ведёт на базу (флаг оставлен как выключатель выхода для инструментов).

# Этап 8 — Главное меню, аудио и Архив

## Новые и изменённые файлы

| Файл | Назначение |
|---|---|
| `scenes/ui/main_menu.tscn` + `scripts/ui/main_menu.gd` | Главное меню (главная сцена проекта): логотип, кнопки «Новая игра» / «Продолжить» / «Настройки» / «Выход», оверлеи настроек и подтверждения новой игры. |
| `scripts/ui/menu_background.gd` | Анимированный процедурный фон меню: звёзды, разлом «Раскол» с вращающимися рунными кольцами, холмы, руины (арка с ядром, колонны, башня), туман и мотыльки-угольки. |
| `scripts/ui/recore_ui_theme.gd` | Общая палитра и `Theme` (моноширинный системный шрифт Cascadia Mono / Consolas / JetBrains Mono / Courier New, тёмно-синие панели, бирюзовые и фиолетовые акценты, золото). |
| `scenes/ui/archive_ui.tscn` + `scripts/ui/archive_ui.gd` | Интерфейс Архива: список открытых записей, окно чтения, подсказки по закрытым записям; входит в группу `pause_menus`. |
| `scripts/audio/audio_manager.gd` | Автозагрузка `AudioManager`: шины `Master` / `Music` / `SFX`, кроссфейд музыки, пул SFX, громкости из настроек. |
| `tools/generate_audio_assets.py` | Генератор всех аудиофайлов (только стандартная библиотека Python 3, детерминирован). |
| `assets/audio/music/*.wav`, `assets/audio/sfx/*.wav` + `assets/audio/README.md` | Сгенерированные треки и звуки (подробности — в `assets/audio/README.md`). |
| `resources/lore/lore_entry.gd` | `LoreEntry extends Resource`: id, title, category, order, summary, body, unlock_condition, unlock_hint, accent_color. |
| `resources/lore/archive_entries.gd` | `ArchiveEntries` (каталог): список ресурсов, порядок, стартовые записи, выборка по условию открытия. |
| `resources/lore/entries/entry_01_the_rift.tres`, `entry_02_the_core.tres`, `entry_03_ruins.tres` | Три сюжетные записи Архива. |
| `scripts/save_system/save_manager.gd` | Добавлены `unlocked_lore`, `unlock_lore()`, `unlock_lore_by_condition()`, `has_lore()`, `get_unlocked_lore()`, сигнал `lore_unlocked`, `start_new_game()`. |
| `scripts/base/base_hub.gd`, `scenes/base/base_hub.tscn` | Станция «Архив» открывает `ArchiveUI`; вход на базу включает музыку `base`. |
| `scripts/dungeons/dungeon_manager.gd` | Музыка зон `dungeon` ↔ `boss`; открытие записей 02 (первый вход в подземелье) и 03 (победа над боссом) с автосохранением. |
| `scripts/player/player_controller.gd`, `scripts/interactables/chest.gd`, `scripts/effects/loot_drop.gd` | Вызовы SFX: взмах, попадание по врагу, уклонение, урон игроку, активация способности, сундук, подбор лута. |
| `project.godot` | Главная сцена — `res://scenes/ui/main_menu.tscn`; автозагрузка `AudioManager`; версия 0.8.0. |
| `tests/stage8_test.gd`, `tests/capture_stage8.gd` | Автотест Этапа 8 (312 проверок) и скриншоты 28–31. |

## Главное меню

- **«Новая игра»** — если сохранения нет, сразу вызывает `SaveManager.start_new_game()` (сброс `Progression`, `Inventory`, `Core`, рецептов и Архива к стартовому состоянию, удаление `savegame.json` и `.bak`, запись нового профиля; настройки громкости сохраняются) и переходит на базу. Если сохранение есть, сначала показывается подтверждение «Начать новую игру?» с кнопками «Начать заново» / «Отмена».
- **«Продолжить»** — активна только при наличии `user://savegame.json`; вызывает `SaveManager.load_game()` и переходит на базу. Без сохранения кнопка неактивна и показывает подсказку.
- **«Настройки»** — ползунки «Общая громкость», «Музыка», «Звуки» (0–100%). Значения сразу пишутся в `SaveManager.settings`, `AudioManager` применяет их к шинам `Master` / `Music` / `SFX` (0% = mute). При наличии профиля изменение сохраняется (`settings`), без профиля — остаётся в памяти и попадает в первое автосохранение новой игры (ползунок сам по себе не создаёт `savegame.json`). Закрытие — «Назад» или Esc.
- **«Выход»** — завершает приложение.
- Клавиатура: стрелки/Tab переводят фокус, Enter нажимает кнопку, Esc закрывает оверлеи. Музыка меню — трек `menu`.
- Под кнопками строка статуса: «Сохранений пока нет…» или «Сохранённый профиль: уровень N · записей Архива: X / 3».

## Аудио

Структура (подробная таблица — в `assets/audio/README.md`):

```text
assets/audio/
  music/  menu_theme.wav (24 с)  base_ambient.wav (24 с)  dungeon_tense.wav (16 с)  boss_epic.wav (16 с)
  sfx/    attack_swing  enemy_hit  dodge  player_hurt  chest_open  loot_pickup  ability_activate  ui_click
```

- Все WAV — 16 бит, моно, 22050 Гц. Музыка — математически бесшовные циклы (частоты квантованы на длину цикла, события зациклены); `AudioManager` при загрузке включает `LOOP_FORWARD` на весь файл. Перегенерация: `python tools\generate_audio_assets.py`, затем `godot --headless --path . --import`.
- **Автозагрузка `AudioManager`** (`scripts/audio/audio_manager.gd`, `PROCESS_MODE_ALWAYS`):
  - шины `Music` и `SFX` создаются при старте и отправляются в `Master`;
  - `play_bgm(track_name, fade_time = 0.9, force_restart = false)` — кроссфейд между двумя `AudioStreamPlayer` (`volume_db` −60 дБ ↔ 0 дБ, `TRANS_SINE`); ключи `menu`, `base`, `dungeon`, `boss` (плюс псевдонимы `menu_theme`, `base_ambient`, `hub`, `dungeon_tense`, `boss_epic`); повторный вызов того же трека — no-op; `stop_bgm(fade_time = 0.5)` — плавная остановка;
  - `play_sfx(sfx_name)` — пул из 10 иголок на шине `SFX`, счётчики `get_sfx_count()`, `get_last_sfx()`, `get_sfx_play_count()`;
  - `apply_settings()`, `set_bus_volume(bus, linear)`, `get_bus_volume(bus)`; подписка на `SaveManager.settings_changed` применяет громкости мгновенно;
  - сигналы `bgm_changed(track)`, `bgm_stopped`, `sfx_played(name)`, `volume_changed(bus, linear)`; неизвестные имена и отсутствующие файлы не роняют игру, а один раз печатаются в консоль.
- **Музыка по зонам:** меню → `menu`; база (`BaseHub._ready`) → `base`; подземелье (`DungeonManager`) → `dungeon`; комната босса, пока Хранитель Руин жив → `boss`; уход из комнаты босса или смерть босса → обратно `dungeon`; выход на базу → `base`.
- **SFX по событиям:** начало атаки — `attack_swing`; попадание по врагу (ближний бой и способности) — `enemy_hit`; уклонение — `dodge`; полученный урон — `player_hurt`; успешная активация способности — `ability_activate`; открытие сундука — `chest_open`; подбор лута (в т.ч. частичный) — `loot_pickup`; кнопки меню/настроек — `ui_click`.
- Консоль: `[AUDIO] Музыка: «dungeon» (dungeon_tense.wav).`, `[AUDIO] Музыка остановлена.`

## Архив и сюжетные записи

Записи — ресурсы `LoreEntry` в `resources/lore/entries/`, каталог — `ArchiveEntries`:

| id | Заголовок | Категория | Когда открывается |
|---|---|---|---|
| `entry_01_the_rift` | Запись 01: Раскол | Хроника Раскола | Сразу (стартовая запись любого профиля). |
| `entry_02_the_core` | Запись 02: RE:CORE | Технический журнал | При первом входе в подземелье (`enter_dungeon`). |
| `entry_03_ruins` | Запись 03: Забытые руины | Полевые заметки | После победы над Хранителем Руин (`defeat_boss`). |

- Запись 01 описывает катастрофу Раскола и появление Руин; запись 02 — находку устройства RE:CORE, его модули и комбинации; запись 03 — первый биом, его обитателей, Хранителя Руин и намёк на следующие ярусы.
- **Хранение:** `SaveManager.unlocked_lore` (`Array[String]`) пишется в `savegame.json` ключом `unlocked_lore`. `unlock_lore(id)` открывает запись один раз, печатает `[LORE] Открыта запись Архива: «…».`, испускает `lore_unlocked` и вызывает автосохранение (`lore_unlocked`). При загрузке неизвестные id отбрасываются, дубликаты убираются, стартовая запись добавляется всегда; старые сохранения без `unlocked_lore` открываются со стартовой записью.
- **Интерфейс (`ArchiveUI`)** открывается по **E** у станции «Архив» на базе: слева — кнопки только открытых записей, справа — категория, заголовок, прокручиваемый текст и блок «Закрыто записей: N» с подсказками, как открыть остальные; сверху счётчик «Открыто: N / 3». Закрытие — кнопка «Закрыть», Esc или E (повторное нажатие E не открывает станцию заново). Открытие Архива ставит игру на паузу и закрывает другие модальные меню; открытие другого меню закрывает Архив.
- «Новая игра» сбрасывает Архив к записи 01; «Продолжить» восстанавливает открытые записи.

## Автотесты этапа 8

```powershell
$godot = ".tools\godot-4.8\Godot_v4.8-stable_win64_console.exe"
& $godot --headless --path . --import
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage8_test.gd   # 312 проверок
# регрессия (все проходят):
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage7_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage7_input_check.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/dungeon_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/stage6_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/inventory_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/core_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/combat_test.gd
& $godot --headless --path . --fixed-fps 60 --script res://tests/smoke_test.gd
# скриншоты (оконный режим): 28_main_menu, 29_main_menu_settings, 30_archive_ui, 31_archive_locked
& $godot --path . --fixed-fps 60 --script res://tests/capture_stage8.gd
```

`stage8_test.gd` не трогает реальный `savegame.json` (работает через `user://stage8_test_save.json`). Он проверяет: конфигурацию проекта и наличие файлов; загрузку всех 4 треков и 8 SFX, шины и маршрутизацию, переключение и кроссфейд BGM, `LOOP_FORWARD`, пул SFX, счётчики, сигналы, обработку неизвестных имён; соответствие громкостей шинам и mute при 0; каталог лора; сохранение/загрузку `unlocked_lore`, фильтрацию мусора, старые сохранения, `start_new_game()`; кнопки меню, ползунки настроек, подтверждение новой игры, «Продолжить»; `ArchiveUI` (список, чтение, подсказки, пауза, закрытие другими меню); цикл база → подземелье → комната босса → победа → портал с музыкой `base`/`dungeon`/`boss` и автосохранением записей 02 и 03; все SFX-хуки; «перезапуск» через меню с восстановлением уровня, инвентаря, Архива и громкости.

## Ручной чек-лист этапа 8

1. Запустить проект (F5) — открывается главное меню с анимированным фоном, логотипом RE:CORE и музыкой `menu`. Если сохранения нет, «Продолжить» неактивна и написано «Сохранений пока нет…».
2. «Настройки» → поднять/опустить ползунки: музыка/звуки меняются сразу, проценты рядом обновляются; при 0% музыка затихает. «Назад» или Esc закрывает панель.
3. «Новая игра» — переход на базу, в консоли `[AUDIO] Музыка: «base» …`, играет спокойный эмбиент. В `savegame.json` есть `unlocked_lore: ["entry_01_the_rift"]`.
4. Терминал (E) → «Начать экспедицию» — музыка плавно сменяется на `dungeon`; в консоли `[LORE] Открыта запись Архива: «Запись 02: RE:CORE».` и автосохранение. Удар по врагу/враг по игроку/уклонение/Q — соответствующие звуки без ошибок в консоли.
5. Дойти до комнаты босса (большая комната с Хранителем) — музыка переключается на `boss`; выйти в коридор — снова `dungeon`. Убить Хранителя — `[LORE] Открыта запись Архива: «Запись 03: Забытые руины».`, музыка возвращается к `dungeon`. Сундук — звук открытия, подбор предметов — звук лута.
6. Выйти через портал на базу — музыка `base`. Подойти к станции «Архив» (E) — открывается «АРХИВ РУИН»: слева три записи, справа текст; переключить на «Запись 03: Забытые руины», прокрутить, закрыть (Esc / E / «Закрыть»).
7. Убить босса, не выходя из подземелья, и перезапустить игру (или выйти в меню): «Продолжить» активна, строка профиля показывает уровень и «записей Архива: 3 / 3»; после «Продолжить» все три записи на месте, громкость музыки сохранилась.
8. Вернуться в меню, «Новая игра» при существующем сохранении → появляется подтверждение; «Отмена» сохраняет прогресс, «Начать заново» сбрасывает его (в Архиве снова только запись 01).
9. В консоли нет ошибок при переключении музыки, воспроизведении SFX, открытии Архива и сохранении/загрузке.

# Этап 9 — финальная полировка Vertical Slice

## Исправление сохранений

- `SaveManager` перед записью проверяет и при необходимости создаёт папку сохранения (`DirAccess.make_dir_recursive_absolute`), поэтому отсутствие `user://` больше не приводит к ошибке `savegame.json.tmp`.
- Если запись в `user://` всё равно не удалась (права, заблокированный путь), сохранение автоматически уходит в резервную папку: `res://saves/savegame.json` в редакторе и `<папка exe>/saves/savegame.json` в собранной игре. В консоль печатается предупреждение `[SAVE] ...`, игра продолжает работать.
- Запись идёт через `.tmp` с обратным чтением и проверкой размера; `.tmp` удаляется и при успехе, и при любой ошибке. Резервная копия `.bak` создаётся в той же папке, что и основной файл.
- `has_save()`, `load_game()`, `delete_save()` учитывают обе папки; при загрузке выбирается самый свежий корректный файл. Для тестов доступен флаг `fallback_enabled`.

## Полировка

- `scripts/core/scene_transition.gd` (autoload `SceneTransition`): плавное затемнение 0.35 с, надпись «ЗАГРУЗКА...», смена сцены и плавное появление 0.35 с. Используется в переходах Меню → База, База → Подземелье и Подземелье → База (портал/смерть). Во время затемнения музыка плавно затухает (`AudioManager.fade_out_bgm`), новая сцена включает трек с fade-in.
- `AudioManager`: методы `fade_out_bgm()` / `fade_in_bgm()`; громкость SFX по умолчанию 0.70 против музыки 0.80 (`SaveManager.DEFAULT_SETTINGS`).
- `PlayerController`: тряска камеры 3.5 px / 0.2 с при уроне и до 4 px при сильных атаках босса (удар по площади, рывок, веер, рёв второй фазы); быстрое квадратичное затухание, отключается настройкой `screen_shake`. Мигание при уроне контрастнее (непрозрачный красный ↔ альфа 0.15). Во время i-frames (рывок + хвост) вокруг игрока мигает бирюзовое кольцо `IFrameShield`.
- `scripts/ui/cursor_manager.gd` (autoload `CursorManager`) + `assets/ui/cursor_arrow.png`, `cursor_point.png`, `cursor_cross.png`, `cursor_ibeam.png`: неоновый прицел вместо системного курсора в меню и в игре; текстуры генерируются `tools/generate_ui_assets.py`.
- `export_presets.cfg`: пресет «Windows Desktop» (x86_64, `build/windows/RE_CORE.exe`, встроенный .pck, иконка `assets/ui/icon.ico`, все ресурсы кроме тестов/инструментов). Иконка приложения также задана в `project.godot` (`assets/ui/icon.svg`), версия проекта 0.9.0.

## Сборка .exe

1. Установить шаблоны экспорта Godot 4.8: «Редактор → Управление шаблонами экспорта» (нужен файл `windows_release_x86_64.exe` в `%APPDATA%\Godot\export_templates\4.8.stable\`).
2. В редакторе: «Проект → Экспорт → Windows Desktop → Экспорт проекта» в `build/windows/RE_CORE.exe`.
   Либо из консоли: `godot --headless --path . --export-release "Windows Desktop" build/windows/RE_CORE.exe`.
3. Готовый `RE_CORE.exe` можно копировать целиком (PCK встроен). Папка `saves/` рядом с exe создаётся автоматически, если `%APPDATA%` недоступен.

Проверка: `godot --headless --path . --fixed-fps 60 --script res://tests/stage9_test.gd` — 69 проверок (сохранения, fallback, `.tmp`, переходы, звук, тряска, i-frames, курсор, пресет экспорта).
