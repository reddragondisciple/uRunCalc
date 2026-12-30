/// Тексты интерфейса uRunCalc.
///
/// Пока приложение одноязычное: здесь собраны русские значения по умолчанию.
/// Это промежуточный шаг перед `flutter_localizations`: экраны постепенно
/// перестают содержать литералы, а язык и тексты не меняются.
class AppStrings {
  AppStrings._();

  // Общие.
  static const String appName = 'uRunCalc';
  static const String cancel = 'Отмена';
  static const String ok = 'ОК';
  static const String reset = 'Сброс';
  static const String add = 'Добавить';
  static const String save = 'Сохранить';
  static const String apply = 'Применить';
  static const String close = 'Закрыть';
  static const String longPressClear = 'Долгое нажатие очищает поле';

  // Simple.
  static const String simpleEnterExpression = 'Введите выражение';
  static const String simpleEvaluationFailed = 'Не удалось вычислить';
  static const String simpleHistoryCleared = 'История очищена';

  // Ошибки вычислений.
  static const String errorDivisionByZero = 'Деление на ноль';
  static const String errorExponentTooLarge = 'Слишком большая степень';
  static const String errorNumberTooLarge = 'Слишком большое число';
  static const String errorNegativeSquareRoot =
      'Корень из отрицательного числа';
  static const String errorInvalidResult = 'Некорректный результат';
  static const String errorResultTooLarge = 'Результат слишком велик';
  static const String errorExtraCharacters = 'Лишние символы';
  static const String errorLogUndefined = 'Логарифм не определён';
  static const String errorTanUndefined = 'Тангенс не определён';
  static const String errorUnknownFunction = 'Неизвестная функция';
  static const String errorFactorialIntegers =
      'Факториал только для целых неотрицательных чисел';
  static const String errorInvalidExactNumber = 'Некорректное точное число';
  static const String errorNumberExpected = 'Ожидалось число';
  static const String errorMissingClosingParen =
      'Не хватает закрывающей скобки';

  // Info.
  static const String infoTagline =
      'Калькулятор темпа для трейловых ультрамарафонов';
  static const String infoAuthor = 'Автор проекта';
  static const String infoCopyHint = 'Нажмите на ссылку, чтобы скопировать её';
  static const String infoLinkCopied = 'Ссылка скопирована';
  static const String repositoryUrl =
      'https://github.com/reddragondisciple/uRunCalc';
  static const String infoDiagnostics = 'Диагностика и журнал';
  static const String infoDiagnosticsHint =
      'Журнал хранится только на устройстве и никуда не отправляется '
      'автоматически.';

  // Time.
  static const String timeTabDifference = 'Разница';
  static const String timeTabAddSubtract = 'Сложить/вычесть';
  static const String timeTabConverter = 'Конвертер';

  static const String timeStart = 'Начало';
  static const String timeEnd = 'Конец';
  static const String timeDateTime = 'Дата и время';
  static const String timeDuration = 'Длительность';
  static const String timeResult = 'Результат';
  static const String timeTime = 'Время';

  static const String timeDays = 'дни';
  static const String timeHours = 'часы';
  static const String timeMinutes = 'мин';
  static const String timeSeconds = 'сек';

  static const String timeEnterTime = 'Введите время';
  static const String timeDatePattern = 'дд.мм.гггг';

  static const String timeTotalDays = 'Всего дней';
  static const String timeTotalHours = 'Всего часов';
  static const String timeTotalMinutes = 'Всего минут';
  static const String timeTotalSeconds = 'Всего секунд';

  // Pace и Ultra: верхний блок и клавиатура.
  static const String paceCalcPace = 'Темп';
  static const String paceCalcDistance = 'Расстояние';
  static const String paceCalcTime = 'Время';

  static const String paceRowLimit = 'Лимит';
  static const String paceRowDistance = 'Расстояние, км';
  static const String paceRowSegmentPace = 'Темп сегмента';
  static const String paceRowPlan = 'План';
  static const String paceRowPlanPace = 'Плановый темп';
  static const String paceRowStops = 'Стоянки';
  static const String paceStopsTitle = 't stops';
  static const String paceStopsHint = 'Стоянка, мин';
  static const String paceRowWater = 'Вода';
  static const String paceRowFood = 'Еда';
  static const String paceRowElevation = 'Подъём';

  static const String paceHintMinutes = 'мин';
  static const String paceHintSeconds = 'сек';
  static const String paceHintDay = 'дни';
  static const String paceHintHours = 'часы';
  static const String paceHintKm = 'км';
  static const String paceHintPace = 'мин/км';

  static const String paceCalcSplit = 'Раскладка на';
  static const String paceOptionsTitle = 'Опции';
  static const String paceOptionsGels = 'Настроить гели';
  static const String paceOptionsInvalidSplit =
      'Раскладка должна быть больше нуля';
  static const String paceOptionsInvalidStart =
      'Введите корректное время старта';
  static const String paceGelsTitle = 'Настройка гелей';
  static const String paceGelSimple = 'Простой гель';
  static const String paceGelIso = 'Изогель';
  static const String paceGelCoffee = 'Кофегель';
  static const String paceGelCustom = 'Свой гель';
  static const String paceGelAddCustom = 'Добавить свой гель';
  static const String paceGelClear = 'Очистить';
  static const String paceGelDeleteTitle = 'Удалить свой гель';
  static const String paceGelNewTitle = 'Свой гель';
  static const String paceGelName = 'Название';
  static const String paceGelNameRequired = 'Введите название геля';
  static const String paceGelNameExists = 'Гель с таким названием уже есть';
  static const String paceGelParameterRequired =
      'Добавьте хотя бы один параметр';
  static const String paceGelInvalidNumber = 'Введите корректное количество';
  static const String paceGelNotConfigured = 'Гели пока не настроены';
  static const String paceGelOwnNutrient = 'Своё вещество';
  static const String paceGelUnit = 'Единица';
  static const String paceGelAmount = 'Количество';
  static const String paceGelAddNutrient = 'Добавить вещество';
  static const String paceGelRemoveNutrient = 'Удалить вещество';
  static const String paceGelNote = 'Заметка';
  static const String paceGelUnknownOption = 'Неизвестный параметр';
  static String paceGelDeleteQuestion(String name) => 'Удалить гель «$name»?';
  static const String paceGelEvery = 'Гели каждые';
  static const String paceGelEveryMinutes = 'минут';
  static const String paceGelEveryKm = 'километров';
  static const String paceGelLeftHeader = 'Метки';
  static const String paceGelRightHeader = 'Питание';
  static const String paceGelStats = 'Итого по гелям';
  static const String paceGelCounts = 'Гели';
  static const String paceGelPieces = 'шт';
  static const String paceGelLeftTitle = 'Метки';
  static const String paceGelRightTitle = 'Питание';
  static const String paceGelEmpty = '—';
  static const String paceSplitPercent = 'Сплит, %';
  static const String paceSplitPercentHint = '%';
  static const String signToggleKey = '±';
  static const String paceCalcStartTime = 'Время старта';
  static const String paceDistancePresets = 'Готовые дистанции';
  static const String paceMarathon = 'марафон';
  static const String paceHalfMarathon = 'полумарафон';
  static const String paceSplitTableDistance = 'Дистанция';
  static const String paceSplitTableDistanceShort = 'Км';
  static const String paceSplitTableTime = 'Время';
  static const String paceSplitPrintButton = 'Печать';
  static const String paceSplitPrintTitle = 'Печать раскладки';
  static const String paceSplitPrintLayout = 'Макет';
  static const String paceSplitPrintTwoColumns = 'Две колонки';
  static const String paceSplitPrintThreeColumns = 'Три колонки';
  static const String paceSplitPrintDocumentTitle =
      'Раскладка по контрольным точкам';
  static const String paceSplitPrintDescription =
      'Печать откроет системный диалог: можно выбрать сетевой '
      'принтер или сохранить документ в PDF. Кнопки Word и Excel '
      'сохраняют раскладку в соответствующий файл.';
  static const String paceSplitPrintStart = 'Старт';
  static const String paceSplitFinish = 'Финиш';
  static const String paceSplitPercentPrint = 'Сплит';

  /// Сплит в печати и интерфейсе: `+5%`, `-3%`, `0%`.
  static String formatSplitPercent(double value) {
    if (value == 0) return '0%';
    final rounded = value.round();
    if (rounded == 0) {
      return '${value < 0 ? '-' : '+'}${value.abs().toStringAsFixed(1)}%';
    }
    return '${value < 0 ? '-' : '+'}${rounded.abs()}%';
  }

  static const String paceNormativeMale = 'М';
  static const String paceNormativeFemale = 'Ж';

  static String paceSplitTruncated(int count) =>
      'Показаны первые $count контрольных точек';

  // Pace и Ultra: мероприятия и дистанции.
  static const String paceEventTitle = 'Мероприятие';
  static const String paceEventAdd = '+ Добавить мероприятие';
  static const String paceEventRemove = '− Удалить мероприятие';
  static const String paceEventNew = 'Новое мероприятие';
  static const String paceEventRemoveTitle = 'Удалить мероприятие';
  static const String paceEventExists = 'Такое мероприятие уже есть';
  static const String paceEventCannotRemoveLast =
      'Нельзя удалить последнее мероприятие';

  static const String paceDistanceAdd = '+ Добавить дистанцию';
  static const String paceDistanceRemove = '− Удалить дистанцию';
  static const String paceDistanceNone = 'Нет дистанций';
  static const String paceDistanceExists = 'Такая дистанция уже есть';
  static const String paceDistanceCannotRemoveLast =
      'Нельзя удалить последнюю дистанцию';
  static const String paceDistanceName = 'Название';
  static const String paceDistanceCheckpoints = 'Количество ПП';

  // Pace и Ultra: таблица и итоги.
  static const String paceColumnsTitle = 'Колонки таблицы';
  static const String paceColumnsSemantic = 'Добавить или убрать колонки';
  static const String paceSettingsSemantic = 'Настройки таблицы';
  static const String paceSettingsTitle = 'Настройки таблицы';
  static const String paceSettingsColumns = '+− ПП';
  static const String paceSettingsRecalculatePlan = 'Рассчитать план';
  static const String paceSettingsMountain = 'Горный режим';
  static const String paceSettingsImportGpx = 'Загрузить трек GPX';
  static const String paceSettingsLoadCheckpoints = 'Загрузить чекпойнты GPX';
  static const String paceSettingsLoadPlaces = 'Знаковые места на карте';
  static const String paceSettingsTrackSlot = 'Основной / резервный трек';
  static const String paceSettingsMap = 'Карта трека';
  static const String paceSettingsSurface = 'Покрытие';
  static const String paceSettingsWeather = 'Погода';
  static const String paceSettingsShoes = 'Кроссовки';
  static const String paceSettingsFactors = 'Коэффициенты окружения';
  static const String paceSettingsPersonalTracks = 'Личные треки';
  static const String paceSettingsNutrition = 'Расчёт воды/гелей';
  static const String paceSettingsBackup = 'Данные и резервная копия';
  static const String paceSettingsCache = 'Кэш и память';
  static const String paceSettingsRaceLive = 'Онлайн-результаты';

