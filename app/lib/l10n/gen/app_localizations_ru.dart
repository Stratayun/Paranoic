// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Russian (`ru`).
class AppLocalizationsRu extends AppLocalizations {
  AppLocalizationsRu([String locale = 'ru']) : super(locale);

  @override
  String get settingsTitle => 'Настройки';

  @override
  String get settingsShellSubtitle => 'Система и оформление';

  @override
  String get licensesTitle => 'Сторонние компоненты';

  @override
  String licensesSearch(int count) {
    return 'Найти библиотеку ($count)';
  }

  @override
  String licensesCount(int count) {
    return 'Лицензий: $count';
  }

  @override
  String get languageSystem => 'Как в системе';

  @override
  String get tabHome => 'Главная';

  @override
  String get tabHomeSubtitle => 'Защита активна · локально';

  @override
  String get tabFiles => 'Файлы';

  @override
  String get tabFilesSubtitle => 'Управление файлами';

  @override
  String get tabMedia => 'Медиа';

  @override
  String get tabMediaSubtitle => 'Фото · видео · аудио';

  @override
  String get tabSecurity => 'Защита';

  @override
  String get tabSecuritySubtitle => 'Папки, ключи и вход';

  @override
  String deleteFailure(Object failed, Object total, Object cause) {
    return 'Не удалось удалить $failed из $total: $cause';
  }

  @override
  String deleteOneQuestion(Object name) {
    return 'Удалить «$name»?';
  }

  @override
  String deleteManyQuestion(Object count) {
    return 'Удалить объектов: $count?';
  }

  @override
  String get commonCancel => 'Отмена';

  @override
  String get commonDelete => 'Удалить';

  @override
  String deleteLogged(Object way, Object result) {
    return 'Удаление: $way, $result';
  }

  @override
  String get lockWrongPassword => 'Неверный пароль';

  @override
  String get lockTooManyAttempts => 'Слишком много попыток. Подождите';

  @override
  String get lockPasswordTooShort => 'Слишком короткий пароль';

  @override
  String get lockRecordDamaged => 'Запись блокировки повреждена';

  @override
  String get lockCheckFailed => 'Не удалось проверить пароль';

  @override
  String lockWaitSeconds(Object reason, Object seconds) {
    return '$reason · ждать $seconds с';
  }

  @override
  String get lockFingerprintNotConfirmedUsePassword =>
      'Отпечаток не подтверждён. Введите пароль';

  @override
  String get lockEnterPassword => 'Введите пароль входа';

  @override
  String get commonPassword => 'Пароль';

  @override
  String get lockChecking => 'Проверка…';

  @override
  String get lockSignIn => 'Войти';

  @override
  String get lockByFingerprint => 'По отпечатку';

  @override
  String get lockHonestNote =>
      'Блокировка закрывает вход в приложение. Файлы шифруют только зашифрованные папки.';

  @override
  String get lockPasswordRemoved => 'Пароль входа убран';

  @override
  String get lockPasswordSet => 'Пароль входа задан';

  @override
  String get lockSetPasswordFirst => 'Сначала задайте пароль входа';

  @override
  String get lockNoFingerprintEnrolled => 'На телефоне не настроен отпечаток';

  @override
  String get lockFingerprintUnavailable =>
      'Отпечаток на этом телефоне недоступен';

  @override
  String get lockFingerprintOn => 'Вход по отпечатку включён';

  @override
  String get lockFingerprintNotConfirmed => 'Отпечаток не подтверждён';

  @override
  String get lockAppPassword => 'Пароль входа';

  @override
  String get lockPasswordIsSet => 'Задан · приложение открывается только с ним';

  @override
  String get lockPasswordNotSet =>
      'Не задан · приложение открывается без пароля';

  @override
  String get commonChange => 'Сменить';

  @override
  String get commonSet => 'Задать';

  @override
  String get commonRemove => 'Убрать';

  @override
  String get lockFingerprintSignIn => 'Вход по отпечатку';

  @override
  String get lockFingerprintCaption => 'Быстрый вход вместо пароля';

  @override
  String get lockSettingsNote =>
      'Блокировка закрывает вход в приложение, но не шифрует файлы. Для шифрования — зашифрованные папки.';

  @override
  String get lockConfirmPassword => 'Подтвердите пароль';

  @override
  String get lockEnterCurrent => 'Введите текущий пароль';

  @override
  String lockMinLength(Object count) {
    return 'Не короче $count знаков';
  }

  @override
  String get lockPasswordsDiffer => 'Пароли не совпадают';

  @override
  String get lockCurrentPassword => 'Текущий пароль';

  @override
  String get lockNewPassword => 'Новый пароль';

  @override
  String get lockRepeatNewPassword => 'Повторите новый пароль';

  @override
  String lockForgottenNote(Object count) {
    return 'Не короче $count знаков. Забытый пароль входа можно сбросить только очисткой данных приложения.';
  }

  @override
  String get commonDone => 'Готово';

  @override
  String get cloudTitle => 'Свой сервер';

  @override
  String get cloudNoConnections => 'Нет подключений';

  @override
  String cloudConnectedCount(Object count) {
    return 'Подключено: $count';
  }

  @override
  String get cloudEmptyRemark =>
      'Ваши файлы — там, где вы решите. Без нас посередине.';

  @override
  String get cloudServers => 'Серверы';

  @override
  String get cloudConnectedInFiles => 'Подключено · есть в Файлах';

  @override
  String get commonConnect => 'Подключить';

  @override
  String get cloudWebdavSubtitle => 'Свой сервер, NAS';

  @override
  String get cloudNextcloudSubtitle => 'Через WebDAV, пароль приложения';

  @override
  String get cloudPasswordNote =>
      'Пароль сервера хранится только запечатанным ключом устройства. Приложение не ходит в сеть без вашей команды.';

  @override
  String get cloudNextcloudSheetSubtitle => 'Адрес сервера и пароль приложения';

  @override
  String get cloudWebdavSheetSubtitle => 'Адрес папки WebDAV';

  @override
  String get cloudServerAddress => 'Адрес сервера';

  @override
  String get cloudAddressHttps => 'Адрес (https://…)';

  @override
  String get cloudLogin => 'Логин';

  @override
  String get cloudAppPassword => 'Пароль приложения';

  @override
  String get cloudConnecting => 'Подключаем…';

  @override
  String cloudConnectedNotice(Object name) {
    return '«$name» подключён и есть в Файлах';
  }

  @override
  String get cloudLoginRefused => 'Сервер не принял логин или пароль.';

  @override
  String get cloudConnectFailed =>
      'Не удалось подключиться. Проверьте адрес (нужен https) и сеть.';

  @override
  String get cloudWebdavServer => 'Сервер WebDAV';

  @override
  String get cloudForgetServer => 'Забыть сервер';

  @override
  String get cloudForgetSubtitle => 'Файлы на сервере не трогаются';

  @override
  String cloudForgotten(Object name) {
    return '«$name» забыт, пароль удалён';
  }

  @override
  String cloudForgetBusy(Object name) {
    return 'Не удалось забыть «$name»: идёт работа с ним';
  }

  @override
  String get cloudTrustNote =>
      'Подключайте только серверы, которым доверяете. Владелец сервера видит всё, что лежит там без шифрования: для личного создайте на сервере зашифрованную папку.';

  @override
  String get labelFavorites => 'Избранное';

  @override
  String get categoryPhoto => 'Фото';

  @override
  String get categoryVideo => 'Видео';

  @override
  String get categoryAudio => 'Аудио';

  @override
  String get categoryDocuments => 'Документы';

  @override
  String get categoryArchives => 'Архивы';

  @override
  String get categoryDownloads => 'Загрузки';

  @override
  String get mediaAll => 'Все';

  @override
  String get mediaAlbums => 'Альбомы';

  @override
  String get securityKeyNotCreated => 'Ключ приложения ещё не создан';

  @override
  String get vaultSaveCopy => 'Сохранить копию';

  @override
  String get commonClose => 'Закрыть';

  @override
  String get viewerZoom => 'Масштаб';

  @override
  String get spaceDevice => 'На устройстве';

  @override
  String get spaceApp => 'В приложении';

  @override
  String openAsTextFailed(Object name) {
    return 'Не удалось открыть «$name» как текст';
  }

  @override
  String get openingElsewhere => 'Открывается в другом приложении';

  @override
  String noAppForExtension(Object ext) {
    return 'Нет приложения для .$ext';
  }

  @override
  String get errorCause => 'Техническая причина';

  @override
  String get errorStack => 'Стек (без личных путей)';

  @override
  String get errorCopy => 'Скопировать ошибку';

  @override
  String get errorCopied => 'Детали ошибки скопированы';

  @override
  String get commonDetails => 'Подробнее';

  @override
  String get recentTitle => 'Недавние файлы';

  @override
  String get recentOff => 'История выключена';

  @override
  String get recentOffRemark => 'Запоминание включается в настройках Главной.';

  @override
  String get recentUnavailable => 'История недоступна';

  @override
  String get recentReopen => 'Откройте список снова.';

  @override
  String get recentEmpty => 'История пуста';

  @override
  String get recentEmptyRemark => 'Здесь появятся открытые файлы.';

  @override
  String get zipReadFailed => 'Не удалось прочитать ZIP-архив.';

  @override
  String sizeBytes(Object n) {
    return '$n Б';
  }

  @override
  String sizeKb(Object n) {
    return '$n КБ';
  }

  @override
  String sizeMb(Object n) {
    return '$n МБ';
  }

  @override
  String get zipInMemory => 'Архив в памяти';

  @override
  String zipSummary(Object count) {
    return 'ZIP · $count файлов · только просмотр';
  }

  @override
  String get commonFolder => 'Папка';

  @override
  String get zipMemoryNote =>
      'Содержимое архива читается в памяти без записи на диск.';

  @override
  String get startJournalDamaged =>
      'Журнал операций не прошёл проверку целостности: в нём есть записи без защиты, хотя ключ устройства уже существует. Так выглядит подмена, поэтому журнал не открыт. Данные не изменены.';

  @override
  String get startKeyUnavailable =>
      'Журнал операций защищён ключом устройства, а ключ сейчас недоступен (связка ключей закрыта или ключ удалён). Данные не изменены.';

  @override
  String get startCoreMissing =>
      'В этой сборке не найдено ядро Paranoic. Переустановите приложение из доверенного источника.';

  @override
  String get startCoreFailed =>
      'Ядро не смогло открыть данные приложения. Данные не изменены.';

  @override
  String get startTitle => 'Paranoic не открыл свои данные';

  @override
  String startCode(Object code) {
    return 'Код: $code';
  }

  @override
  String get jobNewFolder => 'Новая папка';

  @override
  String get jobNewFile => 'Новый файл';

  @override
  String get jobCopy => 'Копирование';

  @override
  String get jobMove => 'Перемещение';

  @override
  String get jobDelete => 'Удаление';

  @override
  String get jobRename => 'Переименование';

  @override
  String get jobRecovery => 'Восстановление';

  @override
  String get jobSave => 'Сохранение';

  @override
  String get jobFailed => 'Не выполнено';

  @override
  String get jobCancelled => 'Отменено';

  @override
  String get jobAttention => 'Требует внимания';

  @override
  String get appFolderUnavailable => 'Папка приложения недоступна';

  @override
  String get documentsSubtitle => 'PDF, Office, книги и текст';

  @override
  String get notesNew => 'Новая заметка';

  @override
  String get textNew => 'Новый текст';

  @override
  String get documentsUnavailable => 'Документы недоступны';

  @override
  String get commonRefreshList => 'Обновите список.';

  @override
  String get documentsPartial => 'Показана часть документов.';

  @override
  String get documentsNotFound => 'Документы не найдены';

  @override
  String get documentsNoteRemark =>
      'Создайте заметку — она останется внутри приложения.';

  @override
  String get documentsFromPlaces =>
      'Файлы из подключённых мест появятся здесь.';

  @override
  String get placeAppFolder => 'Папка приложения';

  @override
  String get placeInternal => 'Внутренняя память';

  @override
  String get placeInternalShort => 'Память';

  @override
  String get placeRemovable => 'Съёмный носитель';

  @override
  String get placeDrive => 'Накопитель';

  @override
  String get placeReadOnly => 'только чтение';

  @override
  String get fileOpenPreview => 'Открыть / предпросмотр';

  @override
  String get fileOpen => 'Открыть';

  @override
  String get fileOpenWith => 'Открыть с помощью';

  @override
  String get fileProperties => 'Свойства';

  @override
  String get fileSelect => 'Выбрать';

  @override
  String get fileCopy => 'Копировать';

  @override
  String get fileMove => 'Переместить';

  @override
  String get fileRename => 'Переименовать';

  @override
  String get fileToArchive => 'В архив';

  @override
  String get fileShare => 'Поделиться';

  @override
  String get fileTransfer => 'Передача';

  @override
  String get fileLabels => 'Метки файла';

  @override
  String get fileMore => 'Ещё';

  @override
  String filesItemsCount(Object count) {
    return '$count объектов';
  }

  @override
  String filesCopyItem(Object what) {
    return 'Копировать $what';
  }

  @override
  String filesMoveItem(Object what) {
    return 'Переместить $what';
  }

  @override
  String get filesDestination => 'Куда';

  @override
  String get filesReadOnlyPlace => 'В это место записывать нельзя';

  @override
  String get filesCopyHere => 'Копировать сюда';

  @override
  String get filesMoveHere => 'Переместить сюда';

  @override
  String get commonOperationFailed => 'Не удалось выполнить операцию';

  @override
  String get filesInvalidOrExistingName =>
      'Такое имя уже есть или оно недопустимо';

  @override
  String get filesNoAppForFile => 'Нет приложения для этого файла';

  @override
  String filesDeletedItem(Object what) {
    return 'Удалено: $what';
  }

  @override
  String get filesDeleteIncomplete => 'Удаление не завершено';

  @override
  String get labelArchive => 'Архив';

  @override
  String get commonCreate => 'Создать';

  @override
  String get filesCreateFolder => 'Папку';

  @override
  String get filesScanDocument => 'Скан документа';

  @override
  String get filesEncryptedVault => 'Зашифрованная папка';

  @override
  String get filesCreateFolderFailed => 'Не удалось создать папку';

  @override
  String get filesSortTitle => 'Сортировка';

  @override
  String get filesSortSubtitle => 'Сохраняется в Настройки → Файлы';

  @override
  String get filesSortByName => 'По имени';

  @override
  String get filesSortByDate => 'По дате';

  @override
  String get filesSortBySize => 'По размеру';

  @override
  String get filesSortByType => 'По типу';

  @override
  String filesCopyQuoted(Object name) {
    return 'Копировать «$name»';
  }

  @override
  String filesMoveQuoted(Object name) {
    return 'Переместить «$name»';
  }

  @override
  String get filesCopyFailed => 'Не удалось скопировать файл';

  @override
  String get filesMoveFailed => 'Не удалось переместить файл';

  @override
  String filesRenamed(Object name) {
    return 'Переименовано: $name';
  }

  @override
  String get filesAddedToFavorites => 'Добавлено в Избранное';

  @override
  String get filesRemovedFromFavorites => 'Убрано из Избранного';

  @override
  String get filesFavoritesUpdateFailed => 'Не удалось обновить Избранное';

  @override
  String filesDeletedQuoted(Object name) {
    return 'Удалено: «$name»';
  }

  @override
  String get filesShowLocation => 'Показать расположение';

  @override
  String get filesRemoveFromFavorites => 'Убрать из Избранного';

  @override
  String get filesAddToFavorites => 'В Избранное';

  @override
  String get filesKindImage => 'Изображение';

  @override
  String get filesContentTypeUnknown => 'Не определён по содержимому';

  @override
  String get commonReadFailed => 'Не удалось прочитать';

  @override
  String get filesPropWhere => 'Где';

  @override
  String get filesPropSize => 'Размер';

  @override
  String get filesPropModified => 'Изменён';

  @override
  String get filesPropContentType => 'Тип по содержимому';

  @override
  String get commonChecking => 'Проверяется…';

  @override
  String get filesComputeHash => 'Посчитать';

  @override
  String get filesComputing => 'Считается…';

  @override
  String get commonBack => 'Назад';

  @override
  String get filesPlaceRoot => 'Корень места';

  @override
  String get filesHere => 'Сюда';

  @override
  String get pickerChooseFolder => 'Выберите папку';

  @override
  String get pickerSelectThisFolder => 'Выбрать эту папку';

  @override
  String get pickerChooseFiles => 'Выберите файлы';

  @override
  String get commonAdd => 'Добавить';

  @override
  String pickerFileTooLarge(Object limit) {
    return 'Больше $limit: такой файл сюда не поместится';
  }

  @override
  String get pickerReadFolderFailed => 'Папку не удалось прочитать';

  @override
  String get commonNothingFound => 'Ничего не найдено';

  @override
  String get commonFolderEmpty => 'Папка пуста';

  @override
  String get pickerNoSubfolders => 'Вложенных папок нет';

  @override
  String get pickerUp => 'Выше';

  @override
  String pickerSearchFileIn(Object title) {
    return 'Найти файл в «$title»';
  }

  @override
  String pickerSearchFolderIn(Object title) {
    return 'Найти папку в «$title»';
  }

  @override
  String get filesUnpinTabFirst => 'Сначала открепите вкладку';

  @override
  String get filesTabPinned => 'Вкладка закреплена';

  @override
  String get filesTabUnpinned => 'Вкладка откреплена';

  @override
  String get filesAllDocuments => 'Все документы';

  @override
  String get filesDownloadsSubtitle => 'Полученные файлы';

  @override
  String commonObjectsCount(Object count) {
    return 'Объектов: $count';
  }

  @override
  String get toolScannerTitle => 'Сканер';

  @override
  String get toolScannerSubtitle => 'Фото и сканы в PDF';

  @override
  String get toolTransferTitle => 'Передача по QR';

  @override
  String get toolTransferSubtitle => 'Локально без облака';

  @override
  String get filesSearchHint => 'Искать файлы и папки';

  @override
  String get filesPlacesSection => 'МЕСТА ХРАНЕНИЯ';

  @override
  String filesUsedSpace(Object value) {
    return 'Занято $value';
  }

  @override
  String get filesDeviceFolders => 'Папки устройства';

  @override
  String get filesConnectFolder => 'Подключить папку';

  @override
  String get filesConnectFolderSubtitle => 'Папка на устройстве или SD';

  @override
  String get filesCloudSubtitle => 'WebDAV · Nextcloud · только доверенные';

  @override
  String get filesToolsSection => 'РАБОТА С ФАЙЛАМИ';

  @override
  String get vaultFolderTitle => 'Зашифрованная папка';

  @override
  String get filesPlacesTitle => 'Места';

  @override
  String get filesFilterInFolder => 'Фильтр в папке…';

  @override
  String get filesSearchEverywhere => 'Везде';

  @override
  String get filesPlaceTitle => 'Место';

  @override
  String get filesFolderOnDevice => 'Папка на устройстве';

  @override
  String get filesNotConnected => 'Не подключены';

  @override
  String get filesTrashTitle => 'Корзина';

  @override
  String get filesCannotConnectFolder => 'Эту папку подключить нельзя';

  @override
  String filesConnectedPlace(Object title) {
    return 'Подключено: $title';
  }

  @override
  String filesSelectedCount(Object count) {
    return 'Выбрано $count';
  }

  @override
  String get commonEmpty => 'Пусто';

  @override
  String get filesDualPane => 'Две панели';

  @override
  String commonSelectedColon(Object count) {
    return 'Выбрано: $count';
  }

  @override
  String get filesSecondPane => 'Вторая панель';

  @override
  String get filesSecondPaneSwitch => 'Вторая панель · сменить место';

  @override
  String get filesMoveShort => 'Перенести';

  @override
  String get filesSelectInLeftPane => 'Выберите файлы в левой панели';

  @override
  String filesSelectedLeft(Object count) {
    return 'Выбрано слева: $count';
  }

  @override
  String get filesStoragesHeader => 'Места';

  @override
  String get filesQuickAccessHeader => 'Быстрый доступ';

  @override
  String get filesBookmarks => 'Закладки';

  @override
  String get filesRecentShort => 'Недавние';

  @override
  String get monthJan => 'янв.';

  @override
  String get monthFeb => 'февр.';

  @override
  String get monthMar => 'марта';

  @override
  String get monthApr => 'апр.';

  @override
  String get monthMay => 'мая';

  @override
  String get monthJun => 'июня';

  @override
  String get monthJul => 'июля';

  @override
  String get monthAug => 'авг.';

  @override
  String get monthSep => 'сент.';

  @override
  String get monthOct => 'окт.';

  @override
  String get monthNov => 'нояб.';

  @override
  String get monthDec => 'дек.';

  @override
  String get filesPropType => 'Тип';

  @override
  String get filesPropLocation => 'Расположение';

  @override
  String get usageApps => 'Приложения';

  @override
  String get usageSystem => 'Система';

  @override
  String get usageOtherFiles => 'Другие файлы';

  @override
  String fileCopyNameWithExt(Object stem, Object ext) {
    return '$stem (копия)$ext';
  }

