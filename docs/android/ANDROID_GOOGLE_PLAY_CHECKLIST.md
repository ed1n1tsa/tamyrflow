# Чеклист Google Play для TamyrFlow Android

Проверено 2026-12-30 по официальным страницам Google. Перед подачей перечитать те же страницы: сроки уже наступали в 2026 году.

## Обязательные требования

| Тема | Требование | Источник | Блокер |
| --- | --- | --- | --- |
| Target API | Новое приложение с 31 августа 2026 должно быть на API 36+ | [Target API](https://support.google.com/googleplay/android-developer/answer/11926878) | Да, demo SDK сейчас на 35 |
| 16 КБ | Приложение с `.so` должно поддерживать страницы 16 КБ. С 1 февраля 2027 обновление без этого не выпустят | [16 KB page sizes](https://developer.android.com/guide/practices/page-sizes) | Да, пока APK не проверен |
| AAB | Публикация через Android App Bundle | Play Console | Да |
| Подпись | Play App Signing, свой upload key. Не использовать keystore из demo | Play Console | Да |
| Bluetooth | `BLUETOOTH_SCAN`, `BLUETOOTH_CONNECT`; геолокация только если она реально нужна | [Bluetooth permissions](https://developer.android.com/develop/connectivity/bluetooth/bt-permissions) | Да, если запросить лишнее |
| Foreground service | Тип `connectedDevice`, разрешение и декларация с видео подключения внутри приложения | [FGS](https://support.google.com/googleplay/android-developer/answer/13392821) | Да, если будет фоновая связь |
| Health declaration | Форма Health apps обязательна. TamyrFlow попадает в Activity and Fitness и Sleep Management | [Health apps declaration](https://support.google.com/googleplay/android-developer/answer/14738291) | Да |
| Медицинские обещания | Не заявлять диагностику и лечение. Нужен дисклеймер, если функция выглядит медицинской | [Health Content](https://support.google.com/googleplay/android-developer/answer/16679511) | Да |
| Privacy policy | Публичный URL, не PDF, доступен без гео-ограничения | Та же политика health | Да |
| Data safety | Для closed/open/production заполнить сбор данных, включая показатели здоровья | [Data safety](https://support.google.com/googleplay/android-developer/answer/10787469) | Да, кроме чисто internal testing |
| Удаление аккаунта | Путь внутри приложения и веб-ссылка для запроса удаления | [Account deletion](https://support.google.com/googleplay/android-developer/answer/13327111) | Да |
| Тестовые треки | Internal, затем closed, затем production | Play Console | Нет, это порядок выпуска |

## Что подготовить до closed testing

- Политика конфиденциальности на русском, казахском и английском, с составом данных часов и Supabase.
- Текст «не медицинское изделие».
- Экран удаления аккаунта, который вызывает существующий `delete_own_account`.
- Веб-страница запроса удаления с именем приложения.
- Декларация Health: пульс, SpO2, температура, давление, шаги, сон, HRV. Стресс не декларировать как функцию, пока он не подтверждён.
- Data safety: аккаунт, показатели здоровья, данные устройства. Продажи данных нет.
- Видео: пользователь выдаёт разрешение Bluetooth, выбирает часы в приложении, видит синхронизацию.
- Отчёт 16 КБ по итоговому AAB.
- Release-сборка с R8.

## Потенциальные блокеры

1. Target 36 не проверен с текущим AAR.
2. 16 КБ не проверен на собранном приложении, хотя файлы SDK выровнены.
3. Право на SDK: README ограничивает скачивание партнёрами, при этом в репозитории Apache-2.0.
4. Нет политики конфиденциальности и веб-удаления аккаунта в материалах этого аудита. Наличие страниц нужно проверить отдельно, в этом задании сайт не аудировался.
5. Фоновый foreground service могут отклонить без видео и без понятного пользовательского сценария.
6. Давление и HRV легко прочитать как медицинское заявление. Тексты должны говорить об отображении данных часов.
7. Demo запрашивает лишние разрешения. Их копирование даст отказ по минимально необходимому доступу.
