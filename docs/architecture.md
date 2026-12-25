# Архитектура uRunCalc

Документ для разработчиков: слои приложения, ключевые модули, хранение
состояния и тесты. Пользовательское описание — в [README](../README.md).

## Слои

- `lib/core/` — чистая логика без Flutter: рациональная арифметика, разбор
  выражений, форматирование времени и чисел, словарь строк, сохранение JSON.
- `lib/features/` — экраны и функции по режимам: калькулятор, Pace/Ultra,
  GPX, карта, Time, Info.
- `lib/widgets/` — переиспользуемые виджеты.
- `lib/theme/` — семантическая палитра интерфейса.
- `lib/print_table.dart`, `lib/print_table_office.dart`,
  `lib/core/office_*.dart`, `lib/features/pace/pace_split_print*.dart` —
  сборка PDF, Word и Excel для печати.
- `lib/core/print_file_saver*.dart` — сохранение готового файла на десктопе,
  через «Поделиться» на мобильных и скачивание/«Поделиться» на web.

## Точка входа и калькулятор

- `lib/main.dart` — точка входа и `CalculatorApp`; реэкспорт debug-хуков для
  тестов. `MaterialApp` зафиксирован на русской локали
  (`flutter_localizations`), поэтому встроенные виджеты, включая календарь,
  русские и неделя начинается с понедельника.
- `lib/features/calculator/calculator_page.dart` — переключение режимов,
  экран Simple и общая клавиатура.
- `lib/features/calculator/calculator_input_part.dart` — логика выражения.
- `lib/features/calculator/calculator_mode_bar.dart` — строка режимов.
- `lib/features/calculator/calculator_mode.dart` — порядок режимов:
  `Ultra`, `Pace`, `Time`, `Simple`, `Info`.
- `lib/features/calculator/calculator_keypad.dart`,
  `calculator_display.dart` — клавиатура и отображение выражения/истории.
- `lib/features/simple/expression_view.dart` — отрисовка выражений с дробями
  (`_ExpressionView`, `_DisplayParser`).

## Pace и Ultra

`lib/features/pace/pace_view.dart` — экран Pace/Ultra. Логика разложена по
`part`-файлам, чтобы сохранить доступ к приватному состоянию:

- `pace_table_part.dart` — таблица, строки и общая раскладка;
- `pace_table_cells_part.dart` — построение клеток и рядов;
- `pace_table_state_part.dart` — снимок, загрузка, сброс и изменение размера
  таблицы;
- `pace_values_part.dart` — вычисляемые значения, форматирование, подсветки;
- `pace_plan_part.dart` — плановые значения и пересчёт;
- `pace_input_part.dart` — ввод с клавиатуры, фокус, прокрутка к активной
  ячейке;
- `pace_calculator_part.dart` — верхний калькулятор Pace и таблица сплита;
- `pace_events_part.dart` — мероприятия, дистанции и правка клеток;
- `pace_settings_part.dart` — шестерёнка, вода и гели, коэффициенты,
  калибровка, кроссовки, колонки и фиксация строк;
- `pace_surface_part.dart` — диалог покрытия и переход к сравнению растров;
- `pace_weather_part.dart` — диалог погоды, ключи и переключение источников;
- `pace_environment_part.dart` — кэш окружения, время прибытия, даты и текст
  состояния на панели;
- `pace_toolbar_part.dart`, `pace_print_part.dart` — кнопки панели и печать;
- `elevation_chart_view.dart` — экран профиля трассы, `ElevationChartData` и
  открытие окна; модели и подписи — `elevation_chart_models.dart`, отрисовка —
  `elevation_profile_painter.dart` (метка активного резервного слота);
- `pace_mountain_part.dart` — горный режим, высоты и профиль;
- `pace_gels_part.dart`, `pace_gel_dialogs.dart` — гели и питание;
- `pace_nutrition_part.dart`, `pace_nutrition_dialog.dart` — расчёт воды и
  питания;
- `pace_keyboard.dart`, `pace_cells.dart` — клавиатура и интерактивные
  клетки.

Подсветка плана проверяет только чекпойнты и финиш, стартовая колонка не
сравнивается: позже начать — нормально. Для каждой колонки фактическое
плановое время прибытия сравнивается с лимитным, поэтому старт позже лимита
сдвигает чекпойнты и они краснеют, если не успевают к лимиту.

Чистая логика:

- `pace_calculations.dart` — дни, накопленное время, темпы, статусы плана,
  подсветка, сплит и раскладка с финишной точкой;
- `pace_table_data.dart` — неизменяемый снимок таблицы и JSON-формат;
- `pace_catalog.dart` — мероприятия и дистанции, встроенные стартовые
  таблицы GRUT T100 / Mad Fox VR / RWT MK180 / UTMB 177 и миграция
  `100M → VR`;
- `pace_state_codec.dart` — формат хранения Pace/Ultra: мероприятия,
  выбранная таблица, снимки таблиц и legacy-таблицы; при повышении версии
  схемы один раз добавляет недостающие встроенные мероприятия;