  @override
  String fileCopyName(Object name) {
    return '$name (копия)';
  }

  @override
  String folderWithDate(Object date) {
    return 'Папка$date';
  }

  @override
  String get unitB => 'Б';

  @override
  String get unitKb => 'КБ';

  @override
  String get unitMb => 'МБ';

  @override
  String get unitGb => 'ГБ';

  @override
  String get unitTb => 'ТБ';

  @override
  String get homeRecentCleared => 'История недавних очищена';

  @override
  String get homeRecentClearFailed => 'Не удалось очистить историю';

  @override
  String get storageStatusCritical => 'Критично';

  @override
  String get storageStatusLow => 'Мало места';

  @override
  String get storageStatusOk => 'В норме';

  @override
  String get homeDeviceStorage => 'Память устройства';

  @override
  String get homeCalculating => 'Считаем…';

  @override
  String homeStorageUsedOfTotal(Object used, Object total) {
    return '$used из $total ГБ';
  }

  @override
  String homeSliceGb(Object title, Object gb) {
    return '$title $gb ГБ';
  }

  @override
  String get homeTasksTitle => 'Задачи';

  @override
  String get homeTasksIdle => 'Нет активных задач';

  @override
  String get homeTimeRecently => 'Недавно';

  @override
  String homeTimeToday(Object hh, Object mm) {
    return 'Сегодня · $hh:$mm';
  }

  @override
  String homeTimeYesterday(Object hh, Object mm) {
    return 'Вчера · $hh:$mm';
  }

  @override
  String get homeRecentTitle => 'Недавнее';

  @override
  String get homeRecentDisabled => 'История недавних выключена в настройках.';

  @override
  String get homeRecentEmptyNote =>
      'Открытые файлы появятся здесь. Содержимое зашифрованных папок не запоминается.';

  @override
  String get homeRecentHiddenNote => 'Отключи скрытие имён для просмотра';

  @override
  String get homeAllHistory => 'Вся история →';

  @override
  String get workspaceDocsSub => 'PDF, Office, текст';

  @override
  String get toolCleanupTitle => 'Очистка';

  @override
  String get workspaceCleanupSub => 'Дубликаты и размеры';

  @override
  String get workspaceTrashSub => 'Удалённые файлы';

  @override
  String get commonSearch => 'Поиск';

  @override
  String get workspaceSearchSub => 'По всем местам';

  @override
  String get workspaceRecentSub => 'Вся история';

  @override
  String sizeGb(Object n) {
    return '$n ГБ';
  }

  @override
  String workspaceAlreadyPinned(Object title) {
    return '«$title» уже в избранном';
  }

  @override
  String workspacePinnedValue(Object value) {
    return 'Закреплено: $value';
  }

  @override
  String get workspacePinTitle => 'Добавить в избранное';

  @override
  String get workspacePinSubtitle => 'Папка, место или инструмент';

  @override
  String get workspacePinDeviceFolder => 'Папка';

  @override
  String get workspacePinDeviceFolderSub =>
      'Выбрать на телефоне или накопителе';

  @override
  String get workspacePlacesSection => 'МЕСТА';

  @override
  String get commonFolders => 'Папки';

  @override
  String get workspaceToolsSection => 'ИНСТРУМЕНТЫ';

  @override
  String get workspacePinFolderTitle => 'Добавить папку';

  @override
  String get workspacePinAction => 'Добавить';

  @override
  String get commonRoot => 'Корень';

  @override
  String get workspaceReorder => 'Порядок';

  @override
  String get workspaceEmptyTitle => 'Здесь пока пусто';

  @override
  String get workspaceEmptyBody =>
      'Отметьте файл или папку звёздочкой в меню «⋮» или добавьте место и инструмент отсюда.';

  @override
  String get workspaceAddPin => 'Добавить';

  @override
  String get workspaceFavoriteFilesSection => 'ПАПКИ И ФАЙЛЫ';

  @override
  String get workspaceSubtitle => 'Места, инструменты, папки и файлы';

  @override
  String get galleryNoDate => 'Без даты';

  @override
  String get commonToday => 'Сегодня';

  @override
  String get commonYesterday => 'Вчера';

  @override
  String get monthJanFull => 'января';

  @override
  String get monthFebFull => 'февраля';

  @override
  String get monthMarFull => 'марта';

  @override
  String get monthAprFull => 'апреля';

  @override
  String get monthMayFull => 'мая';

  @override
  String get monthJunFull => 'июня';

  @override
  String get monthJulFull => 'июля';

  @override
  String get monthAugFull => 'августа';

  @override
  String get monthSepFull => 'сентября';

  @override
  String get monthOctFull => 'октября';

  @override
  String get monthNovFull => 'ноября';

  @override
  String get monthDecFull => 'декабря';

  @override
  String get gallerySortLargest => 'Сначала крупные';

  @override
  String get galleryAllShots => 'Все снимки';

  @override
  String galleryPreviewUnavailable(Object ext) {
    return 'Встроенный просмотр $ext пока недоступен.';
  }

  @override
  String get commonOpenInOtherApp => 'Открыть в другом приложении';

  @override
  String get galleryOpenOtherFailed =>
      'Не удалось передать файл другому приложению';

  @override
  String get galleryImportTitle => 'Импорт в Медиа';

  @override
  String get galleryImportDest => 'Куда скопировать';

  @override
  String get galleryImportHere => 'Импортировать сюда';

  @override
  String get galleryImportFailed => 'Не удалось импортировать файлы';

  @override
  String galleryImportedPartial(Object ok, Object total) {
    return 'Импортировано $ok из $total';
  }

  @override
  String galleryImportedCount(Object count) {
    return 'Импортировано: $count';
  }

  @override
  String galleryMoveCount(Object count) {
    return 'Переместить ($count)';
  }

  @override
  String galleryCopyCount(Object count) {
    return 'Копировать ($count)';
  }

  @override
  String galleryMoveStart(Object total) {
    return 'Перемещение: 0 из $total…';
  }

  @override
  String galleryCopyStart(Object total) {
    return 'Копирование: 0 из $total…';
  }

  @override
  String galleryMoveProgress(Object done, Object total) {
    return 'Перемещение: $done из $total…';
  }

  @override
  String galleryCopyProgress(Object done, Object total) {
    return 'Копирование: $done из $total…';
  }

  @override
  String galleryMovedPartial(Object ok, Object total) {
    return 'Перемещено $ok из $total';
  }

  @override
  String galleryCopiedPartial(Object ok, Object total) {
    return 'Скопировано $ok из $total';
  }

  @override
  String galleryMovedCount(Object count) {
    return 'Перемещено: $count';
  }

  @override
  String galleryCopiedCount(Object count) {
    return 'Скопировано: $count';
  }

  @override
  String get gallerySelectMediaForClean =>
      'Выберите фото или видео для очистки метаданных';

  @override
  String get galleryCleanAndroidOnly =>
      'Очистка метаданных пока доступна на Android';

  @override
  String galleryCleanStart(Object total) {
    return 'Чистые копии: 0 из $total…';
  }

  @override
  String galleryCleanCreating(Object count) {
    return 'Создаём чистые копии ($count)…';
  }

  @override
  String galleryCleanProgress(Object done, Object total) {
    return 'Чистые копии: $done из $total…';
  }

  @override
  String galleryCleanPartial(Object ok, Object total) {
    return 'Чистые копии: $ok из $total';
  }

  @override
  String galleryCleanDone(Object count) {
    return 'Чистые копии готовы: $count · оригиналы не изменены';
  }

  @override
  String get gallerySortAndSettings => 'Сортировка и настройки';

  @override
  String get galleryMediaSection => 'Раздел «Медиа»';

  @override
  String get gallerySortNewest => 'Новые';

  @override
  String get gallerySortOldest => 'Старые';

  @override
  String get commonName => 'Имя';

  @override
  String get galleryGridView => 'Вид сетки';

  @override
  String get galleryGrid3 => '3 в ряд';

  @override
  String get galleryGrid4 => '4 в ряд';

  @override
  String get galleryGrid5 => '5 в ряд';

  @override
  String get galleryGroupByDay => 'Группировать по дням';

  @override
  String get galleryMuteVideos => 'Видео без звука';

  @override
  String get galleryShowPhotoInfo => 'Сведения о снимке под фото';

  @override
  String get gallerySourceFolders => 'Папки-источники';

  @override
  String galleryShowAllHidden(Object count) {
    return 'Показать все ($count скрыто)';
  }

  @override
  String get gallerySourceFoldersHint =>
      'Отключите лишние папки (например голосовые WhatsApp), чтобы они не засоряли галерею и «Аудио».';

  @override
  String get galleryFoldersAfterScan =>
      'Папки появятся после сканирования медиа';

  @override
  String commonKindFilesCount(Object kind, Object count) {
    return '$kind · $count файлов';
  }

  @override
  String get commonWorking => 'Выполняем…';

  @override
  String get galleryMultiSelectHint => 'Долгое нажатие или тап добавляют файлы';

  @override
  String get galleryRecentMedia => 'Недавние медиа';

  @override
  String galleryHiddenFoldersCount(Object count) {
    return 'Скрыто папок: $count';
  }

  @override
  String get gallerySearchHint => 'Поиск по фото, видео и аудио';

  @override
  String get galleryNoAudio => 'Аудио не найдено';

  @override
  String get galleryNoStarred => 'Отмеченные звёздочкой';

  @override
  String get galleryNoPhotoVideo => 'Здесь пока нет фото и видео';

  @override
  String get galleryTryAnotherQuery =>
      'Попробуйте другое слово или очистите фильтр';

  @override
  String get galleryStarTip =>
      'Отметьте файл: «Ещё» → «Метки файла» → «Избранное»';

  @override
  String get gallerySearchingPlaces => 'Ищем во всех подключённых местах';

  @override
  String get galleryActionCopy => 'Копия';

  @override
  String get galleryActionMove => 'Перенос';

  @override
  String get galleryActionStripExif => 'Без EXIF';

  @override
  String get galleryNoAlbums => 'Альбомов пока нет';

  @override
  String get photoEditorAndroidOnly =>
      'Сохранение правок фото пока доступно на Android';

  @override
  String photoEditorSavedCopy(Object name) {
    return 'Сохранена копия: $name';
  }

  @override
  String get commonSaveCopyFailed => 'Не удалось сохранить копию';

  @override
  String get commonEdit => 'Правка';

  @override
  String photoEditorSubtitle(Object name) {
    return '$name · оригинал не меняется';
  }

  @override
  String get commonReset => 'Сбросить';

  @override
  String get photoEditorRotate => 'Повернуть';

  @override
  String get photoEditorFlip => 'Отразить';

  @override
  String get commonSaving => 'Сохраняем…';

  @override
  String get photoEditorCrop => 'Кадрирование';

  @override
  String get photoEditorOriginal => 'Оригинал';

  @override
  String get photoEditorBrightness => 'Яркость';

  @override
  String get viewerOpenDocFailed =>
      'Не удалось открыть. Возможно, файл повреждён или воркер документов недоступен в этой сборке.';

  @override
  String commonOfTotal(Object current, Object total) {
    return '$current из $total';
  }

  @override
  String get viewerNoFileAccess => 'Нет доступа к файлу.';

  @override
  String get viewerPhotoTooLarge =>
      'Фото превышает лимит размера или разрешения для просмотра.';

  @override
  String get viewerPhotoCorrupt =>
      'Не удалось прочитать изображение. Возможно, файл повреждён.';

  @override
  String get viewerPhotoUnavailable => 'Просмотр фото временно недоступен.';

  @override
  String get viewerPhotoOpenFailed =>
      'Не удалось открыть фото. Проверьте формат и доступность файла.';

  @override
  String get commonRetry => 'Повторить';

  @override
  String get viewerCustomMetaTitle => 'Свои метаданные';

  @override
  String get viewerCustomMetaSub =>
      'Создаёт чистую копию без GPS и модели камеры';

  @override
  String get viewerMetaAuthor => 'Автор';

  @override
  String get viewerMetaAuthorHint => 'Имя или подпись';

  @override
  String get viewerMetaDescription => 'Описание';

  @override
  String get viewerMetaDescriptionHint => 'Заметка или комментарий';

  @override
  String get viewerMetaDate => 'Дата';

  @override
  String get viewerMetaDateHint => 'ГГГГ:ММ:ДД ЧЧ:ММ:СС';

  @override
  String get viewerSaveCopyWithTags => 'Сохранить копию с тегами';

  @override
  String get viewerSavingWithMeta => 'Сохраняем копию с метаданными…';

  @override
  String commonSavedItem(Object name) {
    return 'Сохранено: $name';
  }

  @override
  String get viewerWriteMetaFailed => 'Не удалось записать метаданные';

  @override
  String get viewerInfoAndMeta => 'Сведения и метаданные';

  @override
  String get commonFile => 'Файл';

  @override
  String get viewerInPlaceRoot => 'В корне места';

  @override
  String get viewerInVault => 'В зашифрованной папке';

  @override
  String get viewerMetaCamera => 'Камера';

  @override
  String get viewerMetaTaken => 'Дата съёмки';

  @override
  String get viewerMetaGps => 'Геометка GPS';

  @override
  String get viewerMetaPresent => 'Присутствует в файле';

  @override
  String get viewerIsolation => 'Изоляция';

  @override
  String get viewerPhotoIsolated =>
      'Снимок разбирается в изолированном процессе';

  @override
  String get viewerStripMeta => 'Без метаданных';

  @override
  String get viewerCreatingCleanCopy => 'Создаём чистую копию…';

  @override
  String viewerCleanCopySaved(Object name) {
    return 'Чистая копия: $name';
  }

  @override
  String get viewerStripMetaFailed => 'Не удалось очистить метаданные';

  @override
  String get viewerCustomTags => 'Свои теги';

  @override
  String get viewerRotate => 'Поворот';

  @override
  String get viewerFilmstrip => 'Лента';

  @override
  String get viewerExportToEdit =>
      'Для правки сначала сохраните копию из зашифрованной папки';

  @override
  String get commonNext => 'Далее';

  @override
  String get viewerFitScreen => 'Экран';

  @override
  String get viewerOtherAppSub => 'Другое приложение на этом устройстве';

  @override
  String get viewerAddToFavorites => 'В избранное';

  @override
  String get viewerCleanCopyTitle => 'Копия без метаданных';

  @override
  String get viewerCleanCopySub =>
      'Убирает EXIF, GPS и теги · оригинал не меняется';

  @override
  String get viewerDocSearchTitle => 'Поиск в документе';

  @override
  String get viewerPdfPageRemoved => 'Эта страница была убрана из копии';

  @override
  String get viewerPdfPageNote => 'Заметка на странице';

  @override
  String get viewerPdfNoteHint => 'Текст заметки';

  @override
  String get viewerExportToSaveCopy =>
      'Чтобы сохранить копию, сначала извлеките файл из зашифрованной папки';

  @override
  String get viewerPdfExportAndroidOnly =>
      'Сохранение копии PDF с пометками пока доступно на Android';

  @override
  String viewerPdfSavingCopy(Object count) {
    return 'Сохраняем копию PDF ($count стр.)…';
  }

  @override
  String viewerSavedCopyUntouched(Object name) {
    return 'Сохранено: $name · оригинал не изменён';
  }

  @override
  String get viewerPdfSaveCopyFailed => 'Не удалось сохранить копию PDF';

  @override
  String get viewerPdfPages => 'Страницы';

  @override
  String get viewerPdfPagesSub => 'Порядок и удаление сохраняются в копии';

  @override
  String viewerPageNumber(Object num) {
    return 'Страница $num';
  }

  @override
  String get viewerToolScroll => 'Листать';

  @override
  String get viewerToolPen => 'Ручка';

  @override
  String get viewerToolHighlighter => 'Маркер';

  @override
  String get viewerToolText => 'Текст';

  @override
  String get viewerToolSignature => 'Подпись';

  @override
  String get viewerDocumentTitle => 'Документ';

  @override
  String viewerDocumentPages(Object count) {
    return 'Документ · $count стр.';
  }

  @override
  String get viewerReadingTheme => 'Тема чтения';

  @override
  String get viewerThemeLight => 'Светлая';

  @override
  String get viewerThemeSepia => 'Сепия';

  @override
  String get viewerThemeDark => 'Тёмная';

  @override
  String get viewerNoBookmarksHint =>
      'Нет закладок. Значок закладки сверху отмечает текущую страницу.';

  @override
  String get viewerReadingMode => 'Режим чтения';

  @override
  String get viewerReadingModeSub => 'Без панелей · двойное касание возвращает';

  @override
  String get viewerPagesOrderSub => 'Порядок и удаление';

  @override
  String get viewerNoAppShort => 'Нет приложения';

  @override
  String viewerPdfEditPageStatus(Object current, Object total) {
    return 'Правка · страница $current из $total';
  }

  @override
  String viewerPdfPageZoomStatus(Object current, Object total, Object zoom) {
    return 'Страница $current из $total · $zoom%';
  }

  @override
  String get viewerSearchHint => 'Слово или фраза';

  @override
  String get commonFind => 'Найти';

  @override
  String get archivePasswordTitle => 'Пароль архива';

  @override
  String archiveExtractAllFolder(Object name) {
    return '$name (файлы)';
  }

  @override
  String archiveExtractSelectedFolder(Object name) {
    return '$name (выбранные)';
  }

  @override
  String archiveExtractedTo(Object folder) {
    return 'Извлечено в папку «$folder»';
  }

  @override
  String archiveExtractFailed(Object folder) {
    return 'Не удалось извлечь. Возможно, папка «$folder» уже есть.';
  }

  @override
  String get archiveKind7z => 'Архив 7z';

  @override
  String get archiveKindZip => 'Архив ZIP';

  @override
  String get archiveWithPassword => 'С паролем';

  @override
  String get archiveWithoutPassword => 'Без пароля';

  @override
  String get archiveSafetyCheck => 'Проверка содержимого';

  @override
  String get archiveSafetySub =>
      'Пути без выхода за пределы папки, разбор в изолированном процессе';

  @override
  String get archiveTotalSize => 'Объём';

  @override
  String archiveSizeInFiles(Object size, Object count) {
    return '$size в $count файлах';
  }

  @override
  String get archiveWeakCryptoTitle => 'Слабое шифрование';

  @override
  String get archiveWeakCryptoSub => 'ZipCrypto устарел';

  @override
  String get commonNothingSelected => 'Ничего не выбрано';

  @override
  String get archiveExtracting => 'Извлекаем…';

  @override
  String get commonAll => 'Всё';

  @override
  String get archiveExtract => 'Извлечь';

  @override
  String get viewerOpenWithShort => 'Открыть с…';

  @override
  String get archiveZipCryptoWarning =>
      'Часть файлов зашифрована устаревшим ZipCrypto — это слабая защита.';

  @override
  String get archiveReadNote =>
      'Архив читается без распаковки. «Извлечь всё» создаст папку рядом с архивом.';

  @override
  String get bookTocTitle => 'Оглавление';

  @override
  String get bookNoHeadings => 'Заголовков не найдено';

  @override
  String bookSectionsCount(Object count) {
    return 'Разделов: $count';
  }

  @override
  String get bookSliderTip =>
      'Используйте ползунок внизу, чтобы быстро перейти к нужному месту книги.';

  @override
  String get bookReadingSettings => 'Настройки чтения';

  @override
  String get bookChapterJump => 'Переход по главам';

  @override
  String viewerSpreadsheetZoom(Object zoom) {
    return 'Таблица · $zoom%';
  }

  @override
  String viewerDocumentProgressZoom(Object progress, Object zoom) {
    return 'Документ · $progress% · $zoom%';
  }

  @override
  String get viewerDocumentTruncated =>
      'Показана только часть: документ больше предела просмотра.';

  @override
  String get mediaPlaybackUnsupported => 'Этот формат не воспроизводится.';

  @override
  String get mediaMutedBadge => 'без звука';

  @override
  String get videoTrimExportFirst =>
      'Для обрезки сначала сохраните видео из зашифрованной папки';

  @override
  String get videoTrimAndroidOnly => 'Обрезка видео пока доступна на Android';

  @override
  String get videoTrimWaitDuration => 'Подождите загрузки длительности видео';

  @override
  String get videoTrimTooShort => 'Выберите фрагмент длиннее 0,5 с';

  @override
  String get videoTrimSaving => 'Сохраняем фрагмент…';

  @override
  String get videoTrimSuffix => 'фрагмент';

  @override
  String videoTrimSaved(Object name) {
    return 'Фрагмент сохранён: $name';
  }

  @override
  String get videoTrimSaveFailed => 'Не удалось сохранить фрагмент';

  @override
  String get videoCleanCreating => 'Создаём чистую копию видео…';

  @override
  String get commonInfo => 'Сведения';

  @override
  String get videoPropFrame => 'Кадр';

  @override
  String get mediaPropDuration => 'Длительность';

  @override
  String get mediaPropReading => 'Чтение';

  @override
  String get mediaReadDirect => 'Напрямую из папки устройства';

  @override
  String get mediaReadThroughCore => 'Через ядро, без копии на диске';

  @override
  String get videoCleanSub =>
      'Убирает GPS и служебные теги · без перекодирования';

