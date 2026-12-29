# Заметки по SDK и платформенным библиотекам

Документ фиксирует только то, что подтверждено заголовками SDK, кодом приложения или историей репозитория. Если значение на конкретных часах не снималось, это указано отдельно.

## VeepooBleSDK: Objective-C → Swift

`VeepooBleSDK.framework` поставляет Objective-C заголовки. Приложение вызывает их из Swift.

Подтверждённый импорт `VPPeripheralModel`:

| Objective-C в `.h` | Тип в `.h` | Имя и тип в Swift |
|---|---|---|
| `CPUType` | `NSUInteger` | `cpuType: UInt` |
| `stressType` | `NSUInteger` | `stressType: UInt` |
| `healthGlanceType` | `NSUInteger` | `healthGlanceType: UInt` |
| `sleepType` | `NSInteger` | `sleepType: Int` |
| `hrvType` | `NSInteger` | `hrvType: Int` |
| `saveDays` | `UInt8` | `saveDays: UInt8` |
| `hrvSupportAllDay` | `BOOL` | `hrvSupportAllDay: Bool` |

Правила:

- В Swift обращаться к `model.cpuType`, не к `model.CPUType`. Компилятор сообщает: `'CPUType' has been renamed to 'cpuType'`.
- Не использовать тип `NSUInteger` в Swift-сигнатурах. Его нет в Swift. Для `NSUInteger` из SDK использовать `UInt`.
- Не передавать `UInt` в параметр `Int` без явного преобразования. Сначала сверить тип свойства в заголовке.
- `NSInteger` в Swift обычно доступен через Foundation как `Int`, но в новом Swift-коде лучше сразу писать `Int`, если свойство SDK импортировано как `Int`.
- Файл, который читает свойство типа из SDK, например `connectedDevice?.deviceAddress`, импортирует `VeepooBleSDK`. Без этого импорта Swift сообщает, что свойство недоступно из-за missing import of defining module `VeepooBleSDK`.

Источник ошибки компиляции: `TamyrFlow/Diagnostics/WatchCapabilityDiagnostics.swift`, PR #26.

## Флаги возможностей часов

Комментарии `VPPeripheralModel.h`:

- `sleepType`: `0` — обычный сон; `1/3` — точный сон.
- `VPDataBaseOperation.h`: если `sleepType == 0`, обычный API сна; если `sleepType == 1`, API точного сна.
- `hrvType`: ненулевое значение означает наличие HRV.
- `stressType`: «0/1为不支持» — `0` и `1` означают, что стресс не поддерживается. Другие коды в этом комментарии не перечислены.
- `CPUType`: `1` — JieLi; `3/4` — Zhongke.
- `healthGlanceType`: `0` не поддерживается; `1`定制; `2`公版.
- `hrvSupportAllDay`: `YES` — HRV за сутки; `NO` — окно `00:00`–`08:00`.
- `saveDays`: сколько дней данных хранит устройство.

## Подтверждённые параметры ET488

Проверка DEBUG-сборки на физическом iPhone с реальными часами ET488 выполнена успешно. Пользователь подтвердил результат 2026-12-23. Агент эту сборку сам не запускал: в среде нет `xcodebuild`.

Снятые параметры:

- `modelName=ET488`
- `deviceVersion=00.17.01`
- `CPUType=1` (JieLi)
- `sleepType=1`
- `stressType=0`
- `hrvType=3`
- `hrvSupportAllDay=NO`
- `healthGlanceType=0`
- `saveDays=3`
- точный сон: поддерживается
- автомониторинг: таймаут чтения `veepooSDKReadAutoMonitSwitchInfo`

Следствия только из этих значений и комментариев SDK:

- `sleepType=1` означает точный сон. Обычный сон для этих часов не заявлен.
- `stressType=0` по комментарию SDK означает, что стресс не поддерживается.
- `hrvType=3` ненулевой, поэтому HRV по комментарию `VPPeripheralModel` присутствует. Само значение `3` отдельной расшифровкой в заголовке не описано.
- `hrvSupportAllDay=NO` означает окно HRV `00:00`–`08:00`, не полные сутки.
- `healthGlanceType=0` означает, что микрообследование не поддерживается.
- `saveDays=3` означает, что часы хранят 3 дня данных. Заголовок чтения: `dayNumber` не больше `saveDays`.

## Разбор падений accurate-sleep

