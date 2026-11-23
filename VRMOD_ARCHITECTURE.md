# Архитектура VRMod2

Дата: 24 октября 2026 года.
Статус: проект архитектуры для поэтапной реализации; не описание уже существующего кода.

Основание: [анализ репозиториев](VRMOD_REPOSITORY_ANALYSIS.md), `AGENTS.md`, `CODING_STYLE.txt`.

## 1. Цели и границы

Строим модульный монолит для Garry’s Mod: один аддон, явная сборка подсистем, небольшие контракты и обычные Lua-таблицы/функции. Не строим универсальный framework для аддонов.

Приоритеты в порядке важности:

1. Безопасность серверных действий и сохранение правил gamemode.
2. Надёжные запуск, остановка, восстановление и владение ресурсами.
3. Предсказуемые tracking, input и stereo rendering.
4. Понятная навигация по коду и локальность изменений.
5. Совместимость с нужными SWEP, транспортом и интерфейсами.
6. Дополнительные VR-возможности и измеренные оптимизации.

Базовый VRMod2 не должен требовать DarkRP, NxRP, ARC9 или определённый транспорт. Их интеграции подключаются адаптерами. Native VR backend необходим только клиенту, запускающему VR; обычные клиенты и dedicated server должны загружать свою часть без DLL и SteamVR.

На первом этапе поддерживаем один проверенный OpenVR backend. OpenXR, второй renderer и универсальную систему физических перезарядок не закладываем как уже реализованные возможности.

## 2. Принципы без переусложнения

| Принцип | Применение | Чего не делаем |
| --- | --- | --- |
| SRP | Файл/подсистема имеет одну причину изменения: session, input, codec, pickup | Не создаём класс под каждую функцию |
| OCP | Новая оружейная/транспортная база добавляется адаптером | Не строим plugin framework ради одной реализации |
| LSP | Backend/adapter соблюдает документированные результаты и ошибки | Не выдаём неподдерживаемую возможность за успешный no-op |
| ISP | Tracking, display, haptics и настройки имеют небольшие контракты | Не передаём всем общий service context с доступом ко всему |
| DIP | Высокоуровневая логика получает нужные зависимости при создании | Не ищем сервисы через глобальный locator |
| KISS/YAGNI | Прямые вызовы и явный порядок загрузки | Нет автосканирования модулей, DI container, ECS или внутреннего event bus |
| Composition | Обычные таблицы и функции, адаптеры вместо наследования | Нет цепочек базовых классов и универсальных metatable-моделей |

Конкретные паттерны: composition root, adapter, facade, небольшие state machines и scoped cleanup. Strategy применяется там, где уже есть реальный выбор: направление движения или активный vehicle adapter. Repository pattern для простого JSON-файла не нужен.

SOLID описывает границы ответственности, а не требование писать объектно-ориентированный Lua. Если простая функция решает задачу яснее объекта, используем функцию.

## 3. Направление зависимостей

```text
public API / команды / GMod callbacks
                  |
                  v
           orchestration session
                  |
                  v
      tracking / input / locomotion
      avatar / weapons / interactions
                  |
                  v
       узкие внешние адаптеры
     native / net / storage / gamemode
```

Математика, schema и state transitions по возможности не зависят от hooks, net, VGUI или SteamVR. Engine glue может напрямую использовать GMod API: оборачивать каждую engine-функцию ради абстракции не нужно.

Правила:

- Backend не знает о VGUI, DarkRP, pickup и SWEP.
- Renderer потребляет подготовленное состояние, не меняет деньги, ammo или разрешения.
- UI вызывает команды подсистем, но не изменяет их внутренние таблицы.
- Codec сериализует данные, но не принимает решения о правах.
- Transport ограничивает и доставляет сообщения; gameplay service авторизует действие.
- NxRP adapter знает о core API; core не знает о NxRP adapter.
- Циклические зависимости запрещены. Общую обязанность переносим к её владельцу, не в очередной `utils.lua`.

## 4. Дерево файлов

Целевой ориентир, не список файлов, которые нужно немедленно создать. Пустые каталоги и заглушки заранее не заводим. Разделяем файл, когда в нём действительно появляются разные обязанности или самостоятельный контракт.

```text
vrmod2/
|-- AGENTS.md
|-- CODING_STYLE.txt
|-- VRMOD_REPOSITORY_ANALYSIS.md
|-- VRMOD_ARCHITECTURE.md
|-- addon.json                         # перед поставкой
|-- LICENSE                            # после выбора условий своего кода
|-- THIRD_PARTY_NOTICES.md              # при первом переносе чужого кода
|-- lua/
|   |-- autorun/
|   |   `-- vrmod2_init.lua             # единственная точка входа
|   `-- vrmod2/
|       |-- sh_manifest.lua            # явные пути, realms, порядок
|       |-- sh_bootstrap.lua           # include и сборка зависимостей
|       |-- sh_api.lua                 # стабильный публичный facade
|       |-- core/
|       |   |-- sh_version.lua         # отдельные версии контрактов
|       |   |-- sh_config.lua          # определения и проверка настроек
|       |   |-- sh_scope.lua           # только учёт cleanup
|       |   |-- cl_session.lua         # локальная VR-сессия
|       |   `-- sv_sessions.lua        # серверное присутствие игроков
|       |-- backend/
|       |   `-- cl_openvr.lua           # загрузка DLL и нормализация API
|       |-- tracking/
|       |   |-- sh_pose.lua            # значения, validity, преобразования
|       |   |-- cl_tracking.lua
|       |   `-- cl_origin.lua          # единственный владелец playspace
|       |-- input/
|       |   |-- cl_actions.lua          # logical actions и release
|       |   `-- cl_bindings.lua         # manifest, mappings, миграции
|       |-- locomotion/
|       |   |-- cl_locomotion.lua       # один контроллер CreateMove
|       |   `-- sv_teleport.lua         # проверяемый server request
|       |-- network/
|       |   |-- sh_protocol.lua         # schema и codec
|       |   |-- cl_replication.lua      # interpolation / resync
|       |   `-- sv_replication.lua      # validation / interest / relay
|       |-- render/
|       |   `-- cl_renderer.lua         # единый владелец stereo pipeline
|       |-- avatar/
|       |   |-- cl_avatar.lua           # модели и bone callbacks
|       |   `-- cl_ik.lua               # solver; FBT выделяется по мере переноса
|       |-- weapons/
|       |   |-- cl_weapons.lua          # один visual weapon pose solver
|       |   `-- sh_profiles.lua         # проверяемые данные, не executable config
|       |-- interaction/
|       |   |-- cl_interaction.lua      # выбор цели / presentation
|       |   |-- sv_pickup.lua           # владение и physics lifecycle
|       |   `-- sv_doors.lua
|       |-- ui/
|       |   |-- cl_menu.lua             # cursor/focus и world-space panels
|       |   `-- cl_settings.lua
|       |-- storage/
|       |   `-- cl_profiles.lua         # schema, миграция, backup
|       |-- integrations/
|       |   |-- sv_nxrp.lua             # права и правила gamemode
|       |   |-- cl_arc9.lua             # только при реальной необходимости
|       |   `-- sh_glide.lua
|       |-- compat/
|       |   `-- sh_legacy_api.lua       # только подтверждённые consumers
|       `-- diagnostics/
|           `-- sh_status.lua          # статус, ошибки, bounded counters
|-- tests/
|   |-- unit/                          # standalone lua52
|   |-- fixtures/
|   `-- engine/                        # явно запускаемые live scenarios
|-- content/                           # shader sources/build scripts при необходимости
|-- materials/                         # runtime assets
|-- models/
`-- native/                            # только если native source переносится сюда
```