  // Онлайн-результаты RaceResult.
  static const String raceLiveTitle = 'Онлайн-результаты';
  static const String raceLiveEventField = 'Ссылка или ID события';
  static const String raceLiveConnect = 'Подключить';
  static const String raceLiveChange = 'Изменить';
  static const String raceLiveContestTitle = 'Дистанция на RaceResult';
  static const String raceLiveContestHint =
      'Не удалось однозначно определить дистанцию. Выберите её вручную.';
  static const String raceLiveBibField = 'Номер участника';
  static const String raceLiveFriendsField = 'Номера друзей';
  static const String raceLiveFriendsHint = 'через запятую или пробел';
  static const String raceLiveRefresh = 'Показать';
  static const String raceLiveRefreshAgain = 'Обновить';
  static const String raceLiveLive = 'Live';
  static const String raceLiveYourPlace = 'Ваше место';
  static const String raceLiveTop = 'Топ-10';
  static const String raceLiveAhead = 'Впереди';
  static const String raceLiveBehind = 'Позади';
  static const String raceLivePlaceColumn = 'Место';
  static const String raceLiveBibColumn = '№';
  static const String raceLiveCpColumn = 'ПП';
  static const String raceLiveKmColumn = 'Км';
  static const String raceLiveTimeColumn = 'Время';
  static const String raceLiveDiffColumn = 'Разница';
  static const String raceLiveFinish = 'Финиш';
  static const String raceLiveNoValue = '—';
  static const String raceLiveNoBib = 'Введите номер участника';
  static const String raceLiveNotFound =
      'Номер не найден на выбранной дистанции';
  static const String raceLiveInvalidEvent =
      'Не удалось распознать ссылку или ID события';
  static const String raceLiveErrorNetwork = 'Нет связи с RaceResult';
  static const String raceLiveErrorTimeout = 'RaceResult не ответил вовремя';
  static const String raceLiveErrorNoLiveList =
      'У события нет опубликованного live-списка';
  static const String raceLiveErrorFormat =
      'Не удалось разобрать ответ RaceResult';
  static const String raceLiveErrorHttp = 'RaceResult вернул ошибку';
  static const String raceLiveEventOver = 'Гонка завершена';
  static const String raceLiveNotConfigured =
      'Укажите событие RaceResult, чтобы подключить онлайн-результаты.';
  static const String raceLiveContestEmpty = 'Дистанции RaceResult не найдены';
  static const String raceLiveClose = 'Закрыть';
  static const String raceLiveNoDelta = 'Разница недоступна';

  static String raceLiveCp(int number) => 'CP$number';
  static String raceLiveLinked(
    int eventId,
    String contest, {
    String source = 'RaceResult',
  }) => '$source $eventId · $contest';
  static String raceLiveUpdated(String time) => 'Обновлено: $time';
  static String raceLiveUserSummary(String bib, String place) =>
      'Номер $bib · место $place';
  static String raceLiveErrorHttpStatus(int? status) =>
      status == null ? raceLiveErrorHttp : '$raceLiveErrorHttp ($status)';

  // Итоги гонки после финиша.
  static const String raceLiveOpenResults = 'Итоги гонки';
  static const String raceLiveEditData = 'Изменить данные';
  static const String raceLiveResultTitle = 'Итоги гонки';
  static const String raceLiveRefreshData = 'Обновить данные';
  static const String raceLiveDnf = 'DNF';
  static const String raceLiveDsq = 'DSQ';
  static const String raceLivePlaceOverall = 'Абсолют';
  static const String raceLivePlaceGender = 'Пол';
  static const String raceLivePlaceCategory = 'Категория';
  static const String raceLiveChipTime = 'Chip time';
  static const String raceLiveGunTime = 'Gun time';
  static const String raceLiveStarted = 'Стартовало';
  static const String raceLiveFinished = 'Финишировало';
  static const String raceLiveDnfCount = 'DNF';
  static const String raceLiveDsqCount = 'DSQ';
  static const String raceLiveGapWinner = 'Отставание от победителя';
  static const String raceLiveGapCategory = 'От победителя категории';
  static const String raceLiveResultNoData = 'Нет данных результатов';
  static const String raceLiveTrackTitle = 'Трек гонки';
  static const String raceLiveTrackPrompt =
      'Загрузите свой GPX-трек, чтобы сохранить его в «Личных треках» и '
      'получить разбор усталости, стоянок и бэктест.';
  static const String raceLiveTrackImport = 'Загрузить трек GPX';
  static const String raceLiveTrackReplace = 'Заменить трек';
  static const String raceLiveTrackSaved = 'Трек сохранён в «Личных треках»';
  static const String raceLiveTrackWebUnavailable =
      'Загрузка GPX недоступна в web-версии.';
  static const String raceLiveTrackImporting = 'Разбираю трек…';
  static const String raceLiveTrackImportFailed = 'Не удалось загрузить трек';
  static const String raceLiveTrackNoSegments =
      'В треке нет сегментов для анализа — загрузите GPX заново.';
  static const String raceLiveFatigueTitle = 'Усталость';
  static const String raceLiveFatigueHint =
      'Изменение нормированного темпа по дистанции относительно первого '
      'отрезка, %. Рост — замедление.';
  static const String raceLiveFatigueEmpty =
      'Для графика усталости нужен трек с сегментами.';
  static const String raceLiveStopsTitle = 'Стоянки';
  static const String raceLiveStopsNone = 'Стоянок от 30 секунд нет';
  static const String raceLiveStopsTotal = 'Всего на стоянках';
  static const String raceLiveStopsCount = 'Количество';
  static const String raceLiveStopsLongest = 'Самая длинная';
  static const String raceLiveMovingTime = 'Ходовое время';
  static const String raceLiveElapsedTime = 'Общее время';
  static const String raceLiveSplitsTitle = 'Раскладка';
  static const String raceLiveFastestKm = 'Самый быстрый км';
  static const String raceLiveSlowestKm = 'Самый медленный км';
  static const String raceLiveFirstHalf = 'Первая половина';
  static const String raceLiveSecondHalf = 'Вторая половина';
  static const String raceLiveFade = 'Замедление';
  static const String raceLiveHrTitle = 'Пульс';
  static const String raceLiveHrMax = 'Максимальный';
  static const String raceLiveHrDrift = 'Дрейф';
  static const String raceLivePlanBacktestTitle = 'План и факт';
  static const String raceLivePlanEmpty =
      'План Pace/Ultra для этой дистанции не заполнен.';
  static const String raceLivePlanPoint = 'ПП';
  static const String raceLivePlanColumn = 'План';
  static const String raceLiveFactColumn = 'Факт';
  static const String raceLivePlanDelta = 'Δ плана';
  static const String raceLiveLimitColumn = 'Лимит';
  static const String raceLivePersonalBacktestTitle = 'Бэктест личной модели';
  static const String raceLivePersonalBacktestEmpty =
      'Недостаточно личных треков для бэктеста.';
  static const String raceLivePersonalBacktestHint =
      'Модель обучена на библиотеке без этой гонки; прогноз пересчитан на '
      'фактический трек и стоянки.';
  static const String raceLivePersonalBacktestPredicted = 'Прогноз';
  static const String raceLivePersonalBacktestActual = 'Факт';
  static const String raceLivePersonalBacktestError = 'Ошибка';
  static const String raceLivePersonalBacktestPace = 'Плоский темп';
  static const String raceLivePersonalBacktestFinish = 'Финиш';
  static const String raceLiveHistoryTitle = 'Личная история';
  static const String raceLiveHistoryNoPrevious =
      'Это первый сохранённый финиш на дистанции.';
  static const String raceLiveHistoryPersonalBest = 'Личный рекорд!';
  static const String raceLiveHistoryPreviousBest = 'Лучший результат';
  static const String raceLiveHistoryFinishes = 'Финишей на дистанции';
  static const String raceLiveFriendsTitle = 'Друзья';
  static const String raceLiveConditionsTitle = 'Условия';
  static const String raceLiveShoes = 'Кроссовки';
  static const String raceLiveWeather = 'Погода';
  static const String raceLiveSurface = 'Покрытие';
  static const String raceLiveSurfaceUnknown = 'покрытие не разобрано';
  static const String raceLiveStatusFinish = 'Финиш';
  static const String raceLiveStatusOther = 'Статус';

  static String raceLiveResultGap(String value) => 'Отставание: $value';
  static String raceLiveSavedTrackName(String name) => 'Трек: $name';
  static String raceLiveTrackImportError(String detail) =>
      '$raceLiveTrackImportFailed: $detail';
  static String raceLiveHrValue(String value) => '$value уд/мин';
  static String raceLiveDriftValue(String value) => '$value%';
  static String raceLivePlanDeltaValue(String value) => value;
  static String raceLivePersonalErrorValue(String value) => value;

  // Экран итогов для скриншота: фон, данные и раскладка.
  static const String raceLivePosterOpen = 'Подготовить экран для скриншота';
  static const String raceLivePosterTitle = 'Итоги на фоне';
  static const String raceLivePosterPrepare = 'Режим скриншота';
  static const String raceLivePosterPrepareHint =
      'Элементы управления скроются. Сделайте скриншот, затем нажмите на '
      'экран, чтобы вернуться.';
  static const String raceLivePosterBackgroundTab = 'Фон';
  static const String raceLivePosterDataTab = 'Данные';
  static const String raceLivePosterViewTab = 'Вид';
  static const String raceLivePosterPhoto = 'Фото';
  static const String raceLivePosterMap = 'Карта трека';
  static const String raceLivePosterPickPhoto = 'Выбрать фото';
  static const String raceLivePosterChangePhoto = 'Другое фото';
  static const String raceLivePosterPhotoPickFailed =
      'Не удалось открыть галерею.';
  static const String raceLivePosterPhotoTooLarge = 'Фото слишком большое.';
  static const String raceLivePosterPhotoReadFailed =
      'Не удалось открыть фото. Выберите другой снимок.';
  static const String raceLivePosterNoTrack =
      'Нет загруженного трека дистанции — выберите фото.';
  static const String raceLivePosterTrackNoGeometry =
      'Для этого трека нет карты. Загрузите трек заново в «Итогах гонки» или '
      'выберите фото.';
  static const String raceLivePosterNoBackground =
      'Выберите фото из галереи или трек на карте.';
  static const String raceLivePosterTrackLoading = 'Загружаю трек…';
  static const String raceLivePosterPersonalTrack = 'Личный трек';
  static const String raceLivePosterOfficialTrack = 'Официальный трек';
  static const String raceLivePosterCropFit = 'Как есть';
  static const String raceLivePosterCropCover = 'На весь экран';
  static const String raceLivePosterCropFrame = 'Рамка';
  static const String raceLivePosterCropReset = 'Сбросить кадр';
  static const String raceLivePosterCropFitHint =
      'Фото целиком, поля залиты средним цветом его краёв.';
  static const String raceLivePosterCropCoverHint =
      'Фото заполняет экран, лишнее обрезается по центру.';
  static const String raceLivePosterCropFrameHint =
      'Перетаскивайте и масштабируйте фото; рамка остаётся на месте.';
  static const String raceLivePosterMapHint =
      'Карту можно двигать, масштабировать и поворачивать.';
  static const String raceLivePosterBasemap = 'Подложка';
  static const String raceLivePosterFitTrack = 'Весь трек';
  static const String raceLivePosterResetRotation = 'Поворот 0°';
  static const String raceLivePosterZoomIn = 'Увеличить';
  static const String raceLivePosterZoomOut = 'Уменьшить';
  static const String raceLivePosterRotateLeft = 'Повернуть влево';
  static const String raceLivePosterRotateRight = 'Повернуть вправо';
  static const String raceLivePosterStyleTitle = 'Расположение';
  static const String raceLivePosterStyleTop = 'Сверху';
  static const String raceLivePosterStyleBottom = 'Снизу';
  static const String raceLivePosterStyleEdges = 'По краям';
  static const String raceLivePosterFormatTitle = 'Формат';
  static const String raceLivePosterFormatScreen = 'Экран';
  static const String raceLivePosterFormat45 = '4:5';
  static const String raceLivePosterFormat916 = '9:16';
  static const String raceLivePosterFormat11 = '1:1';
  static const String raceLivePosterMaxFieldsHint =
      'Достигнут предел: до 8 показателей. Снимите галочку, чтобы добавить '
      'другой.';
  static const String raceLivePosterNoValue = 'нет данных';
  static const String raceLivePosterGroupResult = 'Результат';
  static const String raceLivePosterGroupTrack = 'Трек и личное';

