# Известные ошибки TamyrFlow

Журнал подтверждённых проблем. Новую запись добавлять после исправления. Не записывать пароли, токены и персональные данные. Статус проверки указывать только по фактически выполненной проверке.

Шаблон записи:

- Дата
- Название
- Файл и место
- Текст ошибки
- Причина
- Исправление
- Как избежать повторения
- Статус проверки
- Коммит или PR

---

## 2026-12-29 — Beta: главная не собиралась без импорта VeepooBleSDK

- Место: `TamyrFlow/Views/Dashboard/BetaDashboardView.swift`, чтение `connectedDevice?.deviceAddress`.
- Текст ошибки: `Property 'deviceAddress' is not available due to missing import of defining module 'VeepooBleSDK'`. Пользователь сообщил ошибку при сборке Beta 1.1.1 (25) на физическом Mac.
- Причина: `connectedDevice` имеет тип `VPPeripheralModel` из VeepooBleSDK. Swift не открывает свойство этого типа, если файл не импортирует модуль, где свойство объявлено. `pairedDeviceAddress` объявлен в `BleService` и сам по себе импорт SDK не требует.
- Исправление: в `BetaDashboardView.swift` добавлен `import VeepooBleSDK`. Остальные новые файлы Beta проверены: свойство типа из SDK без этого импорта читает только этот файл. `DashboardStepLocalReader.swift` импорт уже содержит.
- Как избежать повторения: файл, который читает поле `VPPeripheralModel` или другого типа SDK, импортирует `VeepooBleSDK`, даже если тип приходит через `BleService`.
- Статус проверки: исправление внесено по тексту ошибки. Локальная сборка Xcode в этой среде недоступна. Сборка подтверждается CI на macOS.
- Коммит или PR: PR #27.

## 2026-12-29 — Главная: мини-график сна выходил за экран, дневные шаги были одним столбиком

- Место: `DashboardCharts.swift`, `BetaDashboardView.swift`.
- Причина: каждому сегменту сна задавалась минимальная ширина 2 pt плюс отступ, поэтому длинный сон не помещался. Если почасовых шагов не было, день рисовался одним столбиком на всю ширину. Кислород уже содержал `%`, и рядом выводилась вторая единица.
- Исправление: гипнограмма масштабируется по времени внутри ширины. Почасовые столбики строятся только из локальных блоков SDK с `stepValue`. Иначе показывается дневной итог и подпись, что почасовых данных нет. Процент кислорода выводится один раз.
- Проверка: unit-тесты координат сна, почасовых блоков и формата кислорода. Экран на iPhone в этой среде не открывался. PR #27.

## 2026-12-29 — Показатели показывали последнее значение вместо среднего периода

- Место: `IndicatorsService.buildCard`, страница «Показатели».
- Причина: `primaryValue` брался из последнего дня с данными, а не из среднего выбранного периода. Поэтому число на «Показателях» могло совпасть с последним измерением на главной.
- Исправление в Beta 25: список считает среднее только по дням с данными и не включает пропущенные дни как нули. Исходные записи не меняются.
- Проверка: unit-тесты среднего и покрытия. Экран на iPhone не открывался. PR #27.

## 2026-12-29 — Главная страница: статичные столбики шагов и 0% при 99 шагах

- Место: `DashboardPage.swift`, карточка шагов и блок активности Beta 23.
- Причина: недельные подписи всегда шли с понедельника, а значения брались как последние 7 точек ряда. Столбики не выбирались. Процент цели считался через `Int(ratio * 100)`, поэтому 99 из 10 000 становилось 0%.
- Исправление в Beta 24: каждый столбик привязан к своей календарной дате и выбирается нажатием. Процент цели округляется, 99 из 10 000 показывается как 1%.
- Проверка: unit-тесты дат, выбора столбика и процента. Главный экран на iPhone в этой среде не открывался. PR #27.

## 2026-12-29 — Сборка Beta 23: `legacyBody` экрана HRV