Имена: ASCII, lowercase/snake_case для путей, `cl_`/`sv_`/`sh_` для realm. Локальные Lua-имена lowerCamelCase согласно стилю проекта. `sh_` означает осознанную загрузку в обоих realms, не разрешение смешивать клиентские и серверные обязанности.

Native module допустимо оставить отдельным репозиторием. В таком случае фиксируем совместимый source SHA, build instructions и hashes релиза, а не копируем случайную DLL в дерево.

## 5. Загрузчик и сборка

Один autorun, один явный manifest. Не используем порядок `file.Find`, числовые папки или приоритет, закодированный символами `!` в имени.

Manifest содержит упорядоченный список путей и realms. Bootstrap проверяет дубли/неизвестные realms; сервер делает `AddCSLuaFile` для shared/client файлов и включает только shared/server. Клиент включает shared/client. Manifest и bootstrap также явно доставляются клиенту.

Файл подсистемы возвращает таблицу функций или factory. На include не запускает VR, не создаёт модели/RT и не активирует gameplay. Engine registrations выполняются явным initialize после сборки; долгоживущие net receivers принадлежат уровню аддона, session hooks принадлежат сессии.

Composition root явно передаёт необходимые зависимости, например `createTracking(backend, origin)`, а не общую таблицу со всеми сервисами. Создание объектов только там, где есть состояние/владение; stateless functions не нуждаются в factory.

Порядок: definitions → backend/services construction → wiring → realm initialization → public API ready. Поздние зависимости обнаруживаются через подходящие engine events/явное подключение, а не единственную проверку global во время include.

Ошибка обязательной подсистемы останавливает и откатывает её initialization. Необязательная интеграция может остаться unavailable с понятной причиной; нельзя продолжать с наполовину работающим обязательным core.

Произвольный hot reload не обещаем. Разработка: явный stop/dispose старого instance, затем контролируемый reload либо перезагрузка карты. AutoRefresh не должен молча создавать второй runtime; повторный bootstrap обязан обнаружить предыдущий instance и корректно завершить его или потребовать restart.

## 6. Владение состоянием

| Состояние | Единственный владелец |
| --- | --- |
| Native handles, native capability mapping | Backend |
| Local start/stop, поколение сессии | Client session |
| Raw tracking и свежесть устройств | Tracking |
| Playspace origin и recenter | Origin controller |
| Logical buttons и release ledger | Input |
| Stereo RT и render passes | Renderer |
| Visual hand/weapon transforms | Weapon solver |
| Avatar models и bone callbacks | Avatar |
| Server VR membership и session identifiers | Server sessions |
| Проверенные gameplay poses | Server replication |
| Held entities и физическое владение | Server pickup |
| Cursor/focus и захват UI-ввода | UI coordinator |

Не создаём новый общий mutable `g_VR`. Снаружи экспортируется facade `vrmod`; внутренних services в нём нет. Если реальный сторонний consumer требует старые `g_VR` поля, добавляем ограниченный compatibility layer с конкретными тестами, не дублирующий источник состояния.

## 7. Жизненный цикл

Три разных уровня, не одна общая пара Start/Exit:

1. Addon runtime: realm services и долговременные регистрации.
2. Local VR session: HMD, input, render и локальные ресурсы.
3. Remote/server presence: отдельное состояние каждого сетевого игрока.

Состояния локальной сессии: `stopped → starting → running → stopping → stopped`. Ошибка запуска означает rollback и возврат в `stopped` с сохранением `lastError`, а не отдельное полуживое состояние. Повторный start возвращает понятный результат; повторный stop безопасен.

Шаги запуска регистрируют cleanup сразу после успешного получения ресурса. Откат и stop выполняют cleanup в обратном порядке, продолжают его после ошибки одного обработчика и записывают ошибки. Частично упавшая операция сама очищает ресурсы, которые не успела передать scope.

`scope` хранит cleanup callbacks и не превращается в универсальный resource framework. Он не умеет освобождать то, для чего engine не предоставляет release API. RT/materials именуем и переиспользуем с ограничением числа конфигураций; не генерируем бесконечно новые имена через `SysTime`.

Каждый timer/async callback связан с поколением сессии. Callback старого запуска ничего не делает после stop/restart. Timer имена включают owner; cleanup удаляет только собственные hooks, callbacks и модели.

До выхода освобождаем input actions, held interactions и cursor focus. Локальная очистка не ждёт net acknowledgement. Выход удалённого игрока не вызывает локальный stop.