Публичный заголовок `VPAccurateSleepModel` хранит `sleepTime` и `wakeTime` как `NSString`. В бинарнике SDK у `VPAccurateSleepModel.o` есть форматы `yyyy-MM-dd HH:mm` и `yyyy-MM-dd`, вызовы `year`, а также внутренние поля `sleepYear`, `wakeYear`, `sleepHour`, `sleepDate`.

`VPHandleDeviceAccurateSleepData` читает `sleepTime` / `wakeTime`, вызывает `dateWithString:format:`, затем `howMuchDaysFromDate:toDate:` и `changetoYearMonDayDateWithDate:`. `DateHandle` отправляет селекторы `year` и `hour`.

Зафиксированные тексты падений:

- `-[NSString year]` / `-[__NSCFString year]`
- `-[NSString hour]` / `-[NSTaggedPointerString hour]`

Ранее это записывалось как unrecognized selector. Уточнение 2026-12-23: в самом SDK есть категория `NSString(Time)` в `NSString+Time.o` с методами `year`, `month`, `day`, `hour`, `minute`. Если категория попала в бинарник приложения, вызов `[строка year]` законен. Crash log всё равно показывает получателя `NSString`. Не доказано, была ли категория загружена в той сборке. Нельзя добавлять свои методы `year`/`hour` к `NSString`: они уже есть в SDK, дубль даст конфликт категорий.

Линкуемый `VeepooBleSDK.framework/VeepooBleSDK` — static archive (`ar`), не dylib. Категории статической библиотеки линкер подключает только если объект уже нужен или задан `-ObjC` / `-all_load`. В конфигурациях `Debug` и `Release` у target TamyrFlow `OTHER_LDFLAGS` нет, `-ObjC` не задан. Конфигурация `DebugObjC` добавляет `-ObjC`. Официальный demo `VeepooBleSDKDemo` задаёт `-ObjC`. A/B-тест на iPhone подтвердил: без `-ObjC` методы `NSString(Time)` в приложении отсутствуют, с `-ObjC` присутствуют.

В линкуемом архиве `2.2.69.15` объект `NSString+Time.o` содержит категорию `NSString(Time)` с методами `year`, `month`, `day`, `hour`, `minute`, `changeTimeToMinute`, `differentValueWithOtherTime:`, `convertHexData`. Другие категории `NSString` в том же архиве: `NSString(Attribute)` и `NSString(Local)`.

Цепочка чтения сна с часов:

`veepooSDK_readSleepDataWithDayNumber` → `handleOneDayAllSleepData:` → `handleAccurateSleepData:sleepTimes:dayNumber:deviceMac:sleepType:` → `modelWithAccurateSleepData:dayNumber:sleepType:`.

`TFAccurateSleepCrashGuard` подменяет эти методы и по умолчанию отбрасывает пакет. Глобально guard не снимается. Обработчики HRV, кислорода и температуры остаются закрытыми.

Сигнатура SDK `+handleAccurateSleepData:sleepTimes:dayNumber:deviceMac:sleepType:` по type encoding: `void`, объект, `NSInteger sleepTimes`, `NSInteger dayNumber`, объект `deviceMac`, `NSInteger sleepType`. `sleepTimes` нельзя объявлять как `id`: ARC сделает `objc_retain` числа.

В Beta парсер сна не перехватывается. Вызывается оригинальный SDK. `-ObjC` уже восстановил методы `NSString(Time)`. На время синхронизации Beta по-прежнему открывает пятиминутные обработчики, чтобы AllData мог завершиться.

Для контролируемого DEBUG-теста в `DebugObjC` guard может временно пропустить только путь accurate-sleep, и только если все методы `NSString(Time)` есть в runtime. После теста stubs снова закрываются. Обёртка `didUpdateValue` с `@try/@catch` остаётся.

На текущем `VPPeripheralManage` чтение с часов идёт через `veepooSdkStartReadDeviceAllData`. После сна SDK переходит к пятиминутным данным. Эти обработчики закрыты, поэтому AllData может не дойти до Complete. Тогда диагностика ждёт таймаут и показывает только записи, которые успели попасть в БД SDK.

## HRV при `hrvType=3`

Измерения в этой задаче не запускались.

По заголовкам SDK, без проверки на ET488:

- Отдельного публичного метода ручного HRV-теста в `VPPeripheralBaseManage.h` не найдено. Есть `VPSettingAutomaticHRVTest` и автотип `VPAutoMonitTestTypeHRV`. Чтение автомониторинга на этих часах завершилось таймаутом, поэтому включён ли ночной HRV, не подтверждено.
- История: `veepooSdkStartReadDeviceHrvData` и чтение БД `veepooSDKGetDeviceHrvDataWithDate:andTableID:`. Метод `veepooSDK_readHrvDataWithDayNumber:maxPackage:result:` в заголовке помечен как недоступный.
- RR: в словаре HRV ключ `hearts` описан как массив RR за минуту, каждое значение умножить на 10. Отдельное чтение: `veepooSDK_readRRIntervalDataWithDayNumber:blockNumber:result:`, заголовок говорит, что устройство поддерживает 3 дня. Совпадает с `saveDays=3`, но вызов на ET488 не выполнялся.
- RMSSD и SDNN в HRV-заголовках не объявлены. Они есть у результата ECG: `diseaseSdnn`, `diseaseRmssd`, единицы ms. Наличие ECG на этом ET488 диагностикой не снималось.
- Единица `hrvValue` в `VPDataBaseOperation.h` не указана. В модели микротеста поле `hrv` тоже без единицы. Не подставлять ms, пока это не подтвердит документация или измерение.
- Оценка стресса по HRV пока не делается. `stressType=0` означает, что штатный стресс SDK на этих часах не поддерживается. Считать стресс из пульса нельзя.

## Диагностика HRV и стресса (Beta 1.1.1 (20))

`HRVDiagnosticsService` только читает локальную базу SDK через `veepooSDKGetDeviceHrvDataWithDate:andTableID:` и `veepooSDKGetOriginalDataWithDate:andTableID:` за `saveDays` дней. Команды на часы не отправляются, `handleOneDayHRVData` и crash guard не менялись. Результат живёт в памяти и никуда не сохраняется.

- При `fiveProtocolType=5` блок `0xB7` текущего AllData даёт 50 байт RR. `parseBlockHRVDataWithBlockModel:` пишет пять поминутных записей: `time` (`HH:mm`), `hrvValue`, `hearts`, `testType`, `protocolType`.
- `hrvValue` — собственная метрика SDK: среднее абсолютное отличие соседних RR в мс. Без пар RR пишется 0, значения выше 210 сворачиваются по модулю 210. Поэтому действительным считается диапазон 1–210. 0, 255 и прочие значения считаются отдельно.
- Время записи собирается из даты таблицы и `HH:mm` в часовом поясе телефона. Ночным окном считается 00:00–08:00, как в SDK.
- `hrvSupportAllDay` в 2.2.69.15 всегда NO, поэтому отчёт показывает и исходное значение, и окно по `hrvType`.
- Раздел `hrvStress` Bluetooth-отчёта содержит только флаги, счётчики и время. Значения HRV видны только на экране «Диагностика HRV и стресса».

Стресс:

- Блок `0xC1` попадает в `original_table` под ключом `stress` только при `stressType >= 2`. В 2.2.121.15 `VPDailySingleBlockModel` сохраняет ту же проверку.
- Переключатель 29 — байт 9 `deviceSwitchTwoData`. В 2.2.121.15 он назван `VPSettingStress`.
- Ручной тест `veepooSDK_stressTestStart:result:` в обеих версиях шлёт `0x89 0x06` без проверки `stressType`. Документация требует `stressType > 1`. Приложение его не вызывает.
- В 2.2.121.15 добавлено хранилище ручных измерений `VPManualStressModel` (0–100) только для `stressType == 3`. `VPDailyFiveModel` менеджера `VPPeripheralV3Manage` сохраняет `0xC1` без проверки, но V3 требует устройство с протоколом V3 и смену менеджера.
- Другие близкие функции: микротест (`healthGlanceType`), индекс давления ECG, усталость (1–4), GSR. В 2.2.121.15 появились эмоции (−10…10) и уровень усталости (0–99). Ни одна из них не подтверждена как источник экрана «Давление» на ET488.

## HRV в приложении (Beta 1.1.1 (21))

На физическом ET488 (`hrvType=3`, `fiveProtocolType=5`) SDK сохраняет одну запись в минуту, а ненулевое значение HRV появляется примерно раз в 10 минут в течение всех суток. Стресс SDK не отдаёт: `stressType=0`, переключатель 29 не поддерживается.

- После завершения AllData `HRVHistoryStore` читает `hrv_table` тем же парсером, что и диагностика. Ошибка или отсутствие HRV не влияет на статус синхронизации.
- История хранится в `Application Support/HRVHistory`, отдельный файл на аккаунт и часы. Имена файлов — SHA-256. Файл защищён до первой разблокировки и исключён из резервной копии iCloud. Хранится до 200 дней. RR-интервалы не сохраняются.
- Запись определяется по показанию часов `yyyy-MM-ddTHH:mm`. Повторная синхронизация ничего не дублирует и сохраняет исходный timestamp.
- При удалении аккаунта его локальная история HRV удаляется.
- Состояние HRV в автоматическом мониторинге только показывается.

