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

Наличие этих функций на конкретной модели ET488/E488 нужно читать с подключённых часов. В репозитории модель фигурирует как ET488.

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

Шаги и калории сейчас берутся realtime через `VPDataBaseOperation.veepooSDKGetStepData` (`Step` / `Dis` / `Cal`).

## Bluetooth

- SDK нельзя трогать до готовности UIKit/`CBCentralManager`: `BleService.configureSDKIfNeeded()` вызывается после первого кадра. Комментарий в коде: ранний вызов может уронить процесс.
- `VPPeripheralManage` назначается до data API.
- После verify приложение синхронизирует время, читает батарею и запускает опрос шагов. AllData и дамп сна на connect не запускаются.
- В фоне включён `bluetooth-central`, чтобы bonded-часы не будили приложение системным диалогом. Это описано в `Config/Info.plist`.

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

## Supabase

Клиент ходит в PostgREST напрямую. Миграции лежат в `supabase/migrations/`. Anon key не выполняет DDL. Секреты в документы и git не записывать.