  static const String raceLivePosterFieldChipTime = 'Chip time';
  static const String raceLivePosterFieldGunTime = 'Gun time';
  static const String raceLivePosterFieldPlaceOverall = 'Место в абсолюте';
  static const String raceLivePosterFieldPlaceGender = 'Место среди пола';
  static const String raceLivePosterFieldPlaceCategory = 'Место в категории';
  static const String raceLivePosterFieldGapWinner = 'Отставание от победителя';
  static const String raceLivePosterFieldGapCategory =
      'Отставание от победителя категории';
  static const String raceLivePosterFieldBib = 'Номер';
  static const String raceLivePosterFieldStatus = 'Статус';
  static const String raceLivePosterFieldStarted = 'Стартовало';
  static const String raceLivePosterFieldFinished = 'Финишировало';
  static const String raceLivePosterFieldDnf = 'DNF';
  static const String raceLivePosterFieldDsq = 'DSQ';
  static const String raceLivePosterFieldPace = 'Средний темп';
  static const String raceLivePosterFieldHrAvg = 'Средний пульс';
  static const String raceLivePosterFieldHrMax = 'Максимальный пульс';
  static const String raceLivePosterFieldHrDrift = 'Дрейф пульса';
  static const String raceLivePosterFieldMovingTime = 'Ходовое время';
  static const String raceLivePosterFieldStopsTotal = 'Время на стоянках';
  static const String raceLivePosterFieldStopsCount = 'Стоянок';
  static const String raceLivePosterFieldLongestStop = 'Самая длинная стоянка';
  static const String raceLivePosterFieldFastestKm = 'Самый быстрый километр';
  static const String raceLivePosterFieldSlowestKm = 'Самый медленный километр';
  static const String raceLivePosterFieldFirstHalf = 'Первая половина';
  static const String raceLivePosterFieldSecondHalf = 'Вторая половина';
  static const String raceLivePosterFieldFade = 'Замедление';
  static const String raceLivePosterFieldAscent = 'Набор высоты';
  static const String raceLivePosterFieldDescent = 'Спуск';
  static const String raceLivePosterFieldPersonalRecord = 'Личный рекорд';
  static const String raceLivePosterFieldPreviousBest = 'Лучший результат';
  static const String raceLivePosterFieldDeltaPreviousBest =
      'К лучшему результату';

  // Подписи смысловых блоков на экране итогов.
  static const String raceLivePosterBlockPlaces = 'Места';
  static const String raceLivePosterBlockGaps = 'Отставания';
  static const String raceLivePosterBlockField = 'Состав';
  static const String raceLivePosterBlockPace = 'Темп';
  static const String raceLivePosterBlockPulse = 'Пульс';
  static const String raceLivePosterBlockTrackTime = 'Время по треку';
  static const String raceLivePosterBlockStops = 'Стоянки';
  static const String raceLivePosterBlockHalves = 'Половины';
  static const String raceLivePosterBlockElevation = 'Высота';
  static const String raceLivePosterBlockHistory = 'История';

  static String raceLivePosterMeters(int meters) => '$meters м';
  static String raceLivePosterBib(String bib) => '№ $bib';

  // Резервная копия.
  static const String backupTitle = 'Данные и резервная копия';
  static const String backupDescription =
      'Копия включает таблицы, мероприятия, настройки, калибровку и '
      'GPX-треки. Кэши погоды и карты не сохраняются.';
  static const String backupExport = 'Сохранить копию…';
  static const String backupImport = 'Восстановить из копии…';
  static const String backupUnsupported =
      'Резервные копии недоступны в web-версии.';
  static const String backupExported = 'Копия сохранена.';
  static const String backupSaveCancelled = 'Сохранение отменено.';
  static const String backupExportFailed =
      'Не удалось создать резервную копию.';
  static const String backupInvalid =
      'Файл не является резервной копией uRunCalc.';
  static const String backupNewerVersion =
      'Копия создана более новой версией приложения.';
  static const String backupTooLarge = 'Резервная копия слишком большая.';
  static const String backupReadFailed = 'Не удалось прочитать файл.';
  static const String backupConfirmTitle = 'Восстановить данные?';
  static const String backupConfirmBody =
      'Текущие таблицы, мероприятия, настройки и треки будут заменены. '
      'Перед заменой приложение автоматически сохранит страховочную копию '
      'прежних данных.';
  static const String backupConfirmAction = 'Восстановить';
  static const String backupRestoredTitle = 'Данные восстановлены';
  static const String backupRestoreFailed = 'Не удалось восстановить данные.';
  static const String backupSafetyCopyFailed =
      'Страховочную копию прежних данных создать не удалось.';
  static const String backupShareTitle = 'Резервная копия uRunCalc';
  static const String dataCorruptNotice =
      'Часть сохранённых данных повреждена; старая копия сохранена.';

  static String backupRestoredDetails(int preferences, int tracks) =>
      'Восстановлено настроек: $preferences, файлов треков: $tracks. '
      'Данные будут перезагружены.';

  static String backupSafetyCopySaved(String path) =>
      'Страховочная копия прежних данных: $path';

  // Кэш и память.
  static const String cacheTitle = 'Кэш и память';
  static const String cacheDescription =
      'Кэш можно очистить: таблицы, мероприятия, настройки и GPX-треки '
      'не пострадают. Данные скачаются заново при следующем расчёте.';
  static const String cacheMapTitle = 'Тайлы карты';
  static const String cacheEnvironmentTitle = 'Ответы OSM и растров';
  static const String cacheClear = 'Очистить';
  static const String cacheUnsupported =
      'Файловые кэши недоступны в web-версии.';
  static const String cacheClearFailed = 'Не удалось очистить кэш.';
  static const String cacheMapKeepsRegion =
      'Сохранённый район карты останется выбранным: его тайлы скачаются '
      'заново.';

  static String cacheLimit(String size) => 'из $size';

  static String cacheFiles(int files) => 'файлов: $files';

  static String cacheFreed(String size) => 'Освобождено: $size.';

  // Диагностика и ошибки интерфейса.
  static const String diagnosticsTitle = 'Диагностика';
  static const String diagnosticsHint =
      'Проверьте текст перед отправкой: в журнале могут быть имена треков '
      'и пути к файлам.';
  static const String diagnosticsLoading = 'Собираем отчёт…';
  static const String diagnosticsEmpty = 'Журнал пока пуст.';
  static const String diagnosticsCopy = 'Копировать';
  static const String diagnosticsOpenIssue = 'Открыть GitHub';
  static const String diagnosticsCopied = 'Отчёт скопирован.';
  static const String diagnosticsCopyFailed = 'Не удалось скопировать отчёт.';
  static const String diagnosticsOpenFailed = 'Не удалось открыть браузер.';
  static const String diagnosticsBuildFailed = 'Не удалось собрать отчёт.';
  static const String errorViewTitle = 'Что-то пошло не так';
  static const String errorViewBody =
      'Экран не смог отрисоваться. Данные на устройстве сохранены; '
      'попробуйте перезапустить интерфейс.';
  static const String errorViewRestart = 'Перезапустить';
  static const String errorViewCopy = 'Скопировать ошибку';
  static const String errorViewCopied = 'Текст ошибки скопирован.';
  static const String nutritionTitle = 'Расчёт воды и гелей';
  static const String nutritionModeLabel = 'Что считаем';
  static const String nutritionModeRecommendation = 'Рекомендация';
  static const String nutritionModeExpenditure = 'Расход';
  static const String nutritionBasisLabel = 'Способ расчёта';
  static const String nutritionBasisTime = 'По времени';
  static const String nutritionBasisDistance = 'По расстоянию';
  static const String nutritionDisplayLabel = 'Показывать в «Еде»';
  static const String nutritionDisplayCarbs = 'Углеводы';
  static const String nutritionDisplayCalories = 'Калории';
  static const String nutritionDisplayGels = 'Гели';
  static const String nutritionWater = 'Вода';
  static const String nutritionCarbs = 'Углеводы';
  static const String nutritionWeightKg = 'Вес, кг';
  static const String nutritionPerHour = 'в час';
  static const String nutritionPerKm = 'на км';
  static const String nutritionPerKgHour = 'мл/кг/ч';
  static const String nutritionPerKgKm = 'мл/кг/км';
  static const String nutritionKcalPerKgKm = 'ккал/кг/км';
  static const String nutritionCarbsShare = 'Доля углеводов';
  static const String nutritionAscentEquivalent = '100 м подъёма = км';
  static const String nutritionGelSection = 'Гель';
  static const String nutritionGelCarbs = 'Углеводы, г';
  static const String nutritionGelKcal = 'Калории';
  static const String nutritionConditionsSection = 'Поправки на условия';
  static const String nutritionHeatWater = 'Вода: жара, %/°C';
  static const String nutritionHeatFood = 'Еда: жара, %/°C';
  static const String nutritionColdWater = 'Вода: холод, %/°C';
  static const String nutritionColdFood = 'Еда: холод, %/°C';
  static const String nutritionHumidityWater = 'Вода: влажность, %/10%';
  static const String nutritionHumidityFood = 'Еда: влажность, %/10%';
  static const String nutritionAscentWater = 'Вода: набор, %/100 м';
  static const String nutritionAscentFood = 'Еда: набор, %/100 м';
  static const String nutritionAltitudeWater = 'Вода: высота, %/1000 м';
  static const String nutritionAltitudeFood = 'Еда: высота, %/1000 м';
  static const String nutritionResetDefaults = 'Сбросить стандартные';
  static const String nutritionPlanIncomplete =
      'Заполните все плановые времена и расстояния — расчёт появится автоматически.';

  // Личные треки.
  static const String personalTracksTitle = 'Личные треки';
  static const String personalTracksCalibrationHint =
      'Коэффициенты покрытий по выбранным трекам';
  static const String personalTracksModelHint =
      'Прогноз темпа по загруженным трекам';
  static const String personalTracksAsphaltTitle = 'Асфальт';
  static const String personalTracksAsphaltHint =
      'Эталон для коэффициентов и прогноза. Можно ввести данные вручную '
      'или добавить GPX.';
  static const String personalTracksTrailTitle = 'Трейл';
  static const String personalTracksTrailHint =
      'GPX-треки: доли покрытия определяются разбором OSM и WorldCover.';
  static const String personalTracksAddAsphaltGpx = 'Добавить из GPX';
  static const String personalTracksAddAsphaltManual = 'Ввести вручную';
  static const String personalTracksAddTrailGpx = 'Добавить треки';
  static const String personalTracksNoAsphalt = 'Асфальтовых треков пока нет';
  static const String personalTracksNoTrail = 'Трейловых треков пока нет';
  static const String personalTrackNotAnalyzed = 'Покрытие не разобрано';
  static const String personalTrackReanalyze = 'Разобрать ещё раз';
  static const String personalTrackDelete = 'Удалить трек';
  static const String personalTracksReanalysisFailed =
      'Не удалось разобрать покрытие. Попробуйте позже.';
  static const String personalTracksSourceMissing =
      'Исходный GPX не сохранён — добавьте файл заново.';
  static const String personalTracksChanged = 'Личные треки обновлены.';
  static const String personalTracksManualTitle = 'Асфальтовый забег вручную';
  static const String personalTracksManualDate = 'Дата, ГГГГ-ММ-ДД';
  static const String personalTracksManualInvalidDate = 'Дата как ГГГГ-ММ-ДД';
  static const String personalTracksBusyFiles = 'Читаю треки…';
  static const String personalTracksBusyCalculating = 'Разбираю покрытие…';
  static String personalTrackBreakdownLine(List<String> parts) =>
      'Покрытие: ${parts.join(' · ')}';
  static String personalTracksBusyFile(int current, int total, String name) =>
      '$current из $total: $name';
  static String personalTracksBusyAnalyze(
    int current,
    int total,
    String name,
  ) => '$current из $total: $name — покрытие';
  static String personalTracksReanalyzing(String name) =>
      'Разбираю покрытие: $name';