  @override
  String videoTrimRange(Object start, Object end, Object length) {
    return 'Фрагмент $start–$end · $length';
  }

  @override
  String get commonExport => 'Экспорт';

  @override
  String get audioPlayerBadge => 'АУДИО';

  @override
  String editorSavedName(Object name) {
    return 'Сохранено · $name';
  }

  @override
  String editorSaveFailedName(Object name) {
    return 'Не удалось сохранить · $name';
  }

  @override
  String get editorFileChangedTitle => 'Файл изменился';

  @override
  String get editorFileChangedSub =>
      'После открытия его изменили в другом месте. Он не перезаписан.';

  @override
  String get editorSaveAsCopy => 'Сохранить правку копией';

  @override
  String editorSavedAs(Object name) {
    return 'Сохранено как «$name»';
  }

  @override
  String get editorInsertBlockTitle => 'Вставить блок';

  @override
  String get editorMarkdownSub => 'Форматирование Markdown';

  @override
  String get editorHeadingsSection => 'ЗАГОЛОВКИ И ТЕКСТ';

  @override
  String get editorMdH1 => 'H1 Заголовок';

  @override
  String get editorMdH2 => 'H2 Раздел';

  @override
  String get editorMdH3 => 'H3 Подраздел';

  @override
  String get editorMdBold => 'Жирный';

  @override
  String get editorMdItalic => 'Курсив';

  @override
  String get editorMdStrike => 'Зачёркнутый';

  @override
  String get editorListsSection => 'СПИСКИ И БЛОКИ';

  @override
  String get editorMdChecklist => 'Чек-лист (задача)';

  @override
  String get editorMdChecklistSub => '- [ ] Пункт';

  @override
  String get editorMdBulletList => 'Маркированный список';

  @override
  String get editorMdBulletSub => '- Элемент';

  @override
  String get editorMdNumberedList => 'Нумерованный список';

  @override
  String get editorMdNumberedSub => '1. Первый шаг';

  @override
  String get editorMdQuote => 'Цитата';

  @override
  String get editorMdQuoteSub => '> Текст цитаты';

  @override
  String get editorMdCodeBlock => 'Блок кода';

  @override
  String get editorMdCodeSub => '```код```';

  @override
  String get editorMdTable => 'Таблица';

  @override
  String get editorMdTableSub => '2 колонки × 2 строки';

  @override
  String get editorMdTableTemplate =>
      '| Колонка 1 | Колонка 2 |\n| --- | --- |\n| Значение | Значение |\n';

  @override
  String get editorMdLink => 'Ссылка';

  @override
  String get editorMdLinkSub => '[название](https://)';

  @override
  String get editorMdDivider => 'Разделитель';

  @override
  String get editorViewTitle => 'Вид документа';

  @override
  String get viewerThemeGlass => 'Стекло';

  @override
  String get editorSaveChanges => 'Сохранить изменения';

  @override
  String get editorInsertBlockHint =>
      'Вставить блок (H1, список, задача, таблица)…';

  @override
  String get editorUnsavedChanges => 'Есть несохранённые правки';

  @override
  String get commonSave => 'Сохранить';

  @override
  String editorStatusWordsZoom(Object mode, Object words, Object zoom) {
    return '$mode · $words слов · $zoom%';
  }

  @override
  String get editorReplaceHint => 'Заменить на';

  @override
  String editorReplacedCount(Object count) {
    return 'Заменено: $count';
  }

  @override
  String get editorExitReadingMode => 'Выйти из режима чтения';

  @override
  String get editorMarkdownPlaceholder =>
      'Пишите текст или введите / для вставки блока…';

  @override
  String get editorPlainPlaceholder => 'Введите текст…';

  @override
  String get protectionVaultsTitle => 'Зашифрованные папки';

  @override
  String get protectionEnvAlert => 'Требует проверки среды';

  @override
  String get protectionEnvWarn => 'Защита активна · есть предупреждения';

  @override
  String get protectionActive => 'Защита активна';

  @override
  String get protectionLocalOnly => 'Всё на устройстве';

  @override
  String get protectionCenterTitle => 'Центр защиты';

  @override
  String get protectionLockedNotice => 'Зашифрованные папки и просмотр закрыты';

  @override
  String get protectionNoSessions => 'Нет активных сессий';

  @override
  String get protectionLockShort => 'Блок';

  @override
  String get protectionPrivacySection => 'ПРИВАТНОСТЬ И КОНТРОЛЬ';

  @override
  String get protectionBoundariesTitle => 'Состояние защиты';

  @override
  String protectionBoundariesSubHw(String level) {
    return '$level · проверка среды';
  }

  @override
  String get protectionBoundariesSub => 'Ключи телефона и проверка среды';

  @override
  String get protectionBiometricsTitle => 'Вход и автоблокировка';

  @override
  String get protectionBiometricsSub => 'Пароль, отпечаток, экран';

  @override
  String get protectionAddSheetTitle => 'Добавить и зашифровать';

  @override
  String get protectionAddSheetSub => 'Зашифрованные папки и отдельные файлы';

  @override
  String get vaultCreateTitle => 'Создать зашифрованную папку';

  @override
  String get vaultCreateSub => 'Paranoic или Cryptomator · внутри или в папке';

  @override
  String get vaultPinExistingTitle => 'Добавить существующее';

  @override
  String get vaultPinExistingSub =>
      'Выбрать зашифрованную папку и закрепить в списке';

  @override
  String get vaultPinPickerTitle => 'Добавить зашифрованную папку';

  @override
  String get vaultPinPickerAction => 'Закрепить папку';

  @override
  String get vaultNotFoundInFolder =>
      'Здесь нет зашифрованной папки Paranoic или Cryptomator';

  @override
  String get vaultFallbackName => 'Зашифрованная папка';

  @override
  String vaultAlreadyAutoListed(Object name) {
    return 'Папка «$name» уже отображается автоматически';
  }

  @override
  String vaultPinnedFormat(Object name, Object format) {
    return 'Закреплено: $name ($format)';
  }

  @override
  String vaultAlreadyPinned(Object name) {
    return 'Уже закреплено: $name';
  }

  @override
  String vaultFormatInsideApp(Object format) {
    return '$format · Внутри приложения';
  }

  @override
  String get vaultParanoicInsideApp => 'Paranoic · Внутри приложения';

  @override
  String get vaultMediaDisconnected => 'носитель отключён';

  @override
  String vaultUnavailableAt(Object format, Object where) {
    return '$format · недоступно ($where)';
  }

  @override
  String get vaultCurrentlyUnavailable =>
      'Зашифрованная папка сейчас недоступна — подключите носитель или открепите';

  @override
  String get vaultPathResolveFailed =>
      'Не удалось определить путь к зашифрованной папке';

  @override
  String get vaultDeletePermanentWarning =>
      'Зашифрованная папка и все файлы внутри будут удалены с устройства навсегда. Это нельзя отменить.';

  @override
  String vaultDeletedNotice(Object name) {
    return 'Удалена зашифрованная папка: $name';
  }

  @override
  String vaultDeleteFailedNotice(Object name) {
    return 'Не удалось удалить зашифрованную папку «$name»';
  }

  @override
  String get vaultOpenAction => 'Открыть папку';

  @override
  String get vaultShowInFiles => 'Показать в файлах';

  @override
  String get vaultUnpinTitle => 'Открепить из списка';

  @override
  String get vaultUnpinSub => 'Сама папка и файлы на устройстве не удаляются';

  @override
  String vaultUnpinnedNotice(Object name) {
    return 'Откреплено: $name';
  }

  @override
  String get vaultPinTitle => 'Закрепить в списке';

  @override
  String get vaultPinSub => 'Быстрый доступ в разделе «Защита»';

  @override
  String get vaultDeleteTitle => 'Удалить зашифрованную папку';

  @override
  String get vaultDeleteSub =>
      'Удалить зашифрованную папку и всё её содержимое';

  @override
  String get vaultEmptyListTitle => 'Нет зашифрованных папок';

  @override
  String get vaultEmptyListSub =>
      'Нажмите «+», чтобы создать зашифрованную папку или закрепить существующую.';

  @override
  String get vaultNewCryptomatorTitle => 'Новая папка Cryptomator';

  @override
  String get vaultNewParanoicTitle => 'Новая зашифрованная папка';

  @override
  String vaultOpenNamed(Object name) {
    return 'Открыть · $name';
  }

  @override
  String vaultAddNamed(Object name) {
    return 'Добавить «$name»';
  }

  @override
  String vaultExportNamed(Object name) {
    return 'Сохранить незашифрованную копию «$name»';
  }

  @override
  String get vaultFileAdded => 'Файл зашифрован и добавлен.';

  @override
  String get vaultCopySaved => 'Копия сохранена.';

  @override
  String get vaultDeleteFolderWarning =>
      'Внутри зашифрованной папки корзины нет: папка и всё в ней будут удалены навсегда.';

  @override
  String get vaultDeleteFileWarning =>
      'Внутри зашифрованной папки корзины нет: файл будет удалён навсегда.';

  @override
  String vaultAddToNamed(Object name) {
    return 'Добавить в «$name»';
  }

  @override
  String get vaultEncryptToFolder => 'Зашифровать в папку';

  @override
  String vaultAddedFilesCount(Object count) {
    return 'Добавлено файлов: $count';
  }

  @override
  String vaultKeysNamed(Object name) {
    return 'Ключи · $name';
  }

  @override
  String get vaultKeysSub => 'Пароль и ключ восстановления';

  @override
  String get vaultChangePassword => 'Сменить пароль';

  @override
  String get vaultCurrentPasswordNeeded => 'Нужен текущий пароль';

  @override
  String get vaultNewRecoveryKey => 'Новый ключ восстановления';

  @override
  String get vaultOldRecoveryKeyInvalidated =>
      'Старый перестанет работать после проверки';

  @override
  String get vaultPasswordsDiffer => 'Пароли не совпадают.';

  @override
  String get vaultPasswordChanged => 'Пароль изменён.';

  @override
  String get vaultPasswordLabel => 'Пароль папки';

  @override
  String get vaultGenerateKey => 'Создать ключ';

  @override
  String get vaultWriteDownKeyTitle => 'Запишите ключ';

  @override
  String get vaultWriteDownKeySub => 'Он открывает папку без пароля';

  @override
  String get vaultWriteDownKeyBody =>
      'Храните на бумаге, отдельно от устройства. Чтобы убедиться, что ключ записан, введите группы:';

  @override
  String vaultKeyGroup(Object num) {
    return 'Группа $num';
  }

  @override
  String get vaultSaveKey => 'Сохранить ключ';

  @override
  String get vaultKeyGroupsMismatch =>
      'Группы не совпадают. Сверьтесь с записью.';

  @override
  String get vaultRecoveryKeySaved => 'Новый ключ восстановления сохранён.';

  @override
  String get vaultClosedNotice => 'Закрыта';

  @override
  String get vaultBackToFolder => 'К папке';

  @override
  String get vaultPreviewLimitNote =>
      'Предпросмотр доступен для текстовых файлов до 2 МиБ.';

  @override
  String get vaultSaveUnencryptedCopy => 'Сохранить незашифрованную копию';

  @override
  String get vaultUpLevel => 'На уровень выше';

  @override
  String vaultDamagedEntries(Object count) {
    return 'Повреждённые записи · $count';
  }

  @override
  String get vaultFolderName => 'Название папки';

  @override
  String get vaultCreateSubfolder => 'Создать подпапку';

  @override
  String get vaultAddFile => 'Добавить файл';

  @override
  String get vaultSubfolder => 'Подпапка';

  @override
  String get commonPleaseWait => 'Подождите…';

  @override
  String get secErrUnavailable => 'В этой сборке недоступен модуль шифрования.';

  @override
  String get secErrWrongPassword => 'Неверный пароль.';

  @override
  String get secErrWeakPassword => 'Придумайте более длинный и сложный пароль.';

  @override
  String secErrRateLimited(Object seconds) {
    return 'Слишком много попыток. Повторите через $seconds с.';
  }

  @override
  String get secErrLocked => 'Зашифрованная папка закрыта. Откройте её снова.';

  @override
  String get secErrChanged => 'Состояние изменилось. Откройте снова.';

  @override
  String get secErrPasswordTooLong => 'Пароль слишком длинный.';

  @override
  String get secErrQuickUnlockReset =>
      'Быстрый вход нужно настроить заново. Войдите по паролю.';

  @override
  String get secErrBiometricsUnavailable => 'Биометрия сейчас недоступна.';

  @override
  String get secErrFileUnavailable =>
      'Выбранный файл недоступен. Выберите его снова.';

  @override
  String get secErrFileTooLarge => 'Можно добавить файл размером до 15 МиБ.';

  @override
  String get secErrReadForExport =>
      'Не удалось прочитать файл для сохранения копии.';

  @override
  String get secErrExportFailed =>
      'Не удалось сохранить копию. Проверьте файл в выбранной папке.';

  @override
  String get secErrPreviewLimit =>
      'Не удалось открыть предпросмотр. Лимит предпросмотра — 2 МиБ.';

  @override
  String get secErrBadRecoveryKey => 'Ключ восстановления не подходит.';

  @override
  String get secErrInvalidName => 'Проверьте название папки или файла.';

  @override
  String get secErrNameExists => 'Такое имя уже используется.';

  @override
  String get secErrEntryGone => 'Папка или файл больше не доступны.';

  @override
  String get secErrNoWriteAccess =>
      'Нет прав на запись в выбранную папку. Проверьте «Доступ ко всем файлам».';

  @override
  String get secErrUnsupportedFs =>
      'Здесь нельзя создать зашифрованную папку: место или файловая система не поддерживает это.';

  @override
  String get secErrNeedsAttention =>
      'Операция требует проверки — откройте раздел «Задачи».';

  @override
  String get secErrParamsOutOfRange =>
      'Параметры папки выходят за допустимые пределы Android.';

  @override
  String get secErrLimitReached => 'Достигнут лимит размера или памяти.';

  @override
  String secErrGenericCode(Object code) {
    return 'Не удалось прочитать или сохранить данные ($code).';
  }

  @override
  String get secEnterFolderName => 'Введите название папки.';

  @override
  String get vaultRecoveryKeyLabel => 'Ключ восстановления';

  @override
  String get secPasswordShownLead => 'Не переживай, я никому не расскажу.';

  @override
  String get secPasswordShownTail => ' · Пароль виден на экране.';

  @override
  String get secRepeatPassword => 'Повторите пароль';

  @override
  String get secPasswordMinHint => 'Минимум 12 знаков (буквы и цифры).';

  @override
  String get secChecking => 'Проверяем…';

  @override
  String get secUnlockAndChange => 'Открыть и сменить пароль';

  @override
  String get secQuickUnlock => 'Быстрый вход';

  @override
  String get secUsePassword => 'Войти паролем';

  @override
  String get secForgotPasswordKey => 'Забыли пароль? Ключ восстановления';

  @override
  String get commonHide => 'Скрыть';

  @override
  String get commonShow => 'Показать';

  @override
  String get secBoundsTitle => 'Границы защиты (L1 · L2)';

  @override
  String get secBoundsSub =>
      'Аппаратный ключ, сигналы угроз и быстрая блокировка';

  @override
  String get secBoundsAndroidOnly =>
      'Аппаратная проверка Keystore и ThreatProbe активна на Android.';

  @override
  String get secBoundsAlert => 'Обнаружены критичные сигналы среды';

  @override
  String get secBoundsWarn => 'Есть предупреждения среды';

  @override
  String get secBoundsClean => 'Среда чистая · защита активна';

  @override
  String get secBoundsHwKey => 'Аппаратный ключ (L1 KeyInfo)';

  @override
  String get secBoundsApkSig => 'Подпись APK (SHA-256)';

  @override
  String get secBoundsSigOfficial => 'Совпадает с официальным ключом релиза';

  @override
  String get secBoundsSigLocal => 'Локальная / тестовая подпись сборки';

  @override
  String get secBoundsDebugger => 'Отладчик и инъекции (TracerPid)';

  @override
  String get secBoundsDebuggerHit => 'Обнаружено вмешательство в процесс';

  @override
  String get secBoundsDebuggerClean => 'Отладчик и runtime-хуки не обнаружены';

  @override
  String get secBoundsRoot => 'Целостность ОС (root-эвристики)';

  @override
  String get secBoundsRootHit => 'Обнаружены признаки root-доступа';

  @override
  String get secBoundsRootClean => 'Признаки root не обнаружены';

  @override
  String get secBoundsQuickLockSection =>
      'Моментальная блокировка (L2 · Molly-принцип)';

  @override
  String get secBoundsLockNow => 'Заблокировать прямо сейчас';

  @override
  String get secBoundsLockNowSub =>
      'Закрыть зашифрованные папки, просмотрщики и плееры';

  @override
  String get secBoundsAllLocked =>
      'Все секреты заблокированы и выгружены из RAM';

  @override
  String get secBoundsTileTitle => 'Уведомление в шторке Android';

  @override
  String get secBoundsTileSub =>
      'Нажатие на уведомление «Зашифрованная папка открыта» мгновенно закрывает папки';

  @override
  String get secBoundsProtectsTitle => 'От чего Paranoic защищает';

  @override
  String get secBoundsProtectsVaults => 'Закрытые зашифрованные папки';

  @override
  String get secBoundsProtectsVaultsBody =>
      'Имена и содержимое шифруются (Argon2id + XChaCha20-Poly1305). Стойкость зависит от длины пароля.';

  @override
  String get secBoundsProtectsLost => 'Потеря или изъятие телефона';

  @override
  String get secBoundsProtectsLostBody =>
      'Закрытую папку без пароля не открыть, в том числе её копию на другом устройстве.';

  @override
  String get secBoundsProtectsLeaks => 'Утечки в галерею и буферы';

  @override
  String get secBoundsProtectsLeaksBody =>
      'Блокировка стирает расшифрованные картинки из памяти и обрывает воспроизведение.';

  @override
  String get secBoundsLimitsTitle => 'Честные границы системы';

  @override
  String get secBoundsLimitsRoot =>
      'Активный root во время открытого просмотра';

  @override
  String get secBoundsLimitsRootBody =>
      'Если на телефоне есть чужой root в момент, когда папка открыта, он может прочитать экран или память.';

  @override
  String get secBoundsLimitsExported => 'Ранее экспортированные копии';

  @override
  String get secBoundsLimitsExportedBody =>
      'Файлы, которые вы сами экспортировали наружу или отправили в другие приложения, живут вне контроля Paranoic.';

  @override
  String get newVaultTitle => 'Новая зашифрованная папка';

  @override
  String get newVaultSub => 'Формат и место';

  @override
  String get newVaultNoFolder => 'Нет доступной папки';

  @override
  String get newVaultFormat => 'Формат';

  @override
  String get newVaultParanoicNote =>
      'Ключ восстановления и проверка целостности.';

  @override
  String get newVaultCryptomatorNote =>
      'Открывается и в приложениях Cryptomator.';

  @override
  String get newVaultWhere => 'Где хранить';

  @override
  String get newVaultInsideApp => 'Внутри приложения';

  @override
  String get newVaultInFolder => 'В папке';

  @override
  String get newVaultInsideAppNote =>
      'Скрыто от обычных файловых менеджеров; удаляется вместе с приложением.';

  @override
  String get newVaultChangeFolder => 'Изменить папку';

  @override
  String get newVaultPickFolderTitle => 'Где создать зашифрованную папку';

  @override
  String get newVaultCreateHere => 'Создать здесь';

  @override
  String get newVaultNextNamePass => 'Далее: имя и пароль';

  @override
  String get welcomeStepLanguage => 'Язык';

  @override
  String get welcomeStepFiles => 'Доступ к файлам';

  @override
  String get welcomeStepLock => 'Блокировка';

  @override
  String get welcomeStepVault => 'Первая зашифрованная папка';

  @override
  String get welcomeTitle => 'Добро пожаловать в Paranoic';

  @override
  String get welcomeTagline => 'Ваши файлы. Ваши ключи. Ваши решения.';

  @override
  String get welcomeBadgeLocal => 'Шифруется локально';

  @override
  String get welcomeBadgeNoTelemetry => 'Без телеметрии';

  @override
  String get welcomeBadgeOffline => 'Без серверов';

  @override
  String welcomeStepProgress(Object current, Object total, Object title) {
    return 'Шаг $current из $total · $title';
  }

  @override
  String get commonFinish => 'Начать работу';

  @override
  String get commonSkip => 'Пропустить';

  @override
  String get welcomeLater => 'Пропустить настройку';

  @override
  String get welcomeFilesNote =>
      'Для работы со всей памятью телефона и USB Android просит «Доступ ко всем файлам». Можно пропустить и позже подключить только отдельные папки в приватном режиме SAF — файлы никуда не уходят.';

  @override
  String get welcomeOpenAndroidSettings => 'Открыть доступ ко всем файлам';

  @override
  String get welcomeAccessGranted => 'Доступ ко всем файлам разрешён';

  @override
  String get welcomeLockNote =>
      'Вход в приложение и зашифрованные папки закрываются сами: после бездействия и, по желанию, сразу при сворачивании. У каждой зашифрованной папки свой пароль.';