- `pace_state_controller.dart` — состояние Pace/Ultra без Flutter:
  переключение мероприятий и дистанций, сохранение снимков, добавление и
  удаление записей;
- `pace_normatives.dart` — разрядные нормативы по бегу;
- `pace_gels.dart` — простой, изо-, кофе- и свои гели, статистика и
  автоматическая раскладка;
- `pace_nutrition.dart` — нормы воды и питания, расход по весу, поправки на
  условия;
- `pace_prediction.dart` — прогноз темпа по Ригелю;
- `track_weather_backfill.dart` — догрузка архивной погоды для сводок без
  окружения: множитель по классам покрытия и погоде на время трека;
- `reference_tracks.dart` — личная модель по сохранённым трекам:
  плоская кривая, km-effort или очки выносливости, веса
  свежести/похожести, повышенный вес той же трассы, робастная подгонка и
  leave-one-out. Время трека приводится к покрытию, погоде и обуви так же,
  как темп. Пользователь выбирает одну из двух моделей
  (`PersonalModelSelection`): обычную (внутри неё km-effort против плоской
  выбирается парным LOO) или очки выносливости; `fitReferenceModel`
  возвращает оба варианта для сравнения. Для `endurance` свежий темп трека
  получается делением на средний множитель усталости его сегментов, а
  цель оценивается по дистанции, долям покрытия и средней сумме GAP;
  выбор хранится в `PersonalModelSelection` ключом
  `personal_model_selection_v1`, диапазон в подписи — 80-й перцентиль LOO;
- `endurance_model.dart` — для цели с сегментами маршрута и
  запланированными стоянками множители считаются по сегментам
  (`fatigueMultipliersBySegments`, `enduranceMovingForPlan`), а
  `PlanAnchor.endurance` сохраняет свежий темп и стоимость км для пересчёта
  последующих сегментов при смене стоянок;
- `plan_source.dart` — подпись источника плана;
- `pace_split_print.dart`, `pace_split_print_controller.dart` — PDF
  раскладки Pace.
- `lib/core/note_fit.dart` — строковая подготовка заметки ПП: привязка
  разделителя и мягкие переносы.

Клетка заметки в портрете подбирает шрифт по фактической ширине самого
широкого неделимого слова. `TextPainter` берёт стиль из `DefaultTextStyle`
и `MediaQuery.textScalerOf`, поэтому системный масштаб текста не «съедает»
запас: слово вроде «Вода» уменьшается, а не рвётся посередине. Размер ищется
бинарным поиском по реальным замерам, а не пересчётом из одного замера:
ширина глифов не масштабируется линейно из-за хинтинга. Диапазон — 6–19 px.

Если и 6 px мало, слово делится мягкими переносами (`\u00AD`) по упрощённым
правилам слогоделения (`Заправка` → `За`/`прав`/`ка`), а не по равным кускам.
Фрагменты не короче двух символов; слово, которое нельзя разбить без
однобуквенного хвоста, показывается целиком и уменьшается `FittedBox`.
Разделитель ` · ` перед точкой заменяется на неразрывный пробел, чтобы точка
не оставалась одна на строке. В ландшафте заметка однострочная и уменьшается
`FittedBox`.

В PDF таблицы (`lib/print_table.dart`) заметки ПП в заголовках колонок
проходят ту же подготовку через `layoutNoteLines`: разделитель привязан,
кегль заметки подбирается в пределах 6–11 pt по фактической ширине клетки,
а слово, не влезающее даже мелким шрифтом, дробится по слогам с дефисом.

Для Word (`.docx`) и Excel (`.xlsx`) `lib/print_table_office.dart` и
`lib/features/pace/pace_split_office.dart` собирают OOXML-пакеты через
`archive` и `xml` без внешних шаблонов. В обоих диалогах печати доступны
отдельные кнопки PDF, Word и Excel; ориентация и макет PDF учитываются, а
карта высот остаётся только в PDF. Файлы сохраняются через
`print_file_saver`: на десктопе — системный диалог, на мобильных и web —
«Поделиться» или скачивание.

## Обучение (тур)

Обучающий тур Ultra показывает полный путь от пустой дистанции до карты:

- `lib/features/tour/tour_controller.dart` — синглтон состояния: номер
  шага, текст, якоря, занятость, «последний шаг», подписки на «Далее» и
  «Пропустить»;
- `tour_anchor.dart` — виджет, который сообщает экрану свой прямоугольник;
  по нему оверлей вырезает «дырку» из затемнения;
- `tour_overlay.dart` — затемнение, подсветка, карточка с пояснением и
  кнопками. Ставится в `MaterialApp.builder` выше `Navigator`, поэтому
  перекрывает и диалоги, и полноэкранную карту; все нажатия вне карточки
  перехватываются;
- `tour_store.dart` — флаг «тур пройден», `tour_config.dart` — включение
  автозапуска (поднимается только в `main()`);