  // Калибровка по личным трекам.
  static const String calibrationTitle = 'Калибровка коэффициентов окружения';
  static const String calibrationIntro =
      'Отметьте, какие из загруженных треков учитывать. Асфальтовые треки '
      'задают точку отсчёта, трейловые предлагаются для тех покрытий, '
      'которые нашёл разбор. Ровный темп считается по GAP и без стоянок и '
      'приводится к трейловым кроссовкам.';
  static const String calibrationBaselineTitle = 'Эталон: асфальт';
  static const String calibrationBaselineHint =
      'Отметьте асфальтовые треки, по которым считается точка отсчёта.';
  static const String calibrationSurfacesHint =
      'Отметьте треки, которые учитывать для этого покрытия.';
  static const String calibrationNoBaseline =
      'Нет асфальтовых треков: сначала добавьте их в «Личных треках».';
  static const String calibrationNoSurfaces =
      'Нет разобранных трейловых треков для расчёта коэффициентов.';
  static const String calibrationSnowSelectionTitle = 'Снежная кривая: треки';
  static const String calibrationReference = 'эталон';
  static const String calibrationManualName = 'Название';
  static const String calibrationManualDistance = 'Дистанция, км';
  static const String calibrationManualTime = 'Время';
  static const String calibrationManualTimeHint = 'ч:мм:сс';
  static const String calibrationManualDefaultName = 'Асфальтовый забег';
  static const String calibrationManualInvalidDistance =
      'Введите дистанцию больше нуля';
  static const String calibrationManualInvalidTime =
      'Введите время как ч:мм:сс';
  static const String calibrationCalculate = 'Рассчитать';
  static const String calibrationApply = 'Применить выбранные';
  static const String calibrationResults = 'Результат';
  static const String calibrationDnfOn = 'DNF — не финиш';
  static const String calibrationDnfOff = 'Отметить DNF';
  static const String calibrationShoesTitle = 'Кроссовки в треке';
  static const String calibrationShoesHint =
      'Темп приводится к трейловым кроссовкам, поэтому разница обуви не '
      'попадает в коэффициент покрытия.';
  static const String calibrationShoeUnknown = 'обувь не указана';
  static const String calibrationShoeEdit = 'Изменить обувь';
  static const String calibrationQualityStrong = 'надёжно';
  static const String calibrationQualityRough = 'грубо';
  static const String calibrationQualityInsufficient = 'мало данных';
  static const String calibrationWithinTrack = 'внутри треков';
  static const String calibrationBaseline = 'сравнение с городом';
  static const String calibrationFactorHint =
      'Коэффициенты покрытия — вклад покрытия в ровный темп трейловых '
      'кроссовок; разница вашей обуви учитывается отдельно. Основа — '
      'сравнение с асфальтовым эталоном. Внутри трека — справочная оценка: '
      'она зависит от того, как покрытия распределены по дистанции. Если '
      'сравнение с городом грубое, а внутри трека больше данных, '
      'внутритрековая оценка становится основной.';
  static String calibrationFatigue(String start, String end, String pct) =>
      'усталость $start→$end ($pct)';
  static String calibrationPaceActual(String pace) => 'факт. $pace/км';
  static String calibrationPaceFlat(String pace, {required bool trail}) =>
      trail ? 'ровный (трейл) $pace/км' : 'ровный $pace/км';
  static const String calibrationWeatherNormalized = 'без погоды';
  static const String calibrationWeatherNotNormalized =
      'погода не нормализована';
  static const String calibrationManualResult = 'результат вручную';
  static const String calibrationImportErrors = 'Не удалось добавить:';
  static const String calibrationSnowCurveTitle = 'Снежная кривая';
  static const String calibrationSnowCurveDescription =
      'Калибруется температурная часть снежного множителя по вашим трекам. '
      'Из темпа убраны обувь, базовое покрытие и жара; глубина — эффективная, '
      'с расчисткой и укаткой. Время снежных участков поправлено на усталость '
      'по сравнению темпа начала и конца трека. Узлы без данных плавно '
      'усредняются к текущей кривой, форма по глубине не меняется. Свежий снег '
      'и корка на графике не показаны.';
  static const String calibrationSnowCurveTempAxis = 'По температуре';
  static const String calibrationSnowCurveDepthAxis = 'По глубине';
  static const String calibrationSnowCurveOld = 'сейчас';
  static const String calibrationSnowCurveNew = 'по трекам';
  static const String calibrationSnowCurveApply = 'Применить снежную кривую';
  static const String calibrationSnowCurveSmooth = 'усреднено';
  static const String calibrationSnowCurveNoData = 'нет данных';
  static const String calibrationSnowCurveInsufficientTitle =
      'Снежная кривая пока не рассчитана';
  static const String calibrationSnowCurveTempHint =
      'Температурная часть кривой обновлена по трекам; узлы без данных '
      'сглажены к исходному профилю.';
  static String calibrationSnowCurveDepthHint(
    String thresholdCm,
    String deepFromCm,
    String cap,
  ) =>
      'Форма по глубине не меняется: порог $thresholdCm см, глубокий снег '
      'от $deepFromCm см, потолок $cap.';
  static String calibrationSnowCurveAtDepth(String cm) =>
      'при эффективной глубине $cm см';
  static String calibrationSnowCurveAtTemp(String temp) =>
      'при температуре $temp °C';
  static String calibrationSnowCurveTempRange(String min, String max) =>
      'Диапазон данных: $min…$max °C';
  static String calibrationSnowCurveDepthRange(String min, String max) =>
      'Диапазон глубин: $min…$max см';
  static String calibrationSnowCurveKnotLine({
    required String temp,
    required String before,
    required String after,
    required String status,
  }) =>
      '$temp °C: $before → $after'
      '${status.isEmpty ? '' : ' · $status'}';
  static String calibrationSnowCurveStats({
    required int tracks,
    required String km,
    required String quality,
  }) => '$tracks трек(ов) · $km км со снегом · $quality';
  static String calibrationSnowCurveApplyLine(
    String temp,
    String before,
    String after, {
    bool smoothed = false,
  }) => '$temp °C: $before → $after${smoothed ? ' (сглажено)' : ''}';

  static const String calibrationApplyTitle = 'Применить калибровку?';
  static const String calibrationApplyBody =
      'Изменятся только выбранные коэффициенты и снежная кривая. Остальные '
      'значения профиля останутся прежними.';
  static const String calibrationApplied = 'Коэффициенты обновлены';
  static const String calibrationNoData =
      'Недостаточно данных: отметьте асфальтовый трек и хотя бы один '
      'трейловый трек с покрытием.';
  static const String calibrationTrackTimeMissing =
      'В треке нет времени — калибровка невозможна.';
  static String calibrationTrackGapWarning(String timed, String path) =>
      '$timed км из $path км — в файле пропуски времени или скачки GPS';

  // Личная модель по трекам.
  static const String personalModelTitle = 'Личная модель по трекам';
  static const String personalModelHint =
      'Прогноз темпа по вашим трекам. Снимите галочку, если день был '
      'нетипичным: трек останется в истории, но не попадёт в модель.';
  static const String personalModelNoTracks =
      'Нет треков с временем. Добавьте их в «Личных треках».';
  static const String personalModelApply = 'Сохранить';
  static const String personalModelApplied =
      'Личная модель обновлена. Пересчитайте план.';
  static const String personalModelChoiceTitle = 'Модель прогноза';
  static const String personalModelChoiceStandard = 'Обычная';
  static const String personalModelChoiceEndurance = 'Очки выносливости';
  static const String personalModelComparisonTitle = 'Сравнение моделей';
  static const String personalModelComparisonUnavailable =
      'нет данных: нужны треки с сегментами';
  static const String personalModelRecommended = 'Рекомендуемая модель';
  static const String personalModelRecommendedHint =
      'Корона — модель с меньшей ошибкой leave-one-out на ваших треках.';
  static const String personalModelEnduranceFallback =
      'Для очков выносливости не хватает треков с сегментами — '
      'показана обычная модель.';
  static String personalModelComparisonLine({
    required String label,
    required String pace,
    required String error,
    bool selected = false,
  }) =>
      '$label: $pace/км · $personalModelError ≈ $error'
      '${selected ? ' · выбрана' : ''}';
  static const String personalModelTarget = 'Цель';
  static const String personalModelNoTerrain = 'без рельефа';
  static const String personalModelError = 'ошибка';
  static const String personalModelSimilarityHigh = 'похожесть высокая';
  static const String personalModelSimilarityMedium = 'похожесть средняя';
  static const String personalModelSimilarityLow = 'похожесть низкая';
  static const String personalModelSameCourse = 'есть треки с этой трассы';
  static const String personalModelSameFinishTarget =
      'есть треки с тем же финишем';
  static String personalModelSameFinish(
    int tracks,
    String lowKm,
    String highKm,
  ) =>
      'тот же финиш · ещё $tracks ${_tracksWord(tracks)}, '
      '$lowKm–$highKm км';
  static String personalModelRepeat(int count) =>
      'ещё $count ${_visitsWord(count)}';
  static String personalModelSummary(
    String model,
    int tracks,
    String error,
    String exponent,
  ) =>
      '$model · $tracks ${_tracksWord(tracks)} в модели · '
      '$personalModelError ≈ $error · b = $exponent';
  static String personalModelPrediction(String pace, String range) =>
      'Плоский темп $pace/км · диапазон $range';

  // Окружение: покрытие, погода, кроссовки.
  static const String environmentSurfaceTitle = 'Покрытие';
  static const String environmentSurfaceHint =
      'Тип покрытия, влажность, болота и броды определяются автоматически '
      'по треку: OSM, растрам и погодным API.';
  static const String environmentSurfaceSource = 'Источник растра';
  static const String environmentSurfaceSourceHint =
      'Растр уточняет покрытие только там, где OSM не указал surface. '
      'Явные теги OSM всегда важнее.';
  static const String environmentSurfaceCompare = 'Сравнить источники';
  static const String environmentSurfaceCompareHint =
      'Отдельный экран: покрытие, расхождения и вода по каждому источнику.';