Запрос серверного membership асинхронный: локальный renderer не блокируется ожиданием ответа, но gameplay requests запрещены до server acknowledgement. При отказе multiplayer VR выполняется локальный stop с причиной. Offline/single-player не считается обходом серверной авторизации: там также существует server realm.

## 8. Backend и ошибки

Минимальный backend contract: probe/capabilities, initialize/shutdown, display info, pose/action sampling, texture registration/submission и haptics. Конкретные имена уточняются при реализации; это один небольшой adapter, не набор абстрактных классов.

Backend нормализует различия native return values и Lua errors. Публичные операции возвращают `ok, valueOrError`, где error содержит стабильный `code` и диагностический контекст. Не смешиваем `nil`, `false`, строку и thrown error для одного ожидаемого отказа. Programmer errors не маскируем как успешную работу.

Capability negotiation отдельно от version number: проверяем известный контракт/экспорты и явно объявленные возможности. Не принимаем неизвестный модуль только потому, что номер больше; не считаем optional wrappers реализацией native feature.

Lua `pcall/xpcall` не защищает от native crash или бесконечного native wait. Для этого нужны исправления C++, timeouts там, где они возможны, и engine testing.

## 9. Tracking и кадр

Различаем четыре представления: raw runtime pose, world tracking pose, visual pose после IK/weapon adjustment, серверно принятая gameplay pose. Одно не перезаписывает другое.

В контракте pose указываем coordinate space, units, sample sequence/time и validity. Native meters переводятся в Source units в одной точке. Сервер не доверяет клиентскому времени как authoritative clock.

Пропавшее устройство становится invalid, а не сохраняет бессрочно последнюю рабочую позу. Короткое visual удержание возможно отдельно и никогда не продлевает gameplay eligibility. FBT доступен по свежести всех необходимых устройств, а не по наличию ключей в таблице.

Один координатор frame pipeline определяет последовательность tracking → logical input → transforms → visual state → stereo rendering. `CreateMove` работает со своим engine cadence и читает согласованный актуальный sample; не предполагаем совпадения render frames и simulation ticks.

Порядок native wait/submit/render фиксируем по проверенному backend contract и измерениям. Не меняем его ради красивой схемы: от него зависят latency и синхронизация GPU.

Оба глаза используют согласованное состояние кадра; IK и прочие тяжёлые расчёты не повторяются без необходимости. Заимствованные native таблицы документируем как borrowed и копируем только на границах, где нужен snapshot; deep copy каждого кадра не делаем.

## 10. Ввод и интерфейсы

Поток: physical/runtime actions → mapping → logical actions → context arbitration → gameplay/commands. Меню, locomotion и оружие не читают каждый свой несогласованный raw input.

Несколько кнопок для одного action агрегируются; отпускание одной не снимает другую удерживаемую. Release проходит даже после смены focus/context. Stop, смена схемы, отключение устройства и ошибка выполняют release-all.

Отделяем удерживаемое состояние от edge events. Потребитель знает, читает ли snapshot либо consuming event. Это предотвращает повторный use/teleport при разном числе render frames и ticks.

Cursor/focus имеет одного владельца и явные состояния world/menu/text input. Режим ввода не должен позволять непреднамеренный выстрел сквозь меню. Native/OS keyboard injection не входит в обязательный core.

UI показывает состояние и отправляет валидируемые команды. Для NxRP визуальный слой следует `ui-ux` skill; core UI не получает неявную обязательную зависимость на Nx controls.

## 11. Сеть и серверная безопасность

Отдельные версии: addon release, public API, wire protocol, storage schema и native contract. Изменение одного номера не подменяет проверку остальных.

Handshake согласует protocol/features, после чего сервер выдаёт session identifier. Новая сессия инвалидирует пакеты старой. Идентификатор не является секретом или доказательством наличия шлема. Несовместимость отклоняется до gameplay с понятной причиной.

Pose stream: unreliable, bounded payload и frequency. Начало/конец сессии, authoritative transitions и snapshots: reliable по необходимости. Sequence имеет определённые wraparound rules; поздние/повторные пакеты не откатывают состояние.

На каждом входе проверяем:

- Фактического отправителя, membership и разрешённое состояние сессии.
- Длину/schema, finite numbers, допустимые enums и ranges.
- Частоту, общий бюджет и свежесть; malformed payload не должен приводить к unbounded allocation.
- Положение головы/рук относительно authoritative тела, допустимую скорость и reach.
- Жизнь игрока, оружие, транспорт, ownership, CPPI и gamemode permissions согласно действию.
- Серверные trace/hull и препятствия там, где это требуется механикой.

Клиент отправляет намерение и ограниченные данные наблюдения, не окончательные damage, ammo, price, arbitrary classname или произвольную разрешённую позицию. Pose validation ограничивает злоупотребления, но не доказывает физическую подлинность движений пользователя.

Pickup проверяет начальный хват, ongoing movement и drop. Телепорт проверяет destination hull, поверхность, маршрут/дальность и разрешения. Muzzle не может легализовать выстрел сквозь стену одним клиентским `IsInWorld`.

Relay поз использует interest management; появление получателя в интересе сопровождается baseline/snapshot, уход очищает устаревшую visual state. Resync ограничен по частоте. Invalid entity при первоначальном join не приводит к окончательной потере presence: восстановление выполняется по session state, не по предположению о порядке spawn.

Проверки для gameplay fail closed. Rate limiting и VR membership не заменяют авторизацию. Net registrations namespaced, например `vrmod2_*`; `net.Receive` не регистрируется заново на каждый local start.

## 12. Render, avatar, оружие

Один владелец stereo pipeline и понятные extension points до/после конкретного pass. Порядок core stages задают прямые вызовы, не предполагаемый порядок исполнения hook IDs.

Render code восстанавливает изменённые состояния и закрывает begun scopes при Lua-ошибке; понятная политика ошибок не должна оставлять игру с испорченным blend/depth/stencil. Recovery не обещает восстановить произвольный state, сломанный чужим native-кодом.