  @override
  String get securityAutolock => 'Автоблокировка';

  @override
  String get duration1Min => '1 мин';

  @override
  String get duration5Min => '5 мин';

  @override
  String get duration15Min => '15 мин';

  @override
  String get commonNever => 'Никогда';

  @override
  String get securityLockOnHide => 'Блокировать при сворачивании';

  @override
  String get welcomeVaultNote1 =>
      'Создайте зашифрованную папку Paranoic или подключите Cryptomator — в приложении, на телефоне или флешке. Для каждой папки можно включить вход по отпечатку.';

  @override
  String get welcomeVaultNote2 =>
      'Внутри открытой папки кнопка ключа создаёт ключ восстановления. Храните его отдельно от телефона: без него забытый пароль не вернуть.';

  @override
  String get tourTitleHomeGauge => 'Куча файлов — это ваша память';

  @override
  String get tourTitleFilesTab => 'Файлы и Корзина';

  @override
  String get tourTitleMediaTab => 'Медиа без лишних следов';

  @override
  String get tourTitleProtectTab => 'Защита и шифрование';

  @override
  String get tourTitleToolsHeader => 'Закрепы, Задачи и Диагностика';

  @override
  String get tourSpeechHomeGauge =>
      'Чем больше файлов в куче, тем больше занято. Нажмите на любой, и его категория построится в ряд. Кнопка очистки рядом с процентами открывает поиск дублей, а глазик ниже скрывает имена недавних файлов от посторонних.';

  @override
  String get tourSpeechFilesTab =>
      'Память телефона, режим выбранных папок (SAF), USB-накопители, архивы и ваш сервер WebDAV. Кнопка «+» создаёт папки, заметки и шифрует отдельные файлы.';

  @override
  String get tourSpeechMediaTab =>
      'Все фото, видео и аудио в одном месте. Долгое нажатие включает массовый выбор, а «Без EXIF» сохраняет чистую копию без GPS и данных камеры.';

  @override
  String get tourSpeechProtectTab =>
      'Зашифрованные папки Paranoic и Cryptomator, биометрия на отдельную папку, ключ восстановления, локальный бэкап и QR-передача по локальной сети.';

  @override
  String get tourSpeechToolsHeader =>
      'Сверху — закреплённые папки, очередь операций и Настройки. В Настройки → Система в один тап собирается безопасная Диагностика без путей и паролей, и оттуда всегда можно повторить этот гид.';

  @override
  String get tasksActiveSub => 'Активные фоновые операции прямо сейчас';

  @override
  String get tasksJournalTitle => 'Журнал операций';

  @override
  String get tasksStatusRunning => 'Выполняется';

  @override
  String get tasksStatusQueued => 'В очереди';

  @override
  String tasksStatusPaused(Object detail) {
    return 'Пауза · $detail';
  }

  @override
  String get tasksEmptyNote =>
      'Копирование, шифрование и архивация появятся здесь во время работы.';

  @override
  String get attnInterruptedWrite => 'Прервано сбоем во время записи';

  @override
  String get attnOldVersionBackup =>
      'Старая версия файла осталась в скрытой копии';

  @override
  String get attnTransferMidway =>
      'Операция с папкой или перенос остановились на полпути';

  @override
  String get attnStagedIncomplete =>
      'Подготовленный результат (распаковка, зашифрованная папка) не завершён';

  @override
  String get attnCryptomatorInterrupted =>
      'Переименование в папке Cryptomator прервано. Содержимое цело';

  @override
  String get attnCryptomatorReopen =>
      'Переименование прервано. Откройте эту папку Cryptomator — оно закончится само';

  @override
  String get attnFinishRename => 'Закончить переименование';

  @override
  String get attnRenameFinished => 'Переименование закончено';

  @override
  String get attnRestoreName => 'Вернуть прежнее имя';

  @override
  String get attnNameRestored => 'Прежнее имя возвращено';

  @override
  String get attnNeedsDecision => 'Операция требует решения';

  @override
  String get attnActionFailed =>
      'Не удалось выполнить действие. Попробуйте «Я проверил, закрыть»';

  @override
  String get attnOperationTitle => 'Операция';

  @override
  String get attnRestoreOld => 'Вернуть старую версию';

  @override
  String get attnRestoringOld => 'Старая версия возвращена';

  @override
  String get attnDeleteHiddenCopy => 'Удалить скрытую копию';

  @override
  String get attnDeletingHiddenCopy => 'Скрытая копия удалена';

  @override
  String get attnVerifyAccept => 'Проверить и принять';

  @override
  String get attnAccepted => 'Принято';

  @override
  String get attnCheckedClose => 'Я проверил, закрыть';

  @override
  String get attnClosedUnchanged => 'Закрыто, файлы не менялись';

  @override
  String get settingsLookTitle => 'Оформление';

  @override
  String get settingsLookSub => 'Тема, поверхности, текст и анимации';

  @override
  String get settingsLookSection => 'Вид';

  @override
  String get settingsSurfacesTitle => 'Поверхности';

  @override
  String get settingsSurfacesSolid => 'Обычные';

  @override
  String get settingsSurfacesSub => 'Полупрозрачное стекло или плотные панели';

  @override
  String get settingsAnimationsTitle => 'Анимации';

  @override
  String get settingsAnimationsSub => 'Переходы, полёт фото, живой фон';

  @override
  String get settingsAnimationsOff => 'Интерфейс без движения';

  @override
  String get settingsFormatIconsTitle => 'Иконки форматов';

  @override
  String get settingsFormatIconsColor => 'Цветные';

  @override
  String get settingsFormatIconsMono => 'Монохромные';

  @override
  String get settingsResetLookTitle => 'Сбросить оформление';

  @override
  String get settingsResetLookSub =>
      'Тема, текст, стекло и анимации по умолчанию';

  @override
  String get settingsHomeSub => 'Память, приватность и история';

  @override
  String get settingsStorageMotionTitle => 'Анимация файлов на шкале';

  @override
  String get settingsStorageMotionSub =>
      'Насыпаются при каждом заходе на Главную';

  @override
  String get settingsStorageMotionOff => 'Статично: файлы лежат ровными рядами';

  @override
  String get settingsHistoryPrivacySection => 'История и приватность';

  @override
  String get settingsHideRecentTitle => 'Скрывать названия недавних';

  @override
  String get settingsHideRecentSub =>
      'Имена скрыты под •••••••• (синхронно с глазиком на главной)';

  @override
  String get settingsHideRecentOff => 'Названия недавних файлов видны';

  @override
  String get settingsKeepRecentTitle => 'Запоминать недавние файлы';

  @override
  String get settingsKeepRecentSub =>
      'Содержимое зашифрованных папок не запоминается';

  @override
  String get settingsKeepRecentOff => 'Недавние файлы не сохраняются';

  @override
  String get settingsClearHistoryTitle => 'Очистить историю';

  @override
  String get settingsClearHistorySub => 'Сами файлы не меняются';

  @override
  String get settingsResetHomeTitle => 'Сбросить главную';

  @override
  String get settingsResetHomeSub => 'Настройки главной по умолчанию';

  @override
  String get settingsFilesSub => 'Вид списка, порядок и удаление';

  @override
  String get settingsDefaultViewTitle => 'Вид по умолчанию';

  @override
  String get settingsViewList => 'Список';

  @override
  String get settingsViewGrid => 'Сетка';

  @override
  String get settingsDensityTitle => 'Плотность';

  @override
  String get settingsDensityCompact => 'Компактно';

  @override
  String get settingsDensityComfortable => 'Комфортно';

  @override
  String get settingsThumbnailsTitle => 'Миниатюры';

  @override
  String get settingsThumbnailsSub => 'Превью фото и кадры видео';

  @override
  String get settingsThumbnailsOff => 'Только значки форматов';

  @override
  String get settingsHiddenFilesTitle => 'Скрытые файлы';

  @override
  String get settingsHiddenFilesSub =>
      'Показываются файлы с точкой в начале имени';

  @override
  String get settingsHiddenFilesOff => 'Файлы с точкой не видны';

  @override
  String get settingsFoldersFirstTitle => 'Папки сверху';

  @override
  String get settingsMediaSub => 'Галерея и просмотр';

  @override
  String get settingsGallerySection => 'Галерея';

  @override
  String get settingsPhotosPerRowTitle => 'Фото в ряд';

  @override
  String get settingsPhotosPerRowSub => 'На телефоне';

  @override
  String get settingsViewingSection => 'Просмотр';

  @override
  String get settingsMuteVideosSub => 'Звук включается вручную';

  @override
  String get settingsMuteVideosOff => 'Видео открывается со звуком';

  @override
  String get settingsPhotoInfoTitle => 'Сведения о снимке';

  @override
  String get settingsPhotoInfoSub => 'Размер, разрешение и папка под фото';

  @override
  String get settingsPhotoInfoOff => 'Только фото';

  @override
  String get settingsSecurityTitle => 'Безопасность';

  @override
  String get settingsSecuritySub => 'Блокировка, вход и экран';

  @override
  String get settingsAutolockSub => 'Без действий в приложении';

  @override
  String get settingsLockOnHideSub =>
      'Вход и зашифрованные папки закрываются сразу';

  @override
  String get settingsLockOnHideOff => 'Закрываются по автоблокировке';

  @override
  String get settingsScreenshotsTitle => 'Скриншоты и запись экрана';

  @override
  String get settingsScreenshotsSub => 'Разрешены на обычных экранах';

  @override
  String get settingsScreenshotsOff => 'Запрещены во всём приложении';

  @override
  String get settingsHideRecentsTitle => 'Скрывать в недавних приложениях';

  @override
  String get settingsHideRecentsSub => 'Вместо содержимого — пустой экран';

  @override
  String get settingsPlacesTitle => 'Места и подключения';

  @override
  String get settingsPlacesSub => 'Накопители и свой сервер';

  @override
  String get settingsDrivesSection => 'Накопители';

  @override
  String get settingsNetworkSection => 'Сеть';

  @override
  String get settingsAccessSection => 'Доступ';

  @override
  String get settingsSystemSub => 'Язык и отклик';

  @override
  String get settingsHapticsSection => 'Отклик';

  @override
  String get settingsHapticsTitle => 'Тактильный отклик';

  @override
  String get settingsHapticsSub => 'Если поддерживается устройством';

  @override
  String get settingsTestHapticsTitle => 'Проверить отклик';

  @override
  String get settingsTestHapticsSub => 'Нажатие, успех и ошибка';

  @override
  String get toolDiagnosticsTitle => 'Диагностика';

  @override
  String get settingsDiagnosticsSub => 'Состояние ядра, ключей и отчёт';

  @override
  String get toolFormatsTitle => 'Форматы файлов';

  @override
  String get settingsFormatsSub => 'Встроенные просмотрщики';

  @override
  String get settingsOtherSection => 'Прочее';

  @override
  String get settingsTourTitle => 'Знакомство с разделами';

  @override
  String get settingsTourSub => 'Короткий тур по приложению';

  @override
  String get settingsSetupWizardTitle => 'Первоначальная настройка';

  @override
  String get settingsSetupWizardSub => 'Пройти заново';

  @override
  String get settingsAboutTitle => 'О приложении';

  @override
  String get settingsAboutSub => 'Версия, диагностика, лицензии';

  @override
  String get settingsVersionTitle => 'Версия';

  @override
  String get settingsSigningKeyTitle => 'Ключ подписи';

  @override
  String get settingsLicensesSection => 'Лицензии';

  @override
  String get settingsAppLicenseTitle => 'Лицензия приложения';

  @override
  String get settingsAppLicenseSub => 'GNU AGPL 3.0 или новее';

  @override
  String get settingsThirdPartySub =>
      'Библиотеки интерфейса, ядра Rust, PDFium и OCR';

  @override
  String get settingsPrivacyTitle => 'Обработка данных';

  @override
  String get settingsPrivacySub => 'Без аналитики и рекламы';

  @override
  String get settingsSupportSection => 'Поддержка';

  @override
  String get settingsSourceCodeTitle => 'Исходный код';

  @override
  String get settingsSourceCodeSub => 'Репозиторий на GitHub';

  @override
  String get settingsReportBugTitle => 'Сообщить об ошибке';

  @override
  String get settingsReportBugSub => 'Отчёт диагностики, без личных данных';

  @override
  String get settingsLookResetNotice => 'Оформление сброшено';

  @override
  String get settingsRecentForgottenNotice => 'Недавние файлы забыты';

  @override
  String get settingsHomeResetNotice => 'Главная как по умолчанию';

  @override
  String get settingsHapticsTestNotice => 'Нажатие, успех, ошибка';

  @override
  String get settingsHapticsOffNotice => 'Отклик выключен выше';

  @override
  String get settingsCoreLabel => 'Ядро';

  @override
  String get settingsCoreValue => 'Rust, работает на этом устройстве';

  @override
  String get settingsPlatformLabel => 'Платформа';

  @override
  String get settingsSigningKeyNote =>
      'Сверьте с отпечатком в настройках Android → Приложения → Paranoic, чтобы убедиться, что сборка подлинная.';

  @override
  String get settingsLicenseUnavailable => 'Текст лицензии недоступен';

  @override
  String get settingsPrivacyLocalTitle =>
      'Файлы, пароли и ключи не покидают устройство';

  @override
  String get settingsPrivacyNetworkBody =>
      'Только то, что вы подключили сами: серверы, передача по локальной сети';

  @override
  String get settingsAnalyticsLabel => 'Аналитика';

  @override
  String get settingsAnalyticsBody =>
      'Нет: ни счётчиков, ни рекламы, ни отчётов без спроса';

  @override
  String get settingsSourceCopied => 'Ссылка на исходный код скопирована';

  @override
  String get settingsBugLinkCopied =>
      'Ссылка на страницу ошибок скопирована. Приложите отчёт из Диагностики';

  @override
  String get commonCopyAction => 'Скопировать';

  @override
  String get commonCopied => 'Скопировано';

  @override
  String get settingsRevokePermsTitle => 'Отозвать все разрешения';

  @override
  String get settingsRevokePermsSub =>
      'Приложение продолжит работать с «Папкой приложения»';

  @override
  String get settingsRevokeStepCamera => '1. Камера';

  @override
  String get settingsRevokeStepCameraSub =>
      'Снимается сразу после закрытия приложения';

  @override
  String get settingsCameraNotGranted => 'Камера не была разрешена';

  @override
  String get settingsCameraWillRevoke =>
      'Камера будет отозвана, когда приложение закроется';

  @override
  String get settingsRevokeStepAllFiles => '2. Доступ ко всем файлам';

  @override
  String get settingsAllFilesAlreadyOff => 'Уже не разрешён';

  @override
  String get settingsAllFilesToggleNote =>
      'Выключите переключатель на странице Android';

  @override
  String get settingsRevokeStepOther => '3. Всё остальное';

  @override
  String get settingsAndroidAppPageSub =>
      'Страница приложения в настройках Android';

  @override
  String get settingsRevokeAndroidNote =>
      'Android не даёт приложению самому снять «Доступ ко всем файлам»: это делается только в системных настройках.';

  @override
  String get settingsDesktopAccessNote =>
      'На компьютере приложение видит свою папку и папки, которые вы подключили в Файлах.';

  @override
  String get settingsAllFilesTitle => 'Доступ ко всем файлам';

  @override
  String get settingsAllFilesOffSub =>
      'Не разрешён: видна только «Папка приложения»';

  @override
  String get settingsAllFilesOnSub =>
      'Разрешён: память, SD-карта и USB, включая фото и видео';

  @override
  String get settingsCameraAskedOnScan =>
      'Спрашивается при первом сканировании кода передачи';

  @override
  String get settingsGrantInAndroid => 'Разрешить в настройках Android';

  @override
  String get settingsChangeInAndroid => 'Изменить в настройках Android';

  @override
  String get settingsAndroidSinglePermNote =>
      'Android выдаёт файловому менеджеру одно разрешение на всё: отдельного запроса на фото нет. Файлы не покидают устройство.';

  @override
  String get settingsExcludedFoldersTitle => 'Исключённые папки';

  @override
  String get settingsExcludedFoldersNone => 'Показываются все папки с медиа';

  @override
  String get settingsExcludedRestored => 'Все папки снова видны в Медиа';

  @override
  String get settingsExcludedConfigureHint =>
      'Настраивается кнопкой сортировки в разделе «Медиа».';

  @override
  String get settingsAppSignInTitle => 'Вход в приложение';

  @override
  String get settingsCloudSub => 'WebDAV, Nextcloud, домашний NAS';

  @override
  String get commonNoneLower => 'нет';

  @override
  String get settingsThemeTitle => 'Тема';

  @override
  String get settingsTextSizeTitle => 'Размер текста';

  @override
  String get settingsBlurTitle => 'Размытие стекла';

  @override
  String get settingsBlurClear => 'прозрачно';

  @override
  String get settingsSearchHint => 'Найти настройку';

  @override
  String get settingsNoMatches => 'Совпадений нет';

  @override
  String get settingsTryAnotherWord => 'Попробуй другое слово';

  @override
  String toolsCreateInOpenFolder(Object folder) {
    return 'В папке, открытой в Файлах: $folder';
  }

  @override
  String get trashDeletedForever => 'Удалён навсегда';

  @override
  String get toolsFormatsSub => 'Встроенное открытие файлов';

  @override
  String get toolsFormatsImages => 'Изображения';

  @override
  String get toolsFormatsImagesSub => 'Просмотр и листание по папке';

  @override
  String get toolsFormatsPlayback => 'Воспроизведение';

  @override
  String get toolsFormatsPdfSub => 'Страницы и поиск по тексту';

  @override
  String get toolsFormatsOfficeBooks => 'Office и книги';

  @override
  String get toolsFormatsTextMd => 'Текст и Markdown';

  @override
  String get toolsFormatsTextMdSub => 'Правка и поиск; предпросмотр Markdown';

  @override
  String get toolsFormatsArchivesSub =>
      'Просмотр содержимого и извлечение в новую папку';

  @override
  String get toolsStorageAnalysisTitle => 'Очистка';

  @override
  String toolsStorageUsedTotal(Object used, Object total) {
    return '$used из $total ГБ занято';
  }

  @override
  String get toolsFindDuplicatesAction => 'Найти дубликаты и крупные файлы';

  @override
  String get toolsLargeFoldersTitle => 'Крупные папки';

  @override
  String get toolsNoFolderDataTitle => 'Нет данных о папках';

  @override
  String get toolsNoFolderDataSub => 'Сводка учитывает доступные места.';

  @override
  String get toolsPartialFolderSummary => 'Часть папок не вошла в сводку.';

  @override
  String get toolsSearchSub => 'Во всех местах, кроме зашифрованных папок';

  @override
  String get toolsSearchInputHint => 'Имя или расширение';

  @override
  String get toolsSearchEmptyTitle => 'Поиск по именам';

  @override
  String get toolsSearchEmptySub =>
      'Во всех подключённых местах. История запросов не хранится.';

  @override
  String get toolsSearchNoHitsSub => 'Даже здесь. Попробуйте другое слово.';

  @override
  String toolsSearchFoundCount(Object count) {
    return 'Найдено: $count';
  }

  @override
  String get cleanupAnalysisFailed => 'Не удалось проанализировать память';

  @override
  String get cleanupWhereTitle => 'Где анализировать';

  @override
  String cleanupGpsStart(Object total) {
    return 'Создаём чистые копии без GPS: 0 из $total…';
  }

  @override
  String cleanupGpsPartial(Object ok, Object total) {
    return 'Очищено копий: $ok из $total';
  }

  @override
  String cleanupGpsDone(Object count) {
    return 'Готовы чистые копии без GPS: $count · оригиналы не изменены';
  }

  @override
  String get cleanupInRoot => 'в корне';

  @override
  String get cleanupTitle => 'Дубли и крупные файлы';

  @override
  String cleanupClearSelection(Object count) {
    return 'Снять ($count)';
  }

  @override
  String get cleanupCleaning => 'Очистка…';

  @override
  String get cleanupGpsCopiesAction => 'Копии без GPS';

  @override
  String get cleanupDeleting => 'Удаление…';

  @override
  String cleanupDeleteSize(Object size) {
    return 'Удалить · $size';
  }

  @override
  String get cleanupScanning =>
      'Анализируем память, дубликаты и метаданные GPS…';

  @override
  String get cleanupUnavailableTitle => 'Анализ недоступен';

  @override
  String get cleanupUnavailableSub =>
      'Выберите место на устройстве кнопкой сверху.';

  @override
  String get cleanupTabOverview => 'Обзор';

  @override
  String cleanupTabDuplicates(Object count) {
    return 'Дубли ($count)';
  }

  @override
  String cleanupTabLarge(Object count) {
    return 'Крупные ($count)';
  }

  @override
  String cleanupTabScreenshots(Object count) {
    return 'Скриншоты ($count)';
  }

  @override
  String cleanupTabDownloads(Object count) {
    return 'Загрузки ($count)';
  }

  @override
  String cleanupScanStats(Object count, Object ms) {
    return 'Проверено $count файлов за $ms мс · зашифрованные папки не тронуты';
  }