  // Сравнение растровых источников.
  static const String rasterComparisonTitle = 'Сравнение источников';
  static const String rasterComparisonLoading = 'Считаем источники по треку…';
  static const String rasterComparisonRefresh = 'Пересчитать';
  static const String rasterComparisonNoTrack = 'Сначала загрузите трек';
  static const String rasterComparisonOsm = 'OSM без растра';
  static const String rasterComparisonCoverage = 'Покрытие';
  static const String rasterComparisonWetland = 'Болото';
  static const String rasterComparisonWater = 'Вода';
  static const String rasterComparisonNoData = 'Нет данных';
  static const String rasterComparisonAgreement = 'Совпадение';
  static const String rasterComparisonDisagreements = 'Расхождения';
  static const String rasterComparisonNoDisagreements =
      'Источники совпали на всём треке';
  static const String rasterComparisonWaterLayer = 'JRC: вода на треке';
  static const String rasterComparisonNoWater = 'Вода на треке не найдена';
  static const String rasterComparisonPossibleFord = 'возможный брод';
  static const String rasterComparisonPermanent = 'постоянная';
  static const String rasterComparisonSeasonal = 'сезонная';
  static const String rasterComparisonNote =
      'Растр не назначает брод: короткое пересечение воды — только подсказка. '
      'Решение остаётся за OSM и ручными метками.';
  static const String environmentWeatherTitle = 'Погода';
  static const String environmentWeatherHint =
      'Погода берётся по координатам и времени старта. Для истории — архив, '
      'для будущих дат — прогноз или климатические нормы.';
  static const String environmentWeatherSource = 'Источник погоды';
  static const String environmentWeatherSourceOpenMeteo = 'Open-Meteo';
  static const String environmentWeatherSourceVisualCrossing =
      'Visual Crossing';
  static const String environmentWeatherSourceMetNorway = 'MET Norway (yr.no)';
  static const String environmentWeatherSourceMeteoblue = 'meteoblue';
  static const String environmentWeatherSourceHint =
      'Open-Meteo работает без ключа. Visual Crossing требует бесплатный '
      'API-ключ и даёт 1000 записей в сутки. MET Norway (yr.no) — бесплатный '
      'прогноз на 9 дней. meteoblue — прогноз на 7 дней по бесплатному ключу.';
  static const String environmentWeatherMetNorwayHint =
      'MET Norway отдаёт температуру, ветер и осадки. Снег и влажность почвы '
      'подставляются из Open-Meteo. Данные MET Norway, лицензия CC BY 4.0.';
  static const String environmentWeatherMeteoblueHint =
      'Бесплатный тариф meteoblue: 10 млн кредитов в год, прогноз на 7 дней. '
      'Один запрос стоит 8000 кредитов, поэтому приложение берёт не больше '
      'пяти точек, а остальные значения достраивает интерполяцией.';
  static const String environmentWeatherApiKey = 'API-ключ Visual Crossing';
  static const String environmentWeatherApiKeyHint =
      'Ключ хранится в защищённом хранилище устройства и не попадает '
      'в таблицу.';
  static const String environmentWeatherMeteoblueApiKey = 'API-ключ meteoblue';
  static const String environmentWeatherMeteoblueApiKeyHint =
      'Ключ хранится в защищённом хранилище устройства и не попадает '
      'в таблицу.';
  static const String environmentWeatherKeyStorageError =
      'Не удалось обновить ключ в защищённом хранилище устройства.';
  static const String environmentWeatherMeteoblueCheckHint =
      'Проверка ключа спишет 4000 кредитов meteoblue.';
  static String environmentWeatherMeteoblueQuota(int used, int limit) =>
      'За год использовано $used из $limit кредитов meteoblue';
  static const String environmentWeatherCheckKey = 'Проверить ключ';
  static const String environmentWeatherDeleteKey = 'Удалить ключ';
  static const String environmentWeatherShowKey = 'Показать';
  static const String environmentWeatherHideKey = 'Скрыть';
  static const String environmentWeatherKeyValid = 'Ключ работает';
  static const String environmentWeatherKeyMissing = 'Введите API-ключ';
  static String environmentWeatherKeyError(String reason) =>
      'Ключ не принят: $reason';
  static String environmentWeatherQuota(int used, int limit) =>
      'Сегодня использовано $used из $limit записей';
  static const String environmentWeatherQuotaUnknown =
      'Счётчик записей за сегодня недоступен';
  static const String environmentWeatherCompare = 'Сравнить прогнозы';
  static const String weatherComparisonTitle = 'Сравнение прогнозов';
  static const String weatherComparisonHint =
      'Все источники запрашиваются для одной точки и одного времени. '
      'Таблица показывает, насколько прогнозы расходятся; на расчёт плана '
      'она не влияет.';
  static const String weatherComparisonMetric = 'Показатель';
  static const String weatherComparisonDate = 'Дата сравнения';
  static const String weatherComparisonDateHint =
      'Меняет только прогноз в таблице, дата гонки остаётся прежней.';
  static const String weatherComparisonPlace = 'Где сравнивать';
  static const String weatherComparisonPlaceStart = 'Старт';
  static const String weatherComparisonPlaceKm = 'Километр';
  static const String weatherComparisonPlaceMap = 'На карте';
  static const String weatherComparisonKm = 'Километр трека';
  static const String weatherComparisonKmHint = 'Например, 42.5';
  static const String weatherComparisonApplyKm = 'Показать';
  static const String weatherComparisonKmInvalid =
      'Введите число километров в пределах трека';
  static const String weatherComparisonPickPoint = 'Выбрать точку на карте';
  static const String weatherComparisonMapTitle = 'Точка сравнения';
  static const String weatherComparisonMapTrack = 'Трек';
  static const String weatherComparisonMapHint =
      'Коснитесь трека: точка притянется к ближайшей точке маршрута.';
  static const String weatherComparisonLoading =
      'Запрашиваем источники прогноза…';
  static const String weatherComparisonNoData = 'Ни один источник не ответил';
  static const String weatherComparisonRefresh = 'Обновить';
  static String weatherComparisonSummary(
    String time,
    String km,
    String coords,
  ) => '$time · $km км · $coords';
  static String weatherComparisonError(String source, String reason) =>
      '$source: $reason';
  static const String weatherComparisonMode = 'Режим';
  static const String weatherComparisonTemperature = 'Температура, °C';
  static const String weatherComparisonApparent = 'Ощущается, °C';
  static const String weatherComparisonHumidity = 'Влажность, %';
  static const String weatherComparisonPrecip = 'Осадки, мм';
  static const String weatherComparisonWind = 'Ветер, м/с';
  static const String weatherComparisonWindDirection = 'Направление ветра';
  static const String weatherComparisonSnow = 'Снег, см';
  static const String weatherComparisonSoil = 'Влажность почвы, %';
  static const String weatherComparisonConditions = 'Условия';
  static const String weatherComparisonModeForecast = 'Прогноз';
  static const String weatherComparisonModeNormals = 'Нормы';
  static const String weatherComparisonModeHistorical = 'Архив';
  static const String weatherComparisonNoValue = '—';
  static const String weatherConditionClear = 'Ясно';
  static const String weatherConditionPartly = 'Переменная облачность';
  static const String weatherConditionCloudy = 'Облачно';
  static const String weatherConditionFog = 'Туман';
  static const String weatherConditionDrizzle = 'Морось';
  static const String weatherConditionRain = 'Дождь';
  static const String weatherConditionSnow = 'Снег';
  static const String weatherConditionThunder = 'Гроза';
  static const String environmentShoesTitle = 'Кроссовки';
  static const String environmentShoesHint =
      'Трейловые кроссовки — эталон (1.00). Дорожные легче на асфальте, но '
      'тяжелее в грязи; трейловый протектор цепляется на асфальте, шипастые '
      'выигрывают на снегу.';
  static const String environmentStartDate = 'Дата старта';
  static const String environmentStartTime = 'Время старта';
  static const String environmentStartZone = 'Пояс старта';
  static const String environmentStartZoneAuto =
      'Определится по треку при расчёте погоды';
  static const String environmentStartTimeFromLimits = 'из лимитов';
  static String environmentStartTimeValue(String time, String? source) =>
      source == null ? time : '$time · $source';
  static const String environmentGroomedSnow = 'Укатанный снег';
  static const String environmentGroomedSnowHint =
      'Трассу укатали или натоптали: эффективная глубина снега меньше.';
  static const String environmentNoForecast = 'Нет прогноза';
  static const String environmentNoForecastHint =
      'Для этой даты прогноза нет: будут климатические нормы или '
      'статистический прогноз, погодная полоса на графике не рисуется.';
  static const String environmentDisable = 'Отключить';
  static const String environmentNoTrack =
      'Сначала загрузите трек GPX в горном режиме';
  static const String environmentLoading =
      'Считаем покрытие и погоду по треку…';
  static const String environmentRefresh = 'Обновить данные';
  static String environmentUpdatedLabel(
    int hour,
    int minute, {
    int? day,
    int? month,
  }) {
    final time =
        '${hour.toString().padLeft(2, '0')}:'
        '${minute.toString().padLeft(2, '0')}';
    if (day == null || month == null) return 'обновлено $time';
    return 'обновлено $day.${month.toString().padLeft(2, '0')} $time';
  }

  static String environmentCoverage(int percent) => 'Покрытие OSM: $percent%';

  static String environmentCoverageWithRaster(
    int osmPercent,
    int rasterPercent,
  ) => 'Покрытие OSM: $osmPercent%, растр: +$rasterPercent%';
  static String environmentWeatherRange(String temp, String apparent) =>
      'Погода: $temp °C, ощущается $apparent °C';
  static const String shoeRoad = 'Дорожные (плоские)';
  static const String shoeTrail = 'Трейловые (протектор)';
  static const String shoeSpikes = 'Трейловые с шипами';

  static const String elevationChartTitle = 'Профиль трассы';
  static const String elevationChartBackup = 'Резерв';
  static const String elevationChartNoData = 'Нет данных о высоте';
  static const String elevationChartNoElevationNote =
      'Высота в треке не указана — линия условная';
  static const String elevationChartSummaryNoElevation =
      'Набор и сброс не рассчитаны: в треке нет высот';
  static const String elevationChartWholeDistance = '← вся дистанция';
  static const String elevationChartClose = 'Закрыть';
  static const String elevationChartHint =
      'Тап по профилю — подсказка, двойной тап или «Сегмент» — фокус на участке';
  static const String elevationChartSegmentFocus = 'Сегмент';
  static const String elevationChartLegend = 'Уклон, окно 100 м';
  static const String elevationChartAltitudeUnit = 'м';
  static const String elevationChartSnowFactor = 'Снег';

  static String elevationChartAxisKm(String km) => '$km км';

  static String elevationChartPoint({
    required String km,
    required String ele,
    required String grade,
    String? surface,
  }) => '$km км · $ele м · $grade${surface == null ? '' : ' · $surface'}';

  static String elevationChartPointNoElevation({
    required String km,
    String? surface,
  }) =>
      '$km км · высота не указана'
      '${surface == null ? '' : ' · $surface'}';

  static String elevationChartWeather({
    required String time,
    required String percent,
    String? source,
  }) => source == null
      ? 'Погода: $time ($percent)'
      : 'Погода ($source): $time ($percent)';

  static String elevationChartSegmentWeather({
    required String km,
    String? time,
    required String summary,
  }) => time == null
      ? 'Погода в сегменте $km: $summary'
      : 'Погода в сегменте $km, $time: $summary';

  static const String weatherBeforeStart = 'Перед стартом';
  static const String weatherStartDay = 'День старта';
  static const String weatherDayPart = 'днём';
  static const String weatherNightPart = 'ночью';

  static String weatherTemperatureRange(String min, String max) =>
      '$min…$max °C';

  static String weatherApparentRange(String min, String max) =>
      'ощущается $min…$max °C';

  static String weatherPrecipSum(String mm) => 'осадки $mm мм';

  static String weatherPrecipMax(String mm) => 'осадки до $mm мм';

  static String weatherIceEstimate(
    String rangeCm, {
    String? snowCm,
    bool forecast = false,
  }) {
    final snow = snowCm == null ? '' : ' · снег на льду $snowCm см';
    final suffix = forecast ? 'прогноз' : 'оценка';
    return 'Лёд на озере: $rangeCm см ($suffix)$snow';
  }

  static String weatherWindMax(String kmh) => 'ветер до $kmh км/ч';

  /// Направление ветра по 8 румбам. Стрелка показывает, откуда дует ветер.
  static String weatherWindDirection(double degrees) {
    const labels = ['⬆️', '↗️', '➡️', '↘️', '⬇️', '↙️', '⬅️', '↖️'];
    final normalized = ((degrees % 360) + 360) % 360;
    final index = ((normalized + 22.5) ~/ 45) % 8;
    return labels[index];
  }

  /// Скорость ветра в м/с. В данных провайдеров она хранится в км/ч.
  static String weatherWindSpeedFromKmh(double kmh) {
    final ms = kmh / 3.6;
    final text = ms.toStringAsFixed(1);
    return text.endsWith('.0') ? text.substring(0, text.length - 2) : text;
  }

  static String weatherWindValue({String? direction, required double kmh}) =>
      direction == null
      ? '${weatherWindSpeedFromKmh(kmh)} м/с'
      : '$direction ${weatherWindSpeedFromKmh(kmh)} м/с';

  /// Одна половина суток: `днём 🌡 +24 °C (+23 °C), 💧 45–70%`.
  static String weatherPart({
    required String label,
    required String temp,
    String? apparent,
    String? humidity,
  }) {
    final buffer = StringBuffer('$label 🌡 $temp °C');
    if (apparent != null) {
      buffer.write(' ($apparent °C)');
    }
    if (humidity != null) buffer.write(', 💧 $humidity');
    return buffer.toString();
  }