Avatar хранит ID собственных bone callbacks и снимает только их. Смена модели инвалидирует измерения и caches. FBT является режимом одного avatar coordinator, а не вторым независимым владельцем тех же костей.

Weapon solver один: model/profile → one/two-hand pose → visual muzzle. Интеграции подают параметры и ограничения, но не устанавливают конкурирующие prerender hooks. Cache key учитывает модель и значимые изменения attachments/configuration, не только classname.

Convar overrides используются только при доказанной необходимости, запоминают исходное значение и корректно восстанавливают собственное изменение. Если пользователь/другая система уже изменила значение, нельзя слепо перезаписывать его старым snapshot. Конфликты фиксируются диагностикой, а не постоянной борьбой на каждом кадре.

## 13. Настройки и persistence

Разделяем client preference, server policy, calibration/profile data и bindings. Клиентская настройка не расширяет серверный pickup reach или damage.

Каждое сохранение имеет schema version, defaults и валидацию диапазонов. Незнакомая более новая schema не перезаписывается старым кодом. Перед миграцией сохраняется backup; ошибка записи не уничтожает последнюю рабочую конфигурацию. Не объявляем `file.Rename` атомарной операцией без проверки поведения engine/filesystem.

Generated bindings и пользовательские изменения имеют разные владельцы. Миграции идемпотентны, добавляют недостающие mappings и не переписывают всё по умолчанию; destructive reset только явный. Конфигурация JSON не исполняет Lua.

## 14. API и интеграции

`vrmod` является небольшим facade: start/stop/status, capabilities, документированные pose getters и registration нужных extension points. Public API различает local session и remote presence, raw/visual/gameplay poses и realms.

Для нового API используем однозначные namespaced события, например `VRMod2_LocalStarted` и `VRMod2_PlayerJoined`. Старые `VRMod_Start/Exit` при необходимости обслуживает legacy adapter с прежней семантикой. Compatibility добавляем под подтверждённого consumer, не копируем все globals и detours исторических форков.

Внутреннее обязательное выполнение делается прямыми вызовами. Hooks предназначены для внешних уведомлений и явно описанных veto points. Для veto документируем, что именно означает `nil/false/true`; безопасность не зависит от порядка чужих hooks.

Интеграция имеет detect/attach/detach, определённый supported API и cleanup. Недоступный optional addon не ломает core. На vehicle session активен один подходящий adapter, не несколько одновременно. Проверки прав NxRP выполняются серверным адаптером через существующие gamemode mechanisms.

Общие project utilities используем после чтения реализации и проверки load order. Не делаем `misc_addons` скрытой обязательной зависимостью переносимого core. Если конкретная интеграция требует эти helpers, зависимость объявляется явно; не дублируем библиотеку и не включаем postinit вручную.

## 15. Сопровождение и диагностика

Человек должен определить владельца проблемы по пути файла и status output, не восстанавливая архитектуру из десятка hooks.

- Документируем контракт на границе: realm, ownership, units, expected errors, lifecycle.
- Комментарии объясняют причину/ограничение, не пересказывают Lua.
- Нет `misc`, `helpers2`, `fix_final`, числовых каталогов и функций с десятком boolean flags.
- Новый abstraction/helper появляется при реальном повторении либо ясной отдельной ответственности.
- Не выставляем формальный лимит строк; разделяем смешанные обязанности, не цельную функцию ради метрики.
- Заимствование фиксирует donor path, revision, license и намеренные изменения в notices/истории изменения.
- Архитектурные решения и ограничения обновляем в этом документе вместе с реализацией, без дублирующих книг документации.

Диагностика: команда статуса с local/session/native/protocol state, последней ошибкой и недоступными интеграциями; bounded counters для rejected packets и frame timing. Логи rate-limited, без бесконечного spam по кадрам и без записи личных данных по умолчанию. Нет глобальных detours `hook.Call`, `net` и `debug.sethook` в production.

## 16. Проверки и критерии готовности

Standalone tests в `tests/unit/` запускаются через `lua52` из корня; engine scenarios отдельно в `tests/engine/`. Engine-only GLua syntax не выдаём за проверенную стандартным Lua. Моки не доказывают rendering, native interop, physics или звук.

Обязательные наборы:

- Loader: realms, порядок, отсутствие DLL на server/non-VR client, повторный bootstrap.
- Session: повторный start/stop, ошибка на каждом шаге запуска, cleanup error, stale timer, remote exit.
- Input: несколько источников action, focus change, driving change, release-all, разный render/tick cadence.
- Tracking: coordinate transforms, stale poses, потеря устройства, FBT recovery.
- Protocol: schema/version mismatch, finite checks, лимиты, replay/sequence wrap, reconnect и resync.
- Gameplay: запрет без прав, стены/reach, pickup ownership и cleanup, teleport hull, invalid weapon/muzzle.
- Storage: старые/новые/повреждённые schemas, failed write, повторная миграция, сохранение custom bindings.
- Lifecycle в игре: смерть, respawn, смена модели, транспорт, disconnect, full update.
- Native: build/ABI smoke test, повторы init/shutdown, ошибки sharing, tracking loss и bounded waits.
- Performance: frame time, allocation и сетевой fan-out под заданной нагрузкой, а не только средний FPS.

Для каждой функции до реализации фиксируем acceptance criteria. Изменение готово, когда есть реализация, соответствующие проверки, обновлённый контракт при его изменении и честное перечисление непроверенного. Live проверки проводят в контролируемой среде, не на публичном сервере.

## 17. Этапы внедрения

Каждый завершённый milestone фиксируется отдельным Git-коммитом после соответствующих проверок, до перехода к следующему milestone. Коммит содержит только относящиеся к нему изменения; известные ограничения и непроверенные hardware-сценарии указываются явно. Это постоянное правило проекта по запросу пользователя. Детальная процедура находится в `.kilo/skills/vrmod-development/SKILL.md`; push и переписывание истории этим правилом не разрешаются.

### Этап A. Минимальный каркас

Один entrypoint, manifest/bootstrap, API facade, version/config, scope, session и diagnostics. Без переносов всех исходников Catse и без множества пустых feature-модулей.