### Supabase (Beta 1.1.1 (22))

Beta 22 сначала показывает локальную историю и независимо сверяет её с `hrv_days`. Сохранённые точки объединяются по абсолютному времени, а не по часам и минутам телефона. Изменённые дни отправляются через `merge_hrv_days`; прямой `upsert` из клиента запрещён. До ручного применения миграции доступна локальная история. [Установка и проверка](../supabase/HRV.md).

У SDK данные привязаны к адресу часов, без аккаунта. После обнаруженной смены аккаунта для тех же часов приложение импортирует из SDK только точки с момента смены. Облачная история при этом восстанавливается отдельно по аккаунту и устройству. Проверить владельца записей до первого сопряжения на чистом телефоне по SDK невозможно.

## Автомониторинг

Чтение: `veepooSDKReadAutoMonitSwitchInfo`.
Запись: `veepooSDKSetAutoMonitSwitchWithModel:result:`.

Диагностика может только читать. Менять переключатели часов без отдельной задачи нельзя.

Типы в `VPAutoMonitTestType`: HeartRate, BloodPressure, BloodGlucose, Stress, BloodOxygen, BodyTemperature, Lorentz, HRV, BloodComponents.

Пустой ответ чтения SDK не документирует как «функция не поддерживается».

## Защита от вылетов

`TamyrFlow/Support/TFAccurateSleepCrashGuard.m` установлен из `BleService.configureSDKIfNeeded()`.

Зафиксированные в этом файле падения после подключения, пока Veepoo разбирает входящие дневные дампы:

- сборки 3/4: `-[__NSCFString year]` в `VPAccurateSleepModel`;
- сборка 5: `EXC_BAD_ACCESS` внутри callback характеристики;
- сборка 6: `-[NSTaggedPointerString hour]` на том же BLE-пути; отбрасывания только sleep оказалось недостаточно.

Текущая стратегия guard:

1. Отбрасывать известные обработчики дневных дампов: sleep, HRV, oxygen, daily, 5-minute, temperature.
2. Оборачивать `peripheral:didUpdateValueForCharacteristic:error:` в `@try/@catch`.

`VeepooHealthService.pullDailyDataFromBand` отключён: комментарий в коде говорит, что `veepooSdkStartReadDeviceAllData` падает в парсерах accurate-sleep / HRV (`-[NSString year]` / `hour`) на клиентских часах.

Отключать этот guard или снова включать AllData можно только после анализа причины и проверки, что вылет не вернулся.

## Сон и HRV

Подтверждённые ограничения текущей синхронизации:

- BLE-чтение сна и HRV в продуктовом потоке отключено из-за падений SDK.
- `readSleepViaDirectSDK` возвращает пустой результат и пишет, что BLE sleep read blocked.
- `fetchSleepMinutesRobust` читает только уже лежащую обычную таблицу SDK и, если её нет, минуты из Apple Health.
- Фазы сна, время засыпания и пробуждения сейчас не сохраняются как отдельные поля.
- Карточка Sleep скрыта из первого релиза Indicators: в `IndicatorsModels.firstReleaseCases` сон не входит, комментарий ссылается на небезопасный разбор accurate-sleep.
- Историю пульса код пытается читать через `veepooSDK_readBasicDataWithDayNumber` и локальную БД SDK, без AllData. Насколько этот путь наполняется при включённом crash-guard, отдельно на устройстве в этой задаче не проверялось.
- Разбор бинарника `2.2.69.15` от 2026-12-26 и отчёт с ET488 (`temperatureType=5`, `oxygenType=6`) заменяют прежние предположения Beta 14.
- **Температура при типе 5.** `veepooSdkStartReadDeviceTemperatureData:` сразу выходит. Данные идут внутри AllData пакетами `0xDF`: `handleOneDayDailyData:` → `VPHandleDeviceDailyData` → заголовок блока `C3` → таблица `temperatrue_table`. `handleOneDayTemperatureData:` (пакет `0x88`) для типа 5 не используется. SDK принимает обе температуры в пределах 12,0–48,0 °C, поля `value` (тело) и `originalValue` (кожа), время в `hour`/`minute`.
- **Пульс.** В этом протоколе `parseBlockOriginalDataWithBlockModel:` не пишет `heartValue`. Поминутные значения лежат в массивах `ppgs` и `ecgs` таблицы `original_table`, индекс массива — минута от начала блока. Сам SDK берёт `ecgs`, а при нуле `ppgs`.
- **Кислород.** При `fiveProtocolType` 3 или 5 `veepooSdkStartReadDeviceOxygenData:` сразу вызывает callback со state `2` и ничего не отправляет часам. Такой callback не означает чтение.
- **Давление.** `blood_table` заполняется из тех же дневных блоков с `isManual = N`.
- Таблицы SDK обновляет только AllData. Ключ таблиц — дата телефона минус номер дня и `deviceAddress`. Время блока приходит из часов как локальные месяц, день, часы и минуты.
- Повторный AllData в тот же день продолжает с последнего пакета и читает только сегодня. Первый за день читает все `saveDays`.
- **Ручные измерения** лежат отдельно, до 10 записей на тип, и в дневные таблицы не попадают (`isManual` там всегда `N`). Команда `readManualTestDataWithTimestamp:dataType:result:` отправляет маску часам без изменений. Биты из официальной `2.2.121.15`: 0 давление, 1 пульс, 2 сахар, 3 стресс, 4 кислород, 5 температура. Пакет запроса в обеих версиях одинаков.
- Линкуемый SDK разбирает из ответа только группу `0` (давление). Полный ответ остаётся в `sourceData` модели, поэтому приложение читает его через KVC и разбирает само в `ManualStoreParser`. Формат взят из парсера `2.2.121.15`.
- `nil` в callback приходит и при пустом хранилище, и по внутреннему таймауту SDK 5 с. Различать их можно только по времени.
- `stressType=0`, но на часах есть экран стресса. По-китайски «压力» — и «давление», и «стресс». Одно число с оценкой «Норма» не похоже на артериальное давление, у которого два числа. Как давление его не сохранять.
- Beta `1.1.1` (16) запускает AllData автоматически. Основание — отчёты с ET488 от 2026-12-26: `error=none`, все этапы `Complete`, `daily=7/0/0`, `lateCallbacks=0`. Перед открытием `handleOneDayDailyData:` и `handleOneDayAllFiveMinuteData:` по-прежнему сверяется runtime-сигнатура `void (id, SEL, id)`. Кислород, температура и HRV отбрасываются всегда.
- **Ручное хранилище на ET488 официально не поддерживается** для температуры и давления. `supportManualTestType` в `2.2.121.15` требует `temperatureType == 6` и `bloodPressureType` 3 или 4, у ET488 `5` и `1`. Для пульса и кислорода нужны поля `heartRateType` и `bloodOxygenType`, которых нет в линкуемом SDK. Таймауты 5 с с этим согласуются. Запрос оставлен только кнопкой «Проверить хранилище ручных измерений», его записи не показываются и не отправляются.
- **Давление 115/83 и 116/84 — разные измерения.** Дневная история даёт записи в 18:10, 18:20 и 18:30, то есть автоматический мониторинг каждые 10 минут, всегда с `isManual = N`. Экран показывает самую новую запись, это 18:30. Ручное измерение 18:24–18:26 отдельной записью в дневной истории не найдено.
- Совпадение пульса 82 в 18:24 и температуры 35,6 в 18:25 с ручными не доказывает, что часы пишут ручные измерения в дневную историю.
- `WatchBleGate` не даёт пересечься AllData, сну и чтению ручного хранилища. После таймаута следующая команда ждёт 10 с.

Шаги и калории сейчас берутся realtime через `VPDataBaseOperation.veepooSDKGetStepData` (`Step` / `Dis` / `Cal`).

## Bluetooth

- SDK нельзя трогать до готовности UIKit/`CBCentralManager`: `BleService.configureSDKIfNeeded()` вызывается после первого кадра. Комментарий в коде: ранний вызов может уронить процесс.
- `VPPeripheralManage` назначается до data API.
- После verify приложение синхронизирует время, читает батарею и запускает опрос шагов. AllData и дамп сна на connect не запускаются.
- В фоне включён `bluetooth-central`, чтобы bonded-часы не будили приложение системным диалогом. Это описано в `Config/Info.plist`.
- Beta `1.1.1` (12) запоминает часы по реальному `CBPeripheral.identifier` текущего пользователя и восстанавливает соединение через существующий `VPBleCentralManage`. Название устройства и случайный UUID для автоподключения не используются. Статус «Подключено» в Beta показывается только после `verified`. Release сохраняет прежнее поведение. Подробности: `docs/BLE_CONNECTION.md`.
- Публичного State Restoration в VeepooBleSDK `2.2.69.15` приложение не использует. Второй `CBCentralManager` не создаётся.