  /// Общие условия дня: осадки, ветер, почва и снег.
  static String weatherConditions({
    String? precip,
    required String wind,
    String? soil,
    String? snow,
  }) {
    final parts = <String>[];
    if (precip != null) parts.add('🌧 $precip мм');
    if (wind.isNotEmpty) parts.add('💨 $wind');
    if (soil != null) parts.add('🪴 $soil');
    if (snow != null) parts.add('❄ $snow см');
    return parts.join(', ');
  }

  static String weatherPreviousDayLine({
    required String date,
    required String dayMax,
    required String nightMin,
    String? precip,
    required String wind,
  }) {
    final parts = <String>['$date 🌡 $dayMax °C $nightMin °C'];
    if (precip != null) parts.add('🌧 $precip мм');
    parts.add('💨 $wind');
    return parts.join(', ');
  }

  static String weatherRaceDayLine({
    required String date,
    String? dayPart,
    String? nightPart,
    required String conditions,
  }) {
    final parts = <String>[
      ?dayPart,
      ?nightPart,
      if (conditions.isNotEmpty) conditions,
    ];
    return '$date - ${parts.join(', ')}';
  }

  // Второй вид погодного блока в профиле трассы — график по трассе.
  static const String weatherGraphHeader = 'Погода';
  static const String weatherGraphToGraph = 'График погоды';
  static const String weatherGraphToText = 'Текст по дням';
  static const String weatherGraphNoData = 'Нет данных о погоде';
  static const String weatherGraphTapHint = 'Тап по графику — значения в точке';
  static const String weatherGraphSwipeToGraph = 'сдвиг по погоде — график';
  static const String weatherGraphSwipeToText =
      'сдвиг по строке значений — текст по дням';
  static const String weatherGraphTemperature = 'Температура, °C';
  static const String weatherGraphApparentLegend = '— факт · --- ощущается';
  static const String weatherGraphPrecipitation = 'Осадки, мм/ч';
  static const String weatherGraphSoil = 'Почва, м³/м³';
  static const String weatherGraphSnow = 'снег';
  static const String weatherGraphSnowTitle = 'Снег';
  static const String weatherGraphWind = 'Ветер, м/с';
  static const String weatherGraphSnowUnit = 'см';

  /// Время в точке: `Сб 14:00`.
  static String weatherDayClock(DateTime time) =>
      '${weatherWeekdayShort(time)} ${weatherClock(time)}';

  /// Часы и минуты через двоеточие.
  static String weatherClock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';

  /// Сокращённый день недели по-русски.
  static String weatherWeekdayShort(DateTime date) {
    const days = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return days[(date.weekday - 1).clamp(0, 6)];
  }

  /// Первая строка под графиком: километр, время и температура.
  static String weatherGraphPoint({
    required String km,
    required String time,
    required String temp,
    required String apparent,
  }) => '$km км · $time · $temp °C (ощущ. $apparent)';

  /// Вторая строка под графиком: осадки, почва (если она уместна), снег и
  /// ветер.
  static String weatherGraphConditions({
    required String precip,
    String? soil,
    required String snow,
    required String wind,
  }) {
    final parts = [
      'осадки $precip мм/ч',
      if (soil != null) 'почва $soil',
      'снег $snow см',
      'ветер $wind м/с',
    ];
    return parts.join(' · ');
  }

  static String weatherSegmentLine({
    required String km,
    String? time,
    required String part,
    required String conditions,
  }) {
    final head = time == null
        ? 'Погода в сегменте $km'
        : 'Погода в сегменте $km, $time';
    return conditions.isEmpty ? '$head - $part' : '$head - $part, $conditions';
  }

  static String weatherBeforeStartLine(String days) =>
      '$weatherBeforeStart: $days';

  static String weatherStartDayLine({String? day, String? night}) {
    final parts = <String>[];
    if (day != null) parts.add('$weatherDayPart $day');
    if (night != null) parts.add('$weatherNightPart $night');
    return '$weatherStartDay: ${parts.join('; ')}';
  }

  static String weatherPlanDayLine({
    required String date,
    String? day,
    String? night,
  }) {
    final parts = <String>[];
    if (day != null) parts.add('$weatherDayPart $day');
    if (night != null) parts.add('$weatherNightPart $night');
    return '$date: ${parts.join('; ')}';
  }

  /// Короткая дата вида `24.07`.
  static String weatherDateShort(DateTime date) {
    final month = date.month.toString().padLeft(2, '0');
    return '${date.day.toString().padLeft(2, '0')}.$month';
  }

  /// Интервал планового времени: `05:20–09:10` или с датами на стыке суток.
  static String weatherTimeRange(DateTime start, DateTime end) {
    String clock(DateTime time) =>
        '${time.hour.toString().padLeft(2, '0')}:'
        '${time.minute.toString().padLeft(2, '0')}';
    final sameDay =
        start.year == end.year &&
        start.month == end.month &&
        start.day == end.day;
    if (sameDay) return '${clock(start)}–${clock(end)}';
    return '${weatherDateShort(start)} ${clock(start)}–'
        '${weatherDateShort(end)} ${clock(end)}';
  }

  static String elevationChartSegment({
    required String ascent,
    required String descent,
  }) => 'Набор $ascent м · сброс $descent м';

  static String elevationChartSummary({
    required String ascent,
    required String descent,
  }) => 'Набор $ascent м, сброс $descent м';

  // Карта трека.
  static const String trackMapTitle = 'Карта трека';
  static const String trackMapWaypoint = 'Точка';
  static String trackMapCheckpoint(int index) => 'ПП $index';
  static const String trackMapBasemap = 'Подложка';
  static const String trackMapLayers = 'Слои карты';
  static const String trackMapLayersTracks = 'Треки мероприятия';
  static const String trackMapLayersMainTrack = 'Основной трек';
  static const String trackMapLayersNoTracks =
      'Других треков в мероприятии нет';
  static const String trackMapLayersLoading = 'Загружаем треки мероприятия…';
  static const String trackMapDisplayColor = 'Цвет';
  static const String trackMapDisplayElevation = 'Подъём';
  static const String trackMapDisplayCoverage = 'Покрытие';
  static const String trackMapSave = 'Защитить загруженные тайлы';
  static const String trackMapSaveTitle = 'Защитить район?';
  static const String trackMapSaveWarning =
      'Предыдущий сохранённый район потеряет защиту. Его тайлы останутся в '
      'кэше, но могут быть удалены при очистке. Защищённым будет только новый '
      'район — для всех подложек.\n\nСохраняются только уже загруженные '
      'тайлы: пролистайте нужные участки и масштабы с интернетом заранее.';
  static const String trackMapCacheHint =
      'Карта запоминает только тайлы, которые вы уже просмотрели с '
      'интернетом. Без сети они откроются с диска. Кнопка сохранения защищает '
      'тайлы района от очистки для всех подложек, включая те, что загрузятся '
      'позже; недостающие она не скачивает.';
  static const String trackMapSavedTour = 'Район защищён для всех подложек.';

  static String trackMapSaved(int tiles) {
    if (tiles <= 0) {
      return 'Район защищён для всех подложек, но в кэше пока нет его тайлов. '
          'Откройте нужные участки и масштабы с интернетом.';
    }
    return 'Район защищён для всех подложек: в кэше $tiles ${_tileWord(tiles)}. '
        'Без сети видны только уже загруженные участки и масштабы.';
  }

  static String _tileWord(int count) {
    final lastTwo = count % 100;
    final last = count % 10;
    if (last == 1 && lastTwo != 11) return 'тайл';
    if (last >= 2 && last <= 4 && (lastTwo < 12 || lastTwo > 14)) {
      return 'тайла';
    }
    return 'тайлов';
  }

  static const String trackMapCacheUnavailable =
      'Файловый кэш недоступен на этой платформе: карту кэширует браузер';
  static const String trackMapNoTrack =
      'Нет трека: сначала загрузите GPX в горном режиме';
  static const String trackMapLoadError = 'Не удалось загрузить треки';
  static const String trackMapNoPoints = 'В треке нет точек для карты';
  static const String trackMapLoading = 'Загружаем трек…';
  static const String trackMapCheckpointLimit = 'Лимит';
  static const String trackMapCheckpointPlan = 'План';
  static const String trackMapCheckpointWeather = 'Погода';
  static const String trackMapCheckpointStop = 'Стоянка';
  static const String trackMapCheckpointDistance = 'Километраж';
  static const String trackMapNoTime = '—';
  static const String trackMapRuler = 'Линейка';
  static const String trackMapRulerHint = 'Коснитесь двух точек на карте';
  static const String trackMapSos = 'SOS';
  static const String trackMapSosTitle = 'SOS — мои координаты';
  static const String trackMapSosHint =
      'Отправьте координаты в SMS или через мессенджер';
  static const String trackMapSosLatitude = 'Широта';
  static const String trackMapSosLongitude = 'Долгота';
  static String trackMapSosAccuracy(int meters) => 'Точность: ±$meters м';
  static const String trackMapSosSendSms = 'Отправить SMS';
  static const String trackMapSosShare = 'Поделиться';
  static const String trackMapSosCopy = 'Скопировать';
  static const String trackMapSosCopied = 'Координаты скопированы';
  static const String trackMapSosCopyError =
      'Не удалось скопировать координаты';
  static const String trackMapSosNoPosition =
      'Не удалось получить координаты. Включите геолокацию и попробуйте снова';
  static const String trackMapSosSendError =
      'Не удалось открыть приложение для отправки. Скопируйте координаты вручную';
  static String trackMapSosMessage({
    required String latitude,
    required String longitude,
    required String mapLink,
  }) => 'Мои координаты - $latitude, $longitude\n$mapLink';
  static const String trackMapPointTitle = 'Точка на треке';
  static const String trackMapPointNext = 'До следующего ПП';
  static const String trackMapPointElevation = 'Высота';
  static const String trackMapPointGrade = 'Уклон';
  static const String trackMapPointCoverage = 'Покрытие';
  static const String trackMapPointWeather = 'Погода';
  static String trackMapCheckpointWeatherText({
    required String temp,
    required String apparent,
    String? precip,
    required String wind,
  }) {
    final parts = <String>['$temp° ($apparent°)'];
    if (precip != null) parts.add('🌧 $precip мм');
    parts.add('💨 $wind');
    return '$trackMapCheckpointWeather: ${parts.join(', ')}';
  }

  static const String trackMapPointNoData = 'нет данных';
  static const String trackMapPointWetness = 'Влажность';
  static const String trackMapPointSnow = 'Снег';
  static const String trackMapPointSoil = 'Влажность почвы';
  static const String trackMapPointFord = 'Брод';
  static const String trackMapPointBog = 'Болото';
  static const String trackMapAddMark = 'Ручная метка';
  static const String trackMapAddMarkHint =
      'Коснитесь карты в месте метки. Показ и правка — тапом по метке.';
  static const String trackMapMarkPointHint = 'Коснитесь точки на треке';
  static const String trackMapMarkStartHint = 'Коснитесь начала участка';
  static const String trackMapMarkEndHint =
      'Коснитесь конца участка. Тип покроет отрезок между точками.';
  static const String trackMapMarkTypeTitle = 'Тип отметки';
  static const String trackMapEditMark = 'Метка покрытия';
  static const String trackMapMarkFord = 'Брод';
  static const String trackMapMarkBog = 'Болото';
  static const String trackMapMarkSand = 'Песок';
  static const String trackMapMarkMud = 'Грязь';
  static const String trackMapMarkKurumlik = 'Курумник';
  static const String trackMapMarkRiver = 'Река';
  static const String trackMapMarkIce = 'Лёд';
  static const String trackMapMarkOther = 'Другое';
  static const String trackMapMarkComment = 'Комментарий';
  static const String trackMapMarkDelete = 'Удалить';
  static const String trackMapMarkAdded = 'Метка добавлена';
  static const String trackMapMarkSectionAdded = 'Участок отмечен';
  static const String trackMapMarkDeleted = 'Метка удалена';
  static const String trackMapMarkSaved = 'Метка сохранена';
  static const String trackMapMarkOffTrack =
      'Точка далеко от трека: метка встанет на ближайшую точку';
  static const String trackMapMarkTooShort =
      'Участок слишком короткий: коснитесь дальше по треку';