- `pace_tour_part.dart` — сценарий: знакомство (шаг 0, без затемнения) и
  17 шагов (копия, GPX, профиль, план, покрытие, погода, карта с подробным
  пояснением офлайн-кэша, уборка).

У каждого шага хранится снимок `PaceTableData`, трека и окружения. Кнопка
«Назад» закрывает открытые меню, диалоги и карту, восстанавливает снимок
предыдущего шага и запускает его заново; поэтому откат не оставляет
заполненных строк от будущих шагов. Шаг 15 с легендой покрытия показывается
без затемнения — видно весь профиль, а рамка только обводит легенду.

Тур не трогает настоящую T100: он добавляет мероприятие «Обучение» с
дистанцией «GRUT T100» на 6 ПП, заполняет её и удаляет вместе с треком при
завершении или пропуске. Окружение берётся из уже посчитанных данных
настоящей T100; если их нет (чистая установка, другой трек), используется
встроенный снимок `assets/tour/grut_t100_environment.json` — покрытие
IO LULC 2021 и погода на дату тура. GPX — из слота T100, иначе из
`assets/tour/grut_t100.gpx`. После уборки выбор возвращается на исходную
дистанцию. Шаги с меню и диалогами сами подписывают кнопку «Далее» на нужное
действие; сценарий запускает их программно, пользователь только листает шаги.

Для виджетных тестов есть подмены: `debugUltraTourAutostart`,
`debugUltraTourGpxContent`, `debugUltraTourEnvironmentJson`,
`debugMapTileCacheOverride` и
`debugParseTrackSynchronously`. Они отключают реальный ввод-вывод
(`rootBundle`, `path_provider`, изолят разбора), который не успевает за
виртуальным временем `pumpAndSettle`.

## GPX и высоты

- `lib/features/gpx/gpx_parser.dart` — разбор GPX;
- `gpx_import.dart` — импорт и подготовка трека;
- `parsed_track.dart`, `gpx_track.dart` — модель трека;
- `track_metrics.dart` — расстояния, скорости, сегменты;
- `elevation_profile.dart`, `elevation_segments.dart`,
  `elevation_format.dart` — профиль, D+/D− и форматирование. Для трека без
  `ele` профиль синтетический и ровный: он сохраняет диапазон километража
  для погодного графика, но не участвует в D+/D− и GAP;
- `dem_elevation.dart` — примерные высоты по рельефу: выборка точек, запрос
  Open-Meteo Elevation API и интерполяция на все точки трека;
- `track_elevation_dialog.dart` — предупреждение при импорте GPX без высот
  и чекбокс «Получить примерные высоты»;
- `checkpoint_matching.dart`, `checkpoint_names.dart` — сопоставление
  чекпойнтов из `wpt` и границ `trkseg`;
- `plan_math.dart` — GAP/Minetti, опоры плана и пересчёт;
- `track_store.dart` — файловое хранение треков;
- `track_parse.dart`, `track_parse_async.dart` — синхронный разбор и разбор
  в изоляте (`compute`), с fallback на web.

## Карта

- `lib/features/map/map_basemap.dart` — реестр подложек CyclOSM,
  OpenTopoMap, OSM Standard и «без подложки»;
- `track_map_data.dart` — модель трека, разбиение по `trkseg`,
  прореживание, маркеры, участки покрытия, bounds и `TrackMapPointInfo`
  для панели сведений о точке;
- `track_map_screen.dart` — полноэкранная карта, слои, подписи ПП, ручные
  метки, панель сведений о точке трека и линейка (по треку/по прямой);
  статические полилинии и маркеры кэшируются, live-слой и панель обновляет
  отдельный `ChangeNotifier`, а не `setState` всего экрана. Логика разложена
  по part-файлам: `track_map_live_part.dart` — GPS, история и панель сервиса,
  `track_map_layers_part.dart` — подложки, кэш тайлов, треки мероприятия и
  сохранение района, `track_map_markers_part.dart` — маркеры, подписи и их
  раскладка, `track_map_interaction_part.dart` — ручные метки, линейка и
  карточка точки, `track_map_sos_part.dart` — SOS-кнопка, запрос координат и
  диалог отправки, `track_map_panels_part.dart` — верхняя и боковая панели;
- `sos_message.dart` — чистое форматирование координат, текста SOS-сообщения и
  ссылки `sms:` для отправки;
- `live_checkpoint.dart` — выбор целевого ПП, стартовая зона (радиус
  150/200/300/400/500 м по расстоянию включения), якорь старта, общий темп
  гонки от якоря, текущий темп по окну, требуемые пейсы, ETA, форматирование
  и надпись бейджа цели (номер ПП, `С`/`Ф`);
- `live_position_source.dart` — абстракция GPS (только Android/iOS). На
  Android поток и последняя точка идут через нативный канал
  `uruncalc/live_gps` (`LocationManager`, GPS-провайдер, 8 с и 8 м).
  Fused-провайдер `geolocator` при выключенном Wi-Fi запускает поиск сетей и
  повторяет системный запрос о геолокации по Wi-Fi после отказа. На iOS —
  `geolocator` с профилем тренировки и без фоновых обновлений;
