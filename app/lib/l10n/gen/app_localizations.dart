import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ru.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'gen/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ru'),
  ];

  /// No description provided for @settingsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Настройки'**
  String get settingsTitle;

  /// No description provided for @settingsShellSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Система и оформление'**
  String get settingsShellSubtitle;

  /// No description provided for @licensesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сторонние компоненты'**
  String get licensesTitle;

  /// No description provided for @licensesSearch.
  ///
  /// In ru, this message translates to:
  /// **'Найти библиотеку ({count})'**
  String licensesSearch(int count);

  /// No description provided for @licensesCount.
  ///
  /// In ru, this message translates to:
  /// **'Лицензий: {count}'**
  String licensesCount(int count);

  /// No description provided for @languageSystem.
  ///
  /// In ru, this message translates to:
  /// **'Как в системе'**
  String get languageSystem;

  /// No description provided for @tabHome.
  ///
  /// In ru, this message translates to:
  /// **'Главная'**
  String get tabHome;

  /// No description provided for @tabHomeSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Защита активна · локально'**
  String get tabHomeSubtitle;

  /// No description provided for @tabFiles.
  ///
  /// In ru, this message translates to:
  /// **'Файлы'**
  String get tabFiles;

  /// No description provided for @tabFilesSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Управление файлами'**
  String get tabFilesSubtitle;

  /// No description provided for @tabMedia.
  ///
  /// In ru, this message translates to:
  /// **'Медиа'**
  String get tabMedia;

  /// No description provided for @tabMediaSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Фото · видео · аудио'**
  String get tabMediaSubtitle;

  /// No description provided for @tabSecurity.
  ///
  /// In ru, this message translates to:
  /// **'Защита'**
  String get tabSecurity;

  /// No description provided for @tabSecuritySubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Папки, ключи и вход'**
  String get tabSecuritySubtitle;

  /// No description provided for @deleteFailure.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось удалить {failed} из {total}: {cause}'**
  String deleteFailure(Object failed, Object total, Object cause);

  /// No description provided for @deleteOneQuestion.
  ///
  /// In ru, this message translates to:
  /// **'Удалить «{name}»?'**
  String deleteOneQuestion(Object name);

  /// No description provided for @deleteManyQuestion.
  ///
  /// In ru, this message translates to:
  /// **'Удалить объектов: {count}?'**
  String deleteManyQuestion(Object count);

  /// No description provided for @commonCancel.
  ///
  /// In ru, this message translates to:
  /// **'Отмена'**
  String get commonCancel;

  /// No description provided for @commonDelete.
  ///
  /// In ru, this message translates to:
  /// **'Удалить'**
  String get commonDelete;

  /// No description provided for @deleteLogged.
  ///
  /// In ru, this message translates to:
  /// **'Удаление: {way}, {result}'**
  String deleteLogged(Object way, Object result);

  /// No description provided for @lockWrongPassword.
  ///
  /// In ru, this message translates to:
  /// **'Неверный пароль'**
  String get lockWrongPassword;

  /// No description provided for @lockTooManyAttempts.
  ///
  /// In ru, this message translates to:
  /// **'Слишком много попыток. Подождите'**
  String get lockTooManyAttempts;

  /// No description provided for @lockPasswordTooShort.
  ///
  /// In ru, this message translates to:
  /// **'Слишком короткий пароль'**
  String get lockPasswordTooShort;

  /// No description provided for @lockRecordDamaged.
  ///
  /// In ru, this message translates to:
  /// **'Запись блокировки повреждена'**
  String get lockRecordDamaged;

  /// No description provided for @lockCheckFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось проверить пароль'**
  String get lockCheckFailed;

  /// No description provided for @lockWaitSeconds.
  ///
  /// In ru, this message translates to:
  /// **'{reason} · ждать {seconds} с'**
  String lockWaitSeconds(Object reason, Object seconds);

  /// No description provided for @lockFingerprintNotConfirmedUsePassword.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток не подтверждён. Введите пароль'**
  String get lockFingerprintNotConfirmedUsePassword;

  /// No description provided for @lockEnterPassword.
  ///
  /// In ru, this message translates to:
  /// **'Введите пароль входа'**
  String get lockEnterPassword;

  /// No description provided for @commonPassword.
  ///
  /// In ru, this message translates to:
  /// **'Пароль'**
  String get commonPassword;

  /// No description provided for @lockChecking.
  ///
  /// In ru, this message translates to:
  /// **'Проверка…'**
  String get lockChecking;

  /// No description provided for @lockSignIn.
  ///
  /// In ru, this message translates to:
  /// **'Войти'**
  String get lockSignIn;

  /// No description provided for @lockByFingerprint.
  ///
  /// In ru, this message translates to:
  /// **'По отпечатку'**
  String get lockByFingerprint;

  /// No description provided for @lockHonestNote.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка закрывает вход в приложение. Файлы шифруют только зашифрованные папки.'**
  String get lockHonestNote;

  /// No description provided for @lockPasswordRemoved.
  ///
  /// In ru, this message translates to:
  /// **'Пароль входа убран'**
  String get lockPasswordRemoved;

  /// No description provided for @lockPasswordSet.
  ///
  /// In ru, this message translates to:
  /// **'Пароль входа задан'**
  String get lockPasswordSet;

  /// No description provided for @lockSetPasswordFirst.
  ///
  /// In ru, this message translates to:
  /// **'Сначала задайте пароль входа'**
  String get lockSetPasswordFirst;

  /// No description provided for @lockNoFingerprintEnrolled.
  ///
  /// In ru, this message translates to:
  /// **'На телефоне не настроен отпечаток'**
  String get lockNoFingerprintEnrolled;

  /// No description provided for @lockFingerprintUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток на этом телефоне недоступен'**
  String get lockFingerprintUnavailable;

  /// No description provided for @lockFingerprintOn.
  ///
  /// In ru, this message translates to:
  /// **'Вход по отпечатку включён'**
  String get lockFingerprintOn;

  /// No description provided for @lockFingerprintNotConfirmed.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток не подтверждён'**
  String get lockFingerprintNotConfirmed;

  /// No description provided for @lockAppPassword.
  ///
  /// In ru, this message translates to:
  /// **'Пароль входа'**
  String get lockAppPassword;

  /// No description provided for @lockPasswordIsSet.
  ///
  /// In ru, this message translates to:
  /// **'Задан · приложение открывается только с ним'**
  String get lockPasswordIsSet;

  /// No description provided for @lockPasswordNotSet.
  ///
  /// In ru, this message translates to:
  /// **'Не задан · приложение открывается без пароля'**
  String get lockPasswordNotSet;

  /// No description provided for @commonChange.
  ///
  /// In ru, this message translates to:
  /// **'Сменить'**
  String get commonChange;

  /// No description provided for @commonSet.
  ///
  /// In ru, this message translates to:
  /// **'Задать'**
  String get commonSet;

  /// No description provided for @commonRemove.
  ///
  /// In ru, this message translates to:
  /// **'Убрать'**
  String get commonRemove;

  /// No description provided for @lockFingerprintSignIn.
  ///
  /// In ru, this message translates to:
  /// **'Вход по отпечатку'**
  String get lockFingerprintSignIn;

  /// No description provided for @lockFingerprintCaption.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый вход вместо пароля'**
  String get lockFingerprintCaption;

  /// No description provided for @lockSettingsNote.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка закрывает вход в приложение, но не шифрует файлы. Для шифрования — зашифрованные папки.'**
  String get lockSettingsNote;

  /// No description provided for @lockConfirmPassword.
  ///
  /// In ru, this message translates to:
  /// **'Подтвердите пароль'**
  String get lockConfirmPassword;

  /// No description provided for @lockEnterCurrent.
  ///
  /// In ru, this message translates to:
  /// **'Введите текущий пароль'**
  String get lockEnterCurrent;

  /// No description provided for @lockMinLength.
  ///
  /// In ru, this message translates to:
  /// **'Не короче {count} знаков'**
  String lockMinLength(Object count);

  /// No description provided for @lockPasswordsDiffer.
  ///
  /// In ru, this message translates to:
  /// **'Пароли не совпадают'**
  String get lockPasswordsDiffer;

  /// No description provided for @lockCurrentPassword.
  ///
  /// In ru, this message translates to:
  /// **'Текущий пароль'**
  String get lockCurrentPassword;

  /// No description provided for @lockNewPassword.
  ///
  /// In ru, this message translates to:
  /// **'Новый пароль'**
  String get lockNewPassword;

  /// No description provided for @lockRepeatNewPassword.
  ///
  /// In ru, this message translates to:
  /// **'Повторите новый пароль'**
  String get lockRepeatNewPassword;

  /// No description provided for @lockForgottenNote.
  ///
  /// In ru, this message translates to:
  /// **'Не короче {count} знаков. Забытый пароль входа можно сбросить только очисткой данных приложения.'**
  String lockForgottenNote(Object count);

  /// No description provided for @commonDone.
  ///
  /// In ru, this message translates to:
  /// **'Готово'**
  String get commonDone;

  /// No description provided for @cloudTitle.
  ///
  /// In ru, this message translates to:
  /// **'Свой сервер'**
  String get cloudTitle;

  /// No description provided for @cloudNoConnections.
  ///
  /// In ru, this message translates to:
  /// **'Нет подключений'**
  String get cloudNoConnections;

  /// No description provided for @cloudConnectedCount.
  ///
  /// In ru, this message translates to:
  /// **'Подключено: {count}'**
  String cloudConnectedCount(Object count);

  /// No description provided for @cloudEmptyRemark.
  ///
  /// In ru, this message translates to:
  /// **'Ваши файлы — там, где вы решите. Без нас посередине.'**
  String get cloudEmptyRemark;

  /// No description provided for @cloudServers.
  ///
  /// In ru, this message translates to:
  /// **'Серверы'**
  String get cloudServers;

  /// No description provided for @cloudConnectedInFiles.
  ///
  /// In ru, this message translates to:
  /// **'Подключено · есть в Файлах'**
  String get cloudConnectedInFiles;

  /// No description provided for @commonConnect.
  ///
  /// In ru, this message translates to:
  /// **'Подключить'**
  String get commonConnect;

  /// No description provided for @cloudWebdavSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Свой сервер, NAS'**
  String get cloudWebdavSubtitle;

  /// No description provided for @cloudNextcloudSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Через WebDAV, пароль приложения'**
  String get cloudNextcloudSubtitle;

  /// No description provided for @cloudPasswordNote.
  ///
  /// In ru, this message translates to:
  /// **'Пароль сервера хранится только запечатанным ключом устройства. Приложение не ходит в сеть без вашей команды.'**
  String get cloudPasswordNote;

  /// No description provided for @cloudNextcloudSheetSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Адрес сервера и пароль приложения'**
  String get cloudNextcloudSheetSubtitle;

  /// No description provided for @cloudWebdavSheetSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Адрес папки WebDAV'**
  String get cloudWebdavSheetSubtitle;

  /// No description provided for @cloudServerAddress.
  ///
  /// In ru, this message translates to:
  /// **'Адрес сервера'**
  String get cloudServerAddress;

  /// No description provided for @cloudAddressHttps.
  ///
  /// In ru, this message translates to:
  /// **'Адрес (https://…)'**
  String get cloudAddressHttps;

  /// No description provided for @cloudLogin.
  ///
  /// In ru, this message translates to:
  /// **'Логин'**
  String get cloudLogin;

  /// No description provided for @cloudAppPassword.
  ///
  /// In ru, this message translates to:
  /// **'Пароль приложения'**
  String get cloudAppPassword;

  /// No description provided for @cloudConnecting.
  ///
  /// In ru, this message translates to:
  /// **'Подключаем…'**
  String get cloudConnecting;

  /// No description provided for @cloudConnectedNotice.
  ///
  /// In ru, this message translates to:
  /// **'«{name}» подключён и есть в Файлах'**
  String cloudConnectedNotice(Object name);

  /// No description provided for @cloudLoginRefused.
  ///
  /// In ru, this message translates to:
  /// **'Сервер не принял логин или пароль.'**
  String get cloudLoginRefused;

  /// No description provided for @cloudConnectFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось подключиться. Проверьте адрес (нужен https) и сеть.'**
  String get cloudConnectFailed;

  /// No description provided for @cloudWebdavServer.
  ///
  /// In ru, this message translates to:
  /// **'Сервер WebDAV'**
  String get cloudWebdavServer;

  /// No description provided for @cloudForgetServer.
  ///
  /// In ru, this message translates to:
  /// **'Забыть сервер'**
  String get cloudForgetServer;

  /// No description provided for @cloudForgetSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Файлы на сервере не трогаются'**
  String get cloudForgetSubtitle;

  /// No description provided for @cloudForgotten.
  ///
  /// In ru, this message translates to:
  /// **'«{name}» забыт, пароль удалён'**
  String cloudForgotten(Object name);

  /// No description provided for @cloudForgetBusy.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось забыть «{name}»: идёт работа с ним'**
  String cloudForgetBusy(Object name);

  /// No description provided for @cloudTrustNote.
  ///
  /// In ru, this message translates to:
  /// **'Подключайте только серверы, которым доверяете. Владелец сервера видит всё, что лежит там без шифрования: для личного создайте на сервере зашифрованную папку.'**
  String get cloudTrustNote;

  /// No description provided for @labelFavorites.
  ///
  /// In ru, this message translates to:
  /// **'Избранное'**
  String get labelFavorites;

  /// No description provided for @categoryPhoto.
  ///
  /// In ru, this message translates to:
  /// **'Фото'**
  String get categoryPhoto;

  /// No description provided for @categoryVideo.
  ///
  /// In ru, this message translates to:
  /// **'Видео'**
  String get categoryVideo;

  /// No description provided for @categoryAudio.
  ///
  /// In ru, this message translates to:
  /// **'Аудио'**
  String get categoryAudio;

  /// No description provided for @categoryDocuments.
  ///
  /// In ru, this message translates to:
  /// **'Документы'**
  String get categoryDocuments;

  /// No description provided for @categoryArchives.
  ///
  /// In ru, this message translates to:
  /// **'Архивы'**
  String get categoryArchives;

  /// No description provided for @categoryDownloads.
  ///
  /// In ru, this message translates to:
  /// **'Загрузки'**
  String get categoryDownloads;

  /// No description provided for @mediaAll.
  ///
  /// In ru, this message translates to:
  /// **'Все'**
  String get mediaAll;

  /// No description provided for @mediaAlbums.
  ///
  /// In ru, this message translates to:
  /// **'Альбомы'**
  String get mediaAlbums;

  /// No description provided for @securityKeyNotCreated.
  ///
  /// In ru, this message translates to:
  /// **'Ключ приложения ещё не создан'**
  String get securityKeyNotCreated;

  /// No description provided for @vaultSaveCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить копию'**
  String get vaultSaveCopy;

  /// No description provided for @commonClose.
  ///
  /// In ru, this message translates to:
  /// **'Закрыть'**
  String get commonClose;

  /// No description provided for @viewerZoom.
  ///
  /// In ru, this message translates to:
  /// **'Масштаб'**
  String get viewerZoom;

  /// No description provided for @spaceDevice.
  ///
  /// In ru, this message translates to:
  /// **'На устройстве'**
  String get spaceDevice;

  /// No description provided for @spaceApp.
  ///
  /// In ru, this message translates to:
  /// **'В приложении'**
  String get spaceApp;

  /// No description provided for @openAsTextFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось открыть «{name}» как текст'**
  String openAsTextFailed(Object name);

  /// No description provided for @openingElsewhere.
  ///
  /// In ru, this message translates to:
  /// **'Открывается в другом приложении'**
  String get openingElsewhere;

  /// No description provided for @noAppForExtension.
  ///
  /// In ru, this message translates to:
  /// **'Нет приложения для .{ext}'**
  String noAppForExtension(Object ext);

  /// No description provided for @errorCause.
  ///
  /// In ru, this message translates to:
  /// **'Техническая причина'**
  String get errorCause;

  /// No description provided for @errorStack.
  ///
  /// In ru, this message translates to:
  /// **'Стек (без личных путей)'**
  String get errorStack;

  /// No description provided for @errorCopy.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать ошибку'**
  String get errorCopy;

  /// No description provided for @errorCopied.
  ///
  /// In ru, this message translates to:
  /// **'Детали ошибки скопированы'**
  String get errorCopied;

  /// No description provided for @commonDetails.
  ///
  /// In ru, this message translates to:
  /// **'Подробнее'**
  String get commonDetails;

  /// No description provided for @recentTitle.
  ///
  /// In ru, this message translates to:
  /// **'Недавние файлы'**
  String get recentTitle;

  /// No description provided for @recentOff.
  ///
  /// In ru, this message translates to:
  /// **'История выключена'**
  String get recentOff;

  /// No description provided for @recentOffRemark.
  ///
  /// In ru, this message translates to:
  /// **'Запоминание включается в настройках Главной.'**
  String get recentOffRemark;

  /// No description provided for @recentUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'История недоступна'**
  String get recentUnavailable;

  /// No description provided for @recentReopen.
  ///
  /// In ru, this message translates to:
  /// **'Откройте список снова.'**
  String get recentReopen;

  /// No description provided for @recentEmpty.
  ///
  /// In ru, this message translates to:
  /// **'История пуста'**
  String get recentEmpty;

  /// No description provided for @recentEmptyRemark.
  ///
  /// In ru, this message translates to:
  /// **'Здесь появятся открытые файлы.'**
  String get recentEmptyRemark;

  /// No description provided for @zipReadFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать ZIP-архив.'**
  String get zipReadFailed;

  /// No description provided for @sizeBytes.
  ///
  /// In ru, this message translates to:
  /// **'{n} Б'**
  String sizeBytes(Object n);

  /// No description provided for @sizeKb.
  ///
  /// In ru, this message translates to:
  /// **'{n} КБ'**
  String sizeKb(Object n);

  /// No description provided for @sizeMb.
  ///
  /// In ru, this message translates to:
  /// **'{n} МБ'**
  String sizeMb(Object n);

  /// No description provided for @zipInMemory.
  ///
  /// In ru, this message translates to:
  /// **'Архив в памяти'**
  String get zipInMemory;

  /// No description provided for @zipSummary.
  ///
  /// In ru, this message translates to:
  /// **'ZIP · {count} файлов · только просмотр'**
  String zipSummary(Object count);

  /// No description provided for @commonFolder.
  ///
  /// In ru, this message translates to:
  /// **'Папка'**
  String get commonFolder;

  /// No description provided for @zipMemoryNote.
  ///
  /// In ru, this message translates to:
  /// **'Содержимое архива читается в памяти без записи на диск.'**
  String get zipMemoryNote;

  /// No description provided for @startJournalDamaged.
  ///
  /// In ru, this message translates to:
  /// **'Журнал операций не прошёл проверку целостности: в нём есть записи без защиты, хотя ключ устройства уже существует. Так выглядит подмена, поэтому журнал не открыт. Данные не изменены.'**
  String get startJournalDamaged;

  /// No description provided for @startKeyUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Журнал операций защищён ключом устройства, а ключ сейчас недоступен (связка ключей закрыта или ключ удалён). Данные не изменены.'**
  String get startKeyUnavailable;

  /// No description provided for @startCoreMissing.
  ///
  /// In ru, this message translates to:
  /// **'В этой сборке не найдено ядро Paranoic. Переустановите приложение из доверенного источника.'**
  String get startCoreMissing;

  /// No description provided for @startCoreFailed.
  ///
  /// In ru, this message translates to:
  /// **'Ядро не смогло открыть данные приложения. Данные не изменены.'**
  String get startCoreFailed;

  /// No description provided for @startTitle.
  ///
  /// In ru, this message translates to:
  /// **'Paranoic не открыл свои данные'**
  String get startTitle;

  /// No description provided for @startCode.
  ///
  /// In ru, this message translates to:
  /// **'Код: {code}'**
  String startCode(Object code);

  /// No description provided for @jobNewFolder.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка'**
  String get jobNewFolder;

  /// No description provided for @jobNewFile.
  ///
  /// In ru, this message translates to:
  /// **'Новый файл'**
  String get jobNewFile;

  /// No description provided for @jobCopy.
  ///
  /// In ru, this message translates to:
  /// **'Копирование'**
  String get jobCopy;

  /// No description provided for @jobMove.
  ///
  /// In ru, this message translates to:
  /// **'Перемещение'**
  String get jobMove;

  /// No description provided for @jobDelete.
  ///
  /// In ru, this message translates to:
  /// **'Удаление'**
  String get jobDelete;

  /// No description provided for @jobRename.
  ///
  /// In ru, this message translates to:
  /// **'Переименование'**
  String get jobRename;

  /// No description provided for @jobRecovery.
  ///
  /// In ru, this message translates to:
  /// **'Восстановление'**
  String get jobRecovery;

  /// No description provided for @jobSave.
  ///
  /// In ru, this message translates to:
  /// **'Сохранение'**
  String get jobSave;

  /// No description provided for @jobFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не выполнено'**
  String get jobFailed;

  /// No description provided for @jobCancelled.
  ///
  /// In ru, this message translates to:
  /// **'Отменено'**
  String get jobCancelled;

  /// No description provided for @jobAttention.
  ///
  /// In ru, this message translates to:
  /// **'Требует внимания'**
  String get jobAttention;

  /// No description provided for @appFolderUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Папка приложения недоступна'**
  String get appFolderUnavailable;

  /// No description provided for @documentsSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'PDF, Office, книги и текст'**
  String get documentsSubtitle;

  /// No description provided for @notesNew.
  ///
  /// In ru, this message translates to:
  /// **'Новая заметка'**
  String get notesNew;

  /// No description provided for @textNew.
  ///
  /// In ru, this message translates to:
  /// **'Новый текст'**
  String get textNew;

  /// No description provided for @documentsUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Документы недоступны'**
  String get documentsUnavailable;

  /// No description provided for @commonRefreshList.
  ///
  /// In ru, this message translates to:
  /// **'Обновите список.'**
  String get commonRefreshList;

  /// No description provided for @documentsPartial.
  ///
  /// In ru, this message translates to:
  /// **'Показана часть документов.'**
  String get documentsPartial;

  /// No description provided for @documentsNotFound.
  ///
  /// In ru, this message translates to:
  /// **'Документы не найдены'**
  String get documentsNotFound;

  /// No description provided for @documentsNoteRemark.
  ///
  /// In ru, this message translates to:
  /// **'Создайте заметку — она останется внутри приложения.'**
  String get documentsNoteRemark;

  /// No description provided for @documentsFromPlaces.
  ///
  /// In ru, this message translates to:
  /// **'Файлы из подключённых мест появятся здесь.'**
  String get documentsFromPlaces;

  /// No description provided for @placeAppFolder.
  ///
  /// In ru, this message translates to:
  /// **'Папка приложения'**
  String get placeAppFolder;

  /// No description provided for @placeInternal.
  ///
  /// In ru, this message translates to:
  /// **'Внутренняя память'**
  String get placeInternal;

  /// No description provided for @placeInternalShort.
  ///
  /// In ru, this message translates to:
  /// **'Память'**
  String get placeInternalShort;

  /// No description provided for @placeRemovable.
  ///
  /// In ru, this message translates to:
  /// **'Съёмный носитель'**
  String get placeRemovable;

  /// No description provided for @placeDrive.
  ///
  /// In ru, this message translates to:
  /// **'Накопитель'**
  String get placeDrive;

  /// No description provided for @placeReadOnly.
  ///
  /// In ru, this message translates to:
  /// **'только чтение'**
  String get placeReadOnly;

  /// No description provided for @fileOpenPreview.
  ///
  /// In ru, this message translates to:
  /// **'Открыть / предпросмотр'**
  String get fileOpenPreview;

  /// No description provided for @fileOpen.
  ///
  /// In ru, this message translates to:
  /// **'Открыть'**
  String get fileOpen;

  /// No description provided for @fileOpenWith.
  ///
  /// In ru, this message translates to:
  /// **'Открыть с помощью'**
  String get fileOpenWith;

  /// No description provided for @fileProperties.
  ///
  /// In ru, this message translates to:
  /// **'Свойства'**
  String get fileProperties;

  /// No description provided for @fileSelect.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать'**
  String get fileSelect;

  /// No description provided for @fileCopy.
  ///
  /// In ru, this message translates to:
  /// **'Копировать'**
  String get fileCopy;

  /// No description provided for @fileMove.
  ///
  /// In ru, this message translates to:
  /// **'Переместить'**
  String get fileMove;

  /// No description provided for @fileRename.
  ///
  /// In ru, this message translates to:
  /// **'Переименовать'**
  String get fileRename;

  /// No description provided for @fileToArchive.
  ///
  /// In ru, this message translates to:
  /// **'В архив'**
  String get fileToArchive;

  /// No description provided for @fileShare.
  ///
  /// In ru, this message translates to:
  /// **'Поделиться'**
  String get fileShare;

  /// No description provided for @fileTransfer.
  ///
  /// In ru, this message translates to:
  /// **'Передача'**
  String get fileTransfer;

  /// No description provided for @fileLabels.
  ///
  /// In ru, this message translates to:
  /// **'Метки файла'**
  String get fileLabels;

  /// No description provided for @fileMore.
  ///
  /// In ru, this message translates to:
  /// **'Ещё'**
  String get fileMore;

  /// No description provided for @filesItemsCount.
  ///
  /// In ru, this message translates to:
  /// **'{count} объектов'**
  String filesItemsCount(Object count);

  /// No description provided for @filesCopyItem.
  ///
  /// In ru, this message translates to:
  /// **'Копировать {what}'**
  String filesCopyItem(Object what);

  /// No description provided for @filesMoveItem.
  ///
  /// In ru, this message translates to:
  /// **'Переместить {what}'**
  String filesMoveItem(Object what);

  /// No description provided for @filesDestination.
  ///
  /// In ru, this message translates to:
  /// **'Куда'**
  String get filesDestination;

  /// No description provided for @filesReadOnlyPlace.
  ///
  /// In ru, this message translates to:
  /// **'В это место записывать нельзя'**
  String get filesReadOnlyPlace;

  /// No description provided for @filesCopyHere.
  ///
  /// In ru, this message translates to:
  /// **'Копировать сюда'**
  String get filesCopyHere;

  /// No description provided for @filesMoveHere.
  ///
  /// In ru, this message translates to:
  /// **'Переместить сюда'**
  String get filesMoveHere;

  /// No description provided for @commonOperationFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось выполнить операцию'**
  String get commonOperationFailed;

  /// No description provided for @filesInvalidOrExistingName.
  ///
  /// In ru, this message translates to:
  /// **'Такое имя уже есть или оно недопустимо'**
  String get filesInvalidOrExistingName;

  /// No description provided for @filesNoAppForFile.
  ///
  /// In ru, this message translates to:
  /// **'Нет приложения для этого файла'**
  String get filesNoAppForFile;

  /// No description provided for @filesDeletedItem.
  ///
  /// In ru, this message translates to:
  /// **'Удалено: {what}'**
  String filesDeletedItem(Object what);

  /// No description provided for @filesDeleteIncomplete.
  ///
  /// In ru, this message translates to:
  /// **'Удаление не завершено'**
  String get filesDeleteIncomplete;

  /// No description provided for @labelArchive.
  ///
  /// In ru, this message translates to:
  /// **'Архив'**
  String get labelArchive;

  /// No description provided for @commonCreate.
  ///
  /// In ru, this message translates to:
  /// **'Создать'**
  String get commonCreate;

  /// No description provided for @filesCreateFolder.
  ///
  /// In ru, this message translates to:
  /// **'Папку'**
  String get filesCreateFolder;

  /// No description provided for @filesScanDocument.
  ///
  /// In ru, this message translates to:
  /// **'Скан документа'**
  String get filesScanDocument;

  /// No description provided for @filesEncryptedVault.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка'**
  String get filesEncryptedVault;

  /// No description provided for @filesCreateFolderFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось создать папку'**
  String get filesCreateFolderFailed;

  /// No description provided for @filesSortTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сортировка'**
  String get filesSortTitle;

  /// No description provided for @filesSortSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняется в Настройки → Файлы'**
  String get filesSortSubtitle;

  /// No description provided for @filesSortByName.
  ///
  /// In ru, this message translates to:
  /// **'По имени'**
  String get filesSortByName;

  /// No description provided for @filesSortByDate.
  ///
  /// In ru, this message translates to:
  /// **'По дате'**
  String get filesSortByDate;

  /// No description provided for @filesSortBySize.
  ///
  /// In ru, this message translates to:
  /// **'По размеру'**
  String get filesSortBySize;

  /// No description provided for @filesSortByType.
  ///
  /// In ru, this message translates to:
  /// **'По типу'**
  String get filesSortByType;

  /// No description provided for @filesCopyQuoted.
  ///
  /// In ru, this message translates to:
  /// **'Копировать «{name}»'**
  String filesCopyQuoted(Object name);

  /// No description provided for @filesMoveQuoted.
  ///
  /// In ru, this message translates to:
  /// **'Переместить «{name}»'**
  String filesMoveQuoted(Object name);

  /// No description provided for @filesCopyFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось скопировать файл'**
  String get filesCopyFailed;

  /// No description provided for @filesMoveFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось переместить файл'**
  String get filesMoveFailed;

  /// No description provided for @filesRenamed.
  ///
  /// In ru, this message translates to:
  /// **'Переименовано: {name}'**
  String filesRenamed(Object name);

  /// No description provided for @filesAddedToFavorites.
  ///
  /// In ru, this message translates to:
  /// **'Добавлено в Избранное'**
  String get filesAddedToFavorites;

  /// No description provided for @filesRemovedFromFavorites.
  ///
  /// In ru, this message translates to:
  /// **'Убрано из Избранного'**
  String get filesRemovedFromFavorites;

  /// No description provided for @filesFavoritesUpdateFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось обновить Избранное'**
  String get filesFavoritesUpdateFailed;

  /// No description provided for @filesDeletedQuoted.
  ///
  /// In ru, this message translates to:
  /// **'Удалено: «{name}»'**
  String filesDeletedQuoted(Object name);

  /// No description provided for @filesShowLocation.
  ///
  /// In ru, this message translates to:
  /// **'Показать расположение'**
  String get filesShowLocation;

  /// No description provided for @filesRemoveFromFavorites.
  ///
  /// In ru, this message translates to:
  /// **'Убрать из Избранного'**
  String get filesRemoveFromFavorites;

  /// No description provided for @filesAddToFavorites.
  ///
  /// In ru, this message translates to:
  /// **'В Избранное'**
  String get filesAddToFavorites;

  /// No description provided for @filesKindImage.
  ///
  /// In ru, this message translates to:
  /// **'Изображение'**
  String get filesKindImage;

  /// No description provided for @filesContentTypeUnknown.
  ///
  /// In ru, this message translates to:
  /// **'Не определён по содержимому'**
  String get filesContentTypeUnknown;

  /// No description provided for @commonReadFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать'**
  String get commonReadFailed;

  /// No description provided for @filesPropWhere.
  ///
  /// In ru, this message translates to:
  /// **'Где'**
  String get filesPropWhere;

  /// No description provided for @filesPropSize.
  ///
  /// In ru, this message translates to:
  /// **'Размер'**
  String get filesPropSize;

  /// No description provided for @filesPropModified.
  ///
  /// In ru, this message translates to:
  /// **'Изменён'**
  String get filesPropModified;

  /// No description provided for @filesPropContentType.
  ///
  /// In ru, this message translates to:
  /// **'Тип по содержимому'**
  String get filesPropContentType;

  /// No description provided for @commonChecking.
  ///
  /// In ru, this message translates to:
  /// **'Проверяется…'**
  String get commonChecking;

  /// No description provided for @filesComputeHash.
  ///
  /// In ru, this message translates to:
  /// **'Посчитать'**
  String get filesComputeHash;

  /// No description provided for @filesComputing.
  ///
  /// In ru, this message translates to:
  /// **'Считается…'**
  String get filesComputing;

  /// No description provided for @commonBack.
  ///
  /// In ru, this message translates to:
  /// **'Назад'**
  String get commonBack;

  /// No description provided for @filesPlaceRoot.
  ///
  /// In ru, this message translates to:
  /// **'Корень места'**
  String get filesPlaceRoot;

  /// No description provided for @filesHere.
  ///
  /// In ru, this message translates to:
  /// **'Сюда'**
  String get filesHere;

  /// No description provided for @pickerChooseFolder.
  ///
  /// In ru, this message translates to:
  /// **'Выберите папку'**
  String get pickerChooseFolder;

  /// No description provided for @pickerSelectThisFolder.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать эту папку'**
  String get pickerSelectThisFolder;

  /// No description provided for @pickerChooseFiles.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файлы'**
  String get pickerChooseFiles;

  /// No description provided for @commonAdd.
  ///
  /// In ru, this message translates to:
  /// **'Добавить'**
  String get commonAdd;

  /// No description provided for @pickerFileTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Больше {limit}: такой файл сюда не поместится'**
  String pickerFileTooLarge(Object limit);

  /// No description provided for @pickerReadFolderFailed.
  ///
  /// In ru, this message translates to:
  /// **'Папку не удалось прочитать'**
  String get pickerReadFolderFailed;

  /// No description provided for @commonNothingFound.
  ///
  /// In ru, this message translates to:
  /// **'Ничего не найдено'**
  String get commonNothingFound;

  /// No description provided for @commonFolderEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Папка пуста'**
  String get commonFolderEmpty;

  /// No description provided for @pickerNoSubfolders.
  ///
  /// In ru, this message translates to:
  /// **'Вложенных папок нет'**
  String get pickerNoSubfolders;

  /// No description provided for @pickerUp.
  ///
  /// In ru, this message translates to:
  /// **'Выше'**
  String get pickerUp;

  /// No description provided for @pickerSearchFileIn.
  ///
  /// In ru, this message translates to:
  /// **'Найти файл в «{title}»'**
  String pickerSearchFileIn(Object title);

  /// No description provided for @pickerSearchFolderIn.
  ///
  /// In ru, this message translates to:
  /// **'Найти папку в «{title}»'**
  String pickerSearchFolderIn(Object title);

  /// No description provided for @filesUnpinTabFirst.
  ///
  /// In ru, this message translates to:
  /// **'Сначала открепите вкладку'**
  String get filesUnpinTabFirst;

  /// No description provided for @filesTabPinned.
  ///
  /// In ru, this message translates to:
  /// **'Вкладка закреплена'**
  String get filesTabPinned;

  /// No description provided for @filesTabUnpinned.
  ///
  /// In ru, this message translates to:
  /// **'Вкладка откреплена'**
  String get filesTabUnpinned;

  /// No description provided for @filesAllDocuments.
  ///
  /// In ru, this message translates to:
  /// **'Все документы'**
  String get filesAllDocuments;

  /// No description provided for @filesDownloadsSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Полученные файлы'**
  String get filesDownloadsSubtitle;

  /// No description provided for @commonObjectsCount.
  ///
  /// In ru, this message translates to:
  /// **'Объектов: {count}'**
  String commonObjectsCount(Object count);

  /// No description provided for @toolScannerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сканер'**
  String get toolScannerTitle;

  /// No description provided for @toolScannerSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Фото и сканы в PDF'**
  String get toolScannerSubtitle;

  /// No description provided for @toolTransferTitle.
  ///
  /// In ru, this message translates to:
  /// **'Передача по QR'**
  String get toolTransferTitle;

  /// No description provided for @toolTransferSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Локально без облака'**
  String get toolTransferSubtitle;

  /// No description provided for @filesSearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Искать файлы и папки'**
  String get filesSearchHint;

  /// No description provided for @filesPlacesSection.
  ///
  /// In ru, this message translates to:
  /// **'МЕСТА ХРАНЕНИЯ'**
  String get filesPlacesSection;

  /// No description provided for @filesUsedSpace.
  ///
  /// In ru, this message translates to:
  /// **'Занято {value}'**
  String filesUsedSpace(Object value);

  /// No description provided for @filesDeviceFolders.
  ///
  /// In ru, this message translates to:
  /// **'Папки устройства'**
  String get filesDeviceFolders;

  /// No description provided for @filesConnectFolder.
  ///
  /// In ru, this message translates to:
  /// **'Подключить папку'**
  String get filesConnectFolder;

  /// No description provided for @filesConnectFolderSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Папка на устройстве или SD'**
  String get filesConnectFolderSubtitle;

  /// No description provided for @filesCloudSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'WebDAV · Nextcloud · только доверенные'**
  String get filesCloudSubtitle;

  /// No description provided for @filesToolsSection.
  ///
  /// In ru, this message translates to:
  /// **'РАБОТА С ФАЙЛАМИ'**
  String get filesToolsSection;

  /// No description provided for @vaultFolderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка'**
  String get vaultFolderTitle;

  /// No description provided for @filesPlacesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Места'**
  String get filesPlacesTitle;

  /// No description provided for @filesFilterInFolder.
  ///
  /// In ru, this message translates to:
  /// **'Фильтр в папке…'**
  String get filesFilterInFolder;

  /// No description provided for @filesSearchEverywhere.
  ///
  /// In ru, this message translates to:
  /// **'Везде'**
  String get filesSearchEverywhere;

  /// No description provided for @filesPlaceTitle.
  ///
  /// In ru, this message translates to:
  /// **'Место'**
  String get filesPlaceTitle;

  /// No description provided for @filesFolderOnDevice.
  ///
  /// In ru, this message translates to:
  /// **'Папка на устройстве'**
  String get filesFolderOnDevice;

  /// No description provided for @filesNotConnected.
  ///
  /// In ru, this message translates to:
  /// **'Не подключены'**
  String get filesNotConnected;

  /// No description provided for @filesTrashTitle.
  ///
  /// In ru, this message translates to:
  /// **'Корзина'**
  String get filesTrashTitle;

  /// No description provided for @filesCannotConnectFolder.
  ///
  /// In ru, this message translates to:
  /// **'Эту папку подключить нельзя'**
  String get filesCannotConnectFolder;

  /// No description provided for @filesConnectedPlace.
  ///
  /// In ru, this message translates to:
  /// **'Подключено: {title}'**
  String filesConnectedPlace(Object title);

  /// No description provided for @filesSelectedCount.
  ///
  /// In ru, this message translates to:
  /// **'Выбрано {count}'**
  String filesSelectedCount(Object count);

  /// No description provided for @commonEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Пусто'**
  String get commonEmpty;

  /// No description provided for @filesDualPane.
  ///
  /// In ru, this message translates to:
  /// **'Две панели'**
  String get filesDualPane;

  /// No description provided for @commonSelectedColon.
  ///
  /// In ru, this message translates to:
  /// **'Выбрано: {count}'**
  String commonSelectedColon(Object count);

  /// No description provided for @filesSecondPane.
  ///
  /// In ru, this message translates to:
  /// **'Вторая панель'**
  String get filesSecondPane;

  /// No description provided for @filesSecondPaneSwitch.
  ///
  /// In ru, this message translates to:
  /// **'Вторая панель · сменить место'**
  String get filesSecondPaneSwitch;

  /// No description provided for @filesMoveShort.
  ///
  /// In ru, this message translates to:
  /// **'Перенести'**
  String get filesMoveShort;

  /// No description provided for @filesSelectInLeftPane.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файлы в левой панели'**
  String get filesSelectInLeftPane;

  /// No description provided for @filesSelectedLeft.
  ///
  /// In ru, this message translates to:
  /// **'Выбрано слева: {count}'**
  String filesSelectedLeft(Object count);

  /// No description provided for @filesStoragesHeader.
  ///
  /// In ru, this message translates to:
  /// **'Места'**
  String get filesStoragesHeader;

  /// No description provided for @filesQuickAccessHeader.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый доступ'**
  String get filesQuickAccessHeader;

  /// No description provided for @filesBookmarks.
  ///
  /// In ru, this message translates to:
  /// **'Закладки'**
  String get filesBookmarks;

  /// No description provided for @filesRecentShort.
  ///
  /// In ru, this message translates to:
  /// **'Недавние'**
  String get filesRecentShort;

  /// No description provided for @monthJan.
  ///
  /// In ru, this message translates to:
  /// **'янв.'**
  String get monthJan;

  /// No description provided for @monthFeb.
  ///
  /// In ru, this message translates to:
  /// **'февр.'**
  String get monthFeb;

  /// No description provided for @monthMar.
  ///
  /// In ru, this message translates to:
  /// **'марта'**
  String get monthMar;

  /// No description provided for @monthApr.
  ///
  /// In ru, this message translates to:
  /// **'апр.'**
  String get monthApr;

  /// No description provided for @monthMay.
  ///
  /// In ru, this message translates to:
  /// **'мая'**
  String get monthMay;

  /// No description provided for @monthJun.
  ///
  /// In ru, this message translates to:
  /// **'июня'**
  String get monthJun;

  /// No description provided for @monthJul.
  ///
  /// In ru, this message translates to:
  /// **'июля'**
  String get monthJul;

  /// No description provided for @monthAug.
  ///
  /// In ru, this message translates to:
  /// **'авг.'**
  String get monthAug;

  /// No description provided for @monthSep.
  ///
  /// In ru, this message translates to:
  /// **'сент.'**
  String get monthSep;

  /// No description provided for @monthOct.
  ///
  /// In ru, this message translates to:
  /// **'окт.'**
  String get monthOct;

  /// No description provided for @monthNov.
  ///
  /// In ru, this message translates to:
  /// **'нояб.'**
  String get monthNov;

  /// No description provided for @monthDec.
  ///
  /// In ru, this message translates to:
  /// **'дек.'**
  String get monthDec;

  /// No description provided for @filesPropType.
  ///
  /// In ru, this message translates to:
  /// **'Тип'**
  String get filesPropType;

  /// No description provided for @filesPropLocation.
  ///
  /// In ru, this message translates to:
  /// **'Расположение'**
  String get filesPropLocation;

  /// No description provided for @usageApps.
  ///
  /// In ru, this message translates to:
  /// **'Приложения'**
  String get usageApps;

  /// No description provided for @usageSystem.
  ///
  /// In ru, this message translates to:
  /// **'Система'**
  String get usageSystem;

  /// No description provided for @usageOtherFiles.
  ///
  /// In ru, this message translates to:
  /// **'Другие файлы'**
  String get usageOtherFiles;

  /// No description provided for @fileCopyNameWithExt.
  ///
  /// In ru, this message translates to:
  /// **'{stem} (копия){ext}'**
  String fileCopyNameWithExt(Object stem, Object ext);

  /// No description provided for @fileCopyName.
  ///
  /// In ru, this message translates to:
  /// **'{name} (копия)'**
  String fileCopyName(Object name);

  /// No description provided for @folderWithDate.
  ///
  /// In ru, this message translates to:
  /// **'Папка{date}'**
  String folderWithDate(Object date);

  /// No description provided for @unitB.
  ///
  /// In ru, this message translates to:
  /// **'Б'**
  String get unitB;

  /// No description provided for @unitKb.
  ///
  /// In ru, this message translates to:
  /// **'КБ'**
  String get unitKb;

  /// No description provided for @unitMb.
  ///
  /// In ru, this message translates to:
  /// **'МБ'**
  String get unitMb;

  /// No description provided for @unitGb.
  ///
  /// In ru, this message translates to:
  /// **'ГБ'**
  String get unitGb;

  /// No description provided for @unitTb.
  ///
  /// In ru, this message translates to:
  /// **'ТБ'**
  String get unitTb;

  /// No description provided for @homeRecentCleared.
  ///
  /// In ru, this message translates to:
  /// **'История недавних очищена'**
  String get homeRecentCleared;

  /// No description provided for @homeRecentClearFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось очистить историю'**
  String get homeRecentClearFailed;

  /// No description provided for @storageStatusCritical.
  ///
  /// In ru, this message translates to:
  /// **'Критично'**
  String get storageStatusCritical;

  /// No description provided for @storageStatusLow.
  ///
  /// In ru, this message translates to:
  /// **'Мало места'**
  String get storageStatusLow;

  /// No description provided for @storageStatusOk.
  ///
  /// In ru, this message translates to:
  /// **'В норме'**
  String get storageStatusOk;

  /// No description provided for @homeDeviceStorage.
  ///
  /// In ru, this message translates to:
  /// **'Память устройства'**
  String get homeDeviceStorage;

  /// No description provided for @homeCalculating.
  ///
  /// In ru, this message translates to:
  /// **'Считаем…'**
  String get homeCalculating;

  /// No description provided for @homeStorageUsedOfTotal.
  ///
  /// In ru, this message translates to:
  /// **'{used} из {total} ГБ'**
  String homeStorageUsedOfTotal(Object used, Object total);

  /// No description provided for @homeSliceGb.
  ///
  /// In ru, this message translates to:
  /// **'{title} {gb} ГБ'**
  String homeSliceGb(Object title, Object gb);

  /// No description provided for @homeTasksTitle.
  ///
  /// In ru, this message translates to:
  /// **'Задачи'**
  String get homeTasksTitle;

  /// No description provided for @homeTasksIdle.
  ///
  /// In ru, this message translates to:
  /// **'Нет активных задач'**
  String get homeTasksIdle;

  /// No description provided for @homeTimeRecently.
  ///
  /// In ru, this message translates to:
  /// **'Недавно'**
  String get homeTimeRecently;

  /// No description provided for @homeTimeToday.
  ///
  /// In ru, this message translates to:
  /// **'Сегодня · {hh}:{mm}'**
  String homeTimeToday(Object hh, Object mm);

  /// No description provided for @homeTimeYesterday.
  ///
  /// In ru, this message translates to:
  /// **'Вчера · {hh}:{mm}'**
  String homeTimeYesterday(Object hh, Object mm);

  /// No description provided for @homeRecentTitle.
  ///
  /// In ru, this message translates to:
  /// **'Недавнее'**
  String get homeRecentTitle;

  /// No description provided for @homeRecentDisabled.
  ///
  /// In ru, this message translates to:
  /// **'История недавних выключена в настройках.'**
  String get homeRecentDisabled;

  /// No description provided for @homeRecentEmptyNote.
  ///
  /// In ru, this message translates to:
  /// **'Открытые файлы появятся здесь. Содержимое зашифрованных папок не запоминается.'**
  String get homeRecentEmptyNote;

  /// No description provided for @homeRecentHiddenNote.
  ///
  /// In ru, this message translates to:
  /// **'Отключи скрытие имён для просмотра'**
  String get homeRecentHiddenNote;

  /// No description provided for @homeAllHistory.
  ///
  /// In ru, this message translates to:
  /// **'Вся история →'**
  String get homeAllHistory;

  /// No description provided for @workspaceDocsSub.
  ///
  /// In ru, this message translates to:
  /// **'PDF, Office, текст'**
  String get workspaceDocsSub;

  /// No description provided for @toolCleanupTitle.
  ///
  /// In ru, this message translates to:
  /// **'Очистка'**
  String get toolCleanupTitle;

  /// No description provided for @workspaceCleanupSub.
  ///
  /// In ru, this message translates to:
  /// **'Дубликаты и размеры'**
  String get workspaceCleanupSub;

  /// No description provided for @workspaceTrashSub.
  ///
  /// In ru, this message translates to:
  /// **'Удалённые файлы'**
  String get workspaceTrashSub;

  /// No description provided for @commonSearch.
  ///
  /// In ru, this message translates to:
  /// **'Поиск'**
  String get commonSearch;

  /// No description provided for @workspaceSearchSub.
  ///
  /// In ru, this message translates to:
  /// **'По всем местам'**
  String get workspaceSearchSub;

  /// No description provided for @workspaceRecentSub.
  ///
  /// In ru, this message translates to:
  /// **'Вся история'**
  String get workspaceRecentSub;

  /// No description provided for @sizeGb.
  ///
  /// In ru, this message translates to:
  /// **'{n} ГБ'**
  String sizeGb(Object n);

  /// No description provided for @workspaceAlreadyPinned.
  ///
  /// In ru, this message translates to:
  /// **'«{title}» уже в избранном'**
  String workspaceAlreadyPinned(Object title);

  /// No description provided for @workspacePinnedValue.
  ///
  /// In ru, this message translates to:
  /// **'Закреплено: {value}'**
  String workspacePinnedValue(Object value);

  /// No description provided for @workspacePinTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить в избранное'**
  String get workspacePinTitle;

  /// No description provided for @workspacePinSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Папка, место или инструмент'**
  String get workspacePinSubtitle;

  /// No description provided for @workspacePinDeviceFolder.
  ///
  /// In ru, this message translates to:
  /// **'Папка'**
  String get workspacePinDeviceFolder;

  /// No description provided for @workspacePinDeviceFolderSub.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать на телефоне или накопителе'**
  String get workspacePinDeviceFolderSub;

  /// No description provided for @workspacePlacesSection.
  ///
  /// In ru, this message translates to:
  /// **'МЕСТА'**
  String get workspacePlacesSection;

  /// No description provided for @commonFolders.
  ///
  /// In ru, this message translates to:
  /// **'Папки'**
  String get commonFolders;

  /// No description provided for @workspaceToolsSection.
  ///
  /// In ru, this message translates to:
  /// **'ИНСТРУМЕНТЫ'**
  String get workspaceToolsSection;

  /// No description provided for @workspacePinFolderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить папку'**
  String get workspacePinFolderTitle;

  /// No description provided for @workspacePinAction.
  ///
  /// In ru, this message translates to:
  /// **'Добавить'**
  String get workspacePinAction;

  /// No description provided for @commonRoot.
  ///
  /// In ru, this message translates to:
  /// **'Корень'**
  String get commonRoot;

  /// No description provided for @workspaceReorder.
  ///
  /// In ru, this message translates to:
  /// **'Порядок'**
  String get workspaceReorder;

  /// No description provided for @workspaceEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Здесь пока пусто'**
  String get workspaceEmptyTitle;

  /// No description provided for @workspaceEmptyBody.
  ///
  /// In ru, this message translates to:
  /// **'Отметьте файл или папку звёздочкой в меню «⋮» или добавьте место и инструмент отсюда.'**
  String get workspaceEmptyBody;

  /// No description provided for @workspaceAddPin.
  ///
  /// In ru, this message translates to:
  /// **'Добавить'**
  String get workspaceAddPin;

  /// No description provided for @workspaceFavoriteFilesSection.
  ///
  /// In ru, this message translates to:
  /// **'ПАПКИ И ФАЙЛЫ'**
  String get workspaceFavoriteFilesSection;

  /// No description provided for @workspaceSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Места, инструменты, папки и файлы'**
  String get workspaceSubtitle;

  /// No description provided for @galleryNoDate.
  ///
  /// In ru, this message translates to:
  /// **'Без даты'**
  String get galleryNoDate;

  /// No description provided for @commonToday.
  ///
  /// In ru, this message translates to:
  /// **'Сегодня'**
  String get commonToday;

  /// No description provided for @commonYesterday.
  ///
  /// In ru, this message translates to:
  /// **'Вчера'**
  String get commonYesterday;

  /// No description provided for @monthJanFull.
  ///
  /// In ru, this message translates to:
  /// **'января'**
  String get monthJanFull;

  /// No description provided for @monthFebFull.
  ///
  /// In ru, this message translates to:
  /// **'февраля'**
  String get monthFebFull;

  /// No description provided for @monthMarFull.
  ///
  /// In ru, this message translates to:
  /// **'марта'**
  String get monthMarFull;

  /// No description provided for @monthAprFull.
  ///
  /// In ru, this message translates to:
  /// **'апреля'**
  String get monthAprFull;

  /// No description provided for @monthMayFull.
  ///
  /// In ru, this message translates to:
  /// **'мая'**
  String get monthMayFull;

  /// No description provided for @monthJunFull.
  ///
  /// In ru, this message translates to:
  /// **'июня'**
  String get monthJunFull;

  /// No description provided for @monthJulFull.
  ///
  /// In ru, this message translates to:
  /// **'июля'**
  String get monthJulFull;

  /// No description provided for @monthAugFull.
  ///
  /// In ru, this message translates to:
  /// **'августа'**
  String get monthAugFull;

  /// No description provided for @monthSepFull.
  ///
  /// In ru, this message translates to:
  /// **'сентября'**
  String get monthSepFull;

  /// No description provided for @monthOctFull.
  ///
  /// In ru, this message translates to:
  /// **'октября'**
  String get monthOctFull;

  /// No description provided for @monthNovFull.
  ///
  /// In ru, this message translates to:
  /// **'ноября'**
  String get monthNovFull;

  /// No description provided for @monthDecFull.
  ///
  /// In ru, this message translates to:
  /// **'декабря'**
  String get monthDecFull;

  /// No description provided for @gallerySortLargest.
  ///
  /// In ru, this message translates to:
  /// **'Сначала крупные'**
  String get gallerySortLargest;

  /// No description provided for @galleryAllShots.
  ///
  /// In ru, this message translates to:
  /// **'Все снимки'**
  String get galleryAllShots;

  /// No description provided for @galleryPreviewUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Встроенный просмотр {ext} пока недоступен.'**
  String galleryPreviewUnavailable(Object ext);

  /// No description provided for @commonOpenInOtherApp.
  ///
  /// In ru, this message translates to:
  /// **'Открыть в другом приложении'**
  String get commonOpenInOtherApp;

  /// No description provided for @galleryOpenOtherFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось передать файл другому приложению'**
  String get galleryOpenOtherFailed;

  /// No description provided for @galleryImportTitle.
  ///
  /// In ru, this message translates to:
  /// **'Импорт в Медиа'**
  String get galleryImportTitle;

  /// No description provided for @galleryImportDest.
  ///
  /// In ru, this message translates to:
  /// **'Куда скопировать'**
  String get galleryImportDest;

  /// No description provided for @galleryImportHere.
  ///
  /// In ru, this message translates to:
  /// **'Импортировать сюда'**
  String get galleryImportHere;

  /// No description provided for @galleryImportFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось импортировать файлы'**
  String get galleryImportFailed;

  /// No description provided for @galleryImportedPartial.
  ///
  /// In ru, this message translates to:
  /// **'Импортировано {ok} из {total}'**
  String galleryImportedPartial(Object ok, Object total);

  /// No description provided for @galleryImportedCount.
  ///
  /// In ru, this message translates to:
  /// **'Импортировано: {count}'**
  String galleryImportedCount(Object count);

  /// No description provided for @galleryMoveCount.
  ///
  /// In ru, this message translates to:
  /// **'Переместить ({count})'**
  String galleryMoveCount(Object count);

  /// No description provided for @galleryCopyCount.
  ///
  /// In ru, this message translates to:
  /// **'Копировать ({count})'**
  String galleryCopyCount(Object count);

  /// No description provided for @galleryMoveStart.
  ///
  /// In ru, this message translates to:
  /// **'Перемещение: 0 из {total}…'**
  String galleryMoveStart(Object total);

  /// No description provided for @galleryCopyStart.
  ///
  /// In ru, this message translates to:
  /// **'Копирование: 0 из {total}…'**
  String galleryCopyStart(Object total);

  /// No description provided for @galleryMoveProgress.
  ///
  /// In ru, this message translates to:
  /// **'Перемещение: {done} из {total}…'**
  String galleryMoveProgress(Object done, Object total);

  /// No description provided for @galleryCopyProgress.
  ///
  /// In ru, this message translates to:
  /// **'Копирование: {done} из {total}…'**
  String galleryCopyProgress(Object done, Object total);

  /// No description provided for @galleryMovedPartial.
  ///
  /// In ru, this message translates to:
  /// **'Перемещено {ok} из {total}'**
  String galleryMovedPartial(Object ok, Object total);

  /// No description provided for @galleryCopiedPartial.
  ///
  /// In ru, this message translates to:
  /// **'Скопировано {ok} из {total}'**
  String galleryCopiedPartial(Object ok, Object total);

  /// No description provided for @galleryMovedCount.
  ///
  /// In ru, this message translates to:
  /// **'Перемещено: {count}'**
  String galleryMovedCount(Object count);

  /// No description provided for @galleryCopiedCount.
  ///
  /// In ru, this message translates to:
  /// **'Скопировано: {count}'**
  String galleryCopiedCount(Object count);

  /// No description provided for @gallerySelectMediaForClean.
  ///
  /// In ru, this message translates to:
  /// **'Выберите фото или видео для очистки метаданных'**
  String get gallerySelectMediaForClean;

  /// No description provided for @galleryCleanAndroidOnly.
  ///
  /// In ru, this message translates to:
  /// **'Очистка метаданных пока доступна на Android'**
  String get galleryCleanAndroidOnly;

  /// No description provided for @galleryCleanStart.
  ///
  /// In ru, this message translates to:
  /// **'Чистые копии: 0 из {total}…'**
  String galleryCleanStart(Object total);

  /// No description provided for @galleryCleanCreating.
  ///
  /// In ru, this message translates to:
  /// **'Создаём чистые копии ({count})…'**
  String galleryCleanCreating(Object count);

  /// No description provided for @galleryCleanProgress.
  ///
  /// In ru, this message translates to:
  /// **'Чистые копии: {done} из {total}…'**
  String galleryCleanProgress(Object done, Object total);

  /// No description provided for @galleryCleanPartial.
  ///
  /// In ru, this message translates to:
  /// **'Чистые копии: {ok} из {total}'**
  String galleryCleanPartial(Object ok, Object total);

  /// No description provided for @galleryCleanDone.
  ///
  /// In ru, this message translates to:
  /// **'Чистые копии готовы: {count} · оригиналы не изменены'**
  String galleryCleanDone(Object count);

  /// No description provided for @gallerySortAndSettings.
  ///
  /// In ru, this message translates to:
  /// **'Сортировка и настройки'**
  String get gallerySortAndSettings;

  /// No description provided for @galleryMediaSection.
  ///
  /// In ru, this message translates to:
  /// **'Раздел «Медиа»'**
  String get galleryMediaSection;

  /// No description provided for @gallerySortNewest.
  ///
  /// In ru, this message translates to:
  /// **'Новые'**
  String get gallerySortNewest;

  /// No description provided for @gallerySortOldest.
  ///
  /// In ru, this message translates to:
  /// **'Старые'**
  String get gallerySortOldest;

  /// No description provided for @commonName.
  ///
  /// In ru, this message translates to:
  /// **'Имя'**
  String get commonName;

  /// No description provided for @galleryGridView.
  ///
  /// In ru, this message translates to:
  /// **'Вид сетки'**
  String get galleryGridView;

  /// No description provided for @galleryGrid3.
  ///
  /// In ru, this message translates to:
  /// **'3 в ряд'**
  String get galleryGrid3;

  /// No description provided for @galleryGrid4.
  ///
  /// In ru, this message translates to:
  /// **'4 в ряд'**
  String get galleryGrid4;

  /// No description provided for @galleryGrid5.
  ///
  /// In ru, this message translates to:
  /// **'5 в ряд'**
  String get galleryGrid5;

  /// No description provided for @galleryGroupByDay.
  ///
  /// In ru, this message translates to:
  /// **'Группировать по дням'**
  String get galleryGroupByDay;

  /// No description provided for @galleryMuteVideos.
  ///
  /// In ru, this message translates to:
  /// **'Видео без звука'**
  String get galleryMuteVideos;

  /// No description provided for @galleryShowPhotoInfo.
  ///
  /// In ru, this message translates to:
  /// **'Сведения о снимке под фото'**
  String get galleryShowPhotoInfo;

  /// No description provided for @gallerySourceFolders.
  ///
  /// In ru, this message translates to:
  /// **'Папки-источники'**
  String get gallerySourceFolders;

  /// No description provided for @galleryShowAllHidden.
  ///
  /// In ru, this message translates to:
  /// **'Показать все ({count} скрыто)'**
  String galleryShowAllHidden(Object count);

  /// No description provided for @gallerySourceFoldersHint.
  ///
  /// In ru, this message translates to:
  /// **'Отключите лишние папки (например голосовые WhatsApp), чтобы они не засоряли галерею и «Аудио».'**
  String get gallerySourceFoldersHint;

  /// No description provided for @galleryFoldersAfterScan.
  ///
  /// In ru, this message translates to:
  /// **'Папки появятся после сканирования медиа'**
  String get galleryFoldersAfterScan;

  /// No description provided for @commonKindFilesCount.
  ///
  /// In ru, this message translates to:
  /// **'{kind} · {count} файлов'**
  String commonKindFilesCount(Object kind, Object count);

  /// No description provided for @commonWorking.
  ///
  /// In ru, this message translates to:
  /// **'Выполняем…'**
  String get commonWorking;

  /// No description provided for @galleryMultiSelectHint.
  ///
  /// In ru, this message translates to:
  /// **'Долгое нажатие или тап добавляют файлы'**
  String get galleryMultiSelectHint;

  /// No description provided for @galleryRecentMedia.
  ///
  /// In ru, this message translates to:
  /// **'Недавние медиа'**
  String get galleryRecentMedia;

  /// No description provided for @galleryHiddenFoldersCount.
  ///
  /// In ru, this message translates to:
  /// **'Скрыто папок: {count}'**
  String galleryHiddenFoldersCount(Object count);

  /// No description provided for @gallerySearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Поиск по фото, видео и аудио'**
  String get gallerySearchHint;

  /// No description provided for @galleryNoAudio.
  ///
  /// In ru, this message translates to:
  /// **'Аудио не найдено'**
  String get galleryNoAudio;

  /// No description provided for @galleryNoStarred.
  ///
  /// In ru, this message translates to:
  /// **'Отмеченные звёздочкой'**
  String get galleryNoStarred;

  /// No description provided for @galleryNoPhotoVideo.
  ///
  /// In ru, this message translates to:
  /// **'Здесь пока нет фото и видео'**
  String get galleryNoPhotoVideo;

  /// No description provided for @galleryTryAnotherQuery.
  ///
  /// In ru, this message translates to:
  /// **'Попробуйте другое слово или очистите фильтр'**
  String get galleryTryAnotherQuery;

  /// No description provided for @galleryStarTip.
  ///
  /// In ru, this message translates to:
  /// **'Отметьте файл: «Ещё» → «Метки файла» → «Избранное»'**
  String get galleryStarTip;

  /// No description provided for @gallerySearchingPlaces.
  ///
  /// In ru, this message translates to:
  /// **'Ищем во всех подключённых местах'**
  String get gallerySearchingPlaces;

  /// No description provided for @galleryActionCopy.
  ///
  /// In ru, this message translates to:
  /// **'Копия'**
  String get galleryActionCopy;

  /// No description provided for @galleryActionMove.
  ///
  /// In ru, this message translates to:
  /// **'Перенос'**
  String get galleryActionMove;

  /// No description provided for @galleryActionStripExif.
  ///
  /// In ru, this message translates to:
  /// **'Без EXIF'**
  String get galleryActionStripExif;

  /// No description provided for @galleryNoAlbums.
  ///
  /// In ru, this message translates to:
  /// **'Альбомов пока нет'**
  String get galleryNoAlbums;

  /// No description provided for @photoEditorAndroidOnly.
  ///
  /// In ru, this message translates to:
  /// **'Сохранение правок фото пока доступно на Android'**
  String get photoEditorAndroidOnly;

  /// No description provided for @photoEditorSavedCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранена копия: {name}'**
  String photoEditorSavedCopy(Object name);

  /// No description provided for @commonSaveCopyFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить копию'**
  String get commonSaveCopyFailed;

  /// No description provided for @commonEdit.
  ///
  /// In ru, this message translates to:
  /// **'Правка'**
  String get commonEdit;

  /// No description provided for @photoEditorSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'{name} · оригинал не меняется'**
  String photoEditorSubtitle(Object name);

  /// No description provided for @commonReset.
  ///
  /// In ru, this message translates to:
  /// **'Сбросить'**
  String get commonReset;

  /// No description provided for @photoEditorRotate.
  ///
  /// In ru, this message translates to:
  /// **'Повернуть'**
  String get photoEditorRotate;

  /// No description provided for @photoEditorFlip.
  ///
  /// In ru, this message translates to:
  /// **'Отразить'**
  String get photoEditorFlip;

  /// No description provided for @commonSaving.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняем…'**
  String get commonSaving;

  /// No description provided for @photoEditorCrop.
  ///
  /// In ru, this message translates to:
  /// **'Кадрирование'**
  String get photoEditorCrop;

  /// No description provided for @photoEditorOriginal.
  ///
  /// In ru, this message translates to:
  /// **'Оригинал'**
  String get photoEditorOriginal;

  /// No description provided for @photoEditorBrightness.
  ///
  /// In ru, this message translates to:
  /// **'Яркость'**
  String get photoEditorBrightness;

  /// No description provided for @viewerOpenDocFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось открыть. Возможно, файл повреждён или воркер документов недоступен в этой сборке.'**
  String get viewerOpenDocFailed;

  /// No description provided for @commonOfTotal.
  ///
  /// In ru, this message translates to:
  /// **'{current} из {total}'**
  String commonOfTotal(Object current, Object total);

  /// No description provided for @viewerNoFileAccess.
  ///
  /// In ru, this message translates to:
  /// **'Нет доступа к файлу.'**
  String get viewerNoFileAccess;

  /// No description provided for @viewerPhotoTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Фото превышает лимит размера или разрешения для просмотра.'**
  String get viewerPhotoTooLarge;

  /// No description provided for @viewerPhotoCorrupt.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать изображение. Возможно, файл повреждён.'**
  String get viewerPhotoCorrupt;

  /// No description provided for @viewerPhotoUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр фото временно недоступен.'**
  String get viewerPhotoUnavailable;

  /// No description provided for @viewerPhotoOpenFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось открыть фото. Проверьте формат и доступность файла.'**
  String get viewerPhotoOpenFailed;

  /// No description provided for @commonRetry.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get commonRetry;

  /// No description provided for @viewerCustomMetaTitle.
  ///
  /// In ru, this message translates to:
  /// **'Свои метаданные'**
  String get viewerCustomMetaTitle;

  /// No description provided for @viewerCustomMetaSub.
  ///
  /// In ru, this message translates to:
  /// **'Создаёт чистую копию без GPS и модели камеры'**
  String get viewerCustomMetaSub;

  /// No description provided for @viewerMetaAuthor.
  ///
  /// In ru, this message translates to:
  /// **'Автор'**
  String get viewerMetaAuthor;

  /// No description provided for @viewerMetaAuthorHint.
  ///
  /// In ru, this message translates to:
  /// **'Имя или подпись'**
  String get viewerMetaAuthorHint;

  /// No description provided for @viewerMetaDescription.
  ///
  /// In ru, this message translates to:
  /// **'Описание'**
  String get viewerMetaDescription;

  /// No description provided for @viewerMetaDescriptionHint.
  ///
  /// In ru, this message translates to:
  /// **'Заметка или комментарий'**
  String get viewerMetaDescriptionHint;

  /// No description provided for @viewerMetaDate.
  ///
  /// In ru, this message translates to:
  /// **'Дата'**
  String get viewerMetaDate;

  /// No description provided for @viewerMetaDateHint.
  ///
  /// In ru, this message translates to:
  /// **'ГГГГ:ММ:ДД ЧЧ:ММ:СС'**
  String get viewerMetaDateHint;

  /// No description provided for @viewerSaveCopyWithTags.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить копию с тегами'**
  String get viewerSaveCopyWithTags;

  /// No description provided for @viewerSavingWithMeta.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняем копию с метаданными…'**
  String get viewerSavingWithMeta;

  /// No description provided for @commonSavedItem.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено: {name}'**
  String commonSavedItem(Object name);

  /// No description provided for @viewerWriteMetaFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось записать метаданные'**
  String get viewerWriteMetaFailed;

  /// No description provided for @viewerInfoAndMeta.
  ///
  /// In ru, this message translates to:
  /// **'Сведения и метаданные'**
  String get viewerInfoAndMeta;

  /// No description provided for @commonFile.
  ///
  /// In ru, this message translates to:
  /// **'Файл'**
  String get commonFile;

  /// No description provided for @viewerInPlaceRoot.
  ///
  /// In ru, this message translates to:
  /// **'В корне места'**
  String get viewerInPlaceRoot;

  /// No description provided for @viewerInVault.
  ///
  /// In ru, this message translates to:
  /// **'В зашифрованной папке'**
  String get viewerInVault;

  /// No description provided for @viewerMetaCamera.
  ///
  /// In ru, this message translates to:
  /// **'Камера'**
  String get viewerMetaCamera;

  /// No description provided for @viewerMetaTaken.
  ///
  /// In ru, this message translates to:
  /// **'Дата съёмки'**
  String get viewerMetaTaken;

  /// No description provided for @viewerMetaGps.
  ///
  /// In ru, this message translates to:
  /// **'Геометка GPS'**
  String get viewerMetaGps;

  /// No description provided for @viewerMetaPresent.
  ///
  /// In ru, this message translates to:
  /// **'Присутствует в файле'**
  String get viewerMetaPresent;

  /// No description provided for @viewerIsolation.
  ///
  /// In ru, this message translates to:
  /// **'Изоляция'**
  String get viewerIsolation;

  /// No description provided for @viewerPhotoIsolated.
  ///
  /// In ru, this message translates to:
  /// **'Снимок разбирается в изолированном процессе'**
  String get viewerPhotoIsolated;

  /// No description provided for @viewerStripMeta.
  ///
  /// In ru, this message translates to:
  /// **'Без метаданных'**
  String get viewerStripMeta;

  /// No description provided for @viewerCreatingCleanCopy.
  ///
  /// In ru, this message translates to:
  /// **'Создаём чистую копию…'**
  String get viewerCreatingCleanCopy;

  /// No description provided for @viewerCleanCopySaved.
  ///
  /// In ru, this message translates to:
  /// **'Чистая копия: {name}'**
  String viewerCleanCopySaved(Object name);

  /// No description provided for @viewerStripMetaFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось очистить метаданные'**
  String get viewerStripMetaFailed;

  /// No description provided for @viewerCustomTags.
  ///
  /// In ru, this message translates to:
  /// **'Свои теги'**
  String get viewerCustomTags;

  /// No description provided for @viewerRotate.
  ///
  /// In ru, this message translates to:
  /// **'Поворот'**
  String get viewerRotate;

  /// No description provided for @viewerFilmstrip.
  ///
  /// In ru, this message translates to:
  /// **'Лента'**
  String get viewerFilmstrip;

  /// No description provided for @viewerExportToEdit.
  ///
  /// In ru, this message translates to:
  /// **'Для правки сначала сохраните копию из зашифрованной папки'**
  String get viewerExportToEdit;

  /// No description provided for @commonNext.
  ///
  /// In ru, this message translates to:
  /// **'Далее'**
  String get commonNext;

  /// No description provided for @viewerFitScreen.
  ///
  /// In ru, this message translates to:
  /// **'Экран'**
  String get viewerFitScreen;

  /// No description provided for @viewerOtherAppSub.
  ///
  /// In ru, this message translates to:
  /// **'Другое приложение на этом устройстве'**
  String get viewerOtherAppSub;

  /// No description provided for @viewerAddToFavorites.
  ///
  /// In ru, this message translates to:
  /// **'В избранное'**
  String get viewerAddToFavorites;

  /// No description provided for @viewerCleanCopyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Копия без метаданных'**
  String get viewerCleanCopyTitle;

  /// No description provided for @viewerCleanCopySub.
  ///
  /// In ru, this message translates to:
  /// **'Убирает EXIF, GPS и теги · оригинал не меняется'**
  String get viewerCleanCopySub;

  /// No description provided for @viewerDocSearchTitle.
  ///
  /// In ru, this message translates to:
  /// **'Поиск в документе'**
  String get viewerDocSearchTitle;

  /// No description provided for @viewerPdfPageRemoved.
  ///
  /// In ru, this message translates to:
  /// **'Эта страница была убрана из копии'**
  String get viewerPdfPageRemoved;

  /// No description provided for @viewerPdfPageNote.
  ///
  /// In ru, this message translates to:
  /// **'Заметка на странице'**
  String get viewerPdfPageNote;

  /// No description provided for @viewerPdfNoteHint.
  ///
  /// In ru, this message translates to:
  /// **'Текст заметки'**
  String get viewerPdfNoteHint;

  /// No description provided for @viewerExportToSaveCopy.
  ///
  /// In ru, this message translates to:
  /// **'Чтобы сохранить копию, сначала извлеките файл из зашифрованной папки'**
  String get viewerExportToSaveCopy;

  /// No description provided for @viewerPdfExportAndroidOnly.
  ///
  /// In ru, this message translates to:
  /// **'Сохранение копии PDF с пометками пока доступно на Android'**
  String get viewerPdfExportAndroidOnly;

  /// No description provided for @viewerPdfSavingCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняем копию PDF ({count} стр.)…'**
  String viewerPdfSavingCopy(Object count);

  /// No description provided for @viewerSavedCopyUntouched.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено: {name} · оригинал не изменён'**
  String viewerSavedCopyUntouched(Object name);

  /// No description provided for @viewerPdfSaveCopyFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить копию PDF'**
  String get viewerPdfSaveCopyFailed;

  /// No description provided for @viewerPdfPages.
  ///
  /// In ru, this message translates to:
  /// **'Страницы'**
  String get viewerPdfPages;

  /// No description provided for @viewerPdfPagesSub.
  ///
  /// In ru, this message translates to:
  /// **'Порядок и удаление сохраняются в копии'**
  String get viewerPdfPagesSub;

  /// No description provided for @viewerPageNumber.
  ///
  /// In ru, this message translates to:
  /// **'Страница {num}'**
  String viewerPageNumber(Object num);

  /// No description provided for @viewerToolScroll.
  ///
  /// In ru, this message translates to:
  /// **'Листать'**
  String get viewerToolScroll;

  /// No description provided for @viewerToolPen.
  ///
  /// In ru, this message translates to:
  /// **'Ручка'**
  String get viewerToolPen;

  /// No description provided for @viewerToolHighlighter.
  ///
  /// In ru, this message translates to:
  /// **'Маркер'**
  String get viewerToolHighlighter;

  /// No description provided for @viewerToolText.
  ///
  /// In ru, this message translates to:
  /// **'Текст'**
  String get viewerToolText;

  /// No description provided for @viewerToolSignature.
  ///
  /// In ru, this message translates to:
  /// **'Подпись'**
  String get viewerToolSignature;

  /// No description provided for @viewerDocumentTitle.
  ///
  /// In ru, this message translates to:
  /// **'Документ'**
  String get viewerDocumentTitle;

  /// No description provided for @viewerDocumentPages.
  ///
  /// In ru, this message translates to:
  /// **'Документ · {count} стр.'**
  String viewerDocumentPages(Object count);

  /// No description provided for @viewerReadingTheme.
  ///
  /// In ru, this message translates to:
  /// **'Тема чтения'**
  String get viewerReadingTheme;

  /// No description provided for @viewerThemeLight.
  ///
  /// In ru, this message translates to:
  /// **'Светлая'**
  String get viewerThemeLight;

  /// No description provided for @viewerThemeSepia.
  ///
  /// In ru, this message translates to:
  /// **'Сепия'**
  String get viewerThemeSepia;

  /// No description provided for @viewerThemeDark.
  ///
  /// In ru, this message translates to:
  /// **'Тёмная'**
  String get viewerThemeDark;

  /// No description provided for @viewerNoBookmarksHint.
  ///
  /// In ru, this message translates to:
  /// **'Нет закладок. Значок закладки сверху отмечает текущую страницу.'**
  String get viewerNoBookmarksHint;

  /// No description provided for @viewerReadingMode.
  ///
  /// In ru, this message translates to:
  /// **'Режим чтения'**
  String get viewerReadingMode;

  /// No description provided for @viewerReadingModeSub.
  ///
  /// In ru, this message translates to:
  /// **'Без панелей · двойное касание возвращает'**
  String get viewerReadingModeSub;

  /// No description provided for @viewerPagesOrderSub.
  ///
  /// In ru, this message translates to:
  /// **'Порядок и удаление'**
  String get viewerPagesOrderSub;

  /// No description provided for @viewerNoAppShort.
  ///
  /// In ru, this message translates to:
  /// **'Нет приложения'**
  String get viewerNoAppShort;

  /// No description provided for @viewerPdfEditPageStatus.
  ///
  /// In ru, this message translates to:
  /// **'Правка · страница {current} из {total}'**
  String viewerPdfEditPageStatus(Object current, Object total);

  /// No description provided for @viewerPdfPageZoomStatus.
  ///
  /// In ru, this message translates to:
  /// **'Страница {current} из {total} · {zoom}%'**
  String viewerPdfPageZoomStatus(Object current, Object total, Object zoom);

  /// No description provided for @viewerSearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Слово или фраза'**
  String get viewerSearchHint;

  /// No description provided for @commonFind.
  ///
  /// In ru, this message translates to:
  /// **'Найти'**
  String get commonFind;

  /// No description provided for @archivePasswordTitle.
  ///
  /// In ru, this message translates to:
  /// **'Пароль архива'**
  String get archivePasswordTitle;

  /// No description provided for @archiveExtractAllFolder.
  ///
  /// In ru, this message translates to:
  /// **'{name} (файлы)'**
  String archiveExtractAllFolder(Object name);

  /// No description provided for @archiveExtractSelectedFolder.
  ///
  /// In ru, this message translates to:
  /// **'{name} (выбранные)'**
  String archiveExtractSelectedFolder(Object name);

  /// No description provided for @archiveExtractedTo.
  ///
  /// In ru, this message translates to:
  /// **'Извлечено в папку «{folder}»'**
  String archiveExtractedTo(Object folder);

  /// No description provided for @archiveExtractFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось извлечь. Возможно, папка «{folder}» уже есть.'**
  String archiveExtractFailed(Object folder);

  /// No description provided for @archiveKind7z.
  ///
  /// In ru, this message translates to:
  /// **'Архив 7z'**
  String get archiveKind7z;

  /// No description provided for @archiveKindZip.
  ///
  /// In ru, this message translates to:
  /// **'Архив ZIP'**
  String get archiveKindZip;

  /// No description provided for @archiveWithPassword.
  ///
  /// In ru, this message translates to:
  /// **'С паролем'**
  String get archiveWithPassword;

  /// No description provided for @archiveWithoutPassword.
  ///
  /// In ru, this message translates to:
  /// **'Без пароля'**
  String get archiveWithoutPassword;

  /// No description provided for @archiveSafetyCheck.
  ///
  /// In ru, this message translates to:
  /// **'Проверка содержимого'**
  String get archiveSafetyCheck;

  /// No description provided for @archiveSafetySub.
  ///
  /// In ru, this message translates to:
  /// **'Пути без выхода за пределы папки, разбор в изолированном процессе'**
  String get archiveSafetySub;

  /// No description provided for @archiveTotalSize.
  ///
  /// In ru, this message translates to:
  /// **'Объём'**
  String get archiveTotalSize;

  /// No description provided for @archiveSizeInFiles.
  ///
  /// In ru, this message translates to:
  /// **'{size} в {count} файлах'**
  String archiveSizeInFiles(Object size, Object count);

  /// No description provided for @archiveWeakCryptoTitle.
  ///
  /// In ru, this message translates to:
  /// **'Слабое шифрование'**
  String get archiveWeakCryptoTitle;

  /// No description provided for @archiveWeakCryptoSub.
  ///
  /// In ru, this message translates to:
  /// **'ZipCrypto устарел'**
  String get archiveWeakCryptoSub;

  /// No description provided for @commonNothingSelected.
  ///
  /// In ru, this message translates to:
  /// **'Ничего не выбрано'**
  String get commonNothingSelected;

  /// No description provided for @archiveExtracting.
  ///
  /// In ru, this message translates to:
  /// **'Извлекаем…'**
  String get archiveExtracting;

  /// No description provided for @commonAll.
  ///
  /// In ru, this message translates to:
  /// **'Всё'**
  String get commonAll;

  /// No description provided for @archiveExtract.
  ///
  /// In ru, this message translates to:
  /// **'Извлечь'**
  String get archiveExtract;

  /// No description provided for @viewerOpenWithShort.
  ///
  /// In ru, this message translates to:
  /// **'Открыть с…'**
  String get viewerOpenWithShort;

  /// No description provided for @archiveZipCryptoWarning.
  ///
  /// In ru, this message translates to:
  /// **'Часть файлов зашифрована устаревшим ZipCrypto — это слабая защита.'**
  String get archiveZipCryptoWarning;

  /// No description provided for @archiveReadNote.
  ///
  /// In ru, this message translates to:
  /// **'Архив читается без распаковки. «Извлечь всё» создаст папку рядом с архивом.'**
  String get archiveReadNote;

  /// No description provided for @bookTocTitle.
  ///
  /// In ru, this message translates to:
  /// **'Оглавление'**
  String get bookTocTitle;

  /// No description provided for @bookNoHeadings.
  ///
  /// In ru, this message translates to:
  /// **'Заголовков не найдено'**
  String get bookNoHeadings;

  /// No description provided for @bookSectionsCount.
  ///
  /// In ru, this message translates to:
  /// **'Разделов: {count}'**
  String bookSectionsCount(Object count);

  /// No description provided for @bookSliderTip.
  ///
  /// In ru, this message translates to:
  /// **'Используйте ползунок внизу, чтобы быстро перейти к нужному месту книги.'**
  String get bookSliderTip;

  /// No description provided for @bookReadingSettings.
  ///
  /// In ru, this message translates to:
  /// **'Настройки чтения'**
  String get bookReadingSettings;

  /// No description provided for @bookChapterJump.
  ///
  /// In ru, this message translates to:
  /// **'Переход по главам'**
  String get bookChapterJump;

  /// No description provided for @viewerSpreadsheetZoom.
  ///
  /// In ru, this message translates to:
  /// **'Таблица · {zoom}%'**
  String viewerSpreadsheetZoom(Object zoom);

  /// No description provided for @viewerDocumentProgressZoom.
  ///
  /// In ru, this message translates to:
  /// **'Документ · {progress}% · {zoom}%'**
  String viewerDocumentProgressZoom(Object progress, Object zoom);

  /// No description provided for @viewerDocumentTruncated.
  ///
  /// In ru, this message translates to:
  /// **'Показана только часть: документ больше предела просмотра.'**
  String get viewerDocumentTruncated;

  /// No description provided for @mediaPlaybackUnsupported.
  ///
  /// In ru, this message translates to:
  /// **'Этот формат не воспроизводится.'**
  String get mediaPlaybackUnsupported;

  /// No description provided for @mediaMutedBadge.
  ///
  /// In ru, this message translates to:
  /// **'без звука'**
  String get mediaMutedBadge;

  /// No description provided for @videoTrimExportFirst.
  ///
  /// In ru, this message translates to:
  /// **'Для обрезки сначала сохраните видео из зашифрованной папки'**
  String get videoTrimExportFirst;

  /// No description provided for @videoTrimAndroidOnly.
  ///
  /// In ru, this message translates to:
  /// **'Обрезка видео пока доступна на Android'**
  String get videoTrimAndroidOnly;

  /// No description provided for @videoTrimWaitDuration.
  ///
  /// In ru, this message translates to:
  /// **'Подождите загрузки длительности видео'**
  String get videoTrimWaitDuration;

  /// No description provided for @videoTrimTooShort.
  ///
  /// In ru, this message translates to:
  /// **'Выберите фрагмент длиннее 0,5 с'**
  String get videoTrimTooShort;

  /// No description provided for @videoTrimSaving.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняем фрагмент…'**
  String get videoTrimSaving;

  /// No description provided for @videoTrimSuffix.
  ///
  /// In ru, this message translates to:
  /// **'фрагмент'**
  String get videoTrimSuffix;

  /// No description provided for @videoTrimSaved.
  ///
  /// In ru, this message translates to:
  /// **'Фрагмент сохранён: {name}'**
  String videoTrimSaved(Object name);

  /// No description provided for @videoTrimSaveFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить фрагмент'**
  String get videoTrimSaveFailed;

  /// No description provided for @videoCleanCreating.
  ///
  /// In ru, this message translates to:
  /// **'Создаём чистую копию видео…'**
  String get videoCleanCreating;

  /// No description provided for @commonInfo.
  ///
  /// In ru, this message translates to:
  /// **'Сведения'**
  String get commonInfo;

  /// No description provided for @videoPropFrame.
  ///
  /// In ru, this message translates to:
  /// **'Кадр'**
  String get videoPropFrame;

  /// No description provided for @mediaPropDuration.
  ///
  /// In ru, this message translates to:
  /// **'Длительность'**
  String get mediaPropDuration;

  /// No description provided for @mediaPropReading.
  ///
  /// In ru, this message translates to:
  /// **'Чтение'**
  String get mediaPropReading;

  /// No description provided for @mediaReadDirect.
  ///
  /// In ru, this message translates to:
  /// **'Напрямую из папки устройства'**
  String get mediaReadDirect;

  /// No description provided for @mediaReadThroughCore.
  ///
  /// In ru, this message translates to:
  /// **'Через ядро, без копии на диске'**
  String get mediaReadThroughCore;

  /// No description provided for @videoCleanSub.
  ///
  /// In ru, this message translates to:
  /// **'Убирает GPS и служебные теги · без перекодирования'**
  String get videoCleanSub;

  /// No description provided for @videoTrimRange.
  ///
  /// In ru, this message translates to:
  /// **'Фрагмент {start}–{end} · {length}'**
  String videoTrimRange(Object start, Object end, Object length);

  /// No description provided for @commonExport.
  ///
  /// In ru, this message translates to:
  /// **'Экспорт'**
  String get commonExport;

  /// No description provided for @audioPlayerBadge.
  ///
  /// In ru, this message translates to:
  /// **'АУДИО'**
  String get audioPlayerBadge;

  /// No description provided for @editorSavedName.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено · {name}'**
  String editorSavedName(Object name);

  /// No description provided for @editorSaveFailedName.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить · {name}'**
  String editorSaveFailedName(Object name);

  /// No description provided for @editorFileChangedTitle.
  ///
  /// In ru, this message translates to:
  /// **'Файл изменился'**
  String get editorFileChangedTitle;

  /// No description provided for @editorFileChangedSub.
  ///
  /// In ru, this message translates to:
  /// **'После открытия его изменили в другом месте. Он не перезаписан.'**
  String get editorFileChangedSub;

  /// No description provided for @editorSaveAsCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить правку копией'**
  String get editorSaveAsCopy;

  /// No description provided for @editorSavedAs.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено как «{name}»'**
  String editorSavedAs(Object name);

  /// No description provided for @editorInsertBlockTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вставить блок'**
  String get editorInsertBlockTitle;

  /// No description provided for @editorMarkdownSub.
  ///
  /// In ru, this message translates to:
  /// **'Форматирование Markdown'**
  String get editorMarkdownSub;

  /// No description provided for @editorHeadingsSection.
  ///
  /// In ru, this message translates to:
  /// **'ЗАГОЛОВКИ И ТЕКСТ'**
  String get editorHeadingsSection;

  /// No description provided for @editorMdH1.
  ///
  /// In ru, this message translates to:
  /// **'H1 Заголовок'**
  String get editorMdH1;

  /// No description provided for @editorMdH2.
  ///
  /// In ru, this message translates to:
  /// **'H2 Раздел'**
  String get editorMdH2;

  /// No description provided for @editorMdH3.
  ///
  /// In ru, this message translates to:
  /// **'H3 Подраздел'**
  String get editorMdH3;

  /// No description provided for @editorMdBold.
  ///
  /// In ru, this message translates to:
  /// **'Жирный'**
  String get editorMdBold;

  /// No description provided for @editorMdItalic.
  ///
  /// In ru, this message translates to:
  /// **'Курсив'**
  String get editorMdItalic;

  /// No description provided for @editorMdStrike.
  ///
  /// In ru, this message translates to:
  /// **'Зачёркнутый'**
  String get editorMdStrike;

  /// No description provided for @editorListsSection.
  ///
  /// In ru, this message translates to:
  /// **'СПИСКИ И БЛОКИ'**
  String get editorListsSection;

  /// No description provided for @editorMdChecklist.
  ///
  /// In ru, this message translates to:
  /// **'Чек-лист (задача)'**
  String get editorMdChecklist;

  /// No description provided for @editorMdChecklistSub.
  ///
  /// In ru, this message translates to:
  /// **'- [ ] Пункт'**
  String get editorMdChecklistSub;

  /// No description provided for @editorMdBulletList.
  ///
  /// In ru, this message translates to:
  /// **'Маркированный список'**
  String get editorMdBulletList;

  /// No description provided for @editorMdBulletSub.
  ///
  /// In ru, this message translates to:
  /// **'- Элемент'**
  String get editorMdBulletSub;

  /// No description provided for @editorMdNumberedList.
  ///
  /// In ru, this message translates to:
  /// **'Нумерованный список'**
  String get editorMdNumberedList;

  /// No description provided for @editorMdNumberedSub.
  ///
  /// In ru, this message translates to:
  /// **'1. Первый шаг'**
  String get editorMdNumberedSub;

  /// No description provided for @editorMdQuote.
  ///
  /// In ru, this message translates to:
  /// **'Цитата'**
  String get editorMdQuote;

  /// No description provided for @editorMdQuoteSub.
  ///
  /// In ru, this message translates to:
  /// **'> Текст цитаты'**
  String get editorMdQuoteSub;

  /// No description provided for @editorMdCodeBlock.
  ///
  /// In ru, this message translates to:
  /// **'Блок кода'**
  String get editorMdCodeBlock;

  /// No description provided for @editorMdCodeSub.
  ///
  /// In ru, this message translates to:
  /// **'```код```'**
  String get editorMdCodeSub;

  /// No description provided for @editorMdTable.
  ///
  /// In ru, this message translates to:
  /// **'Таблица'**
  String get editorMdTable;

  /// No description provided for @editorMdTableSub.
  ///
  /// In ru, this message translates to:
  /// **'2 колонки × 2 строки'**
  String get editorMdTableSub;

  /// No description provided for @editorMdTableTemplate.
  ///
  /// In ru, this message translates to:
  /// **'| Колонка 1 | Колонка 2 |\n| --- | --- |\n| Значение | Значение |\n'**
  String get editorMdTableTemplate;

  /// No description provided for @editorMdLink.
  ///
  /// In ru, this message translates to:
  /// **'Ссылка'**
  String get editorMdLink;

  /// No description provided for @editorMdLinkSub.
  ///
  /// In ru, this message translates to:
  /// **'[название](https://)'**
  String get editorMdLinkSub;

  /// No description provided for @editorMdDivider.
  ///
  /// In ru, this message translates to:
  /// **'Разделитель'**
  String get editorMdDivider;

  /// No description provided for @editorViewTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вид документа'**
  String get editorViewTitle;

  /// No description provided for @viewerThemeGlass.
  ///
  /// In ru, this message translates to:
  /// **'Стекло'**
  String get viewerThemeGlass;

  /// No description provided for @editorSaveChanges.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить изменения'**
  String get editorSaveChanges;

  /// No description provided for @editorInsertBlockHint.
  ///
  /// In ru, this message translates to:
  /// **'Вставить блок (H1, список, задача, таблица)…'**
  String get editorInsertBlockHint;

  /// No description provided for @editorUnsavedChanges.
  ///
  /// In ru, this message translates to:
  /// **'Есть несохранённые правки'**
  String get editorUnsavedChanges;

  /// No description provided for @commonSave.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get commonSave;

  /// No description provided for @editorStatusWordsZoom.
  ///
  /// In ru, this message translates to:
  /// **'{mode} · {words} слов · {zoom}%'**
  String editorStatusWordsZoom(Object mode, Object words, Object zoom);

  /// No description provided for @editorReplaceHint.
  ///
  /// In ru, this message translates to:
  /// **'Заменить на'**
  String get editorReplaceHint;

  /// No description provided for @editorReplacedCount.
  ///
  /// In ru, this message translates to:
  /// **'Заменено: {count}'**
  String editorReplacedCount(Object count);

  /// No description provided for @editorExitReadingMode.
  ///
  /// In ru, this message translates to:
  /// **'Выйти из режима чтения'**
  String get editorExitReadingMode;

  /// No description provided for @editorMarkdownPlaceholder.
  ///
  /// In ru, this message translates to:
  /// **'Пишите текст или введите / для вставки блока…'**
  String get editorMarkdownPlaceholder;

  /// No description provided for @editorPlainPlaceholder.
  ///
  /// In ru, this message translates to:
  /// **'Введите текст…'**
  String get editorPlainPlaceholder;

  /// No description provided for @protectionVaultsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованные папки'**
  String get protectionVaultsTitle;

  /// No description provided for @protectionEnvAlert.
  ///
  /// In ru, this message translates to:
  /// **'Требует проверки среды'**
  String get protectionEnvAlert;

  /// No description provided for @protectionEnvWarn.
  ///
  /// In ru, this message translates to:
  /// **'Защита активна · есть предупреждения'**
  String get protectionEnvWarn;

  /// No description provided for @protectionActive.
  ///
  /// In ru, this message translates to:
  /// **'Защита активна'**
  String get protectionActive;

  /// No description provided for @protectionLocalOnly.
  ///
  /// In ru, this message translates to:
  /// **'Всё на устройстве'**
  String get protectionLocalOnly;

  /// No description provided for @protectionCenterTitle.
  ///
  /// In ru, this message translates to:
  /// **'Центр защиты'**
  String get protectionCenterTitle;

  /// No description provided for @protectionLockedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованные папки и просмотр закрыты'**
  String get protectionLockedNotice;

  /// No description provided for @protectionNoSessions.
  ///
  /// In ru, this message translates to:
  /// **'Нет активных сессий'**
  String get protectionNoSessions;

  /// No description provided for @protectionLockShort.
  ///
  /// In ru, this message translates to:
  /// **'Блок'**
  String get protectionLockShort;

  /// No description provided for @protectionPrivacySection.
  ///
  /// In ru, this message translates to:
  /// **'ПРИВАТНОСТЬ И КОНТРОЛЬ'**
  String get protectionPrivacySection;

  /// No description provided for @protectionBoundariesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Состояние защиты'**
  String get protectionBoundariesTitle;

  /// No description provided for @protectionBoundariesSubHw.
  ///
  /// In ru, this message translates to:
  /// **'{level} · проверка среды'**
  String protectionBoundariesSubHw(String level);

  /// No description provided for @protectionBoundariesSub.
  ///
  /// In ru, this message translates to:
  /// **'Ключи телефона и проверка среды'**
  String get protectionBoundariesSub;

  /// No description provided for @protectionBiometricsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вход и автоблокировка'**
  String get protectionBiometricsTitle;

  /// No description provided for @protectionBiometricsSub.
  ///
  /// In ru, this message translates to:
  /// **'Пароль, отпечаток, экран'**
  String get protectionBiometricsSub;

  /// No description provided for @protectionAddSheetTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить и зашифровать'**
  String get protectionAddSheetTitle;

  /// No description provided for @protectionAddSheetSub.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованные папки и отдельные файлы'**
  String get protectionAddSheetSub;

  /// No description provided for @vaultCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Создать зашифрованную папку'**
  String get vaultCreateTitle;

  /// No description provided for @vaultCreateSub.
  ///
  /// In ru, this message translates to:
  /// **'Paranoic или Cryptomator · внутри или в папке'**
  String get vaultCreateSub;

  /// No description provided for @vaultPinExistingTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить существующее'**
  String get vaultPinExistingTitle;

  /// No description provided for @vaultPinExistingSub.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать зашифрованную папку и закрепить в списке'**
  String get vaultPinExistingSub;

  /// No description provided for @vaultPinPickerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить зашифрованную папку'**
  String get vaultPinPickerTitle;

  /// No description provided for @vaultPinPickerAction.
  ///
  /// In ru, this message translates to:
  /// **'Закрепить папку'**
  String get vaultPinPickerAction;

  /// No description provided for @vaultNotFoundInFolder.
  ///
  /// In ru, this message translates to:
  /// **'Здесь нет зашифрованной папки Paranoic или Cryptomator'**
  String get vaultNotFoundInFolder;

  /// No description provided for @vaultFallbackName.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка'**
  String get vaultFallbackName;

  /// No description provided for @vaultAlreadyAutoListed.
  ///
  /// In ru, this message translates to:
  /// **'Папка «{name}» уже отображается автоматически'**
  String vaultAlreadyAutoListed(Object name);

  /// No description provided for @vaultPinnedFormat.
  ///
  /// In ru, this message translates to:
  /// **'Закреплено: {name} ({format})'**
  String vaultPinnedFormat(Object name, Object format);

  /// No description provided for @vaultAlreadyPinned.
  ///
  /// In ru, this message translates to:
  /// **'Уже закреплено: {name}'**
  String vaultAlreadyPinned(Object name);

  /// No description provided for @vaultFormatInsideApp.
  ///
  /// In ru, this message translates to:
  /// **'{format} · Внутри приложения'**
  String vaultFormatInsideApp(Object format);

  /// No description provided for @vaultParanoicInsideApp.
  ///
  /// In ru, this message translates to:
  /// **'Paranoic · Внутри приложения'**
  String get vaultParanoicInsideApp;

  /// No description provided for @vaultMediaDisconnected.
  ///
  /// In ru, this message translates to:
  /// **'носитель отключён'**
  String get vaultMediaDisconnected;

  /// No description provided for @vaultUnavailableAt.
  ///
  /// In ru, this message translates to:
  /// **'{format} · недоступно ({where})'**
  String vaultUnavailableAt(Object format, Object where);

  /// No description provided for @vaultCurrentlyUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка сейчас недоступна — подключите носитель или открепите'**
  String get vaultCurrentlyUnavailable;

  /// No description provided for @vaultPathResolveFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось определить путь к зашифрованной папке'**
  String get vaultPathResolveFailed;

  /// No description provided for @vaultDeletePermanentWarning.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка и все файлы внутри будут удалены с устройства навсегда. Это нельзя отменить.'**
  String get vaultDeletePermanentWarning;

  /// No description provided for @vaultDeletedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Удалена зашифрованная папка: {name}'**
  String vaultDeletedNotice(Object name);

  /// No description provided for @vaultDeleteFailedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось удалить зашифрованную папку «{name}»'**
  String vaultDeleteFailedNotice(Object name);

  /// No description provided for @vaultOpenAction.
  ///
  /// In ru, this message translates to:
  /// **'Открыть папку'**
  String get vaultOpenAction;

  /// No description provided for @vaultShowInFiles.
  ///
  /// In ru, this message translates to:
  /// **'Показать в файлах'**
  String get vaultShowInFiles;

  /// No description provided for @vaultUnpinTitle.
  ///
  /// In ru, this message translates to:
  /// **'Открепить из списка'**
  String get vaultUnpinTitle;

  /// No description provided for @vaultUnpinSub.
  ///
  /// In ru, this message translates to:
  /// **'Сама папка и файлы на устройстве не удаляются'**
  String get vaultUnpinSub;

  /// No description provided for @vaultUnpinnedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Откреплено: {name}'**
  String vaultUnpinnedNotice(Object name);

  /// No description provided for @vaultPinTitle.
  ///
  /// In ru, this message translates to:
  /// **'Закрепить в списке'**
  String get vaultPinTitle;

  /// No description provided for @vaultPinSub.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый доступ в разделе «Защита»'**
  String get vaultPinSub;

  /// No description provided for @vaultDeleteTitle.
  ///
  /// In ru, this message translates to:
  /// **'Удалить зашифрованную папку'**
  String get vaultDeleteTitle;

  /// No description provided for @vaultDeleteSub.
  ///
  /// In ru, this message translates to:
  /// **'Удалить зашифрованную папку и всё её содержимое'**
  String get vaultDeleteSub;

  /// No description provided for @vaultEmptyListTitle.
  ///
  /// In ru, this message translates to:
  /// **'Нет зашифрованных папок'**
  String get vaultEmptyListTitle;

  /// No description provided for @vaultEmptyListSub.
  ///
  /// In ru, this message translates to:
  /// **'Нажмите «+», чтобы создать зашифрованную папку или закрепить существующую.'**
  String get vaultEmptyListSub;

  /// No description provided for @vaultNewCryptomatorTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка Cryptomator'**
  String get vaultNewCryptomatorTitle;

  /// No description provided for @vaultNewParanoicTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новая зашифрованная папка'**
  String get vaultNewParanoicTitle;

  /// No description provided for @vaultOpenNamed.
  ///
  /// In ru, this message translates to:
  /// **'Открыть · {name}'**
  String vaultOpenNamed(Object name);

  /// No description provided for @vaultAddNamed.
  ///
  /// In ru, this message translates to:
  /// **'Добавить «{name}»'**
  String vaultAddNamed(Object name);

  /// No description provided for @vaultExportNamed.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить незашифрованную копию «{name}»'**
  String vaultExportNamed(Object name);

  /// No description provided for @vaultFileAdded.
  ///
  /// In ru, this message translates to:
  /// **'Файл зашифрован и добавлен.'**
  String get vaultFileAdded;

  /// No description provided for @vaultCopySaved.
  ///
  /// In ru, this message translates to:
  /// **'Копия сохранена.'**
  String get vaultCopySaved;

  /// No description provided for @vaultDeleteFolderWarning.
  ///
  /// In ru, this message translates to:
  /// **'Внутри зашифрованной папки корзины нет: папка и всё в ней будут удалены навсегда.'**
  String get vaultDeleteFolderWarning;

  /// No description provided for @vaultDeleteFileWarning.
  ///
  /// In ru, this message translates to:
  /// **'Внутри зашифрованной папки корзины нет: файл будет удалён навсегда.'**
  String get vaultDeleteFileWarning;

  /// No description provided for @vaultAddToNamed.
  ///
  /// In ru, this message translates to:
  /// **'Добавить в «{name}»'**
  String vaultAddToNamed(Object name);

  /// No description provided for @vaultEncryptToFolder.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать в папку'**
  String get vaultEncryptToFolder;

  /// No description provided for @vaultAddedFilesCount.
  ///
  /// In ru, this message translates to:
  /// **'Добавлено файлов: {count}'**
  String vaultAddedFilesCount(Object count);

  /// No description provided for @vaultKeysNamed.
  ///
  /// In ru, this message translates to:
  /// **'Ключи · {name}'**
  String vaultKeysNamed(Object name);

  /// No description provided for @vaultKeysSub.
  ///
  /// In ru, this message translates to:
  /// **'Пароль и ключ восстановления'**
  String get vaultKeysSub;

  /// No description provided for @vaultChangePassword.
  ///
  /// In ru, this message translates to:
  /// **'Сменить пароль'**
  String get vaultChangePassword;

  /// No description provided for @vaultCurrentPasswordNeeded.
  ///
  /// In ru, this message translates to:
  /// **'Нужен текущий пароль'**
  String get vaultCurrentPasswordNeeded;

  /// No description provided for @vaultNewRecoveryKey.
  ///
  /// In ru, this message translates to:
  /// **'Новый ключ восстановления'**
  String get vaultNewRecoveryKey;

  /// No description provided for @vaultOldRecoveryKeyInvalidated.
  ///
  /// In ru, this message translates to:
  /// **'Старый перестанет работать после проверки'**
  String get vaultOldRecoveryKeyInvalidated;

  /// No description provided for @vaultPasswordsDiffer.
  ///
  /// In ru, this message translates to:
  /// **'Пароли не совпадают.'**
  String get vaultPasswordsDiffer;

  /// No description provided for @vaultPasswordChanged.
  ///
  /// In ru, this message translates to:
  /// **'Пароль изменён.'**
  String get vaultPasswordChanged;

  /// No description provided for @vaultPasswordLabel.
  ///
  /// In ru, this message translates to:
  /// **'Пароль папки'**
  String get vaultPasswordLabel;

  /// No description provided for @vaultGenerateKey.
  ///
  /// In ru, this message translates to:
  /// **'Создать ключ'**
  String get vaultGenerateKey;

  /// No description provided for @vaultWriteDownKeyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Запишите ключ'**
  String get vaultWriteDownKeyTitle;

  /// No description provided for @vaultWriteDownKeySub.
  ///
  /// In ru, this message translates to:
  /// **'Он открывает папку без пароля'**
  String get vaultWriteDownKeySub;

  /// No description provided for @vaultWriteDownKeyBody.
  ///
  /// In ru, this message translates to:
  /// **'Храните на бумаге, отдельно от устройства. Чтобы убедиться, что ключ записан, введите группы:'**
  String get vaultWriteDownKeyBody;

  /// No description provided for @vaultKeyGroup.
  ///
  /// In ru, this message translates to:
  /// **'Группа {num}'**
  String vaultKeyGroup(Object num);

  /// No description provided for @vaultSaveKey.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить ключ'**
  String get vaultSaveKey;

  /// No description provided for @vaultKeyGroupsMismatch.
  ///
  /// In ru, this message translates to:
  /// **'Группы не совпадают. Сверьтесь с записью.'**
  String get vaultKeyGroupsMismatch;

  /// No description provided for @vaultRecoveryKeySaved.
  ///
  /// In ru, this message translates to:
  /// **'Новый ключ восстановления сохранён.'**
  String get vaultRecoveryKeySaved;

  /// No description provided for @vaultClosedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Закрыта'**
  String get vaultClosedNotice;

  /// No description provided for @vaultBackToFolder.
  ///
  /// In ru, this message translates to:
  /// **'К папке'**
  String get vaultBackToFolder;

  /// No description provided for @vaultPreviewLimitNote.
  ///
  /// In ru, this message translates to:
  /// **'Предпросмотр доступен для текстовых файлов до 2 МиБ.'**
  String get vaultPreviewLimitNote;

  /// No description provided for @vaultSaveUnencryptedCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить незашифрованную копию'**
  String get vaultSaveUnencryptedCopy;

  /// No description provided for @vaultUpLevel.
  ///
  /// In ru, this message translates to:
  /// **'На уровень выше'**
  String get vaultUpLevel;

  /// No description provided for @vaultDamagedEntries.
  ///
  /// In ru, this message translates to:
  /// **'Повреждённые записи · {count}'**
  String vaultDamagedEntries(Object count);

  /// No description provided for @vaultFolderName.
  ///
  /// In ru, this message translates to:
  /// **'Название папки'**
  String get vaultFolderName;

  /// No description provided for @vaultCreateSubfolder.
  ///
  /// In ru, this message translates to:
  /// **'Создать подпапку'**
  String get vaultCreateSubfolder;

  /// No description provided for @vaultAddFile.
  ///
  /// In ru, this message translates to:
  /// **'Добавить файл'**
  String get vaultAddFile;

  /// No description provided for @vaultSubfolder.
  ///
  /// In ru, this message translates to:
  /// **'Подпапка'**
  String get vaultSubfolder;

  /// No description provided for @commonPleaseWait.
  ///
  /// In ru, this message translates to:
  /// **'Подождите…'**
  String get commonPleaseWait;

  /// No description provided for @secErrUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'В этой сборке недоступен модуль шифрования.'**
  String get secErrUnavailable;

  /// No description provided for @secErrWrongPassword.
  ///
  /// In ru, this message translates to:
  /// **'Неверный пароль.'**
  String get secErrWrongPassword;

  /// No description provided for @secErrWeakPassword.
  ///
  /// In ru, this message translates to:
  /// **'Придумайте более длинный и сложный пароль.'**
  String get secErrWeakPassword;

  /// No description provided for @secErrRateLimited.
  ///
  /// In ru, this message translates to:
  /// **'Слишком много попыток. Повторите через {seconds} с.'**
  String secErrRateLimited(Object seconds);

  /// No description provided for @secErrLocked.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка закрыта. Откройте её снова.'**
  String get secErrLocked;

  /// No description provided for @secErrChanged.
  ///
  /// In ru, this message translates to:
  /// **'Состояние изменилось. Откройте снова.'**
  String get secErrChanged;

  /// No description provided for @secErrPasswordTooLong.
  ///
  /// In ru, this message translates to:
  /// **'Пароль слишком длинный.'**
  String get secErrPasswordTooLong;

  /// No description provided for @secErrQuickUnlockReset.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый вход нужно настроить заново. Войдите по паролю.'**
  String get secErrQuickUnlockReset;

  /// No description provided for @secErrBiometricsUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Биометрия сейчас недоступна.'**
  String get secErrBiometricsUnavailable;

  /// No description provided for @secErrFileUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Выбранный файл недоступен. Выберите его снова.'**
  String get secErrFileUnavailable;

  /// No description provided for @secErrFileTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Можно добавить файл размером до 15 МиБ.'**
  String get secErrFileTooLarge;

  /// No description provided for @secErrReadForExport.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать файл для сохранения копии.'**
  String get secErrReadForExport;

  /// No description provided for @secErrExportFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить копию. Проверьте файл в выбранной папке.'**
  String get secErrExportFailed;

  /// No description provided for @secErrPreviewLimit.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось открыть предпросмотр. Лимит предпросмотра — 2 МиБ.'**
  String get secErrPreviewLimit;

  /// No description provided for @secErrBadRecoveryKey.
  ///
  /// In ru, this message translates to:
  /// **'Ключ восстановления не подходит.'**
  String get secErrBadRecoveryKey;

  /// No description provided for @secErrInvalidName.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте название папки или файла.'**
  String get secErrInvalidName;

  /// No description provided for @secErrNameExists.
  ///
  /// In ru, this message translates to:
  /// **'Такое имя уже используется.'**
  String get secErrNameExists;

  /// No description provided for @secErrEntryGone.
  ///
  /// In ru, this message translates to:
  /// **'Папка или файл больше не доступны.'**
  String get secErrEntryGone;

  /// No description provided for @secErrNoWriteAccess.
  ///
  /// In ru, this message translates to:
  /// **'Нет прав на запись в выбранную папку. Проверьте «Доступ ко всем файлам».'**
  String get secErrNoWriteAccess;

  /// No description provided for @secErrUnsupportedFs.
  ///
  /// In ru, this message translates to:
  /// **'Здесь нельзя создать зашифрованную папку: место или файловая система не поддерживает это.'**
  String get secErrUnsupportedFs;

  /// No description provided for @secErrNeedsAttention.
  ///
  /// In ru, this message translates to:
  /// **'Операция требует проверки — откройте раздел «Задачи».'**
  String get secErrNeedsAttention;

  /// No description provided for @secErrParamsOutOfRange.
  ///
  /// In ru, this message translates to:
  /// **'Параметры папки выходят за допустимые пределы Android.'**
  String get secErrParamsOutOfRange;

  /// No description provided for @secErrLimitReached.
  ///
  /// In ru, this message translates to:
  /// **'Достигнут лимит размера или памяти.'**
  String get secErrLimitReached;

  /// No description provided for @secErrGenericCode.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать или сохранить данные ({code}).'**
  String secErrGenericCode(Object code);

  /// No description provided for @secEnterFolderName.
  ///
  /// In ru, this message translates to:
  /// **'Введите название папки.'**
  String get secEnterFolderName;

  /// No description provided for @vaultRecoveryKeyLabel.
  ///
  /// In ru, this message translates to:
  /// **'Ключ восстановления'**
  String get vaultRecoveryKeyLabel;

  /// No description provided for @secPasswordShownLead.
  ///
  /// In ru, this message translates to:
  /// **'Не переживай, я никому не расскажу.'**
  String get secPasswordShownLead;

  /// No description provided for @secPasswordShownTail.
  ///
  /// In ru, this message translates to:
  /// **' · Пароль виден на экране.'**
  String get secPasswordShownTail;

  /// No description provided for @secRepeatPassword.
  ///
  /// In ru, this message translates to:
  /// **'Повторите пароль'**
  String get secRepeatPassword;

  /// No description provided for @secPasswordMinHint.
  ///
  /// In ru, this message translates to:
  /// **'Минимум 12 знаков (буквы и цифры).'**
  String get secPasswordMinHint;

  /// No description provided for @secChecking.
  ///
  /// In ru, this message translates to:
  /// **'Проверяем…'**
  String get secChecking;

  /// No description provided for @secUnlockAndChange.
  ///
  /// In ru, this message translates to:
  /// **'Открыть и сменить пароль'**
  String get secUnlockAndChange;

  /// No description provided for @secQuickUnlock.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый вход'**
  String get secQuickUnlock;

  /// No description provided for @secUsePassword.
  ///
  /// In ru, this message translates to:
  /// **'Войти паролем'**
  String get secUsePassword;

  /// No description provided for @secForgotPasswordKey.
  ///
  /// In ru, this message translates to:
  /// **'Забыли пароль? Ключ восстановления'**
  String get secForgotPasswordKey;

  /// No description provided for @commonHide.
  ///
  /// In ru, this message translates to:
  /// **'Скрыть'**
  String get commonHide;

  /// No description provided for @commonShow.
  ///
  /// In ru, this message translates to:
  /// **'Показать'**
  String get commonShow;

  /// No description provided for @secBoundsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Границы защиты (L1 · L2)'**
  String get secBoundsTitle;

  /// No description provided for @secBoundsSub.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный ключ, сигналы угроз и быстрая блокировка'**
  String get secBoundsSub;

  /// No description provided for @secBoundsAndroidOnly.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратная проверка Keystore и ThreatProbe активна на Android.'**
  String get secBoundsAndroidOnly;

  /// No description provided for @secBoundsAlert.
  ///
  /// In ru, this message translates to:
  /// **'Обнаружены критичные сигналы среды'**
  String get secBoundsAlert;

  /// No description provided for @secBoundsWarn.
  ///
  /// In ru, this message translates to:
  /// **'Есть предупреждения среды'**
  String get secBoundsWarn;

  /// No description provided for @secBoundsClean.
  ///
  /// In ru, this message translates to:
  /// **'Среда чистая · защита активна'**
  String get secBoundsClean;

  /// No description provided for @secBoundsHwKey.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный ключ (L1 KeyInfo)'**
  String get secBoundsHwKey;

  /// No description provided for @secBoundsApkSig.
  ///
  /// In ru, this message translates to:
  /// **'Подпись APK (SHA-256)'**
  String get secBoundsApkSig;

  /// No description provided for @secBoundsSigOfficial.
  ///
  /// In ru, this message translates to:
  /// **'Совпадает с официальным ключом релиза'**
  String get secBoundsSigOfficial;

  /// No description provided for @secBoundsSigLocal.
  ///
  /// In ru, this message translates to:
  /// **'Локальная / тестовая подпись сборки'**
  String get secBoundsSigLocal;

  /// No description provided for @secBoundsDebugger.
  ///
  /// In ru, this message translates to:
  /// **'Отладчик и инъекции (TracerPid)'**
  String get secBoundsDebugger;

  /// No description provided for @secBoundsDebuggerHit.
  ///
  /// In ru, this message translates to:
  /// **'Обнаружено вмешательство в процесс'**
  String get secBoundsDebuggerHit;

  /// No description provided for @secBoundsDebuggerClean.
  ///
  /// In ru, this message translates to:
  /// **'Отладчик и runtime-хуки не обнаружены'**
  String get secBoundsDebuggerClean;

  /// No description provided for @secBoundsRoot.
  ///
  /// In ru, this message translates to:
  /// **'Целостность ОС (root-эвристики)'**
  String get secBoundsRoot;

  /// No description provided for @secBoundsRootHit.
  ///
  /// In ru, this message translates to:
  /// **'Обнаружены признаки root-доступа'**
  String get secBoundsRootHit;

  /// No description provided for @secBoundsRootClean.
  ///
  /// In ru, this message translates to:
  /// **'Признаки root не обнаружены'**
  String get secBoundsRootClean;

  /// No description provided for @secBoundsQuickLockSection.
  ///
  /// In ru, this message translates to:
  /// **'Моментальная блокировка (L2 · Molly-принцип)'**
  String get secBoundsQuickLockSection;

  /// No description provided for @secBoundsLockNow.
  ///
  /// In ru, this message translates to:
  /// **'Заблокировать прямо сейчас'**
  String get secBoundsLockNow;

  /// No description provided for @secBoundsLockNowSub.
  ///
  /// In ru, this message translates to:
  /// **'Закрыть зашифрованные папки, просмотрщики и плееры'**
  String get secBoundsLockNowSub;

  /// No description provided for @secBoundsAllLocked.
  ///
  /// In ru, this message translates to:
  /// **'Все секреты заблокированы и выгружены из RAM'**
  String get secBoundsAllLocked;

  /// No description provided for @secBoundsTileTitle.
  ///
  /// In ru, this message translates to:
  /// **'Уведомление в шторке Android'**
  String get secBoundsTileTitle;

  /// No description provided for @secBoundsTileSub.
  ///
  /// In ru, this message translates to:
  /// **'Нажатие на уведомление «Зашифрованная папка открыта» мгновенно закрывает папки'**
  String get secBoundsTileSub;

  /// No description provided for @secBoundsProtectsTitle.
  ///
  /// In ru, this message translates to:
  /// **'От чего Paranoic защищает'**
  String get secBoundsProtectsTitle;

  /// No description provided for @secBoundsProtectsVaults.
  ///
  /// In ru, this message translates to:
  /// **'Закрытые зашифрованные папки'**
  String get secBoundsProtectsVaults;

  /// No description provided for @secBoundsProtectsVaultsBody.
  ///
  /// In ru, this message translates to:
  /// **'Имена и содержимое шифруются (Argon2id + XChaCha20-Poly1305). Стойкость зависит от длины пароля.'**
  String get secBoundsProtectsVaultsBody;

  /// No description provided for @secBoundsProtectsLost.
  ///
  /// In ru, this message translates to:
  /// **'Потеря или изъятие телефона'**
  String get secBoundsProtectsLost;

  /// No description provided for @secBoundsProtectsLostBody.
  ///
  /// In ru, this message translates to:
  /// **'Закрытую папку без пароля не открыть, в том числе её копию на другом устройстве.'**
  String get secBoundsProtectsLostBody;

  /// No description provided for @secBoundsProtectsLeaks.
  ///
  /// In ru, this message translates to:
  /// **'Утечки в галерею и буферы'**
  String get secBoundsProtectsLeaks;

  /// No description provided for @secBoundsProtectsLeaksBody.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка стирает расшифрованные картинки из памяти и обрывает воспроизведение.'**
  String get secBoundsProtectsLeaksBody;

  /// No description provided for @secBoundsLimitsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Честные границы системы'**
  String get secBoundsLimitsTitle;

  /// No description provided for @secBoundsLimitsRoot.
  ///
  /// In ru, this message translates to:
  /// **'Активный root во время открытого просмотра'**
  String get secBoundsLimitsRoot;

  /// No description provided for @secBoundsLimitsRootBody.
  ///
  /// In ru, this message translates to:
  /// **'Если на телефоне есть чужой root в момент, когда папка открыта, он может прочитать экран или память.'**
  String get secBoundsLimitsRootBody;

  /// No description provided for @secBoundsLimitsExported.
  ///
  /// In ru, this message translates to:
  /// **'Ранее экспортированные копии'**
  String get secBoundsLimitsExported;

  /// No description provided for @secBoundsLimitsExportedBody.
  ///
  /// In ru, this message translates to:
  /// **'Файлы, которые вы сами экспортировали наружу или отправили в другие приложения, живут вне контроля Paranoic.'**
  String get secBoundsLimitsExportedBody;

  /// No description provided for @newVaultTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новая зашифрованная папка'**
  String get newVaultTitle;

  /// No description provided for @newVaultSub.
  ///
  /// In ru, this message translates to:
  /// **'Формат и место'**
  String get newVaultSub;

  /// No description provided for @newVaultNoFolder.
  ///
  /// In ru, this message translates to:
  /// **'Нет доступной папки'**
  String get newVaultNoFolder;

  /// No description provided for @newVaultFormat.
  ///
  /// In ru, this message translates to:
  /// **'Формат'**
  String get newVaultFormat;

  /// No description provided for @newVaultParanoicNote.
  ///
  /// In ru, this message translates to:
  /// **'Ключ восстановления и проверка целостности.'**
  String get newVaultParanoicNote;

  /// No description provided for @newVaultCryptomatorNote.
  ///
  /// In ru, this message translates to:
  /// **'Открывается и в приложениях Cryptomator.'**
  String get newVaultCryptomatorNote;

  /// No description provided for @newVaultWhere.
  ///
  /// In ru, this message translates to:
  /// **'Где хранить'**
  String get newVaultWhere;

  /// No description provided for @newVaultInsideApp.
  ///
  /// In ru, this message translates to:
  /// **'Внутри приложения'**
  String get newVaultInsideApp;

  /// No description provided for @newVaultInFolder.
  ///
  /// In ru, this message translates to:
  /// **'В папке'**
  String get newVaultInFolder;

  /// No description provided for @newVaultInsideAppNote.
  ///
  /// In ru, this message translates to:
  /// **'Скрыто от обычных файловых менеджеров; удаляется вместе с приложением.'**
  String get newVaultInsideAppNote;

  /// No description provided for @newVaultChangeFolder.
  ///
  /// In ru, this message translates to:
  /// **'Изменить папку'**
  String get newVaultChangeFolder;

  /// No description provided for @newVaultPickFolderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Где создать зашифрованную папку'**
  String get newVaultPickFolderTitle;

  /// No description provided for @newVaultCreateHere.
  ///
  /// In ru, this message translates to:
  /// **'Создать здесь'**
  String get newVaultCreateHere;

  /// No description provided for @newVaultNextNamePass.
  ///
  /// In ru, this message translates to:
  /// **'Далее: имя и пароль'**
  String get newVaultNextNamePass;

  /// No description provided for @welcomeStepLanguage.
  ///
  /// In ru, this message translates to:
  /// **'Язык'**
  String get welcomeStepLanguage;

  /// No description provided for @welcomeStepFiles.
  ///
  /// In ru, this message translates to:
  /// **'Доступ к файлам'**
  String get welcomeStepFiles;

  /// No description provided for @welcomeStepLock.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка'**
  String get welcomeStepLock;

  /// No description provided for @welcomeStepVault.
  ///
  /// In ru, this message translates to:
  /// **'Первая зашифрованная папка'**
  String get welcomeStepVault;

  /// No description provided for @welcomeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добро пожаловать в Paranoic'**
  String get welcomeTitle;

  /// No description provided for @welcomeTagline.
  ///
  /// In ru, this message translates to:
  /// **'Ваши файлы. Ваши ключи. Ваши решения.'**
  String get welcomeTagline;

  /// No description provided for @welcomeBadgeLocal.
  ///
  /// In ru, this message translates to:
  /// **'Шифруется локально'**
  String get welcomeBadgeLocal;

  /// No description provided for @welcomeBadgeNoTelemetry.
  ///
  /// In ru, this message translates to:
  /// **'Без телеметрии'**
  String get welcomeBadgeNoTelemetry;

  /// No description provided for @welcomeBadgeOffline.
  ///
  /// In ru, this message translates to:
  /// **'Без серверов'**
  String get welcomeBadgeOffline;

  /// No description provided for @welcomeStepProgress.
  ///
  /// In ru, this message translates to:
  /// **'Шаг {current} из {total} · {title}'**
  String welcomeStepProgress(Object current, Object total, Object title);

  /// No description provided for @commonFinish.
  ///
  /// In ru, this message translates to:
  /// **'Начать работу'**
  String get commonFinish;

  /// No description provided for @commonSkip.
  ///
  /// In ru, this message translates to:
  /// **'Пропустить'**
  String get commonSkip;

  /// No description provided for @welcomeLater.
  ///
  /// In ru, this message translates to:
  /// **'Пропустить настройку'**
  String get welcomeLater;

  /// No description provided for @welcomeFilesNote.
  ///
  /// In ru, this message translates to:
  /// **'Для работы со всей памятью телефона и USB Android просит «Доступ ко всем файлам». Можно пропустить и позже подключить только отдельные папки в приватном режиме SAF — файлы никуда не уходят.'**
  String get welcomeFilesNote;

  /// No description provided for @welcomeOpenAndroidSettings.
  ///
  /// In ru, this message translates to:
  /// **'Открыть доступ ко всем файлам'**
  String get welcomeOpenAndroidSettings;

  /// No description provided for @welcomeAccessGranted.
  ///
  /// In ru, this message translates to:
  /// **'Доступ ко всем файлам разрешён'**
  String get welcomeAccessGranted;

  /// No description provided for @welcomeLockNote.
  ///
  /// In ru, this message translates to:
  /// **'Вход в приложение и зашифрованные папки закрываются сами: после бездействия и, по желанию, сразу при сворачивании. У каждой зашифрованной папки свой пароль.'**
  String get welcomeLockNote;

  /// No description provided for @securityAutolock.
  ///
  /// In ru, this message translates to:
  /// **'Автоблокировка'**
  String get securityAutolock;

  /// No description provided for @duration1Min.
  ///
  /// In ru, this message translates to:
  /// **'1 мин'**
  String get duration1Min;

  /// No description provided for @duration5Min.
  ///
  /// In ru, this message translates to:
  /// **'5 мин'**
  String get duration5Min;

  /// No description provided for @duration15Min.
  ///
  /// In ru, this message translates to:
  /// **'15 мин'**
  String get duration15Min;

  /// No description provided for @commonNever.
  ///
  /// In ru, this message translates to:
  /// **'Никогда'**
  String get commonNever;

  /// No description provided for @securityLockOnHide.
  ///
  /// In ru, this message translates to:
  /// **'Блокировать при сворачивании'**
  String get securityLockOnHide;

  /// No description provided for @welcomeVaultNote1.
  ///
  /// In ru, this message translates to:
  /// **'Создайте зашифрованную папку Paranoic или подключите Cryptomator — в приложении, на телефоне или флешке. Для каждой папки можно включить вход по отпечатку.'**
  String get welcomeVaultNote1;

  /// No description provided for @welcomeVaultNote2.
  ///
  /// In ru, this message translates to:
  /// **'Внутри открытой папки кнопка ключа создаёт ключ восстановления. Храните его отдельно от телефона: без него забытый пароль не вернуть.'**
  String get welcomeVaultNote2;

  /// No description provided for @tourTitleHomeGauge.
  ///
  /// In ru, this message translates to:
  /// **'Куча файлов — это ваша память'**
  String get tourTitleHomeGauge;

  /// No description provided for @tourTitleFilesTab.
  ///
  /// In ru, this message translates to:
  /// **'Файлы и Корзина'**
  String get tourTitleFilesTab;

  /// No description provided for @tourTitleMediaTab.
  ///
  /// In ru, this message translates to:
  /// **'Медиа без лишних следов'**
  String get tourTitleMediaTab;

  /// No description provided for @tourTitleProtectTab.
  ///
  /// In ru, this message translates to:
  /// **'Защита и шифрование'**
  String get tourTitleProtectTab;

  /// No description provided for @tourTitleToolsHeader.
  ///
  /// In ru, this message translates to:
  /// **'Закрепы, Задачи и Диагностика'**
  String get tourTitleToolsHeader;

  /// No description provided for @tourSpeechHomeGauge.
  ///
  /// In ru, this message translates to:
  /// **'Чем больше файлов в куче, тем больше занято. Нажмите на любой, и его категория построится в ряд. Кнопка очистки рядом с процентами открывает поиск дублей, а глазик ниже скрывает имена недавних файлов от посторонних.'**
  String get tourSpeechHomeGauge;

  /// No description provided for @tourSpeechFilesTab.
  ///
  /// In ru, this message translates to:
  /// **'Память телефона, режим выбранных папок (SAF), USB-накопители, архивы и ваш сервер WebDAV. Кнопка «+» создаёт папки, заметки и шифрует отдельные файлы.'**
  String get tourSpeechFilesTab;

  /// No description provided for @tourSpeechMediaTab.
  ///
  /// In ru, this message translates to:
  /// **'Все фото, видео и аудио в одном месте. Долгое нажатие включает массовый выбор, а «Без EXIF» сохраняет чистую копию без GPS и данных камеры.'**
  String get tourSpeechMediaTab;

  /// No description provided for @tourSpeechProtectTab.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованные папки Paranoic и Cryptomator, биометрия на отдельную папку, ключ восстановления, локальный бэкап и QR-передача по локальной сети.'**
  String get tourSpeechProtectTab;

  /// No description provided for @tourSpeechToolsHeader.
  ///
  /// In ru, this message translates to:
  /// **'Сверху — закреплённые папки, очередь операций и Настройки. В Настройки → Система в один тап собирается безопасная Диагностика без путей и паролей, и оттуда всегда можно повторить этот гид.'**
  String get tourSpeechToolsHeader;

  /// No description provided for @tasksActiveSub.
  ///
  /// In ru, this message translates to:
  /// **'Активные фоновые операции прямо сейчас'**
  String get tasksActiveSub;

  /// No description provided for @tasksJournalTitle.
  ///
  /// In ru, this message translates to:
  /// **'Журнал операций'**
  String get tasksJournalTitle;

  /// No description provided for @tasksStatusRunning.
  ///
  /// In ru, this message translates to:
  /// **'Выполняется'**
  String get tasksStatusRunning;

  /// No description provided for @tasksStatusQueued.
  ///
  /// In ru, this message translates to:
  /// **'В очереди'**
  String get tasksStatusQueued;

  /// No description provided for @tasksStatusPaused.
  ///
  /// In ru, this message translates to:
  /// **'Пауза · {detail}'**
  String tasksStatusPaused(Object detail);

  /// No description provided for @tasksEmptyNote.
  ///
  /// In ru, this message translates to:
  /// **'Копирование, шифрование и архивация появятся здесь во время работы.'**
  String get tasksEmptyNote;

  /// No description provided for @attnInterruptedWrite.
  ///
  /// In ru, this message translates to:
  /// **'Прервано сбоем во время записи'**
  String get attnInterruptedWrite;

  /// No description provided for @attnOldVersionBackup.
  ///
  /// In ru, this message translates to:
  /// **'Старая версия файла осталась в скрытой копии'**
  String get attnOldVersionBackup;

  /// No description provided for @attnTransferMidway.
  ///
  /// In ru, this message translates to:
  /// **'Операция с папкой или перенос остановились на полпути'**
  String get attnTransferMidway;

  /// No description provided for @attnStagedIncomplete.
  ///
  /// In ru, this message translates to:
  /// **'Подготовленный результат (распаковка, зашифрованная папка) не завершён'**
  String get attnStagedIncomplete;

  /// No description provided for @attnCryptomatorInterrupted.
  ///
  /// In ru, this message translates to:
  /// **'Переименование в папке Cryptomator прервано. Содержимое цело'**
  String get attnCryptomatorInterrupted;

  /// No description provided for @attnCryptomatorReopen.
  ///
  /// In ru, this message translates to:
  /// **'Переименование прервано. Откройте эту папку Cryptomator — оно закончится само'**
  String get attnCryptomatorReopen;

  /// No description provided for @attnFinishRename.
  ///
  /// In ru, this message translates to:
  /// **'Закончить переименование'**
  String get attnFinishRename;

  /// No description provided for @attnRenameFinished.
  ///
  /// In ru, this message translates to:
  /// **'Переименование закончено'**
  String get attnRenameFinished;

  /// No description provided for @attnRestoreName.
  ///
  /// In ru, this message translates to:
  /// **'Вернуть прежнее имя'**
  String get attnRestoreName;

  /// No description provided for @attnNameRestored.
  ///
  /// In ru, this message translates to:
  /// **'Прежнее имя возвращено'**
  String get attnNameRestored;

  /// No description provided for @attnNeedsDecision.
  ///
  /// In ru, this message translates to:
  /// **'Операция требует решения'**
  String get attnNeedsDecision;

  /// No description provided for @attnActionFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось выполнить действие. Попробуйте «Я проверил, закрыть»'**
  String get attnActionFailed;

  /// No description provided for @attnOperationTitle.
  ///
  /// In ru, this message translates to:
  /// **'Операция'**
  String get attnOperationTitle;

  /// No description provided for @attnRestoreOld.
  ///
  /// In ru, this message translates to:
  /// **'Вернуть старую версию'**
  String get attnRestoreOld;

  /// No description provided for @attnRestoringOld.
  ///
  /// In ru, this message translates to:
  /// **'Старая версия возвращена'**
  String get attnRestoringOld;

  /// No description provided for @attnDeleteHiddenCopy.
  ///
  /// In ru, this message translates to:
  /// **'Удалить скрытую копию'**
  String get attnDeleteHiddenCopy;

  /// No description provided for @attnDeletingHiddenCopy.
  ///
  /// In ru, this message translates to:
  /// **'Скрытая копия удалена'**
  String get attnDeletingHiddenCopy;

  /// No description provided for @attnVerifyAccept.
  ///
  /// In ru, this message translates to:
  /// **'Проверить и принять'**
  String get attnVerifyAccept;

  /// No description provided for @attnAccepted.
  ///
  /// In ru, this message translates to:
  /// **'Принято'**
  String get attnAccepted;

  /// No description provided for @attnCheckedClose.
  ///
  /// In ru, this message translates to:
  /// **'Я проверил, закрыть'**
  String get attnCheckedClose;

  /// No description provided for @attnClosedUnchanged.
  ///
  /// In ru, this message translates to:
  /// **'Закрыто, файлы не менялись'**
  String get attnClosedUnchanged;

  /// No description provided for @settingsLookTitle.
  ///
  /// In ru, this message translates to:
  /// **'Оформление'**
  String get settingsLookTitle;

  /// No description provided for @settingsLookSub.
  ///
  /// In ru, this message translates to:
  /// **'Тема, поверхности, текст и анимации'**
  String get settingsLookSub;

  /// No description provided for @settingsLookSection.
  ///
  /// In ru, this message translates to:
  /// **'Вид'**
  String get settingsLookSection;

  /// No description provided for @settingsSurfacesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Поверхности'**
  String get settingsSurfacesTitle;

  /// No description provided for @settingsSurfacesSolid.
  ///
  /// In ru, this message translates to:
  /// **'Обычные'**
  String get settingsSurfacesSolid;

  /// No description provided for @settingsSurfacesSub.
  ///
  /// In ru, this message translates to:
  /// **'Полупрозрачное стекло или плотные панели'**
  String get settingsSurfacesSub;

  /// No description provided for @settingsAnimationsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Анимации'**
  String get settingsAnimationsTitle;

  /// No description provided for @settingsAnimationsSub.
  ///
  /// In ru, this message translates to:
  /// **'Переходы, полёт фото, живой фон'**
  String get settingsAnimationsSub;

  /// No description provided for @settingsAnimationsOff.
  ///
  /// In ru, this message translates to:
  /// **'Интерфейс без движения'**
  String get settingsAnimationsOff;

  /// No description provided for @settingsFormatIconsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Иконки форматов'**
  String get settingsFormatIconsTitle;

  /// No description provided for @settingsFormatIconsColor.
  ///
  /// In ru, this message translates to:
  /// **'Цветные'**
  String get settingsFormatIconsColor;

  /// No description provided for @settingsFormatIconsMono.
  ///
  /// In ru, this message translates to:
  /// **'Монохромные'**
  String get settingsFormatIconsMono;

  /// No description provided for @settingsResetLookTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сбросить оформление'**
  String get settingsResetLookTitle;

  /// No description provided for @settingsResetLookSub.
  ///
  /// In ru, this message translates to:
  /// **'Тема, текст, стекло и анимации по умолчанию'**
  String get settingsResetLookSub;

  /// No description provided for @settingsHomeSub.
  ///
  /// In ru, this message translates to:
  /// **'Память, приватность и история'**
  String get settingsHomeSub;

  /// No description provided for @settingsStorageMotionTitle.
  ///
  /// In ru, this message translates to:
  /// **'Анимация файлов на шкале'**
  String get settingsStorageMotionTitle;

  /// No description provided for @settingsStorageMotionSub.
  ///
  /// In ru, this message translates to:
  /// **'Насыпаются при каждом заходе на Главную'**
  String get settingsStorageMotionSub;

  /// No description provided for @settingsStorageMotionOff.
  ///
  /// In ru, this message translates to:
  /// **'Статично: файлы лежат ровными рядами'**
  String get settingsStorageMotionOff;

  /// No description provided for @settingsHistoryPrivacySection.
  ///
  /// In ru, this message translates to:
  /// **'История и приватность'**
  String get settingsHistoryPrivacySection;

  /// No description provided for @settingsHideRecentTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скрывать названия недавних'**
  String get settingsHideRecentTitle;

  /// No description provided for @settingsHideRecentSub.
  ///
  /// In ru, this message translates to:
  /// **'Имена скрыты под •••••••• (синхронно с глазиком на главной)'**
  String get settingsHideRecentSub;

  /// No description provided for @settingsHideRecentOff.
  ///
  /// In ru, this message translates to:
  /// **'Названия недавних файлов видны'**
  String get settingsHideRecentOff;

  /// No description provided for @settingsKeepRecentTitle.
  ///
  /// In ru, this message translates to:
  /// **'Запоминать недавние файлы'**
  String get settingsKeepRecentTitle;

  /// No description provided for @settingsKeepRecentSub.
  ///
  /// In ru, this message translates to:
  /// **'Содержимое зашифрованных папок не запоминается'**
  String get settingsKeepRecentSub;

  /// No description provided for @settingsKeepRecentOff.
  ///
  /// In ru, this message translates to:
  /// **'Недавние файлы не сохраняются'**
  String get settingsKeepRecentOff;

  /// No description provided for @settingsClearHistoryTitle.
  ///
  /// In ru, this message translates to:
  /// **'Очистить историю'**
  String get settingsClearHistoryTitle;

  /// No description provided for @settingsClearHistorySub.
  ///
  /// In ru, this message translates to:
  /// **'Сами файлы не меняются'**
  String get settingsClearHistorySub;

  /// No description provided for @settingsResetHomeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сбросить главную'**
  String get settingsResetHomeTitle;

  /// No description provided for @settingsResetHomeSub.
  ///
  /// In ru, this message translates to:
  /// **'Настройки главной по умолчанию'**
  String get settingsResetHomeSub;

  /// No description provided for @settingsFilesSub.
  ///
  /// In ru, this message translates to:
  /// **'Вид списка, порядок и удаление'**
  String get settingsFilesSub;

  /// No description provided for @settingsDefaultViewTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вид по умолчанию'**
  String get settingsDefaultViewTitle;

  /// No description provided for @settingsViewList.
  ///
  /// In ru, this message translates to:
  /// **'Список'**
  String get settingsViewList;

  /// No description provided for @settingsViewGrid.
  ///
  /// In ru, this message translates to:
  /// **'Сетка'**
  String get settingsViewGrid;

  /// No description provided for @settingsDensityTitle.
  ///
  /// In ru, this message translates to:
  /// **'Плотность'**
  String get settingsDensityTitle;

  /// No description provided for @settingsDensityCompact.
  ///
  /// In ru, this message translates to:
  /// **'Компактно'**
  String get settingsDensityCompact;

  /// No description provided for @settingsDensityComfortable.
  ///
  /// In ru, this message translates to:
  /// **'Комфортно'**
  String get settingsDensityComfortable;

  /// No description provided for @settingsThumbnailsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Миниатюры'**
  String get settingsThumbnailsTitle;

  /// No description provided for @settingsThumbnailsSub.
  ///
  /// In ru, this message translates to:
  /// **'Превью фото и кадры видео'**
  String get settingsThumbnailsSub;

  /// No description provided for @settingsThumbnailsOff.
  ///
  /// In ru, this message translates to:
  /// **'Только значки форматов'**
  String get settingsThumbnailsOff;

  /// No description provided for @settingsHiddenFilesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скрытые файлы'**
  String get settingsHiddenFilesTitle;

  /// No description provided for @settingsHiddenFilesSub.
  ///
  /// In ru, this message translates to:
  /// **'Показываются файлы с точкой в начале имени'**
  String get settingsHiddenFilesSub;

  /// No description provided for @settingsHiddenFilesOff.
  ///
  /// In ru, this message translates to:
  /// **'Файлы с точкой не видны'**
  String get settingsHiddenFilesOff;

  /// No description provided for @settingsFoldersFirstTitle.
  ///
  /// In ru, this message translates to:
  /// **'Папки сверху'**
  String get settingsFoldersFirstTitle;

  /// No description provided for @settingsMediaSub.
  ///
  /// In ru, this message translates to:
  /// **'Галерея и просмотр'**
  String get settingsMediaSub;

  /// No description provided for @settingsGallerySection.
  ///
  /// In ru, this message translates to:
  /// **'Галерея'**
  String get settingsGallerySection;

  /// No description provided for @settingsPhotosPerRowTitle.
  ///
  /// In ru, this message translates to:
  /// **'Фото в ряд'**
  String get settingsPhotosPerRowTitle;

  /// No description provided for @settingsPhotosPerRowSub.
  ///
  /// In ru, this message translates to:
  /// **'На телефоне'**
  String get settingsPhotosPerRowSub;

  /// No description provided for @settingsViewingSection.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр'**
  String get settingsViewingSection;

  /// No description provided for @settingsMuteVideosSub.
  ///
  /// In ru, this message translates to:
  /// **'Звук включается вручную'**
  String get settingsMuteVideosSub;

  /// No description provided for @settingsMuteVideosOff.
  ///
  /// In ru, this message translates to:
  /// **'Видео открывается со звуком'**
  String get settingsMuteVideosOff;

  /// No description provided for @settingsPhotoInfoTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сведения о снимке'**
  String get settingsPhotoInfoTitle;

  /// No description provided for @settingsPhotoInfoSub.
  ///
  /// In ru, this message translates to:
  /// **'Размер, разрешение и папка под фото'**
  String get settingsPhotoInfoSub;

  /// No description provided for @settingsPhotoInfoOff.
  ///
  /// In ru, this message translates to:
  /// **'Только фото'**
  String get settingsPhotoInfoOff;

  /// No description provided for @settingsSecurityTitle.
  ///
  /// In ru, this message translates to:
  /// **'Безопасность'**
  String get settingsSecurityTitle;

  /// No description provided for @settingsSecuritySub.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка, вход и экран'**
  String get settingsSecuritySub;

  /// No description provided for @settingsAutolockSub.
  ///
  /// In ru, this message translates to:
  /// **'Без действий в приложении'**
  String get settingsAutolockSub;

  /// No description provided for @settingsLockOnHideSub.
  ///
  /// In ru, this message translates to:
  /// **'Вход и зашифрованные папки закрываются сразу'**
  String get settingsLockOnHideSub;

  /// No description provided for @settingsLockOnHideOff.
  ///
  /// In ru, this message translates to:
  /// **'Закрываются по автоблокировке'**
  String get settingsLockOnHideOff;

  /// No description provided for @settingsScreenshotsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скриншоты и запись экрана'**
  String get settingsScreenshotsTitle;

  /// No description provided for @settingsScreenshotsSub.
  ///
  /// In ru, this message translates to:
  /// **'Разрешены на обычных экранах'**
  String get settingsScreenshotsSub;

  /// No description provided for @settingsScreenshotsOff.
  ///
  /// In ru, this message translates to:
  /// **'Запрещены во всём приложении'**
  String get settingsScreenshotsOff;

  /// No description provided for @settingsHideRecentsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скрывать в недавних приложениях'**
  String get settingsHideRecentsTitle;

  /// No description provided for @settingsHideRecentsSub.
  ///
  /// In ru, this message translates to:
  /// **'Вместо содержимого — пустой экран'**
  String get settingsHideRecentsSub;

  /// No description provided for @settingsPlacesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Места и подключения'**
  String get settingsPlacesTitle;

  /// No description provided for @settingsPlacesSub.
  ///
  /// In ru, this message translates to:
  /// **'Накопители и свой сервер'**
  String get settingsPlacesSub;

  /// No description provided for @settingsDrivesSection.
  ///
  /// In ru, this message translates to:
  /// **'Накопители'**
  String get settingsDrivesSection;

  /// No description provided for @settingsNetworkSection.
  ///
  /// In ru, this message translates to:
  /// **'Сеть'**
  String get settingsNetworkSection;

  /// No description provided for @settingsAccessSection.
  ///
  /// In ru, this message translates to:
  /// **'Доступ'**
  String get settingsAccessSection;

  /// No description provided for @settingsSystemSub.
  ///
  /// In ru, this message translates to:
  /// **'Язык и отклик'**
  String get settingsSystemSub;

  /// No description provided for @settingsHapticsSection.
  ///
  /// In ru, this message translates to:
  /// **'Отклик'**
  String get settingsHapticsSection;

  /// No description provided for @settingsHapticsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Тактильный отклик'**
  String get settingsHapticsTitle;

  /// No description provided for @settingsHapticsSub.
  ///
  /// In ru, this message translates to:
  /// **'Если поддерживается устройством'**
  String get settingsHapticsSub;

  /// No description provided for @settingsTestHapticsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Проверить отклик'**
  String get settingsTestHapticsTitle;

  /// No description provided for @settingsTestHapticsSub.
  ///
  /// In ru, this message translates to:
  /// **'Нажатие, успех и ошибка'**
  String get settingsTestHapticsSub;

  /// No description provided for @toolDiagnosticsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Диагностика'**
  String get toolDiagnosticsTitle;

  /// No description provided for @settingsDiagnosticsSub.
  ///
  /// In ru, this message translates to:
  /// **'Состояние ядра, ключей и отчёт'**
  String get settingsDiagnosticsSub;

  /// No description provided for @toolFormatsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Форматы файлов'**
  String get toolFormatsTitle;

  /// No description provided for @settingsFormatsSub.
  ///
  /// In ru, this message translates to:
  /// **'Встроенные просмотрщики'**
  String get settingsFormatsSub;

  /// No description provided for @settingsOtherSection.
  ///
  /// In ru, this message translates to:
  /// **'Прочее'**
  String get settingsOtherSection;

  /// No description provided for @settingsTourTitle.
  ///
  /// In ru, this message translates to:
  /// **'Знакомство с разделами'**
  String get settingsTourTitle;

  /// No description provided for @settingsTourSub.
  ///
  /// In ru, this message translates to:
  /// **'Короткий тур по приложению'**
  String get settingsTourSub;

  /// No description provided for @settingsSetupWizardTitle.
  ///
  /// In ru, this message translates to:
  /// **'Первоначальная настройка'**
  String get settingsSetupWizardTitle;

  /// No description provided for @settingsSetupWizardSub.
  ///
  /// In ru, this message translates to:
  /// **'Пройти заново'**
  String get settingsSetupWizardSub;

  /// No description provided for @settingsAboutTitle.
  ///
  /// In ru, this message translates to:
  /// **'О приложении'**
  String get settingsAboutTitle;

  /// No description provided for @settingsAboutSub.
  ///
  /// In ru, this message translates to:
  /// **'Версия, диагностика, лицензии'**
  String get settingsAboutSub;

  /// No description provided for @settingsVersionTitle.
  ///
  /// In ru, this message translates to:
  /// **'Версия'**
  String get settingsVersionTitle;

  /// No description provided for @settingsSigningKeyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Ключ подписи'**
  String get settingsSigningKeyTitle;

  /// No description provided for @settingsLicensesSection.
  ///
  /// In ru, this message translates to:
  /// **'Лицензии'**
  String get settingsLicensesSection;

  /// No description provided for @settingsAppLicenseTitle.
  ///
  /// In ru, this message translates to:
  /// **'Лицензия приложения'**
  String get settingsAppLicenseTitle;

  /// No description provided for @settingsAppLicenseSub.
  ///
  /// In ru, this message translates to:
  /// **'GNU AGPL 3.0 или новее'**
  String get settingsAppLicenseSub;

  /// No description provided for @settingsThirdPartySub.
  ///
  /// In ru, this message translates to:
  /// **'Библиотеки интерфейса, ядра Rust, PDFium и OCR'**
  String get settingsThirdPartySub;

  /// No description provided for @settingsPrivacyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Обработка данных'**
  String get settingsPrivacyTitle;

  /// No description provided for @settingsPrivacySub.
  ///
  /// In ru, this message translates to:
  /// **'Без аналитики и рекламы'**
  String get settingsPrivacySub;

  /// No description provided for @settingsSupportSection.
  ///
  /// In ru, this message translates to:
  /// **'Поддержка'**
  String get settingsSupportSection;

  /// No description provided for @settingsSourceCodeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Исходный код'**
  String get settingsSourceCodeTitle;

  /// No description provided for @settingsSourceCodeSub.
  ///
  /// In ru, this message translates to:
  /// **'Репозиторий на GitHub'**
  String get settingsSourceCodeSub;

  /// No description provided for @settingsReportBugTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сообщить об ошибке'**
  String get settingsReportBugTitle;

  /// No description provided for @settingsReportBugSub.
  ///
  /// In ru, this message translates to:
  /// **'Отчёт диагностики, без личных данных'**
  String get settingsReportBugSub;

  /// No description provided for @settingsLookResetNotice.
  ///
  /// In ru, this message translates to:
  /// **'Оформление сброшено'**
  String get settingsLookResetNotice;

  /// No description provided for @settingsRecentForgottenNotice.
  ///
  /// In ru, this message translates to:
  /// **'Недавние файлы забыты'**
  String get settingsRecentForgottenNotice;

  /// No description provided for @settingsHomeResetNotice.
  ///
  /// In ru, this message translates to:
  /// **'Главная как по умолчанию'**
  String get settingsHomeResetNotice;

  /// No description provided for @settingsHapticsTestNotice.
  ///
  /// In ru, this message translates to:
  /// **'Нажатие, успех, ошибка'**
  String get settingsHapticsTestNotice;

  /// No description provided for @settingsHapticsOffNotice.
  ///
  /// In ru, this message translates to:
  /// **'Отклик выключен выше'**
  String get settingsHapticsOffNotice;

  /// No description provided for @settingsCoreLabel.
  ///
  /// In ru, this message translates to:
  /// **'Ядро'**
  String get settingsCoreLabel;

  /// No description provided for @settingsCoreValue.
  ///
  /// In ru, this message translates to:
  /// **'Rust, работает на этом устройстве'**
  String get settingsCoreValue;

  /// No description provided for @settingsPlatformLabel.
  ///
  /// In ru, this message translates to:
  /// **'Платформа'**
  String get settingsPlatformLabel;

  /// No description provided for @settingsSigningKeyNote.
  ///
  /// In ru, this message translates to:
  /// **'Сверьте с отпечатком в настройках Android → Приложения → Paranoic, чтобы убедиться, что сборка подлинная.'**
  String get settingsSigningKeyNote;

  /// No description provided for @settingsLicenseUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Текст лицензии недоступен'**
  String get settingsLicenseUnavailable;

  /// No description provided for @settingsPrivacyLocalTitle.
  ///
  /// In ru, this message translates to:
  /// **'Файлы, пароли и ключи не покидают устройство'**
  String get settingsPrivacyLocalTitle;

  /// No description provided for @settingsPrivacyNetworkBody.
  ///
  /// In ru, this message translates to:
  /// **'Только то, что вы подключили сами: серверы, передача по локальной сети'**
  String get settingsPrivacyNetworkBody;

  /// No description provided for @settingsAnalyticsLabel.
  ///
  /// In ru, this message translates to:
  /// **'Аналитика'**
  String get settingsAnalyticsLabel;

  /// No description provided for @settingsAnalyticsBody.
  ///
  /// In ru, this message translates to:
  /// **'Нет: ни счётчиков, ни рекламы, ни отчётов без спроса'**
  String get settingsAnalyticsBody;

  /// No description provided for @settingsSourceCopied.
  ///
  /// In ru, this message translates to:
  /// **'Ссылка на исходный код скопирована'**
  String get settingsSourceCopied;

  /// No description provided for @settingsBugLinkCopied.
  ///
  /// In ru, this message translates to:
  /// **'Ссылка на страницу ошибок скопирована. Приложите отчёт из Диагностики'**
  String get settingsBugLinkCopied;

  /// No description provided for @commonCopyAction.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать'**
  String get commonCopyAction;

  /// No description provided for @commonCopied.
  ///
  /// In ru, this message translates to:
  /// **'Скопировано'**
  String get commonCopied;

  /// No description provided for @settingsRevokePermsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Отозвать все разрешения'**
  String get settingsRevokePermsTitle;

  /// No description provided for @settingsRevokePermsSub.
  ///
  /// In ru, this message translates to:
  /// **'Приложение продолжит работать с «Папкой приложения»'**
  String get settingsRevokePermsSub;

  /// No description provided for @settingsRevokeStepCamera.
  ///
  /// In ru, this message translates to:
  /// **'1. Камера'**
  String get settingsRevokeStepCamera;

  /// No description provided for @settingsRevokeStepCameraSub.
  ///
  /// In ru, this message translates to:
  /// **'Снимается сразу после закрытия приложения'**
  String get settingsRevokeStepCameraSub;

  /// No description provided for @settingsCameraNotGranted.
  ///
  /// In ru, this message translates to:
  /// **'Камера не была разрешена'**
  String get settingsCameraNotGranted;

  /// No description provided for @settingsCameraWillRevoke.
  ///
  /// In ru, this message translates to:
  /// **'Камера будет отозвана, когда приложение закроется'**
  String get settingsCameraWillRevoke;

  /// No description provided for @settingsRevokeStepAllFiles.
  ///
  /// In ru, this message translates to:
  /// **'2. Доступ ко всем файлам'**
  String get settingsRevokeStepAllFiles;

  /// No description provided for @settingsAllFilesAlreadyOff.
  ///
  /// In ru, this message translates to:
  /// **'Уже не разрешён'**
  String get settingsAllFilesAlreadyOff;

  /// No description provided for @settingsAllFilesToggleNote.
  ///
  /// In ru, this message translates to:
  /// **'Выключите переключатель на странице Android'**
  String get settingsAllFilesToggleNote;

  /// No description provided for @settingsRevokeStepOther.
  ///
  /// In ru, this message translates to:
  /// **'3. Всё остальное'**
  String get settingsRevokeStepOther;

  /// No description provided for @settingsAndroidAppPageSub.
  ///
  /// In ru, this message translates to:
  /// **'Страница приложения в настройках Android'**
  String get settingsAndroidAppPageSub;

  /// No description provided for @settingsRevokeAndroidNote.
  ///
  /// In ru, this message translates to:
  /// **'Android не даёт приложению самому снять «Доступ ко всем файлам»: это делается только в системных настройках.'**
  String get settingsRevokeAndroidNote;

  /// No description provided for @settingsDesktopAccessNote.
  ///
  /// In ru, this message translates to:
  /// **'На компьютере приложение видит свою папку и папки, которые вы подключили в Файлах.'**
  String get settingsDesktopAccessNote;

  /// No description provided for @settingsAllFilesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Доступ ко всем файлам'**
  String get settingsAllFilesTitle;

  /// No description provided for @settingsAllFilesOffSub.
  ///
  /// In ru, this message translates to:
  /// **'Не разрешён: видна только «Папка приложения»'**
  String get settingsAllFilesOffSub;

  /// No description provided for @settingsAllFilesOnSub.
  ///
  /// In ru, this message translates to:
  /// **'Разрешён: память, SD-карта и USB, включая фото и видео'**
  String get settingsAllFilesOnSub;

  /// No description provided for @settingsCameraAskedOnScan.
  ///
  /// In ru, this message translates to:
  /// **'Спрашивается при первом сканировании кода передачи'**
  String get settingsCameraAskedOnScan;

  /// No description provided for @settingsGrantInAndroid.
  ///
  /// In ru, this message translates to:
  /// **'Разрешить в настройках Android'**
  String get settingsGrantInAndroid;

  /// No description provided for @settingsChangeInAndroid.
  ///
  /// In ru, this message translates to:
  /// **'Изменить в настройках Android'**
  String get settingsChangeInAndroid;

  /// No description provided for @settingsAndroidSinglePermNote.
  ///
  /// In ru, this message translates to:
  /// **'Android выдаёт файловому менеджеру одно разрешение на всё: отдельного запроса на фото нет. Файлы не покидают устройство.'**
  String get settingsAndroidSinglePermNote;

  /// No description provided for @settingsExcludedFoldersTitle.
  ///
  /// In ru, this message translates to:
  /// **'Исключённые папки'**
  String get settingsExcludedFoldersTitle;

  /// No description provided for @settingsExcludedFoldersNone.
  ///
  /// In ru, this message translates to:
  /// **'Показываются все папки с медиа'**
  String get settingsExcludedFoldersNone;

  /// No description provided for @settingsExcludedRestored.
  ///
  /// In ru, this message translates to:
  /// **'Все папки снова видны в Медиа'**
  String get settingsExcludedRestored;

  /// No description provided for @settingsExcludedConfigureHint.
  ///
  /// In ru, this message translates to:
  /// **'Настраивается кнопкой сортировки в разделе «Медиа».'**
  String get settingsExcludedConfigureHint;

  /// No description provided for @settingsAppSignInTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вход в приложение'**
  String get settingsAppSignInTitle;

  /// No description provided for @settingsCloudSub.
  ///
  /// In ru, this message translates to:
  /// **'WebDAV, Nextcloud, домашний NAS'**
  String get settingsCloudSub;

  /// No description provided for @commonNoneLower.
  ///
  /// In ru, this message translates to:
  /// **'нет'**
  String get commonNoneLower;

  /// No description provided for @settingsThemeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Тема'**
  String get settingsThemeTitle;

  /// No description provided for @settingsTextSizeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Размер текста'**
  String get settingsTextSizeTitle;

  /// No description provided for @settingsBlurTitle.
  ///
  /// In ru, this message translates to:
  /// **'Размытие стекла'**
  String get settingsBlurTitle;

  /// No description provided for @settingsBlurClear.
  ///
  /// In ru, this message translates to:
  /// **'прозрачно'**
  String get settingsBlurClear;

  /// No description provided for @settingsSearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Найти настройку'**
  String get settingsSearchHint;

  /// No description provided for @settingsNoMatches.
  ///
  /// In ru, this message translates to:
  /// **'Совпадений нет'**
  String get settingsNoMatches;

  /// No description provided for @settingsTryAnotherWord.
  ///
  /// In ru, this message translates to:
  /// **'Попробуй другое слово'**
  String get settingsTryAnotherWord;

  /// No description provided for @toolsCreateInOpenFolder.
  ///
  /// In ru, this message translates to:
  /// **'В папке, открытой в Файлах: {folder}'**
  String toolsCreateInOpenFolder(Object folder);

  /// No description provided for @trashDeletedForever.
  ///
  /// In ru, this message translates to:
  /// **'Удалён навсегда'**
  String get trashDeletedForever;

  /// No description provided for @toolsFormatsSub.
  ///
  /// In ru, this message translates to:
  /// **'Встроенное открытие файлов'**
  String get toolsFormatsSub;

  /// No description provided for @toolsFormatsImages.
  ///
  /// In ru, this message translates to:
  /// **'Изображения'**
  String get toolsFormatsImages;

  /// No description provided for @toolsFormatsImagesSub.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр и листание по папке'**
  String get toolsFormatsImagesSub;

  /// No description provided for @toolsFormatsPlayback.
  ///
  /// In ru, this message translates to:
  /// **'Воспроизведение'**
  String get toolsFormatsPlayback;

  /// No description provided for @toolsFormatsPdfSub.
  ///
  /// In ru, this message translates to:
  /// **'Страницы и поиск по тексту'**
  String get toolsFormatsPdfSub;

  /// No description provided for @toolsFormatsOfficeBooks.
  ///
  /// In ru, this message translates to:
  /// **'Office и книги'**
  String get toolsFormatsOfficeBooks;

  /// No description provided for @toolsFormatsTextMd.
  ///
  /// In ru, this message translates to:
  /// **'Текст и Markdown'**
  String get toolsFormatsTextMd;

  /// No description provided for @toolsFormatsTextMdSub.
  ///
  /// In ru, this message translates to:
  /// **'Правка и поиск; предпросмотр Markdown'**
  String get toolsFormatsTextMdSub;

  /// No description provided for @toolsFormatsArchivesSub.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр содержимого и извлечение в новую папку'**
  String get toolsFormatsArchivesSub;

  /// No description provided for @toolsStorageAnalysisTitle.
  ///
  /// In ru, this message translates to:
  /// **'Очистка'**
  String get toolsStorageAnalysisTitle;

  /// No description provided for @toolsStorageUsedTotal.
  ///
  /// In ru, this message translates to:
  /// **'{used} из {total} ГБ занято'**
  String toolsStorageUsedTotal(Object used, Object total);

  /// No description provided for @toolsFindDuplicatesAction.
  ///
  /// In ru, this message translates to:
  /// **'Найти дубликаты и крупные файлы'**
  String get toolsFindDuplicatesAction;

  /// No description provided for @toolsLargeFoldersTitle.
  ///
  /// In ru, this message translates to:
  /// **'Крупные папки'**
  String get toolsLargeFoldersTitle;

  /// No description provided for @toolsNoFolderDataTitle.
  ///
  /// In ru, this message translates to:
  /// **'Нет данных о папках'**
  String get toolsNoFolderDataTitle;

  /// No description provided for @toolsNoFolderDataSub.
  ///
  /// In ru, this message translates to:
  /// **'Сводка учитывает доступные места.'**
  String get toolsNoFolderDataSub;

  /// No description provided for @toolsPartialFolderSummary.
  ///
  /// In ru, this message translates to:
  /// **'Часть папок не вошла в сводку.'**
  String get toolsPartialFolderSummary;

  /// No description provided for @toolsSearchSub.
  ///
  /// In ru, this message translates to:
  /// **'Во всех местах, кроме зашифрованных папок'**
  String get toolsSearchSub;

  /// No description provided for @toolsSearchInputHint.
  ///
  /// In ru, this message translates to:
  /// **'Имя или расширение'**
  String get toolsSearchInputHint;

  /// No description provided for @toolsSearchEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Поиск по именам'**
  String get toolsSearchEmptyTitle;

  /// No description provided for @toolsSearchEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Во всех подключённых местах. История запросов не хранится.'**
  String get toolsSearchEmptySub;

  /// No description provided for @toolsSearchNoHitsSub.
  ///
  /// In ru, this message translates to:
  /// **'Даже здесь. Попробуйте другое слово.'**
  String get toolsSearchNoHitsSub;

  /// No description provided for @toolsSearchFoundCount.
  ///
  /// In ru, this message translates to:
  /// **'Найдено: {count}'**
  String toolsSearchFoundCount(Object count);

  /// No description provided for @cleanupAnalysisFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось проанализировать память'**
  String get cleanupAnalysisFailed;

  /// No description provided for @cleanupWhereTitle.
  ///
  /// In ru, this message translates to:
  /// **'Где анализировать'**
  String get cleanupWhereTitle;

  /// No description provided for @cleanupGpsStart.
  ///
  /// In ru, this message translates to:
  /// **'Создаём чистые копии без GPS: 0 из {total}…'**
  String cleanupGpsStart(Object total);

  /// No description provided for @cleanupGpsPartial.
  ///
  /// In ru, this message translates to:
  /// **'Очищено копий: {ok} из {total}'**
  String cleanupGpsPartial(Object ok, Object total);

  /// No description provided for @cleanupGpsDone.
  ///
  /// In ru, this message translates to:
  /// **'Готовы чистые копии без GPS: {count} · оригиналы не изменены'**
  String cleanupGpsDone(Object count);

  /// No description provided for @cleanupInRoot.
  ///
  /// In ru, this message translates to:
  /// **'в корне'**
  String get cleanupInRoot;

  /// No description provided for @cleanupTitle.
  ///
  /// In ru, this message translates to:
  /// **'Дубли и крупные файлы'**
  String get cleanupTitle;

  /// No description provided for @cleanupClearSelection.
  ///
  /// In ru, this message translates to:
  /// **'Снять ({count})'**
  String cleanupClearSelection(Object count);

  /// No description provided for @cleanupCleaning.
  ///
  /// In ru, this message translates to:
  /// **'Очистка…'**
  String get cleanupCleaning;

  /// No description provided for @cleanupGpsCopiesAction.
  ///
  /// In ru, this message translates to:
  /// **'Копии без GPS'**
  String get cleanupGpsCopiesAction;

  /// No description provided for @cleanupDeleting.
  ///
  /// In ru, this message translates to:
  /// **'Удаление…'**
  String get cleanupDeleting;

  /// No description provided for @cleanupDeleteSize.
  ///
  /// In ru, this message translates to:
  /// **'Удалить · {size}'**
  String cleanupDeleteSize(Object size);

  /// No description provided for @cleanupScanning.
  ///
  /// In ru, this message translates to:
  /// **'Анализируем память, дубликаты и метаданные GPS…'**
  String get cleanupScanning;

  /// No description provided for @cleanupUnavailableTitle.
  ///
  /// In ru, this message translates to:
  /// **'Анализ недоступен'**
  String get cleanupUnavailableTitle;

  /// No description provided for @cleanupUnavailableSub.
  ///
  /// In ru, this message translates to:
  /// **'Выберите место на устройстве кнопкой сверху.'**
  String get cleanupUnavailableSub;

  /// No description provided for @cleanupTabOverview.
  ///
  /// In ru, this message translates to:
  /// **'Обзор'**
  String get cleanupTabOverview;

  /// No description provided for @cleanupTabDuplicates.
  ///
  /// In ru, this message translates to:
  /// **'Дубли ({count})'**
  String cleanupTabDuplicates(Object count);

  /// No description provided for @cleanupTabLarge.
  ///
  /// In ru, this message translates to:
  /// **'Крупные ({count})'**
  String cleanupTabLarge(Object count);

  /// No description provided for @cleanupTabScreenshots.
  ///
  /// In ru, this message translates to:
  /// **'Скриншоты ({count})'**
  String cleanupTabScreenshots(Object count);

  /// No description provided for @cleanupTabDownloads.
  ///
  /// In ru, this message translates to:
  /// **'Загрузки ({count})'**
  String cleanupTabDownloads(Object count);

  /// No description provided for @cleanupScanStats.
  ///
  /// In ru, this message translates to:
  /// **'Проверено {count} файлов за {ms} мс · зашифрованные папки не тронуты'**
  String cleanupScanStats(Object count, Object ms);

  /// No description provided for @cleanupPrivacySection.
  ///
  /// In ru, this message translates to:
  /// **'Приватная гигиена'**
  String get cleanupPrivacySection;

  /// No description provided for @cleanupGpsPhotosTitle.
  ///
  /// In ru, this message translates to:
  /// **'Фото с координатами GPS'**
  String get cleanupGpsPhotosTitle;

  /// No description provided for @cleanupGpsNoneSub.
  ///
  /// In ru, this message translates to:
  /// **'В последних снимках GPS-метки не найдены'**
  String get cleanupGpsNoneSub;

  /// No description provided for @cleanupGpsFoundSub.
  ///
  /// In ru, this message translates to:
  /// **'Найдено снимков: {count} · можно сделать чистые копии'**
  String cleanupGpsFoundSub(Object count);

  /// No description provided for @cleanupScreenshotsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скриншоты'**
  String get cleanupScreenshotsTitle;

  /// No description provided for @cleanupScreenshotsNone.
  ///
  /// In ru, this message translates to:
  /// **'Скриншотов нет'**
  String get cleanupScreenshotsNone;

  /// No description provided for @cleanupScreenshotsSub.
  ///
  /// In ru, this message translates to:
  /// **'{count} снимков · {size} (переписки, чеки, коды)'**
  String cleanupScreenshotsSub(Object count, Object size);

  /// No description provided for @cleanupMemorySection.
  ///
  /// In ru, this message translates to:
  /// **'Очистка памяти'**
  String get cleanupMemorySection;

  /// No description provided for @cleanupDupsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Точные дубликаты (SHA-256)'**
  String get cleanupDupsTitle;

  /// No description provided for @cleanupDupsNone.
  ///
  /// In ru, this message translates to:
  /// **'Копии не найдены'**
  String get cleanupDupsNone;

  /// No description provided for @cleanupDupsFoundSub.
  ///
  /// In ru, this message translates to:
  /// **'Групп: {count} · лишнее {size}'**
  String cleanupDupsFoundSub(Object count, Object size);

  /// No description provided for @cleanupLargeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Крупные файлы (от 30 МБ)'**
  String get cleanupLargeTitle;

  /// No description provided for @cleanupLargeNone.
  ///
  /// In ru, this message translates to:
  /// **'Крупных файлов нет'**
  String get cleanupLargeNone;

  /// No description provided for @cleanupItemsAndSize.
  ///
  /// In ru, this message translates to:
  /// **'{count} объектов · {size}'**
  String cleanupItemsAndSize(Object count, Object size);

  /// No description provided for @cleanupApksTitle.
  ///
  /// In ru, this message translates to:
  /// **'Установочные APK'**
  String get cleanupApksTitle;

  /// No description provided for @cleanupApksNone.
  ///
  /// In ru, this message translates to:
  /// **'Забытых установщиков нет'**
  String get cleanupApksNone;

  /// No description provided for @cleanupFilesAndSize.
  ///
  /// In ru, this message translates to:
  /// **'{count} файлов · {size}'**
  String cleanupFilesAndSize(Object count, Object size);

  /// No description provided for @cleanupOldDownloadsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Старые загрузки и временные файлы'**
  String get cleanupOldDownloadsTitle;

  /// No description provided for @cleanupCleanShort.
  ///
  /// In ru, this message translates to:
  /// **'Чисто'**
  String get cleanupCleanShort;

  /// No description provided for @cleanupSafetyNote.
  ///
  /// In ru, this message translates to:
  /// **'Безопасно: Paranoic не заходит в зашифрованные папки и никогда не удаляет файлы без вашего выбора.'**
  String get cleanupSafetyNote;

  /// No description provided for @cleanupGpsHeader.
  ///
  /// In ru, this message translates to:
  /// **'Фото с GPS-метками ({count})'**
  String cleanupGpsHeader(Object count);

  /// No description provided for @commonUnselectAll.
  ///
  /// In ru, this message translates to:
  /// **'снять все'**
  String get commonUnselectAll;

  /// No description provided for @commonSelectAll.
  ///
  /// In ru, this message translates to:
  /// **'выбрать все'**
  String get commonSelectAll;

  /// No description provided for @cleanupGpsEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'GPS-утечек не найдено'**
  String get cleanupGpsEmptyTitle;

  /// No description provided for @cleanupGpsEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Последние снимки не содержат геокоординат.'**
  String get cleanupGpsEmptySub;

  /// No description provided for @cleanupGpsTip.
  ///
  /// In ru, this message translates to:
  /// **'Выберите фото и нажмите «Копии без GPS» — создадутся чистые копии без координат и модели камеры.'**
  String get cleanupGpsTip;

  /// No description provided for @cleanupDupsHeader.
  ///
  /// In ru, this message translates to:
  /// **'Точные дубликаты ({count} групп)'**
  String cleanupDupsHeader(Object count);

  /// No description provided for @cleanupSelectDuplicates.
  ///
  /// In ru, this message translates to:
  /// **'выбрать копии'**
  String get cleanupSelectDuplicates;

  /// No description provided for @cleanupDupsEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Дубликатов нет'**
  String get cleanupDupsEmptyTitle;

  /// No description provided for @cleanupDupsEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Повторяющиеся файлы не найдены.'**
  String get cleanupDupsEmptySub;

  /// No description provided for @cleanupDupGroupHeader.
  ///
  /// In ru, this message translates to:
  /// **'Группа {num} · {count} × {size}'**
  String cleanupDupGroupHeader(Object num, Object count, Object size);

  /// No description provided for @cleanupLargeEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы меньше 30 МБ.'**
  String get cleanupLargeEmptySub;

  /// No description provided for @cleanupApksEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'APK-файлы не найдены'**
  String get cleanupApksEmptyTitle;

  /// No description provided for @cleanupApksEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'После установки приложения .apk обычно можно удалить.'**
  String get cleanupApksEmptySub;

  /// No description provided for @cleanupScreenshotsEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Папка скриншотов чиста.'**
  String get cleanupScreenshotsEmptySub;

  /// No description provided for @cleanupDownloadsEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Загрузки и мусор чисты'**
  String get cleanupDownloadsEmptyTitle;

  /// No description provided for @cleanupDownloadsEmptySub.
  ///
  /// In ru, this message translates to:
  /// **'Нет старых загрузок старше 30 дней и временных файлов.'**
  String get cleanupDownloadsEmptySub;

  /// No description provided for @cleanupFallbackDupsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Копии одного файла'**
  String get cleanupFallbackDupsTitle;

  /// No description provided for @cleanupFallbackNone.
  ///
  /// In ru, this message translates to:
  /// **'Не найдены'**
  String get cleanupFallbackNone;

  /// No description provided for @cleanupFallbackLargeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Крупные файлы'**
  String get cleanupFallbackLargeTitle;

  /// No description provided for @cleanupFallbackLargeNone.
  ///
  /// In ru, this message translates to:
  /// **'Нет крупных файлов'**
  String get cleanupFallbackLargeNone;

  /// No description provided for @cleanupFallbackCopiesSection.
  ///
  /// In ru, this message translates to:
  /// **'Копии'**
  String get cleanupFallbackCopiesSection;

  /// No description provided for @cleanupSelectExtras.
  ///
  /// In ru, this message translates to:
  /// **'выбрать лишние'**
  String get cleanupSelectExtras;

  /// No description provided for @transferKeyCopied.
  ///
  /// In ru, this message translates to:
  /// **'Ключ скопирован'**
  String get transferKeyCopied;

  /// No description provided for @transferNoLan.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось показать код: нет подключения к локальной сети.'**
  String get transferNoLan;

  /// No description provided for @transferCodeExpectsFiles.
  ///
  /// In ru, this message translates to:
  /// **'Этот код ждёт файлы. Выберите их в Файлах и откройте «Передача» оттуда.'**
  String get transferCodeExpectsFiles;

  /// No description provided for @transferBothSending.
  ///
  /// In ru, this message translates to:
  /// **'Этот код тоже отправляет файлы. Одно устройство отправляет, другое принимает.'**
  String get transferBothSending;

  /// No description provided for @transferBadCode.
  ///
  /// In ru, this message translates to:
  /// **'Код не подошёл. Отсканируйте его ещё раз.'**
  String get transferBadCode;

  /// No description provided for @transferOtherCodeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Код другого устройства'**
  String get transferOtherCodeTitle;

  /// No description provided for @transferPasteCodeSub.
  ///
  /// In ru, this message translates to:
  /// **'Вставьте текст кода'**
  String get transferPasteCodeSub;

  /// No description provided for @commonFromClipboard.
  ///
  /// In ru, this message translates to:
  /// **'Из буфера'**
  String get commonFromClipboard;

  /// No description provided for @transferConnectAction.
  ///
  /// In ru, this message translates to:
  /// **'Подключиться'**
  String get transferConnectAction;

  /// No description provided for @transferWaitingPeer.
  ///
  /// In ru, this message translates to:
  /// **'Ждём другое устройство…'**
  String get transferWaitingPeer;

  /// No description provided for @transferSending.
  ///
  /// In ru, this message translates to:
  /// **'Передаём…'**
  String get transferSending;

  /// No description provided for @transferSendingFile.
  ///
  /// In ru, this message translates to:
  /// **'Передаём · {file}'**
  String transferSendingFile(Object file);

  /// No description provided for @transferDoneCount.
  ///
  /// In ru, this message translates to:
  /// **'Готово: {count}'**
  String transferDoneCount(Object count);

  /// No description provided for @transferAcceptPrompt.
  ///
  /// In ru, this message translates to:
  /// **'Принять {count} файлов ({size})?'**
  String transferAcceptPrompt(Object count, Object size);

  /// No description provided for @transferAuthFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не прошла проверка подлинности: код не от того устройства'**
  String get transferAuthFailed;

  /// No description provided for @transferTimeout.
  ///
  /// In ru, this message translates to:
  /// **'Время ожидания вышло'**
  String get transferTimeout;

  /// No description provided for @transferPeerDeclined.
  ///
  /// In ru, this message translates to:
  /// **'Другое устройство отказалось'**
  String get transferPeerDeclined;

  /// No description provided for @transferFileCorrupt.
  ///
  /// In ru, this message translates to:
  /// **'Файл пришёл повреждённым и не сохранён'**
  String get transferFileCorrupt;

  /// No description provided for @transferNoNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Нет связи по сети'**
  String get transferNoNetwork;

  /// No description provided for @transferStorageError.
  ///
  /// In ru, this message translates to:
  /// **'Недостаточно места или ошибка сохранения'**
  String get transferStorageError;

  /// No description provided for @transferTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Слишком большой объём'**
  String get transferTooLarge;

  /// No description provided for @transferInvalidCode.
  ///
  /// In ru, this message translates to:
  /// **'Неверный код'**
  String get transferInvalidCode;

  /// No description provided for @commonFailedShort.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось'**
  String get commonFailedShort;

  /// No description provided for @transferSendCount.
  ///
  /// In ru, this message translates to:
  /// **'Отправить: {count}'**
  String transferSendCount(Object count);

  /// No description provided for @transferReceiveInto.
  ///
  /// In ru, this message translates to:
  /// **'Принять в «{folder}»'**
  String transferReceiveInto(Object folder);

  /// No description provided for @transferScanOnReceiver.
  ///
  /// In ru, this message translates to:
  /// **'Отсканируйте этот код на устройстве, которое примет файлы.'**
  String get transferScanOnReceiver;

  /// No description provided for @transferScanOnSender.
  ///
  /// In ru, this message translates to:
  /// **'Отсканируйте этот код на устройстве, с которого отправляете.'**
  String get transferScanOnSender;

  /// No description provided for @transferCopyKey.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать ключ'**
  String get transferCopyKey;

  /// No description provided for @transferHintSender.
  ///
  /// In ru, this message translates to:
  /// **'Покажите код получателю или отсканируйте его код.'**
  String get transferHintSender;

  /// No description provided for @transferHintReceiver.
  ///
  /// In ru, this message translates to:
  /// **'Покажите код отправителю или отсканируйте его код.'**
  String get transferHintReceiver;

  /// No description provided for @transferShowCode.
  ///
  /// In ru, this message translates to:
  /// **'Показать код'**
  String get transferShowCode;

  /// No description provided for @transferScanCode.
  ///
  /// In ru, this message translates to:
  /// **'Сканировать код'**
  String get transferScanCode;

  /// No description provided for @transferPasteCode.
  ///
  /// In ru, this message translates to:
  /// **'Вставить код'**
  String get transferPasteCode;

  /// No description provided for @transferPasteKeyText.
  ///
  /// In ru, this message translates to:
  /// **'Вставить ключ текстом'**
  String get transferPasteKeyText;

  /// No description provided for @commonAccept.
  ///
  /// In ru, this message translates to:
  /// **'Принять'**
  String get commonAccept;

  /// No description provided for @commonDecline.
  ///
  /// In ru, this message translates to:
  /// **'Отклонить'**
  String get commonDecline;

  /// No description provided for @transferFilesProgress.
  ///
  /// In ru, this message translates to:
  /// **'Файлов: {done} из {total}'**
  String transferFilesProgress(Object done, Object total);

  /// No description provided for @cameraUnavailableNote.
  ///
  /// In ru, this message translates to:
  /// **'Камера недоступна. Разрешите доступ к камере в настройках Android.'**
  String get cameraUnavailableNote;

  /// No description provided for @transferPointAtQr.
  ///
  /// In ru, this message translates to:
  /// **'Наведите на код Paranoic'**
  String get transferPointAtQr;

  /// No description provided for @scannerProcessPhotoFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось обработать фото в сканере'**
  String get scannerProcessPhotoFailed;

  /// No description provided for @scannerPreviewFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось собрать превью страницы'**
  String get scannerPreviewFailed;

  /// No description provided for @scannerAddPageTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавить страницу'**
  String get scannerAddPageTitle;

  /// No description provided for @scannerTakePhotoSub.
  ///
  /// In ru, this message translates to:
  /// **'Снимок страницы'**
  String get scannerTakePhotoSub;

  /// No description provided for @scannerFromFilesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Из файлов'**
  String get scannerFromFilesTitle;

  /// No description provided for @scannerFromFilesSub.
  ///
  /// In ru, this message translates to:
  /// **'Готовые фото документа'**
  String get scannerFromFilesSub;

  /// No description provided for @scannerFromPhoneTitle.
  ///
  /// In ru, this message translates to:
  /// **'С телефона'**
  String get scannerFromPhoneTitle;

  /// No description provided for @scannerFromPhoneSub.
  ///
  /// In ru, this message translates to:
  /// **'Отсканируйте телефоном — PDF придёт сюда'**
  String get scannerFromPhoneSub;

  /// No description provided for @scannerNeedPage.
  ///
  /// In ru, this message translates to:
  /// **'Сначала добавьте хотя бы одну страницу'**
  String get scannerNeedPage;

  /// No description provided for @scannerRemoveFailedPages.
  ///
  /// In ru, this message translates to:
  /// **'Удалите страницы с ошибкой перед сохранением'**
  String get scannerRemoveFailedPages;

  /// No description provided for @scannerWaitProcessing.
  ///
  /// In ru, this message translates to:
  /// **'Подождите, страница ещё обрабатывается'**
  String get scannerWaitProcessing;

  /// No description provided for @scannerFilenameTemplate.
  ///
  /// In ru, this message translates to:
  /// **'Скан {y}-{m}-{d} {h}-{min}-{s}.pdf'**
  String scannerFilenameTemplate(
    Object y,
    Object m,
    Object d,
    Object h,
    Object min,
    Object s,
  );

  /// No description provided for @commonSaved.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено'**
  String get commonSaved;

  /// No description provided for @scannerSavePdfFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить PDF-скан'**
  String get scannerSavePdfFailed;

  /// No description provided for @scannerNeedDeviceFolder.
  ///
  /// In ru, this message translates to:
  /// **'Откройте в Файлах папку на устройстве («Папка приложения» для сканов не используется).'**
  String get scannerNeedDeviceFolder;

  /// No description provided for @scannerSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Снимки в PDF · {pages} стр. · в «{folder}»'**
  String scannerSubtitle(Object pages, Object folder);

  /// No description provided for @scannerShotAction.
  ///
  /// In ru, this message translates to:
  /// **'Снимок'**
  String get scannerShotAction;

  /// No description provided for @scannerFilterColor.
  ///
  /// In ru, this message translates to:
  /// **'Цвет'**
  String get scannerFilterColor;

  /// No description provided for @scannerFilterGray.
  ///
  /// In ru, this message translates to:
  /// **'Серый'**
  String get scannerFilterGray;

  /// No description provided for @scannerFilterBw.
  ///
  /// In ru, this message translates to:
  /// **'Ч/Б'**
  String get scannerFilterBw;

  /// No description provided for @scannerEmptyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Добавьте страницу'**
  String get scannerEmptyTitle;

  /// No description provided for @scannerEmptyCameraSub.
  ///
  /// In ru, this message translates to:
  /// **'Снимите документ — края листа найдутся сами'**
  String get scannerEmptyCameraSub;

  /// No description provided for @scannerEmptyNoCameraSub.
  ///
  /// In ru, this message translates to:
  /// **'Фото документа из файлов или со сканирования телефоном'**
  String get scannerEmptyNoCameraSub;

  /// No description provided for @scannerPageFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось обработать'**
  String get scannerPageFailed;

  /// No description provided for @scannerPrivacyNote.
  ///
  /// In ru, this message translates to:
  /// **'Фото страниц остаются в памяти и не сохраняются; на диск пишется только PDF.'**
  String get scannerPrivacyNote;

  /// No description provided for @scannerCaptureRetry.
  ///
  /// In ru, this message translates to:
  /// **'Снимок не получился, попробуйте ещё раз.'**
  String get scannerCaptureRetry;

  /// No description provided for @scannerPointAtDoc.
  ///
  /// In ru, this message translates to:
  /// **'Наведите на документ'**
  String get scannerPointAtDoc;

  /// No description provided for @archivesCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Создать архив'**
  String get archivesCreateTitle;

  /// No description provided for @archivesCreatedNamed.
  ///
  /// In ru, this message translates to:
  /// **'Создан архив «{name}»'**
  String archivesCreatedNamed(Object name);

  /// No description provided for @archivesExtractWhereTitle.
  ///
  /// In ru, this message translates to:
  /// **'Куда распаковать'**
  String get archivesExtractWhereTitle;

  /// No description provided for @archivesExtractHere.
  ///
  /// In ru, this message translates to:
  /// **'Распаковать сюда'**
  String get archivesExtractHere;

  /// No description provided for @archivesExtractedNamed.
  ///
  /// In ru, this message translates to:
  /// **'Распаковано в «{name}»'**
  String archivesExtractedNamed(Object name);

  /// No description provided for @archivesPasswordProtectedHint.
  ///
  /// In ru, this message translates to:
  /// **'Архив с паролем — откройте его для ввода пароля'**
  String get archivesPasswordProtectedHint;

  /// No description provided for @archivesExtractFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось распаковать архив'**
  String get archivesExtractFailed;

  /// No description provided for @archivesExtractEllipsis.
  ///
  /// In ru, this message translates to:
  /// **'Распаковать…'**
  String get archivesExtractEllipsis;

  /// No description provided for @archivesWhatToPack.
  ///
  /// In ru, this message translates to:
  /// **'Что упаковать'**
  String get archivesWhatToPack;

  /// No description provided for @archivesEnterName.
  ///
  /// In ru, this message translates to:
  /// **'Введите имя архива.'**
  String get archivesEnterName;

  /// No description provided for @archivesCreateFailedShort.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось создать архив'**
  String get archivesCreateFailedShort;

  /// No description provided for @archivesNameTaken.
  ///
  /// In ru, this message translates to:
  /// **'Такое имя уже занято.'**
  String get archivesNameTaken;

  /// No description provided for @archivesWeakPassword.
  ///
  /// In ru, this message translates to:
  /// **'Пароль слишком простой.'**
  String get archivesWeakPassword;

  /// No description provided for @archivesCreateFailedDetail.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось создать архив. Проверьте доступ и размер выбранных файлов.'**
  String get archivesCreateFailedDetail;

  /// No description provided for @archivesNameHint.
  ///
  /// In ru, this message translates to:
  /// **'Имя архива'**
  String get archivesNameHint;

  /// No description provided for @archivesOptionalPassword.
  ///
  /// In ru, this message translates to:
  /// **'Пароль (необязательно)'**
  String get archivesOptionalPassword;

  /// No description provided for @commonCreating.
  ///
  /// In ru, this message translates to:
  /// **'Создаётся…'**
  String get commonCreating;

  /// No description provided for @fileCheckHashCopied.
  ///
  /// In ru, this message translates to:
  /// **'Хеш скопирован'**
  String get fileCheckHashCopied;

  /// No description provided for @fileCheckCopyHash.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать хеш'**
  String get fileCheckCopyHash;

  /// No description provided for @newTextMdTitle.
  ///
  /// In ru, this message translates to:
  /// **'Заметка Markdown'**
  String get newTextMdTitle;

  /// No description provided for @newTextMdTemplate.
  ///
  /// In ru, this message translates to:
  /// **'# Заметка\n\n'**
  String get newTextMdTemplate;

  /// No description provided for @newTextCsvTitle.
  ///
  /// In ru, this message translates to:
  /// **'Таблица CSV'**
  String get newTextCsvTitle;

  /// No description provided for @newTextCsvTemplate.
  ///
  /// In ru, this message translates to:
  /// **'Столбец 1,Столбец 2\n'**
  String get newTextCsvTemplate;

  /// No description provided for @newTextHtmlTitle.
  ///
  /// In ru, this message translates to:
  /// **'Страница HTML'**
  String get newTextHtmlTitle;

  /// No description provided for @newTextHtmlTemplate.
  ///
  /// In ru, this message translates to:
  /// **'<!doctype html>\n<html lang=\"ru\">\n<head><meta charset=\"utf-8\"><title>Страница</title></head>\n<body>\n\n</body>\n</html>\n'**
  String get newTextHtmlTemplate;

  /// No description provided for @newTextCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Создать · {format}'**
  String newTextCreateTitle(Object format);

  /// No description provided for @newTextEnterFilename.
  ///
  /// In ru, this message translates to:
  /// **'Введите имя файла.'**
  String get newTextEnterFilename;

  /// No description provided for @newTextAllowedExts.
  ///
  /// In ru, this message translates to:
  /// **'Подходят: {exts}.'**
  String newTextAllowedExts(Object exts);

  /// No description provided for @newTextFileExists.
  ///
  /// In ru, this message translates to:
  /// **'Файл с таким именем уже существует.'**
  String get newTextFileExists;

  /// No description provided for @newTextCreateFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось создать файл. Проверьте имя и доступ к папке.'**
  String get newTextCreateFailed;

  /// No description provided for @newTextUntitled.
  ///
  /// In ru, this message translates to:
  /// **'Без имени.{ext}'**
  String newTextUntitled(Object ext);

  /// No description provided for @newTextCreateAndOpen.
  ///
  /// In ru, this message translates to:
  /// **'Создать и открыть'**
  String get newTextCreateAndOpen;

  /// No description provided for @diagGroupCrypto.
  ///
  /// In ru, this message translates to:
  /// **'Криптография'**
  String get diagGroupCrypto;

  /// No description provided for @diagGroupDeviceKey.
  ///
  /// In ru, this message translates to:
  /// **'Ключ устройства'**
  String get diagGroupDeviceKey;

  /// No description provided for @diagGroupProcess.
  ///
  /// In ru, this message translates to:
  /// **'Защита процесса'**
  String get diagGroupProcess;

  /// No description provided for @diagCheckDeviceKey.
  ///
  /// In ru, this message translates to:
  /// **'Запечатывание ключом устройства'**
  String get diagCheckDeviceKey;

  /// No description provided for @diagCheckJournalIntact.
  ///
  /// In ru, this message translates to:
  /// **'Целостность журнала'**
  String get diagCheckJournalIntact;

  /// No description provided for @diagCheckJournalSealed.
  ///
  /// In ru, this message translates to:
  /// **'Журнал запечатан'**
  String get diagCheckJournalSealed;

  /// No description provided for @diagCheckJournalUnfinished.
  ///
  /// In ru, this message translates to:
  /// **'Незавершённые операции'**
  String get diagCheckJournalUnfinished;

  /// No description provided for @diagCheckJournalAttention.
  ///
  /// In ru, this message translates to:
  /// **'Требуют внимания'**
  String get diagCheckJournalAttention;

  /// No description provided for @diagCheckConnected.
  ///
  /// In ru, this message translates to:
  /// **'Подключено'**
  String get diagCheckConnected;

  /// No description provided for @diagCheckWritable.
  ///
  /// In ru, this message translates to:
  /// **'Запись'**
  String get diagCheckWritable;

  /// No description provided for @diagCheckNoReplace.
  ///
  /// In ru, this message translates to:
  /// **'Запись без замены'**
  String get diagCheckNoReplace;

  /// No description provided for @diagCheckLeftovers.
  ///
  /// In ru, this message translates to:
  /// **'Остатки прерванных операций'**
  String get diagCheckLeftovers;

  /// No description provided for @diagCheckAppSpools.
  ///
  /// In ru, this message translates to:
  /// **'Временные файлы приложения'**
  String get diagCheckAppSpools;

  /// No description provided for @diagCheckNoCoreDumps.
  ///
  /// In ru, this message translates to:
  /// **'Без дампов памяти'**
  String get diagCheckNoCoreDumps;

  /// No description provided for @diagCheckNotDumpable.
  ///
  /// In ru, this message translates to:
  /// **'Память закрыта от других процессов'**
  String get diagCheckNotDumpable;

  /// No description provided for @diagCheckPdfWorker.
  ///
  /// In ru, this message translates to:
  /// **'Изолированный воркер документов'**
  String get diagCheckPdfWorker;

  /// No description provided for @diagCheckServerHttps.
  ///
  /// In ru, this message translates to:
  /// **'Защищённое соединение'**
  String get diagCheckServerHttps;

  /// No description provided for @diagCheckServerReachable.
  ///
  /// In ru, this message translates to:
  /// **'Сервер отвечает'**
  String get diagCheckServerReachable;

  /// No description provided for @diagCheckSelfTest.
  ///
  /// In ru, this message translates to:
  /// **'Самопроверка: {name}'**
  String diagCheckSelfTest(Object name);

  /// No description provided for @diagAttnWriteInterrupted.
  ///
  /// In ru, this message translates to:
  /// **'Операция была прервана во время записи (сбой или закрытие приложения)'**
  String get diagAttnWriteInterrupted;

  /// No description provided for @diagAttnOldVersionBackup.
  ///
  /// In ru, this message translates to:
  /// **'При замене файла старая версия сохранена в скрытой копии'**
  String get diagAttnOldVersionBackup;

  /// No description provided for @diagAttnTransferMidway.
  ///
  /// In ru, this message translates to:
  /// **'Операция с папкой или переносом остановилась на полпути'**
  String get diagAttnTransferMidway;

  /// No description provided for @diagAttnStagedPublish.
  ///
  /// In ru, this message translates to:
  /// **'Подготовленная публикация (корзина, архив или зашифрованная папка) не завершилась'**
  String get diagAttnStagedPublish;

  /// No description provided for @diagAttnAwaitingConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Операция ядра ожидает вашего подтверждения'**
  String get diagAttnAwaitingConfirm;

  /// No description provided for @diagClosedNoticesCount.
  ///
  /// In ru, this message translates to:
  /// **'Закрыто уведомлений: {count}'**
  String diagClosedNoticesCount(Object count);

  /// No description provided for @diagSelfTestFailed.
  ///
  /// In ru, this message translates to:
  /// **'Самопроверка не пройдена: {check}'**
  String diagSelfTestFailed(Object check);

  /// No description provided for @diagSelfTestCrash.
  ///
  /// In ru, this message translates to:
  /// **'Самопроверка ядра не выполнилась'**
  String get diagSelfTestCrash;

  /// No description provided for @diagFullReportCopied.
  ///
  /// In ru, this message translates to:
  /// **'Полный отчёт диагностики скопирован'**
  String get diagFullReportCopied;

  /// No description provided for @diagCopyReportFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось скопировать отчёт'**
  String get diagCopyReportFailed;

  /// No description provided for @diagReportSavedAt.
  ///
  /// In ru, this message translates to:
  /// **'Отчёт сохранён: {path}'**
  String diagReportSavedAt(Object path);

  /// No description provided for @diagSaveReportFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить отчёт в файл'**
  String get diagSaveReportFailed;

  /// No description provided for @diagLogsCleared.
  ///
  /// In ru, this message translates to:
  /// **'Журнал ошибок и отчёт ядра очищены'**
  String get diagLogsCleared;

  /// No description provided for @diagAndroidLayerError.
  ///
  /// In ru, this message translates to:
  /// **'Ошибка Android-слоя'**
  String get diagAndroidLayerError;

  /// No description provided for @diagScreenTitle.
  ///
  /// In ru, this message translates to:
  /// **'Диагностика и ошибки'**
  String get diagScreenTitle;

  /// No description provided for @diagSubAttentionAndErrors.
  ///
  /// In ru, this message translates to:
  /// **'Требуют внимания: {attn} · ошибок: {errs}'**
  String diagSubAttentionAndErrors(Object attn, Object errs);

  /// No description provided for @diagSubAttentionOnly.
  ///
  /// In ru, this message translates to:
  /// **'Требуют внимания: {attn}'**
  String diagSubAttentionOnly(Object attn);

  /// No description provided for @diagSubNoErrors.
  ///
  /// In ru, this message translates to:
  /// **'Ошибок в сессии не зафиксировано'**
  String get diagSubNoErrors;

  /// No description provided for @diagSubErrorsCount.
  ///
  /// In ru, this message translates to:
  /// **'Ошибок в сессии: {count}'**
  String diagSubErrorsCount(Object count);

  /// No description provided for @diagHeroErrors.
  ///
  /// In ru, this message translates to:
  /// **'Зафиксированы ошибки: {count}'**
  String diagHeroErrors(Object count);

  /// No description provided for @diagHeroAttention.
  ///
  /// In ru, this message translates to:
  /// **'Есть незакрытые уведомления: {count}'**
  String diagHeroAttention(Object count);

  /// No description provided for @diagHeroHealthy.
  ///
  /// In ru, this message translates to:
  /// **'Система работает штатно'**
  String get diagHeroHealthy;

  /// No description provided for @diagEnvFlutter.
  ///
  /// In ru, this message translates to:
  /// **'Среда: Flutter'**
  String get diagEnvFlutter;

  /// No description provided for @diagAllFilesOk.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы: OK'**
  String get diagAllFilesOk;

  /// No description provided for @diagNoFileAccess.
  ///
  /// In ru, this message translates to:
  /// **'Нет доступа к файлам'**
  String get diagNoFileAccess;

  /// No description provided for @diagRamUsage.
  ///
  /// In ru, this message translates to:
  /// **'RAM {used}/{max} МБ'**
  String diagRamUsage(Object used, Object max);

  /// No description provided for @diagAttentionSection.
  ///
  /// In ru, this message translates to:
  /// **'Требуют внимания ({count})'**
  String diagAttentionSection(Object count);

  /// No description provided for @diagDismissAll.
  ///
  /// In ru, this message translates to:
  /// **'закрыть все'**
  String get diagDismissAll;

  /// No description provided for @diagCoreOperation.
  ///
  /// In ru, this message translates to:
  /// **'Операция ядра'**
  String get diagCoreOperation;

  /// No description provided for @diagPathLabel.
  ///
  /// In ru, this message translates to:
  /// **'Путь: {path}'**
  String diagPathLabel(Object path);

  /// No description provided for @diagNoticeDismissed.
  ///
  /// In ru, this message translates to:
  /// **'Уведомление закрыто'**
  String get diagNoticeDismissed;

  /// No description provided for @diagCopyReportAction.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать отчёт'**
  String get diagCopyReportAction;

  /// No description provided for @diagSavingProgress.
  ///
  /// In ru, this message translates to:
  /// **'Сохранение…'**
  String get diagSavingProgress;

  /// No description provided for @diagSaveTxtAction.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить .txt'**
  String get diagSaveTxtAction;

  /// No description provided for @diagClearAllAction.
  ///
  /// In ru, this message translates to:
  /// **'Очистить журнал и отчёт диагностики'**
  String get diagClearAllAction;

  /// No description provided for @diagErrorLogHeader.
  ///
  /// In ru, this message translates to:
  /// **'Журнал ошибок ({count})'**
  String diagErrorLogHeader(Object count);

  /// No description provided for @commonClearLower.
  ///
  /// In ru, this message translates to:
  /// **'очистить'**
  String get commonClearLower;

  /// No description provided for @diagFilterErrors.
  ///
  /// In ru, this message translates to:
  /// **'Ошибки'**
  String get diagFilterErrors;

  /// No description provided for @diagFilterCoreAndroid.
  ///
  /// In ru, this message translates to:
  /// **'Ядро / Android'**
  String get diagFilterCoreAndroid;

  /// No description provided for @diagFilterUiTools.
  ///
  /// In ru, this message translates to:
  /// **'UI / Инструменты'**
  String get diagFilterUiTools;

  /// No description provided for @diagLogEmptyNote.
  ///
  /// In ru, this message translates to:
  /// **'В этой категории ошибок нет. Любой сбой в интерфейсе, сканере, архивах, файлах или Android-слое появится здесь с кодом и подсказкой.'**
  String get diagLogEmptyNote;

  /// No description provided for @diagSelfTestTitle.
  ///
  /// In ru, this message translates to:
  /// **'Самопроверка ядра'**
  String get diagSelfTestTitle;

  /// No description provided for @diagSelfTestFailedCount.
  ///
  /// In ru, this message translates to:
  /// **'Ошибок: {count}'**
  String diagSelfTestFailedCount(Object count);

  /// No description provided for @diagSelfTestWarnCount.
  ///
  /// In ru, this message translates to:
  /// **'Предупреждений: {count}'**
  String diagSelfTestWarnCount(Object count);

  /// No description provided for @diagSelfTestAllPassed.
  ///
  /// In ru, this message translates to:
  /// **'Все проверки пройдены'**
  String get diagSelfTestAllPassed;

  /// No description provided for @diagAttentionAboveHint.
  ///
  /// In ru, this message translates to:
  /// **'Подробности и кнопка закрытия — выше в блоке «Требуют внимания»'**
  String get diagAttentionAboveHint;

  /// No description provided for @diagPlaceBadge.
  ///
  /// In ru, this message translates to:
  /// **'место'**
  String get diagPlaceBadge;

  /// No description provided for @diagBadgeWarn.
  ///
  /// In ru, this message translates to:
  /// **'внимание'**
  String get diagBadgeWarn;

  /// No description provided for @diagBadgeError.
  ///
  /// In ru, this message translates to:
  /// **'ошибка'**
  String get diagBadgeError;

  /// No description provided for @diagBadgeInfo.
  ///
  /// In ru, this message translates to:
  /// **'инфо'**
  String get diagBadgeInfo;

  /// No description provided for @diagRunChecksAction.
  ///
  /// In ru, this message translates to:
  /// **'Проверить ядро'**
  String get diagRunChecksAction;

  /// No description provided for @diagIncludeServersToggle.
  ///
  /// In ru, this message translates to:
  /// **'И серверы (сеть)'**
  String get diagIncludeServersToggle;

  /// No description provided for @diagHideReportText.
  ///
  /// In ru, this message translates to:
  /// **'Скрыть текст отчёта'**
  String get diagHideReportText;

  /// No description provided for @diagShowFullReport.
  ///
  /// In ru, this message translates to:
  /// **'Показать полный отчёт'**
  String get diagShowFullReport;

  /// No description provided for @diagPrivacyFooter.
  ///
  /// In ru, this message translates to:
  /// **'Приватность: в журнал и отчёт не попадают пароли, ключи, имена ваших файлов и содержимое. Данные хранятся только в оперативной памяти.'**
  String get diagPrivacyFooter;

  /// No description provided for @diagReportCause.
  ///
  /// In ru, this message translates to:
  /// **'  Причина: {summary}'**
  String diagReportCause(Object summary);

  /// No description provided for @diagReportDetail.
  ///
  /// In ru, this message translates to:
  /// **'  Детали: {detail}'**
  String diagReportDetail(Object detail);

  /// No description provided for @diagReportHint.
  ///
  /// In ru, this message translates to:
  /// **'  Подсказка: {hint}'**
  String diagReportHint(Object hint);

  /// No description provided for @diagReportStack.
  ///
  /// In ru, this message translates to:
  /// **'  Стек:\n{stack}'**
  String diagReportStack(Object stack);

  /// No description provided for @diagHintAllFilesPerm.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте разрешение «Доступ ко всем файлам» в Настройках Android.'**
  String get diagHintAllFilesPerm;

  /// No description provided for @diagHintNoSpace.
  ///
  /// In ru, this message translates to:
  /// **'Недостаточно свободного места на накопителе.'**
  String get diagHintNoSpace;

  /// No description provided for @diagHintWorkerLimit.
  ///
  /// In ru, this message translates to:
  /// **'Файл превышает безопасный лимит изолированного воркера (размер или разрешение).'**
  String get diagHintWorkerLimit;

  /// No description provided for @diagHintAlreadyExists.
  ///
  /// In ru, this message translates to:
  /// **'Объект с таким именем уже существует в этой папке.'**
  String get diagHintAlreadyExists;

  /// No description provided for @diagHintWrongPassword.
  ///
  /// In ru, this message translates to:
  /// **'Неверный пароль или файл защищён паролем.'**
  String get diagHintWrongPassword;

  /// No description provided for @diagHintTimeout.
  ///
  /// In ru, this message translates to:
  /// **'Операция заняла слишком много времени и была безопасно прервана.'**
  String get diagHintTimeout;

  /// No description provided for @diagHintNetwork.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте локальную сеть, адрес сервера и сертификат HTTPS.'**
  String get diagHintNetwork;

  /// No description provided for @diagUiRenderFail.
  ///
  /// In ru, this message translates to:
  /// **'Сбой отрисовки интерфейса ({library})'**
  String diagUiRenderFail(Object library);

  /// No description provided for @diagUncaughtAsync.
  ///
  /// In ru, this message translates to:
  /// **'Неперехваченная асинхронная ошибка'**
  String get diagUncaughtAsync;

  /// No description provided for @diagReportRecentErrors.
  ///
  /// In ru, this message translates to:
  /// **'Последние ошибки ({count}):'**
  String diagReportRecentErrors(Object count);

  /// No description provided for @diagReportLocalTime.
  ///
  /// In ru, this message translates to:
  /// **'Время (локальное): {time}'**
  String diagReportLocalTime(Object time);

  /// No description provided for @diagReportPlatform.
  ///
  /// In ru, this message translates to:
  /// **'Платформа: {platform}'**
  String diagReportPlatform(Object platform);

  /// No description provided for @diagReportSessionErrors.
  ///
  /// In ru, this message translates to:
  /// **'Ошибок в сессии (UI/App): {errors} (всего событий: {events})'**
  String diagReportSessionErrors(Object errors, Object events);

  /// No description provided for @diagReportAndroidSection.
  ///
  /// In ru, this message translates to:
  /// **'\n--- Устройство (Android) ---'**
  String get diagReportAndroidSection;

  /// No description provided for @diagReportModel.
  ///
  /// In ru, this message translates to:
  /// **'Модель: {manufacturer} {model} · Android {release} (SDK {sdk})'**
  String diagReportModel(
    Object manufacturer,
    Object model,
    Object release,
    Object sdk,
  );

  /// No description provided for @diagReportJvmHeap.
  ///
  /// In ru, this message translates to:
  /// **'JVM Heap: {used} / {max} МБ'**
  String diagReportJvmHeap(Object used, Object max);

  /// No description provided for @commonYesLower.
  ///
  /// In ru, this message translates to:
  /// **'да'**
  String get commonYesLower;

  /// No description provided for @diagReportHwKey.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный ключ (L1): {label} ({level})'**
  String diagReportHwKey(Object label, Object level);

  /// No description provided for @diagReportThreatProbe.
  ///
  /// In ru, this message translates to:
  /// **'ThreatProbe (L2): {level} · подпись={sig} · debug={debug} · hooks={hooks} · root={root}'**
  String diagReportThreatProbe(
    Object level,
    Object sig,
    Object debug,
    Object hooks,
    Object root,
  );

  /// No description provided for @diagReportAndroidErrors.
  ///
  /// In ru, this message translates to:
  /// **'\n--- Ошибки Android-слоя ({count}) ---'**
  String diagReportAndroidErrors(Object count);

  /// No description provided for @diagReportRustCore.
  ///
  /// In ru, this message translates to:
  /// **'\n--- Ядро Rust ---'**
  String get diagReportRustCore;

  /// No description provided for @diagReportCoreFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось получить отчёт ядра: {error}'**
  String diagReportCoreFailed(Object error);

  /// No description provided for @diagReportAppEvents.
  ///
  /// In ru, this message translates to:
  /// **'\n--- Журнал событий приложения ({count}) ---'**
  String diagReportAppEvents(Object count);

  /// No description provided for @diagReportNoEvents.
  ///
  /// In ru, this message translates to:
  /// **'Ошибок и событий пока нет.'**
  String get diagReportNoEvents;

  /// No description provided for @diagReportFooter.
  ///
  /// In ru, this message translates to:
  /// **'\n=== END OF REPORT (без паролей, ключей и имён файлов) ==='**
  String get diagReportFooter;

  /// No description provided for @deleteDefaultWarning.
  ///
  /// In ru, this message translates to:
  /// **'Объект будет удалён без возможности восстановления.'**
  String get deleteDefaultWarning;

  /// No description provided for @bioEnableTitle.
  ///
  /// In ru, this message translates to:
  /// **'Включить быстрый вход'**
  String get bioEnableTitle;

  /// No description provided for @bioSignInTitle.
  ///
  /// In ru, this message translates to:
  /// **'Войти в Paranoic'**
  String get bioSignInTitle;

  /// No description provided for @bioUsePassword.
  ///
  /// In ru, this message translates to:
  /// **'Использовать пароль'**
  String get bioUsePassword;

  /// No description provided for @noticeChannelName.
  ///
  /// In ru, this message translates to:
  /// **'Работа и открытые папки'**
  String get noticeChannelName;

  /// No description provided for @noticeChannelDesc.
  ///
  /// In ru, this message translates to:
  /// **'Идёт шифрование или копирование, открыта зашифрованная папка'**
  String get noticeChannelDesc;

  /// No description provided for @noticeOneOpen.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка открыта'**
  String get noticeOneOpen;

  /// No description provided for @noticeManyOpen.
  ///
  /// In ru, this message translates to:
  /// **'Открыто зашифрованных папок: {count}'**
  String noticeManyOpen(Object count);

  /// No description provided for @lockDeviceKeyUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Ключ устройства недоступен. Данные, скопированные с другого телефона, открыть нельзя.'**
  String get lockDeviceKeyUnavailable;

  /// No description provided for @vaultHeavyCostTitle.
  ///
  /// In ru, this message translates to:
  /// **'Тяжёлые параметры защиты'**
  String get vaultHeavyCostTitle;

  /// No description provided for @vaultHeavyCostSub.
  ///
  /// In ru, this message translates to:
  /// **'Открытие потребует больше памяти и времени'**
  String get vaultHeavyCostSub;

  /// No description provided for @vaultHeavyCostBody.
  ///
  /// In ru, this message translates to:
  /// **'Для проверки пароля этой папки потребуется около {memoryMb} МБ памяти и примерно {lowSec}–{highSec} с ({iterations} прох., потоков: {lanes}). Продолжить?'**
  String vaultHeavyCostBody(
    Object memoryMb,
    Object lowSec,
    Object highSec,
    Object iterations,
    Object lanes,
  );

  /// No description provided for @vaultHeavyCostTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Для открытия этой папки требуется больше памяти, чем доступно на этом устройстве.'**
  String get vaultHeavyCostTooLarge;

  /// No description provided for @encModeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Режим защиты'**
  String get encModeTitle;

  /// No description provided for @encModePasswordOnly.
  ///
  /// In ru, this message translates to:
  /// **'Только пароль'**
  String get encModePasswordOnly;

  /// No description provided for @encModeKeyAndPassword.
  ///
  /// In ru, this message translates to:
  /// **'Ключ + пароль'**
  String get encModeKeyAndPassword;

  /// No description provided for @encModePasswordOnlyWarn.
  ///
  /// In ru, this message translates to:
  /// **'Надёжность зависит только от сложности пароля. Простой пароль могут подобрать при копировании файла или папки.'**
  String get encModePasswordOnlyWarn;

  /// No description provided for @encModeKeyAndPasswordWarn.
  ///
  /// In ru, this message translates to:
  /// **'Для открытия нужны и ключ, и пароль одновременно. Если потерять файл-ключ или QR-карточку, доступ восстановить нельзя — храните ключ отдельно.'**
  String get encModeKeyAndPasswordWarn;

  /// No description provided for @keyCardTitle.
  ///
  /// In ru, this message translates to:
  /// **'Ключ защиты'**
  String get keyCardTitle;

  /// No description provided for @keyCardSub.
  ///
  /// In ru, this message translates to:
  /// **'Сохраните файл-ключ или распечатайте / сохраните QR-карточку отдельно'**
  String get keyCardSub;

  /// No description provided for @keyCardSaveFile.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить файл ключа (.key)'**
  String get keyCardSaveFile;

  /// No description provided for @keyCardSavedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Файл ключа сохранён'**
  String get keyCardSavedNotice;

  /// No description provided for @keyCardGenerateNew.
  ///
  /// In ru, this message translates to:
  /// **'Создать новый ключ'**
  String get keyCardGenerateNew;

  /// No description provided for @keyCardPickFile.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать файл ключа (.key)'**
  String get keyCardPickFile;

  /// No description provided for @keyCardPasteHint.
  ///
  /// In ru, this message translates to:
  /// **'Или вставьте код PRNKEY1:...'**
  String get keyCardPasteHint;

  /// No description provided for @keyCardLoaded.
  ///
  /// In ru, this message translates to:
  /// **'Ключ загружен'**
  String get keyCardLoaded;

  /// No description provided for @keyCardInvalid.
  ///
  /// In ru, this message translates to:
  /// **'Это не ключ Paranoic (нужен файл .key или QR-код PRNKEY1:).'**
  String get keyCardInvalid;

  /// No description provided for @keyCardRequired.
  ///
  /// In ru, this message translates to:
  /// **'Для открытия нужен файл ключа или QR-карточка.'**
  String get keyCardRequired;

  /// No description provided for @keyCardConfirmSaved.
  ///
  /// In ru, this message translates to:
  /// **'Я сохранил ключ отдельно'**
  String get keyCardConfirmSaved;

  /// No description provided for @keyCardPointAtQr.
  ///
  /// In ru, this message translates to:
  /// **'Наведите на QR-карточку ключа Paranoic'**
  String get keyCardPointAtQr;

  /// No description provided for @fileEncryptAction.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать файл'**
  String get fileEncryptAction;

  /// No description provided for @fileEncryptTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать файл'**
  String get fileEncryptTitle;

  /// No description provided for @fileEncryptSub.
  ///
  /// In ru, this message translates to:
  /// **'Формат Paranoic (.paranoic)'**
  String get fileEncryptSub;

  /// No description provided for @fileEncryptDeleteOriginal.
  ///
  /// In ru, this message translates to:
  /// **'Удалить оригинал'**
  String get fileEncryptDeleteOriginal;

  /// No description provided for @fileEncryptDeleteOriginalSub.
  ///
  /// In ru, this message translates to:
  /// **'Оригинал удалится только после проверки зашифрованной копии'**
  String get fileEncryptDeleteOriginalSub;

  /// No description provided for @fileEncryptButton.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать'**
  String get fileEncryptButton;

  /// No description provided for @fileEncryptedDeletedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Файл зашифрован: {name}. Оригинал удалён после проверки.'**
  String fileEncryptedDeletedNotice(Object name);

  /// No description provided for @fileEncryptedKeptNotice.
  ///
  /// In ru, this message translates to:
  /// **'Файл зашифрован: {name}. Оригинал оставлен.'**
  String fileEncryptedKeptNotice(Object name);

  /// No description provided for @fileEncryptedKeepWarnNotice.
  ///
  /// In ru, this message translates to:
  /// **'Файл зашифрован: {name}. Оригинал не удалось удалить — он оставлен.'**
  String fileEncryptedKeepWarnNotice(Object name);

  /// No description provided for @fileDecryptOpenTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованный файл'**
  String get fileDecryptOpenTitle;

  /// No description provided for @fileDecryptViewInMemory.
  ///
  /// In ru, this message translates to:
  /// **'Открыть просмотр (в памяти)'**
  String get fileDecryptViewInMemory;

  /// No description provided for @fileDecryptSaveCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить расшифрованную копию'**
  String get fileDecryptSaveCopy;

  /// No description provided for @fileDecryptCopySaved.
  ///
  /// In ru, this message translates to:
  /// **'Расшифрованная копия сохранена: {name}'**
  String fileDecryptCopySaved(Object name);

  /// No description provided for @fileDecryptClosedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Файл закрыт, ключи стёрты из памяти'**
  String get fileDecryptClosedNotice;

  /// No description provided for @cloudPasswordModeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Пароль сервера'**
  String get cloudPasswordModeTitle;

  /// No description provided for @cloudPasswordRemember.
  ///
  /// In ru, this message translates to:
  /// **'Запомнить'**
  String get cloudPasswordRemember;

  /// No description provided for @cloudPasswordAskEveryTime.
  ///
  /// In ru, this message translates to:
  /// **'Спрашивать каждый раз'**
  String get cloudPasswordAskEveryTime;

  /// No description provided for @cloudPasswordRememberNote.
  ///
  /// In ru, this message translates to:
  /// **'Пароль хранится запечатанным ключом телефона. При нажатии сервер подключается сразу.'**
  String get cloudPasswordRememberNote;

  /// No description provided for @cloudPasswordAskNote.
  ///
  /// In ru, this message translates to:
  /// **'Пароль не сохраняется на диск и стирается при блокировке или выходе.'**
  String get cloudPasswordAskNote;

  /// No description provided for @cloudTapToConnect.
  ///
  /// In ru, this message translates to:
  /// **'Нажмите для подключения'**
  String get cloudTapToConnect;

  /// No description provided for @cloudAskPasswordSub.
  ///
  /// In ru, this message translates to:
  /// **'Пароль не сохранён · нажмите для входа'**
  String get cloudAskPasswordSub;

  /// No description provided for @cloudOpenInFiles.
  ///
  /// In ru, this message translates to:
  /// **'Открыть в Файлах'**
  String get cloudOpenInFiles;

  /// No description provided for @cloudDisconnect.
  ///
  /// In ru, this message translates to:
  /// **'Отключить'**
  String get cloudDisconnect;

  /// No description provided for @cloudDisconnectSub.
  ///
  /// In ru, this message translates to:
  /// **'Разорвать соединение, не забывая сервер'**
  String get cloudDisconnectSub;

  /// No description provided for @cloudDisconnectedNotice.
  ///
  /// In ru, this message translates to:
  /// **'«{name}» отключён'**
  String cloudDisconnectedNotice(Object name);

  /// No description provided for @cloudDisconnectBusy.
  ///
  /// In ru, this message translates to:
  /// **'Нельзя отключить «{name}»: идёт передача файлов'**
  String cloudDisconnectBusy(Object name);

  /// No description provided for @cloudEnterPasswordTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вход на сервер'**
  String get cloudEnterPasswordTitle;

  /// No description provided for @cloudEnterPasswordSub.
  ///
  /// In ru, this message translates to:
  /// **'{label} · пользователь {user}'**
  String cloudEnterPasswordSub(Object label, Object user);

  /// No description provided for @cloudCertCustomTitle.
  ///
  /// In ru, this message translates to:
  /// **'Свой сертификат сервера'**
  String get cloudCertCustomTitle;

  /// No description provided for @cloudCertCustomSub.
  ///
  /// In ru, this message translates to:
  /// **'Сертификат не подписан публичным центром'**
  String get cloudCertCustomSub;

  /// No description provided for @cloudCertCustomBody.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте отпечаток SHA-256 на своём сервере {host}:{port}. Если вы подтвердите его, Paranoic запомнит именно этот сертификат и заблокирует соединение при любой его смене.'**
  String cloudCertCustomBody(Object host, Object port);

  /// No description provided for @cloudCertFingerprintLabel.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток SHA-256'**
  String get cloudCertFingerprintLabel;

  /// No description provided for @cloudCertTrustButton.
  ///
  /// In ru, this message translates to:
  /// **'Доверять этому сертификату'**
  String get cloudCertTrustButton;

  /// No description provided for @cloudCertPinnedLabel.
  ///
  /// In ru, this message translates to:
  /// **'Запомнен свой сертификат'**
  String get cloudCertPinnedLabel;

  /// No description provided for @cloudCertMismatchTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сертификат сервера изменился'**
  String get cloudCertMismatchTitle;

  /// No description provided for @cloudCertMismatchSub.
  ///
  /// In ru, this message translates to:
  /// **'Подключение заблокировано — возможен перехват'**
  String get cloudCertMismatchSub;

  /// No description provided for @cloudCertMismatchBody.
  ///
  /// In ru, this message translates to:
  /// **'Сервер «{label}» предъявил другой сертификат. Ни пароль, ни файлы не отправлены. Если вы сами не меняли сертификат на сервере, не подключайтесь — это может быть атака перехвата (MitM). Чтобы переподключиться к обновлённому серверу, сначала забудьте старую запись и проверьте новый отпечаток.'**
  String cloudCertMismatchBody(Object label);

  /// No description provided for @cloudCertExpectedLabel.
  ///
  /// In ru, this message translates to:
  /// **'Ожидался (запомненный)'**
  String get cloudCertExpectedLabel;

  /// No description provided for @cloudCertActualLabel.
  ///
  /// In ru, this message translates to:
  /// **'Предъявлен сервером сейчас'**
  String get cloudCertActualLabel;

  /// No description provided for @cloudSavedCount.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено: {count}'**
  String cloudSavedCount(Object count);

  /// No description provided for @deleteServerWarning.
  ///
  /// In ru, this message translates to:
  /// **'Файл попадёт в корзину на сервере.'**
  String get deleteServerWarning;

  /// No description provided for @secBoundsA11yProtectTitle.
  ///
  /// In ru, this message translates to:
  /// **'Защита экрана от спецвозможностей'**
  String get secBoundsA11yProtectTitle;

  /// No description provided for @secBoundsA11yProtectOn.
  ///
  /// In ru, this message translates to:
  /// **'Активна (ACCESSIBILITY_DATA_SENSITIVE) — сторонние службы не читают экран'**
  String get secBoundsA11yProtectOn;

  /// No description provided for @secBoundsA11yProtectOff.
  ///
  /// In ru, this message translates to:
  /// **'Не подтверждена на текущей платформе'**
  String get secBoundsA11yProtectOff;

  /// No description provided for @secBoundsOverlayProtectTitle.
  ///
  /// In ru, this message translates to:
  /// **'Защита от чужих наложений'**
  String get secBoundsOverlayProtectTitle;

  /// No description provided for @secBoundsOverlayProtectOn.
  ///
  /// In ru, this message translates to:
  /// **'Активна (setHideOverlayWindows) — сторонние окна поверх скрываются'**
  String get secBoundsOverlayProtectOn;

  /// No description provided for @secBoundsOverlayProtectOff.
  ///
  /// In ru, this message translates to:
  /// **'Не подтверждена на текущей платформе'**
  String get secBoundsOverlayProtectOff;

  /// No description provided for @secBoundsA11yServicesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Подозрительные службы спецвозможностей'**
  String get secBoundsA11yServicesTitle;

  /// No description provided for @secBoundsA11yServicesClean.
  ///
  /// In ru, this message translates to:
  /// **'Сторонние службы с доступом к экрану не активны'**
  String get secBoundsA11yServicesClean;

  /// No description provided for @secBoundsA11yServicesWarn.
  ///
  /// In ru, this message translates to:
  /// **'Обнаружено активных служб: {count} — нажмите для проверки в настройках'**
  String secBoundsA11yServicesWarn(Object count);

  /// No description provided for @secBoundsA11yWarnBannerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Активна сторонняя служба спецвозможностей'**
  String get secBoundsA11yWarnBannerTitle;

  /// No description provided for @secBoundsA11yWarnBannerBody.
  ///
  /// In ru, this message translates to:
  /// **'Приложение не блокируется, но сторонние службы с доступом к экрану или вводу могут перехватывать действия. Проверьте список и отключите лишние.'**
  String get secBoundsA11yWarnBannerBody;

  /// No description provided for @secBoundsA11yOpenSettings.
  ///
  /// In ru, this message translates to:
  /// **'Настройки спецвозможностей'**
  String get secBoundsA11yOpenSettings;

  /// No description provided for @secBoundsCapReadScreen.
  ///
  /// In ru, this message translates to:
  /// **'чтение экрана'**
  String get secBoundsCapReadScreen;

  /// No description provided for @secBoundsCapScreenshot.
  ///
  /// In ru, this message translates to:
  /// **'снимки экрана'**
  String get secBoundsCapScreenshot;

  /// No description provided for @secBoundsCapKeys.
  ///
  /// In ru, this message translates to:
  /// **'перехват клавиш'**
  String get secBoundsCapKeys;

  /// No description provided for @secBoundsCapGestures.
  ///
  /// In ru, this message translates to:
  /// **'жесты'**
  String get secBoundsCapGestures;

  /// No description provided for @viewerMetaTitle.
  ///
  /// In ru, this message translates to:
  /// **'Название'**
  String get viewerMetaTitle;

  /// No description provided for @viewerMetaPlace.
  ///
  /// In ru, this message translates to:
  /// **'Место'**
  String get viewerMetaPlace;

  /// No description provided for @viewerMetaPlaceHint.
  ///
  /// In ru, this message translates to:
  /// **'Город или координаты (52.52, 13.40)'**
  String get viewerMetaPlaceHint;

  /// No description provided for @viewerMetaSoftware.
  ///
  /// In ru, this message translates to:
  /// **'Программа'**
  String get viewerMetaSoftware;

  /// No description provided for @viewerMetaExtraTitle.
  ///
  /// In ru, this message translates to:
  /// **'Скрытые метаданные'**
  String get viewerMetaExtraTitle;

  /// No description provided for @viewerMetaExtraPresent.
  ///
  /// In ru, this message translates to:
  /// **'Есть XMP, миниатюра или служебные свойства'**
  String get viewerMetaExtraPresent;

  /// No description provided for @viewerMetaNone.
  ///
  /// In ru, this message translates to:
  /// **'Метаданные не обнаружены'**
  String get viewerMetaNone;

  /// No description provided for @viewerDocMetaAction.
  ///
  /// In ru, this message translates to:
  /// **'Метаданные'**
  String get viewerDocMetaAction;

  /// No description provided for @viewerDocMetaSub.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр, очистка или замена тегов новым файлом'**
  String get viewerDocMetaSub;

  /// No description provided for @scannerSaveInternal.
  ///
  /// In ru, this message translates to:
  /// **'В приложении · Сканы'**
  String get scannerSaveInternal;

  /// No description provided for @scannerSaveOpenFolder.
  ///
  /// In ru, this message translates to:
  /// **'Открытая папка ({folder})'**
  String scannerSaveOpenFolder(String folder);

  /// No description provided for @scannerSaveWhere.
  ///
  /// In ru, this message translates to:
  /// **'Куда сохранить'**
  String get scannerSaveWhere;

  /// No description provided for @scannerOcrToggle.
  ///
  /// In ru, this message translates to:
  /// **'Распознать текст (OCR)'**
  String get scannerOcrToggle;

  /// No description provided for @scannerOcrSub.
  ///
  /// In ru, this message translates to:
  /// **'Поиск по словам внутри сохранённого PDF · офлайн'**
  String get scannerOcrSub;

  /// No description provided for @scannerOcrLangAuto.
  ///
  /// In ru, this message translates to:
  /// **'Рус + Eng'**
  String get scannerOcrLangAuto;

  /// No description provided for @scannerOcrLangRu.
  ///
  /// In ru, this message translates to:
  /// **'Русский'**
  String get scannerOcrLangRu;

  /// No description provided for @scannerOcrLangEn.
  ///
  /// In ru, this message translates to:
  /// **'English'**
  String get scannerOcrLangEn;

  /// No description provided for @scannerOcrRunning.
  ///
  /// In ru, this message translates to:
  /// **'Распознаём текст: стр. {current} из {total}…'**
  String scannerOcrRunning(int current, int total);

  /// No description provided for @scannerOcrSummary.
  ///
  /// In ru, this message translates to:
  /// **'Текст распознан на {count} стр. — поиск по PDF работает'**
  String scannerOcrSummary(int count);

  /// No description provided for @scannerOcrUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'OCR недоступен на этом устройстве — PDF сохранён как скан'**
  String get scannerOcrUnavailable;

  /// No description provided for @scannerOcrEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Текст не обнаружен — PDF сохранён как скан'**
  String get scannerOcrEmpty;

  /// No description provided for @scannerViewText.
  ///
  /// In ru, this message translates to:
  /// **'Распознанный текст'**
  String get scannerViewText;

  /// No description provided for @viewerOcrPageAction.
  ///
  /// In ru, this message translates to:
  /// **'Распознать текст (OCR)'**
  String get viewerOcrPageAction;

  /// No description provided for @viewerOcrPageSub.
  ///
  /// In ru, this message translates to:
  /// **'Извлечь текст со страницы офлайн или сделать копию с поиском'**
  String get viewerOcrPageSub;

  /// No description provided for @viewerOcrRunning.
  ///
  /// In ru, this message translates to:
  /// **'Распознаём текст со страницы…'**
  String get viewerOcrRunning;

  /// No description provided for @viewerOcrTitle.
  ///
  /// In ru, this message translates to:
  /// **'Распознанный текст'**
  String get viewerOcrTitle;

  /// No description provided for @viewerOcrEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Текст на странице не распознан или OCR недоступен.'**
  String get viewerOcrEmpty;

  /// No description provided for @viewerOcrSaveSearchable.
  ///
  /// In ru, this message translates to:
  /// **'Сделать копию PDF с поиском'**
  String get viewerOcrSaveSearchable;

  /// No description provided for @viewerOcrBuildingPdf.
  ///
  /// In ru, this message translates to:
  /// **'Распознаём страницы ({current}/{total})…'**
  String viewerOcrBuildingPdf(int current, int total);

  /// No description provided for @viewerOcrSavedPdf.
  ///
  /// In ru, this message translates to:
  /// **'Сохранён PDF с поиском: {name}'**
  String viewerOcrSavedPdf(String name);

  /// No description provided for @documentsSearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Поиск по документам и сканам…'**
  String get documentsSearchHint;

  /// No description provided for @documentsSearchContentAction.
  ///
  /// In ru, this message translates to:
  /// **'Искать внутри PDF'**
  String get documentsSearchContentAction;

  /// No description provided for @documentsSearchingPdfs.
  ///
  /// In ru, this message translates to:
  /// **'Ищем текст в PDF ({done}/{total})…'**
  String documentsSearchingPdfs(int done, int total);

  /// No description provided for @documentsMatchPages.
  ///
  /// In ru, this message translates to:
  /// **'Найдено в тексте · стр. {pages}'**
  String documentsMatchPages(String pages);

  /// No description provided for @documentsScanAction.
  ///
  /// In ru, this message translates to:
  /// **'Сканер'**
  String get documentsScanAction;

  /// No description provided for @safModeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Режим: только выбранные папки'**
  String get safModeTitle;

  /// No description provided for @safModeBody.
  ///
  /// In ru, this message translates to:
  /// **'Сейчас доступны внутренняя память приложения и папки, которые вы подключите сами. Без полного доступа недоступны: общая галерея телефона, поиск по всей памяти, разбивка шкалы по видам файлов и автоподключение флешек.'**
  String get safModeBody;

  /// No description provided for @safConnectAction.
  ///
  /// In ru, this message translates to:
  /// **'+ Подключить папку'**
  String get safConnectAction;

  /// No description provided for @safFullAccessAction.
  ///
  /// In ru, this message translates to:
  /// **'Полный доступ в настройках'**
  String get safFullAccessAction;

  /// No description provided for @safConnectedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Папка «{name}» подключена через SAF'**
  String safConnectedNotice(String name);

  /// No description provided for @safPartialCleanupNote.
  ///
  /// In ru, this message translates to:
  /// **'Частичный доступ: проверка идёт только во внутренней памяти приложения и подключённых папках.'**
  String get safPartialCleanupNote;

  /// No description provided for @homeStoragePartialNote.
  ///
  /// In ru, this message translates to:
  /// **'Частичный доступ · только общий объём'**
  String get homeStoragePartialNote;

  /// No description provided for @homeStoragePhoneTab.
  ///
  /// In ru, this message translates to:
  /// **'Телефон'**
  String get homeStoragePhoneTab;

  /// No description provided for @homeStorageSdBadge.
  ///
  /// In ru, this message translates to:
  /// **'SD-карта'**
  String get homeStorageSdBadge;

  /// No description provided for @homeStorageUsbBadge.
  ///
  /// In ru, this message translates to:
  /// **'USB-накопитель'**
  String get homeStorageUsbBadge;

  /// No description provided for @filesFolderMenuTitle.
  ///
  /// In ru, this message translates to:
  /// **'Действия с папкой'**
  String get filesFolderMenuTitle;

  /// No description provided for @filesMenuGroupCreate.
  ///
  /// In ru, this message translates to:
  /// **'Создать'**
  String get filesMenuGroupCreate;

  /// No description provided for @filesMenuGroupView.
  ///
  /// In ru, this message translates to:
  /// **'Вид и выбор'**
  String get filesMenuGroupView;

  /// No description provided for @filesMenuGroupTools.
  ///
  /// In ru, this message translates to:
  /// **'Инструменты'**
  String get filesMenuGroupTools;

  /// No description provided for @filesMenuGroupOpen.
  ///
  /// In ru, this message translates to:
  /// **'Открыть'**
  String get filesMenuGroupOpen;

  /// No description provided for @filesMenuGroupOrganize.
  ///
  /// In ru, this message translates to:
  /// **'Действия'**
  String get filesMenuGroupOrganize;

  /// No description provided for @filesMenuGroupProtect.
  ///
  /// In ru, this message translates to:
  /// **'Защита и упаковка'**
  String get filesMenuGroupProtect;

  /// No description provided for @filesMenuGroupOther.
  ///
  /// In ru, this message translates to:
  /// **'Сведения и удаление'**
  String get filesMenuGroupOther;

  /// No description provided for @filesMenuSelectAll.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать всё'**
  String get filesMenuSelectAll;

  /// No description provided for @filesMenuClearSelection.
  ///
  /// In ru, this message translates to:
  /// **'Снять выделение'**
  String get filesMenuClearSelection;

  /// No description provided for @filesMenuRefresh.
  ///
  /// In ru, this message translates to:
  /// **'Обновить'**
  String get filesMenuRefresh;

  /// No description provided for @shareIncomingTitle.
  ///
  /// In ru, this message translates to:
  /// **'Получено через «Поделиться»'**
  String get shareIncomingTitle;

  /// No description provided for @shareIncomingCount.
  ///
  /// In ru, this message translates to:
  /// **'Файлов на проверку: {count}'**
  String shareIncomingCount(int count);

  /// No description provided for @shareIncomingChecking.
  ///
  /// In ru, this message translates to:
  /// **'Проверяем содержимое и безопасность…'**
  String get shareIncomingChecking;

  /// No description provided for @shareIncomingDestination.
  ///
  /// In ru, this message translates to:
  /// **'Куда сохранить'**
  String get shareIncomingDestination;

  /// No description provided for @shareIncomingChooseHere.
  ///
  /// In ru, this message translates to:
  /// **'Сохранять сюда'**
  String get shareIncomingChooseHere;

  /// No description provided for @shareIncomingSaveCount.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить ({count})'**
  String shareIncomingSaveCount(int count);

  /// No description provided for @shareIncomingSaving.
  ///
  /// In ru, this message translates to:
  /// **'Сохраняем…'**
  String get shareIncomingSaving;

  /// No description provided for @shareIncomingSaved.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено файлов: {count}'**
  String shareIncomingSaved(int count);

  /// No description provided for @shareIncomingImportFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось сохранить один из файлов'**
  String get shareIncomingImportFailed;

  /// No description provided for @shareVerdictOk.
  ///
  /// In ru, this message translates to:
  /// **'Проверено'**
  String get shareVerdictOk;

  /// No description provided for @shareVerdictWarning.
  ///
  /// In ru, this message translates to:
  /// **'Требует внимания'**
  String get shareVerdictWarning;

  /// No description provided for @shareVerdictBlocked.
  ///
  /// In ru, this message translates to:
  /// **'Заблокировано'**
  String get shareVerdictBlocked;

  /// No description provided for @shareIssueBidiSpoof.
  ///
  /// In ru, this message translates to:
  /// **'Скрытые символы подмены направления текста в имени — удалены'**
  String get shareIssueBidiSpoof;

  /// No description provided for @shareIssuePathName.
  ///
  /// In ru, this message translates to:
  /// **'Попытка выхода из папки в имени файла — имя очищено'**
  String get shareIssuePathName;

  /// No description provided for @shareIssueExtMismatch.
  ///
  /// In ru, this message translates to:
  /// **'Расширение файла не совпадает с реальным содержимым'**
  String get shareIssueExtMismatch;

  /// No description provided for @shareIssueExecutable.
  ///
  /// In ru, this message translates to:
  /// **'Исполняемый файл или скрипт'**
  String get shareIssueExecutable;

  /// No description provided for @shareIssueZipBomb.
  ///
  /// In ru, this message translates to:
  /// **'Обнаружена архивная бомба (слишком высокий размер при распаковке)'**
  String get shareIssueZipBomb;

  /// No description provided for @shareIssueArchiveTraversal.
  ///
  /// In ru, this message translates to:
  /// **'Архив содержит небезопасные пути («..») — импорт запрещён'**
  String get shareIssueArchiveTraversal;

  /// No description provided for @shareIssueArchiveCorrupt.
  ///
  /// In ru, this message translates to:
  /// **'Архив повреждён или имеет недопустимую структуру'**
  String get shareIssueArchiveCorrupt;

  /// No description provided for @shareIssueSizeLimit.
  ///
  /// In ru, this message translates to:
  /// **'Превышен лимит размера для приёма (512 МБ)'**
  String get shareIssueSizeLimit;

  /// No description provided for @shareIssueEmpty.
  ///
  /// In ru, this message translates to:
  /// **'Пустой файл (0 байт)'**
  String get shareIssueEmpty;

  /// No description provided for @shareKindText.
  ///
  /// In ru, this message translates to:
  /// **'Текст'**
  String get shareKindText;

  /// No description provided for @shareKindExecutable.
  ///
  /// In ru, this message translates to:
  /// **'Исполняемый'**
  String get shareKindExecutable;

  /// No description provided for @driveUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Съёмный накопитель недоступен'**
  String get driveUnavailable;

  /// No description provided for @driveSheetSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Съёмный накопитель'**
  String get driveSheetSubtitle;

  /// No description provided for @driveActionsGroup.
  ///
  /// In ru, this message translates to:
  /// **'Накопитель'**
  String get driveActionsGroup;

  /// No description provided for @driveManageAction.
  ///
  /// In ru, this message translates to:
  /// **'Управление накопителем'**
  String get driveManageAction;

  /// No description provided for @driveManageSub.
  ///
  /// In ru, this message translates to:
  /// **'Безопасное извлечение и форматирование'**
  String get driveManageSub;

  /// No description provided for @driveSafeEjectAction.
  ///
  /// In ru, this message translates to:
  /// **'Безопасное извлечение'**
  String get driveSafeEjectAction;

  /// No description provided for @driveSafeEjectSub.
  ///
  /// In ru, this message translates to:
  /// **'Закрыть зашифрованные папки и дописать данные'**
  String get driveSafeEjectSub;

  /// No description provided for @driveSafeEjectConfirmBody.
  ///
  /// In ru, this message translates to:
  /// **'Paranoic закроет зашифрованные папки, допишет данные на накопитель и отпустит его.'**
  String get driveSafeEjectConfirmBody;

  /// No description provided for @driveSafeEjectConfirmButton.
  ///
  /// In ru, this message translates to:
  /// **'Подготовить и извлечь'**
  String get driveSafeEjectConfirmButton;

  /// No description provided for @driveEjectedDone.
  ///
  /// In ru, this message translates to:
  /// **'«{name}» безопасно извлечён — можно отключать'**
  String driveEjectedDone(String name);

  /// No description provided for @driveEjectSystemHandoff.
  ///
  /// In ru, this message translates to:
  /// **'«{name}» готов. Нажмите «Извлечь» в настройках Android'**
  String driveEjectSystemHandoff(String name);

  /// No description provided for @driveEjectFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось подготовить накопитель к извлечению'**
  String get driveEjectFailed;

  /// No description provided for @driveFormatAction.
  ///
  /// In ru, this message translates to:
  /// **'Форматировать'**
  String get driveFormatAction;

  /// No description provided for @driveFormatSub.
  ///
  /// In ru, this message translates to:
  /// **'Через настройки системы'**
  String get driveFormatSub;

  /// No description provided for @driveFormatWarning.
  ///
  /// In ru, this message translates to:
  /// **'Форматирование удалит с накопителя все файлы и зашифрованные папки. Вернуть их будет нельзя.'**
  String get driveFormatWarning;

  /// No description provided for @driveFormatFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось подготовить накопитель'**
  String get driveFormatFailed;

  /// No description provided for @driveSystemFormatNote.
  ///
  /// In ru, this message translates to:
  /// **'Форматирует сам Android. Paranoic закроет зашифрованные папки, допишет данные и откроет нужные настройки.'**
  String get driveSystemFormatNote;

  /// No description provided for @driveSystemFormatButton.
  ///
  /// In ru, this message translates to:
  /// **'Форматировать в настройках системы'**
  String get driveSystemFormatButton;

  /// No description provided for @driveSystemFormatOpened.
  ///
  /// In ru, this message translates to:
  /// **'Папки закрыты. Выберите форматирование в настройках'**
  String get driveSystemFormatOpened;

  /// No description provided for @backupTitle.
  ///
  /// In ru, this message translates to:
  /// **'Резервная копия'**
  String get backupTitle;

  /// No description provided for @backupSub.
  ///
  /// In ru, this message translates to:
  /// **'Папка приложения одним зашифрованным файлом'**
  String get backupSub;

  /// No description provided for @backupWarningTitle.
  ///
  /// In ru, this message translates to:
  /// **'При удалении приложения «Папка приложения» стирается'**
  String get backupWarningTitle;

  /// No description provided for @backupWarningBody.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы внутри «Папки приложения» будут удалены вместе с приложением. Папки снаружи (память телефона, SD-карта, флешка и сервер) остаются на месте. Android может предложить сохранить данные при удалении, но рассчитывать на это нельзя — делайте зашифрованную копию заранее.'**
  String get backupWarningBody;

  /// No description provided for @backupFilesBannerText.
  ///
  /// In ru, this message translates to:
  /// **'«Папка приложения» стирается при удалении приложения. Сохраняйте зашифрованную копию наружу.'**
  String get backupFilesBannerText;

  /// No description provided for @backupFilesBannerAction.
  ///
  /// In ru, this message translates to:
  /// **'Копия'**
  String get backupFilesBannerAction;

  /// No description provided for @backupStatusNever.
  ///
  /// In ru, this message translates to:
  /// **'Резервная копия ещё не создавалась'**
  String get backupStatusNever;

  /// No description provided for @backupStatusLast.
  ///
  /// In ru, this message translates to:
  /// **'Последняя копия: {date}'**
  String backupStatusLast(String date);

  /// No description provided for @backupCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Создать резервную копию'**
  String get backupCreateTitle;

  /// No description provided for @backupCreateSub.
  ///
  /// In ru, this message translates to:
  /// **'Упаковать «Папку приложения» в один зашифрованный файл .paranoic — на телефон, флешку или сервер'**
  String get backupCreateSub;

  /// No description provided for @backupRestoreTitle.
  ///
  /// In ru, this message translates to:
  /// **'Восстановить из копии'**
  String get backupRestoreTitle;

  /// No description provided for @backupRestoreSub.
  ///
  /// In ru, this message translates to:
  /// **'Расшифровать файл .paranoic и вернуть файлы без перезаписи существующих'**
  String get backupRestoreSub;

  /// No description provided for @backupReminderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Напоминание раз в месяц'**
  String get backupReminderTitle;

  /// No description provided for @backupReminderSub.
  ///
  /// In ru, this message translates to:
  /// **'Напоминать о резервной копии на главном экране каждые 30 дней'**
  String get backupReminderSub;

  /// No description provided for @backupNoExternalTarget.
  ///
  /// In ru, this message translates to:
  /// **'Нет доступной папки снаружи. Подключите папку, флешку или сервер, чтобы сохранить копию вне приложения.'**
  String get backupNoExternalTarget;

  /// No description provided for @backupTargetCannotBeInternal.
  ///
  /// In ru, this message translates to:
  /// **'Нельзя сохранить копию в саму «Папку приложения» — выберите память телефона, флешку, карту или сервер.'**
  String get backupTargetCannotBeInternal;

  /// No description provided for @backupPickFolderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Куда сохранить копию'**
  String get backupPickFolderTitle;

  /// No description provided for @backupPickFolderAction.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить сюда'**
  String get backupPickFolderAction;

  /// No description provided for @backupPickFileTitle.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файл копии (.paranoic)'**
  String get backupPickFileTitle;

  /// No description provided for @backupPickFileAction.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать'**
  String get backupPickFileAction;

  /// No description provided for @backupNotParanoicFile.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файл резервной копии с расширением .paranoic'**
  String get backupNotParanoicFile;

  /// No description provided for @backupSheetCreateTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная копия'**
  String get backupSheetCreateTitle;

  /// No description provided for @backupSheetCreateSub.
  ///
  /// In ru, this message translates to:
  /// **'Папка назначения: {where}'**
  String backupSheetCreateSub(String where);

  /// No description provided for @backupFileNameLabel.
  ///
  /// In ru, this message translates to:
  /// **'Имя файла'**
  String get backupFileNameLabel;

  /// No description provided for @backupPasswordLabel.
  ///
  /// In ru, this message translates to:
  /// **'Пароль шифрования (от 8 символов)'**
  String get backupPasswordLabel;

  /// No description provided for @backupPasswordConfirmLabel.
  ///
  /// In ru, this message translates to:
  /// **'Повторите пароль'**
  String get backupPasswordConfirmLabel;

  /// No description provided for @backupPasswordNote.
  ///
  /// In ru, this message translates to:
  /// **'Без этого пароля копию невозможно расшифровать. Сохраните его отдельно.'**
  String get backupPasswordNote;

  /// No description provided for @backupPasswordShort.
  ///
  /// In ru, this message translates to:
  /// **'Пароль должен содержать минимум 8 символов'**
  String get backupPasswordShort;

  /// No description provided for @backupPasswordMismatch.
  ///
  /// In ru, this message translates to:
  /// **'Пароли не совпадают'**
  String get backupPasswordMismatch;

  /// No description provided for @backupCreatingBusy.
  ///
  /// In ru, this message translates to:
  /// **'Шифруем и проверяем копию…'**
  String get backupCreatingBusy;

  /// No description provided for @backupCreatedDone.
  ///
  /// In ru, this message translates to:
  /// **'Копия «{name}» сохранена ({files} файлов, {size})'**
  String backupCreatedDone(String name, int files, String size);

  /// No description provided for @backupCreateFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось создать резервную копию'**
  String get backupCreateFailed;

  /// No description provided for @backupCreateNoSpace.
  ///
  /// In ru, this message translates to:
  /// **'Не хватает места. Пока создаётся копия, на устройстве нужно свободно примерно вдвое больше размера «Папки приложения», а там, куда она сохраняется, — место под саму копию'**
  String get backupCreateNoSpace;

  /// No description provided for @backupCreateLimit.
  ///
  /// In ru, this message translates to:
  /// **'Копия не помещается: накопитель не принимает файл такого размера (FAT32 — не больше 4 ГБ) или в папке больше 100 000 файлов'**
  String get backupCreateLimit;

  /// No description provided for @backupSheetRestoreTitle.
  ///
  /// In ru, this message translates to:
  /// **'Восстановление из копии'**
  String get backupSheetRestoreTitle;

  /// No description provided for @backupSheetRestoreSub.
  ///
  /// In ru, this message translates to:
  /// **'Существующие файлы не перезаписываются; отличающиеся сохраняются рядом.'**
  String get backupSheetRestoreSub;

  /// No description provided for @backupPasswordEnterLabel.
  ///
  /// In ru, this message translates to:
  /// **'Пароль резервной копии'**
  String get backupPasswordEnterLabel;

  /// No description provided for @backupRestoringBusy.
  ///
  /// In ru, this message translates to:
  /// **'Расшифровываем и восстанавливаем…'**
  String get backupRestoringBusy;

  /// No description provided for @backupRestoredDone.
  ///
  /// In ru, this message translates to:
  /// **'Восстановлено файлов: {restored}, без изменений: {skipped}'**
  String backupRestoredDone(int restored, int skipped);

  /// No description provided for @backupWrongPassword.
  ///
  /// In ru, this message translates to:
  /// **'Неверный пароль резервной копии'**
  String get backupWrongPassword;

  /// No description provided for @backupInvalidFile.
  ///
  /// In ru, this message translates to:
  /// **'Этот файл .paranoic не является резервной копией «Папки приложения»'**
  String get backupInvalidFile;

  /// No description provided for @backupRestoreFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось восстановить резервную копию'**
  String get backupRestoreFailed;

  /// No description provided for @backupRestoreNoSpace.
  ///
  /// In ru, this message translates to:
  /// **'Не хватает места. Для восстановления нужно место под саму копию и под файлы из неё'**
  String get backupRestoreNoSpace;

  /// No description provided for @backupHomeBannerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Пора сделать резервную копию'**
  String get backupHomeBannerTitle;

  /// No description provided for @backupHomeBannerBody.
  ///
  /// In ru, this message translates to:
  /// **'«Папка приложения» стирается при удалении приложения. Сохраните зашифрованную копию на телефон, флешку или сервер.'**
  String get backupHomeBannerBody;

  /// No description provided for @backupHomeBannerAction.
  ///
  /// In ru, this message translates to:
  /// **'Создать копию'**
  String get backupHomeBannerAction;

  /// No description provided for @backupHomeBannerSnooze.
  ///
  /// In ru, this message translates to:
  /// **'Через месяц'**
  String get backupHomeBannerSnooze;

  /// No description provided for @backupHomeBannerDisable.
  ///
  /// In ru, this message translates to:
  /// **'Не напоминать'**
  String get backupHomeBannerDisable;

  /// No description provided for @backupHomeSnoozedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Напомним о резервной копии через 30 дней'**
  String get backupHomeSnoozedNotice;

  /// No description provided for @backupHomeDisabledNotice.
  ///
  /// In ru, this message translates to:
  /// **'Ежемесячные напоминания о резервной копии выключены'**
  String get backupHomeDisabledNotice;

  /// No description provided for @photoEditorResizeTitle.
  ///
  /// In ru, this message translates to:
  /// **'Размер фото'**
  String get photoEditorResizeTitle;

  /// No description provided for @photoEditorQualityTitle.
  ///
  /// In ru, this message translates to:
  /// **'Качество JPEG'**
  String get photoEditorQualityTitle;

  /// No description provided for @photoEditorQualityHigh.
  ///
  /// In ru, this message translates to:
  /// **'Высокое'**
  String get photoEditorQualityHigh;

  /// No description provided for @photoEditorQualityMedium.
  ///
  /// In ru, this message translates to:
  /// **'Среднее'**
  String get photoEditorQualityMedium;

  /// No description provided for @photoEditorQualityLight.
  ///
  /// In ru, this message translates to:
  /// **'Лёгкое'**
  String get photoEditorQualityLight;

  /// No description provided for @photoEditorMetadataTitle.
  ///
  /// In ru, this message translates to:
  /// **'Метаданные'**
  String get photoEditorMetadataTitle;

  /// No description provided for @photoEditorStripMeta.
  ///
  /// In ru, this message translates to:
  /// **'Без метаданных'**
  String get photoEditorStripMeta;

  /// No description provided for @photoEditorKeepMeta.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить метаданные'**
  String get photoEditorKeepMeta;

  /// No description provided for @photoEditorSaveTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить фото'**
  String get photoEditorSaveTitle;

  /// No description provided for @photoEditorSaveAsCopy.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить как копию'**
  String get photoEditorSaveAsCopy;

  /// No description provided for @photoEditorSaveAsCopySub.
  ///
  /// In ru, this message translates to:
  /// **'Оригинал останется нетронутым рядом'**
  String get photoEditorSaveAsCopySub;

  /// No description provided for @photoEditorReplaceOriginal.
  ///
  /// In ru, this message translates to:
  /// **'Заменить оригинал'**
  String get photoEditorReplaceOriginal;

  /// No description provided for @photoEditorReplaceOriginalSub.
  ///
  /// In ru, this message translates to:
  /// **'Перезаписать исходный файл новым изображением'**
  String get photoEditorReplaceOriginalSub;

  /// No description provided for @photoEditorReplaceConfirmTitle.
  ///
  /// In ru, this message translates to:
  /// **'Заменить оригинал?'**
  String get photoEditorReplaceConfirmTitle;

  /// No description provided for @photoEditorReplaceConfirmBody.
  ///
  /// In ru, this message translates to:
  /// **'Исходный файл «{name}» будет заменён новым изображением. Отменить это действие нельзя.'**
  String photoEditorReplaceConfirmBody(String name);

  /// No description provided for @photoEditorReplacedDone.
  ///
  /// In ru, this message translates to:
  /// **'Оригинал «{name}» обновлён'**
  String photoEditorReplacedDone(String name);

  /// No description provided for @photoEditorZoomHint.
  ///
  /// In ru, this message translates to:
  /// **'Щипок — приблизить'**
  String get photoEditorZoomHint;

  /// No description provided for @photoEditorSaveAction.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get photoEditorSaveAction;

  /// No description provided for @vaultExportEncryptedAction.
  ///
  /// In ru, this message translates to:
  /// **'Выгрузить зашифрованным (.paranoic)'**
  String get vaultExportEncryptedAction;

  /// No description provided for @vaultExportEncryptedSub.
  ///
  /// In ru, this message translates to:
  /// **'Потоково в .paranoic без открытого файла на диске'**
  String get vaultExportEncryptedSub;

  /// No description provided for @vaultExportEncryptedPickTitle.
  ///
  /// In ru, this message translates to:
  /// **'Куда сохранить .paranoic'**
  String get vaultExportEncryptedPickTitle;

  /// No description provided for @vaultExportEncryptedSheetTitle.
  ///
  /// In ru, this message translates to:
  /// **'Выгрузка в .paranoic'**
  String get vaultExportEncryptedSheetTitle;

  /// No description provided for @vaultExportEncryptedDone.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено зашифрованным: {name}'**
  String vaultExportEncryptedDone(String name);

  /// No description provided for @vaultExportEncryptedFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось выгрузить в .paranoic'**
  String get vaultExportEncryptedFailed;

  /// No description provided for @transferTargetLabel.
  ///
  /// In ru, this message translates to:
  /// **'Папка приёма'**
  String get transferTargetLabel;

  /// No description provided for @transferTargetChange.
  ///
  /// In ru, this message translates to:
  /// **'Изменить'**
  String get transferTargetChange;

  /// No description provided for @transferPickFolderTitle.
  ///
  /// In ru, this message translates to:
  /// **'Куда сохранять принятые файлы'**
  String get transferPickFolderTitle;

  /// No description provided for @transferFilterNote.
  ///
  /// In ru, this message translates to:
  /// **'Канал защищён X25519 + ML-KEM-768 + ChaCha20-Poly1305; все входящие файлы проверяются фильтром (BiDi, архивы, ..) до сохранения.'**
  String get transferFilterNote;

  /// No description provided for @deleteForeverWarning.
  ///
  /// In ru, this message translates to:
  /// **'Удалится навсегда — это место не поддерживает корзину.'**
  String get deleteForeverWarning;

  /// No description provided for @kdfProfileTitle.
  ///
  /// In ru, this message translates to:
  /// **'Усиление пароля (Argon2id)'**
  String get kdfProfileTitle;

  /// No description provided for @kdfProfileStandard.
  ///
  /// In ru, this message translates to:
  /// **'128 МБ'**
  String get kdfProfileStandard;

  /// No description provided for @kdfProfileStrong.
  ///
  /// In ru, this message translates to:
  /// **'256 МБ'**
  String get kdfProfileStrong;

  /// No description provided for @kdfProfileStandardNote.
  ///
  /// In ru, this message translates to:
  /// **'Стандарт (128 МБ RAM, ~0.4 с) — подходит для любых телефонов.'**
  String get kdfProfileStandardNote;

  /// No description provided for @kdfProfileStrongNote.
  ///
  /// In ru, this message translates to:
  /// **'Усиленный (256 МБ RAM, ~0.8 с) — рекомендован для телефонов с 6–16 ГБ RAM и ПК.'**
  String get kdfProfileStrongNote;

  /// No description provided for @passGenPhrase.
  ///
  /// In ru, this message translates to:
  /// **'Фраза (7 слов)'**
  String get passGenPhrase;

  /// No description provided for @passGenSymbols.
  ///
  /// In ru, this message translates to:
  /// **'Пароль (20 знаков)'**
  String get passGenSymbols;

  /// No description provided for @passGenGeneratedHint.
  ///
  /// In ru, this message translates to:
  /// **'Запишите или сохраните пароль — без него данные не восстановить.'**
  String get passGenGeneratedHint;

  /// No description provided for @vaultChangePasswordSub.
  ///
  /// In ru, this message translates to:
  /// **'Меняет только заголовок. Старые копии папки всё ещё откроются старым паролем.'**
  String get vaultChangePasswordSub;

  /// No description provided for @vaultRekeyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Смена мастер-ключа (Re-key)'**
  String get vaultRekeyTitle;

  /// No description provided for @vaultRekeySub.
  ///
  /// In ru, this message translates to:
  /// **'Создать новую папку с новым мастер-ключом и перешифровать все файлы'**
  String get vaultRekeySub;

  /// No description provided for @vaultRekeyBanner.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы будут перешифрованы в новую папку с новым мастер-ключом и ключами файлов (без записи открытых данных на диск). Старая папка останется нетронутой, пока вы сами не подтвердите её удаление.'**
  String get vaultRekeyBanner;

  /// No description provided for @vaultRekeyNewName.
  ///
  /// In ru, this message translates to:
  /// **'Имя новой папки'**
  String get vaultRekeyNewName;

  /// No description provided for @vaultRekeyAction.
  ///
  /// In ru, this message translates to:
  /// **'Перешифровать в новую папку'**
  String get vaultRekeyAction;

  /// No description provided for @vaultRekeyRunning.
  ///
  /// In ru, this message translates to:
  /// **'Перешифрование и проверка…'**
  String get vaultRekeyRunning;

  /// No description provided for @vaultRekeyPasswordReused.
  ///
  /// In ru, this message translates to:
  /// **'Эти данные уже открывают старую папку — задайте новый пароль или ключ.'**
  String get vaultRekeyPasswordReused;

  /// No description provided for @vaultRekeyDoneTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка создана и проверена'**
  String get vaultRekeyDoneTitle;

  /// No description provided for @vaultRekeyDoneSub.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы сверены, старый мастер-ключ к новой папке не подходит.'**
  String get vaultRekeyDoneSub;

  /// No description provided for @vaultRekeyDoneBody.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка «{name}» готова. Рекомендуется создать для неё ключ восстановления отдельно. Старую папку можно удалить сейчас или оставить.'**
  String vaultRekeyDoneBody(String name);

  /// No description provided for @vaultRekeyDeleteOld.
  ///
  /// In ru, this message translates to:
  /// **'Удалить старую папку'**
  String get vaultRekeyDeleteOld;

  /// No description provided for @vaultRekeyKeepOld.
  ///
  /// In ru, this message translates to:
  /// **'Оставить старую папку'**
  String get vaultRekeyKeepOld;

  /// No description provided for @vaultRekeyOldDeleted.
  ///
  /// In ru, this message translates to:
  /// **'Старая папка удалена'**
  String get vaultRekeyOldDeleted;

  /// No description provided for @vaultRekeyDoneNotice.
  ///
  /// In ru, this message translates to:
  /// **'Создана новая папка «{name}»'**
  String vaultRekeyDoneNotice(String name);

  /// No description provided for @vaultDeviceBindTitle.
  ///
  /// In ru, this message translates to:
  /// **'Привязка к чипу этого телефона'**
  String get vaultDeviceBindTitle;

  /// No description provided for @vaultDeviceBindSub.
  ///
  /// In ru, this message translates to:
  /// **'В ключ шифрования добавится секрет из защищённого чипа (StrongBox/TEE)'**
  String get vaultDeviceBindSub;

  /// No description provided for @vaultDeviceBindUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный чип Keystore недоступен на этом устройстве'**
  String get vaultDeviceBindUnavailable;

  /// No description provided for @vaultDeviceBindWarn.
  ///
  /// In ru, this message translates to:
  /// **'Папку нельзя будет перебрать на чужом компьютере даже зная пароль. При создании автоматически выпустится ключ восстановления — обязательно сохраните его на случай замены телефона.'**
  String get vaultDeviceBindWarn;

  /// No description provided for @vaultDeviceBindUnlockBadge.
  ///
  /// In ru, this message translates to:
  /// **'Папка привязана к чипу устройства. Если она перенесена с другого телефона, откройте её ключом восстановления.'**
  String get vaultDeviceBindUnlockBadge;

  /// No description provided for @vaultDeviceKeyMissing.
  ///
  /// In ru, this message translates to:
  /// **'Эта папка привязана к чипу другого устройства. Откройте её через «Забыли пароль / ключ восстановления».'**
  String get vaultDeviceKeyMissing;

  /// No description provided for @vaultMandatoryRecoveryTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохраните ключ восстановления'**
  String get vaultMandatoryRecoveryTitle;

  /// No description provided for @vaultMandatoryRecoverySub.
  ///
  /// In ru, this message translates to:
  /// **'Обязательно для папки с привязкой к чипу'**
  String get vaultMandatoryRecoverySub;

  /// No description provided for @vaultMandatoryRecoveryBody.
  ///
  /// In ru, this message translates to:
  /// **'Если телефон сломается, потеряется или приложение будет переустановлено, пароль без чипа не подойдёт. Запишите этот ключ на бумагу или сохраните в надёжном месте — он показывается только один раз.'**
  String get vaultMandatoryRecoveryBody;

  /// No description provided for @vaultMandatoryRecoveryConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Я записал(а) ключ восстановления'**
  String get vaultMandatoryRecoveryConfirm;

  /// No description provided for @vaultServerConnectToOpen.
  ///
  /// In ru, this message translates to:
  /// **'Нажмите, чтобы подключить сервер и открыть'**
  String get vaultServerConnectToOpen;

  /// No description provided for @newVaultServerNote.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка создастся прямо на вашем сервере — файлы уходят на сервер уже зашифрованными.'**
  String get newVaultServerNote;

  /// No description provided for @vaultBioRowTitle.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток для этой папки'**
  String get vaultBioRowTitle;

  /// No description provided for @vaultBioRowOn.
  ///
  /// In ru, this message translates to:
  /// **'Включено на этом телефоне · нажмите, чтобы выключить'**
  String get vaultBioRowOn;

  /// No description provided for @vaultBioRowOff.
  ///
  /// In ru, this message translates to:
  /// **'Выключено · вход только по паролю'**
  String get vaultBioRowOff;

  /// No description provided for @vaultBioEnableTitle.
  ///
  /// In ru, this message translates to:
  /// **'Включить отпечаток для папки'**
  String get vaultBioEnableTitle;

  /// No description provided for @vaultBioEnableWarn.
  ///
  /// In ru, this message translates to:
  /// **'Эту папку можно будет открыть отпечатком на этом телефоне без ввода пароля. Ключ хранится в защищённом чипе и автоматически сбрасывается при добавлении нового отпечатка. Включайте по своему желанию — для особо критичных папок лучше оставить только пароль.'**
  String get vaultBioEnableWarn;

  /// No description provided for @vaultBioEnableAction.
  ///
  /// In ru, this message translates to:
  /// **'Подтвердить отпечатком'**
  String get vaultBioEnableAction;

  /// No description provided for @vaultBioPromptEnable.
  ///
  /// In ru, this message translates to:
  /// **'Включить отпечаток для «{name}»'**
  String vaultBioPromptEnable(String name);

  /// No description provided for @vaultBioPromptOpen.
  ///
  /// In ru, this message translates to:
  /// **'Открыть «{name}»'**
  String vaultBioPromptOpen(String name);

  /// No description provided for @vaultBioEnabledNotice.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток включён для этой папки'**
  String get vaultBioEnabledNotice;

  /// No description provided for @vaultBioDisabledNotice.
  ///
  /// In ru, this message translates to:
  /// **'Отпечаток выключен для этой папки'**
  String get vaultBioDisabledNotice;

  /// No description provided for @vaultBioVerifyPass.
  ///
  /// In ru, this message translates to:
  /// **'Введите текущий пароль папки, чтобы запечатать быстрое открытие в чипе'**
  String get vaultBioVerifyPass;

  /// No description provided for @vaultNewDocAction.
  ///
  /// In ru, this message translates to:
  /// **'Создать документ'**
  String get vaultNewDocAction;

  /// No description provided for @vaultNewDocTitle.
  ///
  /// In ru, this message translates to:
  /// **'Новый документ в папке'**
  String get vaultNewDocTitle;

  /// No description provided for @vaultNewDocSub.
  ///
  /// In ru, this message translates to:
  /// **'Создаётся и шифруется сразу внутри папки — без выхода на обычный диск'**
  String get vaultNewDocSub;

  /// No description provided for @vaultNewDocNameHint.
  ///
  /// In ru, this message translates to:
  /// **'Имя файла (например заметка.md)'**
  String get vaultNewDocNameHint;

  /// No description provided for @vaultNewDocBodyHint.
  ///
  /// In ru, this message translates to:
  /// **'Текст документа…'**
  String get vaultNewDocBodyHint;

  /// No description provided for @vaultNewDocSave.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить в папку'**
  String get vaultNewDocSave;

  /// No description provided for @vaultNewDocCreated.
  ///
  /// In ru, this message translates to:
  /// **'Документ «{name}» сохранён в зашифрованную папку'**
  String vaultNewDocCreated(String name);

  /// No description provided for @vaultBioTipTitle.
  ///
  /// In ru, this message translates to:
  /// **'Открытие этой папки по отпечатку'**
  String get vaultBioTipTitle;

  /// No description provided for @vaultBioTipBody.
  ///
  /// In ru, this message translates to:
  /// **'Можно включить быстрый вход по отпечатку отдельно для этой папки (кнопка ключа сверху → «Отпечаток на эту папку»). По умолчанию выключено.'**
  String get vaultBioTipBody;

  /// No description provided for @vaultBioTipSetup.
  ///
  /// In ru, this message translates to:
  /// **'Настроить'**
  String get vaultBioTipSetup;

  /// No description provided for @vaultBioTipDismiss.
  ///
  /// In ru, this message translates to:
  /// **'Понятно'**
  String get vaultBioTipDismiss;

  /// No description provided for @protectionSingleFileTitle.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать файл'**
  String get protectionSingleFileTitle;

  /// No description provided for @protectionSingleFileSub.
  ///
  /// In ru, this message translates to:
  /// **'Отдельный файл .paranoic без создания папки'**
  String get protectionSingleFileSub;

  /// No description provided for @protectionSingleFilePickerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файл для шифрования'**
  String get protectionSingleFilePickerTitle;

  /// No description provided for @protectionSingleFilePickerAction.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровать'**
  String get protectionSingleFilePickerAction;

  /// No description provided for @protectionSingleFileAlready.
  ///
  /// In ru, this message translates to:
  /// **'Этот файл уже зашифрован (.paranoic)'**
  String get protectionSingleFileAlready;

  /// No description provided for @settingsHwSecuritySection.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратная защита устройства'**
  String get settingsHwSecuritySection;

  /// No description provided for @settingsHwChipStrongBox.
  ///
  /// In ru, this message translates to:
  /// **'Выделенный чип безопасности (StrongBox)'**
  String get settingsHwChipStrongBox;

  /// No description provided for @settingsHwChipStrongBoxVendor.
  ///
  /// In ru, this message translates to:
  /// **'Выделенный чип · {vendor}'**
  String settingsHwChipStrongBoxVendor(String vendor);

  /// No description provided for @settingsHwChipTee.
  ///
  /// In ru, this message translates to:
  /// **'Стандартный аппаратный чип (TEE)'**
  String get settingsHwChipTee;

  /// No description provided for @settingsHwChipSoftware.
  ///
  /// In ru, this message translates to:
  /// **'Программный Keystore (без спецчипа)'**
  String get settingsHwChipSoftware;

  /// No description provided for @settingsHwStrongBoxDetail.
  ///
  /// In ru, this message translates to:
  /// **'Ключи изолированы в отдельном чипе безопасности. Доступны привязка зашифрованных папок к устройству, аппаратная защита входа и аппаратный отпечаток.'**
  String get settingsHwStrongBoxDetail;

  /// No description provided for @settingsHwTeeDetail.
  ///
  /// In ru, this message translates to:
  /// **'Ключи защищены в зоне процессора (TEE), отдельного чипа StrongBox нет. Привязка зашифрованных папок и защита входа работают через TEE.'**
  String get settingsHwTeeDetail;

  /// No description provided for @settingsHwSoftwareDetail.
  ///
  /// In ru, this message translates to:
  /// **'Устройство не подтвердило аппаратную изоляцию ключей. Полагайтесь на длинный пароль и отдельный файл-ключ.'**
  String get settingsHwSoftwareDetail;

  /// No description provided for @settingsHwSupportsRow.
  ///
  /// In ru, this message translates to:
  /// **'Поддерживается на этом устройстве'**
  String get settingsHwSupportsRow;

  /// No description provided for @settingsHwCapStrongBox.
  ///
  /// In ru, this message translates to:
  /// **'Чип StrongBox'**
  String get settingsHwCapStrongBox;

  /// No description provided for @settingsHwCapTee.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный TEE'**
  String get settingsHwCapTee;

  /// No description provided for @settingsHwCapDeviceBind.
  ///
  /// In ru, this message translates to:
  /// **'Привязка папок к чипу'**
  String get settingsHwCapDeviceBind;

  /// No description provided for @settingsHwCapBiometric.
  ///
  /// In ru, this message translates to:
  /// **'Аппаратный отпечаток'**
  String get settingsHwCapBiometric;

  /// No description provided for @settingsHwCapNone.
  ///
  /// In ru, this message translates to:
  /// **'Только программная защита'**
  String get settingsHwCapNone;

  /// No description provided for @cleanupShowMore.
  ///
  /// In ru, this message translates to:
  /// **'Показать ещё ({count})'**
  String cleanupShowMore(int count);

  /// No description provided for @trashTitle.
  ///
  /// In ru, this message translates to:
  /// **'Корзина'**
  String get trashTitle;

  /// No description provided for @trashEmptyNote.
  ///
  /// In ru, this message translates to:
  /// **'Удалённые файлы и папки хранятся здесь {days} дн. на том же носителе, затем очищаются автоматически.'**
  String trashEmptyNote(int days);

  /// No description provided for @trashPrivacyBanner.
  ///
  /// In ru, this message translates to:
  /// **'Файлы в корзине не зашифрованы и лежат на том же носителе. Для секретного — зашифрованные папки.'**
  String get trashPrivacyBanner;

  /// No description provided for @trashVolumeOffline.
  ///
  /// In ru, this message translates to:
  /// **'Носитель не подключён'**
  String get trashVolumeOffline;

  /// No description provided for @trashExpiresInDays.
  ///
  /// In ru, this message translates to:
  /// **'Удалится через {days} дн.'**
  String trashExpiresInDays(int days);

  /// No description provided for @trashExpiresToday.
  ///
  /// In ru, this message translates to:
  /// **'Удалится сегодня'**
  String get trashExpiresToday;

  /// No description provided for @trashRestored.
  ///
  /// In ru, this message translates to:
  /// **'Восстановлено: «{name}»'**
  String trashRestored(Object name);

  /// No description provided for @trashPurgedCount.
  ///
  /// In ru, this message translates to:
  /// **'Удалено навсегда: {count}'**
  String trashPurgedCount(int count);

  /// No description provided for @trashActionFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось выполнить действие с корзиной'**
  String get trashActionFailed;

  /// No description provided for @trashEmptyAllConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Все доступные объекты из корзины будут удалены навсегда. Восстановить их будет невозможно.'**
  String get trashEmptyAllConfirm;

  /// No description provided for @trashPurgeOneConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Объект будет удалён из корзины навсегда. Восстановить его будет невозможно.'**
  String get trashPurgeOneConfirm;

  /// No description provided for @trashDaysOption.
  ///
  /// In ru, this message translates to:
  /// **'{days} дн.'**
  String trashDaysOption(int days);

  /// No description provided for @settingsTrashRetentionTitle.
  ///
  /// In ru, this message translates to:
  /// **'Хранить в корзине'**
  String get settingsTrashRetentionTitle;

  /// No description provided for @settingsTrashRetentionSub.
  ///
  /// In ru, this message translates to:
  /// **'Срок хранения удалённых файлов и папок до автоматической очистки'**
  String get settingsTrashRetentionSub;

  /// No description provided for @deleteToTrashWarning.
  ///
  /// In ru, this message translates to:
  /// **'Переместится в корзину на том же носителе (хранится {days} дн.). Можно восстановить в любой момент.'**
  String deleteToTrashWarning(int days);

  /// No description provided for @deleteMixedTrashBreakdown.
  ///
  /// In ru, this message translates to:
  /// **'В корзину: {toTrash}. Навсегда (сервер, подключённые папки): {forever}.'**
  String deleteMixedTrashBreakdown(int toTrash, int forever);

  /// No description provided for @deleteBypassTrash.
  ///
  /// In ru, this message translates to:
  /// **'Удалить сразу навсегда'**
  String get deleteBypassTrash;

  /// No description provided for @fileEncryptHideName.
  ///
  /// In ru, this message translates to:
  /// **'Скрыть имя файла'**
  String get fileEncryptHideName;

  /// No description provided for @fileEncryptHideNameSub.
  ///
  /// In ru, this message translates to:
  /// **'Сохранит как pnc-XXXX.paranoic. Настоящее имя зашифровано внутри и вернётся при открытии.'**
  String get fileEncryptHideNameSub;

  /// No description provided for @vaultRekeyDeviceBindTitle.
  ///
  /// In ru, this message translates to:
  /// **'Привязка к этому устройству'**
  String get vaultRekeyDeviceBindTitle;

  /// No description provided for @vaultRekeyDeviceBindKeepSub.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка останется привязана к чипу телефона и получит новый ключ восстановления.'**
  String get vaultRekeyDeviceBindKeepSub;

  /// No description provided for @vaultRekeyDeviceBindEnableSub.
  ///
  /// In ru, this message translates to:
  /// **'Привязать новую папку к чипу этого телефона (будет выпущен обязательный ключ восстановления).'**
  String get vaultRekeyDeviceBindEnableSub;

  /// No description provided for @vaultRekeyDeviceBindDropWarn.
  ///
  /// In ru, this message translates to:
  /// **'Внимание: снятие аппаратной привязки снизит уровень защиты новой папки — её копию можно будет перебирать на другом устройстве.'**
  String get vaultRekeyDeviceBindDropWarn;

  /// No description provided for @vaultRekeyKeyDropWarn.
  ///
  /// In ru, this message translates to:
  /// **'Внимание: переход с «Ключ + пароль» на «Только пароль» снизит защиту новой папки — внешний 256-битный ключ больше не потребуется.'**
  String get vaultRekeyKeyDropWarn;

  /// No description provided for @vaultRekeyReduceTitle.
  ///
  /// In ru, this message translates to:
  /// **'Снижение уровня защиты'**
  String get vaultRekeyReduceTitle;

  /// No description provided for @vaultRekeyReduceSub.
  ///
  /// In ru, this message translates to:
  /// **'Подтвердите ослабление защиты новой папки'**
  String get vaultRekeyReduceSub;

  /// No description provided for @vaultRekeyReduceBothBody.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка потеряет два фактора защиты: внешний 256-битный ключ и аппаратную привязку к чипу этого устройства. Продолжить всё равно?'**
  String get vaultRekeyReduceBothBody;

  /// No description provided for @vaultRekeyReduceKeyBody.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка будет открываться только паролем, без внешнего 256-битного ключа. Продолжить всё равно?'**
  String get vaultRekeyReduceKeyBody;

  /// No description provided for @vaultRekeyReduceBindBody.
  ///
  /// In ru, this message translates to:
  /// **'Новая папка потеряет аппаратную привязку к чипу этого устройства и станет переносимой. Продолжить всё равно?'**
  String get vaultRekeyReduceBindBody;

  /// No description provided for @vaultRekeyReduceConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Да, снизить защиту'**
  String get vaultRekeyReduceConfirm;

  /// No description provided for @trashUnavailableAbort.
  ///
  /// In ru, this message translates to:
  /// **'Корзина временно недоступна — удаление остановлено, чтобы не удалить файлы навсегда. Повторите позже.'**
  String get trashUnavailableAbort;

  /// No description provided for @trashSectionRecent.
  ///
  /// In ru, this message translates to:
  /// **'Недавно удалённые'**
  String get trashSectionRecent;

  /// No description provided for @trashSectionOffline.
  ///
  /// In ru, this message translates to:
  /// **'Недоступные накопители'**
  String get trashSectionOffline;

  /// No description provided for @trashSectionOrphaned.
  ///
  /// In ru, this message translates to:
  /// **'Найденные файлы'**
  String get trashSectionOrphaned;

  /// No description provided for @trashOrphanedHint.
  ///
  /// In ru, this message translates to:
  /// **'Найдено в .pfm-trash без записи в каталоге. Автоочистка эти файлы не трогает.'**
  String get trashOrphanedHint;

  /// No description provided for @trashRestoreToAction.
  ///
  /// In ru, this message translates to:
  /// **'Восстановить в папку'**
  String get trashRestoreToAction;

  /// No description provided for @trashSizePending.
  ///
  /// In ru, this message translates to:
  /// **'Размер уточняется'**
  String get trashSizePending;

  /// No description provided for @trashLockedTitle.
  ///
  /// In ru, this message translates to:
  /// **'Каталог корзины заблокирован'**
  String get trashLockedTitle;

  /// No description provided for @trashLockedBody.
  ///
  /// In ru, this message translates to:
  /// **'Системный ключ устройства временно недоступен. Файлы в сохранности, автоочистка приостановлена.'**
  String get trashLockedBody;

  /// No description provided for @trashRetryAction.
  ///
  /// In ru, this message translates to:
  /// **'Повторить'**
  String get trashRetryAction;

  /// No description provided for @trashCorruptTitle.
  ///
  /// In ru, this message translates to:
  /// **'Каталог корзины повреждён'**
  String get trashCorruptTitle;

  /// No description provided for @trashCorruptBody.
  ///
  /// In ru, this message translates to:
  /// **'Автоочистка заблокирована, файлы в .pfm-trash не тронуты. Можно восстановить доступ к найденным файлам.'**
  String get trashCorruptBody;

  /// No description provided for @trashRecoverOrphansAction.
  ///
  /// In ru, this message translates to:
  /// **'Найти и восстановить файлы'**
  String get trashRecoverOrphansAction;

  /// No description provided for @trashClockJumpTitle.
  ///
  /// In ru, this message translates to:
  /// **'Автоочистка приостановлена'**
  String get trashClockJumpTitle;

  /// No description provided for @trashClockJumpBody.
  ///
  /// In ru, this message translates to:
  /// **'Системное время заметно сдвинулось вперёд. Подтвердите очистку просроченных файлов вручную.'**
  String get trashClockJumpBody;

  /// No description provided for @trashClockJumpConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Подтвердить очистку'**
  String get trashClockJumpConfirm;

  /// No description provided for @trashLoadMore.
  ///
  /// In ru, this message translates to:
  /// **'Показать ещё ({remaining})'**
  String trashLoadMore(int remaining);

  /// No description provided for @lockCheckingState.
  ///
  /// In ru, this message translates to:
  /// **'Проверка состояния блокировки…'**
  String get lockCheckingState;

  /// No description provided for @lockKeyUnavailableTitle.
  ///
  /// In ru, this message translates to:
  /// **'Ключ устройства недоступен'**
  String get lockKeyUnavailableTitle;

  /// No description provided for @lockKeyUnavailableBody.
  ///
  /// In ru, this message translates to:
  /// **'Android Keystore временно недоступен. Интерфейс остаётся закрытым, запись блокировки сохранена.'**
  String get lockKeyUnavailableBody;

  /// No description provided for @lockCorruptTitle.
  ///
  /// In ru, this message translates to:
  /// **'Запись блокировки повреждена'**
  String get lockCorruptTitle;

  /// No description provided for @lockCorruptBody.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось проверить запись блокировки. Доступ закрыт — для восстановления переустановите приложение или очистите его данные. Зашифрованные папки в памяти устройства сохранятся.'**
  String get lockCorruptBody;

  /// No description provided for @lockRetryButton.
  ///
  /// In ru, this message translates to:
  /// **'Повторить проверку'**
  String get lockRetryButton;

  /// No description provided for @settingsHwPerKeyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Защита ключей по назначению'**
  String get settingsHwPerKeyTitle;

  /// No description provided for @settingsHwKeyLock.
  ///
  /// In ru, this message translates to:
  /// **'Пароль входа'**
  String get settingsHwKeyLock;

  /// No description provided for @settingsHwKeyJournal.
  ///
  /// In ru, this message translates to:
  /// **'Журнал и каталог'**
  String get settingsHwKeyJournal;

  /// No description provided for @settingsHwKeyQuick.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый вход'**
  String get settingsHwKeyQuick;

  /// No description provided for @settingsHwKeyVaultBio.
  ///
  /// In ru, this message translates to:
  /// **'Биометрия папок'**
  String get settingsHwKeyVaultBio;

  /// No description provided for @settingsHwKeyVaultBind.
  ///
  /// In ru, this message translates to:
  /// **'Привязка папок'**
  String get settingsHwKeyVaultBind;

  /// No description provided for @settingsHwLevelStrongBox.
  ///
  /// In ru, this message translates to:
  /// **'StrongBox'**
  String get settingsHwLevelStrongBox;

  /// No description provided for @settingsHwLevelTee.
  ///
  /// In ru, this message translates to:
  /// **'TEE'**
  String get settingsHwLevelTee;

  /// No description provided for @settingsHwLevelSoftware.
  ///
  /// In ru, this message translates to:
  /// **'Программный'**
  String get settingsHwLevelSoftware;

  /// No description provided for @settingsHwLevelUnavailable.
  ///
  /// In ru, this message translates to:
  /// **'Не создан'**
  String get settingsHwLevelUnavailable;

  /// No description provided for @settingsHwLevelUnknown.
  ///
  /// In ru, this message translates to:
  /// **'Неизвестно'**
  String get settingsHwLevelUnknown;

  /// No description provided for @shareVerdictUninspectable.
  ///
  /// In ru, this message translates to:
  /// **'Не проверено внутри'**
  String get shareVerdictUninspectable;

  /// No description provided for @shareIssueEncryptedArchive.
  ///
  /// In ru, this message translates to:
  /// **'Архив защищён паролем. Внутреннее содержимое не проверено.'**
  String get shareIssueEncryptedArchive;

  /// No description provided for @transferShowAllFiles.
  ///
  /// In ru, this message translates to:
  /// **'Показать все файлы ({count})'**
  String transferShowAllFiles(int count);

  /// No description provided for @transferAllFilesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Все файлы передачи'**
  String get transferAllFilesTitle;

  /// No description provided for @transferManifestTooLarge.
  ///
  /// In ru, this message translates to:
  /// **'Список файлов слишком велик для одного пакета. Разделите передачу на несколько частей.'**
  String get transferManifestTooLarge;

  /// No description provided for @transferPartialTitle.
  ///
  /// In ru, this message translates to:
  /// **'Передача прервана'**
  String get transferPartialTitle;

  /// No description provided for @transferPartialSummary.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено {saved} из {total} файлов. Не получено: {missing}.'**
  String transferPartialSummary(int saved, int total, int missing);

  /// No description provided for @transferShowSaved.
  ///
  /// In ru, this message translates to:
  /// **'Показать сохранённые ({count})'**
  String transferShowSaved(int count);

  /// No description provided for @transferSavedFilesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохранённые файлы'**
  String get transferSavedFilesTitle;

  /// No description provided for @transferWarningTitle.
  ///
  /// In ru, this message translates to:
  /// **'Проверьте входящий файл'**
  String get transferWarningTitle;

  /// No description provided for @transferWarningPrompt.
  ///
  /// In ru, this message translates to:
  /// **'Файл «{name}» требует подтверждения перед сохранением.'**
  String transferWarningPrompt(String name);

  /// No description provided for @transferAllowFile.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить файл'**
  String get transferAllowFile;

  /// No description provided for @transferSkipFile.
  ///
  /// In ru, this message translates to:
  /// **'Отклонить'**
  String get transferSkipFile;

  /// No description provided for @cloudCertTofuWarning.
  ///
  /// In ru, this message translates to:
  /// **'При первом подключении сверьте этот отпечаток напрямую на сервере — до закрепления перехват соединения не исключён.'**
  String get cloudCertTofuWarning;

  /// No description provided for @viewerStripDocBasic.
  ///
  /// In ru, this message translates to:
  /// **'Очистить основные метаданные'**
  String get viewerStripDocBasic;

  /// No description provided for @viewerStripDocExtended.
  ///
  /// In ru, this message translates to:
  /// **'Расширенная очистка приватности'**
  String get viewerStripDocExtended;

  /// No description provided for @viewerStripDocExtendedHint.
  ///
  /// In ru, this message translates to:
  /// **'Расширенная очистка дополнительно удаляет имена, инициалы и даты рецензентов в комментариях и истории правок Office.'**
  String get viewerStripDocExtendedHint;

  /// No description provided for @viewerMetaCommentsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Комментарии и правки'**
  String get viewerMetaCommentsTitle;

  /// No description provided for @viewerMetaCommentsPresent.
  ///
  /// In ru, this message translates to:
  /// **'Могут содержать имена и инициалы редакторов'**
  String get viewerMetaCommentsPresent;

  /// No description provided for @viewerMetaAttachmentsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Вложения в документе'**
  String get viewerMetaAttachmentsTitle;

  /// No description provided for @viewerMetaAttachmentsPresent.
  ///
  /// In ru, this message translates to:
  /// **'Вложенные файлы не очищаются автоматически'**
  String get viewerMetaAttachmentsPresent;

  /// No description provided for @viewerMetaSignaturesTitle.
  ///
  /// In ru, this message translates to:
  /// **'Цифровая подпись'**
  String get viewerMetaSignaturesTitle;

  /// No description provided for @viewerMetaSignaturesPresent.
  ///
  /// In ru, this message translates to:
  /// **'Очистка метаданных сделает подпись недействительной'**
  String get viewerMetaSignaturesPresent;

  /// No description provided for @viewerMetaRevisionsTitle.
  ///
  /// In ru, this message translates to:
  /// **'История изменений PDF'**
  String get viewerMetaRevisionsTitle;

  /// No description provided for @viewerMetaRevisionsPresent.
  ///
  /// In ru, this message translates to:
  /// **'Документ будет пересобран в одну чистую ревизию'**
  String get viewerMetaRevisionsPresent;

  /// No description provided for @driveBlockedByActiveJobs.
  ///
  /// In ru, this message translates to:
  /// **'Операция остановлена: активных заданий — {count}. Дождитесь их завершения или отмените.'**
  String driveBlockedByActiveJobs(int count);

  /// No description provided for @driveLockFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось закрыть зашифрованные папки — операция остановлена'**
  String get driveLockFailed;

  /// No description provided for @driveDetachFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось отключить накопитель. Операция остановлена'**
  String get driveDetachFailed;

  /// No description provided for @driveVolumeChanged.
  ///
  /// In ru, this message translates to:
  /// **'Накопитель был отключён или заменён — операция отменена'**
  String get driveVolumeChanged;

  /// No description provided for @driveSyncFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось дописать данные. Проверьте накопитель, прежде чем отключать'**
  String get driveSyncFailed;

  /// No description provided for @vaultLengthUnconfirmedShort.
  ///
  /// In ru, this message translates to:
  /// **'длина не подтверждена форматом'**
  String get vaultLengthUnconfirmedShort;

  /// No description provided for @vaultLengthUnconfirmedTitle.
  ///
  /// In ru, this message translates to:
  /// **'Длина файла не подтверждена Cryptomator'**
  String get vaultLengthUnconfirmedTitle;

  /// No description provided for @vaultLengthUnconfirmedBody.
  ///
  /// In ru, this message translates to:
  /// **'Каждый прочитанный блок Cryptomator прошёл проверку подлинности, но сам формат не подтверждает, не были ли удалены целые блоки в конце файла. Это также бывает у пустых файлов и файлов с размером, кратным 32 КиБ, и само по себе не означает повреждение.'**
  String get vaultLengthUnconfirmedBody;

  /// No description provided for @vaultLengthUnconfirmedOpenAction.
  ///
  /// In ru, this message translates to:
  /// **'Открыть'**
  String get vaultLengthUnconfirmedOpenAction;

  /// No description provided for @vaultLengthUnconfirmedExportAction.
  ///
  /// In ru, this message translates to:
  /// **'Выгрузить'**
  String get vaultLengthUnconfirmedExportAction;

  /// No description provided for @vaultLengthUnconfirmedSaveCopyAction.
  ///
  /// In ru, this message translates to:
  /// **'Редактировать как отдельную копию'**
  String get vaultLengthUnconfirmedSaveCopyAction;

  /// No description provided for @vaultLengthUnconfirmedCopyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить отдельную копию'**
  String get vaultLengthUnconfirmedCopyTitle;

  /// No description provided for @vaultLengthUnconfirmedCopySub.
  ///
  /// In ru, this message translates to:
  /// **'Исходный файл в Cryptomator останется нетронутым'**
  String get vaultLengthUnconfirmedCopySub;

  /// No description provided for @cleanupModeQuick.
  ///
  /// In ru, this message translates to:
  /// **'Быстрый'**
  String get cleanupModeQuick;

  /// No description provided for @cleanupModeDeep.
  ///
  /// In ru, this message translates to:
  /// **'Глубокий'**
  String get cleanupModeDeep;

  /// No description provided for @cleanupPartialBannerTitle.
  ///
  /// In ru, this message translates to:
  /// **'Частичный анализ'**
  String get cleanupPartialBannerTitle;

  /// No description provided for @cleanupPartialBannerBody.
  ///
  /// In ru, this message translates to:
  /// **'Анализ остановился по защитным лимитам времени или объёма — часть файлов и дубликатов не проверялась.'**
  String get cleanupPartialBannerBody;

  /// No description provided for @cleanupRunDeepAction.
  ///
  /// In ru, this message translates to:
  /// **'Запустить глубокий анализ'**
  String get cleanupRunDeepAction;

  /// No description provided for @cleanupCancelScan.
  ///
  /// In ru, this message translates to:
  /// **'Отменить анализ'**
  String get cleanupCancelScan;

  /// No description provided for @cleanupKeeperBadge.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get cleanupKeeperBadge;

  /// No description provided for @cleanupKeepOneCopyNotice.
  ///
  /// In ru, this message translates to:
  /// **'В каждой группе дубликатов должна остаться хотя бы одна невыбранная копия'**
  String get cleanupKeepOneCopyNotice;

  /// No description provided for @cleanupVerifyingDuplicates.
  ///
  /// In ru, this message translates to:
  /// **'Проверяем содержимое дубликатов…'**
  String get cleanupVerifyingDuplicates;

  /// No description provided for @cleanupDupsSkippedChanged.
  ///
  /// In ru, this message translates to:
  /// **'Пропущено {count}: файл или сохранённая копия изменились с момента сканирования'**
  String cleanupDupsSkippedChanged(int count);

  /// No description provided for @cleanupMovedToTrashSummary.
  ///
  /// In ru, this message translates to:
  /// **'Перемещено в корзину: {count} ({size}) · место освободится после очистки корзины'**
  String cleanupMovedToTrashSummary(int count, String size);

  /// No description provided for @cleanupFreedSummary.
  ///
  /// In ru, this message translates to:
  /// **'Удалено навсегда: {count} · освобождено {size}'**
  String cleanupFreedSummary(int count, String size);

  /// No description provided for @transferKeyCopiedSensitive.
  ///
  /// In ru, this message translates to:
  /// **'Ключ скопирован (очистится через 60 с)'**
  String get transferKeyCopiedSensitive;

  /// No description provided for @editorDiscardedOnLock.
  ///
  /// In ru, this message translates to:
  /// **'Несохранённые правки текста были сброшены при блокировке'**
  String get editorDiscardedOnLock;

  /// No description provided for @trashRebindVolumeAction.
  ///
  /// In ru, this message translates to:
  /// **'Это тот же накопитель'**
  String get trashRebindVolumeAction;

  /// No description provided for @trashRebindVolumeConfirm.
  ///
  /// In ru, this message translates to:
  /// **'Если метка накопителя повредилась при сбое питания, Paranoic перепривяжет только те записи, файлы которых реально находятся в корзине этого накопителя.'**
  String get trashRebindVolumeConfirm;

  /// No description provided for @trashRebindVolumeDone.
  ///
  /// In ru, this message translates to:
  /// **'Восстановлена связь с накопителем: {count}'**
  String trashRebindVolumeDone(int count);

  /// No description provided for @trashRebindVolumeNone.
  ///
  /// In ru, this message translates to:
  /// **'На текущем накопителе не найдено подходящих файлов корзины'**
  String get trashRebindVolumeNone;

  /// No description provided for @deleteNestedVaultRefused.
  ///
  /// In ru, this message translates to:
  /// **'Внутри папки есть зашифрованная папка — сначала перенесите или удалите её отдельно'**
  String get deleteNestedVaultRefused;

  /// No description provided for @errNoSpace.
  ///
  /// In ru, this message translates to:
  /// **'Недостаточно места на накопителе'**
  String get errNoSpace;

  /// No description provided for @errLimit.
  ///
  /// In ru, this message translates to:
  /// **'Слишком большой файл для этого накопителя или слишком много файлов'**
  String get errLimit;

  /// No description provided for @placeDisconnectAction.
  ///
  /// In ru, this message translates to:
  /// **'Отключить папку'**
  String get placeDisconnectAction;

  /// No description provided for @placeDisconnectSub.
  ///
  /// In ru, this message translates to:
  /// **'Убрать из списка мест (файлы останутся на месте)'**
  String get placeDisconnectSub;

  /// No description provided for @placeDisconnectConfirmTitle.
  ///
  /// In ru, this message translates to:
  /// **'Отключить папку «{name}»?'**
  String placeDisconnectConfirmTitle(String name);

  /// No description provided for @placeDisconnectConfirmBody.
  ///
  /// In ru, this message translates to:
  /// **'Папка исчезнет из списка мест в Paranoic. Сами файлы на устройстве не будут затронуты.'**
  String get placeDisconnectConfirmBody;

  /// No description provided for @placeDisconnectedNotice.
  ///
  /// In ru, this message translates to:
  /// **'Папка «{name}» отключена'**
  String placeDisconnectedNotice(String name);

  /// No description provided for @usageSystemAndAppData.
  ///
  /// In ru, this message translates to:
  /// **'Система и приложения'**
  String get usageSystemAndAppData;

  /// No description provided for @vaultCopyOnlyNotice.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованная папка скопирована в закрытом виде. Проверьте, что копия открывается, затем удалите оригинал вручную'**
  String get vaultCopyOnlyNotice;

  /// No description provided for @vaultCopyOnlyHint.
  ///
  /// In ru, this message translates to:
  /// **'Переносится копированием в закрытом виде — оригинал остаётся на месте до вашей проверки'**
  String get vaultCopyOnlyHint;

  /// No description provided for @filesImportFiles.
  ///
  /// In ru, this message translates to:
  /// **'Импортировать файл…'**
  String get filesImportFiles;

  /// No description provided for @filesImportSub.
  ///
  /// In ru, this message translates to:
  /// **'Скопировать в текущую папку'**
  String get filesImportSub;

  /// No description provided for @filesImportFromPlaces.
  ///
  /// In ru, this message translates to:
  /// **'Из подключённых папок'**
  String get filesImportFromPlaces;

  /// No description provided for @filesImportFromSystem.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать через систему'**
  String get filesImportFromSystem;

  /// No description provided for @filesImportedCount.
  ///
  /// In ru, this message translates to:
  /// **'Импортировано файлов: {count}'**
  String filesImportedCount(int count);

  /// No description provided for @filesImportBlocked.
  ///
  /// In ru, this message translates to:
  /// **'Файл отклонён проверкой безопасности'**
  String get filesImportBlocked;

  /// No description provided for @vaultSafReadOnlyTitle.
  ///
  /// In ru, this message translates to:
  /// **'Только чтение в режиме SAF'**
  String get vaultSafReadOnlyTitle;

  /// No description provided for @vaultSafReadOnlyBody.
  ///
  /// In ru, this message translates to:
  /// **'Открытие, просмотр и экспорт работают. Для добавления и правки файлов во внешней зашифрованной папке включите «Доступ ко всем файлам» (Android SAF не гарантирует атомарную замену) или создайте зашифрованную папку во «Внутренней памяти».'**
  String get vaultSafReadOnlyBody;

  /// No description provided for @vaultUnavailableSaf.
  ///
  /// In ru, this message translates to:
  /// **'{format} · нужен полный доступ к памяти'**
  String vaultUnavailableSaf(String format);

  /// No description provided for @filesSafGrantStorageHint.
  ///
  /// In ru, this message translates to:
  /// **'Подключите нужную папку или включите «Доступ ко всем файлам» в настройках'**
  String get filesSafGrantStorageHint;

  /// No description provided for @vaultFileExported.
  ///
  /// In ru, this message translates to:
  /// **'Файл сохранён'**
  String get vaultFileExported;

  /// No description provided for @homeStorageAnalyzeAction.
  ///
  /// In ru, this message translates to:
  /// **'Очистка'**
  String get homeStorageAnalyzeAction;

  /// No description provided for @settingsGroupSecurityAccess.
  ///
  /// In ru, this message translates to:
  /// **'Защита и доступ'**
  String get settingsGroupSecurityAccess;

  /// No description provided for @settingsGroupInterfaceFiles.
  ///
  /// In ru, this message translates to:
  /// **'Интерфейс и файлы'**
  String get settingsGroupInterfaceFiles;

  /// No description provided for @settingsGroupSystemAbout.
  ///
  /// In ru, this message translates to:
  /// **'Система и приложение'**
  String get settingsGroupSystemAbout;

  /// No description provided for @toolsSearchCut.
  ///
  /// In ru, this message translates to:
  /// **'Показаны не все совпадения — уточните запрос'**
  String get toolsSearchCut;

  /// No description provided for @deleteHasVault.
  ///
  /// In ru, this message translates to:
  /// **'Внутри зашифрованная папка «{name}». В корзину она не кладётся: удалится навсегда, восстановить её будет нельзя.'**
  String deleteHasVault(String name);

  /// No description provided for @deleteVaultUnknown.
  ///
  /// In ru, this message translates to:
  /// **'В «{name}» слишком много папок, проверить все не удалось. Если внутри есть зашифрованная папка, она удалится вместе с остальным.'**
  String deleteVaultUnknown(String name);

  /// No description provided for @deleteOriginalsQuestion.
  ///
  /// In ru, this message translates to:
  /// **'Удалить открытые оригиналы ({count})?'**
  String deleteOriginalsQuestion(int count);

  /// No description provided for @deleteOriginalsWarning.
  ///
  /// In ru, this message translates to:
  /// **'Файлы зашифрованы, но их открытые копии остались на прежнем месте. Из корзины они сотрутся через {days} дн.; корзина не зашифрована.'**
  String deleteOriginalsWarning(int days);

  /// No description provided for @deleteOriginalsKeep.
  ///
  /// In ru, this message translates to:
  /// **'Оставить'**
  String get deleteOriginalsKeep;

  /// No description provided for @vaultAddStopped.
  ///
  /// In ru, this message translates to:
  /// **'Остановлено. Добавлено {added} из {total}'**
  String vaultAddStopped(int added, int total);

  /// No description provided for @vaultAddLocked.
  ///
  /// In ru, this message translates to:
  /// **'Прервано блокировкой. Добавлено {added} из {total}'**
  String vaultAddLocked(int added, int total);

  /// No description provided for @vaultAddNoSpace.
  ///
  /// In ru, this message translates to:
  /// **'Не хватило места. Добавлено {added} из {total}'**
  String vaultAddNoSpace(int added, int total);

  /// No description provided for @vaultAddPartly.
  ///
  /// In ru, this message translates to:
  /// **'Добавлено {added} из {total}. Остальные не приняты: такое имя уже есть или файл недоступен'**
  String vaultAddPartly(int added, int total);

  /// No description provided for @jobEncrypting.
  ///
  /// In ru, this message translates to:
  /// **'Шифрование · {name}'**
  String jobEncrypting(String name);

  /// No description provided for @jobEncryptingDetail.
  ///
  /// In ru, this message translates to:
  /// **'{done} из {total} · {percent}%'**
  String jobEncryptingDetail(int done, int total, int percent);

  /// No description provided for @shareToApp.
  ///
  /// In ru, this message translates to:
  /// **'Другому приложению'**
  String get shareToApp;

  /// No description provided for @shareToAppSub.
  ///
  /// In ru, this message translates to:
  /// **'Мессенджер, почта, печать'**
  String get shareToAppSub;

  /// No description provided for @shareByQr.
  ///
  /// In ru, this message translates to:
  /// **'На своё устройство по QR'**
  String get shareByQr;

  /// No description provided for @shareByQrSub.
  ///
  /// In ru, this message translates to:
  /// **'По локальной сети, минуя интернет'**
  String get shareByQrSub;

  /// No description provided for @shareEncryptedCopy.
  ///
  /// In ru, this message translates to:
  /// **'Копия под паролем'**
  String get shareEncryptedCopy;

  /// No description provided for @shareEncryptedCopySub.
  ///
  /// In ru, this message translates to:
  /// **'Файл .paranoic, который можно отправить куда угодно'**
  String get shareEncryptedCopySub;

  /// No description provided for @toEncryptedFolder.
  ///
  /// In ru, this message translates to:
  /// **'В зашифрованную папку'**
  String get toEncryptedFolder;

  /// No description provided for @toEncryptedFolderSub.
  ///
  /// In ru, this message translates to:
  /// **'Добавить в свою папку под паролем'**
  String get toEncryptedFolderSub;

  /// No description provided for @shareNoApp.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось отправить: файл изменился или нет подходящего приложения'**
  String get shareNoApp;

  /// No description provided for @shareCopyFirst.
  ///
  /// In ru, this message translates to:
  /// **'Этот файл не на телефоне. Сначала скопируйте его в память'**
  String get shareCopyFirst;

  /// No description provided for @shareFilesOnly.
  ///
  /// In ru, this message translates to:
  /// **'Выберите файлы: папку можно отправить архивом'**
  String get shareFilesOnly;

  /// No description provided for @shareIncomingToVault.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить и зашифровать в папку'**
  String get shareIncomingToVault;

  /// No description provided for @vaultAddHere.
  ///
  /// In ru, this message translates to:
  /// **'Добавить сюда ({count})'**
  String vaultAddHere(int count);

  /// No description provided for @favoritesHint.
  ///
  /// In ru, this message translates to:
  /// **'Места, папки и файлы под рукой'**
  String get favoritesHint;

  /// No description provided for @filesHashCompareHint.
  ///
  /// In ru, this message translates to:
  /// **'Вставьте сумму с сайта автора'**
  String get filesHashCompareHint;

  /// No description provided for @filesHashSame.
  ///
  /// In ru, this message translates to:
  /// **'Совпадает: файл не изменён'**
  String get filesHashSame;

  /// No description provided for @filesHashDifferent.
  ///
  /// In ru, this message translates to:
  /// **'Не совпадает: файл другой или повреждён'**
  String get filesHashDifferent;

  /// No description provided for @filesHashShort.
  ///
  /// In ru, this message translates to:
  /// **'В сумме SHA-256 должно быть 64 знака'**
  String get filesHashShort;

  /// No description provided for @cleanupNothing.
  ///
  /// In ru, this message translates to:
  /// **'Лишнего не найдено'**
  String get cleanupNothing;

  /// No description provided for @newVaultMore.
  ///
  /// In ru, this message translates to:
  /// **'Дополнительно'**
  String get newVaultMore;

  /// No description provided for @cleanupCanFree.
  ///
  /// In ru, this message translates to:
  /// **'Можно освободить {size}'**
  String cleanupCanFree(String size);

  /// No description provided for @workStop.
  ///
  /// In ru, this message translates to:
  /// **'Остановить'**
  String get workStop;

  /// No description provided for @workStopped.
  ///
  /// In ru, this message translates to:
  /// **'Остановлено'**
  String get workStopped;

  /// No description provided for @workEncrypting.
  ///
  /// In ru, this message translates to:
  /// **'Идёт шифрование'**
  String get workEncrypting;

  /// No description provided for @workPacking.
  ///
  /// In ru, this message translates to:
  /// **'Упаковка архива'**
  String get workPacking;

  /// No description provided for @workUnpacking.
  ///
  /// In ru, this message translates to:
  /// **'Распаковка архива'**
  String get workUnpacking;

  /// No description provided for @workBackup.
  ///
  /// In ru, this message translates to:
  /// **'Резервная копия'**
  String get workBackup;

  /// No description provided for @workRestore.
  ///
  /// In ru, this message translates to:
  /// **'Восстановление из копии'**
  String get workRestore;

  /// No description provided for @workTransfer.
  ///
  /// In ru, this message translates to:
  /// **'Передача файлов'**
  String get workTransfer;

  /// No description provided for @workRunning.
  ///
  /// In ru, this message translates to:
  /// **'Работа с файлами'**
  String get workRunning;

  /// No description provided for @noticeLock.
  ///
  /// In ru, this message translates to:
  /// **'Заблокировать'**
  String get noticeLock;

  /// No description provided for @noticeTapToOpen.
  ///
  /// In ru, this message translates to:
  /// **'Нажмите, чтобы вернуться в приложение'**
  String get noticeTapToOpen;

  /// No description provided for @workMore.
  ///
  /// In ru, this message translates to:
  /// **'ещё: {count}'**
  String workMore(int count);

  /// No description provided for @filesDocWord.
  ///
  /// In ru, this message translates to:
  /// **'Документ Word'**
  String get filesDocWord;

  /// No description provided for @filesDocExcel.
  ///
  /// In ru, this message translates to:
  /// **'Таблица Excel'**
  String get filesDocExcel;

  /// No description provided for @filesDocOdt.
  ///
  /// In ru, this message translates to:
  /// **'Документ OpenDocument'**
  String get filesDocOdt;

  /// No description provided for @toolsFormatsOfficeSub.
  ///
  /// In ru, this message translates to:
  /// **'Просмотр. DOCX, ODT и XLSX можно создать и править; файлы из других программ — только просмотр'**
  String get toolsFormatsOfficeSub;

  /// No description provided for @editorLeaveTitle.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить изменения?'**
  String get editorLeaveTitle;

  /// No description provided for @editorLeaveWithoutSaving.
  ///
  /// In ru, this message translates to:
  /// **'Выйти без сохранения'**
  String get editorLeaveWithoutSaving;

  /// No description provided for @sheetSubtitle.
  ///
  /// In ru, this message translates to:
  /// **'Таблица · без формул'**
  String get sheetSubtitle;

  /// No description provided for @sheetCellHint.
  ///
  /// In ru, this message translates to:
  /// **'Текст или число'**
  String get sheetCellHint;

  /// No description provided for @sheetInsertRow.
  ///
  /// In ru, this message translates to:
  /// **'Вставить строку перед {name}'**
  String sheetInsertRow(String name);

  /// No description provided for @sheetInsertColumn.
  ///
  /// In ru, this message translates to:
  /// **'Вставить столбец перед {name}'**
  String sheetInsertColumn(String name);

  /// No description provided for @sheetDeleteRow.
  ///
  /// In ru, this message translates to:
  /// **'Удалить строку {name}'**
  String sheetDeleteRow(String name);

  /// No description provided for @sheetDeleteColumn.
  ///
  /// In ru, this message translates to:
  /// **'Удалить столбец {name}'**
  String sheetDeleteColumn(String name);

  /// No description provided for @diagReportBuild.
  ///
  /// In ru, this message translates to:
  /// **'сборка={sha}'**
  String diagReportBuild(Object sha);

  /// No description provided for @diagReportNativeHeap.
  ///
  /// In ru, this message translates to:
  /// **'Native Heap: {mb} МБ'**
  String diagReportNativeHeap(Object mb);

  /// No description provided for @diagReportStorage.
  ///
  /// In ru, this message translates to:
  /// **'Внутреннее хранилище: свободно {free} / {total} МБ'**
  String diagReportStorage(Object free, Object total);

  /// No description provided for @diagReportSaf.
  ///
  /// In ru, this message translates to:
  /// **'SAF-сессии: чтение={read}, запись={write}'**
  String diagReportSaf(Object read, Object write);

  /// No description provided for @diagReportKeys.
  ///
  /// In ru, this message translates to:
  /// **'Keystore по ключам: {keys}'**
  String diagReportKeys(Object keys);

  /// No description provided for @diagReportSubsystems.
  ///
  /// In ru, this message translates to:
  /// **'--- Состояние подсистем ---'**
  String get diagReportSubsystems;

  /// No description provided for @diagReportLock.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка входа: state={state}, настроена={set}'**
  String diagReportLock(Object state, Object set);

  /// No description provided for @diagReportLockFailed.
  ///
  /// In ru, this message translates to:
  /// **'Блокировка входа: ошибка ({error})'**
  String diagReportLockFailed(Object error);

  /// No description provided for @diagReportTrash.
  ///
  /// In ru, this message translates to:
  /// **'Корзина: {stats}'**
  String diagReportTrash(Object stats);

  /// No description provided for @diagReportTrashFailed.
  ///
  /// In ru, this message translates to:
  /// **'Корзина: ошибка ({error})'**
  String diagReportTrashFailed(Object error);

  /// No description provided for @diagReportPlaces.
  ///
  /// In ru, this message translates to:
  /// **'Места и хранилища: мест={places}, серверов={servers}, хранилищ в каталоге={vaults}, в корзине={trash}'**
  String diagReportPlaces(
    Object places,
    Object servers,
    Object vaults,
    Object trash,
  );

  /// No description provided for @diagReportJobs.
  ///
  /// In ru, this message translates to:
  /// **'Журнал задач ({count}): {stats}'**
  String diagReportJobs(Object count, Object stats);

  /// No description provided for @diagReportJobsFailed.
  ///
  /// In ru, this message translates to:
  /// **'Журнал задач: ошибка ({error})'**
  String diagReportJobsFailed(Object error);

  /// No description provided for @diagReportChecks.
  ///
  /// In ru, this message translates to:
  /// **'--- Самопроверка ядра ({count}) ---'**
  String diagReportChecks(Object count);

  /// No description provided for @diagReportChecksTotal.
  ///
  /// In ru, this message translates to:
  /// **'Итог: {stats}'**
  String diagReportChecksTotal(Object stats);

  /// No description provided for @diagBadgeNative.
  ///
  /// In ru, this message translates to:
  /// **'Native: {mb} МБ'**
  String diagBadgeNative(Object mb);

  /// No description provided for @diagBadgeFree.
  ///
  /// In ru, this message translates to:
  /// **'Свободно: {gb} ГБ'**
  String diagBadgeFree(Object gb);

  /// No description provided for @diagBadgeTrash.
  ///
  /// In ru, this message translates to:
  /// **'Корзина: {state} ({count})'**
  String diagBadgeTrash(Object state, Object count);

  /// No description provided for @diagBadgeJobs.
  ///
  /// In ru, this message translates to:
  /// **'Задачи: акт. {active} · ош. {failed}'**
  String diagBadgeJobs(Object active, Object failed);

  /// No description provided for @diagBadgeBuild.
  ///
  /// In ru, this message translates to:
  /// **'сборка {sha}'**
  String diagBadgeBuild(Object sha);

  /// No description provided for @vaultDeleteFailedDiag.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось удалить зашифрованную папку'**
  String get vaultDeleteFailedDiag;

  /// No description provided for @safFolderUnnamed.
  ///
  /// In ru, this message translates to:
  /// **'Папка'**
  String get safFolderUnnamed;

  /// No description provided for @categoryVaults.
  ///
  /// In ru, this message translates to:
  /// **'Зашифрованные'**
  String get categoryVaults;

  /// No description provided for @vaultSearchHint.
  ///
  /// In ru, this message translates to:
  /// **'Поиск во всей зашифрованной папке'**
  String get vaultSearchHint;

  /// No description provided for @vaultSearchNarrow.
  ///
  /// In ru, this message translates to:
  /// **'Показано не всё — уточните запрос.'**
  String get vaultSearchNarrow;

  /// No description provided for @vaultSearchUnread.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось прочитать папок: {count}'**
  String vaultSearchUnread(int count);

  /// No description provided for @vaultMoveTitle.
  ///
  /// In ru, this message translates to:
  /// **'Куда переместить'**
  String get vaultMoveTitle;

  /// No description provided for @vaultMovedCount.
  ///
  /// In ru, this message translates to:
  /// **'Перемещено: {count}'**
  String vaultMovedCount(int count);

  /// No description provided for @vaultDeletedCount.
  ///
  /// In ru, this message translates to:
  /// **'Удалено: {count}'**
  String vaultDeletedCount(int count);

  /// No description provided for @vaultExportedCount.
  ///
  /// In ru, this message translates to:
  /// **'Сохранено незашифрованных копий: {count}'**
  String vaultExportedCount(int count);

  /// No description provided for @vaultDonePartly.
  ///
  /// In ru, this message translates to:
  /// **'Сделано {done} из {total}. {reason}'**
  String vaultDonePartly(int done, int total, String reason);

  /// No description provided for @vaultDeleteManyWarning.
  ///
  /// In ru, this message translates to:
  /// **'Внутри зашифрованной папки корзины нет: выбранное будет удалено навсегда.'**
  String get vaultDeleteManyWarning;

  /// No description provided for @vaultNoSubfolders.
  ///
  /// In ru, this message translates to:
  /// **'Папок здесь нет'**
  String get vaultNoSubfolders;

  /// No description provided for @vaultAlreadyHere.
  ///
  /// In ru, this message translates to:
  /// **'Уже лежит здесь'**
  String get vaultAlreadyHere;

  /// No description provided for @vaultTakePhoto.
  ///
  /// In ru, this message translates to:
  /// **'Снять фото'**
  String get vaultTakePhoto;

  /// No description provided for @vaultPhotoHint.
  ///
  /// In ru, this message translates to:
  /// **'Сразу в «{name}», мимо галереи'**
  String vaultPhotoHint(String name);

  /// No description provided for @vaultPhotosTaken.
  ///
  /// In ru, this message translates to:
  /// **'Зашифровано снимков: {count}'**
  String vaultPhotosTaken(int count);

  /// No description provided for @openedFailed.
  ///
  /// In ru, this message translates to:
  /// **'Не удалось принять файл: он слишком большой или приложение его не отдало'**
  String get openedFailed;

  /// No description provided for @openedChangesKept.
  ///
  /// In ru, this message translates to:
  /// **'Изменённое сохранено в «В приложении»'**
  String get openedChangesKept;

  /// No description provided for @openedAfterTitle.
  ///
  /// In ru, this message translates to:
  /// **'Что сделать с файлом?'**
  String get openedAfterTitle;

  /// No description provided for @openedReturn.
  ///
  /// In ru, this message translates to:
  /// **'Вернуться'**
  String get openedReturn;

  /// No description provided for @openedReturnSub.
  ///
  /// In ru, this message translates to:
  /// **'Копия в Paranoic будет удалена'**
  String get openedReturnSub;

  /// No description provided for @openedKeep.
  ///
  /// In ru, this message translates to:
  /// **'Сохранить'**
  String get openedKeep;

  /// No description provided for @openedKeepSub.
  ///
  /// In ru, this message translates to:
  /// **'Выбрать папку'**
  String get openedKeepSub;

  /// No description provided for @batchRenameTitle.
  ///
  /// In ru, this message translates to:
  /// **'Переименовать по порядку'**
  String get batchRenameTitle;

  /// No description provided for @batchRenameHint.
  ///
  /// In ru, this message translates to:
  /// **'Общее имя, например «Отпуск»'**
  String get batchRenameHint;

  /// No description provided for @batchRenameClash.
  ///
  /// In ru, this message translates to:
  /// **'Такие имена в папке уже есть. Выберите другое.'**
  String get batchRenameClash;

  /// No description provided for @batchRenamed.
  ///
  /// In ru, this message translates to:
  /// **'Переименовано: {count}'**
  String batchRenamed(int count);

  /// No description provided for @batchRenamePartly.
  ///
  /// In ru, this message translates to:
  /// **'Переименованы не все файлы'**
  String get batchRenamePartly;

  /// No description provided for @mediaResumedAt.
  ///
  /// In ru, this message translates to:
  /// **'Продолжаем с {time}'**
  String mediaResumedAt(String time);

  /// No description provided for @shortcutScanner.
  ///
  /// In ru, this message translates to:
  /// **'Сканер'**
  String get shortcutScanner;

  /// No description provided for @shortcutNote.
  ///
  /// In ru, this message translates to:
  /// **'Новая заметка'**
  String get shortcutNote;

  /// No description provided for @shortcutLock.
  ///
  /// In ru, this message translates to:
  /// **'Заблокировать всё'**
  String get shortcutLock;

  /// No description provided for @defaultsTitle.
  ///
  /// In ru, this message translates to:
  /// **'Открывать в Paranoic'**
  String get defaultsTitle;

  /// No description provided for @defaultsSub.
  ///
  /// In ru, this message translates to:
  /// **'Приложение по умолчанию для форматов'**
  String get defaultsSub;

  /// No description provided for @defaultsHow.
  ///
  /// In ru, this message translates to:
  /// **'Нажмите формат. В окне Android выберите Paranoic, затем «Всегда». Android запоминает каждый формат отдельно и разрешает выбирать только вам.'**
  String get defaultsHow;

  /// No description provided for @defaultsBooks.
  ///
  /// In ru, this message translates to:
  /// **'Книги'**
  String get defaultsBooks;

  /// No description provided for @defaultsOwn.
  ///
  /// In ru, this message translates to:
  /// **'Открывает Paranoic'**
  String get defaultsOwn;

  /// No description provided for @defaultsAsk.
  ///
  /// In ru, this message translates to:
  /// **'Android каждый раз спрашивает'**
  String get defaultsAsk;

  /// No description provided for @defaultsAlready.
  ///
  /// In ru, this message translates to:
  /// **'{format} уже открывает Paranoic'**
  String defaultsAlready(String format);

  /// No description provided for @defaultsNoDialog.
  ///
  /// In ru, this message translates to:
  /// **'Android не показал выбор приложения'**
  String get defaultsNoDialog;

  /// No description provided for @defaultsOtherTitle.
  ///
  /// In ru, this message translates to:
  /// **'{format} открывает {app}'**
  String defaultsOtherTitle(String format, String app);

  /// No description provided for @defaultsOtherHow.
  ///
  /// In ru, this message translates to:
  /// **'Android не даёт одному приложению сменить выбор другого. На странице откройте «Открывать по умолчанию» и сбросьте настройки. Потом вернитесь сюда и нажмите формат ещё раз.'**
  String get defaultsOtherHow;

  /// No description provided for @defaultsOpenPage.
  ///
  /// In ru, this message translates to:
  /// **'Страница «{app}»'**
  String defaultsOpenPage(String app);

  /// No description provided for @defaultsClear.
  ///
  /// In ru, this message translates to:
  /// **'Больше не открывать в Paranoic'**
  String get defaultsClear;

  /// No description provided for @defaultsCleared.
  ///
  /// In ru, this message translates to:
  /// **'Выбор сброшен. Android снова будет спрашивать'**
  String get defaultsCleared;

  /// No description provided for @defaultsNotCleared.
  ///
  /// In ru, this message translates to:
  /// **'Android не сбросил выбор. Это можно сделать на странице приложения в настройках'**
  String get defaultsNotCleared;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ru'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ru':
      return AppLocalizationsRu();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