  @override
  String get cleanupPrivacySection => 'Приватная гигиена';

  @override
  String get cleanupGpsPhotosTitle => 'Фото с координатами GPS';

  @override
  String get cleanupGpsNoneSub => 'В последних снимках GPS-метки не найдены';

  @override
  String cleanupGpsFoundSub(Object count) {
    return 'Найдено снимков: $count · можно сделать чистые копии';
  }

  @override
  String get cleanupScreenshotsTitle => 'Скриншоты';

  @override
  String get cleanupScreenshotsNone => 'Скриншотов нет';

  @override
  String cleanupScreenshotsSub(Object count, Object size) {
    return '$count снимков · $size (переписки, чеки, коды)';
  }

  @override
  String get cleanupMemorySection => 'Очистка памяти';

  @override
  String get cleanupDupsTitle => 'Точные дубликаты (SHA-256)';

  @override
  String get cleanupDupsNone => 'Копии не найдены';

  @override
  String cleanupDupsFoundSub(Object count, Object size) {
    return 'Групп: $count · лишнее $size';
  }

  @override
  String get cleanupLargeTitle => 'Крупные файлы (от 30 МБ)';

  @override
  String get cleanupLargeNone => 'Крупных файлов нет';

  @override
  String cleanupItemsAndSize(Object count, Object size) {
    return '$count объектов · $size';
  }

  @override
  String get cleanupApksTitle => 'Установочные APK';

  @override
  String get cleanupApksNone => 'Забытых установщиков нет';

  @override
  String cleanupFilesAndSize(Object count, Object size) {
    return '$count файлов · $size';
  }

  @override
  String get cleanupOldDownloadsTitle => 'Старые загрузки и временные файлы';

  @override
  String get cleanupCleanShort => 'Чисто';

  @override
  String get cleanupSafetyNote =>
      'Безопасно: Paranoic не заходит в зашифрованные папки и никогда не удаляет файлы без вашего выбора.';

  @override
  String cleanupGpsHeader(Object count) {
    return 'Фото с GPS-метками ($count)';
  }

  @override
  String get commonUnselectAll => 'снять все';

  @override
  String get commonSelectAll => 'выбрать все';

  @override
  String get cleanupGpsEmptyTitle => 'GPS-утечек не найдено';

  @override
  String get cleanupGpsEmptySub => 'Последние снимки не содержат геокоординат.';

  @override
  String get cleanupGpsTip =>
      'Выберите фото и нажмите «Копии без GPS» — создадутся чистые копии без координат и модели камеры.';

  @override
  String cleanupDupsHeader(Object count) {
    return 'Точные дубликаты ($count групп)';
  }

  @override
  String get cleanupSelectDuplicates => 'выбрать копии';

  @override
  String get cleanupDupsEmptyTitle => 'Дубликатов нет';

  @override
  String get cleanupDupsEmptySub => 'Повторяющиеся файлы не найдены.';

  @override
  String cleanupDupGroupHeader(Object num, Object count, Object size) {
    return 'Группа $num · $count × $size';
  }

  @override
  String get cleanupLargeEmptySub => 'Все файлы меньше 30 МБ.';

  @override
  String get cleanupApksEmptyTitle => 'APK-файлы не найдены';

  @override
  String get cleanupApksEmptySub =>
      'После установки приложения .apk обычно можно удалить.';

  @override
  String get cleanupScreenshotsEmptySub => 'Папка скриншотов чиста.';

  @override
  String get cleanupDownloadsEmptyTitle => 'Загрузки и мусор чисты';

  @override
  String get cleanupDownloadsEmptySub =>
      'Нет старых загрузок старше 30 дней и временных файлов.';

  @override
  String get cleanupFallbackDupsTitle => 'Копии одного файла';

  @override
  String get cleanupFallbackNone => 'Не найдены';

  @override
  String get cleanupFallbackLargeTitle => 'Крупные файлы';

  @override
  String get cleanupFallbackLargeNone => 'Нет крупных файлов';

  @override
  String get cleanupFallbackCopiesSection => 'Копии';

  @override
  String get cleanupSelectExtras => 'выбрать лишние';

  @override
  String get transferKeyCopied => 'Ключ скопирован';

  @override
  String get transferNoLan =>
      'Не удалось показать код: нет подключения к локальной сети.';

  @override
  String get transferCodeExpectsFiles =>
      'Этот код ждёт файлы. Выберите их в Файлах и откройте «Передача» оттуда.';

  @override
  String get transferBothSending =>
      'Этот код тоже отправляет файлы. Одно устройство отправляет, другое принимает.';

  @override
  String get transferBadCode => 'Код не подошёл. Отсканируйте его ещё раз.';

  @override
  String get transferOtherCodeTitle => 'Код другого устройства';

  @override
  String get transferPasteCodeSub => 'Вставьте текст кода';

  @override
  String get commonFromClipboard => 'Из буфера';

  @override
  String get transferConnectAction => 'Подключиться';

  @override
  String get transferWaitingPeer => 'Ждём другое устройство…';

  @override
  String get transferSending => 'Передаём…';

  @override
  String transferSendingFile(Object file) {
    return 'Передаём · $file';
  }

  @override
  String transferDoneCount(Object count) {
    return 'Готово: $count';
  }

  @override
  String transferAcceptPrompt(Object count, Object size) {
    return 'Принять $count файлов ($size)?';
  }

  @override
  String get transferAuthFailed =>
      'Не прошла проверка подлинности: код не от того устройства';

  @override
  String get transferTimeout => 'Время ожидания вышло';

  @override
  String get transferPeerDeclined => 'Другое устройство отказалось';

  @override
  String get transferFileCorrupt => 'Файл пришёл повреждённым и не сохранён';

  @override
  String get transferNoNetwork => 'Нет связи по сети';

  @override
  String get transferStorageError => 'Недостаточно места или ошибка сохранения';

  @override
  String get transferTooLarge => 'Слишком большой объём';

  @override
  String get transferInvalidCode => 'Неверный код';

  @override
  String get commonFailedShort => 'Не удалось';

  @override
  String transferSendCount(Object count) {
    return 'Отправить: $count';
  }

  @override
  String transferReceiveInto(Object folder) {
    return 'Принять в «$folder»';
  }

  @override
  String get transferScanOnReceiver =>
      'Отсканируйте этот код на устройстве, которое примет файлы.';

  @override
  String get transferScanOnSender =>
      'Отсканируйте этот код на устройстве, с которого отправляете.';

  @override
  String get transferCopyKey => 'Скопировать ключ';

  @override
  String get transferHintSender =>
      'Покажите код получателю или отсканируйте его код.';

  @override
  String get transferHintReceiver =>
      'Покажите код отправителю или отсканируйте его код.';

  @override
  String get transferShowCode => 'Показать код';

  @override
  String get transferScanCode => 'Сканировать код';

  @override
  String get transferPasteCode => 'Вставить код';

  @override
  String get transferPasteKeyText => 'Вставить ключ текстом';

  @override
  String get commonAccept => 'Принять';

  @override
  String get commonDecline => 'Отклонить';

  @override
  String transferFilesProgress(Object done, Object total) {
    return 'Файлов: $done из $total';
  }

  @override
  String get cameraUnavailableNote =>
      'Камера недоступна. Разрешите доступ к камере в настройках Android.';

  @override
  String get transferPointAtQr => 'Наведите на код Paranoic';

  @override
  String get scannerProcessPhotoFailed =>
      'Не удалось обработать фото в сканере';

  @override
  String get scannerPreviewFailed => 'Не удалось собрать превью страницы';

  @override
  String get scannerAddPageTitle => 'Добавить страницу';

  @override
  String get scannerTakePhotoSub => 'Снимок страницы';

  @override
  String get scannerFromFilesTitle => 'Из файлов';

  @override
  String get scannerFromFilesSub => 'Готовые фото документа';

  @override
  String get scannerFromPhoneTitle => 'С телефона';

  @override
  String get scannerFromPhoneSub => 'Отсканируйте телефоном — PDF придёт сюда';

  @override
  String get scannerNeedPage => 'Сначала добавьте хотя бы одну страницу';

  @override
  String get scannerRemoveFailedPages =>
      'Удалите страницы с ошибкой перед сохранением';

  @override
  String get scannerWaitProcessing => 'Подождите, страница ещё обрабатывается';

  @override
  String scannerFilenameTemplate(
    Object y,
    Object m,
    Object d,
    Object h,
    Object min,
    Object s,
  ) {
    return 'Скан $y-$m-$d $h-$min-$s.pdf';
  }

  @override
  String get commonSaved => 'Сохранено';

  @override
  String get scannerSavePdfFailed => 'Не удалось сохранить PDF-скан';

  @override
  String get scannerNeedDeviceFolder =>
      'Откройте в Файлах папку на устройстве («Папка приложения» для сканов не используется).';

  @override
  String scannerSubtitle(Object pages, Object folder) {
    return 'Снимки в PDF · $pages стр. · в «$folder»';
  }

  @override
  String get scannerShotAction => 'Снимок';

  @override
  String get scannerFilterColor => 'Цвет';

  @override
  String get scannerFilterGray => 'Серый';

  @override
  String get scannerFilterBw => 'Ч/Б';

  @override
  String get scannerEmptyTitle => 'Добавьте страницу';

  @override
  String get scannerEmptyCameraSub =>
      'Снимите документ — края листа найдутся сами';

  @override
  String get scannerEmptyNoCameraSub =>
      'Фото документа из файлов или со сканирования телефоном';

  @override
  String get scannerPageFailed => 'Не удалось обработать';

  @override
  String get scannerPrivacyNote =>
      'Фото страниц остаются в памяти и не сохраняются; на диск пишется только PDF.';

  @override
  String get scannerCaptureRetry => 'Снимок не получился, попробуйте ещё раз.';

  @override
  String get scannerPointAtDoc => 'Наведите на документ';

  @override
  String get archivesCreateTitle => 'Создать архив';

  @override
  String archivesCreatedNamed(Object name) {
    return 'Создан архив «$name»';
  }

  @override
  String get archivesExtractWhereTitle => 'Куда распаковать';

  @override
  String get archivesExtractHere => 'Распаковать сюда';

  @override
  String archivesExtractedNamed(Object name) {
    return 'Распаковано в «$name»';
  }

  @override
  String get archivesPasswordProtectedHint =>
      'Архив с паролем — откройте его для ввода пароля';

  @override
  String get archivesExtractFailed => 'Не удалось распаковать архив';

  @override
  String get archivesExtractEllipsis => 'Распаковать…';

  @override
  String get archivesWhatToPack => 'Что упаковать';

  @override
  String get archivesEnterName => 'Введите имя архива.';

  @override
  String get archivesCreateFailedShort => 'Не удалось создать архив';

  @override
  String get archivesNameTaken => 'Такое имя уже занято.';

  @override
  String get archivesWeakPassword => 'Пароль слишком простой.';

  @override
  String get archivesCreateFailedDetail =>
      'Не удалось создать архив. Проверьте доступ и размер выбранных файлов.';

  @override
  String get archivesNameHint => 'Имя архива';

  @override
  String get archivesOptionalPassword => 'Пароль (необязательно)';

  @override
  String get commonCreating => 'Создаётся…';

  @override
  String get fileCheckHashCopied => 'Хеш скопирован';

  @override
  String get fileCheckCopyHash => 'Скопировать хеш';

  @override
  String get newTextMdTitle => 'Заметка Markdown';

  @override
  String get newTextMdTemplate => '# Заметка\n\n';

  @override
  String get newTextCsvTitle => 'Таблица CSV';

  @override
  String get newTextCsvTemplate => 'Столбец 1,Столбец 2\n';

  @override
  String get newTextHtmlTitle => 'Страница HTML';

  @override
  String get newTextHtmlTemplate =>
      '<!doctype html>\n<html lang=\"ru\">\n<head><meta charset=\"utf-8\"><title>Страница</title></head>\n<body>\n\n</body>\n</html>\n';

  @override
  String newTextCreateTitle(Object format) {
    return 'Создать · $format';
  }

  @override
  String get newTextEnterFilename => 'Введите имя файла.';

  @override
  String newTextAllowedExts(Object exts) {
    return 'Подходят: $exts.';
  }

  @override
  String get newTextFileExists => 'Файл с таким именем уже существует.';

  @override
  String get newTextCreateFailed =>
      'Не удалось создать файл. Проверьте имя и доступ к папке.';

  @override
  String newTextUntitled(Object ext) {
    return 'Без имени.$ext';
  }

  @override
  String get newTextCreateAndOpen => 'Создать и открыть';

  @override
  String get diagGroupCrypto => 'Криптография';

  @override
  String get diagGroupDeviceKey => 'Ключ устройства';

  @override
  String get diagGroupProcess => 'Защита процесса';

  @override
  String get diagCheckDeviceKey => 'Запечатывание ключом устройства';

  @override
  String get diagCheckJournalIntact => 'Целостность журнала';

  @override
  String get diagCheckJournalSealed => 'Журнал запечатан';

  @override
  String get diagCheckJournalUnfinished => 'Незавершённые операции';

  @override
  String get diagCheckJournalAttention => 'Требуют внимания';

  @override
  String get diagCheckConnected => 'Подключено';

  @override
  String get diagCheckWritable => 'Запись';

  @override
  String get diagCheckNoReplace => 'Запись без замены';

  @override
  String get diagCheckLeftovers => 'Остатки прерванных операций';

  @override
  String get diagCheckAppSpools => 'Временные файлы приложения';

  @override
  String get diagCheckNoCoreDumps => 'Без дампов памяти';

  @override
  String get diagCheckNotDumpable => 'Память закрыта от других процессов';

  @override
  String get diagCheckPdfWorker => 'Изолированный воркер документов';

  @override
  String get diagCheckServerHttps => 'Защищённое соединение';

  @override
  String get diagCheckServerReachable => 'Сервер отвечает';

  @override
  String diagCheckSelfTest(Object name) {
    return 'Самопроверка: $name';
  }

  @override
  String get diagAttnWriteInterrupted =>
      'Операция была прервана во время записи (сбой или закрытие приложения)';

  @override
  String get diagAttnOldVersionBackup =>
      'При замене файла старая версия сохранена в скрытой копии';

  @override
  String get diagAttnTransferMidway =>
      'Операция с папкой или переносом остановилась на полпути';

  @override
  String get diagAttnStagedPublish =>
      'Подготовленная публикация (корзина, архив или зашифрованная папка) не завершилась';

  @override
  String get diagAttnAwaitingConfirm =>
      'Операция ядра ожидает вашего подтверждения';

  @override
  String diagClosedNoticesCount(Object count) {
    return 'Закрыто уведомлений: $count';
  }

  @override
  String diagSelfTestFailed(Object check) {
    return 'Самопроверка не пройдена: $check';
  }

  @override
  String get diagSelfTestCrash => 'Самопроверка ядра не выполнилась';

  @override
  String get diagFullReportCopied => 'Полный отчёт диагностики скопирован';

  @override
  String get diagCopyReportFailed => 'Не удалось скопировать отчёт';

  @override
  String diagReportSavedAt(Object path) {
    return 'Отчёт сохранён: $path';
  }

  @override
  String get diagSaveReportFailed => 'Не удалось сохранить отчёт в файл';

  @override
  String get diagLogsCleared => 'Журнал ошибок и отчёт ядра очищены';

  @override
  String get diagAndroidLayerError => 'Ошибка Android-слоя';

  @override
  String get diagScreenTitle => 'Диагностика и ошибки';

  @override
  String diagSubAttentionAndErrors(Object attn, Object errs) {
    return 'Требуют внимания: $attn · ошибок: $errs';
  }

  @override
  String diagSubAttentionOnly(Object attn) {
    return 'Требуют внимания: $attn';
  }

  @override
  String get diagSubNoErrors => 'Ошибок в сессии не зафиксировано';

  @override
  String diagSubErrorsCount(Object count) {
    return 'Ошибок в сессии: $count';
  }

  @override
  String diagHeroErrors(Object count) {
    return 'Зафиксированы ошибки: $count';
  }

  @override
  String diagHeroAttention(Object count) {
    return 'Есть незакрытые уведомления: $count';
  }

  @override
  String get diagHeroHealthy => 'Система работает штатно';

  @override
  String get diagEnvFlutter => 'Среда: Flutter';

  @override
  String get diagAllFilesOk => 'Все файлы: OK';

  @override
  String get diagNoFileAccess => 'Нет доступа к файлам';

  @override
  String diagRamUsage(Object used, Object max) {
    return 'RAM $used/$max МБ';
  }

  @override
  String diagAttentionSection(Object count) {
    return 'Требуют внимания ($count)';
  }

  @override
  String get diagDismissAll => 'закрыть все';

  @override
  String get diagCoreOperation => 'Операция ядра';

  @override
  String diagPathLabel(Object path) {
    return 'Путь: $path';
  }

  @override
  String get diagNoticeDismissed => 'Уведомление закрыто';

  @override
  String get diagCopyReportAction => 'Скопировать отчёт';

  @override
  String get diagSavingProgress => 'Сохранение…';

  @override
  String get diagSaveTxtAction => 'Сохранить .txt';

  @override
  String get diagClearAllAction => 'Очистить журнал и отчёт диагностики';

  @override
  String diagErrorLogHeader(Object count) {
    return 'Журнал ошибок ($count)';
  }

  @override
  String get commonClearLower => 'очистить';

  @override
  String get diagFilterErrors => 'Ошибки';

  @override
  String get diagFilterCoreAndroid => 'Ядро / Android';

  @override
  String get diagFilterUiTools => 'UI / Инструменты';

  @override
  String get diagLogEmptyNote =>
      'В этой категории ошибок нет. Любой сбой в интерфейсе, сканере, архивах, файлах или Android-слое появится здесь с кодом и подсказкой.';

  @override
  String get diagSelfTestTitle => 'Самопроверка ядра';

  @override
  String diagSelfTestFailedCount(Object count) {
    return 'Ошибок: $count';
  }

  @override
  String diagSelfTestWarnCount(Object count) {
    return 'Предупреждений: $count';
  }

  @override
  String get diagSelfTestAllPassed => 'Все проверки пройдены';

  @override
  String get diagAttentionAboveHint =>
      'Подробности и кнопка закрытия — выше в блоке «Требуют внимания»';

  @override
  String get diagPlaceBadge => 'место';

  @override
  String get diagBadgeWarn => 'внимание';

  @override
  String get diagBadgeError => 'ошибка';

  @override
  String get diagBadgeInfo => 'инфо';

  @override
  String get diagRunChecksAction => 'Проверить ядро';

  @override
  String get diagIncludeServersToggle => 'И серверы (сеть)';

  @override
  String get diagHideReportText => 'Скрыть текст отчёта';

  @override
  String get diagShowFullReport => 'Показать полный отчёт';

  @override
  String get diagPrivacyFooter =>
      'Приватность: в журнал и отчёт не попадают пароли, ключи, имена ваших файлов и содержимое. Данные хранятся только в оперативной памяти.';

  @override
  String diagReportCause(Object summary) {
    return '  Причина: $summary';
  }

  @override
  String diagReportDetail(Object detail) {
    return '  Детали: $detail';
  }

  @override
  String diagReportHint(Object hint) {
    return '  Подсказка: $hint';
  }

  @override
  String diagReportStack(Object stack) {
    return '  Стек:\n$stack';
  }

  @override
  String get diagHintAllFilesPerm =>
      'Проверьте разрешение «Доступ ко всем файлам» в Настройках Android.';

  @override
  String get diagHintNoSpace => 'Недостаточно свободного места на накопителе.';

  @override
  String get diagHintWorkerLimit =>
      'Файл превышает безопасный лимит изолированного воркера (размер или разрешение).';

  @override
  String get diagHintAlreadyExists =>
      'Объект с таким именем уже существует в этой папке.';

  @override
  String get diagHintWrongPassword =>
      'Неверный пароль или файл защищён паролем.';

  @override
  String get diagHintTimeout =>
      'Операция заняла слишком много времени и была безопасно прервана.';

  @override
  String get diagHintNetwork =>
      'Проверьте локальную сеть, адрес сервера и сертификат HTTPS.';

  @override
  String diagUiRenderFail(Object library) {
    return 'Сбой отрисовки интерфейса ($library)';
  }

  @override
  String get diagUncaughtAsync => 'Неперехваченная асинхронная ошибка';

  @override
  String diagReportRecentErrors(Object count) {
    return 'Последние ошибки ($count):';
  }

  @override
  String diagReportLocalTime(Object time) {
    return 'Время (локальное): $time';
  }

  @override
  String diagReportPlatform(Object platform) {
    return 'Платформа: $platform';
  }

  @override
  String diagReportSessionErrors(Object errors, Object events) {
    return 'Ошибок в сессии (UI/App): $errors (всего событий: $events)';
  }

  @override
  String get diagReportAndroidSection => '\n--- Устройство (Android) ---';

  @override
  String diagReportModel(
    Object manufacturer,
    Object model,
    Object release,
    Object sdk,
  ) {
    return 'Модель: $manufacturer $model · Android $release (SDK $sdk)';
  }