- `live_start_zone_monitor.dart` — абстракция фоновой геозоны старта и
  платформенный канал `uruncalc/live_start_zone`; на Android это
  `GeofencingClient` + `LiveStartZoneReceiver`, на iOS — регион-мониторинг
  `CLLocationManager`; событие выхода сохраняет якорь в нативных prefs,
  который Dart забирает при возврате (`takePendingAnchor`);
- `live_location_store.dart` — сохранение включённого сервиса, ручной цели,
  радиуса стартовой зоны и якоря старта по id трека
  (`track_live_location_v1`, поля опциональны для старых записей);
- `live_history_store.dart` — последние измерения для текущего темпа
  (`track_live_history_v1`, окно 20 минут, до 5 треков); долгие паузы
  историю принудительно не очищают, точки уходят по скользящему окну;
- `live_location_panel.dart` — раскрытая панель и свёрнутая строка сервиса
  локации, включая состояние «Ожидание старта»;
- `track_color_scale.dart` — цвета треков по длине;
- `main_track_style.dart` — режимы «цвет / подъём / покрытие» и границы
  перекрытий;
- `manual_coverage_mark.dart`, `manual_coverage_overlay.dart` — ручные метки
  и оверрайды покрытия;
- `map_tile_cache*.dart` — файловый кэш тайлов, offline-first провайдер
  (`OfflineFirstTileProvider` / `OfflineTileLoader`) и защищённый район.
  Кэш отдаётся сразу при любом возрасте; устаревший тайл обновляется в фоне
  условным запросом, ошибки сети оставляют старый файл. `PinnedMapRegion`
  общий для всех подложек (старый `sourceId` в манифесте игнорируется) и
  защищает как уже загруженные, так и будущие тайлы внутри района. Запись
  без `flush`, `.part` удаляются при `prune()`, полный `prune()` — не чаще
  раза в неделю; `countCachedTiles` считает тайлы района по всем подложкам
  для сообщения после сохранения.

## Погода, покрытие и калибровка

- `environment_data.dart` — настройки, сэмплы погоды, участки покрытия,
  снег, броды, множители и подробная сводка `WeatherOutlook` (дни до старта,
  день/ночь старта). В `EnvironmentData` также хранится фактический оператор
  погоды `weatherSourceLabel`: он может отличаться от выбранного источника,
  если сработал резервный;
- `environment_factors.dart` — влажность почвы, мокрость, грязь, покрытие,
  обувь, жара, снег, корка после оттепели, лёд озера и зимнее болото;
  `effectiveSnowDepth` общая для снега и класса обуви; `wetnessSnowThresholdM`
  плавно (через ±1 °C) задаёт порог 2/5/10 см по температуре прошлых дней
  и дня гонки для `snowExcludesWetness`; `snowExcludesGrass` отключает
  фактор травы при снеге >10 см;
- `environment_sampling.dart` — отбор погодных точек и точек классификации;
- `environment_service.dart` — сборка OSM + растра + погоды + множителей,
  оценка льда на водном участке и сравнение источников на треке; при
  снеге выше порога влажности не создаёт `mud` из мокрой почвы, при снеге
  >10 см обнуляет фактор травы, подставляет снежный класс обуви; кэши OSM,
  покрытия и погоды до 8 вариантов,
  чтобы смена кроссовок/источника не повторяла запросы; ключ погоды
  округляется до часа, OSM и растр дополнительно читаются с диска. Погодные
  результаты кэшируются отдельно по источнику: переключение Open-Meteo ↔
  Visual Crossing не сбрасывает уже скачанные данные;
- `environment_disk_cache*.dart` — файловый кэш сырых ответов OSM и растров
  по сигнатуре точек (`environment_network_cache/`, TTL и лимит файлов);
- `environment_cache_codec.dart` — JSON-формат этих ответов;
- `environment_cache.dart` — кэш посчитанного окружения; у Ultra и Pace
  раздельные ключи `environment_cache_v4_ultra` / `_pace`, старый общий
  `environment_cache_v4` читается как legacy; ключ включает источник погоды
  и отпечаток планового времени прибытия (дистанции ПП + план или лимиты),
  поэтому возврат к ранее использованному источнику восстанавливается без
  сети, а после расчёта плана старые сэмплы не подставляются;
- `ice_estimate.dart` — оценка льда: точка, FDD, толщина, диапазон и снег;
- `ice_provider.dart` — NASA POWER: суточный архив с октября до старта,
  устойчивый ледостав и FDD; для будущей даты добавляет прогноз
  Open-Meteo и считает общий FDD;
- `weather_provider.dart` — фасад провайдеров погоды; общие типы, исключение и
  интерполяция — `weather_core.dart`, Open-Meteo — `open_meteo_provider.dart`,
  Visual Crossing — `visual_crossing_provider.dart` (прореживает точки и
  считает `queryCost`);