  // Сервис локации на карте.
  static const String trackMapLive = 'Сервис локации';
  static const String trackMapRaceResultsSetup =
      'Настройте онлайн-результаты в Pace → шестерёнка → '
      '«Онлайн-результаты RaceResult».';
  static const String trackMapRaceResultsNoData =
      'Нет данных онлайн-результатов';
  static const String trackMapRaceResultsCollapse = 'Свернуть результаты';
  static const String trackMapRaceResultsExpand = 'Развернуть результаты';
  static const String trackMapLiveTarget = 'Цель';
  static const String trackMapLiveTrack = 'По треку';
  static const String trackMapLiveDirect = 'Напрямую';
  static const String trackMapLivePlanPace = 'Темп в план';
  static const String trackMapLiveLimitPace = 'Темп в лимит';
  static const String trackMapLiveOverallPace = 'Темп от старта';
  static const String trackMapLiveActualPace = 'Темп сейчас';
  static const String trackMapLiveEta = 'Прогноз';
  static const String trackMapLiveAwaitingStart = 'Ожидание старта';
  static String trackMapLiveStartZoneHint(int radiusM) =>
      'Выход из круга $radiusM м будет считаться стартом';
  static const String trackMapLiveAuto = 'Авто';
  static const String trackMapLivePrev = 'Предыдущий ПП';
  static const String trackMapLiveNext = 'Следующий ПП';
  static const String trackMapLiveWaiting = 'GPS нет';
  static const String trackMapLiveNoSignal = 'GPS нет';
  static const String trackMapLiveStale = 'GPS старый';
  static const String trackMapLiveBad = 'GPS плохой';
  static const String trackMapLiveOffTrack = 'Вне трека';
  static const String trackMapLiveDenied = 'Разрешение на геолокацию не выдано';
  static const String trackMapLiveDeniedForever =
      'Геолокация запрещена. Включите её в настройках приложения';
  static const String trackMapLiveServicesDisabled =
      'Включите службу геолокации в настройках телефона';
  static const String trackMapLiveUnsupported =
      'Сервис локации доступен только на телефоне';
  static const String trackMapLivePassed = 'Пройден';
  static const String trackMapLiveAtCheckpoint = 'На ПП';
  static const String trackMapLiveRaceDay = 'День';
  static const String trackMapLiveNoCheckpoints =
      'В таблице нет чекпойнтов с километражем';
  static const String trackMapLiveRecenter = 'Показать меня и цель';
  static const String trackMapLiveMe = 'Моё положение';
  static const String trackMapLiveMinimize = 'Свернуть панель';
  static const String trackMapLiveExpand = 'Развернуть панель';
  static const String trackMapLiveBeforePlan = 'до плана';
  static const String trackMapLiveBeforeLimit = 'до лимита';

  static String paceElevationSegmentTitle(String from, String to) =>
      'Участок $from – $to';
  static const String paceTrackPrimary = 'Основной';
  static const String paceTrackBackup = 'Резервный';
  static const String paceTrackImportTitle = 'Загрузить трек';
  static const String paceTrackImportSlot = 'В какой слот загрузить';
  static const String paceTrackPickCancelled = 'Файл не выбран';
  static const String paceTrackReadError = 'Не удалось прочитать файл';
  static const String paceTrackParsing = 'Разбор трека…';
  static const String paceTrackFileTooLarge =
      'Файл больше 50 МБ — выберите трек меньшего размера';
  static const String paceTrackParseErrorPrefix = 'Трек не загружен: ';
  static const String paceTrackNoElevationTitle = 'В треке нет высот';
  static const String paceTrackNoElevationWarning =
      'Профиль будет условной ровной линией, а подъёмы и спуски не будут '
      'учтены в плане.';
  static const String paceTrackNoElevationHint =
      'Трек с сохранёнными высотами (ELE) позволит точно показать и учесть '
      'все подъёмы и спуски.';
  static const String paceTrackNoElevationCheckbox =
      'Получить примерные высоты';
  static const String paceTrackNoElevationCheckboxHint =
      'Open-Meteo / Copernicus DEM, около 90 м. Займёт несколько секунд.';
  static const String paceTrackContinue = 'Продолжить';
  static const String paceTrackElevationFetching = 'Получаем примерные высоты…';
  static const String paceTrackElevationFailed =
      'Не удалось получить примерные высоты. Трек сохранён без высот.';
  static const String paceTrackImportModeTitle = 'Что обновить из трека';
  static const String paceTrackImportFinishOnly = 'Только общую дистанцию';
  static const String paceTrackImportCheckpoints =
      'Финиш и чекпойнты (сравнить)';
  static const String paceTrackImportFinishOnlyHint =
      'Меняется только финиш, остальные ПП не трогаем.';
  static const String paceTrackImportOverwriteTitle = 'Заменить трек?';
  static const String paceTrackImportOverwriteBody =
      'В выбранном слоте уже есть трек. Заменить его новым файлом?';
  static const String paceTrackImportReplace = 'Заменить';
  static const String paceTrackImportFinishBeforeLast =
      'Финиш трека раньше последнего ПП. Проверьте трек или таблицу.';
  static const String paceTrackImportNonMonotonic =
      'После импорта расстояния перестали возрастать. Изменения не применены.';
  static const String paceTrackImportApplied = 'Трек загружен';
  static const String paceTrackImportNeedsUnlock =
      'Таблица заблокирована. Разблокировать и загрузить трек?';
  static const String paceTrackImportUnlockAction = 'Разблокировать';
  static const String paceTrackCompareTitle = 'Сравнение с треком';
  static const String paceTrackCompareColumn = 'Колонка';
  static const String paceTrackCompareNow = 'Сейчас, км';
  static const String paceTrackCompareTrack = 'По треку, км';
  static const String paceTrackCompareDelta = 'Δ, км';
  static const String paceTrackCompareApply = 'Применить';
  static const String paceTrackCompareNoMatch = 'нет совпадения';
  static const String paceCheckpointFileTitle = 'Загрузить чекпойнты';
  static const String paceCheckpointFileHint =
      'Выберите отдельный GPX с точками ПП/КП. Километраж считается по '
      'загруженному треку; финиш не меняется.';
  static const String paceCheckpointNoTrack =
      'Сначала загрузите трек дистанции';
  static const String paceCheckpointNoPoints =
      'В файле нет точек с координатами';
  static const String paceCheckpointApplied = 'Чекпойнты загружены';
  static const String paceCheckpointReplaceTitle = 'Заменить чекпойнты?';
  static const String paceCheckpointReplaceBody =
      'Для дистанции уже загружен файл чекпойнтов. Заменить его?';
  static const String paceCheckpointChoose = 'Точка для колонки';
  static const String pacePlacesTitle = 'Знаковые места на карте';
  static const String pacePlacesHint =
      'Выберите один или несколько GPX с точками. Они появятся слоями на '
      'карте трека, но не станут дистанцией.';
  static const String pacePlacesApplied = 'Слои точек добавлены';
  static const String pacePlacesEmpty = 'Слои точек не загружены';
  static const String pacePlacesListTitle = 'Загруженные слои';
  static const String pacePlacesRemove = 'Убрать слой';
  static const String pacePlacesAddMore = 'Добавить файлы';
  static const String pacePlacesLayerLabel = 'Знаковые места';
  static const String paceTrackStartPromptTitle = 'Старт трека';
  static const String paceTrackStartPromptBody =
      'Трек начинается далеко от точки Start. Что считать стартом?';
  static const String paceTrackStartAtPoint = 'Ближайшая точка трека';
  static const String paceTrackStartAsIs = 'Начало трека как есть';
  static const String paceTrackStartLabel = 'Старт';
  static const String paceTrackFinishLabel = 'Финиш';

  static const String paceScaleFit = 'Масштаб: вписать';
  static const String paceScaleActual = 'Масштаб: 1:1';

  static const String paceTotalTime = 'Общее время';
  static const String paceLimitPace = 'Темп в лимит';
  static const String pacePlannedTime = 'Итоговое время';
  static const String pacePlannedPace = 'Итоговый темп';

  static const String paceTotalTimeDescription =
      'Общее время по данным строки «Лимит»: сумма переходов от старта '
      'до последнего заполненного пункта.';
  static const String paceLimitPaceDescription =
      'Итоговый темп всей дистанции по данным строки «Лимит».';
  static const String pacePlannedPaceDescription =
      'Итоговый темп по данным строки «План».';
  static const String pacePlannedTimeDescription =
      'Длительность плана: разница между плановым стартом и плановым '
      'финишем.';

  static const String paceLongPressColumn = 'Долгое нажатие выделяет колонку';
  static const String paceEnterText = 'Введите текст';

  // Pace и Ultra: фиксация и печать.
  static const String paceLockTitle = 'Фиксация';
  static const String paceLockTable = 'Зафиксировать таблицу';
  static const String paceUnlockTable = 'Разблокировать таблицу';
  static const String paceLockLimits = 'Зафиксировать лимиты';
  static const String paceUnlockLimits = 'Разблокировать лимиты';
  static const String paceLockAll = 'Зафиксировать все';
  static const String paceUnlockAll = 'Разблокировать все';
  static const String paceLockPaper = 'Зафиксировать в бумаге';

  static const String pacePrintTitle = 'Печать таблицы';
  static const String pacePrintOrientation = 'Ориентация страницы:';
  static const String pacePrintPortrait = 'Вертикально';
  static const String pacePrintLandscape = 'Горизонтально';
  static const String pacePrintDescription =
      'Печать откроет системный диалог: можно выбрать сетевой '
      'принтер или сохранить документ в PDF. Кнопки Word и Excel '
      'сохраняют таблицу в соответствующий файл.';
  static const String pacePrintAction = 'Печать';
  static const String pacePrintWord = 'Word';
  static const String pacePrintExcel = 'Excel';

  // Pace и Ultra: плановые расчёты.
  static const String paceEnterPlannedTime = 'Введите итоговое время';
  static const String paceEnterPlannedPace = 'Введите итоговый темп';
  static const String paceFillDistance =
      'Заполните расстояние в ряду «Расстояние, км»';
  static const String paceFillStartTime = 'Заполните время старта';
  static const String paceInputModeTitle = 'Как считать план?';
  static const String paceInputModeFlat = 'Из асфальта/истории';
  static const String paceInputModeAdjusted = 'Задать время/темп';
  static const String paceInputDistance = 'Дистанция, км';
  static const String paceInputPace = 'Темп, мин/км';
  static const String paceInputTime = 'Время на дистанции';
  static const String paceInputRouteDistance = 'Дистанция маршрута';
  static const String paceInputAdjustedPace = 'Ходовой темп, мин/км';
  static const String paceInputAdjustedTime = 'Итоговое время';
  static const String paceInputUseTracks =
      'Использовать личную модель по трекам';
  static const String paceInputUseTracksHint =
      'Заполнит поля по вашим загруженным трекам и заблокирует ручной ввод';
  static const String paceInputModelSwitchHint =
      'Обычная — плоская кривая или km-effort по вашим трекам. '
      'Очки выносливости — замедление от расхода очков на покрытие, снег, '
      'жару и уклон. Модель уже учитывает падение темпа с дистанцией.';
  static const String paceInputRiegelPersonalHint =
      'Не применяется: личная модель уже учитывает падение темпа с дистанцией.';
  static const String paceInputRiegel =
      'Рассчитать падение темпа по формуле Ригеля';
  static const String paceInputRiegelHint =
      'Время растёт с дистанцией: T = T₀ · (D / D₀)^k. '
      'k ≈ 1.06 или подобран по вашим трекам.';
  static const String pacePredictionSummary = 'Прогноз ровного темпа';
  static const String pacePredictionAsphaltBasis = 'асфальтовых треков';
  static const String pacePredictionTrailBasis = 'трейловых длиннее';
  static const String pacePredictionTracksBasis = 'треков в модели';
  static const String pacePredictionModelFlat = 'по дистанции';
  static const String pacePredictionModelKm = 'по km-effort';
  static const String pacePredictionModelEndurance = 'по очкам выносливости';
  static const String pacePredictionError = 'ошибка';
  static const String pacePredictionRange = 'диапазон 80%';
  static const String pacePredictionRough = 'грубая оценка';
  static const String pacePredictionNoWeather = 'без погоды не учтено';
  static const String pacePredictionExtrapolated = 'далеко за пределами данных';
  static const String pacePredictionUnavailable =
      'Нет загруженных треков с временем. Добавьте их в «Калибровку».';
  static const String paceInputStopsLabel = 'Стоянки, мин';
  static const String paceInputPreviewFlat = 'Плоский';
  static const String paceInputPreviewCalc = 'расчётный';
  static const String paceInputPreviewTotal = 'итог';
  static const String paceInputPreviewStops = 'со стоянками';
  static const String paceInputMinutesShort = 'мин';
  static const String paceInputPreviewUnavailable = 'Предпросмотр недоступен';