## HealthKit

- Чтение: пульс и сон.
- Запись: пульс, если пользователь разрешил share.
- Шаги HealthKit приложение сейчас не запрашивает: шаги берутся с часов.
- Статус чтения Apple не отдаёт через `authorizationStatus`; для записи пульса статус доступен.
- Для открытия Health используется схема `x-apple-health`, она объявлена в `LSApplicationQueriesSchemes`.

## Другие библиотеки в репозитории

- `JL_BLEKit` и `JLDialUnit` содержат пересекающиеся Objective-C классы. Проект линкует `Vendor/JL_BLEKit_NoDup.a`, иначе runtime предупреждает, что класс реализован дважды. См. `Vendor/README.md`.
- У предсобранных `ABParTool`, `GRDFUSDK`, `JLDialUnit` и у `ZipZap` часто нет dSYM. Это даёт предупреждение Upload Symbols, не обязательно отказ TestFlight. См. `Docs/TESTFLIGHT_DSYM.md`.
- В том же документе зафиксировано: слишком высокий Minimum iOS в App Store Connect, например `26.2` из-за номера SDK Xcode, блокирует установку. В проекте `IPHONEOS_DEPLOYMENT_TARGET = 17.0`.

## Исследование SDK для чтения сна, 2026-12-23

Интернет в среде проверки был доступен.

Линкуемая копия: `/VeepooBleSDK.framework` в корне репозитория. Именно её подключает `project.pbxproj`.

- `CFBundleShortVersionString` = `0.0.0.1` — это не версия SDK.
- В бинарнике есть строка версии `2.2.69.15`.
- SHA-256 бинарника: `136fc38a1b85dae3e8920037b497f96752c00a3bb954da7778834a5db1f2aa57`.
- Сборка: Xcode 16F6, iPhoneOS 18.5 SDK, `MinimumOSVersion` 9.0. Календарной даты сборки в Info.plist нет.
- Рядом лежит другая копия `Framework/VeepooBleSDK.framework` версии `2.0.42.15`. В target она не линкуется. Заголовки и бинарник этих двух копий смешивать нельзя.

Официальные источники:

- https://github.com/HBandSDK/iOS_Ble_SDK
- документация: https://github.com/HBandSDK/iOS_Ble_SDK/wiki/VeepooSDK-iOS-API-Document
- demo сна: `VPTestSleepController.swift`
- на master 2026-12-23 бинарник в `Framework/2.2.XX.15` содержит версию `2.2.121.15`; последний коммит репозитория тоже называет `2.2.121.15`
- публичный заголовок `VPAccurateSleepModel.h` у локальной `2.2.69.15` и у официальной `2.2.121.15` совпал по SHA-256. Бинарники разные. Обновлять SDK без отдельной проверки совместимости нельзя. У новых сборок заявлен более высокий минимальный iOS: в commit `2.2.118.15` указано «最低版本支持15.0», в plist официального framework `MinimumOSVersion` = 15.0. TamyrFlow сейчас требует iOS 17.0, но это не проверка совместимости бинарника.

Официальный путь сна:

1. После пароля SDK читает дневные данные, обычно через `veepooSdkStartReadDeviceAllData`.
2. Для `sleepType != 0 && sleepType != 2` demo читает уже сохранённые модели: `VPDataBaseOperation.veepooSDKGetAccurateSleepData`.
3. Demo не вызывает `veepooSDK_readSleepData` на экране сна.

TamyrFlow отключил AllData и stub-ит разбор accurate-sleep. Поэтому чтение локальной БД не получает свежий сон с часов.

Безопасный следующий шаг: сначала доказать runtime-наличие методов `NSString(Time)`. DEBUG-диагностика проверяет селекторы через `respondsToSelector` и `class_getInstanceMethod` и сами `year`/`hour` не вызывает.

Конфигурации:
- `Debug` — без `-ObjC`. Это сборка A.
- `DebugObjC` — только DEBUG, `OTHER_LDFLAGS = ($(inherited), -ObjC)`. Это сборка B. Остальные флаги target совпадают с `Debug`.
- `Release` не менялся.