  @override
  String diagReportJvmHeap(Object used, Object max) {
    return 'JVM Heap: $used / $max МБ';
  }

  @override
  String get commonYesLower => 'да';

  @override
  String diagReportHwKey(Object label, Object level) {
    return 'Аппаратный ключ (L1): $label ($level)';
  }

  @override
  String diagReportThreatProbe(
    Object level,
    Object sig,
    Object debug,
    Object hooks,
    Object root,
  ) {
    return 'ThreatProbe (L2): $level · подпись=$sig · debug=$debug · hooks=$hooks · root=$root';
  }

  @override
  String diagReportAndroidErrors(Object count) {
    return '\n--- Ошибки Android-слоя ($count) ---';
  }

  @override
  String get diagReportRustCore => '\n--- Ядро Rust ---';

  @override
  String diagReportCoreFailed(Object error) {
    return 'Не удалось получить отчёт ядра: $error';
  }

  @override
  String diagReportAppEvents(Object count) {
    return '\n--- Журнал событий приложения ($count) ---';
  }

  @override
  String get diagReportNoEvents => 'Ошибок и событий пока нет.';

  @override
  String get diagReportFooter =>
      '\n=== END OF REPORT (без паролей, ключей и имён файлов) ===';

  @override
  String get deleteDefaultWarning =>
      'Объект будет удалён без возможности восстановления.';

  @override
  String get bioEnableTitle => 'Включить быстрый вход';

  @override
  String get bioSignInTitle => 'Войти в Paranoic';

  @override
  String get bioUsePassword => 'Использовать пароль';

  @override
  String get noticeChannelName => 'Работа и открытые папки';

  @override
  String get noticeChannelDesc =>
      'Идёт шифрование или копирование, открыта зашифрованная папка';

  @override
  String get noticeOneOpen => 'Зашифрованная папка открыта';

  @override
  String noticeManyOpen(Object count) {
    return 'Открыто зашифрованных папок: $count';
  }

  @override
  String get lockDeviceKeyUnavailable =>
      'Ключ устройства недоступен. Данные, скопированные с другого телефона, открыть нельзя.';

  @override
  String get vaultHeavyCostTitle => 'Тяжёлые параметры защиты';

  @override
  String get vaultHeavyCostSub => 'Открытие потребует больше памяти и времени';

  @override
  String vaultHeavyCostBody(
    Object memoryMb,
    Object lowSec,
    Object highSec,
    Object iterations,
    Object lanes,
  ) {
    return 'Для проверки пароля этой папки потребуется около $memoryMb МБ памяти и примерно $lowSec–$highSec с ($iterations прох., потоков: $lanes). Продолжить?';
  }

  @override
  String get vaultHeavyCostTooLarge =>
      'Для открытия этой папки требуется больше памяти, чем доступно на этом устройстве.';

  @override
  String get encModeTitle => 'Режим защиты';

  @override
  String get encModePasswordOnly => 'Только пароль';

  @override
  String get encModeKeyAndPassword => 'Ключ + пароль';

  @override
  String get encModePasswordOnlyWarn =>
      'Надёжность зависит только от сложности пароля. Простой пароль могут подобрать при копировании файла или папки.';

  @override
  String get encModeKeyAndPasswordWarn =>
      'Для открытия нужны и ключ, и пароль одновременно. Если потерять файл-ключ или QR-карточку, доступ восстановить нельзя — храните ключ отдельно.';

  @override
  String get keyCardTitle => 'Ключ защиты';

  @override
  String get keyCardSub =>
      'Сохраните файл-ключ или распечатайте / сохраните QR-карточку отдельно';

  @override
  String get keyCardSaveFile => 'Сохранить файл ключа (.key)';

  @override
  String get keyCardSavedNotice => 'Файл ключа сохранён';

  @override
  String get keyCardGenerateNew => 'Создать новый ключ';

  @override
  String get keyCardPickFile => 'Выбрать файл ключа (.key)';

  @override
  String get keyCardPasteHint => 'Или вставьте код PRNKEY1:...';

  @override
  String get keyCardLoaded => 'Ключ загружен';

  @override
  String get keyCardInvalid =>
      'Это не ключ Paranoic (нужен файл .key или QR-код PRNKEY1:).';

  @override
  String get keyCardRequired =>
      'Для открытия нужен файл ключа или QR-карточка.';

  @override
  String get keyCardConfirmSaved => 'Я сохранил ключ отдельно';

  @override
  String get keyCardPointAtQr => 'Наведите на QR-карточку ключа Paranoic';

  @override
  String get fileEncryptAction => 'Зашифровать файл';

  @override
  String get fileEncryptTitle => 'Зашифровать файл';

  @override
  String get fileEncryptSub => 'Формат Paranoic (.paranoic)';

  @override
  String get fileEncryptDeleteOriginal => 'Удалить оригинал';

  @override
  String get fileEncryptDeleteOriginalSub =>
      'Оригинал удалится только после проверки зашифрованной копии';

  @override
  String get fileEncryptButton => 'Зашифровать';

  @override
  String fileEncryptedDeletedNotice(Object name) {
    return 'Файл зашифрован: $name. Оригинал удалён после проверки.';
  }

  @override
  String fileEncryptedKeptNotice(Object name) {
    return 'Файл зашифрован: $name. Оригинал оставлен.';
  }

  @override
  String fileEncryptedKeepWarnNotice(Object name) {
    return 'Файл зашифрован: $name. Оригинал не удалось удалить — он оставлен.';
  }

  @override
  String get fileDecryptOpenTitle => 'Зашифрованный файл';

  @override
  String get fileDecryptViewInMemory => 'Открыть просмотр (в памяти)';

  @override
  String get fileDecryptSaveCopy => 'Сохранить расшифрованную копию';

  @override
  String fileDecryptCopySaved(Object name) {
    return 'Расшифрованная копия сохранена: $name';
  }

  @override
  String get fileDecryptClosedNotice => 'Файл закрыт, ключи стёрты из памяти';

  @override
  String get cloudPasswordModeTitle => 'Пароль сервера';

  @override
  String get cloudPasswordRemember => 'Запомнить';

  @override
  String get cloudPasswordAskEveryTime => 'Спрашивать каждый раз';

  @override
  String get cloudPasswordRememberNote =>
      'Пароль хранится запечатанным ключом телефона. При нажатии сервер подключается сразу.';

  @override
  String get cloudPasswordAskNote =>
      'Пароль не сохраняется на диск и стирается при блокировке или выходе.';

  @override
  String get cloudTapToConnect => 'Нажмите для подключения';

  @override
  String get cloudAskPasswordSub => 'Пароль не сохранён · нажмите для входа';

  @override
  String get cloudOpenInFiles => 'Открыть в Файлах';

  @override
  String get cloudDisconnect => 'Отключить';

  @override
  String get cloudDisconnectSub => 'Разорвать соединение, не забывая сервер';

  @override
  String cloudDisconnectedNotice(Object name) {
    return '«$name» отключён';
  }

  @override
  String cloudDisconnectBusy(Object name) {
    return 'Нельзя отключить «$name»: идёт передача файлов';
  }

  @override
  String get cloudEnterPasswordTitle => 'Вход на сервер';

  @override
  String cloudEnterPasswordSub(Object label, Object user) {
    return '$label · пользователь $user';
  }

  @override
  String get cloudCertCustomTitle => 'Свой сертификат сервера';

  @override
  String get cloudCertCustomSub => 'Сертификат не подписан публичным центром';

  @override
  String cloudCertCustomBody(Object host, Object port) {
    return 'Проверьте отпечаток SHA-256 на своём сервере $host:$port. Если вы подтвердите его, Paranoic запомнит именно этот сертификат и заблокирует соединение при любой его смене.';
  }

  @override
  String get cloudCertFingerprintLabel => 'Отпечаток SHA-256';

  @override
  String get cloudCertTrustButton => 'Доверять этому сертификату';

  @override
  String get cloudCertPinnedLabel => 'Запомнен свой сертификат';

  @override
  String get cloudCertMismatchTitle => 'Сертификат сервера изменился';

  @override
  String get cloudCertMismatchSub =>
      'Подключение заблокировано — возможен перехват';

  @override
  String cloudCertMismatchBody(Object label) {
    return 'Сервер «$label» предъявил другой сертификат. Ни пароль, ни файлы не отправлены. Если вы сами не меняли сертификат на сервере, не подключайтесь — это может быть атака перехвата (MitM). Чтобы переподключиться к обновлённому серверу, сначала забудьте старую запись и проверьте новый отпечаток.';
  }

  @override
  String get cloudCertExpectedLabel => 'Ожидался (запомненный)';

  @override
  String get cloudCertActualLabel => 'Предъявлен сервером сейчас';

  @override
  String cloudSavedCount(Object count) {
    return 'Сохранено: $count';
  }

  @override
  String get deleteServerWarning => 'Файл попадёт в корзину на сервере.';

  @override
  String get secBoundsA11yProtectTitle => 'Защита экрана от спецвозможностей';

  @override
  String get secBoundsA11yProtectOn =>
      'Активна (ACCESSIBILITY_DATA_SENSITIVE) — сторонние службы не читают экран';

  @override
  String get secBoundsA11yProtectOff => 'Не подтверждена на текущей платформе';

  @override
  String get secBoundsOverlayProtectTitle => 'Защита от чужих наложений';

  @override
  String get secBoundsOverlayProtectOn =>
      'Активна (setHideOverlayWindows) — сторонние окна поверх скрываются';

  @override
  String get secBoundsOverlayProtectOff =>
      'Не подтверждена на текущей платформе';

  @override
  String get secBoundsA11yServicesTitle =>
      'Подозрительные службы спецвозможностей';

  @override
  String get secBoundsA11yServicesClean =>
      'Сторонние службы с доступом к экрану не активны';

  @override
  String secBoundsA11yServicesWarn(Object count) {
    return 'Обнаружено активных служб: $count — нажмите для проверки в настройках';
  }

  @override
  String get secBoundsA11yWarnBannerTitle =>
      'Активна сторонняя служба спецвозможностей';

  @override
  String get secBoundsA11yWarnBannerBody =>
      'Приложение не блокируется, но сторонние службы с доступом к экрану или вводу могут перехватывать действия. Проверьте список и отключите лишние.';

  @override
  String get secBoundsA11yOpenSettings => 'Настройки спецвозможностей';

  @override
  String get secBoundsCapReadScreen => 'чтение экрана';

  @override
  String get secBoundsCapScreenshot => 'снимки экрана';

  @override
  String get secBoundsCapKeys => 'перехват клавиш';

  @override
  String get secBoundsCapGestures => 'жесты';

  @override
  String get viewerMetaTitle => 'Название';

  @override
  String get viewerMetaPlace => 'Место';

  @override
  String get viewerMetaPlaceHint => 'Город или координаты (52.52, 13.40)';

  @override
  String get viewerMetaSoftware => 'Программа';

  @override
  String get viewerMetaExtraTitle => 'Скрытые метаданные';

  @override
  String get viewerMetaExtraPresent =>
      'Есть XMP, миниатюра или служебные свойства';

  @override
  String get viewerMetaNone => 'Метаданные не обнаружены';

  @override
  String get viewerDocMetaAction => 'Метаданные';

  @override
  String get viewerDocMetaSub =>
      'Просмотр, очистка или замена тегов новым файлом';

  @override
  String get scannerSaveInternal => 'В приложении · Сканы';

  @override
  String scannerSaveOpenFolder(String folder) {
    return 'Открытая папка ($folder)';
  }

  @override
  String get scannerSaveWhere => 'Куда сохранить';

  @override
  String get scannerOcrToggle => 'Распознать текст (OCR)';

  @override
  String get scannerOcrSub =>
      'Поиск по словам внутри сохранённого PDF · офлайн';

  @override
  String get scannerOcrLangAuto => 'Рус + Eng';

  @override
  String get scannerOcrLangRu => 'Русский';

  @override
  String get scannerOcrLangEn => 'English';

  @override
  String scannerOcrRunning(int current, int total) {
    return 'Распознаём текст: стр. $current из $total…';
  }

  @override
  String scannerOcrSummary(int count) {
    return 'Текст распознан на $count стр. — поиск по PDF работает';
  }

  @override
  String get scannerOcrUnavailable =>
      'OCR недоступен на этом устройстве — PDF сохранён как скан';

  @override
  String get scannerOcrEmpty => 'Текст не обнаружен — PDF сохранён как скан';

  @override
  String get scannerViewText => 'Распознанный текст';

  @override
  String get viewerOcrPageAction => 'Распознать текст (OCR)';

  @override
  String get viewerOcrPageSub =>
      'Извлечь текст со страницы офлайн или сделать копию с поиском';

  @override
  String get viewerOcrRunning => 'Распознаём текст со страницы…';

  @override
  String get viewerOcrTitle => 'Распознанный текст';

  @override
  String get viewerOcrEmpty =>
      'Текст на странице не распознан или OCR недоступен.';

  @override
  String get viewerOcrSaveSearchable => 'Сделать копию PDF с поиском';

  @override
  String viewerOcrBuildingPdf(int current, int total) {
    return 'Распознаём страницы ($current/$total)…';
  }

  @override
  String viewerOcrSavedPdf(String name) {
    return 'Сохранён PDF с поиском: $name';
  }

  @override
  String get documentsSearchHint => 'Поиск по документам и сканам…';

  @override
  String get documentsSearchContentAction => 'Искать внутри PDF';

  @override
  String documentsSearchingPdfs(int done, int total) {
    return 'Ищем текст в PDF ($done/$total)…';
  }

  @override
  String documentsMatchPages(String pages) {
    return 'Найдено в тексте · стр. $pages';
  }

  @override
  String get documentsScanAction => 'Сканер';

  @override
  String get safModeTitle => 'Режим: только выбранные папки';

  @override
  String get safModeBody =>
      'Сейчас доступны внутренняя память приложения и папки, которые вы подключите сами. Без полного доступа недоступны: общая галерея телефона, поиск по всей памяти, разбивка шкалы по видам файлов и автоподключение флешек.';

  @override
  String get safConnectAction => '+ Подключить папку';

  @override
  String get safFullAccessAction => 'Полный доступ в настройках';

  @override
  String safConnectedNotice(String name) {
    return 'Папка «$name» подключена через SAF';
  }

  @override
  String get safPartialCleanupNote =>
      'Частичный доступ: проверка идёт только во внутренней памяти приложения и подключённых папках.';

  @override
  String get homeStoragePartialNote => 'Частичный доступ · только общий объём';

  @override
  String get homeStoragePhoneTab => 'Телефон';

  @override
  String get homeStorageSdBadge => 'SD-карта';

  @override
  String get homeStorageUsbBadge => 'USB-накопитель';

  @override
  String get filesFolderMenuTitle => 'Действия с папкой';

  @override
  String get filesMenuGroupCreate => 'Создать';

  @override
  String get filesMenuGroupView => 'Вид и выбор';

  @override
  String get filesMenuGroupTools => 'Инструменты';

  @override
  String get filesMenuGroupOpen => 'Открыть';

  @override
  String get filesMenuGroupOrganize => 'Действия';

  @override
  String get filesMenuGroupProtect => 'Защита и упаковка';

  @override
  String get filesMenuGroupOther => 'Сведения и удаление';

  @override
  String get filesMenuSelectAll => 'Выбрать всё';

  @override
  String get filesMenuClearSelection => 'Снять выделение';

  @override
  String get filesMenuRefresh => 'Обновить';

  @override
  String get shareIncomingTitle => 'Получено через «Поделиться»';

  @override
  String shareIncomingCount(int count) {
    return 'Файлов на проверку: $count';
  }

  @override
  String get shareIncomingChecking => 'Проверяем содержимое и безопасность…';

  @override
  String get shareIncomingDestination => 'Куда сохранить';

  @override
  String get shareIncomingChooseHere => 'Сохранять сюда';

  @override
  String shareIncomingSaveCount(int count) {
    return 'Сохранить ($count)';
  }

  @override
  String get shareIncomingSaving => 'Сохраняем…';

  @override
  String shareIncomingSaved(int count) {
    return 'Сохранено файлов: $count';
  }

  @override
  String get shareIncomingImportFailed => 'Не удалось сохранить один из файлов';

  @override
  String get shareVerdictOk => 'Проверено';

  @override
  String get shareVerdictWarning => 'Требует внимания';

  @override
  String get shareVerdictBlocked => 'Заблокировано';

  @override
  String get shareIssueBidiSpoof =>
      'Скрытые символы подмены направления текста в имени — удалены';

  @override
  String get shareIssuePathName =>
      'Попытка выхода из папки в имени файла — имя очищено';

  @override
  String get shareIssueExtMismatch =>
      'Расширение файла не совпадает с реальным содержимым';

  @override
  String get shareIssueExecutable => 'Исполняемый файл или скрипт';

  @override
  String get shareIssueZipBomb =>
      'Обнаружена архивная бомба (слишком высокий размер при распаковке)';

  @override
  String get shareIssueArchiveTraversal =>
      'Архив содержит небезопасные пути («..») — импорт запрещён';

  @override
  String get shareIssueArchiveCorrupt =>
      'Архив повреждён или имеет недопустимую структуру';

  @override
  String get shareIssueSizeLimit =>
      'Превышен лимит размера для приёма (512 МБ)';

  @override
  String get shareIssueEmpty => 'Пустой файл (0 байт)';

  @override
  String get shareKindText => 'Текст';

  @override
  String get shareKindExecutable => 'Исполняемый';

  @override
  String get driveUnavailable => 'Съёмный накопитель недоступен';

  @override
  String get driveSheetSubtitle => 'Съёмный накопитель';

  @override
  String get driveActionsGroup => 'Накопитель';

  @override
  String get driveManageAction => 'Управление накопителем';

  @override
  String get driveManageSub => 'Безопасное извлечение и форматирование';

  @override
  String get driveSafeEjectAction => 'Безопасное извлечение';

  @override
  String get driveSafeEjectSub =>
      'Закрыть зашифрованные папки и дописать данные';

  @override
  String get driveSafeEjectConfirmBody =>
      'Paranoic закроет зашифрованные папки, допишет данные на накопитель и отпустит его.';

  @override
  String get driveSafeEjectConfirmButton => 'Подготовить и извлечь';

  @override
  String driveEjectedDone(String name) {
    return '«$name» безопасно извлечён — можно отключать';
  }

  @override
  String driveEjectSystemHandoff(String name) {
    return '«$name» готов. Нажмите «Извлечь» в настройках Android';
  }

  @override
  String get driveEjectFailed =>
      'Не удалось подготовить накопитель к извлечению';

  @override
  String get driveFormatAction => 'Форматировать';

  @override
  String get driveFormatSub => 'Через настройки системы';

  @override
  String get driveFormatWarning =>
      'Форматирование удалит с накопителя все файлы и зашифрованные папки. Вернуть их будет нельзя.';

  @override
  String get driveFormatFailed => 'Не удалось подготовить накопитель';

  @override
  String get driveSystemFormatNote =>
      'Форматирует сам Android. Paranoic закроет зашифрованные папки, допишет данные и откроет нужные настройки.';

  @override
  String get driveSystemFormatButton => 'Форматировать в настройках системы';

  @override
  String get driveSystemFormatOpened =>
      'Папки закрыты. Выберите форматирование в настройках';

  @override
  String get backupTitle => 'Резервная копия';

  @override
  String get backupSub => 'Папка приложения одним зашифрованным файлом';

  @override
  String get backupWarningTitle =>
      'При удалении приложения «Папка приложения» стирается';

  @override
  String get backupWarningBody =>
      'Все файлы внутри «Папки приложения» будут удалены вместе с приложением. Папки снаружи (память телефона, SD-карта, флешка и сервер) остаются на месте. Android может предложить сохранить данные при удалении, но рассчитывать на это нельзя — делайте зашифрованную копию заранее.';

  @override
  String get backupFilesBannerText =>
      '«Папка приложения» стирается при удалении приложения. Сохраняйте зашифрованную копию наружу.';

  @override
  String get backupFilesBannerAction => 'Копия';

  @override
  String get backupStatusNever => 'Резервная копия ещё не создавалась';

  @override
  String backupStatusLast(String date) {
    return 'Последняя копия: $date';
  }

  @override
  String get backupCreateTitle => 'Создать резервную копию';

  @override
  String get backupCreateSub =>
      'Упаковать «Папку приложения» в один зашифрованный файл .paranoic — на телефон, флешку или сервер';

  @override
  String get backupRestoreTitle => 'Восстановить из копии';

  @override
  String get backupRestoreSub =>
      'Расшифровать файл .paranoic и вернуть файлы без перезаписи существующих';

  @override
  String get backupReminderTitle => 'Напоминание раз в месяц';

  @override
  String get backupReminderSub =>
      'Напоминать о резервной копии на главном экране каждые 30 дней';

  @override
  String get backupNoExternalTarget =>
      'Нет доступной папки снаружи. Подключите папку, флешку или сервер, чтобы сохранить копию вне приложения.';

  @override
  String get backupTargetCannotBeInternal =>
      'Нельзя сохранить копию в саму «Папку приложения» — выберите память телефона, флешку, карту или сервер.';