Готовность: загрузка server/client без native module, понятный unavailable status, тестируемый fake backend, rollback и повторный start/stop. Fake backend используется только явно в tests/dev, не как скрытый production fallback.

### Этап B. Вертикальный VR-срез

Проверенный OpenVR adapter, validity-aware tracking, origin, минимальный input и stereo renderer. Параллельно исправляется/фиксируется native contract; неизвестные DLL не принимаются вслепую.

Готовность: один полноценный контролируемый VR-сеанс, повторный вход, потеря tracking, корректный выход и возврат настроек. До этого не переносим сложное оружие и физику.

### Этап C. Multiplayer foundation

Handshake, server sessions, bounded pose codec, validation, interpolation, baseline/resync и interest management. Затем avatar с адресным cleanup.

Готовность: обычные и VR-клиенты сосуществуют, устаревшие/некорректные пакеты отклоняются, remote lifecycle не ломает local session, full update восстанавливает presentation.

### Этап D. Базовый gameplay

Один locomotion controller, безопасные двери/pickup, базовые SWEP profiles и NxRP permissions. Teleport включается только после собственной server validation, не копированием старого `SetPos` receiver.

Готовность: проверки ownership, reach, препятствий, transitions и cleanup; gameplay rules не обходятся VR-каналом.

### Этап E. Выбранные расширения

Калибровка/presets, remapping wizard, foregrip, нужные transport/SWEP adapters, UI и FBT. Каждое расширение добавляется отдельным проверяемым срезом.

Physical reload, melee, climbing и физический avatar остаются отдельными задачами с собственным server contract и threat model. Не включаются массово ради feature parity Pescorr.

## 18. Контроль архитектурной сложности

Перед новой подсистемой отвечаем:

1. Какую конкретную проблему она решает сейчас?
2. Кто владеет её состоянием и ресурсами?
3. Кто имеет право вызвать её из какого realm?
4. Что происходит при ошибке, stop, reconnect и повторном вызове?
5. Как проверить её без шлема и что обязательно проверить в игре?
6. Можно ли сделать это проще без потери корректности?

Если для одной функции нужны container, registry, factory hierarchy и собственная шина событий, сначала упрощаем решение. Надёжность обеспечивается явными контрактами, владельцами и проверками, а не количеством архитектурных слоёв.

## 19. Реализация A/B: текущий срез

Добавлены явный manifest/bootstrap, public facade, config/version, scoped cleanup, local session, legacy OpenVR adapter, tracking/origin, минимальные SteamVR bindings/logical input и stereo renderer. Server realm загружает только shared definitions и facade; native module на сервере не нужен.

Первый срез 0.1 был **локальным presentation preview**, без handshake, сетевых поз, avatar IK, locomotion и игровых взаимодействий. Добавление обычного движения в 0.2 описано ниже, в разделе 20; это не означает завершения этапов C/D. Desktop buttons подавляются, VR actions не превращаются в `+attack`/`+use`. Совместимый `vrmod.IsPlayerInVR` для существующего NxRP SprintLimiter возвращает `false` в обоих realms до реализации серверного membership. Локальную активность проверяют через `vrmod.IsActive()`.

### Команды

- `vrmod2_probe`: загрузить/проверить native exports без native Init.
- `vrmod2_start`: запустить локальный preview.
- `vrmod2_stop`: остановить preview; повторный вызов безопасен.
- `vrmod2_recenter`: совместить горизонтальную позицию HMD и направление с игроком.
- `vrmod2_status`: вывести состояние, ошибки, tracking и render counters.
- `F8` либо exit action контроллера: аварийный выход. Контроллерный выход не зависит от фокуса окна.

`vrmod2_scale` и `vrmod2_resolution` применяются на следующий запуск; `vrmod2_nearz`, `vrmod2_mirror`, `vrmod2_markers` управляют текущим отображением. Размер ограничен 2048 на ось одного глаза; viewport использует реальные размеры выделенного RT, которые Source может округлять. Это защитный предел preview, не оптимальный профиль для любого шлема.

### Ограничения native backend

В игре проверен Windows x64 module 21, SHA-256 `38795D7CA9A25ECD34BBBB557ACDBB3CA947B241DBFA6E554CA6B54C8EFA4155`. Он совпадает с приложенным артефактом reference module, но не является доказанно воспроизводимой сборкой текущих исходников version 23. Другие платформы/артефакты live не проверены.

Legacy API требует новую текстуру при каждом init/shutdown и не умеет зарегистрировать уже существующий RT. Поэтому доступны максимум **четыре попытки sharing на время жизни клиентского Lua realm**, включая неудачные. Ledger сохраняется при контролируемом reload аддона; новый realm получает отдельный namespace, чтобы не захватить старый cached RT. Исчерпание бюджета требует перезапуска Garry’s Mod. Unlimited restart с ограниченной памятью требует изменения native API, не Lua-workaround.

Если неизвестно, был ли потреблён texture hook после ошибки sharing, backend помечается restart-required. `Shutdown` не считается доказанным способом отменить такой hook. Native wait/GPU busy-wait не имеют гарантированного timeout; Lua не может исправить зависание внутри DLL. Это остающиеся native-ограничения, а не выполненные гарантии надёжности.

Перед новым `GetPoses` очищается ранее возвращённая внешняя таблица: valid entries заполняются заново, потерянные устройства не сохраняются как старые ключи. Это устраняет stale-table поведение проверенного пути, но не заменяет исправления native error/validity API. При потере HMD изображение очищается, input освобождается; после пяти секунд отсутствия HMD сессия завершается.

### Проверки и обслуживание

Standalone suites запускаются из корня:

```text
lua52 tests/unit/session_test.lua
lua52 tests/unit/actions_test.lua
lua52 tests/unit/pipeline_test.lua
lua52 tests/unit/renderer_test.lua
lua52 tests/unit/runtime_test.lua
```