Переключение в Xcode:
1. Открыть проект и выбрать схему TamyrFlow.
2. Product → Scheme → Edit Scheme.
3. Слева выбрать Run.
4. Вкладка Info, поле Build Configuration: сначала `Debug`, затем отдельно `DebugObjC`.
5. После смены конфигурации сделать Product → Clean Build Folder и снова запустить на iPhone.
6. Если `DebugObjC` нет в списке, закрыть и снова открыть проект.
7. После проверки вернуть Build Configuration в `Debug`. `Release` не выбирать для этой проверки и не менять.

A/B-тест на физическом iPhone 2026-12-23:
- `Debug` без `-ObjC`: все 8 методов `NSString(Time)` отсутствуют, `responds=NO`, `classMethod=NO`.
- `DebugObjC` с `-ObjC`: все 8 методов присутствуют, `responds=YES`, `classMethod=YES`. Приложение собралось и запустилось.
- Проблема линковки подтверждена. `Release` не менялся.

Отдельная команда чтения сна:
- Публичный метод `veepooSDK_readSleepDataWithDayNumber:result:` объявлен на `VPPeripheralBaseManage`.
- В бинарнике `2.2.69.15` реализация `VPPeripheralBaseManage` — одна инструкция `ret`. Колбэк не вызывается, BLE-команда не отправляется.
- `VPPeripheralManage`, который назначает TamyrFlow, этот метод не переопределяет.
- Реальная реализация есть у `VPPeripheralAddManage`. TamyrFlow этот менеджер не назначает. Входящие пакеты получает назначенный `peripheralManage`.
- На `VPPeripheralManage` чтение сна с часов начинается из `veepooSdkStartReadDeviceAllData`: он вызывает внутренний `readOneDaySleepData`. После сна `readDeviceSleepDataComplete` переходит к `readOneDayFiveOriginalData`, то есть AllData продолжает другие показатели.

Пользователь подтвердил контролируемый AllData-тест в `DebugObjC`. Crash guard глобально не снимать. Обработчики HRV, кислорода и температуры остаются закрытыми. SDK не обновлять, `Release` не менять. Чтение не запускать при подключении.

Проверка на ET488 2026-12-23: `DebugObjC` собрался, все 8 методов `NSString(Time)` доступны, AllData запустился без вылета, через 60 секунд был таймаут, записей сна не было, потому что тестировщик не спал в часах. Таймаут этим не считается решённым.

Причина таймаута по бинарнику `VPPeripheralManage`: AllData стартует со сна, `readDeviceSleepDataComplete` вызывает `readOneDayFiveOriginalData`, а завершение пятиминутного этапа идёт только из `handleOneDayAllFiveMinuteData` или `handleOneDayDailyData`. Пока эти обработчики отбрасывались, `readDeviceFiveDataComplete` и `readDeviceAllDataComplete` не вызывались. На время контролируемой синхронизации эти два обработчика теперь пропускаются, чтобы AllData мог перейти дальше. Вне синхронизации они снова отбрасываются. Повторная проверка таймаута на устройстве ещё не выполнена.

Конфигурация TestFlight: `Beta`, схема `TamyrFlow-Beta`, Archive = `Beta`. Флаги `TAMYRFLOW_BETA` и `-ObjC`. Версия Beta для следующей загрузки: `1.1.1` (25). Обычный `Release` остаётся сборкой 8 без `-ObjC`.

`-ObjC` подтягивает музыкальный код `DFUnits`: `DFAudioPlayer.o` использует `MPMediaQuery`, `MusicOfPhoneMode.o` использует `MPMediaItem`. Приложение эти API не вызывает. Для Beta в итоговый Info.plist добавлен `NSAppleMusicUsageDescription`. Разрешение программно не запрашивается. В VeepooBleSDK и JieLi-библиотеках MediaPlayer не найден.

Проверенные privacy-ключи, которые уже есть: Bluetooth, геолокация при использовании, HealthKit, фотогалерея для аватара. Камера в профиле не вызывается: аватар выбирается через `PhotosPicker`. Микрофон, контакты, календарь, motion, speech, tracking и local network в коде приложения и просмотренных SDK не найдены.

`-ObjC` подтягивает все Objective-C члены статических библиотек. Статические архивы в линковке TamyrFlow: `VeepooBleSDK`, `JL_BLEKit_NoDup.a`, `DFUnits`. `JLDialUnit`, `ABParTool`, `GRDFUSDK` и `ZipZap` — динамические framework. FMDB и MJExtension собираются из исходников target, поэтому `-ObjC` их состав не меняет.