- `weather_fallback_provider.dart`,
  `weather_supplement_provider.dart`, `met_no_provider.dart`,
  `meteoblue_provider.dart`, `weather_summary.dart` — резервные данные,
  дополнение снега и почвы из Open-Meteo, MET Norway (yr.no) и meteoblue,
  сводки, подробная сводка из уже загруженного часового ряда, направление
  ветра и интерполяция погоды по соседним сэмплам; `WeatherFetchResult`
  сообщает `sourceLabel` — оператора, который реально отдал сэмплы, поэтому
  при переходе на резерв профиль не приписывает данные выбранному источнику;
  meteoblue считает кредиты `MB-Credits-Accounted`; `forecastDays` считается
  до времени прибытия без ручного потолка в семь суток — API сам обрезает
  ответ до доступного горизонта, а недостающие сутки закрывает Open-Meteo;
- `start_time_zone_resolver.dart` — пояс стартовой точки через Open-Meteo
  (`timezone=auto`): один запрос, из него сохраняются смещение и IANA-имя.
  Прогнозный endpoint используется для свежих дат, архивный — для старых;
  при отказе пробуется второй. Повторно для тех же координат и даты пояс не
  запрашивается;
- `race_time.dart` — чистая логика стенного времени гонки: `raceUtcFromLocal`,
  `raceLocalFromUtc`, `wallClockMs` и подпись смещения. Для IANA-имени пояса
  используются правила `package:timezone`, поэтому смещение считается на дату
  гонки с учётом перехода на летнее время. `EnvironmentSettings` хранит
  `startWallMs`, `startOffsetMinutes`, `startZoneId`, `startZonePointKey` и
  `startOffsetKey`; старые таблицы без них читаются как «пояс устройства».
  Если пояс для точки уже известен, смена даты/времени пересчитывает смещение
  локально и не ходит в сеть;
- `weather_comparison.dart`, `weather_comparison_screen.dart` — разовое
  сравнение источников для одной точки: сервис параллельно опрашивает
  провайдеров, экран показывает таблицу «показатель + источник», точку можно
  задать стартом, километром трека или тапом по карте, а дата сравнения
  независима от даты гонки. Ошибки источников показываются отдельно и не
  подменяются резервным прогнозом;
- `weather_chart.dart`, `weather_graph_view.dart` — второй вид погоды в
  профиле трассы: оси и символы WMO, часовые столбики осадков, ночные участки
  по положению солнца, painter панелей (температура, осадки, почва со снегом,
  ветер) и общая ось километров/времени. Название источника погоды
  подписывается в свободном углу панели температуры. Влажность почвы под
  морозом и снегом глубже 1 см, а в оттепель 0…+10 °C — глубже 10 см,
  скрывается; если скрыт весь участок, панель отдаётся снегу. Чистая логика
  отделена от painter'а и покрыта unit-тестами;
- `weather_source_label.dart` — названия источников для интерфейса: строка
  влияния погоды в профиле и подпись на графике. Если сводка помнит
  фактический оператор, показывается он, иначе — выбранный в настройках;
- `weather_settings_store.dart` — ключи Visual Crossing и meteoblue, дневная
  квота Visual Crossing и годовая квота кредитов meteoblue
  (`visual_crossing_api_key_v1`, `meteoblue_api_key_v1`, `weather_quota_v1`,
  `meteoblue_quota_v1`) отдельно от таблицы;
- `nasa_power_provider.dart` — резервный источник погоды;
- `osm_provider.dart` — Overpass с зеркалами и backoff, резервный OSM API;
  битое зеркало (HTTP 200 с HTML или пустым `elements`) не обрывает цепочку,
  а OSM API дробит слишком большие и переполненные рамки и отбрасывает
  неотносящиеся к покрытию объекты. Озёра-мультиполигоны
  (`type=multipolygon`) собираются из внешних колец: Overpass отдаёт
  геометрию членов, OSM API догружает `/relation/{id}/full`;
- `raster_coverage.dart` — контракт растрового кандидата;
- `raster_sources.dart` — реестр источников (id, версия, вес, атрибуция),
  выбор хранится в настройках дистанции;
- `cog_tile_reader.dart` — общее чтение COG по HTTP Range, выбор обзорного
  уровня и пересчёт WGS84 → UTM; им пользуются IO LULC, JRC и LC100.
  Тесты `cog_tile_reader_test` собирают маленький GeoTIFF
  (`test/support/tiff_builder.dart`) и отдают его через Range-клиент
  (`test/support/range_http_client.dart`), включая обзоры, UTM и
  planar-патч;
- `worldcover_provider.dart`, `io_lulc_provider.dart`, `io_lulc_tile.dart` —
  ESA WorldCover 2021 и IO LULC 2021; WorldCover использует общий
  `CogTileReader` с границами 3-градусного тайла;
- `copernicus_lc100_provider.dart` — LC100 2019 с Zenodo, третий источник
  только по явному выбору (`defaultComparisonSources` его не содержит);