Live проверены загрузка client/server, отсутствие native load на сервере, старт/stop/restart, HMD и оба контроллера, оба eye passes, recenter и удаление session hooks. Изображение проверено по desktop mirror; это не независимая оценка комфорта/калибровки в шлеме. Краткая потеря поз проверена инъекцией пустых samples на границе backend и восстановлением, не физическим отключением устройств.

Disposed facade отклоняет mutating calls, native session имеет единственного владельца, неудачный Shutdown сохраняет ownership до перезапуска процесса. Перезапуск/выгрузка внутри активного render callback запрещены; Stop может инвалидировать сессию, но текущий RT stack сначала корректно разматывается. В игре дополнительно проверены отказ старому facade при работающем новом runtime и отказ dispose из уведомления перехода сессии без потери cleanup.

После сообщения пользователя о мерцании исправлен пропущенный `return true` из внешнего RenderScene: renderer теперь владеет сценой и рисует desktop mirror сам, без третьего обычного world pass. Для глаз явно отключены engine postprocess/bloomtone. На время preview применяется `gmod_mcore_test=0`, как в оригинале Catse; renderer ждёт фактического применения команды, а cleanup восстанавливает исходное значение и учитывает ещё не выполненную очередь. Это исправления конкретных отличий pipeline; устранение субъективного мерцания в шлеме не доказывается standalone tests или одним mirror screenshot.

После сбоя SteamVR при screenshot обнаружены выходящие за `[0,1]` submission UVs и последующее падение compositor на создании текстуры. Асимметрия перенесена в `RenderView.offcenter`, а UV теперь соответствуют ровно двум половинам atlas; backend дополнительно отвергает небезопасные bounds. Оптическая эквивалентность проверяется математически и отдельной offscreen engine fixture `tests/engine/projection_probe.lua`, без запуска VR. Повторная успешная SteamVR screenshot после восстановления runtime этим не подтверждается.

Для текущего listen-server development есть явная fixture `tests/engine/load_from_disk.lua`. Она компилирует локальные Lua-файлы в scoped environment, не заменяя глобальный `include`. Это обход подтверждённого dev-cache поведения mounted GMA: `file.Read` уже видит новый файл, а обычный `include` ещё исполняет старый chunk. Fixture не входит в autorun и не поставляется как production loader. Проверенная процедура и native pitfalls описываются в `.kilo/skills/vrmod-development/SKILL.md`.

## 20. Milestone: базовый locomotion 0.2

По запросу пользователя добавлен отдельный вертикальный срез обычного движения до реализации собственного pose networking. Используются стандартные CUserCmd: сервер и gamemode по-прежнему определяют скорость, ускорение, коллизии и возможность прыжка. Нет `SetPos`, принудительной velocity, client-side noclip или предоставления VR membership.

- Левый stick: аналоговое smooth movement относительно горизонтального направления HMD. Величина диагонального ввода ограничена единицей.
- Правый stick X: smooth turning, положительный X поворачивает вправо. Скорость задаёт `vrmod2_turn_rate`, по умолчанию 90 градусов/сек.
- Deadzone задаёт `vrmod2_deadzone`, по умолчанию .15; ход использует radial deadzone, поворот одномерную.
- Правая A: обычный `IN_JUMP` на Touch/Index/Cosmos. Для Vive/WMR fallback: click правого trackpad.
- Максимальное полное отклонение stick использует минимум `GetWalkSpeed()` и `GetMaxSpeed()` игрока, не меняя серверные настройки.
- Origin вращается вокруг текущего HMD, не вокруг ног; tracking rebase сохраняет исходное время sample. Поворот считается по tick interval, повторный или нулевой command не добавляет его второй раз.
- При потере фокуса, открытом GameUI/cursor, stale HMD, смерти, freeze или неподдерживаемом movetype ввод не двигает игрока. Отсутствие левой руки снимает walk, правой руки turn/jump.
- Поддерживается только обычный `MOVETYPE_WALK`, без transport/noclip adapters. Room-scale body-follow/collision, sprint, teleport, weapons и interaction остаются отдельными задачами.

Контекст проверяется и при sampling, и в CreateMove. Logical input владеет независимыми snapshots осей; никакие borrowed native tables не удерживаются потребителями. Выход освобождает axes/buttons, снимает только собственный CreateMove hook и очищает command deduplication.

Bindings v2 добавляет восьмой action `boolean_jump`. Миграция сохраняет файлы v1 и остальные пользовательские mappings, намеренно назначая выбранный A/click на jump согласно запросу пользователя. Уже существующие валидные v2 не перезаписываются. Некорректная legacy-конфигурация не сбрасывается молча. Новые defaults оставляют joystick shaping deadzone коду locomotion; перенесённые пользовательские deadzones сохраняются.

Дополнительные проверки:

```text
lua52 tests/unit/input_axes_test.lua
lua52 tests/unit/locomotion_test.lua
lua52 tests/unit/locomotion_integration_test.lua
```

Математика и mocked CreateMove не доказывают физическое нажатие A или комфорт плавного поворота в шлеме. Live проверка native manifest/actions, command masks и серверного движения описывается отдельно по фактическому результату.

В live-сессии 24 октября 2026 проверены client/server загрузка 0.2, отсутствие native module на сервере, успешный старт VR, HMD и обе руки, восемь native actions с boolean jump и привязка Touch right A. `vrclient_gmod.txt` подтвердил SetActionManifest на bindings v2. За трёхсекундное окно сервер получил 200 ненулевых команд, максимальный вектор движения около 180 units/sec при walk/max speed 180, перемещение тела около 525 units; attack/use не наблюдались. Jump-команд в этом окне не было: физическое нажатие A и комфорт поворота не считаются этим проверенными. Восемь standalone suites прошли.

## 21. Исправление culling envelope 0.2.1

После сообщения 6 ноября 2026 о различии геометрии между глазами при поворотах головы заменена узкая симметричная база offcenter. Ранее изображение математически соответствовало матрицам шлема, но часть лучей выходила за номинальный `fov/aspect`, используемый отдельными путями visibility/culling Source.