  @override
  String get backupPickFolderTitle => 'Куда сохранить копию';

  @override
  String get backupPickFolderAction => 'Сохранить сюда';

  @override
  String get backupPickFileTitle => 'Выберите файл копии (.paranoic)';

  @override
  String get backupPickFileAction => 'Выбрать';

  @override
  String get backupNotParanoicFile =>
      'Выберите файл резервной копии с расширением .paranoic';

  @override
  String get backupSheetCreateTitle => 'Зашифрованная копия';

  @override
  String backupSheetCreateSub(String where) {
    return 'Папка назначения: $where';
  }

  @override
  String get backupFileNameLabel => 'Имя файла';

  @override
  String get backupPasswordLabel => 'Пароль шифрования (от 8 символов)';

  @override
  String get backupPasswordConfirmLabel => 'Повторите пароль';

  @override
  String get backupPasswordNote =>
      'Без этого пароля копию невозможно расшифровать. Сохраните его отдельно.';

  @override
  String get backupPasswordShort =>
      'Пароль должен содержать минимум 8 символов';

  @override
  String get backupPasswordMismatch => 'Пароли не совпадают';

  @override
  String get backupCreatingBusy => 'Шифруем и проверяем копию…';

  @override
  String backupCreatedDone(String name, int files, String size) {
    return 'Копия «$name» сохранена ($files файлов, $size)';
  }

  @override
  String get backupCreateFailed => 'Не удалось создать резервную копию';

  @override
  String get backupCreateNoSpace =>
      'Не хватает места. Пока создаётся копия, на устройстве нужно свободно примерно вдвое больше размера «Папки приложения», а там, куда она сохраняется, — место под саму копию';

  @override
  String get backupCreateLimit =>
      'Копия не помещается: накопитель не принимает файл такого размера (FAT32 — не больше 4 ГБ) или в папке больше 100 000 файлов';

  @override
  String get backupSheetRestoreTitle => 'Восстановление из копии';

  @override
  String get backupSheetRestoreSub =>
      'Существующие файлы не перезаписываются; отличающиеся сохраняются рядом.';

  @override
  String get backupPasswordEnterLabel => 'Пароль резервной копии';

  @override
  String get backupRestoringBusy => 'Расшифровываем и восстанавливаем…';

  @override
  String backupRestoredDone(int restored, int skipped) {
    return 'Восстановлено файлов: $restored, без изменений: $skipped';
  }

  @override
  String get backupWrongPassword => 'Неверный пароль резервной копии';

  @override
  String get backupInvalidFile =>
      'Этот файл .paranoic не является резервной копией «Папки приложения»';

  @override
  String get backupRestoreFailed => 'Не удалось восстановить резервную копию';

  @override
  String get backupRestoreNoSpace =>
      'Не хватает места. Для восстановления нужно место под саму копию и под файлы из неё';

  @override
  String get backupHomeBannerTitle => 'Пора сделать резервную копию';

  @override
  String get backupHomeBannerBody =>
      '«Папка приложения» стирается при удалении приложения. Сохраните зашифрованную копию на телефон, флешку или сервер.';

  @override
  String get backupHomeBannerAction => 'Создать копию';

  @override
  String get backupHomeBannerSnooze => 'Через месяц';

  @override
  String get backupHomeBannerDisable => 'Не напоминать';

  @override
  String get backupHomeSnoozedNotice =>
      'Напомним о резервной копии через 30 дней';

  @override
  String get backupHomeDisabledNotice =>
      'Ежемесячные напоминания о резервной копии выключены';

  @override
  String get photoEditorResizeTitle => 'Размер фото';

  @override
  String get photoEditorQualityTitle => 'Качество JPEG';

  @override
  String get photoEditorQualityHigh => 'Высокое';

  @override
  String get photoEditorQualityMedium => 'Среднее';

  @override
  String get photoEditorQualityLight => 'Лёгкое';

  @override
  String get photoEditorMetadataTitle => 'Метаданные';

  @override
  String get photoEditorStripMeta => 'Без метаданных';

  @override
  String get photoEditorKeepMeta => 'Сохранить метаданные';

  @override
  String get photoEditorSaveTitle => 'Сохранить фото';

  @override
  String get photoEditorSaveAsCopy => 'Сохранить как копию';

  @override
  String get photoEditorSaveAsCopySub => 'Оригинал останется нетронутым рядом';

  @override
  String get photoEditorReplaceOriginal => 'Заменить оригинал';

  @override
  String get photoEditorReplaceOriginalSub =>
      'Перезаписать исходный файл новым изображением';

  @override
  String get photoEditorReplaceConfirmTitle => 'Заменить оригинал?';

  @override
  String photoEditorReplaceConfirmBody(String name) {
    return 'Исходный файл «$name» будет заменён новым изображением. Отменить это действие нельзя.';
  }

  @override
  String photoEditorReplacedDone(String name) {
    return 'Оригинал «$name» обновлён';
  }

  @override
  String get photoEditorZoomHint => 'Щипок — приблизить';

  @override
  String get photoEditorSaveAction => 'Сохранить';

  @override
  String get vaultExportEncryptedAction =>
      'Выгрузить зашифрованным (.paranoic)';

  @override
  String get vaultExportEncryptedSub =>
      'Потоково в .paranoic без открытого файла на диске';

  @override
  String get vaultExportEncryptedPickTitle => 'Куда сохранить .paranoic';

  @override
  String get vaultExportEncryptedSheetTitle => 'Выгрузка в .paranoic';

  @override
  String vaultExportEncryptedDone(String name) {
    return 'Сохранено зашифрованным: $name';
  }

  @override
  String get vaultExportEncryptedFailed => 'Не удалось выгрузить в .paranoic';

  @override
  String get transferTargetLabel => 'Папка приёма';

  @override
  String get transferTargetChange => 'Изменить';

  @override
  String get transferPickFolderTitle => 'Куда сохранять принятые файлы';

  @override
  String get transferFilterNote =>
      'Канал защищён X25519 + ML-KEM-768 + ChaCha20-Poly1305; все входящие файлы проверяются фильтром (BiDi, архивы, ..) до сохранения.';

  @override
  String get deleteForeverWarning =>
      'Удалится навсегда — это место не поддерживает корзину.';

  @override
  String get kdfProfileTitle => 'Усиление пароля (Argon2id)';

  @override
  String get kdfProfileStandard => '128 МБ';

  @override
  String get kdfProfileStrong => '256 МБ';

  @override
  String get kdfProfileStandardNote =>
      'Стандарт (128 МБ RAM, ~0.4 с) — подходит для любых телефонов.';

  @override
  String get kdfProfileStrongNote =>
      'Усиленный (256 МБ RAM, ~0.8 с) — рекомендован для телефонов с 6–16 ГБ RAM и ПК.';

  @override
  String get passGenPhrase => 'Фраза (7 слов)';

  @override
  String get passGenSymbols => 'Пароль (20 знаков)';

  @override
  String get passGenGeneratedHint =>
      'Запишите или сохраните пароль — без него данные не восстановить.';

  @override
  String get vaultChangePasswordSub =>
      'Меняет только заголовок. Старые копии папки всё ещё откроются старым паролем.';

  @override
  String get vaultRekeyTitle => 'Смена мастер-ключа (Re-key)';

  @override
  String get vaultRekeySub =>
      'Создать новую папку с новым мастер-ключом и перешифровать все файлы';

  @override
  String get vaultRekeyBanner =>
      'Все файлы будут перешифрованы в новую папку с новым мастер-ключом и ключами файлов (без записи открытых данных на диск). Старая папка останется нетронутой, пока вы сами не подтвердите её удаление.';

  @override
  String get vaultRekeyNewName => 'Имя новой папки';

  @override
  String get vaultRekeyAction => 'Перешифровать в новую папку';

  @override
  String get vaultRekeyRunning => 'Перешифрование и проверка…';

  @override
  String get vaultRekeyPasswordReused =>
      'Эти данные уже открывают старую папку — задайте новый пароль или ключ.';

  @override
  String get vaultRekeyDoneTitle => 'Новая папка создана и проверена';

  @override
  String get vaultRekeyDoneSub =>
      'Все файлы сверены, старый мастер-ключ к новой папке не подходит.';

  @override
  String vaultRekeyDoneBody(String name) {
    return 'Новая папка «$name» готова. Рекомендуется создать для неё ключ восстановления отдельно. Старую папку можно удалить сейчас или оставить.';
  }

  @override
  String get vaultRekeyDeleteOld => 'Удалить старую папку';

  @override
  String get vaultRekeyKeepOld => 'Оставить старую папку';

  @override
  String get vaultRekeyOldDeleted => 'Старая папка удалена';

  @override
  String vaultRekeyDoneNotice(String name) {
    return 'Создана новая папка «$name»';
  }

  @override
  String get vaultDeviceBindTitle => 'Привязка к чипу этого телефона';

  @override
  String get vaultDeviceBindSub =>
      'В ключ шифрования добавится секрет из защищённого чипа (StrongBox/TEE)';

  @override
  String get vaultDeviceBindUnavailable =>
      'Аппаратный чип Keystore недоступен на этом устройстве';

  @override
  String get vaultDeviceBindWarn =>
      'Папку нельзя будет перебрать на чужом компьютере даже зная пароль. При создании автоматически выпустится ключ восстановления — обязательно сохраните его на случай замены телефона.';

  @override
  String get vaultDeviceBindUnlockBadge =>
      'Папка привязана к чипу устройства. Если она перенесена с другого телефона, откройте её ключом восстановления.';

  @override
  String get vaultDeviceKeyMissing =>
      'Эта папка привязана к чипу другого устройства. Откройте её через «Забыли пароль / ключ восстановления».';

  @override
  String get vaultMandatoryRecoveryTitle => 'Сохраните ключ восстановления';

  @override
  String get vaultMandatoryRecoverySub =>
      'Обязательно для папки с привязкой к чипу';

  @override
  String get vaultMandatoryRecoveryBody =>
      'Если телефон сломается, потеряется или приложение будет переустановлено, пароль без чипа не подойдёт. Запишите этот ключ на бумагу или сохраните в надёжном месте — он показывается только один раз.';

  @override
  String get vaultMandatoryRecoveryConfirm =>
      'Я записал(а) ключ восстановления';

  @override
  String get vaultServerConnectToOpen =>
      'Нажмите, чтобы подключить сервер и открыть';

  @override
  String get newVaultServerNote =>
      'Зашифрованная папка создастся прямо на вашем сервере — файлы уходят на сервер уже зашифрованными.';

  @override
  String get vaultBioRowTitle => 'Отпечаток для этой папки';

  @override
  String get vaultBioRowOn =>
      'Включено на этом телефоне · нажмите, чтобы выключить';

  @override
  String get vaultBioRowOff => 'Выключено · вход только по паролю';

  @override
  String get vaultBioEnableTitle => 'Включить отпечаток для папки';

  @override
  String get vaultBioEnableWarn =>
      'Эту папку можно будет открыть отпечатком на этом телефоне без ввода пароля. Ключ хранится в защищённом чипе и автоматически сбрасывается при добавлении нового отпечатка. Включайте по своему желанию — для особо критичных папок лучше оставить только пароль.';

  @override
  String get vaultBioEnableAction => 'Подтвердить отпечатком';

  @override
  String vaultBioPromptEnable(String name) {
    return 'Включить отпечаток для «$name»';
  }

  @override
  String vaultBioPromptOpen(String name) {
    return 'Открыть «$name»';
  }

  @override
  String get vaultBioEnabledNotice => 'Отпечаток включён для этой папки';

  @override
  String get vaultBioDisabledNotice => 'Отпечаток выключен для этой папки';

  @override
  String get vaultBioVerifyPass =>
      'Введите текущий пароль папки, чтобы запечатать быстрое открытие в чипе';

  @override
  String get vaultNewDocAction => 'Создать документ';

  @override
  String get vaultNewDocTitle => 'Новый документ в папке';

  @override
  String get vaultNewDocSub =>
      'Создаётся и шифруется сразу внутри папки — без выхода на обычный диск';

  @override
  String get vaultNewDocNameHint => 'Имя файла (например заметка.md)';

  @override
  String get vaultNewDocBodyHint => 'Текст документа…';

  @override
  String get vaultNewDocSave => 'Сохранить в папку';

  @override
  String vaultNewDocCreated(String name) {
    return 'Документ «$name» сохранён в зашифрованную папку';
  }

  @override
  String get vaultBioTipTitle => 'Открытие этой папки по отпечатку';

  @override
  String get vaultBioTipBody =>
      'Можно включить быстрый вход по отпечатку отдельно для этой папки (кнопка ключа сверху → «Отпечаток на эту папку»). По умолчанию выключено.';

  @override
  String get vaultBioTipSetup => 'Настроить';

  @override
  String get vaultBioTipDismiss => 'Понятно';

  @override
  String get protectionSingleFileTitle => 'Зашифровать файл';

  @override
  String get protectionSingleFileSub =>
      'Отдельный файл .paranoic без создания папки';

  @override
  String get protectionSingleFilePickerTitle => 'Выберите файл для шифрования';

  @override
  String get protectionSingleFilePickerAction => 'Зашифровать';

  @override
  String get protectionSingleFileAlready =>
      'Этот файл уже зашифрован (.paranoic)';

  @override
  String get settingsHwSecuritySection => 'Аппаратная защита устройства';

  @override
  String get settingsHwChipStrongBox =>
      'Выделенный чип безопасности (StrongBox)';

  @override
  String settingsHwChipStrongBoxVendor(String vendor) {
    return 'Выделенный чип · $vendor';
  }

  @override
  String get settingsHwChipTee => 'Стандартный аппаратный чип (TEE)';

  @override
  String get settingsHwChipSoftware => 'Программный Keystore (без спецчипа)';

  @override
  String get settingsHwStrongBoxDetail =>
      'Ключи изолированы в отдельном чипе безопасности. Доступны привязка зашифрованных папок к устройству, аппаратная защита входа и аппаратный отпечаток.';

  @override
  String get settingsHwTeeDetail =>
      'Ключи защищены в зоне процессора (TEE), отдельного чипа StrongBox нет. Привязка зашифрованных папок и защита входа работают через TEE.';

  @override
  String get settingsHwSoftwareDetail =>
      'Устройство не подтвердило аппаратную изоляцию ключей. Полагайтесь на длинный пароль и отдельный файл-ключ.';

  @override
  String get settingsHwSupportsRow => 'Поддерживается на этом устройстве';

  @override
  String get settingsHwCapStrongBox => 'Чип StrongBox';

  @override
  String get settingsHwCapTee => 'Аппаратный TEE';

  @override
  String get settingsHwCapDeviceBind => 'Привязка папок к чипу';

  @override
  String get settingsHwCapBiometric => 'Аппаратный отпечаток';

  @override
  String get settingsHwCapNone => 'Только программная защита';

  @override
  String cleanupShowMore(int count) {
    return 'Показать ещё ($count)';
  }

  @override
  String get trashTitle => 'Корзина';

  @override
  String trashEmptyNote(int days) {
    return 'Удалённые файлы и папки хранятся здесь $days дн. на том же носителе, затем очищаются автоматически.';
  }

  @override
  String get trashPrivacyBanner =>
      'Файлы в корзине не зашифрованы и лежат на том же носителе. Для секретного — зашифрованные папки.';

  @override
  String get trashVolumeOffline => 'Носитель не подключён';

  @override
  String trashExpiresInDays(int days) {
    return 'Удалится через $days дн.';
  }

  @override
  String get trashExpiresToday => 'Удалится сегодня';

  @override
  String trashRestored(Object name) {
    return 'Восстановлено: «$name»';
  }

  @override
  String trashPurgedCount(int count) {
    return 'Удалено навсегда: $count';
  }

  @override
  String get trashActionFailed => 'Не удалось выполнить действие с корзиной';

  @override
  String get trashEmptyAllConfirm =>
      'Все доступные объекты из корзины будут удалены навсегда. Восстановить их будет невозможно.';

  @override
  String get trashPurgeOneConfirm =>
      'Объект будет удалён из корзины навсегда. Восстановить его будет невозможно.';

  @override
  String trashDaysOption(int days) {
    return '$days дн.';
  }

  @override
  String get settingsTrashRetentionTitle => 'Хранить в корзине';

  @override
  String get settingsTrashRetentionSub =>
      'Срок хранения удалённых файлов и папок до автоматической очистки';

  @override
  String deleteToTrashWarning(int days) {
    return 'Переместится в корзину на том же носителе (хранится $days дн.). Можно восстановить в любой момент.';
  }

  @override
  String deleteMixedTrashBreakdown(int toTrash, int forever) {
    return 'В корзину: $toTrash. Навсегда (сервер, подключённые папки): $forever.';
  }

  @override
  String get deleteBypassTrash => 'Удалить сразу навсегда';

  @override
  String get fileEncryptHideName => 'Скрыть имя файла';

  @override
  String get fileEncryptHideNameSub =>
      'Сохранит как pnc-XXXX.paranoic. Настоящее имя зашифровано внутри и вернётся при открытии.';

  @override
  String get vaultRekeyDeviceBindTitle => 'Привязка к этому устройству';

  @override
  String get vaultRekeyDeviceBindKeepSub =>
      'Новая папка останется привязана к чипу телефона и получит новый ключ восстановления.';

  @override
  String get vaultRekeyDeviceBindEnableSub =>
      'Привязать новую папку к чипу этого телефона (будет выпущен обязательный ключ восстановления).';

  @override
  String get vaultRekeyDeviceBindDropWarn =>
      'Внимание: снятие аппаратной привязки снизит уровень защиты новой папки — её копию можно будет перебирать на другом устройстве.';

  @override
  String get vaultRekeyKeyDropWarn =>
      'Внимание: переход с «Ключ + пароль» на «Только пароль» снизит защиту новой папки — внешний 256-битный ключ больше не потребуется.';

  @override
  String get vaultRekeyReduceTitle => 'Снижение уровня защиты';

  @override
  String get vaultRekeyReduceSub => 'Подтвердите ослабление защиты новой папки';

  @override
  String get vaultRekeyReduceBothBody =>
      'Новая папка потеряет два фактора защиты: внешний 256-битный ключ и аппаратную привязку к чипу этого устройства. Продолжить всё равно?';

  @override
  String get vaultRekeyReduceKeyBody =>
      'Новая папка будет открываться только паролем, без внешнего 256-битного ключа. Продолжить всё равно?';

  @override
  String get vaultRekeyReduceBindBody =>
      'Новая папка потеряет аппаратную привязку к чипу этого устройства и станет переносимой. Продолжить всё равно?';

  @override
  String get vaultRekeyReduceConfirm => 'Да, снизить защиту';

  @override
  String get trashUnavailableAbort =>
      'Корзина временно недоступна — удаление остановлено, чтобы не удалить файлы навсегда. Повторите позже.';

  @override
  String get trashSectionRecent => 'Недавно удалённые';

  @override
  String get trashSectionOffline => 'Недоступные накопители';

  @override
  String get trashSectionOrphaned => 'Найденные файлы';

  @override
  String get trashOrphanedHint =>
      'Найдено в .pfm-trash без записи в каталоге. Автоочистка эти файлы не трогает.';

  @override
  String get trashRestoreToAction => 'Восстановить в папку';

  @override
  String get trashSizePending => 'Размер уточняется';

  @override
  String get trashLockedTitle => 'Каталог корзины заблокирован';

  @override
  String get trashLockedBody =>
      'Системный ключ устройства временно недоступен. Файлы в сохранности, автоочистка приостановлена.';

  @override
  String get trashRetryAction => 'Повторить';

  @override
  String get trashCorruptTitle => 'Каталог корзины повреждён';

  @override
  String get trashCorruptBody =>
      'Автоочистка заблокирована, файлы в .pfm-trash не тронуты. Можно восстановить доступ к найденным файлам.';

  @override
  String get trashRecoverOrphansAction => 'Найти и восстановить файлы';

  @override
  String get trashClockJumpTitle => 'Автоочистка приостановлена';

  @override
  String get trashClockJumpBody =>
      'Системное время заметно сдвинулось вперёд. Подтвердите очистку просроченных файлов вручную.';

  @override
  String get trashClockJumpConfirm => 'Подтвердить очистку';

  @override
  String trashLoadMore(int remaining) {
    return 'Показать ещё ($remaining)';
  }

  @override
  String get lockCheckingState => 'Проверка состояния блокировки…';

  @override
  String get lockKeyUnavailableTitle => 'Ключ устройства недоступен';

  @override
  String get lockKeyUnavailableBody =>
      'Android Keystore временно недоступен. Интерфейс остаётся закрытым, запись блокировки сохранена.';

  @override
  String get lockCorruptTitle => 'Запись блокировки повреждена';

  @override
  String get lockCorruptBody =>
      'Не удалось проверить запись блокировки. Доступ закрыт — для восстановления переустановите приложение или очистите его данные. Зашифрованные папки в памяти устройства сохранятся.';

  @override
  String get lockRetryButton => 'Повторить проверку';

  @override
  String get settingsHwPerKeyTitle => 'Защита ключей по назначению';

  @override
  String get settingsHwKeyLock => 'Пароль входа';