- `jrc_water_provider.dart`, `jrc_water_tile.dart` — водный слой JRC GSW
  2020 (только сравнение, не множители темпа);
- `raster_comparison.dart`, `raster_comparison_screen.dart` — статистика по
  длине трека, расхождения и отдельный экран сравнения;
- `factor_profile.dart`, `factor_profile_screen.dart` — профиль
  коэффициентов и его редактор; версия 4 хранит уточнённые стартовые
  коэффициенты покрытий и мигрирует старые значения по умолчанию,
  сохраняя пользовательские правки;
- `calibration.dart`, `calibration_store.dart` — личные треки и
  коэффициенты: вид трека (`CalibrationTrackKind.asphalt`/`trail`), разбор
  покрытий, снежные корзины и усталость. Сводки лежат в
  `calibration_tracks_v2`; старые `calibration_tracks_v1` со сценариями
  читаются и мигрируют (`city → asphalt`, остальные → `trail`). При импорте
  ровный темп нормализуется по `SurfaceRun.factor` (покрытие, мокрость,
  снег с урбанизацией и укаткой) и хранит `env` в агрегатах; трейл без
  разбора получает класс `unknown` и `classifiedShare = 0`. Снежные
  наблюдения (`snowBins`) собираются со всех трейловых треков и калибруют
  `SnowProfile.tempCoeff` с гладким усреднением узлов без данных
  (`CalibrationSnowCurve`); также считается усталость (`fatiguePct`,
  начало/конец трека после поправки на условия), вычитается из снежных
  корзин и сохраняет однородные сегменты трека (`CalibrationSegment`:
  условия, нормированное время, отдых). `CalibrationEngine.fit` принимает
  `CalibrationTrackSelection`: асфальтовый эталон и треки по каждому
  покрытию; без явного выбора берёт все подходящие. В
  `calibration_store.dart` также выбор личной модели
  (`personal_model_selection_v1`); ручные результаты (`referenceOnly`)
  старых версий в коэффициентах не участвуют;
- `snow_curve_chart.dart` — карточка снежной кривой с переключением
  температуры/глубины;
- `personal_tracks_screen.dart` — экран «Личные треки»: сверху переходы в
  калибровку и личную модель, ниже разделы «Асфальт» (ручной ввод или GPX)
  и «Трейл» (GPX с разбором OSM/WorldCover, доли покрытий, повторный
  разбор). `personal_track_source_store*.dart` хранит исходный GPX только
  для неразобранных треков: файл в каталоге приложения на нативе, память
  на web; удаляется после успешного разбора или удаления трека.
- `calibration_screen.dart` — «Калибровка коэффициентов окружения»:
  эталон-асфальт и списки подходящих треков по каждому найденному
  покрытию с галочками, снежная кривая, расчёт и применение;
- `endurance_model.dart` — модель очков выносливости: усталостная кривая
  по отрезкам 3–5 км (`buildFatigueCurve`), сводка по условиям
  (`buildConditionPaceBreakdown`), симуляция (`simulateEndurance`),
  средний множитель усталости (`averageFatigueMultiplier`) и оценка для
  однородной цели. Подключена как кандидат личной модели `endurance`;
  подробности — в [docs/endurance-model.md](endurance-model.md);
- `personal_model_screen.dart`, `personal_model_selector.dart` — экран
  личной модели: список загруженных треков с галочкой участия и DNF,
  похожесть и исключение выбросов; переключатель двух моделей с короной у
  рекомендуемой (`recommendedPersonalModel` в `reference_tracks.dart`,
  рисованная корона — `lib/widgets/crown_icon.dart`, на узком экране
  сегменты складываются вертикально);
- `track_location_provider.dart` — определение места старта.

## Time и Info

- `lib/features/time/time_view.dart` — экран Time;
- `lib/features/time/time_calculator.dart` — разбор дат и времени, разница,
  сдвиг и длительности;
- `lib/features/info/info_view.dart` — экран Info.

## Общие модули

- `lib/core/rational.dart` — точная рациональная арифметика `Rational`;
- `lib/core/expression_parser.dart` — `ExpressionParser` и `EvalResult`,
  инженерные функции;
- `lib/core/persisted_json_store.dart` — сохранение состояния с debounce,
  последовательной записью и версией схемы; повреждённая строка сохраняется
  рядом как `<key>_corrupt`;
- `lib/core/app_reload.dart` — пересоздание дерева экранов после
  восстановления данных;
- `lib/core/app_strings.dart` — словарь текстов интерфейса с русскими
  значениями по умолчанию;
- `lib/core/time_math.dart` — форматирование и разбор времени, длительности
  и десятичных чисел;
- `lib/core/key_labels.dart` — словесные подписи клавиш для screen reader;
- `lib/core/value_format.dart` — форматирование чисел и истории;
- `lib/widgets/lazy_indexed_stack.dart` — ленивое построение вкладок;
- `lib/widgets/blinking_cursor.dart` — мигающий курсор со своим таймером.