Теперь базовые tangent half-extents равны `(1+abs(P13))/P11` и `(1+abs(P23))/P22`. Offcenter выбирает внутри этой симметричной оболочки исходный асимметричный frustum, полностью сохраняя его NDC и оптические границы. Все его нормализованные края находятся в `[0,1]`. Submission UV, eye offsets, near/far и размеры viewport не меняются; screenshot-safe atlas bounds сохраняются.

Engine fixture проверяет проекцию также при ненулевом x правого viewport. Offscreen A/B/A-тест на зафиксированных матрицах и положении показал стабильность повторов старого изображения и различия с envelope, в том числе за окнами. Это не равнозначно полной проверке каждого areaportal и пользовательского восприятия в шлеме. `r_novis`, occlusion и настройки порталов не отключаются; правила дальнейшей диагностики находятся в VRMod development skill.

Все восемь standalone suites прошли. В запущенной версии 0.2.1 через `render.GetViewSetup(true)` проверены оба фактических eye viewport: x=0/2048, размер 2048x2048, базовый FOV108, aspect около .963753 и bounded offcenter. Обычный `GetViewSetup()` возвращает player view и для такой проверки непригоден. VR после загрузки оставлен работающим; диагностические hooks сняты, настройки VIS/occlusion сохранены.

## 22. Исправление portal entity culling 0.2.2

Дополнительный repro на двух `prop_door_rotating` показал, что расширения nominal frustum недостаточно: даже bounded `ViewData.offcenter` в текущем GMod исключает двери из draw list при прямом взгляде. При фиксированных камере/геометрии тестировал yaw -15/0/+15 для обоих глаз: с offcenter прямо обе двери не рисовались, без offcenter обе рисовались во всех случаях. Смена VIEW_MAIN/VIEW_MONITOR не меняла контролируемый результат. Временные HMD CalcView и `r_occlusion=0` также не устранили дефект.

Теперь каждый глаз рендерит симметричный overscan без offcenter; OpenVR получает ограниченный UV-прямоугольник соответствующей асимметричной проекции. V-границы переводятся из tangent-space в image-space с инверсией, Linux submission flip применяется отдельно. Mirror использует тот же оптический crop. Проверки доказывают совпадение конечного NDC, отсутствие переворота, принадлежность UV своей половине atlas и минимум один texel на ось.

Предел raw viewport 2048 на ось сохранён: на исследованной конфигурации эффективный crop около 1648x1716 на глаз. Это осознанный компромисс качества, не скрытое увеличение GPU памяти. PVS, occlusion и portal controls остаются в исходном состоянии; `r_PortalTestEnts`/sv_cheats не требуются. Ручного дорисовывания дверей нет. RenderOverride в engine fixtures служит только наблюдателем с восстановлением прежнего callback.

После загрузки 0.2.2 live-наблюдатель зафиксировал обе двери 1153/1154 в 29 из 29 подходящих кадров для каждого глаза; раньше при прямом взгляде callbacks отсутствовали. Все восемь standalone suites и offscreen-проверка конечной оптической проекции прошли. Диагностические hooks/overrides и сохранённые probe data удалены, временные cvars восстановлены. Повторный SteamVR screenshot этим не проверялся.

## 23. Mapenv Scene Observer (0.2.3)

NxRP mapenv создаёт и прячет обычные clientside models из `RenderScene.csprops`. Владелец stereo-сцены возвращает `true`, поэтому последующие observers этого hook не гарантированно выполняются. В живой VR-сессии observer не вызвался за две секунды, 46 из 94 ближайших чанков оставались незагруженными.

Клиентский адаптер `integrations/cl_mapenv.lua` разрешает текущий observer при каждом вызове и передаёт ему центр HMD перед двумя eye passes. Renderer получает необязательный scene-update callback через composition root и не знает о NxRP/mapenv. Нет рекурсивного replay всего RenderScene, принудительного DrawModel, изменения pool, fade distances или VIS. При отсутствии mapenv/observer адаптер ничего не делает. После внешнего callback renderer проверяет generation до доступа к RT; исключение проходит через обычный frame rollback. Другие RenderScene observers, включая NxRP Eye cache, этим адаптером не заменяются.

Live-проверка 0.2.3: 256 обновлений mapenv на 256 stereo-кадров; все 101 чанк в текущем радиусе загружены. Временный RenderOverride-наблюдатель зарегистрировал 8809/8808 draw-calls левого/правого глаза для 76 различных моделей mapenv, не вызывая отрисовку вне engine callback. Подмены восстановлены. Это проверка streaming и engine draw-calls, не оценка картинки в шлеме. Все восемь standalone suites проходят; renderer suite дополнен отсутствующим adapter/HMD, заменой observer, cadence, Stop и ошибкой в scene callback.

## 24. Crop-Compensated Density (0.2.4)

Жалоба на низкое разрешение подтвердила ограничение preview: SteamVR рекомендует 3056x3292 на глаз, но старый cap 2048 на envelope давал только 1648x1716 после crop. Это программное ограничение, не предел GPU. Размер теперь рассчитывается от полезного изображения: recommendation * `vrmod2_resolution` * максимальный optical extent по двум глазам. FOV, UV bounds и исправление offcenter остаются прежними.

Вместо cap 2048 используются аппаратные пределы `render.MaxTextureWidth/Height`, ограничение atlas 16384x8192 и явный per-atlas budget `vrmod2_max_megapixels` (32 по умолчанию, диапазон 4..128). При превышении применяется общий scale, `resolutionLimited` сообщает об ограничении. `GetRenderTargetEx` с `RT_SIZE_LITERAL`, отдельным depth и прежним BGRA8888/flags 258 исключает неявное power-of-two resizing; фактические размеры повторно проверяются. Четыре native attempts по-прежнему общие на Lua lifetime, прошлые engine RT не освобождаются. Pixel budget не является общим лимитом VRAM процесса.

Live 0.2.4 выделил ровно 7596x3928 и передал 3056x3292 на каждый глаз при resolution=1, без ограничения бюджета. Это около 29.84 млн pixels и 113.82 MiB color, в 3.56 раза больше прежнего atlas; depth и предыдущие allocations дополнительные. Проверка 15 left-eye RGB samples до/после right pass дала ноль изменений. Shared submission работает на установленном v21; аппаратное качество картинки и GPU timing этим не измерялись. Все восемь standalone suites проходят, добавлены регрессии crop density, scaling, hardware/pixel limits и фактически превышенного allocation.