Проверка символов без линковки Xcode, по определённым `_OBJC_CLASS_$_` в этих бинарниках:
- категория `NSString(Time)` найдена только в VeepooBleSDK;
- пересечений определённых ObjC-классов между `VeepooBleSDK`, `JL_BLEKit_NoDup.a` и `DFUnits` не найдено;
- у FMDB категории `NSString` нет;
- у MJExtension методы категории `NSString` имеют префикс `mj_`; устаревшие имена без префикса не совпадают с селекторами `NSString(Time)`;
- уже известный дубль классов JL_BLEKit / JLDialUnit по-прежнему обходится через `JL_BLEKit_NoDup.a`.

Фактическая линковка `DebugObjC` в Xcode на машине агента не выполнялась. Если сборка B остановится на duplicate symbol, сохранить текст ошибки линковщика.

## Автоматический мониторинг ET488, Beta 1.1.1 (17)

Измеряют сами часы. Приложение только включает мониторинг по действию пользователя и читает историю.

Два механизма SDK. Для одного показателя их не смешивать:

| | Пакеты переключателей | Список мониторинга |
|---|---|---|
| Когда | `autoMonitSwitchType == 0` | `autoMonitSwitchType != 0` |
| Методы | `veepooSDKSettingBaseFunctionType:settingState:completeBlock:` | `veepooSDKReadAutoMonitSwitchInfo:`, `veepooSDKSetAutoMonitSwitchWithModel:result:` |
| Интервал и расписание | нет | `timeInterval`, `minStepValue`, `startHour`…`endMinute` |

Значение `autoMonitSwitchType` у ET488 ещё не известно. Его показывает строка `autoMonitoring` отчёта. При `0` чтение списка никогда не вызывает колбэк, поэтому приложение его не запускает.

Пакеты переключателей (по бинарнику `2.2.69.15`):
- `deviceSwitchData`: типы до 20, индекс `тип - 1`. `deviceSwitchTwoData`: типы больше 20, индекс `тип - 20`. Байт `0` — функции нет, `1` — включено, `2` — выключено.
- Типы: пульс `5`, давление `6`, HRV `13`, PPG `17`, температура `24`. PPG `17` управляет и точным сном, поэтому его не менять.
- Чтение (`VPReadFunctionState`) возвращает сохранённый байт и ничего не отправляет. Часы присылают пакеты при подключении и после изменения.
- Запись копирует последний пакет и меняет один байт, поэтому остальные настройки сохраняются. Записи делать по одной: следующая должна взять пакет из ответа на предыдущую.
- Подтверждение — байт из ответа часов `0xB8`, а не факт вызова колбэка.
- Кислород (тип `1000`) только показывается: запись задаёт окно 22:00–08:00 и может убрать дневные измерения.

История пульса и температуры:
- `fiveMinute=0/0/0` — норма. `handleOneDayAllFiveMinuteData:` относится к старому протоколу `0xD1`. У ET488 `fiveProtocolType=5`, все показатели приходят в `handleOneDayDailyData:`.
- 817 строк = 241 + 288 + 288 пятиминутных блоков. Дни прочитаны полностью.
- Пульс лежит в `ppgs` и `ecgs`, температура (`temperatureType=5`) — в тех же дневных блоках. В SDK `2.2.121.15` других полей пульса в дневных блоках нет.
- Причины блоков без пульса в отчёте: `field_missing`, `all_zero`, `out_of_range`. `ofThemWithOxygenOrPressure` показывает блоки, в которых часы сохранили другой показатель, то есть были надеты.

Во время измерения из приложения автопульс ставится на паузу, только если он включён, и затем включается снова. Отметка о паузе сохраняется до ответа часов.

## Экран сна, Beta 1.1.1 (18)

- `parseSleepLine` в `2.2.69.15` возвращает по одной точке на каждые два байта `sleepLine`, индекс идёт подряд. Длительность точки — `onePointDuration` в секундах, по умолчанию 60.
- Гипнограмма строится из этих точек от `sleepTime`. Соседние одинаковые точки объединяются, неизвестные значения остаются пропусками. Если точек нет, показывается распределение по суммарным длительностям.
- Проценты фаз считаются от `sleepDuration`, как в `eyeMovementPercent` SDK. Бодрствование в проценты не входит.
- `SleepHistoryStore` хранит до 30 дней сна на аккаунт и часы и время последней успешной синхронизации сна. Открытие экрана AllData не запускает.

## Supabase

Клиент ходит в PostgREST напрямую. Миграции лежат в `supabase/migrations/`. Anon key не выполняет DDL. Секреты в документы и git не записывать.