## Хранение состояния

- Основные таблицы Pace/Ultra хранятся в `SharedPreferences` отдельно для
  каждой дистанции. Снимок таблицы включает времена, расстояния, планы,
  заметки, воду и еду, фиксацию, ручные метки и настройки окружения.
- `PersistedJsonStore` сериализует запись, применяет debounce и версию схемы.
- Данные старой версии автоматически переносятся; дистанция `100M`
  мероприятия `Mad Fox Ultra` переименовывается в `VR` с сохранением
  значений.
- GPX-файлы лежат в каталоге приложения; в `SharedPreferences` хранятся
  только метаданные и путь. Лимит чтения — 50 МБ.
- Личные треки лежат в `calibration_tracks_v2` (старые
  `calibration_tracks_v1` мигрируют при чтении). Исходный GPX
  неразобранного трека хранится в
  `<каталог поддержки>/personal_track_sources/` и удаляется после
  успешного разбора; на web исходник живёт в памяти до перезапуска.
- Кэш окружения хранится раздельно: `environment_cache_v4_ultra` и
  `environment_cache_v4_pace`, до 24 треков в каждом.
- Сырые ответы OSM и растров — в
  `<каталог поддержки>/environment_network_cache/{osm,raster}/` по хешу
  сигнатуры точек; кэш не зависит от времени старта.
- Профиль коэффициентов — `environment_profile_v1`.
- API-ключи Visual Crossing и meteoblue — `flutter_secure_storage`:
  Android Keystore, iOS/macOS Keychain, Windows Credential Manager,
  Linux libsecret, web — зашифрованное хранилище браузера. Ключи из старых
  версий (`*_api_key_v1` в `SharedPreferences`) переносятся при первом чтении;
  если защищённое хранилище недоступно, ключ остаётся в старом месте, чтобы
  текущая сессия продолжила работать.
- Выбор подложки карты — `map_basemap_v1`; защищённый район — манифест
  `pinned_region.json` в каталоге `map_cache/<sourceId>/<z>/<x>/<y>.png`.
- На web файловое хранилище треков и карты недоступно; импорт GPX на web
  отключён.
- Повреждённый JSON не затирается: `PersistedJsonStore` кладёт исходную
  строку в `<key>_corrupt`, отметку времени — в `<key>_corrupt_at` и
  показывает уведомление через `DataHealth`. Одинаковые повреждённые данные
  повторно не копируются.

## Резервная копия

- `lib/features/backup/backup_archive.dart` — формат ZIP: `manifest.json`,
  `preferences.json` и `tracks/...`. Версия формата — 1; архив новее
  приложения отклоняется. Проверяются имена файлов (без `..`, абсолютных
  путей и двоеточий) и распакованный размер (не больше 200 МБ).
- `lib/features/backup/backup_service_io.dart` — чтение и запись
  пользовательских данных. В копию входят все ключи `SharedPreferences`,
  кроме кэшей `environment_cache_v4_*`, `map_cache_last_prune_v1` и
  `*_api_key_v1` (ключи погоды), и все файлы каталога `tracks/`. При
  восстановлении лишние пользовательские ключи удаляются, кэши остаются.
  Перед заменой сервис сам создаёт страховочную копию текущих данных в
  `<каталог поддержки>/backups/uruncalc-before-restore-<дата>.zip` и держит
  три последние. Ошибка страховочной копии не блокирует восстановление: путь
  или предупреждение показываются в диалоге результата.
- `lib/features/backup/backup_transfer_io.dart` — выбор ZIP через
  `file_selector`; на Android/iOS сохранение идёт через системное
  «Поделиться» (`share_plus`), на десктопе — через диалог сохранения.
- `lib/features/backup/backup_dialog.dart` — меню «Данные и резервная
  копия» в шестерёнке Pace/Ultra: экспорт, импорт, подтверждение
  перезаписи и перезагрузка экранов.
- На web кнопки резервной копии недоступны: там нет каталога приложения и
  файлового хранилища.

## Кэш и сетевая отмена

- `lib/features/cache/` — размер и очистка файловых кэшей. Диалог «Кэш и
  память» показывает тайлы карты (`map_cache`, лимит 250 МБ) и ответы OSM и
  растров (`environment_network_cache`), очищает каждый отдельно.
  `clearMapTiles` удаляет только `.png`/`.part` и сохраняет
  `pinned_region.json`, поэтому выбранный район остаётся; `clearEnvironment`
  очищает сетевой кэш. На web и без каталога поддержки — no-op.
- `lib/core/cancellable_http_client.dart` — общий HTTP-клиент окружения:
  `cancelPending()` закрывает текущие запросы Overpass, погоды и COG и
  создаёт новый внутренний клиент, поэтому провайдеры не пересоздаются.
  `EnvironmentService.cancelPending()` вызывается при смене дистанции/трека и
  в `dispose` экрана Pace; устаревший расчёт завершается исключением и
  отбрасывается по номеру запроса.

