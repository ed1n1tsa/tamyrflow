# Аудит Android SDK Veepoo

Дата аудита: 2026-12-30. Физический Android-телефон и часы в этой среде недоступны. Команды BLE не выполнялись. Ни одна функция не подтверждена на Android + ET488.

## Что анализировалось

| Источник | Точное значение |
| --- | --- |
| Репозиторий | `https://github.com/HBandSDK/Android_Ble_SDK` |
| Commit SHA | `ff61e0fc43d0a445cb9e64a6f02905b3110cfbfc` |
| Дата коммита | 2026-12-30 15:38:57 +0800 |
| Сообщение | Оптимизация demo и демо напоминания о молитве |
| Wiki | `VeepooSDK-Android-API-Document`, правка 2026-10-27, версия документа 1.4.5 |
| iOS-эталон | TamyrFlow `fb2f14fd1b0821744015ae24552342c4db3252ba`, VeepooBleSDK 2.2.69.15 |

SDK клонирован во временный каталог вне репозитория TamyrFlow. В iOS-репозиторий библиотеки не копировались.

## Версии: README не совпадает с файлами

| Место | Что написано | Что лежит в репозитории |
| --- | --- | --- |
| `README.md` и `README_EN.md`, блок зависимостей | `vpprotocol_2.x.xx.xx.aar` | `android_sdk_source/jar_core/vpprotocol-2.4.02.15.aar` |
| Пример `build.gradle` в тех же README | `vpprotocol-2.3.63.15.aar` | Тот же файл `2.4.02.15` |
| Wiki, раздел Import SDK | `vpprotocol-2.3.55.15.aar` | Тот же файл `2.4.02.15` |
| `android_sdk_source/readme.md` | `Version:2.3.63.15` | Файл протокола новее этой строки |
| Bluetooth-библиотека | `vpbluetooth-1.20.aar` | Имя файла совпадает |
| Demo `app/libs` | Те же имена, что в `jar_core` | `vpprotocol-2.4.02.15.aar`, `vpbluetooth-1.20.aar` |

Для разработки брать версии из имён фактических AAR, затем ещё раз сверить контрольную сумму перед фиксацией зависимости. Строку README не считать версией поставки.

Публичные методы ниже сняты `javap` с `classes.jar` внутри `vpprotocol-2.4.02.15.aar`. Это подтверждение публичного API этой сборки, не подтверждение ответа часов.

## Обязательные и необязательные библиотеки

Обязательные по README и demo:

- `vpprotocol-2.4.02.15.aar`
- `vpbluetooth-1.20.aar`
- `gson-2.2.4.jar` либо совместимый Gson. Demo исключает транзитивный Gson.
- JieLi: `JL_Watch_V1.13.1_11214-release.aar`, `jl_rcsp_V0.7.2_527-release.aar`, `jl_bt_ota_V1.10.0_10931-release.aar`, `BmpConvert_V1.6.0_10604-release.aar`
- `abpartool-release.aar` — README помечает как обязательный для протокола Bluetrum
- Nordic: `no.nordicsemi.android:mcumgr-core:2.7.4`, `mcumgr-ble:2.7.4`, `scanner:1.4.2`
- `androidx.localbroadcastmanager:localbroadcastmanager:1.1.0`

Необязательные для Goodix OTA, для ET488 с `CPUType=1` на iOS не требуются, пока Android-диагностика не покажет другой тип чипа:

- `libble-0.5.aar`, `libcomx-0.5.jar`, `libdfu-1.5.aar`, `libfastdfu-0.5.aar`

Карта AMap в demo есть. Для MVP TamyrFlow она не нужна: GPS-маршрут не входит в обязательный первый объём. Не подключать AMap, пока нет отдельного решения по GPS и ключам.

`android_sdk_source/readme.md` требует Kotlin, если версия jar_core не ниже 2.1.38.15. Фактический протокол 2.4.02.15 этому условию удовлетворяет. Demo собирается с Kotlin 2.1.0.

## Нативные библиотеки и ABI

В `jniLibs` есть:

- `arm64-v8a`: `libnative-lib.so`, `libopus.so`, `libopusJni.so`
- `armeabi-v7a`: те же три
- `x86_64` и `x86`: только `libnative-lib.so`