- Место: `HRVPageView.swift`. [Лог Xcode](https://github.com/ed1n1tsa/tamyrflow/actions/runs/52502188218/job/162426646067).
- Текст: `function declares an opaque return type, but has no return statements in its body from which to infer an underlying type`.
- Причина: старый экран оставили в `legacyBody`. У `body` неявный `ViewBuilder`, у другого свойства его нет, поэтому `let` перед `ZStack` перестал быть допустимым.
- Исправление: Beta-экран HRV показывает только новый `MetricHRVDetailPage`. Не оставлять многооператорный `some View` без `@ViewBuilder` или `return`.
- Проверка: [сборка Beta и Release](https://github.com/ed1n1tsa/tamyrflow/actions/runs/52503417048/job/162430805068) завершилась `BUILD SUCCEEDED`. Экран на iPhone не открывался. PR #27.

## 2026-12-29 — SpO₂ на детальной странице показывал единицу пульса и шкалу до 120%

- Место: детальные страницы показателей Beta 22. Замечание пользователя по экрану кислорода.
- Причина: общий график и форматтер не отделяли шкалу и единицу SpO₂ от пульса.
- Исправление в Beta 23: отдельная шкала с верхней границей 100% и единица `%` на детальной странице кислорода.
- Проверка: unit-тесты оси SpO₂. Экран на iPhone в этой среде не открывался. PR #27.

## 2026-12-28 — Сборка Beta 22: параметры RPC и импорт Auth

- Место: `HRVSupabase.merge`, `WatchFullSyncService`. [Лог Xcode](https://github.com/ed1n1tsa/tamyrflow/actions/runs/52314127255/job/161791878066).
- Причина: `main actor-isolated conformance of 'Batch' to 'Encodable'` — локальный тип в методе `@MainActor` наследовал изоляцию, а `rpc` требует `Encodable & Sendable`. Обращение к `session.user.id` отдельно требовало явного импорта `Auth`.
- Исправление: вынести параметры RPC в `nonisolated` структуру уровня файла и импортировать `Auth` в месте проверки аккаунта. Проверять сборку конфигурации Beta в Xcode: синтаксический разбор и Linux-тесты не воспроизводят настройки изоляции приложения. [PR #27](https://github.com/ed1n1tsa/tamyrflow/pull/27).

## 2026-12-28 — Повторный импорт HRV при смене аккаунта

- Место: `HRVHistoryStore` и локальная `hrv_table`. Риск найден при проверке кода Beta 21; утечка на физическом устройстве не установлена.
- Причина: файлы приложения разделены по аккаунтам, но SDK возвращает историю только по адресу часов. Новый аккаунт с теми же часами мог повторно импортировать прежние дни.
- Исправление в Beta 22: защищённая локальная отметка смены владельца часов, проверка аккаунта и устройства на границах асинхронных запросов, привязка облачной операции к `auth.uid()`.
- Проверка: тесты смены владельца, позднего ответа и изоляции файлов, тест RLS на локальном PostgreSQL. [PR #27](https://github.com/ed1n1tsa/tamyrflow/pull/27).

## 2026-12-28 — Восстановление пароля закрывалось после ввода кода

- Дата: 2026-12-28
- Название: password recovery flow dismissed after OTP verification
- Файл и место: `AuthService.verifyRecoveryOTP`, `ContentView.swift`
- Текст ошибки: ошибки нет. После ввода кода открывалось приложение вместо формы нового пароля.
- Причина: проверка кода создаёт сессию, а корневой экран выбирался только по наличию сессии.
- Исправление: в Beta 1.1.1 (19) флаг `isRecoveringPassword` удерживает экран восстановления до сохранения нового пароля или отмены.
- Как избежать повторения: учитывать незавершённые сценарии авторизации при выборе корневого экрана.
- Статус проверки: установлено по коду. На устройстве не проверено.
- Коммит или PR: PR #27

## 2026-12-28 — Publishing changes from within view updates

- Дата: 2026-12-28
- Название: Publishing changes from within view updates is not allowed
- Файл и место: `AppSettingsView.swift`, `WatchMonitoringService.reportLines()`
- Текст ошибки: `Publishing changes from within view updates is not allowed, this will cause undefined behavior.`
- Причина: отчёт Bluetooth строился в `body` и менял `@Published` свойства сервиса мониторинга.
- Исправление: `reportLines()` только читает состояние, а отчёт формируется при отправке через `ReportExport`.
- Как избежать повторения: функции, вызываемые из `body`, не должны менять `@Published`.
- Статус проверки: установлено по коду. Лог на устройстве не проверен.
- Коммит или PR: PR #27

## 2026-12-26 — Приложение выключает автоматический пульс на часах

- Дата: 2026-12-26
- Название: automatic pulse and temperature turned off by the app
- Файл и место: `VeepooHealthService.beginExclusiveLiveMeasure()`, `BluetoothViewModel.applyDeviceTogglesToWatch()`
- Текст ошибки: ошибки нет. Пульс и температура обновляются только после ручного измерения: 814 из 817 блоков без пульса, 3 записи температуры за три дня.
- Причина: каждое измерение из приложения отправляло `setAutoHR(false)` и не включало автопульс обратно. Кнопка «Применить» отправляла ещё `autoHR=false` и `autoTemperature=false`, хотя экран эти значения не показывает и с часов они не читались. Что именно это отключило мониторинг на проверенных часах, ещё не подтверждено.
- Исправление: Beta 1.1.1 (17) возвращает автопульс после измерения, «Применить» меняет только единицы и формат времени, мониторинг включается в настройках. В Release дефект остаётся: Release по заданию не менялся.
- Как избежать повторения: не отправлять в часы значения, которые не прочитаны с часов и не выбраны пользователем. Временно выключенную настройку возвращать.
- Статус проверки: установлено по коду и бинарнику SDK. Запись пульса и температуры после включения на ET488 не проверена.
- Коммит или PR: PR #27

## 2026-12-23 — Swift: `CPUType` переименован в `cpuType`

- Дата: 2026-12-23
- Название: `'CPUType' has been renamed to 'cpuType'`
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, обращение к свойству модели часов
- Текст ошибки: `'CPUType' has been renamed to 'cpuType'`
- Причина: в `VPPeripheralModel.h` свойство объявлено как `CPUType`. Swift импортирует его как `cpuType`.
- Исправление: читать `model.cpuType`.
- Как избежать повторения: перед обращением к Veepoo-свойству из Swift сверять импортированное имя, не копировать идентификатор из `.h`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку и диагностику на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `UInt` передан в параметр `Int` для `cpuTypeLabel`

- Дата: 2026-12-23
- Название: Cannot convert `UInt` to `Int`
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, вызов `cpuTypeLabel(cpu)`
- Текст ошибки: `Cannot convert value of type 'UInt' to expected argument type 'Int'`
- Причина: `cpuType` в Swift имеет тип `UInt`, потому что в заголовке это `NSUInteger`. Вызов не совпал с ожидаемым типом параметра.
- Исправление: параметр `cpuTypeLabel` объявлен как `UInt`.
- Как избежать повторения: брать тип параметра из Swift-импорта свойства SDK, не смешивать `UInt` и `Int`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `UInt` передан в параметр `Int` для `healthGlanceLabel`

- Дата: 2026-12-23
- Название: Cannot convert `UInt` to `Int`
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, вызов `healthGlanceLabel(glance)`
- Текст ошибки: `Cannot convert value of type 'UInt' to expected argument type 'Int'`
- Причина: `healthGlanceType` в заголовке — `NSUInteger`, в Swift — `UInt`.
- Исправление: параметр `healthGlanceLabel` объявлен как `UInt`.
- Как избежать повторения: для `healthGlanceType`, `stressType` и `cpuType` использовать `UInt`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `UInt` передан в параметр `Int` для `stressStatus`

- Дата: 2026-12-23
- Название: Cannot convert `UInt` to `Int`
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, вызов `stressStatus(stressType)`
- Текст ошибки: `Cannot convert value of type 'UInt' to expected argument type 'Int'`
- Причина: `stressType` в заголовке — `NSUInteger`, в Swift — `UInt`.
- Исправление: параметр `stressStatus` объявлен как `UInt`.
- Как избежать повторения: не объявлять обработчик `stressType` как `Int` или `NSUInteger`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `NSUInteger` в сигнатуре `stressStatus`

- Дата: 2026-12-23
- Название: Cannot find type `NSUInteger` in scope
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, `stressStatus`
- Текст ошибки: `Cannot find type 'NSUInteger' in scope`
- Причина: `NSUInteger` — тип Objective-C. В Swift его нет.
- Исправление: заменить `NSUInteger` на `UInt`.
- Как избежать повторения: в Swift-файлах не использовать `NSUInteger`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `NSUInteger` в сигнатуре `cpuTypeLabel`

- Дата: 2026-12-23
- Название: Cannot find type `NSUInteger` in scope
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, `cpuTypeLabel`
- Текст ошибки: `Cannot find type 'NSUInteger' in scope`
- Причина: в Swift нет типа `NSUInteger`.
- Исправление: параметр функции имеет тип `UInt`.
- Как избежать повторения: Swift-обёртки над `NSUInteger`-свойствами SDK писать через `UInt`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — `NSUInteger` в сигнатуре `healthGlanceLabel`

- Дата: 2026-12-23
- Название: Cannot find type `NSUInteger` in scope
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, `healthGlanceLabel`
- Текст ошибки: `Cannot find type 'NSUInteger' in scope`
- Причина: в Swift нет типа `NSUInteger`.
- Исправление: параметр функции имеет тип `UInt`.
- Как избежать повторения: не переносить Objective-C typedef в Swift-сигнатуры.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — Несовместимость `UInt` и `Int` при работе с VeepooBleSDK

- Дата: 2026-12-23
- Название: смешение `UInt` и `Int`
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, функции интерпретации флагов
- Текст ошибки: `Cannot convert value of type 'UInt' to expected argument type 'Int'`
- Причина: Swift импортирует `NSUInteger` как `UInt`, а `NSInteger` как `Int`. В одном файле эти группы были обработаны без сверки с заголовком.
- Исправление: `sleepType` и `hrvType` обрабатываются как `Int`; `cpuType`, `stressType`, `healthGlanceType` — как `UInt`.
- Как избежать повторения: таблица типов в `docs/SDK_NOTES.md`.
- Статус проверки: пользователь подтвердил успешную DEBUG-сборку на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: коммит `a75ca1c`, PR #26, ветка `cursor/watch-capability-diag-5c00`

## Ранее — падения `VPAccurateSleepModel` после подключения часов

- Дата: зафиксировано в комментариях репозитория; точная календарная дата первого клиентского отчёта в git-сообщении не указана отдельно от номеров сборок
- Название: вылет при разборе сна Veepoo
- Файл и место: `VPAccurateSleepModel` внутри VeepooBleSDK; защита в `TamyrFlow/Support/TFAccurateSleepCrashGuard.m`
- Текст ошибки: в crash-guard записаны `-[__NSCFString year]` и `-[NSTaggedPointerString hour]`; в `VeepooHealthService` также указаны `-[NSString year]` / `hour`
- Причина: комментарий crash-guard связывает вылет с разбором входящих дневных BLE-дампов после connect. Отдельный стек краша в этой задаче заново не снимался.
- Исправление: дампы сна/HRV/AllData отключены; добавлен `TFAccurateSleepCrashGuard`.
- Как избежать повторения: не включать `veepooSdkStartReadDeviceAllData` и BLE-чтение сна/HRV без новой проверки на устройстве.
- Статус проверки: защита присутствует в текущем коде. Повторный вызов парсера на ET488 в этой задаче не выполнялся и не должен выполняться, пока guard обязателен.
- Коммит или PR: коммиты `2e9bd7b`, `8ec1ed6`, `ff3d28c`, `ffc060a`

## Ранее — зачем существует `TFAccurateSleepCrashGuard`

- Дата: см. коммиты сборок 5–7
- Название: защита BLE callback Veepoo
- Файл и место: `TamyrFlow/Support/TFAccurateSleepCrashGuard.m`, установка в `TamyrFlow/Services/BleService.swift`
- Текст ошибки: см. комментарий в начале `TFAccurateSleepCrashGuard.m`
- Причина: ловля `NSException` в `didUpdateValue` и отбрасывание дневных dump-handler'ов, потому что одних Swift-проверок оказалось недостаточно. Это следует из последовательности коммитов: сначала catch, затем drop sleep/HRV, затем drop всех day dumps.
- Исправление: guard оставлен включённым.
- Как избежать повторения: не снимать swizzle и не возвращать dump-handler'ы без проверки на устройстве.
- Статус проверки: наличие кода подтверждено чтением файлов. Новый device-прогон не выполнялся.
- Коммит или PR: `2e9bd7b`, `8ec1ed6`, `ff3d28c`

## Ранее — сон и HRV с часов сейчас не синхронизируются дампом

- Дата: текущая продуктовая ветка после crash-fix
- Название: ограничения синхронизации сна и HRV
- Файл и место: `TamyrFlow/Services/VeepooHealthService.swift`, `TamyrFlow/Services/VitalMetricService.swift`, `TamyrFlow/Models/IndicatorsModels.swift`
- Текст ошибки: пользовательского текста компиляции нет. В коде: `BLE sleep read blocked`, `AllData dump blocked`, `daily dump disabled (SDK crash risk)`
- Причина: после вылетов парсера приложение перестало запрашивать AllData и BLE sleep. Сон для UI берётся из уже существующей обычной БД SDK либо из Apple Health, и только как сумма минут.
- Исправление: продуктовый обходной путь уже в коде. Полноценное чтение сна/HRV с часов не восстановлено.
- Как избежать повторения: не описывать текущий сон как фазы с часов. Не запускать HRV dump, пока crash-guard отбрасывает `handleOneDayHRVData:`.
- Статус проверки: ограничения подтверждены чтением кода и бинарника SDK. На ET488 подтверждены `sleepType=1`, `hrvType=3`, `saveDays=3`. Чтение сна и HRV с часов не запускалось.
- Коммит или PR: ветка продукта `cursor/apple-health-ui-5c00` и последующая `cursor/watch-capability-diag-5c00`

## Ранее — дубли Objective-C классов JL_BLEKit и JLDialUnit

- Дата: описано в `Vendor/README.md`
- Название: Class is implemented in both
- Файл и место: линковка `JL_BLEKit.framework` и `JLDialUnit.framework`
- Текст ошибки: runtime warning, что класс реализован в обеих библиотеках
- Причина: статический `JL_BLEKit` и динамический `JLDialUnit` содержат одни и те же классы, включая `JL_Tools` и `JLModel_File`.
- Исправление: линковать `Vendor/JL_BLEKit_NoDup.a`.
- Как избежать повторения: после обновления vendor SDK заново собрать NoDup-архив скриптом из `Vendor/README.md`.
- Статус проверки: правило подтверждено `Vendor/README.md` и `project.pbxproj`. Повторная сборка в этой задаче не выполнялась.
- Коммит или PR: зафиксировано в `Vendor/README.md`

## Ранее — TestFlight: Minimum iOS и отсутствующие dSYM

- Дата: описано в `Docs/TESTFLIGHT_DSYM.md`
- Название: установка TestFlight / Upload Symbols Failed
- Файл и место: настройки сборки, сторонние frameworks
- Текст ошибки: в документе приведены отказ установки из-за слишком высокого Minimum iOS и предупреждения Upload Symbols для vendor frameworks
- Причина: Minimum iOS, совпавший с номером SDK Xcode (`26.2`), и отсутствие dSYM у предсобранных библиотек.
- Исправление: в проекте deployment target `17.0`; dSYM класть в `Vendor/dSYMs/`, если поставщик их дал.
- Как избежать повторения: не ставить Minimum iOS равным версии SDK Xcode; не считать предупреждение dSYM доказательством поломки своего кода.
- Статус проверки: сведения взяты из `Docs/TESTFLIGHT_DSYM.md`. Новая загрузка в App Store Connect в этой задаче не выполнялась.
- Коммит или PR: `Docs/TESTFLIGHT_DSYM.md`

## Ранее — ранний вызов Veepoo SDK до готовности BLE

- Дата: комментарий в `TamyrFlow/Services/BleService.swift`
- Название: launch crash при раннем касании SDK
- Файл и место: `TamyrFlow/Services/BleService.swift`
- Текст ошибки: отдельный crash log в этой задаче не прикладывался. Комментарий кода: вызов до готовности UIKit/`CBCentralManager` может уронить процесс.
- Причина: по комментарию кода, SDK нельзя создавать слишком рано.
- Исправление: `configureSDKIfNeeded()` откладывается до первого кадра.
- Как избежать повторения: не вызывать `VPBleCentralManage` / `VPPeripheralManage` из `init` приложения.
- Статус проверки: подтверждено чтением комментария и кода. Новый launch-прогон не выполнялся.
- Коммит или PR: текущий `BleService.swift`

## 2026-12-23 — Безопасное чтение точного сна с ET488 не найдено

- Дата: 2026-12-23
- Название: accurate-sleep read blocked by crash guard
- Файл и место: `VPAccurateSleepModel`, `VPHandleDeviceAccurateSleepData`, `TFAccurateSleepCrashGuard.m`, DEBUG-диагностика сна
- Текст ошибки: ранее `-[NSString year]` и `-[NSString hour]`. Новый вылет в этой задаче не воспроизводился.
- Причина: чтение сна с часов проходит через парсер, который вызывает `year`/`hour`. A/B-тест 2026-12-23 подтвердил: без `-ObjC` методы `NSString(Time)` в приложении отсутствуют, с `-ObjC` присутствуют. Crash guard по-прежнему отбрасывает путь разбора. Отключать guard глобально нельзя.
- Исправление: отдельная кнопка «Прочитать сон с часов» в `DebugObjC` запускает AllData после проверки конфигурации, методов `NSString(Time)`, авторизации и `sleepType == 1`. На время теста guard пропускает только путь accurate-sleep. HRV и остальные day-dump остаются закрытыми. Продуктовый AllData по-прежнему не стартует при подключении.
- Как избежать повторения: не считать вызов `veepooSDK_readSleepDataWithDayNumber` на `VPPeripheralManage` чтением с часов. Не снимать stub HRV и других day-dump обработчиков. Не открывать разбор сна, если методы `NSString(Time)` отсутствуют.
- Статус проверки: код добавлен. Чтение сна с ET488 на iPhone в этой правке ещё не выполнялось. Агент сборку не запускал.
- Коммит или PR: PR #26, ветка `cursor/watch-capability-diag-5c00`

## 2026-12-23 — DEBUG-диагностика могла показать снимок прошлых часов

- Дата: 2026-12-23
- Название: stale diagnostics after reconnect
- Файл и место: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, `attach` и `refresh`
- Текст ошибки: компиляции нет. Review указал, что отменённое чтение автомониторинга могло опубликовать старый снимок, а смена часов не сбрасывала `connectionReady`.
- Причина: `refresh()` не отбрасывал результат после cancel/disconnect, а `attach` игнорировал `.connecting` и `.connected`.
- Исправление: поколение refresh, сброс снимка при начале нового подключения, отмена ожидания callback, очистка управляющих символов в имени устройства.
- Как избежать повторения: после любого `await` в диагностике проверять, что часы всё ещё verified и запрос не отменён.
- Статус проверки: код изменён. Повторная проверка на iPhone в этой правке не выполнялась.
- Коммит или PR: PR #26

## 2026-12-23 — Без `-ObjC` методы `NSString(Time)` не попадают в приложение

- Дата: 2026-12-23
- Название: NSString(Time) category stripped without -ObjC
- Файл и место: линкуемый `VeepooBleSDK` static archive; `TamyrFlow.xcodeproj` конфигурации `Debug` и `DebugObjC`
- Текст ошибки: ранее `-[NSString year]` / `-[NSString hour]`. A/B-проверка на физическом iPhone: в `Debug` все 8 методов `responds=NO` и `classMethod=NO`; в `DebugObjC` все 8 методов `responds=YES` и `classMethod=YES`.
- Причина: Apple QA1490. Линкуемый SDK — static archive. Без `-ObjC` категория `NSString(Time)` из `NSString+Time.o` не загружается. С `-ObjC` методы присутствуют. Сборка `DebugObjC` на устройстве собралась и запустилась.
- Исправление: для проверки методов использована конфигурация `DebugObjC`. `Release` не менялся. Crash guard глобально не снимался.
- Как избежать повторения: не собирать отладочный разбор сна без `-ObjC`. Наличие методов проверять через `respondsToSelector` и `class_getInstanceMethod`, не вызывая `year`/`hour`.
- Статус проверки: пользователь подтвердил A/B-тест на физическом iPhone 2026-12-23. Агент сборку сам не запускал.
- Коммит или PR: PR #26

## 2026-12-23 — `sleepLine` в Swift не optional

- Дата: 2026-12-23
- Название: `sleepLine` optional chaining compile error
- Файл и место: `TamyrFlow/Diagnostics/WatchSleepDiagnostics.swift:184`
- Текст ошибки: пользователь исправил вручную в Xcode. Исходная строка использовала `model.sleepLine?.trimmingCharacters`.
- Причина: в заголовке `sleepLine` объявлен как `NSString *`, но в этой сборке Swift импортирует свойство без optional. Optional chaining к такому свойству не компилируется.
- Исправление: `let line = model.sleepLine.trimmingCharacters(in: .whitespacesAndNewlines)`
- Как избежать повторения: перед optional chaining сверять фактический Swift-тип свойства SDK, не выводить его только из `*` в `.h`.
- Статус проверки: пользователь сообщил, что эта строка нужна для компиляции. Повторная сборка агентом не выполнялась.
- Коммит или PR: PR #26

## 2026-12-23 — AllData в DebugObjC завершился таймаутом

- Дата: 2026-12-23
- Название: AllData timeout after sleep stage
- Файл и место: `TFAccurateSleepCrashGuard.m`, обработчики `handleOneDayAllFiveMinuteData:` и `handleOneDayDailyData:`
- Текст ошибки: на ET488 AllData запустился без вылета и через 60 секунд завершился таймаутом. Записей сна не было, потому что тестировщик не спал в часах.
- Причина: crash guard отбрасывал пятиминутные обработчики. По разбору бинарника SDK переходит от сна к `readOneDayFiveOriginalData`, а `readDeviceFiveDataComplete` вызывается только из этих обработчиков. Без них AllData не доходит до Complete. Пустой сон сам по себе таймаут не объясняет.
- Исправление: на время контролируемой синхронизации пятиминутные обработчики пропускаются к исходной реализации. Вне синхронизации они снова отбрасываются. HRV, кислород и температура остаются закрытыми. Таймаут Beta увеличен до 120 секунд и по-прежнему завершает синхронизацию.
- Как избежать повторения: не считать отбрасывание `handleOneDayAllFiveMinuteData` безопасным для завершения AllData. Не объявлять таймаут исправленным без повторной проверки на часах.
- Статус проверки: таймаут подтверждён пользователем на iPhone. Исправление перехода этапов на устройстве ещё не проверялось. `xcodebuild` в среде агента недоступен.
- Коммит или PR: PR #26

## 2026-12-23 — App Store Connect 90683: нет NSAppleMusicUsageDescription

- Дата: 2026-12-23
- Название: Missing purpose string NSAppleMusicUsageDescription
- Файл и место: итоговый Info.plist Beta; источник API — `DFUnits.framework`, объекты `DFAudioPlayer.o` и `MusicOfPhoneMode.o`
- Текст ошибки: `90683: Missing purpose string in Info.plist. Missing Info.plist key NSAppleMusicUsageDescription.`
- Причина: линкуемый `DFUnits` — static archive. `DFAudioPlayer` вызывает `MPMediaQuery`, `MusicOfPhoneMode` использует `MPMediaItem`. TamyrFlow эти классы не вызывает и разрешение не запрашивает. Флаг `-ObjC` в Beta подтягивает все Objective-C объекты `DFUnits`, поэтому App Store Connect видит обращение к MediaPlayer. В `VeepooBleSDK`, `JL_BLEKit_NoDup.a`, `JLDialUnit`, `ABParTool`, `GRDFUSDK` и `ZipZap` обращений к MediaPlayer не найдено.
- Исправление: только в конфигурации Beta добавлен `INFOPLIST_KEY_NSAppleMusicUsageDescription`. Программный запрос доступа не добавлялся. Версия Beta: `1.1.1` (10). Обычный Release не менялся, `-ObjC` сохранён.
- Как избежать повторения: после добавления `-ObjC` проверять privacy usage descriptions для API, которые есть в статических SDK, даже если приложение эти API само не вызывает.
- Статус проверки: ошибка 90683 сообщена пользователем после обработки сборки 1.1.1 (9). Повторная загрузка сборки 10 агентом не выполнялась. `xcodebuild` недоступен.
- Коммит или PR: PR #26

## 2026-12-23 — Beta sleep sync: EXC_BAD_ACCESS в TFDropAccurateSleepData

- Дата: 2026-12-23
- Название: wrong sleepTimes type in crash guard stub
- Файл и место: `TamyrFlow/Support/TFAccurateSleepCrashGuard.m`, `TFDropAccurateSleepData`
- Текст ошибки: TestFlight 1.1.1 (10), ET488, синхронизация сна. `EXC_BAD_ACCESS (SIGSEGV)`, `KERN_INVALID_ADDRESS at 0x0000000000000004`. Стек: `objc_retain_x20` ← `TFDropAccurateSleepData` ← `handleOneDayAllSleepData:` ← `TFForwardOneDayPacket` ← `didUpdateValue` ← `TFSafeDidUpdateManage`.
- Причина: в бинарнике SDK метод `+handleAccurateSleepData:sleepTimes:dayNumber:deviceMac:sleepType:` имеет кодировку `v56@0:8@16q24q32@40q48`. `sleepTimes` — `NSInteger`, не объект. Stub объявлял второй аргумент как `id`. ARC делал `objc_retain` целого числа. Адрес `0x4` совпадает с числовым аргументом, переданным как объект. Это не повтор ошибки `NSString year/hour`.
- Исправление: сигнатура stub и IMP приведены к `NSInteger sleepTimes`. В Beta перехват парсера сна снят: вызывается оригинальный SDK, потому что `-ObjC` уже вернул методы `NSString(Time)`. Остальные защиты сохранены. `@try/@catch` для SIGSEGV не используется. Версия Beta: `1.1.1` (11). Release не менялся.
- Как избежать повторения: перед swizzle сверять `method_getTypeEncoding` с сигнатурой stub. Имя `sleepTimes:` не означает объектный аргумент.
- Статус проверки: crash log получен от клиента. Исправление на часах с записями сна ещё не проверялось. `xcodebuild` недоступен.
- Коммит или PR: PR #26

## 2026-12-23 — Beta показывала часы подключёнными до verified и не помнила устройство

- Дата: 2026-12-23
- Название: inconsistent watch connection status and no saved pairing
- Файл и место: `BleService`, `DashboardPage`, `BluetoothViewModel`, `VeepooHealthService`, `MyWatchPage`
- Текст ошибки: отдельного текста компиляции нет. После перезапуска приложение не восстанавливало ET488 без ручного поиска. Часть экранов считала часы подключёнными уже при статусе `connected`, до проверки пароля.
- Причина: состояние соединения жило только в памяти. Сохранённой привязки по `CBPeripheral.identifier` не было. Экраны использовали разные правила `connected` / `verified`.
- Исправление: в Beta добавлены `WatchPairingStore`, единый `linkPhase` и ограниченное восстановление через существующий SDK. «Подключено» показывается только после verified. Release не менялся. Версия Beta: `1.1.1` (12).
- Как избежать повторения: не использовать имя ET488 или случайный UUID как ключ автоподключения. Не показывать «Подключено» до verified. Не создавать второй `CBCentralManager`.
- Статус проверки: код добавлен. Сборка, unit-тесты и проверка на физическом iPhone агентом не выполнялись. `xcodebuild` недоступен.
- Коммит или PR: ветка `cursor/ble-persistent-link-5c00`

## 2026-12-23 — Beta restore мог вернуть забытые часы и остановить повторы

- Дата: 2026-12-23
- Название: stale verify, exhausted restore attempts, auth loop
- Файл и место: `TamyrFlow/Services/BleService.swift`
- Текст ошибки: отдельного текста компиляции нет. После Forget или выхода поздний `verified` мог снова сохранить часы. Новый запуск восстановления не сбрасывал счётчик попыток. После лимита ошибок пароля разрыв снова запускал восстановление. Ручное «Отключить» не сохранялось после перезапуска.
- Причина: callback verified не проверял текущего пользователя и сохранённый peripheral. Пауза ручного отключения жила только в памяти. Ошибка пароля считалась из двух callback.
- Исправление: verified принимается только для текущего пользователя и сохранённого UUID либо явного ручного подключения. Пауза пишется в запись привязки. Новый restore сбрасывает попытки. После лимита пароля восстановление не стартует.
- Как избежать повторения: не принимать `verified` без проверки пользователя и peripheral UUID. Не путать `VPDeviceConnectState` с `DeviceConnectState`: в callback менеджера `3` — успех пароля, `4` — ошибка пароля.
- Статус проверки: замечания ревью сверены с `VPPublicDefine.h`. Сборка и проверка на iPhone не выполнялись. `xcodebuild` недоступен.
- Коммит или PR: PR #27

## 2026-12-23 — Beta: `session.user` без import Auth

- Дата: 2026-12-23
- Название: Property `user` / `id` is not available due to missing import of defining module `Auth`
- Файл и место: `TamyrFlow/ContentView.swift`, обращения `auth.session?.user.id`
- Текст ошибки: `Property 'id' is not available due to missing import of defining module 'Auth'`. `Property 'user' is not available due to missing import of defining module 'Auth'`. Пользователь сообщил 10 таких ошибок при сборке Beta 1.1.1 (12) в Xcode.
- Причина: `Session.user` и `User.id` объявлены в модуле `Auth`. `ContentView` читает их, чтобы привязать часы к текущему пользователю, но импортировал только `SwiftUI`. В проекте экраны, которые читают `auth.session?.user`, уже импортируют `Auth`, например `ProfilePage`.
- Исправление: в `ContentView.swift` добавлен `import Auth`. Логика авторизации, автоподключения и привязки не менялась. Версия Beta остаётся `1.1.1` (12).
- Как избежать повторения: если файл обращается к `session.user`, `user.id` или `user.email`, добавить `import Auth`. Одного `import Supabase` в другом файле недостаточно: свойства видны только там, где импортирован модуль, который их объявляет.
- Статус проверки: ошибку сообщил пользователь после сборки в Xcode. Повторная компиляция агентом не выполнялась. `xcodebuild` недоступен.
- Коммит или PR: PR #27, ветка `cursor/ble-persistent-link-5c00`

## 2026-12-26 — Полная синхронизация показывала Partial при завершённом AllData

- Дата: 2026-12-26
- Название: skipped experiment reported as timeout
- Файл и место: `MetricHistorySyncService.performSync`, Beta 1.1.1 (15)
- Текст ошибки: `status=Partial`, `error=none`, все этапы AllData `Complete`.
- Причина: `Timeout` и `Skipped` ручного хранилища оба превращались в `<показатель>_timeout` и понижали общий статус.
- Исправление: Beta 1.1.1 (16) выносит ручное хранилище в `ManualStoreCheckService`. Статус зависит только от AllData и наличия записей.
- Как избежать повторения: не включать результат эксперимента в статус основной операции.
- Статус проверки: правило покрыто unit-тестом. На ET488 не проверено.
- Коммит или PR: PR #27

## 2026-12-26 — Запуск без интернета выходил из аккаунта и стирал привязку часов

- Дата: 2026-12-26
- Название: offline start drops session and pairing
- Файл и место: `AuthService.bootstrap`, `ContentView`, `BleService.handleSignedOut`
- Текст ошибки: пользователь не сообщал. Найдено по коду.
- Причина: при истёкшем токене `client.auth.session` без сети выбрасывает ошибку. `bootstrap` ставил `session = nil`, а `ContentView` считал это выходом и вызывал `handleSignedOut`, который удаляет привязку. Без профиля открывался мастер настройки.
- Исправление: в Beta используется `client.auth.currentSession` и сохранённый на телефоне профиль. Release не менялся, ошибка в нём осталась.
- Как избежать повторения: отличать отсутствие сети от выхода из аккаунта.
- Статус проверки: на устройстве не проверено.
- Коммит или PR: PR #27

## 2026-12-26 — Новые измерения ET488 не появлялись, callback считался успехом

- Дата: 2026-12-26
- Название: empty callbacks reported as a successful read
- Файл и место: `TamyrFlow/Services/MetricHistorySyncService.swift`
- Текст ошибки: отчёт Beta 1.1.1 (14): `heart_rate` callback=yes и 0 записей, `spo2` и `blood_pressure` по 99 записей до и после. На экране данные от 24 декабря.
- Причина: (1) callback `nil` ручного хранилища приходит и по таймауту; (2) SDK `2.2.69.15` разбирает из этого хранилища только давление, остальные типы молча пропускает; (3) команда кислорода для этого протокола вызывает callback без обращения к часам; (4) пульс искали в `heartValue`, а он лежит в `ppgs`/`ecgs`; (5) таблицы SDK обновляет только AllData, а он с 24 декабря не запускался.
- Исправление: Beta 1.1.1 (15) запрашивает четыре типа ручного хранилища и разбирает `sourceData` сама, различает `Empty` и `Timeout`, считает новые записи отдельно от известных, читает `ppgs`/`ecgs`. Добавлена ручная проверка AllData.
- Как избежать повторения: не считать callback подтверждением чтения. Проверять по дизассемблеру, что метод отправляет команду. Сравнивать записи до и после.
- Статус проверки: `ManualStoreParser` и подсчёты покрыты unit-тестами на синтетических пакетах. Ответ настоящего ET488 ещё не проверен.
- Коммит или PR: PR #27

## 2026-12-26 — `goal_progress_unique_period`

- Дата: 2026-12-26
- Название: duplicate key value violates unique constraint "goal_progress_unique_period"
- Файл и место: `GoalsService`, `WatchMetricsBridge`, `ActivityService`
- Текст ошибки: `duplicate key value violates unique constraint "goal_progress_unique_period"`
- Причина: ограничение — UNIQUE (`goal_id`, `period_start`). `GoalsPageView` и `ProfilePage` смонтированы одновременно и держат по своему `GoalsService`, ещё одна запись идёт из опроса шагов. Все делали SELECT, затем INSERT. В начале нового периода строки ещё нет, и второй INSERT падал.
- Исправление: единственный писатель `GoalProgressStore`: INSERT ... ON CONFLICT (goal_id, period_start) DO NOTHING, затем условный UPDATE. Значение с часов только растёт, сравнение выполняет база. Ручное добавление применяется, если значение не изменилось с момента чтения. Миграция не нужна, ограничение и RLS не менялись.
- Как избежать повторения: не писать в `goal_progress` мимо `GoalProgressStore`.
- Статус проверки: на локальном PostgreSQL 16 с миграциями проекта старый порядок дал ту же ошибку, новый прошёл 30 параллельных записей с включённым RLS. На production не проверялось.
- Коммит или PR: PR #27

## 2026-12-26 — Синхронизация показателей 84,8 с

- Дата: 2026-12-26
- Название: one request per saved record
- Файл и место: `MetricHistorySyncService.persist`
- Текст ошибки: `durationMs=84792`
- Причина: для каждой из 198 записей выполнялся отдельный последовательный запрос в Supabase. Лимит 40 ограничивал только вставки, не проверки. Длительность шагов в Beta 14 не измерялась, поэтому доля сети в 84,8 с выведена из кода.
- Исправление: один запрос на показатель и одна вставка. В отчёте есть длительность каждого шага. Экран показывает сохранённые значения до подключения и не ждёт часы.
- Как избежать повторения: не выполнять сетевой запрос внутри цикла по записям.
- Статус проверки: на устройстве не измерено.
- Коммит или PR: PR #27

## 2026-12-24 — Ручные пульс и температура с ET488 не появлялись после обновления

- Дата: 2026-12-24
- Название: watch manual heart rate and temperature missing after refresh
- Файл и место: `TamyrFlow/Services/MetricHistorySyncService.swift`, `TamyrFlow/Support/TFAccurateSleepCrashGuard.m`
- Текст ошибки: пользователь проверил Beta 1.1.1 (13) на iPhone с ET488. Автоподключение, свайп, шаги, кислород 99%, давление 117/84 и отдельный экран сна работали. Пульс и температура, измеренные непосредственно на часах, после обновления приложения не отображались. На главном экране не было карточки сна.
- Причина: синхронизация читала только локальную базу SDK. Эта база не наполняется, пока crash guard отбрасывает дневные обработчики, а AllData при подключении не запускается. `veepooSDK_readBasicDataWithDayNumber` на назначенном `VPPeripheralManage` — пустая заглушка базового класса. Ручное хранилище часов этой командой не читалось.
- Исправление: Beta 1.1.1 (14) читает ручной пульс и давление командой `readManualTestDataWithTimestamp`. Кислород и температура запрашиваются отдельными командами `VPPeripheralManage` только внутри контролируемой проверки и после её успеха. Обработчики открываются лишь на время чтения, после сверки сигнатуры с одним объектным аргументом. AllData, новые измерения и глобальное отключение guard не используются. На главный экран добавлена карточка последнего сохранённого сна без запуска синхронизации сна.
- Как избежать повторения: не считать вызов day-команды на `VPPeripheralManage` чтением с часов. Не открывать температурный обработчик без проверки сигнатуры. Не класть медицинские значения в диагностический отчёт.
- Статус проверки: причина установлена по заголовкам, бинарнику SDK и отчёту пользователя. Проверка чтения на физическом ET488 ещё не выполнена. Локальный `xcodebuild` и `swiftc` в среде агента недоступны. Сборка проверяется CI на macOS.
- Коммит или PR: PR #27

## 2026-12-24 — MetricHistorySyncService: нет import Combine

- Дата: 2026-12-24
- Название: Static subscript `subscript(_enclosingInstance:wrapped:storage:)` is not available due to missing import of defining module `Combine`
- Файл и место: `TamyrFlow/Services/MetricHistorySyncService.swift`, свойства `@Published`
- Текст ошибки: пользователь сообщил 36 ошибок при сборке Beta 1.1.1 (13) после коммита `5000fe4`. Видимая ошибка: `Static subscript 'subscript(_enclosingInstance:wrapped:storage:)' is not available due to missing import of defining module 'Combine'`.
- Причина: новый сервис объявляет `ObservableObject` и `@Published`, но импортировал `Foundation`, `Auth`, `Supabase` и `VeepooBleSDK` без `Combine`. `@Published` объявлен в Combine. `swiftc -frontend -parse` эту ошибку не видит.
- Исправление: в `MetricHistorySyncService.swift` добавлен `import Combine`. В `IndicatorsService.swift`, `PulseService.swift` и `VitalMetricService.swift` добавлен `import Auth`, потому что они читают `session.user` при `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY`. Версия Beta остаётся `1.1.1` (13).
- Как избежать повторения: файл с `@Published` должен импортировать `Combine`. Не считать успешный `-parse` доказательством компиляции. Сборку Beta проверять через `xcodebuild` или CI.
- Статус проверки: ошибку сообщил пользователь после сборки в Xcode. Локальный `xcodebuild` в среде агента недоступен. Добавлена CI-сборка `TamyrFlow-Beta` на macOS.
- Коммит или PR: PR #27

## 2026-12-24 — Copy Localizable.strings: нет `;` в конце записи

- Дата: 2026-12-24
- Название: Couldn't parse property list because the input data was in an invalid format
- Файл и место: `TamyrFlow/en.lproj/Localizable.strings` строка 956, `TamyrFlow/ru.lproj/Localizable.strings` строка 952, `TamyrFlow/kk.lproj/Localizable.strings` строка 952
- Текст ошибки: `Copy Localizable.strings` / `detected encoding of input file as Unicode (UTF-8)` / `validation failed: Couldn't parse property list because the input data was in an invalid format`. Пользователь сообщил 3 одинаковые ошибки при сборке Beta 1.1.1 (13) в Xcode после коммита `6ea1439`.
- Причина: в коммите `6ea1439` в конец каждого `Localizable.strings` добавлена запись `beta_test_metric_report_note` без завершающей `;`. Кодировка UTF-8 была верной, сломан был синтаксис property list.
- Исправление: в трёх файлах после значения добавлена `;`. Переводы не удалялись. Версия Beta остаётся `1.1.1` (13).
- Как избежать повторения: перед commit проверять все `Localizable.strings` через `plutil -lint` или `python3 Scripts/lint_localizable_strings.py`. Та же проверка запускается в CI.
- Статус проверки: ошибку сообщил пользователь после сборки в Xcode. После исправления все три файла прошли `python3 Scripts/lint_localizable_strings.py`. `plutil` в среде агента недоступен. Повторная сборка Xcode не выполнялась.
- Коммит или PR: PR #27

## 2026-12-24 — Показатели: свайп показывает «отменено» и очищает карточки

- Дата: 2026-12-24
- Название: pull-to-refresh shows cancelled and clears indicator cards
- Файл и место: `TamyrFlow/Services/IndicatorsService.swift`, `TamyrFlow/Views/Indicators/IndicatorsPageView.swift`
- Текст ошибки: системное окно «Ошибка» / «отменено» при каждом обновлении свайпом на экране «Показатели».
- Причина: `.refreshable`, `.task` и повторный `onChange` запускали параллельные запросы `measurements`. SwiftUI отменял предыдущий запрос. `URLError.cancelled` (`-999`) или `CancellationError` попадали в `lastError`, а экран показывал `localizedDescription`. В русской локали это «отменено». Catch ещё и заменял карточки пустыми.
- Исправление: в Beta одновременные обновления ждут один запрос. Штатная отмена не пишется в `lastError` и не очищает уже показанные данные. Настоящая ошибка сети по-прежнему показывается, карточки при ней сохраняются.
- Как избежать повторения: не считать отмену задачи ошибкой пользователя. Не запускать второй такой же запрос, пока первый не закончен. Не очищать экран из-за отмены.
- Статус проверки: причина установлена по коду. Сборка Xcode и проверка свайпа на iPhone агентом не выполнялись. Синтаксис изменённых Swift-файлов разобран `swiftc -frontend -parse`.
- Коммит или PR: PR #27

## 2026-12-23 — WatchConnectFlowView: `#if` разорвал незакрытый `if`

- Дата: 2026-12-23
- Название: Expected `}` / Expected declaration / Extraneous `}` at top level
- Файл и место: `TamyrFlow/Views/Watch/WatchConnectFlowView.swift`, кнопка продолжения на шаге разрешений
- Текст ошибки: `Expected '}' at end of brace statement` (дважды), `Expected declaration`, `Extraneous '}' at top level`. Пользователь сообщил эти 4 ошибки при сборке Beta 1.1.1 (12) в Xcode.
- Причина: условие `if` было разрезано между `#if TAMYRFLOW_BETA` и `#else`, а закрывающая `}` осталась после `#endif`. Swift разбирает обе ветки `#if`, поэтому видит две открывающие `{` и одну закрывающую `}`.
- Исправление: каждая ветка задаёт полное `let canFinishSetup`, затем один общий `if canFinishSetup`. Поведение Beta и Release не менялось: Beta по-прежнему требует `isLinked`, Release сохраняет прежнее условие. Версия Beta остаётся `1.1.1` (12).
- Как избежать повторения: не оставлять незакрытую скобку внутри `#if` или `#else`. Перед commit разбирать изменённые Swift-файлы через `swiftc -frontend -parse` для нужных флагов компиляции.
- Статус проверки: ошибку сообщил пользователь после сборки в Xcode. После исправления файл и остальные изменённые Swift-файлы разобраны `swiftc -frontend -parse` без ошибок для конфигураций без флагов, `DEBUG`, `TAMYRFLOW_BETA` и `DEBUG TAMYRFLOW_OBJC`. Полная сборка `xcodebuild` не выполнялась.
- Коммит или PR: PR #27, ветка `cursor/ble-persistent-link-5c00`