## Диагностика

- `lib/core/app_log.dart` — кольцевой журнал в памяти на 300 записей:
  уровни, отчёт, подписка для файлового приёмника. Журнал не уходит в сеть.
- `lib/core/log_file_io.dart` — файл `<каталог поддержки>/logs/uruncalc.log`
  с ротацией в `.1` при 512 КБ; на web остаётся только память.
- `lib/main.dart` ставит `FlutterError.onError`,
  `PlatformDispatcher.onError`, перехватывает `debugPrint` и подменяет
  `ErrorWidget.builder` на `AppErrorView`.
- `lib/widgets/app_error_view.dart` — понятный экран ошибки с кнопками
  «Перезапустить» и «Скопировать ошибку» вместо серого прямоугольника.
- `lib/features/diagnostics/` — сборка отчёта (версия, платформа, ошибки
  сессии, хвост журнала) и диалог «Диагностика и журнал» на экране Info:
  скопировать текст или открыть GitHub issue. Автоматической отправки нет,
  текст перед отправкой видит пользователь.

## Тесты

`flutter test --coverage` в CI держит общий порог 80 % и публикует
`lcov.info` артефактом. Отдельно есть golden-тесты плотной таблицы и
`integration_test` smoke-сценарии на Linux (`xvfb-run`).

Тесты сгруппированы по слоям:

- **Арифметика и выражения**: `rational_test`, `expression_parser_test`,
  `key_labels_test`.
- **Калькулятор и UI**: `widget_test`, `ui_widgets_test`,
  `lazy_indexed_stack_test`, `blinking_cursor_test`.
- **Данные и резервные копии**: `persisted_json_store_test`,
  `backup_archive_test`, `backup_service_test`, `backup_dialog_test`.
- **Диагностика**: `app_log_test`, `log_file_test`,
  `diagnostics_report_test`, `diagnostics_dialog_test`,
  `app_error_view_test`.
- **Pace/Ultra**: `pace_table_data_test`, `pace_state_codec_test`,
  `pace_catalog_test`, `pace_state_controller_test`,
  `pace_calculations_test`, `pace_normatives_test`, `pace_gels_test`,
  `pace_nutrition_test`, `pace_nutrition_dialog_test`,
  `pace_settings_menu_test`, `pace_weather_dialog_test`,
  `plan_anchor_test`, `plan_input_dialog_test`, `plan_input_flow_test`,
  `pace_gpx_import_flow_test`, `sprint2_mountain_test`.
- **GPX и высоты**: `gpx_parser_test`, `gpx_import_test`,
  `gpx_metrics_test`, `checkpoint_matching_test`, `elevation_profile_test`,
  `elevation_format_test`, `elevation_cell_text_test`,
  `elevation_row_widget_test`,
  `elevation_strip_widget_test`, `elevation_chart_widget_test`,
  `elevation_landscape_widget_test`, `track_parse_test`,
  `track_start_test`, `track_file_limits_test`, `mountain_store_test`,
  `plan_math_test`.
- **Карта**: `map_basemap_test`, `track_map_data_test`,
  `map_tile_cache_test`, `track_map_screen_test`, `track_color_scale_test`,
  `main_track_style_test`, `live_location_store_test`,
  `live_position_source_test`, `manual_coverage_mark_test`,
  `manual_coverage_overlay_test`, `live_checkpoint_test`,
  `live_location_screen_test`, `sos_message_test`, `track_map_sos_test`.
- **Вёрстка и интеграция**: `table_golden_test` (портрет, альбом,
  `textScale 2.0`) и `integration_test/app_smoke_test.dart`.
- **Погода, покрытие, калибровка**: `environment_data_test`,
  `environment_factors_test`, `environment_sampling_test`,
  `environment_service_test`, `environment_status_test`,
  `environment_cache_test`, `environment_cache_widget_test`,
  `environment_cache_reuse_test`, `environment_disk_cache_test`,
  `weather_provider_test`, `weather_fallback_test`, `met_no_provider_test`,
  `weather_supplement_test`, `weather_summary_test`, `weather_chart_test`,
  `nasa_power_provider_test`, `osm_provider_test`, `osm_api_provider_test`,
  `osm_network_test`, `worldcover_provider_test`, `worldcover_cog_test`,
  `cog_tile_reader_test`, `raster_sources_test`,
  `raster_source_selection_test`,
  `track_location_provider_test`,
  `calibration_test`, `calibration_screen_test`,
  `factor_profile_screen_test`, `pace_prediction_test`,
  `reference_tracks_test`, `personal_model_screen_test`,
  `personal_tracks_screen_test`, `calibration_store_test`.
- **Time и печать**: `time_calculator_test`, `time_math_test`,
  `print_table_test`, `print_table_office_test`, `pace_split_print_test`,
  `pace_split_office_test`, `persisted_json_store_test`.

Фикстуры GPX лежат в `test/fixtures/`; личные треки из корня в репозиторий не
попадают.