  /// Подпись плана по опорному забегу: «из 21 км за 1:30 + Ригель».
  static String pacePlanSourceFrom(String distance, String time) =>
      'из $distance за $time + Ригель';

  /// Подпись плана по плоскому темпу.
  static String pacePlanSourceFlat(String pace) => 'из плоского темпа $pace';

  /// Добавка к подписи, когда включён пересчёт по Ригелю.
  static const String pacePlanSourceRiegelSuffix = ' + Ригель';

  /// Подпись плана по итоговому (ходовому) темпу.
  static String pacePlanSourceAdjusted(String pace) =>
      'для итогового темпа $pace';

  /// Подпись плана по личной модели треков без слова «План»:
  /// «по личной модели (km-effort)», «(очки выносливости)» или
  /// «(дистанция)».
  static String pacePlanSourcePersonal({
    required bool kmEffort,
    bool endurance = false,
  }) {
    final model = endurance
        ? 'очки выносливости'
        : (kmEffort ? 'km-effort' : 'дистанция');
    return 'по личной модели ($model)';
  }

  static String _tracksWord(int count) {
    final mod100 = count % 100;
    if (mod100 >= 11 && mod100 <= 14) return 'треков';
    return switch (count % 10) {
      1 => 'трек',
      2 || 3 || 4 => 'трека',
      _ => 'треков',
    };
  }

  static String _visitsWord(int count) {
    final mod100 = count % 100;
    if (mod100 >= 11 && mod100 <= 14) return 'заходов';
    return switch (count % 10) {
      1 => 'заход',
      2 || 3 || 4 => 'захода',
      _ => 'заходов',
    };
  }

  static const String paceRecalcTitle = 'Пересчитать план?';
  static const String paceRecalcAction = 'Пересчитать';

  static const String pacePlanRewriteKeepStart =
      'Плановые данные будут переписаны, кроме времени старта. '
      'Средний темп рассчитается по введённому времени и расстоянию.';
  static const String pacePlanRewriteUseLimit =
      'Плановые данные будут переписаны. Время старта будет взято из '
      'ряда «Лимит». Средний темп рассчитается по введённому времени '
      'и расстоянию.';
  static const String pacePlanRewriteKeepStartPace =
      'Плановые данные будут переписаны, кроме времени старта. '
      'Плановый темп будет заполнен введённым значением.';
  static const String pacePlanRewriteUseLimitPace =
      'Плановые данные будут переписаны. Время старта будет взято из '
      'ряда «Лимит». Плановый темп будет заполнен введённым значением.';

  // Pace и Ultra: статусы и семантика.
  static const String pacePlanBehind = 'Позже плана';
  static const String paceBehindLimit = 'Позже лимита';
  static const String paceCloseToLimit = 'Близко к лимиту';

  static String paceDistanceTitle(String event) => 'Дистанция $event';

  static String paceDistanceRemoveTitle(String event) =>
      'Удалить дистанцию · $event';

  static String paceCheckpoints(int count) => '$count ПП';

  static String paceDistanceOption(String name, int count) =>
      '$name ($count ПП)';

  static String paceCheckpointsRange(int max) =>
      'Количество ПП должно быть от 1 до $max';

  static String paceNoteTitle(String column) => 'Заметка: $column';

  static String paceEventSemantic(String label) => 'Событие: $label';

  static String paceLimitSemantic(String time) => 'Лимит, $time';

  static String pacePlanSemantic(String time) => 'План, $time';

  static String pacePrintFailed(Object error) =>
      'Не удалось подготовить печать: $error';

  static String paceSaveFailed(Object error) =>
      'Не удалось сохранить файл: $error';

  static String paceTotalTimeLine(String value) => 'Общее время - $value';

  static String paceTotalAscentLine(String value) => 'Набор - $value';

  static String paceTotalDescentLine(String value) => 'Сброс - $value';

  static String paceLimitPaceLine(String value) => 'Темп в лимит - $value';

  static String pacePlannedPaceLine(String value) => 'Итоговый темп - $value';

  static String pacePlannedTimeLine(String value) => 'Итоговое время - $value';

  // Подписи клавиш для screen reader.
  static const String keyClearHistory =
      'Очистить. Долгое нажатие — очистить историю';
  static const String keyResetField = 'Сбросить поле';
  static const String keyDelete = 'Удалить';
  static const String keyDoubleZero = 'Два нуля';
  static const String keyTripleZero = 'Три нуля';
  static const String keyDone = 'Готово';
  static const String keyColon = 'Двоеточие';
  static const String keyDot = 'Точка';
  static const String keyFractionSlash = 'Дробная черта';
  static const String keySquareRoot = 'Квадратный корень';
  static const String keyPower = 'Степень';
  static const String keyDivide = 'Разделить';
  static const String keyMultiply = 'Умножить';
  static const String keyPercent = 'Процент';
  static const String keySignToggle = 'Плюс или минус';
  static const String keyEquals = 'Равно';
  static const String keyOpenParen = 'Открывающая скобка';
  static const String keyCloseParen = 'Закрывающая скобка';

  // PDF-таблица.
  static const String printPlanTitle = 'uRunCalc — таблица плана';
  static const String printTimeLimit = 'Время (лимит)';
  static const String printElevationRow = 'D+/D−';

  static String printPage(int page, int total) => 'Страница $page из $total';

  static String printLimitSummary(String time, String pace) =>
      'Общее время: $time    Темп в лимит: $pace';

  static String printPlanSummary(String pace, String time) =>
      'Итоговый темп: $pace    Итоговое время: $time';

  static String printTrackSummary(String label) => 'Трек: $label';

  static String printElevationSummary(String ascent, String descent) =>
      'Набор: $ascent м    Сброс: $descent м';

  // Обучающий тур Ultra.
  static const String ultraTourMenu = 'Обучение';
  static const String ultraTourEvent = 'Обучение';
  static const String ultraTourDistance = 'GRUT T100';
  static const String ultraTourSkip = 'Пропустить';
  static const String ultraTourNext = 'Далее';
  static const String ultraTourBack = 'Назад';
  static const String ultraTourIntroLabel = 'Знакомство';
  static const String ultraTourIntro =
      'Это калькулятор для планирования ультра-забега. '
      'Сейчас пройдёмся по основному функционалу.';
  static const String ultraTourDone = 'Готово';
  static const String ultraTourSkipped = 'Тур пропущен';
  static const String ultraTourPreparing =
      'Готовим демонстрационную дистанцию…';
  static const String ultraTourAborted = 'Не удалось запустить обучение';
  static const String ultraTourTrackMissing =
      'Не удалось подготовить трек для обучения';
  static const String ultraTourMapGear =
      'Покажем трек на карте. Открываем настройки.';

  static const String ultraTourCheckpoints =
      'Количество чекпойнтов на дистанции: 6 промежуточных пунктов. '
      'Колонки Start, 1…6 и Finish.';

  static const String ultraTourLimits =
      'Заполняем лимитное время для каждого чекпойнта — от старта до финиша.';

  static const String ultraTourDistances =
      'Заполняем, на каком километре находится каждый чекпойнт.';

  static const String ultraTourPaces =
      'Посчитались промежуточные темпы, если идти в лимит на каждом '
      'чекпойнте. Красный — самый быстрый темп, жёлтый — второй по скорости.';

  static const String ultraTourGear =
      'Дальше понадобится трек. Открываем настройки таблицы.';

  static const String ultraTourGpxItem =
      'Загружаем трек GPX — из него подтянутся километраж и высоты.';

  static const String ultraTourGpxBusy =
      'Читаем трек и подставляем расстояния до чекпойнтов…';

  static const String ultraTourElevation =
      'Появились данные по набору и спуску: трек разобран, высоты '
      'разложены по сегментам.';

  static const String ultraTourProfileToggle =
      'Нажмём на ↑↓, чтобы раскрыть профиль трассы прямо в таблице.';

  static const String ultraTourProfileStrip =
      'Профиль трассы. Можно нажать на него и посмотреть подробнее.';

  static const String ultraTourPlanGear =
      'Рассчитаем план по своему темпу. Открываем настройки.';

  static const String ultraTourPlanItem = 'Открываем расчёт плана.';

  static const String ultraTourPlanDialog =
      'Вводим свой темп 6:00 — как если бы бежали эту дистанцию по асфальту '
      'без препятствий.';

  static const String ultraTourPlanRows =
      'План посчитан с поправкой на рельеф. Время можно править вручную — '
      'следующие сегменты пересчитаются автоматически.';

  static const String ultraTourPlanStart =
      'Исправляем плановое время старта на 05:05 — все сегменты сдвигаются.';

  static const String ultraTourNutrition =
      'Сверху записаны автоматически рассчитанные нормы воды и еды. '
      'В клетках можно писать своё.';

  static const String ultraTourSurfaceGear =
      'Подтянем покрытие трассы. Открываем настройки.';

  static const String ultraTourSurfaceItem = 'Открываем покрытие.';

  static const String ultraTourSurfaceDialog =
      'Выбираем IO LULC 2021 и применяем.';

  static const String ultraTourSurfaceApplied =
      'Подтягивается покрытие трассы — план будет скорректирован под эти '
      'условия.';

  static const String ultraTourWeatherGear =
      'Теперь учтём погоду на дату забега. Открываем настройки.';

  static const String ultraTourWeatherItem = 'Открываем погоду.';

  static const String ultraTourWeatherDialog =
      'Дата 26.07.2026, время старта 05:00.';

  static const String ultraTourPlanAdjusted =
      'Теперь план скорректирован на покрытие и погоду.';

  static const String ultraTourProfileOpen =
      'Посмотрим подробный профиль высот.';

  static const String ultraTourProfileLegend =
      'Показаны типы покрытия на трассе и доля дистанции. В скобках — на '
      'сколько покрытие ухудшило время.';

  static const String ultraTourMapItem =
      'Переходим на карту трека: трек, ПП и подложка.';

  static const String ultraTourMapSave =
      'Карта хранит на устройстве только те тайлы, которые вы уже посмотрели '
      'с интернетом: без сети они откроются с диска, даже если кэшу больше '
      'двух недель. Кнопка сохранения не скачивает недостающие тайлы, а '
      'защищает от очистки загруженные тайлы района для всех подложек — '
      'перед сохранением пролистайте нужные участки и масштабы.';

  static const String ultraTourMapSaved =
      'Район сохранён для всех подложек: загруженные тайлы защищены от '
      'очистки и откроются без сети, а тайлы, загруженные в этом районе '
      'позже, тоже попадут под защиту. Приложение показывает, сколько тайлов '
      'района уже в кэше.';

  static const String ultraTourFinish =
      'Тур завершён. Пройти снова можно через шестерёнку → «Обучение».';

  static String ultraTourStep(int step, int total) => 'Шаг $step из $total';
}
