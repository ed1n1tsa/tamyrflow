# Исследование чтения точного сна с ET488

Дата: 2026-12-23. Интернет был доступен. Код приложения и версия SDK в этом шаге не менялись.

## Установленный SDK

Линкуется `VeepooBleSDK.framework` из корня репозитория.

| Поле | Значение |
|---|---|
| Строка версии в бинарнике | `2.2.69.15` |
| CFBundleShortVersionString | `0.0.0.1`, это не версия SDK |
| Тип бинарника | static archive |
| SHA-256 | `136fc38a1b85dae3e8920037b497f96752c00a3bb954da7778834a5db1f2aa57` |
| Xcode / SDK сборки | Xcode 16F6, iPhoneOS 18.5 |
| MinimumOSVersion | 9.0 |
| Дата сборки | в Info.plist нет |

Копия `Framework/VeepooBleSDK.framework` имеет версию `2.0.42.15` и в target не линкуется.

Зависимости TamyrFlow: FMDB и MJExtension собраны исходниками внутри проекта. Версии CocoaPods для них в репозитории не зафиксированы. Официальный demo подключает `FMDB` и `MJExtension` через CocoaPods без номера версии в Podfile.

## Официальные источники

- Репозиторий: https://github.com/HBandSDK/iOS_Ble_SDK
- API: https://github.com/HBandSDK/iOS_Ble_SDK/wiki/VeepooSDK-iOS-API-Document
- Demo сна: https://github.com/HBandSDK/iOS_Ble_SDK/blob/master/iOS_sdk_source/Demo/VeepooBleSDKDemo/VeepooBleSDKDemo/VeepooSDKViewControllers/VPTestSleepController.swift
- Issue про пустой `veepooSDK_readSleepData`: https://github.com/HBandSDK/iOS_Ble_SDK/issues/12

На master 2026-12-23 официальный бинарник в каталоге `2.2.XX.15` содержит версию `2.2.121.15`. Последний просмотренный коммит: `feat: V3版本设备数据读取接口，2.2.121.15` от 2026-12-18.

Публичный `VPAccurateSleepModel.h` локальной и официальной копий совпал по SHA-256. Это не означает, что бинарники одинаковы. Исправление `year`/`hour` в changelog официального репозитория не найдено. Обновление до `2.2.121.15` не выполнялось.

## Что проверено в приложении

- В конфигурациях `Debug` и `Release` флага `-ObjC` нет. Конфигурация `DebugObjC` добавляет `-ObjC` только для DEBUG-проверки. Официальный demo задаёт `-ObjC`.
- В SDK есть `NSString+Time.o` с методами `year` и `hour`. Своих таких категорий в TamyrFlow нет.
- `DateHandle` и `VPDateHandle` есть внутри Veepoo SDK. Отдельного класса `DateHandle` в коде TamyrFlow нет.
- `DFUnits` содержит `+[DFTime year:]`, не категорию `NSString`.
- Дубль JL_BLEKit / JLDialUnit уже обойдён через `JL_BLEKit_NoDup.a`.
- Crash guard подменяет разбор accurate-sleep и ловит исключения BLE callback. Пока он включён, основной TamyrFlow не может получить свежий сон этим путём.
- Swift вызывает SDK через module map. Отдельной ошибки типов в этом исследовании не найдено, кроме уже известных `cpuType` / `UInt`.

## Официальный пример

`VPTestSleepController` для accurate sleep читает базу SDK:

`VPDataBaseOperation.veepooSDKGetAccurateSleepData(withDate:andTableID:)`

Условие demo: `sleepType != 0 && sleepType != 2`. Для ET488 подтверждено `sleepType=1`.

База заполняется чтением данных устройства. Документация показывает `veepooSdkStartReadDeviceAllData`. TamyrFlow этот вызов отключил после вылетов.

## Минимальное тестовое приложение

Его можно сделать отдельно от TamyrFlow: тот же `VeepooBleSDK` `2.2.69.15`, FMDB, MJExtension, `-ObjC`, без crash guard. Сценарий: подключить ET488, выполнить официальный AllData, затем `GetAccurateSleepData`. Это единственный способ проверить гипотезу `-ObjC` и сам парсер, не рискуя основным приложением. В этой задаче такое приложение не создавалось и на устройстве не запускалось.

## Проверка `-ObjC`

A/B-тест на физическом iPhone выполнен 2026-12-23.

- `Debug` без `-ObjC`: все 8 методов `NSString(Time)` отсутствуют. `responds=NO`, `classMethod=NO`.
- `DebugObjC` с `-ObjC`: все 8 методов присутствуют. `responds=YES`, `classMethod=YES`. Приложение собралось и запустилось.
- Вывод: без `-ObjC` категория не попадала в приложение. Это подтверждённая причина отсутствия методов. Сам разбор сна с часов этим тестом ещё не запускался.

## Почему отдельная команда сна не читает часы

TamyrFlow назначает `VPPeripheralManage`. Публичный `veepooSDK_readSleepDataWithDayNumber:result:` наследуется от `VPPeripheralBaseManage`, где в SDK `2.2.69.15` метод пустой (`ret`). `VPPeripheralManage` его не реализует. Рабочая реализация есть только у `VPPeripheralAddManage`.

На текущем менеджере сон с часов читается через `veepooSdkStartReadDeviceAllData`, который первым вызывает внутренний `readOneDaySleepData`. После завершения сна SDK переходит к чтению пятиминутных данных и дальше по AllData. Обработчики HRV, кислорода, daily, температуры и пятиминуток crash guard продолжает отбрасывать.

Пользователь подтвердил этот путь для DEBUG-теста. Кнопка «Прочитать сон с часов» запускает AllData только в `DebugObjC` и только после проверок. Результат на ET488 ещё не получен.

Порядок проверки на iPhone:
1. Собрать ветку `cursor/watch-capability-diag-5c00` в конфигурации `Debug`.
2. Открыть Профиль → Настройки → Диагностика часов → Диагностика SDK.
3. Записать `responds` и `classMethod` для `year`, `month`, `day`, `hour`, `minute`, `changeTimeToMinute`, `differentValueWithOtherTime:`, `convertHexData`.
4. Скопировать диагностический отчёт.
5. Переключить Build Configuration на `DebugObjC`, очистить сборку, повторить те же шаги.
6. A/B-проверка методов уже выполнена. Для чтения сна использовать кнопку «Прочитать сон с часов» только в `DebugObjC`.

Как читать результат:
- В `Debug` методы отсутствуют, в `DebugObjC` присутствуют: гипотеза отсутствия категории без `-ObjC` подтверждается на устройстве.
- В обеих конфигурациях методы есть: категория уже попадает в сборку без `-ObjC`, прошлый вылет этим не объясняется.
- В обеих конфигурациях методов нет: `-ObjC` их не восстановил.
- Сборка `DebugObjC` не линкуется: сначала разобрать ошибку линковщика.

## План исправления

1. `-ObjC` подтверждён A/B-тестом. `Release` пока не менять.
2. Не снимать crash guard глобально и не разблокировать HRV и другие day-dump обработчики.
3. Проверка `DebugObjC` на ET488: AllData стартовал без вылета и через 60 секунд дал таймаут. Записей сна не было, тестировщик не спал в часах. Таймаут не считать решённым до повторной проверки. Для TestFlight подготовлена конфигурация `Beta`.
4. Не добавлять глобальные `year`/`hour` к `NSString`.
5. Не считать чтение локальной БД решением, пока база не заполняется данными часов.
6. SDK не обновлять.