`vrmod2_resolution > 1` теперь действительно повышает sampling density для supersampling, если хватает pixel budget; например 1.25 для исследованной рекомендации требует около 47 млн pixels. Полноценный MSAA этим не добавлен: настройка desktop MSAA уже была 8, но Lua allocator не предоставляет sample count и текущий shared путь не содержит отдельного multisample resolve. Штатный Engine_Post AA не включён из-за риска неявного color correction. FXAA/SMAA или native MSAA/resolve остаются отдельной работой, без обещания устранить всё мерцание одной сменой разрешения.

## 25. NxRP Analog Movement Limits

Ощущение дискретных направлений было вызвано не потерей float в VR pipeline, а shared `gamemode/modules/fixes/sh_nosidesprint.lua` отдельного DarkRP repository. SetupMove/SprintLimiter заменял каждую ненулевую компоненту фиксированной скоростью: live repro (12.5,37.5) становился (247.49,101.82). Ограничитель теперь только уменьшает превышающие лимит компоненты через min/max/Clamp. Прежние forward/back/side/diagonal caps и legacy VR membership guard сохранены, `IsPlayerInVR` не выдаёт ложную авторизацию. Это не изменение изотропности правил: большие компоненты по-прежнему могут независимо ограничиваться.

156 standalone проверок в DarkRP `tests/sprint_limiter_test.lua` покрывают оба realms, дробные направления по окружности, величину отклонения, клавиатурные максимумы и исключения. VR integration suite дополнен окружностями дробных X/Y трёх радиусов от action snapshots до CUserCmd. Исправленный обработчик загружен отдельно на клиенте и сервере, в обоих сохранил тестовые (12.5,37.5) с mock MoveData; физическое управление/предсказание этим не проверялось. VR 0.2.4 продолжил работать без перезапуска и нового texture attempt. Production-код VR в этом исправлении не изменялся. Исправление и тест DarkRP сохранены отдельным коммитом `76f3921b` в репозитории gamemode.

## 26. Multiplayer Presentation (0.3.0)

Первый срез C: клиент без запущенного VR подписывается на отображение, не загружая native-модуль. Клиент с запущенным VR по умолчанию публикует голову и руки; `vrmod2_share_poses 0` прекращает публикацию, сохраняя наблюдение и локальный VR. Если сервер не знает протокол или не подтверждает подписку, локальная сессия продолжает работать. Статус сети доступен через `vrmod2_status` в обоих realms. Legacy `IsPlayerInVR` не меняется: подписка и публикация не предоставляют игровых прав, а позы не применяются к коллизиям, оружию или движению.

Протокол 1: reliable handshake/heartbeat раз в 2 с с окончанием подписки через 8 с, server-issued token на публикацию и ревизия клиентского запроса. Upload и полные снимки наблюдателя идут unreliable до 10 Гц. Сервер связывает token с реальным отправителем, ограничивает частоту до декодирования, проверяет точный размер, последовательность с wraparound, диапазоны и шаг смещения поз, а также состояние игрока. Позиции передаются как смещения от `GetPos()` с шагом 1/8 Source unit, углы с шагом 0.01°. Отсутствие трекинга обозначается маской, а не нулевой позой. Pose TTL составляет 0.55 с на каждой стороне; один потерянный пакет не требует запроса resync.

Рассылка ограничена PVS, радиусом 1536 units и 16 ближайшими актёрами на наблюдателя. Каждый новый снимок является baseline и заменяет предыдущий; пустой снимок очищает список, если получен, иначе срабатывает TTL. Клиент повторно разрешает entity index и проверяет UserID при отображении, а token отделяет интерполяцию старой и новой публикации. Представление пока рисует цветные маркеры головы и рук с проверкой глубины, без изменения костей или основной модели. Все обработчики принадлежат runtime scope, не регистрируются на каждый Start.

Live listen-server: подтверждены подписка обычного клиента, переход в publishing при запуске VR и приём сервером свежего кадра с тремя отслеживаемыми позами. После перезагрузки только серверной части клиент автоматически восстановил публикацию, не перезапуская VR. Выключение и повторное включение публикации также не остановило VR. В живом прогоне с двумя клиентами обычный наблюдатель увидел маркеры головы и обеих рук; пользователь подтвердил восстановление отображения после движкового `full update`. `lua52 tests/unit/presence_test.lua` проверяет путь server/publisher/observer на моках, включая смену видимости, истечение поз и сессий, ошибки схемы и порядок пакетов. Нагрузочный профиль ещё не проверен, IK-аватар не реализован.

## 27. Remote Avatar IK (0.3.1)

Клиентский координатор `avatar/cl_avatar.lua` применяет интерполированные сетевые позы к модели удалённого игрока через собственный `BuildBonePositions`. Модель должна иметь проверенные цепочки шеи и рук ValveBiped и attachment `eyes`. Левое и правое плечо остаются на месте, кисти тянутся к контроллерам в пределах длины костей. Калибровка `eyes` сохраняет ориентацию шлема; смещение головы ограничено длиной шеи и не перемещает тело. Ориентация кистей пока следует предплечью, а не углам контроллера. Ноги, пальцы, оружие, локальная модель, сервер и формат сети не изменены.

При потере видимости, истечении поз или смене модели снимается только принадлежащий VRMod2 колбэк и сбрасывается кэш костей. При повторном появлении или потере колбэка он устанавливается заново. Если IK не применился, остаются маркеры; `vrmod2_remote_markers 1` показывает их одновременно с IK, `network.avatars` в статусе считает активные модели. `tests/engine/avatar_probe.lua` проверяет настоящие матрицы на временной модели с синтетическими целями: позицию запястья, ограничение дальности, сохранение длины руки и шеи, ориентацию головы, повторное подключение и адресную очистку. Двухклиентский визуальный прогон нового IK и full update для модели пока не подтверждены.