  @override
  String get settingsHwKeyJournal => 'Журнал и каталог';

  @override
  String get settingsHwKeyQuick => 'Быстрый вход';

  @override
  String get settingsHwKeyVaultBio => 'Биометрия папок';

  @override
  String get settingsHwKeyVaultBind => 'Привязка папок';

  @override
  String get settingsHwLevelStrongBox => 'StrongBox';

  @override
  String get settingsHwLevelTee => 'TEE';

  @override
  String get settingsHwLevelSoftware => 'Программный';

  @override
  String get settingsHwLevelUnavailable => 'Не создан';

  @override
  String get settingsHwLevelUnknown => 'Неизвестно';

  @override
  String get shareVerdictUninspectable => 'Не проверено внутри';

  @override
  String get shareIssueEncryptedArchive =>
      'Архив защищён паролем. Внутреннее содержимое не проверено.';

  @override
  String transferShowAllFiles(int count) {
    return 'Показать все файлы ($count)';
  }

  @override
  String get transferAllFilesTitle => 'Все файлы передачи';

  @override
  String get transferManifestTooLarge =>
      'Список файлов слишком велик для одного пакета. Разделите передачу на несколько частей.';

  @override
  String get transferPartialTitle => 'Передача прервана';

  @override
  String transferPartialSummary(int saved, int total, int missing) {
    return 'Сохранено $saved из $total файлов. Не получено: $missing.';
  }

  @override
  String transferShowSaved(int count) {
    return 'Показать сохранённые ($count)';
  }

  @override
  String get transferSavedFilesTitle => 'Сохранённые файлы';

  @override
  String get transferWarningTitle => 'Проверьте входящий файл';

  @override
  String transferWarningPrompt(String name) {
    return 'Файл «$name» требует подтверждения перед сохранением.';
  }

  @override
  String get transferAllowFile => 'Сохранить файл';

  @override
  String get transferSkipFile => 'Отклонить';

  @override
  String get cloudCertTofuWarning =>
      'При первом подключении сверьте этот отпечаток напрямую на сервере — до закрепления перехват соединения не исключён.';

  @override
  String get viewerStripDocBasic => 'Очистить основные метаданные';

  @override
  String get viewerStripDocExtended => 'Расширенная очистка приватности';

  @override
  String get viewerStripDocExtendedHint =>
      'Расширенная очистка дополнительно удаляет имена, инициалы и даты рецензентов в комментариях и истории правок Office.';

  @override
  String get viewerMetaCommentsTitle => 'Комментарии и правки';

  @override
  String get viewerMetaCommentsPresent =>
      'Могут содержать имена и инициалы редакторов';

  @override
  String get viewerMetaAttachmentsTitle => 'Вложения в документе';

  @override
  String get viewerMetaAttachmentsPresent =>
      'Вложенные файлы не очищаются автоматически';

  @override
  String get viewerMetaSignaturesTitle => 'Цифровая подпись';

  @override
  String get viewerMetaSignaturesPresent =>
      'Очистка метаданных сделает подпись недействительной';

  @override
  String get viewerMetaRevisionsTitle => 'История изменений PDF';

  @override
  String get viewerMetaRevisionsPresent =>
      'Документ будет пересобран в одну чистую ревизию';

  @override
  String driveBlockedByActiveJobs(int count) {
    return 'Операция остановлена: активных заданий — $count. Дождитесь их завершения или отмените.';
  }

  @override
  String get driveLockFailed =>
      'Не удалось закрыть зашифрованные папки — операция остановлена';

  @override
  String get driveDetachFailed =>
      'Не удалось отключить накопитель. Операция остановлена';

  @override
  String get driveVolumeChanged =>
      'Накопитель был отключён или заменён — операция отменена';

  @override
  String get driveSyncFailed =>
      'Не удалось дописать данные. Проверьте накопитель, прежде чем отключать';

  @override
  String get vaultLengthUnconfirmedShort => 'длина не подтверждена форматом';

  @override
  String get vaultLengthUnconfirmedTitle =>
      'Длина файла не подтверждена Cryptomator';

  @override
  String get vaultLengthUnconfirmedBody =>
      'Каждый прочитанный блок Cryptomator прошёл проверку подлинности, но сам формат не подтверждает, не были ли удалены целые блоки в конце файла. Это также бывает у пустых файлов и файлов с размером, кратным 32 КиБ, и само по себе не означает повреждение.';

  @override
  String get vaultLengthUnconfirmedOpenAction => 'Открыть';

  @override
  String get vaultLengthUnconfirmedExportAction => 'Выгрузить';

  @override
  String get vaultLengthUnconfirmedSaveCopyAction =>
      'Редактировать как отдельную копию';

  @override
  String get vaultLengthUnconfirmedCopyTitle => 'Сохранить отдельную копию';

  @override
  String get vaultLengthUnconfirmedCopySub =>
      'Исходный файл в Cryptomator останется нетронутым';

  @override
  String get cleanupModeQuick => 'Быстрый';

  @override
  String get cleanupModeDeep => 'Глубокий';

  @override
  String get cleanupPartialBannerTitle => 'Частичный анализ';

  @override
  String get cleanupPartialBannerBody =>
      'Анализ остановился по защитным лимитам времени или объёма — часть файлов и дубликатов не проверялась.';

  @override
  String get cleanupRunDeepAction => 'Запустить глубокий анализ';

  @override
  String get cleanupCancelScan => 'Отменить анализ';

  @override
  String get cleanupKeeperBadge => 'Сохранить';

  @override
  String get cleanupKeepOneCopyNotice =>
      'В каждой группе дубликатов должна остаться хотя бы одна невыбранная копия';

  @override
  String get cleanupVerifyingDuplicates => 'Проверяем содержимое дубликатов…';

  @override
  String cleanupDupsSkippedChanged(int count) {
    return 'Пропущено $count: файл или сохранённая копия изменились с момента сканирования';
  }

  @override
  String cleanupMovedToTrashSummary(int count, String size) {
    return 'Перемещено в корзину: $count ($size) · место освободится после очистки корзины';
  }

  @override
  String cleanupFreedSummary(int count, String size) {
    return 'Удалено навсегда: $count · освобождено $size';
  }

  @override
  String get transferKeyCopiedSensitive =>
      'Ключ скопирован (очистится через 60 с)';

  @override
  String get editorDiscardedOnLock =>
      'Несохранённые правки текста были сброшены при блокировке';

  @override
  String get trashRebindVolumeAction => 'Это тот же накопитель';

  @override
  String get trashRebindVolumeConfirm =>
      'Если метка накопителя повредилась при сбое питания, Paranoic перепривяжет только те записи, файлы которых реально находятся в корзине этого накопителя.';

  @override
  String trashRebindVolumeDone(int count) {
    return 'Восстановлена связь с накопителем: $count';
  }

  @override
  String get trashRebindVolumeNone =>
      'На текущем накопителе не найдено подходящих файлов корзины';

  @override
  String get deleteNestedVaultRefused =>
      'Внутри папки есть зашифрованная папка — сначала перенесите или удалите её отдельно';

  @override
  String get errNoSpace => 'Недостаточно места на накопителе';

  @override
  String get errLimit =>
      'Слишком большой файл для этого накопителя или слишком много файлов';

  @override
  String get placeDisconnectAction => 'Отключить папку';

  @override
  String get placeDisconnectSub =>
      'Убрать из списка мест (файлы останутся на месте)';

  @override
  String placeDisconnectConfirmTitle(String name) {
    return 'Отключить папку «$name»?';
  }

  @override
  String get placeDisconnectConfirmBody =>
      'Папка исчезнет из списка мест в Paranoic. Сами файлы на устройстве не будут затронуты.';

  @override
  String placeDisconnectedNotice(String name) {
    return 'Папка «$name» отключена';
  }

  @override
  String get usageSystemAndAppData => 'Система и приложения';

  @override
  String get vaultCopyOnlyNotice =>
      'Зашифрованная папка скопирована в закрытом виде. Проверьте, что копия открывается, затем удалите оригинал вручную';

  @override
  String get vaultCopyOnlyHint =>
      'Переносится копированием в закрытом виде — оригинал остаётся на месте до вашей проверки';

  @override
  String get filesImportFiles => 'Импортировать файл…';

  @override
  String get filesImportSub => 'Скопировать в текущую папку';

  @override
  String get filesImportFromPlaces => 'Из подключённых папок';

  @override
  String get filesImportFromSystem => 'Выбрать через систему';

  @override
  String filesImportedCount(int count) {
    return 'Импортировано файлов: $count';
  }

  @override
  String get filesImportBlocked => 'Файл отклонён проверкой безопасности';

  @override
  String get vaultSafReadOnlyTitle => 'Только чтение в режиме SAF';

  @override
  String get vaultSafReadOnlyBody =>
      'Открытие, просмотр и экспорт работают. Для добавления и правки файлов во внешней зашифрованной папке включите «Доступ ко всем файлам» (Android SAF не гарантирует атомарную замену) или создайте зашифрованную папку во «Внутренней памяти».';

  @override
  String vaultUnavailableSaf(String format) {
    return '$format · нужен полный доступ к памяти';
  }

  @override
  String get filesSafGrantStorageHint =>
      'Подключите нужную папку или включите «Доступ ко всем файлам» в настройках';

  @override
  String get vaultFileExported => 'Файл сохранён';

  @override
  String get homeStorageAnalyzeAction => 'Очистка';

  @override
  String get settingsGroupSecurityAccess => 'Защита и доступ';

  @override
  String get settingsGroupInterfaceFiles => 'Интерфейс и файлы';

  @override
  String get settingsGroupSystemAbout => 'Система и приложение';

  @override
  String get toolsSearchCut => 'Показаны не все совпадения — уточните запрос';

  @override
  String deleteHasVault(String name) {
    return 'Внутри зашифрованная папка «$name». В корзину она не кладётся: удалится навсегда, восстановить её будет нельзя.';
  }

  @override
  String deleteVaultUnknown(String name) {
    return 'В «$name» слишком много папок, проверить все не удалось. Если внутри есть зашифрованная папка, она удалится вместе с остальным.';
  }

  @override
  String deleteOriginalsQuestion(int count) {
    return 'Удалить открытые оригиналы ($count)?';
  }

  @override
  String deleteOriginalsWarning(int days) {
    return 'Файлы зашифрованы, но их открытые копии остались на прежнем месте. Из корзины они сотрутся через $days дн.; корзина не зашифрована.';
  }

  @override
  String get deleteOriginalsKeep => 'Оставить';

  @override
  String vaultAddStopped(int added, int total) {
    return 'Остановлено. Добавлено $added из $total';
  }

  @override
  String vaultAddLocked(int added, int total) {
    return 'Прервано блокировкой. Добавлено $added из $total';
  }

  @override
  String vaultAddNoSpace(int added, int total) {
    return 'Не хватило места. Добавлено $added из $total';
  }

  @override
  String vaultAddPartly(int added, int total) {
    return 'Добавлено $added из $total. Остальные не приняты: такое имя уже есть или файл недоступен';
  }

  @override
  String jobEncrypting(String name) {
    return 'Шифрование · $name';
  }

  @override
  String jobEncryptingDetail(int done, int total, int percent) {
    return '$done из $total · $percent%';
  }

  @override
  String get shareToApp => 'Другому приложению';

  @override
  String get shareToAppSub => 'Мессенджер, почта, печать';

  @override
  String get shareByQr => 'На своё устройство по QR';

  @override
  String get shareByQrSub => 'По локальной сети, минуя интернет';

  @override
  String get shareEncryptedCopy => 'Копия под паролем';

  @override
  String get shareEncryptedCopySub =>
      'Файл .paranoic, который можно отправить куда угодно';

  @override
  String get toEncryptedFolder => 'В зашифрованную папку';

  @override
  String get toEncryptedFolderSub => 'Добавить в свою папку под паролем';

  @override
  String get shareNoApp =>
      'Не удалось отправить: файл изменился или нет подходящего приложения';

  @override
  String get shareCopyFirst =>
      'Этот файл не на телефоне. Сначала скопируйте его в память';

  @override
  String get shareFilesOnly => 'Выберите файлы: папку можно отправить архивом';

  @override
  String get shareIncomingToVault => 'Сохранить и зашифровать в папку';

  @override
  String vaultAddHere(int count) {
    return 'Добавить сюда ($count)';
  }

  @override
  String get favoritesHint => 'Места, папки и файлы под рукой';

  @override
  String get filesHashCompareHint => 'Вставьте сумму с сайта автора';

  @override
  String get filesHashSame => 'Совпадает: файл не изменён';

  @override
  String get filesHashDifferent => 'Не совпадает: файл другой или повреждён';

  @override
  String get filesHashShort => 'В сумме SHA-256 должно быть 64 знака';

  @override
  String get cleanupNothing => 'Лишнего не найдено';

  @override
  String get newVaultMore => 'Дополнительно';

  @override
  String cleanupCanFree(String size) {
    return 'Можно освободить $size';
  }

  @override
  String get workStop => 'Остановить';

  @override
  String get workStopped => 'Остановлено';

  @override
  String get workEncrypting => 'Идёт шифрование';

  @override
  String get workPacking => 'Упаковка архива';

  @override
  String get workUnpacking => 'Распаковка архива';

  @override
  String get workBackup => 'Резервная копия';

  @override
  String get workRestore => 'Восстановление из копии';

  @override
  String get workTransfer => 'Передача файлов';

  @override
  String get workRunning => 'Работа с файлами';

  @override
  String get noticeLock => 'Заблокировать';

  @override
  String get noticeTapToOpen => 'Нажмите, чтобы вернуться в приложение';

  @override
  String workMore(int count) {
    return 'ещё: $count';
  }

  @override
  String get filesDocWord => 'Документ Word';

  @override
  String get filesDocExcel => 'Таблица Excel';

  @override
  String get filesDocOdt => 'Документ OpenDocument';

  @override
  String get toolsFormatsOfficeSub =>
      'Просмотр. DOCX, ODT и XLSX можно создать и править; файлы из других программ — только просмотр';

  @override
  String get editorLeaveTitle => 'Сохранить изменения?';

  @override
  String get editorLeaveWithoutSaving => 'Выйти без сохранения';

  @override
  String get sheetSubtitle => 'Таблица · без формул';

  @override
  String get sheetCellHint => 'Текст или число';

  @override
  String sheetInsertRow(String name) {
    return 'Вставить строку перед $name';
  }

  @override
  String sheetInsertColumn(String name) {
    return 'Вставить столбец перед $name';
  }

  @override
  String sheetDeleteRow(String name) {
    return 'Удалить строку $name';
  }

  @override
  String sheetDeleteColumn(String name) {
    return 'Удалить столбец $name';
  }

  @override
  String diagReportBuild(Object sha) {
    return 'сборка=$sha';
  }

  @override
  String diagReportNativeHeap(Object mb) {
    return 'Native Heap: $mb МБ';
  }

  @override
  String diagReportStorage(Object free, Object total) {
    return 'Внутреннее хранилище: свободно $free / $total МБ';
  }

  @override
  String diagReportSaf(Object read, Object write) {
    return 'SAF-сессии: чтение=$read, запись=$write';
  }

  @override
  String diagReportKeys(Object keys) {
    return 'Keystore по ключам: $keys';
  }

  @override
  String get diagReportSubsystems => '--- Состояние подсистем ---';

  @override
  String diagReportLock(Object state, Object set) {
    return 'Блокировка входа: state=$state, настроена=$set';
  }

  @override
  String diagReportLockFailed(Object error) {
    return 'Блокировка входа: ошибка ($error)';
  }

  @override
  String diagReportTrash(Object stats) {
    return 'Корзина: $stats';
  }

  @override
  String diagReportTrashFailed(Object error) {
    return 'Корзина: ошибка ($error)';
  }

  @override
  String diagReportPlaces(
    Object places,
    Object servers,
    Object vaults,
    Object trash,
  ) {
    return 'Места и хранилища: мест=$places, серверов=$servers, хранилищ в каталоге=$vaults, в корзине=$trash';
  }

  @override
  String diagReportJobs(Object count, Object stats) {
    return 'Журнал задач ($count): $stats';
  }

  @override
  String diagReportJobsFailed(Object error) {
    return 'Журнал задач: ошибка ($error)';
  }

  @override
  String diagReportChecks(Object count) {
    return '--- Самопроверка ядра ($count) ---';
  }

  @override
  String diagReportChecksTotal(Object stats) {
    return 'Итог: $stats';
  }

  @override
  String diagBadgeNative(Object mb) {
    return 'Native: $mb МБ';
  }

  @override
  String diagBadgeFree(Object gb) {
    return 'Свободно: $gb ГБ';
  }

  @override
  String diagBadgeTrash(Object state, Object count) {
    return 'Корзина: $state ($count)';
  }

  @override
  String diagBadgeJobs(Object active, Object failed) {
    return 'Задачи: акт. $active · ош. $failed';
  }

  @override
  String diagBadgeBuild(Object sha) {
    return 'сборка $sha';
  }

  @override
  String get vaultDeleteFailedDiag => 'Не удалось удалить зашифрованную папку';

  @override
  String get safFolderUnnamed => 'Папка';

  @override
  String get categoryVaults => 'Зашифрованные';

  @override
  String get vaultSearchHint => 'Поиск во всей зашифрованной папке';

  @override
  String get vaultSearchNarrow => 'Показано не всё — уточните запрос.';

  @override
  String vaultSearchUnread(int count) {
    return 'Не удалось прочитать папок: $count';
  }

  @override
  String get vaultMoveTitle => 'Куда переместить';

  @override
  String vaultMovedCount(int count) {
    return 'Перемещено: $count';
  }

  @override
  String vaultDeletedCount(int count) {
    return 'Удалено: $count';
  }

  @override
  String vaultExportedCount(int count) {
    return 'Сохранено незашифрованных копий: $count';
  }

  @override
  String vaultDonePartly(int done, int total, String reason) {
    return 'Сделано $done из $total. $reason';
  }

  @override
  String get vaultDeleteManyWarning =>
      'Внутри зашифрованной папки корзины нет: выбранное будет удалено навсегда.';

  @override
  String get vaultNoSubfolders => 'Папок здесь нет';

  @override
  String get vaultAlreadyHere => 'Уже лежит здесь';

  @override
  String get vaultTakePhoto => 'Снять фото';

  @override
  String vaultPhotoHint(String name) {
    return 'Сразу в «$name», мимо галереи';
  }

  @override
  String vaultPhotosTaken(int count) {
    return 'Зашифровано снимков: $count';
  }

  @override
  String get openedFailed =>
      'Не удалось принять файл: он слишком большой или приложение его не отдало';

  @override
  String get openedChangesKept => 'Изменённое сохранено в «В приложении»';

  @override
  String get openedAfterTitle => 'Что сделать с файлом?';

  @override
  String get openedReturn => 'Вернуться';

  @override
  String get openedReturnSub => 'Копия в Paranoic будет удалена';

  @override
  String get openedKeep => 'Сохранить';

  @override
  String get openedKeepSub => 'Выбрать папку';

  @override
  String get batchRenameTitle => 'Переименовать по порядку';

  @override
  String get batchRenameHint => 'Общее имя, например «Отпуск»';

  @override
  String get batchRenameClash =>
      'Такие имена в папке уже есть. Выберите другое.';

  @override
  String batchRenamed(int count) {
    return 'Переименовано: $count';
  }

  @override
  String get batchRenamePartly => 'Переименованы не все файлы';

  @override
  String mediaResumedAt(String time) {
    return 'Продолжаем с $time';
  }

  @override
  String get shortcutScanner => 'Сканер';

  @override
  String get shortcutNote => 'Новая заметка';

  @override
  String get shortcutLock => 'Заблокировать всё';

  @override
  String get defaultsTitle => 'Открывать в Paranoic';

  @override
  String get defaultsSub => 'Приложение по умолчанию для форматов';

  @override
  String get defaultsHow =>
      'Нажмите формат. В окне Android выберите Paranoic, затем «Всегда». Android запоминает каждый формат отдельно и разрешает выбирать только вам.';

  @override
  String get defaultsBooks => 'Книги';

  @override
  String get defaultsOwn => 'Открывает Paranoic';

  @override
  String get defaultsAsk => 'Android каждый раз спрашивает';

  @override
  String defaultsAlready(String format) {
    return '$format уже открывает Paranoic';
  }

  @override
  String get defaultsNoDialog => 'Android не показал выбор приложения';

  @override
  String defaultsOtherTitle(String format, String app) {
    return '$format открывает $app';
  }

  @override
  String get defaultsOtherHow =>
      'Android не даёт одному приложению сменить выбор другого. На странице откройте «Открывать по умолчанию» и сбросьте настройки. Потом вернитесь сюда и нажмите формат ещё раз.';

  @override
  String defaultsOpenPage(String app) {
    return 'Страница «$app»';
  }

  @override
  String get defaultsClear => 'Больше не открывать в Paranoic';

  @override
  String get defaultsCleared => 'Выбор сброшен. Android снова будет спрашивать';

  @override
  String get defaultsNotCleared =>
      'Android не сбросил выбор. Это можно сделать на странице приложения в настройках';
}