Внутри `JL_Watch_V1.13.1_11214-release.aar` есть `libjl_fatfs.so` и `libjl_pack_format.so` для arm64-v8a, armeabi-v7a, x86 и x86_64.

Demo ограничивает ABI: `armeabi-v7a` и `arm64-v8a`.

Проверка `readelf -lW` на arm64: у `libnative-lib.so`, `libopus.so`, `libopusJni.so`, `libjl_fatfs.so` и `libjl_pack_format.so` сегменты `LOAD` выровнены на `0x4000` (16 КБ). Это выравнивание файлов SDK. Совместимость готового APK с устройством 16 КБ этим не доказана: её проверяют после сборки приложения. С 1 февраля 2027 Google Play не примет обновление без поддержки 16 КБ, если приложение содержит native-код. Источник: [Support 16 KB page sizes](https://developer.android.com/guide/practices/page-sizes), страница обновлена 2026-12-09.

`armeabi-v7a` для публикации на современные телефоны не обязателен. Оставить `arm64-v8a`. 32-битный ABI добавлять только если появится тестовый телефон без arm64.

## Манифест, minSdk, target, AGP

| Параметр | Факт |
| --- | --- |
| Манифест `vpprotocol` | `minSdkVersion=21` |
| Манифест `vpbluetooth` | `minSdkVersion=19`, есть `BLUETOOTH` и `BLUETOOTH_SCAN` |
| Demo | `minSdkVersion 24`, `compileSdkVersion 35`, `targetSdkVersion 35` |
| Demo AGP | `com.android.tools.build:gradle:8.6.1`, комментарий: AGP 8.6 нужен для compileSdk 35 |
| Demo minify | `minifyEnabled false` |
| Протокол AAR | есть consumer `proguard.txt` |

Google Play с 31 августа 2026 требует для нового приложения target API 36. Источник: [Target API level requirements](https://support.google.com/googleplay/android-developer/answer/11926878), прочитано 2026-12-30. Demo на target 35 этому требованию не соответствует. Поднимать target до 36 нужно в приложении TamyrFlow и проверять SDK уже на этой цели. Совместимость `vpprotocol-2.4.02.15` с target 36 и AGP новее 8.6.1 в этом аудите не собиралась: Android-сборки не создавались.

Рекомендуемый minSdk для TamyrFlow: 26. Это выше минимума demo и покрывает каналы уведомлений. Итоговый minSdk зафиксировать после первой сборки demo-зависимостей. Ниже 24 не опускаться: так собран официальный demo.

## Разрешения demo, которые нельзя копировать целиком

Demo объявляет `ACCESS_BACKGROUND_LOCATION`, `READ_PHONE_STATE`, `ANSWER_PHONE_CALLS`, грубую и точную геолокацию, `BLUETOOTH_SCAN` с `neverForLocation`. Для поиска часов на Android 12+ достаточно `BLUETOOTH_SCAN` и `BLUETOOTH_CONNECT`. Геолокацию не запрашивать, если сканирование не используется для определения места. Фоновое местоположение для связи с часами не нужно.

Demo содержит foreground service типа `connectedDevice`. Для публикации этот тип потребует декларации в Play Console и видео подключения из приложения. Источник: [Foreground service requirements](https://support.google.com/googleplay/android-developer/answer/13392821).

## R8

Consumer-правила протокола сохраняют JNI Opus и часть AI-классов. Demo release собран без минификации. TamyrFlow должен пройти отдельную release-сборку с R8 и сохранить классы SDK, callback и JNI. Успех debug-сборки не считается проверкой release.

## Инициализация и порядок подключения

Подтверждено README, wiki и наличием методов в `VPOperateManager`:

1. `VPOperateManager.getInstance()` / `getMangerInstance(applicationContext)`.
2. `init(context)` один раз. Wiki: все вызовы только после init.
3. `startScanDevice`.
4. `connectDevice(mac, connectResponse, notifyResponse)`.
5. После успешного `bleNotifyResponse` — `confirmDevicePwd`.
6. Затем `syncPersonInfo`.
7. `registerConnectStatusListener` wiki советует ставить после успешного подключения.
8. `registerBluetoothStateListener` можно ставить в любом состоянии.

`IBleWriteResponse` со статусом успеха означает только то, что команда дошла до устройства. Wiki прямо говорит: успешная отправка не означает, что данные вернутся. Завершение синхронизации считать только по callback данных и `onReadOriginComplete` / аналогу, с таймаутом.

Устройство не поддерживает параллельные долгие операции. README, note 4.

Пароль по умолчанию в wiki: `0000`. iOS тоже использует пароль SDK по умолчанию и не хранит его. На Android пароль не сохранять, пока диагностика не покажет другой пароль этих часов.

`confirmDevicePwd` одновременно выставляет 12/24-часовой формат и может передать время. Это изменение настройки часов. Включать его только как обязательный шаг авторизации SDK, не как повторную перезапись пользовательских настроек при каждом reconnect. Нужно ли слать время при каждом подключении — проверить на устройстве: без синхронизации времени метки истории могут разъехаться с iOS.

## Флаги, которые нельзя переносить с iOS числом

После пароля Android отдаёт `FunctionDeviceSupportData` и сохраняет признаки в `VpSpGetUtil`. Соответствия, которые нужно снять с ET488 на Android:

| Смысл | Android | iOS, уже снято | Статус для ET488 на Android |
| --- | --- | --- | --- |
| Дни хранения | `getWatchday()` / wiki `watchDataDayNumber` | `saveDays=3` | Требует проверки |
| Протокол сырых данных | `getOriginProtcolVersion()`, `VpSpGetUtil.getOriginProtocolVersion()` | `fiveProtocolType=5` | Требует проверки. Имена разные |
| Точный сон | `getPrecisionSleep()`, `getSleepTag()` | `sleepType=1` | Требует проверки |
| HRV | `getHrvFunction()`, `getHrvType()`, `getAllDayHrvFunc()` | `hrvType=3`, окно не на весь день | Требует проверки |
| Стресс | `getStress()`, `getStressType()`, `isSupportStress()` | `stressType=0` | Требует проверки |
| Спорт | `isSupportSportModel()`, `getSportModel()`, `getMultSportModel()` | Меню тренировок есть на часах | Требует проверки |
| Чип | `getCpuType()`, `isJieLiDevice()` | `CPUType=1` | Требует проверки |
| Температура | `getTemperatureType()`, `isSupportReadTempture()` | На iOS температура читалась | Требует проверки |

Wiki для `stressType` пишет только «Stress type» и не даёт расшифровку «0/1 = не поддерживается». Эту iOS-семантику на Android не переносить, пока производитель не подтвердит её для Android-поля.

## Методы, которые есть в AAR 2.4.02.15

Подтверждено публичным API:

- Шаги сейчас: `readSportStep` → `SportData` (`step`, `dis`, `kcal`, `calcType`).
- История: `readAllHealthData`, `readAllHealthDataBySettingOrigin`, `readOriginData`, `readOriginDataBySetting`, `readOriginDataFromDay`, `readOriginDataSingleDay`.
- Для протокола 3 и 5 wiki требует `IOriginData3Listener`. Интерфейс есть в AAR: `onOriginFiveMinuteListDataChange`, `onOriginHalfHourDataChange`, `onOriginHRVOriginListDataChange`, `onOriginSpo2OriginListDataChange`.
- `IOriginData3Listener` в этой сборке расширяет `IOriginProgressListener`, не `IOriginDataListener`. Wiki пишет про наследование от `IOriginDataListener`. Ориентироваться на сигнатуру AAR.
- Сон: `readSleepData`, `readSleepDataFromDay`, `readSleepDataSingleDay`, `readSleepDataBySetting`. Классы `SleepData` и `SleepPrecisionData`.
- Температура отдельно: `readTemptureDataBySetting`. Имя метода с опечаткой производителя сохранено.
- HRV отдельно: `readHRVOrigin`, `readHRVOriginBySetting`, listener `onHRVOriginListener`. Поля `HRVOriginData`: `date`, `mTime`, `hrvValue`, `rrValue`, `rate`, `hrvType`.
- Ручные измерения: `startDetectHeart`/`stopDetectHeart`, `startDetectSPO2H`/`stopDetectSPO2H`, `startDetectTempture`/`stopDetectTempture`, `startDetectBP`/`stopDetectBP`.
- Спорт: `readSportModelOrigin`, `readSportModelState`, `startSportModel`, `startMultSportModel`, `stopSportModel`, `readSportDataCrc`, `setSportControlInfo`, `readSportControlInfo`.
- Стресс-измерение: `startDetectPressure`/`stopDetectPressure`. Wiki 1.4.0 называет это Pressure (Stress), диапазон значения 0–100. Это не артериальное давление: давление читается через `startDetectBP`.
- Очистка: `clearDeviceData`. В TamyrFlow не вызывать.

`readSportStep` возвращает текущий дневной итог, не пятиминутный интервал. Wiki: расстояние в км, калории в ккал, перед чтением нужен `syncPersonInfo`, потому что расчёт зависит от роста.

## Сон в документации

`SleepData.sleepLine`:

- обычный сон: символ = 5 минут, `0` лёгкий, `1` глубокий, `2` пробуждение;
- точный сон: символ = 1 минута, `0` глубокий, `1` лёгкий, `2` REM, `3` бессонница, `4` пробуждение.

iOS `SleepStage` использует ту же карту точного сна. Обычную карту Android нельзя рисовать правилами точного сна. Стадии не достраивать, если `sleepLine` пустой.

## HRV: API есть, выдача на чужих устройствах уже ломалась

Класс и методы есть в AAR. Wiki описывает callback списка HRV после чтения дня при `IOriginData3Listener`.

Открытый issue [#29](https://github.com/HBandSDK/Android_Ble_SDK/issues/29): разработчики пишут, что `readHRVOriginBySetting` и чтение origin не вызывают HRV-callback. Ответа производителя в issue нет. Комментарий пользователя, что HRV может требовать другую поставку SDK, производителем не подтверждён.

Для ET488 на Android HRV остаётся статусом «требует проверки». Диапазон iOS 1–210 на Android не применять, пока не сняты реальные `hrvValue`. `hrvValue` не называть RMSSD или SDNN: публичный Android API единицу и формулу не документирует. Поле `rrValue` существует. Приходят ли RR с ET488 — неизвестно.

## Стресс

В апреле 2025 представитель в issue [#23](https://github.com/HBandSDK/Android_Ble_SDK/issues/23) написал, что определение стресса через API не поддерживается и доступно только на устройстве. Позже wiki 1.4.0 и AAR 2.4.02.15 содержат `startDetectPressure` с диапазоном 0–100 и поле `OriginData3.pressure`. Какое из двух утверждений верно для ET488, можно узнать только диагностикой. До неё карточку стресса не делать и из HRV стресс не считать.

## Issues, важные для интеграции

- [#41](https://github.com/HBandSDK/Android_Ble_SDK/issues/41): `readOriginDataSingleDay` в фоне даёт таймаут или пустые данные, помогает переключение Bluetooth. Фоновую синхронизацию нельзя считать надёжной без своей проверки.
- [#44](https://github.com/HBandSDK/Android_Ble_SDK/issues/44): на других часах `confirmDevicePwd` не отвечает. Пароль и notify проверять на ET488 отдельно.
- [#32](https://github.com/HBandSDK/Android_Ble_SDK/issues/32): часы не подключаются. Нужен свой журнал состояний, не только callback demo.
- [#34](https://github.com/HBandSDK/Android_Ble_SDK/issues/34): demo APK у пользователя не открывался. На demo APK из репозитория не опираться как на готовый тест.

## Лицензия

В репозитории лежит Apache License 2.0. Одновременно README говорит, что SDK доступен только партнёрским клиентам. До публикации нужно письменное подтверждение права использовать именно эту поставку в Google Play. Текст Apache в репозитории сам по себе это партнёрское ограничение не снимает.

В `app/build.gradle` demo записаны пароль и путь к keystore производителя. Эти значения в TamyrFlow не переносить и в документацию как рабочие секреты не включать.

## Чего этот аудит не сделал

- Не запускал demo и не подключал ET488 к Android.
- Не собирал приложение с target 36.
- Не проверял R8.
- Не читал каждый класс AAR: разобраны методы, нужные TamyrFlow.
- Не подтвердил, что Android MAC совпадёт с iOS `deviceAddress`.
