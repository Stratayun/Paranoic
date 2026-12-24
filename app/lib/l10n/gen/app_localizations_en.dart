// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsShellSubtitle => 'System & appearance';

  @override
  String get licensesTitle => 'Third-party licenses';

  @override
  String licensesSearch(int count) {
    return 'Find package ($count)';
  }

  @override
  String licensesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count licenses',
      one: '1 license',
    );
    return '$_temp0';
  }

  @override
  String get languageSystem => 'System default';

  @override
  String get tabHome => 'Home';

  @override
  String get tabHomeSubtitle => 'Protection active · local';

  @override
  String get tabFiles => 'Files';

  @override
  String get tabFilesSubtitle => 'File management';

  @override
  String get tabMedia => 'Media';

  @override
  String get tabMediaSubtitle => 'Photos · video · audio';

  @override
  String get tabSecurity => 'Security';

  @override
  String get tabSecuritySubtitle => 'Folders, keys and sign-in';

  @override
  String deleteFailure(Object failed, Object total, Object cause) {
    return 'Could not delete $failed of $total: $cause';
  }

  @override
  String deleteOneQuestion(Object name) {
    return 'Delete “$name”?';
  }

  @override
  String deleteManyQuestion(Object count) {
    return 'Delete $count items?';
  }

  @override
  String get commonCancel => 'Cancel';

  @override
  String get commonDelete => 'Delete';

  @override
  String deleteLogged(Object way, Object result) {
    return 'Deletion: $way, $result';
  }

  @override
  String get lockWrongPassword => 'Wrong password';

  @override
  String get lockTooManyAttempts => 'Too many attempts. Please wait';

  @override
  String get lockPasswordTooShort => 'The password is too short';

  @override
  String get lockRecordDamaged => 'The lock record is damaged';

  @override
  String get lockCheckFailed => 'Could not check the password';

  @override
  String lockWaitSeconds(Object reason, Object seconds) {
    return '$reason · wait $seconds s';
  }

  @override
  String get lockFingerprintNotConfirmedUsePassword =>
      'Fingerprint not confirmed. Enter the password';

  @override
  String get lockEnterPassword => 'Enter the app password';

  @override
  String get commonPassword => 'Password';

  @override
  String get lockChecking => 'Checking…';

  @override
  String get lockSignIn => 'Sign in';

  @override
  String get lockByFingerprint => 'With fingerprint';

  @override
  String get lockHonestNote =>
      'The lock closes the way into the app. Only encrypted folders encrypt files.';

  @override
  String get lockPasswordRemoved => 'App password removed';

  @override
  String get lockPasswordSet => 'App password set';

  @override
  String get lockSetPasswordFirst => 'Set an app password first';

  @override
  String get lockNoFingerprintEnrolled =>
      'No fingerprint is set up on this phone';

  @override
  String get lockFingerprintUnavailable =>
      'Fingerprint is not available on this phone';

  @override
  String get lockFingerprintOn => 'Fingerprint sign-in is on';

  @override
  String get lockFingerprintNotConfirmed => 'Fingerprint not confirmed';

  @override
  String get lockAppPassword => 'App password';

  @override
  String get lockPasswordIsSet => 'Set · the app opens only with it';

  @override
  String get lockPasswordNotSet => 'Not set · the app opens without a password';

  @override
  String get commonChange => 'Change';

  @override
  String get commonSet => 'Set';

  @override
  String get commonRemove => 'Remove';

  @override
  String get lockFingerprintSignIn => 'Fingerprint sign-in';

  @override
  String get lockFingerprintCaption => 'Quick sign-in instead of the password';

  @override
  String get lockSettingsNote =>
      'The lock closes the way into the app but does not encrypt files. For encryption, use encrypted folders.';

  @override
  String get lockConfirmPassword => 'Confirm the password';

  @override
  String get lockEnterCurrent => 'Enter the current password';

  @override
  String lockMinLength(Object count) {
    return 'At least $count characters';
  }

  @override
  String get lockPasswordsDiffer => 'The passwords do not match';

  @override
  String get lockCurrentPassword => 'Current password';

  @override
  String get lockNewPassword => 'New password';

  @override
  String get lockRepeatNewPassword => 'Repeat the new password';

  @override
  String lockForgottenNote(Object count) {
    return 'At least $count characters. A forgotten app password can only be reset by clearing the app\'s data.';
  }

  @override
  String get commonDone => 'Done';

  @override
  String get cloudTitle => 'Own server';

  @override
  String get cloudNoConnections => 'No connections';

  @override
  String cloudConnectedCount(Object count) {
    return 'Connected: $count';
  }

  @override
  String get cloudEmptyRemark =>
      'Your files are where you decide. Nobody in between.';

  @override
  String get cloudServers => 'Servers';

  @override
  String get cloudConnectedInFiles => 'Connected · in Files';

  @override
  String get commonConnect => 'Connect';

  @override
  String get cloudWebdavSubtitle => 'Own server, NAS';

  @override
  String get cloudNextcloudSubtitle => 'Over WebDAV, app password';

  @override
  String get cloudPasswordNote =>
      'The server password is stored only sealed with the device key. The app goes online only on your command.';

  @override
  String get cloudNextcloudSheetSubtitle => 'Server address and app password';

  @override
  String get cloudWebdavSheetSubtitle => 'WebDAV folder address';

  @override
  String get cloudServerAddress => 'Server address';

  @override
  String get cloudAddressHttps => 'Address (https://…)';

  @override
  String get cloudLogin => 'Login';

  @override
  String get cloudAppPassword => 'App password';

  @override
  String get cloudConnecting => 'Connecting…';

  @override
  String cloudConnectedNotice(Object name) {
    return '“$name” is connected and in Files';
  }

  @override
  String get cloudLoginRefused =>
      'The server did not accept the login or password.';

  @override
  String get cloudConnectFailed =>
      'Could not connect. Check the address (https is required) and the network.';

  @override
  String get cloudWebdavServer => 'WebDAV server';

  @override
  String get cloudForgetServer => 'Forget the server';

  @override
  String get cloudForgetSubtitle => 'Files on the server are not touched';

  @override
  String cloudForgotten(Object name) {
    return '“$name” forgotten, password deleted';
  }

  @override
  String cloudForgetBusy(Object name) {
    return 'Could not forget “$name”: it is in use';
  }

  @override
  String get cloudTrustNote =>
      'Connect only servers you trust. The server\'s owner sees everything stored there unencrypted: for private files, create an encrypted folder on the server.';

  @override
  String get labelFavorites => 'Favorites';

  @override
  String get categoryPhoto => 'Photos';

  @override
  String get categoryVideo => 'Video';

  @override
  String get categoryAudio => 'Audio';

  @override
  String get categoryDocuments => 'Documents';

  @override
  String get categoryArchives => 'Archives';

  @override
  String get categoryDownloads => 'Downloads';

  @override
  String get mediaAll => 'All';

  @override
  String get mediaAlbums => 'Albums';

  @override
  String get securityKeyNotCreated => 'The app key has not been created yet';

  @override
  String get vaultSaveCopy => 'Save a copy';

  @override
  String get commonClose => 'Close';

  @override
  String get viewerZoom => 'Zoom';

  @override
  String get spaceDevice => 'On the device';

  @override
  String get spaceApp => 'In the app';

  @override
  String openAsTextFailed(Object name) {
    return 'Could not open “$name” as text';
  }

  @override
  String get openingElsewhere => 'Opening in another app';

  @override
  String noAppForExtension(Object ext) {
    return 'No app for .$ext';
  }

  @override
  String get errorCause => 'Technical cause';

  @override
  String get errorStack => 'Stack (no personal paths)';

  @override
  String get errorCopy => 'Copy the error';

  @override
  String get errorCopied => 'Error details copied';

  @override
  String get commonDetails => 'Details';

  @override
  String get recentTitle => 'Recent files';

  @override
  String get recentOff => 'History is off';

  @override
  String get recentOffRemark =>
      'Remembering is turned on in the Home settings.';

  @override
  String get recentUnavailable => 'History unavailable';

  @override
  String get recentReopen => 'Open the list again.';

  @override
  String get recentEmpty => 'History is empty';

  @override
  String get recentEmptyRemark => 'Opened files will appear here.';

  @override
  String get zipReadFailed => 'Could not read the ZIP archive.';

  @override
  String sizeBytes(Object n) {
    return '$n B';
  }

  @override
  String sizeKb(Object n) {
    return '$n KB';
  }

  @override
  String sizeMb(Object n) {
    return '$n MB';
  }

  @override
  String get zipInMemory => 'Archive in memory';

  @override
  String zipSummary(Object count) {
    return 'ZIP · $count files · view only';
  }

  @override
  String get commonFolder => 'Folder';

  @override
  String get zipMemoryNote =>
      'The archive is read in memory, nothing is written to disk.';

  @override
  String get startJournalDamaged =>
      'The operations journal failed its integrity check: it has unprotected records although the device key already exists. That is what tampering looks like, so the journal was not opened. Your data is unchanged.';

  @override
  String get startKeyUnavailable =>
      'The operations journal is protected by the device key, and the key is unavailable now (the keyring is closed or the key was deleted). Your data is unchanged.';

  @override
  String get startCoreMissing =>
      'The Paranoic core is missing from this build. Reinstall the app from a trusted source.';

  @override
  String get startCoreFailed =>
      'The core could not open the app\'s data. Your data is unchanged.';

  @override
  String get startTitle => 'Paranoic did not open its data';

  @override
  String startCode(Object code) {
    return 'Code: $code';
  }

  @override
  String get jobNewFolder => 'New folder';

  @override
  String get jobNewFile => 'New file';

  @override
  String get jobCopy => 'Copying';

  @override
  String get jobMove => 'Moving';

  @override
  String get jobDelete => 'Deleting';

  @override
  String get jobRename => 'Renaming';

  @override
  String get jobRecovery => 'Recovery';

  @override
  String get jobSave => 'Saving';

  @override
  String get jobFailed => 'Not done';

  @override
  String get jobCancelled => 'Cancelled';

  @override
  String get jobAttention => 'Needs attention';

  @override
  String get appFolderUnavailable => 'The app folder is unavailable';

  @override
  String get documentsSubtitle => 'PDF, Office, books and text';

  @override
  String get notesNew => 'New note';

  @override
  String get textNew => 'New text';

  @override
  String get documentsUnavailable => 'Documents unavailable';

  @override
  String get commonRefreshList => 'Refresh the list.';

  @override
  String get documentsPartial => 'Only part of the documents is shown.';

  @override
  String get documentsNotFound => 'No documents found';

  @override
  String get documentsNoteRemark => 'Create a note — it stays inside the app.';

  @override
  String get documentsFromPlaces =>
      'Files from connected places will appear here.';

  @override
  String get placeAppFolder => 'App folder';

  @override
  String get placeInternal => 'Internal memory';

  @override
  String get placeInternalShort => 'Memory';

  @override
  String get placeRemovable => 'Removable drive';

  @override
  String get placeDrive => 'Drive';

  @override
  String get placeReadOnly => 'read-only';

  @override
  String get fileOpenPreview => 'Open / preview';

  @override
  String get fileOpen => 'Open';

  @override
  String get fileOpenWith => 'Open with';

  @override
  String get fileProperties => 'Properties';

  @override
  String get fileSelect => 'Select';

  @override
  String get fileCopy => 'Copy';

  @override
  String get fileMove => 'Move';

  @override
  String get fileRename => 'Rename';

  @override
  String get fileToArchive => 'To archive';

  @override
  String get fileShare => 'Share';

  @override
  String get fileTransfer => 'Transfer';

  @override
  String get fileLabels => 'File labels';

  @override
  String get fileMore => 'More';

  @override
  String filesItemsCount(Object count) {
    return '$count items';
  }

  @override
  String filesCopyItem(Object what) {
    return 'Copy $what';
  }

  @override
  String filesMoveItem(Object what) {
    return 'Move $what';
  }

  @override
  String get filesDestination => 'Destination';

  @override
  String get filesReadOnlyPlace => 'This location is read-only';

  @override
  String get filesCopyHere => 'Copy here';

  @override
  String get filesMoveHere => 'Move here';

  @override
  String get commonOperationFailed => 'Operation failed';

  @override
  String get filesInvalidOrExistingName =>
      'This name already exists or is invalid';

  @override
  String get filesNoAppForFile => 'No app found for this file';

  @override
  String filesDeletedItem(Object what) {
    return 'Deleted: $what';
  }

  @override
  String get filesDeleteIncomplete => 'Deletion did not complete';

  @override
  String get labelArchive => 'Archive';

  @override
  String get commonCreate => 'Create';

  @override
  String get filesCreateFolder => 'Folder';

  @override
  String get filesScanDocument => 'Document scan';

  @override
  String get filesEncryptedVault => 'Encrypted folder';

  @override
  String get filesCreateFolderFailed => 'Failed to create folder';

  @override
  String get filesSortTitle => 'Sort';

  @override
  String get filesSortSubtitle => 'Saved in Settings → Files';

  @override
  String get filesSortByName => 'By name';

  @override
  String get filesSortByDate => 'By date';

  @override
  String get filesSortBySize => 'By size';

  @override
  String get filesSortByType => 'By type';

  @override
  String filesCopyQuoted(Object name) {
    return 'Copy \"$name\"';
  }

  @override
  String filesMoveQuoted(Object name) {
    return 'Move \"$name\"';
  }

  @override
  String get filesCopyFailed => 'Failed to copy file';

  @override
  String get filesMoveFailed => 'Failed to move file';

  @override
  String filesRenamed(Object name) {
    return 'Renamed: $name';
  }

  @override
  String get filesAddedToFavorites => 'Added to Favorites';

  @override
  String get filesRemovedFromFavorites => 'Removed from Favorites';

  @override
  String get filesFavoritesUpdateFailed => 'Failed to update Favorites';

  @override
  String filesDeletedQuoted(Object name) {
    return 'Deleted: \"$name\"';
  }

  @override
  String get filesShowLocation => 'Show location';

  @override
  String get filesRemoveFromFavorites => 'Remove from Favorites';

  @override
  String get filesAddToFavorites => 'Add to Favorites';

  @override
  String get filesKindImage => 'Image';

  @override
  String get filesContentTypeUnknown => 'Not detected from content';

  @override
  String get commonReadFailed => 'Failed to read';

  @override
  String get filesPropWhere => 'Location';

  @override
  String get filesPropSize => 'Size';

  @override
  String get filesPropModified => 'Modified';

  @override
  String get filesPropContentType => 'Content type';

  @override
  String get commonChecking => 'Checking…';

  @override
  String get filesComputeHash => 'Compute';

  @override
  String get filesComputing => 'Computing…';

  @override
  String get commonBack => 'Back';

  @override
  String get filesPlaceRoot => 'Place root';

  @override
  String get filesHere => 'Here';

  @override
  String get pickerChooseFolder => 'Choose folder';

  @override
  String get pickerSelectThisFolder => 'Select this folder';

  @override
  String get pickerChooseFiles => 'Choose files';

  @override
  String get commonAdd => 'Add';

  @override
  String pickerFileTooLarge(Object limit) {
    return 'Larger than $limit: this file won\'t fit here';
  }

  @override
  String get pickerReadFolderFailed => 'Failed to read folder';

  @override
  String get commonNothingFound => 'Nothing found';

  @override
  String get commonFolderEmpty => 'Folder is empty';

  @override
  String get pickerNoSubfolders => 'No subfolders';

  @override
  String get pickerUp => 'Up';

  @override
  String pickerSearchFileIn(Object title) {
    return 'Search file in \"$title\"';
  }

  @override
  String pickerSearchFolderIn(Object title) {
    return 'Search folder in \"$title\"';
  }

  @override
  String get filesUnpinTabFirst => 'Unpin the tab first';

  @override
  String get filesTabPinned => 'Tab pinned';

  @override
  String get filesTabUnpinned => 'Tab unpinned';

  @override
  String get filesAllDocuments => 'All documents';

  @override
  String get filesDownloadsSubtitle => 'Received files';

  @override
  String commonObjectsCount(Object count) {
    return 'Items: $count';
  }

  @override
  String get toolScannerTitle => 'Scanner';

  @override
  String get toolScannerSubtitle => 'Photos and scans to PDF';

  @override
  String get toolTransferTitle => 'QR transfer';

  @override
  String get toolTransferSubtitle => 'Locally without cloud';

  @override
  String get filesSearchHint => 'Search files and folders';

  @override
  String get filesPlacesSection => 'STORAGE PLACES';

  @override
  String filesUsedSpace(Object value) {
    return 'Used $value';
  }

  @override
  String get filesDeviceFolders => 'Device folders';

  @override
  String get filesConnectFolder => 'Connect folder';

  @override
  String get filesConnectFolderSubtitle => 'Folder on device or SD card';

  @override
  String get filesCloudSubtitle => 'WebDAV · Nextcloud · trusted only';

  @override
  String get filesToolsSection => 'FILE TOOLS';

  @override
  String get vaultFolderTitle => 'Encrypted folder';

  @override
  String get filesPlacesTitle => 'Places';

  @override
  String get filesFilterInFolder => 'Filter in folder…';

  @override
  String get filesSearchEverywhere => 'Everywhere';

  @override
  String get filesPlaceTitle => 'Place';

  @override
  String get filesFolderOnDevice => 'Folder on device';

  @override
  String get filesNotConnected => 'Not connected';

  @override
  String get filesTrashTitle => 'Trash';

  @override
  String get filesCannotConnectFolder => 'This folder cannot be connected';

  @override
  String filesConnectedPlace(Object title) {
    return 'Connected: $title';
  }

  @override
  String filesSelectedCount(Object count) {
    return 'Selected $count';
  }

  @override
  String get commonEmpty => 'Empty';

  @override
  String get filesDualPane => 'Dual pane';

  @override
  String commonSelectedColon(Object count) {
    return 'Selected: $count';
  }

  @override
  String get filesSecondPane => 'Second pane';

  @override
  String get filesSecondPaneSwitch => 'Second pane · switch place';

  @override
  String get filesMoveShort => 'Move';

  @override
  String get filesSelectInLeftPane => 'Select files in the left pane';

  @override
  String filesSelectedLeft(Object count) {
    return 'Selected on left: $count';
  }

  @override
  String get filesStoragesHeader => 'Storage';

  @override
  String get filesQuickAccessHeader => 'Quick access';

  @override
  String get filesBookmarks => 'Bookmarks';

  @override
  String get filesRecentShort => 'Recent';

  @override
  String get monthJan => 'Jan';

  @override
  String get monthFeb => 'Feb';

  @override
  String get monthMar => 'Mar';

  @override
  String get monthApr => 'Apr';

  @override
  String get monthMay => 'May';

  @override
  String get monthJun => 'Jun';

  @override
  String get monthJul => 'Jul';

  @override
  String get monthAug => 'Aug';

  @override
  String get monthSep => 'Sep';

  @override
  String get monthOct => 'Oct';

  @override
  String get monthNov => 'Nov';

  @override
  String get monthDec => 'Dec';

  @override
  String get filesPropType => 'Type';

  @override
  String get filesPropLocation => 'Location';

  @override
  String get usageApps => 'Apps';

  @override
  String get usageSystem => 'System';

  @override
  String get usageOtherFiles => 'Other files';

  @override
  String fileCopyNameWithExt(Object stem, Object ext) {
    return '$stem (copy)$ext';
  }

  @override
  String fileCopyName(Object name) {
    return '$name (copy)';
  }

  @override
  String folderWithDate(Object date) {
    return 'Folder$date';
  }

  @override
  String get unitB => 'B';

  @override
  String get unitKb => 'KB';

  @override
  String get unitMb => 'MB';

  @override
  String get unitGb => 'GB';

  @override
  String get unitTb => 'TB';

  @override
  String get homeRecentCleared => 'Recent history cleared';

  @override
  String get homeRecentClearFailed => 'Failed to clear history';

  @override
  String get storageStatusCritical => 'Critical';

  @override
  String get storageStatusLow => 'Low space';

  @override
  String get storageStatusOk => 'Healthy';

  @override
  String get homeDeviceStorage => 'Device storage';

  @override
  String get homeCalculating => 'Calculating…';

  @override
  String homeStorageUsedOfTotal(Object used, Object total) {
    return '$used of $total GB';
  }

  @override
  String homeSliceGb(Object title, Object gb) {
    return '$title $gb GB';
  }

  @override
  String get homeTasksTitle => 'Tasks';

  @override
  String get homeTasksIdle => 'No active tasks';

  @override
  String get homeTimeRecently => 'Recently';

  @override
  String homeTimeToday(Object hh, Object mm) {
    return 'Today · $hh:$mm';
  }

  @override
  String homeTimeYesterday(Object hh, Object mm) {
    return 'Yesterday · $hh:$mm';
  }

  @override
  String get homeRecentTitle => 'Recent';

  @override
  String get homeRecentDisabled => 'Recent history is turned off in Settings.';

  @override
  String get homeRecentEmptyNote =>
      'Opened files will appear here. Contents of encrypted folders are never recorded.';

  @override
  String get homeRecentHiddenNote => 'Turn off name hiding to view';

  @override
  String get homeAllHistory => 'All history →';

  @override
  String get workspaceDocsSub => 'PDF, Office, text';

  @override
  String get toolCleanupTitle => 'Cleanup';

  @override
  String get workspaceCleanupSub => 'Duplicates and sizes';

  @override
  String get workspaceTrashSub => 'Deleted files';

  @override
  String get commonSearch => 'Search';

  @override
  String get workspaceSearchSub => 'Across all places';

  @override
  String get workspaceRecentSub => 'Full history';

  @override
  String sizeGb(Object n) {
    return '$n GB';
  }

  @override
  String workspaceAlreadyPinned(Object title) {
    return '“$title” is already in favorites';
  }

  @override
  String workspacePinnedValue(Object value) {
    return 'Pinned: $value';
  }

  @override
  String get workspacePinTitle => 'Add to favorites';

  @override
  String get workspacePinSubtitle => 'A folder, a place or a tool';

  @override
  String get workspacePinDeviceFolder => 'Folder';

  @override
  String get workspacePinDeviceFolderSub => 'Choose on the phone or a drive';

  @override
  String get workspacePlacesSection => 'PLACES';

  @override
  String get commonFolders => 'Folders';

  @override
  String get workspaceToolsSection => 'TOOLS';

  @override
  String get workspacePinFolderTitle => 'Add a folder';

  @override
  String get workspacePinAction => 'Add';

  @override
  String get commonRoot => 'Root';

  @override
  String get workspaceReorder => 'Reorder';

  @override
  String get workspaceEmptyTitle => 'Nothing here yet';

  @override
  String get workspaceEmptyBody =>
      'Star a file or folder in its ⋮ menu, or add a place or a tool from here.';

  @override
  String get workspaceAddPin => 'Add';

  @override
  String get workspaceFavoriteFilesSection => 'FOLDERS AND FILES';

  @override
  String get workspaceSubtitle => 'Places, tools, folders and files';

  @override
  String get galleryNoDate => 'No date';

  @override
  String get commonToday => 'Today';

  @override
  String get commonYesterday => 'Yesterday';

  @override
  String get monthJanFull => 'January';

  @override
  String get monthFebFull => 'February';

  @override
  String get monthMarFull => 'March';

  @override
  String get monthAprFull => 'April';

  @override
  String get monthMayFull => 'May';

  @override
  String get monthJunFull => 'June';

  @override
  String get monthJulFull => 'July';

  @override
  String get monthAugFull => 'August';

  @override
  String get monthSepFull => 'September';

  @override
  String get monthOctFull => 'October';

  @override
  String get monthNovFull => 'November';

  @override
  String get monthDecFull => 'December';

  @override
  String get gallerySortLargest => 'Largest first';

  @override
  String get galleryAllShots => 'All shots';

  @override
  String galleryPreviewUnavailable(Object ext) {
    return 'Built-in preview for $ext is not available yet.';
  }

  @override
  String get commonOpenInOtherApp => 'Open in another app';

  @override
  String get galleryOpenOtherFailed => 'Failed to open file in another app';

  @override
  String get galleryImportTitle => 'Import to Media';

  @override
  String get galleryImportDest => 'Copy destination';

  @override
  String get galleryImportHere => 'Import here';

  @override
  String get galleryImportFailed => 'Failed to import files';

  @override
  String galleryImportedPartial(Object ok, Object total) {
    return 'Imported $ok of $total';
  }

  @override
  String galleryImportedCount(Object count) {
    return 'Imported: $count';
  }

  @override
  String galleryMoveCount(Object count) {
    return 'Move ($count)';
  }

  @override
  String galleryCopyCount(Object count) {
    return 'Copy ($count)';
  }

  @override
  String galleryMoveStart(Object total) {
    return 'Moving: 0 of $total…';
  }

  @override
  String galleryCopyStart(Object total) {
    return 'Copying: 0 of $total…';
  }

  @override
  String galleryMoveProgress(Object done, Object total) {
    return 'Moving: $done of $total…';
  }

  @override
  String galleryCopyProgress(Object done, Object total) {
    return 'Copying: $done of $total…';
  }

  @override
  String galleryMovedPartial(Object ok, Object total) {
    return 'Moved $ok of $total';
  }

  @override
  String galleryCopiedPartial(Object ok, Object total) {
    return 'Copied $ok of $total';
  }

  @override
  String galleryMovedCount(Object count) {
    return 'Moved: $count';
  }

  @override
  String galleryCopiedCount(Object count) {
    return 'Copied: $count';
  }

  @override
  String get gallerySelectMediaForClean =>
      'Select photos or videos to strip metadata';

  @override
  String get galleryCleanAndroidOnly =>
      'Metadata cleaning is currently available on Android';

  @override
  String galleryCleanStart(Object total) {
    return 'Clean copies: 0 of $total…';
  }

  @override
  String galleryCleanCreating(Object count) {
    return 'Creating clean copies ($count)…';
  }

  @override
  String galleryCleanProgress(Object done, Object total) {
    return 'Clean copies: $done of $total…';
  }

  @override
  String galleryCleanPartial(Object ok, Object total) {
    return 'Clean copies: $ok of $total';
  }

  @override
  String galleryCleanDone(Object count) {
    return 'Clean copies ready: $count · originals untouched';
  }

  @override
  String get gallerySortAndSettings => 'Sort & settings';

  @override
  String get galleryMediaSection => 'Media section';

  @override
  String get gallerySortNewest => 'Newest';

  @override
  String get gallerySortOldest => 'Oldest';

  @override
  String get commonName => 'Name';

  @override
  String get galleryGridView => 'Grid view';

  @override
  String get galleryGrid3 => '3 per row';

  @override
  String get galleryGrid4 => '4 per row';

  @override
  String get galleryGrid5 => '5 per row';

  @override
  String get galleryGroupByDay => 'Group by day';

  @override
  String get galleryMuteVideos => 'Mute videos by default';

  @override
  String get galleryShowPhotoInfo => 'Show photo details below image';

  @override
  String get gallerySourceFolders => 'Source folders';

  @override
  String galleryShowAllHidden(Object count) {
    return 'Show all ($count hidden)';
  }

  @override
  String get gallerySourceFoldersHint =>
      'Disable unwanted folders (e.g. WhatsApp voice notes) so they don\'t clutter Gallery and Audio.';

  @override
  String get galleryFoldersAfterScan => 'Folders will appear after media scan';

  @override
  String commonKindFilesCount(Object kind, Object count) {
    return '$kind · $count files';
  }

  @override
  String get commonWorking => 'Working…';

  @override
  String get galleryMultiSelectHint => 'Long press or tap to add files';

  @override
  String get galleryRecentMedia => 'Recent media';

  @override
  String galleryHiddenFoldersCount(Object count) {
    return 'Hidden folders: $count';
  }

  @override
  String get gallerySearchHint => 'Search photos, videos and audio';

  @override
  String get galleryNoAudio => 'No audio found';

  @override
  String get galleryNoStarred => 'Starred items';

  @override
  String get galleryNoPhotoVideo => 'No photos or videos here yet';

  @override
  String get galleryTryAnotherQuery => 'Try another word or clear the filter';

  @override
  String get galleryStarTip => 'Star a file via More → File labels → Favorites';

  @override
  String get gallerySearchingPlaces => 'Searching across all connected places';

  @override
  String get galleryActionCopy => 'Copy';

  @override
  String get galleryActionMove => 'Move';

  @override
  String get galleryActionStripExif => 'No EXIF';

  @override
  String get galleryNoAlbums => 'No albums yet';

  @override
  String get photoEditorAndroidOnly =>
      'Saving photo edits is currently available on Android';

  @override
  String photoEditorSavedCopy(Object name) {
    return 'Saved copy: $name';
  }

  @override
  String get commonSaveCopyFailed => 'Failed to save copy';

  @override
  String get commonEdit => 'Edit';

  @override
  String photoEditorSubtitle(Object name) {
    return '$name · original untouched';
  }

  @override
  String get commonReset => 'Reset';

  @override
  String get photoEditorRotate => 'Rotate';

  @override
  String get photoEditorFlip => 'Flip';

  @override
  String get commonSaving => 'Saving…';

  @override
  String get photoEditorCrop => 'Crop';

  @override
  String get photoEditorOriginal => 'Original';

  @override
  String get photoEditorBrightness => 'Brightness';

  @override
  String get viewerOpenDocFailed =>
      'Failed to open. The file may be damaged or the document worker is unavailable in this build.';

  @override
  String commonOfTotal(Object current, Object total) {
    return '$current of $total';
  }

  @override
  String get viewerNoFileAccess => 'No access to this file.';

  @override
  String get viewerPhotoTooLarge =>
      'Photo exceeds the size or resolution limit for viewing.';

  @override
  String get viewerPhotoCorrupt =>
      'Failed to read image. The file may be damaged.';

  @override
  String get viewerPhotoUnavailable =>
      'Photo viewing is temporarily unavailable.';

  @override
  String get viewerPhotoOpenFailed =>
      'Failed to open photo. Check the format and file availability.';

  @override
  String get commonRetry => 'Retry';

  @override
  String get viewerCustomMetaTitle => 'Custom metadata';

  @override
  String get viewerCustomMetaSub =>
      'Creates a clean copy without GPS or camera model';

  @override
  String get viewerMetaAuthor => 'Author';

  @override
  String get viewerMetaAuthorHint => 'Name or signature';

  @override
  String get viewerMetaDescription => 'Description';

  @override
  String get viewerMetaDescriptionHint => 'Note or comment';

  @override
  String get viewerMetaDate => 'Date';

  @override
  String get viewerMetaDateHint => 'YYYY:MM:DD HH:MM:SS';

  @override
  String get viewerSaveCopyWithTags => 'Save copy with tags';

  @override
  String get viewerSavingWithMeta => 'Saving copy with metadata…';

  @override
  String commonSavedItem(Object name) {
    return 'Saved: $name';
  }

  @override
  String get viewerWriteMetaFailed => 'Failed to write metadata';

  @override
  String get viewerInfoAndMeta => 'Details & metadata';

  @override
  String get commonFile => 'File';

  @override
  String get viewerInPlaceRoot => 'In place root';

  @override
  String get viewerInVault => 'In encrypted folder';

  @override
  String get viewerMetaCamera => 'Camera';

  @override
  String get viewerMetaTaken => 'Date taken';

  @override
  String get viewerMetaGps => 'GPS location';

  @override
  String get viewerMetaPresent => 'Present in file';

  @override
  String get viewerIsolation => 'Isolation';

  @override
  String get viewerPhotoIsolated => 'Image is decoded in an isolated process';

  @override
  String get viewerStripMeta => 'Strip metadata';

  @override
  String get viewerCreatingCleanCopy => 'Creating clean copy…';

  @override
  String viewerCleanCopySaved(Object name) {
    return 'Clean copy: $name';
  }

  @override
  String get viewerStripMetaFailed => 'Failed to strip metadata';

  @override
  String get viewerCustomTags => 'Custom tags';

  @override
  String get viewerRotate => 'Rotate';

  @override
  String get viewerFilmstrip => 'Strip';

  @override
  String get viewerExportToEdit =>
      'Export a copy from the encrypted folder first to edit';

  @override
  String get commonNext => 'Next';

  @override
  String get viewerFitScreen => 'Fit';

  @override
  String get viewerOtherAppSub => 'Another app on this device';

  @override
  String get viewerAddToFavorites => 'Add to Favorites';

  @override
  String get viewerCleanCopyTitle => 'Copy without metadata';

  @override
  String get viewerCleanCopySub =>
      'Removes EXIF, GPS and tags · original untouched';

  @override
  String get viewerDocSearchTitle => 'Search in document';

  @override
  String get viewerPdfPageRemoved => 'This page was removed from the copy';

  @override
  String get viewerPdfPageNote => 'Page note';

  @override
  String get viewerPdfNoteHint => 'Note text';

  @override
  String get viewerExportToSaveCopy =>
      'Export the file from the encrypted folder first to save a copy';

  @override
  String get viewerPdfExportAndroidOnly =>
      'Saving an annotated PDF copy is currently available on Android';

  @override
  String viewerPdfSavingCopy(Object count) {
    return 'Saving PDF copy ($count p.)…';
  }

  @override
  String viewerSavedCopyUntouched(Object name) {
    return 'Saved: $name · original untouched';
  }

  @override
  String get viewerPdfSaveCopyFailed => 'Failed to save PDF copy';

  @override
  String get viewerPdfPages => 'Pages';

  @override
  String get viewerPdfPagesSub => 'Order and deletions are saved in a copy';

  @override
  String viewerPageNumber(Object num) {
    return 'Page $num';
  }

  @override
  String get viewerToolScroll => 'Scroll';

  @override
  String get viewerToolPen => 'Pen';

  @override
  String get viewerToolHighlighter => 'Highlighter';

  @override
  String get viewerToolText => 'Text';

  @override
  String get viewerToolSignature => 'Signature';

  @override
  String get viewerDocumentTitle => 'Document';

  @override
  String viewerDocumentPages(Object count) {
    return 'Document · $count p.';
  }

  @override
  String get viewerReadingTheme => 'Reading theme';

  @override
  String get viewerThemeLight => 'Light';

  @override
  String get viewerThemeSepia => 'Sepia';

  @override
  String get viewerThemeDark => 'Dark';

  @override
  String get viewerNoBookmarksHint =>
      'No bookmarks. The bookmark icon at the top marks the current page.';

  @override
  String get viewerReadingMode => 'Reading mode';

  @override
  String get viewerReadingModeSub => 'No bars · double-tap to restore';

  @override
  String get viewerPagesOrderSub => 'Order and delete';

  @override
  String get viewerNoAppShort => 'No app found';

  @override
  String viewerPdfEditPageStatus(Object current, Object total) {
    return 'Edit · page $current of $total';
  }

  @override
  String viewerPdfPageZoomStatus(Object current, Object total, Object zoom) {
    return 'Page $current of $total · $zoom%';
  }

  @override
  String get viewerSearchHint => 'Word or phrase';

  @override
  String get commonFind => 'Find';

  @override
  String get archivePasswordTitle => 'Archive password';

  @override
  String archiveExtractAllFolder(Object name) {
    return '$name (files)';
  }

  @override
  String archiveExtractSelectedFolder(Object name) {
    return '$name (selected)';
  }

  @override
  String archiveExtractedTo(Object folder) {
    return 'Extracted to \"$folder\"';
  }

  @override
  String archiveExtractFailed(Object folder) {
    return 'Failed to extract. Folder \"$folder\" may already exist.';
  }

  @override
  String get archiveKind7z => '7z archive';

  @override
  String get archiveKindZip => 'ZIP archive';

  @override
  String get archiveWithPassword => 'Password-protected';

  @override
  String get archiveWithoutPassword => 'No password';

  @override
  String get archiveSafetyCheck => 'Content check';

  @override
  String get archiveSafetySub =>
      'Paths stay inside folder, parsed in an isolated process';

  @override
  String get archiveTotalSize => 'Size';

  @override
  String archiveSizeInFiles(Object size, Object count) {
    return '$size in $count files';
  }

  @override
  String get archiveWeakCryptoTitle => 'Weak encryption';

  @override
  String get archiveWeakCryptoSub => 'ZipCrypto is obsolete';

  @override
  String get commonNothingSelected => 'Nothing selected';

  @override
  String get archiveExtracting => 'Extracting…';

  @override
  String get commonAll => 'All';

  @override
  String get archiveExtract => 'Extract';

  @override
  String get viewerOpenWithShort => 'Open with…';

  @override
  String get archiveZipCryptoWarning =>
      'Some files use legacy ZipCrypto — weak protection.';

  @override
  String get archiveReadNote =>
      'Archive is read without unpacking. \"Extract all\" creates a folder beside the archive.';

  @override
  String get bookTocTitle => 'Table of contents';

  @override
  String get bookNoHeadings => 'No headings found';

  @override
  String bookSectionsCount(Object count) {
    return 'Sections: $count';
  }

  @override
  String get bookSliderTip =>
      'Use the bottom slider to jump quickly to any place in the book.';

  @override
  String get bookReadingSettings => 'Reading settings';

  @override
  String get bookChapterJump => 'Jump to chapter';

  @override
  String viewerSpreadsheetZoom(Object zoom) {
    return 'Spreadsheet · $zoom%';
  }

  @override
  String viewerDocumentProgressZoom(Object progress, Object zoom) {
    return 'Document · $progress% · $zoom%';
  }

  @override
  String get viewerDocumentTruncated =>
      'Only part is shown: the document exceeds the viewer limit.';

  @override
  String get mediaPlaybackUnsupported => 'This format cannot be played.';

  @override
  String get mediaMutedBadge => 'muted';

  @override
  String get videoTrimExportFirst =>
      'Export the video from the encrypted folder first to trim';

  @override
  String get videoTrimAndroidOnly =>
      'Video trimming is currently available on Android';

  @override
  String get videoTrimWaitDuration => 'Wait for the video duration to load';

  @override
  String get videoTrimTooShort => 'Select a clip longer than 0.5 s';

  @override
  String get videoTrimSaving => 'Saving clip…';

  @override
  String get videoTrimSuffix => 'clip';

  @override
  String videoTrimSaved(Object name) {
    return 'Clip saved: $name';
  }

  @override
  String get videoTrimSaveFailed => 'Failed to save clip';

  @override
  String get videoCleanCreating => 'Creating clean video copy…';

  @override
  String get commonInfo => 'Details';

  @override
  String get videoPropFrame => 'Frame';

  @override
  String get mediaPropDuration => 'Duration';

  @override
  String get mediaPropReading => 'Reading';

  @override
  String get mediaReadDirect => 'Directly from device folder';

  @override
  String get mediaReadThroughCore => 'Through core, no copy on disk';

  @override
  String get videoCleanSub => 'Removes GPS and service tags · lossless';

  @override
  String videoTrimRange(Object start, Object end, Object length) {
    return 'Clip $start–$end · $length';
  }

  @override
  String get commonExport => 'Export';

  @override
  String get audioPlayerBadge => 'AUDIO';

  @override
  String editorSavedName(Object name) {
    return 'Saved · $name';
  }

  @override
  String editorSaveFailedName(Object name) {
    return 'Failed to save · $name';
  }

  @override
  String get editorFileChangedTitle => 'File changed';

  @override
  String get editorFileChangedSub =>
      'It was modified elsewhere after opening. It was not overwritten.';

  @override
  String get editorSaveAsCopy => 'Save edits as a copy';

  @override
  String editorSavedAs(Object name) {
    return 'Saved as \"$name\"';
  }

  @override
  String get editorInsertBlockTitle => 'Insert block';

  @override
  String get editorMarkdownSub => 'Markdown formatting';

  @override
  String get editorHeadingsSection => 'HEADINGS & TEXT';

  @override
  String get editorMdH1 => 'H1 Heading';

  @override
  String get editorMdH2 => 'H2 Section';

  @override
  String get editorMdH3 => 'H3 Subsection';

  @override
  String get editorMdBold => 'Bold';

  @override
  String get editorMdItalic => 'Italic';

  @override
  String get editorMdStrike => 'Strikethrough';

  @override
  String get editorListsSection => 'LISTS & BLOCKS';

  @override
  String get editorMdChecklist => 'Checklist (task)';

  @override
  String get editorMdChecklistSub => '- [ ] Item';

  @override
  String get editorMdBulletList => 'Bulleted list';

  @override
  String get editorMdBulletSub => '- Item';

  @override
  String get editorMdNumberedList => 'Numbered list';

  @override
  String get editorMdNumberedSub => '1. First step';

  @override
  String get editorMdQuote => 'Quote';

  @override
  String get editorMdQuoteSub => '> Quote text';

  @override
  String get editorMdCodeBlock => 'Code block';

  @override
  String get editorMdCodeSub => '```code```';

  @override
  String get editorMdTable => 'Table';

  @override
  String get editorMdTableSub => '2 columns × 2 rows';

  @override
  String get editorMdTableTemplate =>
      '| Column 1 | Column 2 |\n| --- | --- |\n| Value | Value |\n';

  @override
  String get editorMdLink => 'Link';

  @override
  String get editorMdLinkSub => '[label](https://)';

  @override
  String get editorMdDivider => 'Divider';

  @override
  String get editorViewTitle => 'Document view';

  @override
  String get viewerThemeGlass => 'Glass';

  @override
  String get editorSaveChanges => 'Save changes';

  @override
  String get editorInsertBlockHint => 'Insert block (H1, list, task, table)…';

  @override
  String get editorUnsavedChanges => 'Unsaved changes';

  @override
  String get commonSave => 'Save';

  @override
  String editorStatusWordsZoom(Object mode, Object words, Object zoom) {
    return '$mode · $words words · $zoom%';
  }

  @override
  String get editorReplaceHint => 'Replace with';

  @override
  String editorReplacedCount(Object count) {
    return 'Replaced: $count';
  }

  @override
  String get editorExitReadingMode => 'Exit reading mode';

  @override
  String get editorMarkdownPlaceholder =>
      'Write text or type / to insert a block…';

  @override
  String get editorPlainPlaceholder => 'Enter text…';

  @override
  String get protectionVaultsTitle => 'Encrypted folders';

  @override
  String get protectionEnvAlert => 'Environment check needed';

  @override
  String get protectionEnvWarn => 'Protection active · warnings found';

  @override
  String get protectionActive => 'Protection active';

  @override
  String get protectionLocalOnly => 'All on this device';

  @override
  String get protectionCenterTitle => 'Security center';

  @override
  String get protectionLockedNotice => 'Encrypted folders and viewers closed';

  @override
  String get protectionNoSessions => 'No active sessions';

  @override
  String get protectionLockShort => 'Lock';

  @override
  String get protectionPrivacySection => 'PRIVACY & CONTROL';

  @override
  String get protectionBoundariesTitle => 'Protection status';

  @override
  String protectionBoundariesSubHw(String level) {
    return '$level · environment check';
  }

  @override
  String get protectionBoundariesSub => 'Phone keys and environment check';

  @override
  String get protectionBiometricsTitle => 'Unlocking and auto-lock';

  @override
  String get protectionBiometricsSub => 'Password, fingerprint, screen';

  @override
  String get protectionAddSheetTitle => 'Add & encrypt';

  @override
  String get protectionAddSheetSub => 'Encrypted folders and files';

  @override
  String get vaultCreateTitle => 'Create encrypted folder';

  @override
  String get vaultCreateSub =>
      'Paranoic or Cryptomator · inside app or in a folder';

  @override
  String get vaultPinExistingTitle => 'Pin existing folder';

  @override
  String get vaultPinExistingSub =>
      'Choose an encrypted folder and pin it to the list';

  @override
  String get vaultPinPickerTitle => 'Add encrypted folder';

  @override
  String get vaultPinPickerAction => 'Pin folder';

  @override
  String get vaultNotFoundInFolder => 'No Paranoic or Cryptomator folder here';

  @override
  String get vaultFallbackName => 'Encrypted folder';

  @override
  String vaultAlreadyAutoListed(Object name) {
    return '\"$name\" is already listed automatically';
  }

  @override
  String vaultPinnedFormat(Object name, Object format) {
    return 'Pinned: $name ($format)';
  }

  @override
  String vaultAlreadyPinned(Object name) {
    return 'Already pinned: $name';
  }

  @override
  String vaultFormatInsideApp(Object format) {
    return '$format · Inside app';
  }

  @override
  String get vaultParanoicInsideApp => 'Paranoic · Inside app';

  @override
  String get vaultMediaDisconnected => 'drive disconnected';

  @override
  String vaultUnavailableAt(Object format, Object where) {
    return '$format · unavailable ($where)';
  }

  @override
  String get vaultCurrentlyUnavailable =>
      'Encrypted folder is currently unavailable — connect the drive or unpin it';

  @override
  String get vaultPathResolveFailed => 'Failed to resolve folder path';

  @override
  String get vaultDeletePermanentWarning =>
      'The encrypted folder and all files inside will be permanently deleted from this device. This cannot be undone.';

  @override
  String vaultDeletedNotice(Object name) {
    return 'Encrypted folder deleted: $name';
  }

  @override
  String vaultDeleteFailedNotice(Object name) {
    return 'Failed to delete \"$name\"';
  }

  @override
  String get vaultOpenAction => 'Open encrypted folder';

  @override
  String get vaultShowInFiles => 'Show in Files';

  @override
  String get vaultUnpinTitle => 'Unpin from list';

  @override
  String get vaultUnpinSub => 'The folder and files on your device are kept';

  @override
  String vaultUnpinnedNotice(Object name) {
    return 'Unpinned: $name';
  }

  @override
  String get vaultPinTitle => 'Pin to list';

  @override
  String get vaultPinSub => 'Quick access in Security';

  @override
  String get vaultDeleteTitle => 'Delete encrypted folder';

  @override
  String get vaultDeleteSub =>
      'Delete the encrypted folder and all its contents';

  @override
  String get vaultEmptyListTitle => 'No pinned encrypted folders';

  @override
  String get vaultEmptyListSub =>
      'Tap \"+\" to create one or pin an existing encrypted folder.';

  @override
  String get vaultNewCryptomatorTitle => 'New Cryptomator folder';

  @override
  String get vaultNewParanoicTitle => 'New encrypted folder';

  @override
  String vaultOpenNamed(Object name) {
    return 'Open · $name';
  }

  @override
  String vaultAddNamed(Object name) {
    return 'Add \"$name\"';
  }

  @override
  String vaultExportNamed(Object name) {
    return 'Save unencrypted copy of \"$name\"';
  }

  @override
  String get vaultFileAdded => 'File encrypted and added.';

  @override
  String get vaultCopySaved => 'Copy saved.';

  @override
  String get vaultDeleteFolderWarning =>
      'There is no trash inside an encrypted folder: the folder and everything in it will be deleted permanently.';

  @override
  String get vaultDeleteFileWarning =>
      'There is no trash inside an encrypted folder: the file will be deleted permanently.';

  @override
  String vaultAddToNamed(Object name) {
    return 'Add to \"$name\"';
  }

  @override
  String get vaultEncryptToFolder => 'Encrypt into folder';

  @override
  String vaultAddedFilesCount(Object count) {
    return 'Files added: $count';
  }

  @override
  String vaultKeysNamed(Object name) {
    return 'Keys · $name';
  }

  @override
  String get vaultKeysSub => 'Password and recovery key';

  @override
  String get vaultChangePassword => 'Change password';

  @override
  String get vaultCurrentPasswordNeeded => 'Current password required';

  @override
  String get vaultNewRecoveryKey => 'New recovery key';

  @override
  String get vaultOldRecoveryKeyInvalidated =>
      'The old key stops working once confirmed';

  @override
  String get vaultPasswordsDiffer => 'Passwords do not match.';

  @override
  String get vaultPasswordChanged => 'Password changed.';

  @override
  String get vaultPasswordLabel => 'Folder password';

  @override
  String get vaultGenerateKey => 'Generate key';

  @override
  String get vaultWriteDownKeyTitle => 'Write down the key';

  @override
  String get vaultWriteDownKeySub => 'It unlocks the folder without a password';

  @override
  String get vaultWriteDownKeyBody =>
      'Keep it on paper, separate from this device. To verify you wrote it down, enter groups:';

  @override
  String vaultKeyGroup(Object num) {
    return 'Group $num';
  }

  @override
  String get vaultSaveKey => 'Save key';

  @override
  String get vaultKeyGroupsMismatch => 'Groups do not match. Check your notes.';

  @override
  String get vaultRecoveryKeySaved => 'New recovery key saved.';

  @override
  String get vaultClosedNotice => 'Locked';

  @override
  String get vaultBackToFolder => 'Back to folder';

  @override
  String get vaultPreviewLimitNote =>
      'Preview is available for text files up to 2 MiB.';

  @override
  String get vaultSaveUnencryptedCopy => 'Save unencrypted copy';

  @override
  String get vaultUpLevel => 'Up one level';

  @override
  String vaultDamagedEntries(Object count) {
    return 'Damaged entries · $count';
  }

  @override
  String get vaultFolderName => 'Folder name';

  @override
  String get vaultCreateSubfolder => 'Create subfolder';

  @override
  String get vaultAddFile => 'Add file';

  @override
  String get vaultSubfolder => 'Subfolder';

  @override
  String get commonPleaseWait => 'Please wait…';

  @override
  String get secErrUnavailable =>
      'The encryption module is unavailable in this build.';

  @override
  String get secErrWrongPassword => 'Wrong password.';

  @override
  String get secErrWeakPassword => 'Choose a longer and stronger password.';

  @override
  String secErrRateLimited(Object seconds) {
    return 'Too many attempts. Try again in $seconds s.';
  }

  @override
  String get secErrLocked => 'Folder is locked. Unlock it again.';

  @override
  String get secErrChanged => 'State changed. Open it again.';

  @override
  String get secErrPasswordTooLong => 'Password is too long.';

  @override
  String get secErrQuickUnlockReset =>
      'Quick unlock needs to be set up again. Unlock with password.';

  @override
  String get secErrBiometricsUnavailable =>
      'Biometrics are currently unavailable.';

  @override
  String get secErrFileUnavailable =>
      'Selected file is unavailable. Pick it again.';

  @override
  String get secErrFileTooLarge => 'Files up to 15 MiB can be added.';

  @override
  String get secErrReadForExport => 'Failed to read file to save copy.';

  @override
  String get secErrExportFailed =>
      'Failed to save copy. Check the file in the chosen folder.';

  @override
  String get secErrPreviewLimit =>
      'Failed to open preview. Preview limit is 2 MiB.';

  @override
  String get secErrBadRecoveryKey => 'Recovery key is invalid.';

  @override
  String get secErrInvalidName => 'Check the folder or file name.';

  @override
  String get secErrNameExists => 'This name is already in use.';

  @override
  String get secErrEntryGone => 'Folder or file is no longer available.';

  @override
  String get secErrNoWriteAccess =>
      'No write permission for the chosen folder. Check \"All files access\".';

  @override
  String get secErrUnsupportedFs =>
      'This folder or filesystem does not support creating an encrypted folder.';

  @override
  String get secErrNeedsAttention => 'Operation needs review — open Tasks.';

  @override
  String get secErrParamsOutOfRange =>
      'Folder parameters exceed Android limits.';

  @override
  String get secErrLimitReached => 'Size or memory limit reached.';

  @override
  String secErrGenericCode(Object code) {
    return 'Failed to read or save data ($code).';
  }

  @override
  String get secEnterFolderName => 'Enter a folder name.';

  @override
  String get vaultRecoveryKeyLabel => 'Recovery key';

  @override
  String get secPasswordShownLead => 'Don\'t worry, I won\'t tell anyone.';

  @override
  String get secPasswordShownTail => ' · Password is visible on screen.';

  @override
  String get secRepeatPassword => 'Repeat password';

  @override
  String get secPasswordMinHint =>
      'At least 12 characters (letters and digits).';

  @override
  String get secChecking => 'Checking…';

  @override
  String get secUnlockAndChange => 'Unlock and change password';

  @override
  String get secQuickUnlock => 'Quick unlock';

  @override
  String get secUsePassword => 'Unlock with password';

  @override
  String get secForgotPasswordKey => 'Forgot password? Use recovery key';

  @override
  String get commonHide => 'Hide';

  @override
  String get commonShow => 'Show';

  @override
  String get secBoundsTitle => 'Protection boundaries (L1 · L2)';

  @override
  String get secBoundsSub => 'Hardware key, threat signals and quick lock';

  @override
  String get secBoundsAndroidOnly =>
      'Hardware Keystore check and ThreatProbe are active on Android.';

  @override
  String get secBoundsAlert => 'Critical environment signals detected';

  @override
  String get secBoundsWarn => 'Environment warnings present';

  @override
  String get secBoundsClean => 'Environment clean · protection active';

  @override
  String get secBoundsHwKey => 'Hardware key (L1 KeyInfo)';

  @override
  String get secBoundsApkSig => 'APK signature (SHA-256)';

  @override
  String get secBoundsSigOfficial => 'Matches official release key';

  @override
  String get secBoundsSigLocal => 'Local / test build signature';

  @override
  String get secBoundsDebugger => 'Debugger & injection (TracerPid)';

  @override
  String get secBoundsDebuggerHit => 'Process tampering detected';

  @override
  String get secBoundsDebuggerClean => 'No debugger or runtime hooks detected';

  @override
  String get secBoundsRoot => 'OS integrity (root heuristics)';

  @override
  String get secBoundsRootHit => 'Signs of root access detected';

  @override
  String get secBoundsRootClean => 'No signs of root detected';

  @override
  String get secBoundsQuickLockSection => 'Instant lock (L2)';

  @override
  String get secBoundsLockNow => 'Lock right now';

  @override
  String get secBoundsLockNowSub =>
      'Close encrypted folders, viewers and players';

  @override
  String get secBoundsAllLocked => 'All secrets locked and cleared from RAM';

  @override
  String get secBoundsTileTitle => 'Android shade notice';

  @override
  String get secBoundsTileSub =>
      'Tap the \"Encrypted folder open\" notice in the shade to lock immediately';

  @override
  String get secBoundsProtectsTitle => 'What Paranoic protects against';

  @override
  String get secBoundsProtectsVaults => 'Locked encrypted folders';

  @override
  String get secBoundsProtectsVaultsBody =>
      'Names and contents are encrypted (Argon2id + XChaCha20-Poly1305). Strength depends on password length.';

  @override
  String get secBoundsProtectsLost => 'Lost or seized phone';

  @override
  String get secBoundsProtectsLostBody =>
      'A locked folder cannot be opened without the password, even when copied to another device.';

  @override
  String get secBoundsProtectsLeaks => 'Gallery and memory leaks';

  @override
  String get secBoundsProtectsLeaksBody =>
      'Locking wipes decrypted images from memory and cuts off playback.';

  @override
  String get secBoundsLimitsTitle => 'Honest system boundaries';

  @override
  String get secBoundsLimitsRoot => 'Active root while viewing';

  @override
  String get secBoundsLimitsRootBody =>
      'If untrusted root is active while a folder is unlocked, it can read the screen or memory.';

  @override
  String get secBoundsLimitsExported => 'Previously exported copies';

  @override
  String get secBoundsLimitsExportedBody =>
      'Files you exported outside or shared with other apps are outside Paranoic\'s control.';

  @override
  String get newVaultTitle => 'New encrypted folder';

  @override
  String get newVaultSub => 'Format and location';

  @override
  String get newVaultNoFolder => 'No folder available';

  @override
  String get newVaultFormat => 'Format';

  @override
  String get newVaultParanoicNote => 'Recovery key and integrity verification.';

  @override
  String get newVaultCryptomatorNote => 'Also opens in Cryptomator apps.';

  @override
  String get newVaultWhere => 'Where to store';

  @override
  String get newVaultInsideApp => 'Inside app';

  @override
  String get newVaultInFolder => 'In a folder';

  @override
  String get newVaultInsideAppNote =>
      'Hidden from regular file managers; removed if the app is uninstalled.';

  @override
  String get newVaultChangeFolder => 'Change folder';

  @override
  String get newVaultPickFolderTitle => 'Where to create encrypted folder';

  @override
  String get newVaultCreateHere => 'Create here';

  @override
  String get newVaultNextNamePass => 'Next: name and password';

  @override
  String get welcomeStepLanguage => 'Language';

  @override
  String get welcomeStepFiles => 'File access';

  @override
  String get welcomeStepLock => 'Lock';

  @override
  String get welcomeStepVault => 'First encrypted folder';

  @override
  String get welcomeTitle => 'Welcome to Paranoic';

  @override
  String get welcomeTagline => 'Your files. Your keys. Your decisions.';

  @override
  String get welcomeBadgeLocal => 'Local encryption';

  @override
  String get welcomeBadgeNoTelemetry => 'Zero telemetry';

  @override
  String get welcomeBadgeOffline => 'No servers';

  @override
  String welcomeStepProgress(Object current, Object total, Object title) {
    return 'Step $current of $total · $title';
  }

  @override
  String get commonFinish => 'Get started';

  @override
  String get commonSkip => 'Skip';

  @override
  String get welcomeLater => 'Skip setup';

  @override
  String get welcomeFilesNote =>
      'To browse all device storage and USB drives, Android requests \"All files access\". You can skip this and grant access only to selected folders in SAF mode — files never leave your device.';

  @override
  String get welcomeOpenAndroidSettings => 'Allow all files access';

  @override
  String get welcomeAccessGranted => 'All files access granted';

  @override
  String get welcomeLockNote =>
      'App lock and encrypted folders lock automatically after inactivity or, optionally, when minimized. Each encrypted folder has its own password.';

  @override
  String get securityAutolock => 'Auto-lock';

  @override
  String get duration1Min => '1 min';

  @override
  String get duration5Min => '5 min';

  @override
  String get duration15Min => '15 min';

  @override
  String get commonNever => 'Never';

  @override
  String get securityLockOnHide => 'Lock when minimized';

  @override
  String get welcomeVaultNote1 =>
      'Create an encrypted Paranoic folder or open a Cryptomator vault — inside the app, on phone storage, or on USB. Each folder supports its own biometric unlock.';

  @override
  String get welcomeVaultNote2 =>
      'Inside an open folder, the key button creates a recovery key. Keep it separate from this device: without it, a forgotten password cannot be recovered.';

  @override
  String get tourTitleHomeGauge => 'The pile is your storage';

  @override
  String get tourTitleFilesTab => 'Files & Trash';

  @override
  String get tourTitleMediaTab => 'Media without footprints';

  @override
  String get tourTitleProtectTab => 'Security & encryption';

  @override
  String get tourTitleToolsHeader => 'Pins, Tasks & Diagnostics';

  @override
  String get tourSpeechHomeGauge =>
      'The more files in the pile, the more space is taken. Tap one and its category lines up. The cleanup button next to the percentage opens duplicate scanning, and the eye below hides recent file names from shoulder-surfers.';

  @override
  String get tourSpeechFilesTab =>
      'Device storage, Selected Folders (SAF) mode, USB drives, archives, and your own WebDAV server. Tap \"+\" to create folders, notes, or encrypt individual files.';

  @override
  String get tourSpeechMediaTab =>
      'All photos, videos, and audio in one place. Long-press to multi-select, and use \"No EXIF\" to save a clean copy without GPS or camera metadata.';

  @override
  String get tourSpeechProtectTab =>
      'Paranoic & Cryptomator encrypted folders, per-vault biometric unlock, recovery keys, encrypted local backup, and local-network QR transfer.';

  @override
  String get tourSpeechToolsHeader =>
      'Pinned shortcuts, the task queue, and Settings sit at the top. Open Settings → System anytime for one-tap privacy-safe Diagnostics or to replay this guide.';

  @override
  String get tasksActiveSub => 'Active background operations right now';

  @override
  String get tasksJournalTitle => 'Activity log';

  @override
  String get tasksStatusRunning => 'Running';

  @override
  String get tasksStatusQueued => 'Queued';

  @override
  String tasksStatusPaused(Object detail) {
    return 'Paused · $detail';
  }

  @override
  String get tasksEmptyNote =>
      'Copying, encryption and archiving will appear here while running.';

  @override
  String get attnInterruptedWrite => 'Interrupted by a failure while writing';

  @override
  String get attnOldVersionBackup =>
      'The previous file version remains in a hidden copy';

  @override
  String get attnTransferMidway => 'Folder or move operation stopped halfway';

  @override
  String get attnStagedIncomplete =>
      'Prepared result (extraction or encrypted folder) did not finish';

  @override
  String get attnCryptomatorInterrupted =>
      'Renaming in a Cryptomator folder was interrupted. The content is intact';

  @override
  String get attnCryptomatorReopen =>
      'Renaming was interrupted. Open this Cryptomator folder and it will finish by itself';

  @override
  String get attnFinishRename => 'Finish renaming';

  @override
  String get attnRenameFinished => 'Renaming finished';

  @override
  String get attnRestoreName => 'Restore the old name';

  @override
  String get attnNameRestored => 'The old name is back';

  @override
  String get attnNeedsDecision => 'Operation needs your decision';

  @override
  String get attnActionFailed => 'Action failed. Try \"I checked, close\"';

  @override
  String get attnOperationTitle => 'Operation';

  @override
  String get attnRestoreOld => 'Restore previous version';

  @override
  String get attnRestoringOld => 'The old version is back';

  @override
  String get attnDeleteHiddenCopy => 'Delete hidden copy';

  @override
  String get attnDeletingHiddenCopy => 'The hidden copy is deleted';

  @override
  String get attnVerifyAccept => 'Verify and accept';

  @override
  String get attnAccepted => 'Accepted';

  @override
  String get attnCheckedClose => 'I checked, close';

  @override
  String get attnClosedUnchanged => 'Closed, files were not modified';

  @override
  String get settingsLookTitle => 'Appearance';

  @override
  String get settingsLookSub => 'Theme, surfaces, text and motion';

  @override
  String get settingsLookSection => 'Look';

  @override
  String get settingsSurfacesTitle => 'Surfaces';

  @override
  String get settingsSurfacesSolid => 'Solid';

  @override
  String get settingsSurfacesSub => 'Translucent glass or solid panels';

  @override
  String get settingsAnimationsTitle => 'Animations';

  @override
  String get settingsAnimationsSub =>
      'Transitions, photo motion, live backdrop';

  @override
  String get settingsAnimationsOff => 'Reduced motion interface';

  @override
  String get settingsFormatIconsTitle => 'Format icons';

  @override
  String get settingsFormatIconsColor => 'Color';

  @override
  String get settingsFormatIconsMono => 'Monochrome';

  @override
  String get settingsResetLookTitle => 'Reset appearance';

  @override
  String get settingsResetLookSub =>
      'Restore default theme, text, glass and motion';

  @override
  String get settingsHomeSub => 'Storage, privacy and history';

  @override
  String get settingsStorageMotionTitle => 'Falling files on the gauge';

  @override
  String get settingsStorageMotionSub =>
      'They tumble into a pile at every visit to Home';

  @override
  String get settingsStorageMotionOff => 'Static: the files lie in even rows';

  @override
  String get settingsHistoryPrivacySection => 'History & privacy';

  @override
  String get settingsHideRecentTitle => 'Hide recent file names';

  @override
  String get settingsHideRecentSub =>
      'Names masked as •••••••• (synced with the eye on Home)';

  @override
  String get settingsHideRecentOff => 'Recent file names are visible';

  @override
  String get settingsKeepRecentTitle => 'Remember recent files';

  @override
  String get settingsKeepRecentSub =>
      'Contents of encrypted folders are never recorded';

  @override
  String get settingsKeepRecentOff => 'Recent files are not saved';

  @override
  String get settingsClearHistoryTitle => 'Clear history';

  @override
  String get settingsClearHistorySub => 'Your files are untouched';

  @override
  String get settingsResetHomeTitle => 'Reset Home';

  @override
  String get settingsResetHomeSub => 'Restore default Home settings';

  @override
  String get settingsFilesSub => 'List layout, sorting and deletion';

  @override
  String get settingsDefaultViewTitle => 'Default view';

  @override
  String get settingsViewList => 'List';

  @override
  String get settingsViewGrid => 'Grid';

  @override
  String get settingsDensityTitle => 'Density';

  @override
  String get settingsDensityCompact => 'Compact';

  @override
  String get settingsDensityComfortable => 'Comfortable';

  @override
  String get settingsThumbnailsTitle => 'Thumbnails';

  @override
  String get settingsThumbnailsSub => 'Photo previews and video frames';

  @override
  String get settingsThumbnailsOff => 'Format icons only';

  @override
  String get settingsHiddenFilesTitle => 'Hidden files';

  @override
  String get settingsHiddenFilesSub => 'Show dot-files and dot-folders';

  @override
  String get settingsHiddenFilesOff => 'Dot-files stay hidden';

  @override
  String get settingsFoldersFirstTitle => 'Folders first';

  @override
  String get settingsMediaSub => 'Gallery and playback';

  @override
  String get settingsGallerySection => 'Gallery';

  @override
  String get settingsPhotosPerRowTitle => 'Photos per row';

  @override
  String get settingsPhotosPerRowSub => 'On phone screens';

  @override
  String get settingsViewingSection => 'Viewing';

  @override
  String get settingsMuteVideosSub => 'Unmute manually in the player';

  @override
  String get settingsMuteVideosOff => 'Videos start with sound on';

  @override
  String get settingsPhotoInfoTitle => 'Photo details';

  @override
  String get settingsPhotoInfoSub =>
      'Size, resolution and folder under the photo';

  @override
  String get settingsPhotoInfoOff => 'Photo only';

  @override
  String get settingsSecurityTitle => 'Security';

  @override
  String get settingsSecuritySub => 'Lock, sign-in and screen';

  @override
  String get settingsAutolockSub => 'After inactivity in the app';

  @override
  String get settingsLockOnHideSub =>
      'App lock and encrypted folders lock immediately';

  @override
  String get settingsLockOnHideOff => 'Locked by auto-lock timer only';

  @override
  String get settingsScreenshotsTitle => 'Screenshots & screen recording';

  @override
  String get settingsScreenshotsSub => 'Allowed on regular screens';

  @override
  String get settingsScreenshotsOff => 'Blocked across the entire app';

  @override
  String get settingsHideRecentsTitle => 'Hide in recent apps';

  @override
  String get settingsHideRecentsSub => 'Blank preview in the app switcher';

  @override
  String get settingsPlacesTitle => 'Places & connections';

  @override
  String get settingsPlacesSub => 'Drives and your own server';

  @override
  String get settingsDrivesSection => 'Drives';

  @override
  String get settingsNetworkSection => 'Network';

  @override
  String get settingsAccessSection => 'Access';

  @override
  String get settingsSystemSub => 'Language and haptics';

  @override
  String get settingsHapticsSection => 'Haptics';

  @override
  String get settingsHapticsTitle => 'Haptic feedback';

  @override
  String get settingsHapticsSub => 'When supported by the device';

  @override
  String get settingsTestHapticsTitle => 'Test haptics';

  @override
  String get settingsTestHapticsSub => 'Tap, success and error';

  @override
  String get toolDiagnosticsTitle => 'Diagnostics';

  @override
  String get settingsDiagnosticsSub => 'Core status, keys and report';

  @override
  String get toolFormatsTitle => 'File formats';

  @override
  String get settingsFormatsSub => 'Built-in viewers';

  @override
  String get settingsOtherSection => 'Other';

  @override
  String get settingsTourTitle => 'Guided tour';

  @override
  String get settingsTourSub => 'A short tour of the app';

  @override
  String get settingsSetupWizardTitle => 'Initial setup';

  @override
  String get settingsSetupWizardSub => 'Run setup again';

  @override
  String get settingsAboutTitle => 'About';

  @override
  String get settingsAboutSub => 'Version, diagnostics, licenses';

  @override
  String get settingsVersionTitle => 'Version';

  @override
  String get settingsSigningKeyTitle => 'Signing key';

  @override
  String get settingsLicensesSection => 'Licenses';

  @override
  String get settingsAppLicenseTitle => 'App license';

  @override
  String get settingsAppLicenseSub => 'GNU AGPL 3.0 or later';

  @override
  String get settingsThirdPartySub =>
      'UI, Rust core, PDFium, OCR & font licenses';

  @override
  String get settingsPrivacyTitle => 'Data handling';

  @override
  String get settingsPrivacySub => 'No analytics or ads';

  @override
  String get settingsSupportSection => 'Support';

  @override
  String get settingsSourceCodeTitle => 'Source code';

  @override
  String get settingsSourceCodeSub => 'GitHub repository';

  @override
  String get settingsReportBugTitle => 'Report a bug';

  @override
  String get settingsReportBugSub => 'Diagnostics report, no personal data';

  @override
  String get settingsLookResetNotice => 'Appearance reset';

  @override
  String get settingsRecentForgottenNotice => 'Recent files cleared';

  @override
  String get settingsHomeResetNotice => 'Home restored to defaults';

  @override
  String get settingsHapticsTestNotice => 'Tap, success, error';

  @override
  String get settingsHapticsOffNotice => 'Haptics are turned off above';

  @override
  String get settingsCoreLabel => 'Core';

  @override
  String get settingsCoreValue => 'Rust, running on this device';

  @override
  String get settingsPlatformLabel => 'Platform';

  @override
  String get settingsSigningKeyNote =>
      'Compare with the fingerprint in Android Settings → Apps → Paranoic to verify the build is genuine.';

  @override
  String get settingsLicenseUnavailable => 'License text unavailable';

  @override
  String get settingsPrivacyLocalTitle =>
      'Files, passwords and keys never leave this device';

  @override
  String get settingsPrivacyNetworkBody =>
      'Only what you connect yourself: servers and local network transfer';

  @override
  String get settingsAnalyticsLabel => 'Analytics';

  @override
  String get settingsAnalyticsBody =>
      'None: no trackers, no ads, no unsolicited reports';

  @override
  String get settingsSourceCopied => 'Source code link copied';

  @override
  String get settingsBugLinkCopied =>
      'Issue tracker link copied. Attach a Diagnostics report.';

  @override
  String get commonCopyAction => 'Copy';

  @override
  String get commonCopied => 'Copied';

  @override
  String get settingsRevokePermsTitle => 'Revoke all permissions';

  @override
  String get settingsRevokePermsSub =>
      'The app will still work with the App folder';

  @override
  String get settingsRevokeStepCamera => '1. Camera';

  @override
  String get settingsRevokeStepCameraSub => 'Revoked once the app closes';

  @override
  String get settingsCameraNotGranted => 'Camera permission was not granted';

  @override
  String get settingsCameraWillRevoke =>
      'Camera permission will be revoked when the app closes';

  @override
  String get settingsRevokeStepAllFiles => '2. All files access';

  @override
  String get settingsAllFilesAlreadyOff => 'Already off';

  @override
  String get settingsAllFilesToggleNote =>
      'Turn off the switch on the Android settings page';

  @override
  String get settingsRevokeStepOther => '3. Everything else';

  @override
  String get settingsAndroidAppPageSub => 'App page in Android settings';

  @override
  String get settingsRevokeAndroidNote =>
      'Android does not allow an app to revoke \"All files access\" itself; you turn it off in system settings.';

  @override
  String get settingsDesktopAccessNote =>
      'On desktop, the app sees its own folder and folders you connected in Files.';

  @override
  String get settingsAllFilesTitle => 'All files access';

  @override
  String get settingsAllFilesOffSub =>
      'Not granted: only the App folder is visible';

  @override
  String get settingsAllFilesOnSub =>
      'Granted: storage, SD card and USB, including photos and videos';

  @override
  String get settingsCameraAskedOnScan =>
      'Requested when scanning a transfer QR code for the first time';

  @override
  String get settingsGrantInAndroid => 'Allow in Android settings';

  @override
  String get settingsChangeInAndroid => 'Change in Android settings';

  @override
  String get settingsAndroidSinglePermNote =>
      'Android grants a file manager one permission for everything: there is no separate photo prompt. Files never leave your device.';

  @override
  String get settingsExcludedFoldersTitle => 'Excluded folders';

  @override
  String get settingsExcludedFoldersNone => 'All media folders are shown';

  @override
  String get settingsExcludedRestored =>
      'All folders are visible in Media again';

  @override
  String get settingsExcludedConfigureHint =>
      'Configured via the sort button in Media.';

  @override
  String get settingsAppSignInTitle => 'App lock';

  @override
  String get settingsCloudSub => 'WebDAV, Nextcloud, home NAS';

  @override
  String get commonNoneLower => 'none';

  @override
  String get settingsThemeTitle => 'Theme';

  @override
  String get settingsTextSizeTitle => 'Text size';

  @override
  String get settingsBlurTitle => 'Glass blur';

  @override
  String get settingsBlurClear => 'clear';

  @override
  String get settingsSearchHint => 'Search settings';

  @override
  String get settingsNoMatches => 'No matches';

  @override
  String get settingsTryAnotherWord => 'Try a different word';

  @override
  String toolsCreateInOpenFolder(Object folder) {
    return 'In folder open in Files: $folder';
  }

  @override
  String get trashDeletedForever => 'Permanently deleted';

  @override
  String get toolsFormatsSub => 'Built-in file viewers';

  @override
  String get toolsFormatsImages => 'Images';

  @override
  String get toolsFormatsImagesSub => 'View and swipe through folder';

  @override
  String get toolsFormatsPlayback => 'Playback';

  @override
  String get toolsFormatsPdfSub => 'Pages and text search';

  @override
  String get toolsFormatsOfficeBooks => 'Office & books';

  @override
  String get toolsFormatsTextMd => 'Text & Markdown';

  @override
  String get toolsFormatsTextMdSub => 'Edit and search; Markdown preview';

  @override
  String get toolsFormatsArchivesSub =>
      'Browse contents and extract to a new folder';

  @override
  String get toolsStorageAnalysisTitle => 'Cleanup';

  @override
  String toolsStorageUsedTotal(Object used, Object total) {
    return '$used of $total GB used';
  }

  @override
  String get toolsFindDuplicatesAction => 'Find duplicates & large files';

  @override
  String get toolsLargeFoldersTitle => 'Large folders';

  @override
  String get toolsNoFolderDataTitle => 'No folder data';

  @override
  String get toolsNoFolderDataSub => 'Summary covers accessible places.';

  @override
  String get toolsPartialFolderSummary =>
      'Some folders were not included in the summary.';

  @override
  String get toolsSearchSub =>
      'Across all places except locked encrypted folders';

  @override
  String get toolsSearchInputHint => 'Name or extension';

  @override
  String get toolsSearchEmptyTitle => 'Search by name';

  @override
  String get toolsSearchEmptySub =>
      'Across all connected places. Search history is not stored.';

  @override
  String get toolsSearchNoHitsSub => 'Try a different word.';

  @override
  String toolsSearchFoundCount(Object count) {
    return 'Found: $count';
  }

  @override
  String get cleanupAnalysisFailed => 'Storage analysis failed';

  @override
  String get cleanupWhereTitle => 'Where to analyze';

  @override
  String cleanupGpsStart(Object total) {
    return 'Creating clean copies without GPS: 0 of $total…';
  }

  @override
  String cleanupGpsPartial(Object ok, Object total) {
    return 'Clean copies created: $ok of $total';
  }

  @override
  String cleanupGpsDone(Object count) {
    return 'Clean copies without GPS ready: $count · originals untouched';
  }

  @override
  String get cleanupInRoot => 'in root';

  @override
  String get cleanupTitle => 'Duplicates and large files';

  @override
  String cleanupClearSelection(Object count) {
    return 'Clear ($count)';
  }

  @override
  String get cleanupCleaning => 'Cleaning…';

  @override
  String get cleanupGpsCopiesAction => 'Copies without GPS';

  @override
  String get cleanupDeleting => 'Deleting…';

  @override
  String cleanupDeleteSize(Object size) {
    return 'Delete · $size';
  }

  @override
  String get cleanupScanning =>
      'Analyzing storage, duplicates and GPS metadata…';

  @override
  String get cleanupUnavailableTitle => 'Analysis unavailable';

  @override
  String get cleanupUnavailableSub =>
      'Select a device place using the top button.';

  @override
  String get cleanupTabOverview => 'Overview';

  @override
  String cleanupTabDuplicates(Object count) {
    return 'Duplicates ($count)';
  }

  @override
  String cleanupTabLarge(Object count) {
    return 'Large ($count)';
  }

  @override
  String cleanupTabScreenshots(Object count) {
    return 'Screenshots ($count)';
  }

  @override
  String cleanupTabDownloads(Object count) {
    return 'Downloads ($count)';
  }

  @override
  String cleanupScanStats(Object count, Object ms) {
    return 'Scanned $count files in $ms ms · encrypted folders untouched';
  }

  @override
  String get cleanupPrivacySection => 'Privacy hygiene';

  @override
  String get cleanupGpsPhotosTitle => 'Photos with GPS coordinates';

  @override
  String get cleanupGpsNoneSub => 'No GPS tags found in recent photos';

  @override
  String cleanupGpsFoundSub(Object count) {
    return 'Photos found: $count · clean copies available';
  }

  @override
  String get cleanupScreenshotsTitle => 'Screenshots';

  @override
  String get cleanupScreenshotsNone => 'No screenshots';

  @override
  String cleanupScreenshotsSub(Object count, Object size) {
    return '$count shots · $size (chats, receipts, codes)';
  }

  @override
  String get cleanupMemorySection => 'Storage cleanup';

  @override
  String get cleanupDupsTitle => 'Exact duplicates (SHA-256)';

  @override
  String get cleanupDupsNone => 'No duplicates found';

  @override
  String cleanupDupsFoundSub(Object count, Object size) {
    return 'Groups: $count · extra $size';
  }

  @override
  String get cleanupLargeTitle => 'Large files (30 MB+)';

  @override
  String get cleanupLargeNone => 'No large files';

  @override
  String cleanupItemsAndSize(Object count, Object size) {
    return '$count items · $size';
  }

  @override
  String get cleanupApksTitle => 'Installer APKs';

  @override
  String get cleanupApksNone => 'No leftover installers';

  @override
  String cleanupFilesAndSize(Object count, Object size) {
    return '$count files · $size';
  }

  @override
  String get cleanupOldDownloadsTitle => 'Old downloads & temp files';

  @override
  String get cleanupCleanShort => 'Clean';

  @override
  String get cleanupSafetyNote =>
      'Safe: Paranoic never enters encrypted folders and never deletes files without your confirmation.';

  @override
  String cleanupGpsHeader(Object count) {
    return 'Photos with GPS tags ($count)';
  }

  @override
  String get commonUnselectAll => 'clear all';

  @override
  String get commonSelectAll => 'select all';

  @override
  String get cleanupGpsEmptyTitle => 'No GPS leaks found';

  @override
  String get cleanupGpsEmptySub =>
      'Recent photos contain no location coordinates.';

  @override
  String get cleanupGpsTip =>
      'Select photos and tap \"Copies without GPS\" to create clean copies without coordinates or camera model.';

  @override
  String cleanupDupsHeader(Object count) {
    return 'Exact duplicates ($count groups)';
  }

  @override
  String get cleanupSelectDuplicates => 'select copies';

  @override
  String get cleanupDupsEmptyTitle => 'No duplicates';

  @override
  String get cleanupDupsEmptySub => 'No duplicate files found.';

  @override
  String cleanupDupGroupHeader(Object num, Object count, Object size) {
    return 'Group $num · $count × $size';
  }

  @override
  String get cleanupLargeEmptySub => 'All files are under 30 MB.';

  @override
  String get cleanupApksEmptyTitle => 'No APK files found';

  @override
  String get cleanupApksEmptySub =>
      'After installing an app, its .apk installer can usually be removed.';

  @override
  String get cleanupScreenshotsEmptySub => 'Screenshots folder is clean.';

  @override
  String get cleanupDownloadsEmptyTitle => 'Downloads and junk are clean';

  @override
  String get cleanupDownloadsEmptySub =>
      'No downloads older than 30 days or temporary files.';

  @override
  String get cleanupFallbackDupsTitle => 'Duplicate files';

  @override
  String get cleanupFallbackNone => 'None found';

  @override
  String get cleanupFallbackLargeTitle => 'Large files';

  @override
  String get cleanupFallbackLargeNone => 'No large files';

  @override
  String get cleanupFallbackCopiesSection => 'Duplicates';

  @override
  String get cleanupSelectExtras => 'select extras';

  @override
  String get transferKeyCopied => 'Key copied';

  @override
  String get transferNoLan =>
      'Could not show code: no local network connection.';

  @override
  String get transferCodeExpectsFiles =>
      'This code is waiting to receive files. Select files in Files and open Transfer from there.';

  @override
  String get transferBothSending =>
      'This code is also sending files. One device must send and the other receive.';

  @override
  String get transferBadCode => 'Code did not match. Scan it again.';

  @override
  String get transferOtherCodeTitle => 'Other device\'s code';

  @override
  String get transferPasteCodeSub => 'Paste code text';

  @override
  String get commonFromClipboard => 'From clipboard';

  @override
  String get transferConnectAction => 'Connect';

  @override
  String get transferWaitingPeer => 'Waiting for the other device…';

  @override
  String get transferSending => 'Transferring…';

  @override
  String transferSendingFile(Object file) {
    return 'Transferring · $file';
  }

  @override
  String transferDoneCount(Object count) {
    return 'Done: $count';
  }

  @override
  String transferAcceptPrompt(Object count, Object size) {
    return 'Accept $count files ($size)?';
  }

  @override
  String get transferAuthFailed =>
      'Authentication failed: code is not from that device';

  @override
  String get transferTimeout => 'Timed out';

  @override
  String get transferPeerDeclined => 'The other device declined';

  @override
  String get transferFileCorrupt => 'File arrived corrupted and was not saved';

  @override
  String get transferNoNetwork => 'No network connection';

  @override
  String get transferStorageError => 'Not enough space or save error';

  @override
  String get transferTooLarge => 'Total size too large';

  @override
  String get transferInvalidCode => 'Invalid code';

  @override
  String get commonFailedShort => 'Failed';

  @override
  String transferSendCount(Object count) {
    return 'Send: $count';
  }

  @override
  String transferReceiveInto(Object folder) {
    return 'Receive into \"$folder\"';
  }

  @override
  String get transferScanOnReceiver =>
      'Scan this code on the receiving device.';

  @override
  String get transferScanOnSender => 'Scan this code on the sending device.';

  @override
  String get transferCopyKey => 'Copy key';

  @override
  String get transferHintSender =>
      'Show the code to the receiver or scan theirs.';

  @override
  String get transferHintReceiver =>
      'Show the code to the sender or scan theirs.';

  @override
  String get transferShowCode => 'Show code';

  @override
  String get transferScanCode => 'Scan code';

  @override
  String get transferPasteCode => 'Paste code';

  @override
  String get transferPasteKeyText => 'Paste key as text';

  @override
  String get commonAccept => 'Accept';

  @override
  String get commonDecline => 'Decline';

  @override
  String transferFilesProgress(Object done, Object total) {
    return 'Files: $done of $total';
  }

  @override
  String get cameraUnavailableNote =>
      'Camera is unavailable. Allow camera access in Android settings.';

  @override
  String get transferPointAtQr => 'Point at a Paranoic code';

  @override
  String get scannerProcessPhotoFailed => 'Failed to process photo in scanner';

  @override
  String get scannerPreviewFailed => 'Failed to render page preview';

  @override
  String get scannerAddPageTitle => 'Add page';

  @override
  String get scannerTakePhotoSub => 'Take a photo of the page';

  @override
  String get scannerFromFilesTitle => 'From files';

  @override
  String get scannerFromFilesSub => 'Existing document photos';

  @override
  String get scannerFromPhoneTitle => 'From phone';

  @override
  String get scannerFromPhoneSub => 'Scan on your phone — the PDF arrives here';

  @override
  String get scannerNeedPage => 'Add at least one page first';

  @override
  String get scannerRemoveFailedPages => 'Remove failed pages before saving';

  @override
  String get scannerWaitProcessing => 'Wait while the page finishes processing';

  @override
  String scannerFilenameTemplate(
    Object y,
    Object m,
    Object d,
    Object h,
    Object min,
    Object s,
  ) {
    return 'Scan $y-$m-$d $h-$min-$s.pdf';
  }

  @override
  String get commonSaved => 'Saved';

  @override
  String get scannerSavePdfFailed => 'Failed to save PDF scan';

  @override
  String get scannerNeedDeviceFolder =>
      'Open a device folder in Files (App folder is not used for scans).';

  @override
  String scannerSubtitle(Object pages, Object folder) {
    return 'Photos to PDF · $pages p. · in \"$folder\"';
  }

  @override
  String get scannerShotAction => 'Capture';

  @override
  String get scannerFilterColor => 'Color';

  @override
  String get scannerFilterGray => 'Gray';

  @override
  String get scannerFilterBw => 'B&W';

  @override
  String get scannerEmptyTitle => 'Add a page';

  @override
  String get scannerEmptyCameraSub =>
      'Capture a document — page edges are detected automatically';

  @override
  String get scannerEmptyNoCameraSub =>
      'Choose document photos from files or scan with a phone';

  @override
  String get scannerPageFailed => 'Failed to process';

  @override
  String get scannerPrivacyNote =>
      'Page photos stay in memory and are not saved; only the final PDF is written to disk.';

  @override
  String get scannerCaptureRetry => 'Capture failed, please try again.';

  @override
  String get scannerPointAtDoc => 'Point at a document';

  @override
  String get archivesCreateTitle => 'Create archive';

  @override
  String archivesCreatedNamed(Object name) {
    return 'Archive \"$name\" created';
  }

  @override
  String get archivesExtractWhereTitle => 'Extract destination';

  @override
  String get archivesExtractHere => 'Extract here';

  @override
  String archivesExtractedNamed(Object name) {
    return 'Extracted to \"$name\"';
  }

  @override
  String get archivesPasswordProtectedHint =>
      'Password-protected archive — open it to enter the password';

  @override
  String get archivesExtractFailed => 'Failed to extract archive';

  @override
  String get archivesExtractEllipsis => 'Extract…';

  @override
  String get archivesWhatToPack => 'What to archive';

  @override
  String get archivesEnterName => 'Enter an archive name.';

  @override
  String get archivesCreateFailedShort => 'Failed to create archive';

  @override
  String get archivesNameTaken => 'This name is already taken.';

  @override
  String get archivesWeakPassword => 'Password is too weak.';

  @override
  String get archivesCreateFailedDetail =>
      'Failed to create archive. Check access and size of the selected files.';

  @override
  String get archivesNameHint => 'Archive name';

  @override
  String get archivesOptionalPassword => 'Password (optional)';

  @override
  String get commonCreating => 'Creating…';

  @override
  String get fileCheckHashCopied => 'Hash copied';

  @override
  String get fileCheckCopyHash => 'Copy hash';

  @override
  String get newTextMdTitle => 'Markdown note';

  @override
  String get newTextMdTemplate => '# Note\n\n';

  @override
  String get newTextCsvTitle => 'CSV table';

  @override
  String get newTextCsvTemplate => 'Column 1,Column 2\n';

  @override
  String get newTextHtmlTitle => 'HTML page';

  @override
  String get newTextHtmlTemplate =>
      '<!doctype html>\n<html lang=\"en\">\n<head><meta charset=\"utf-8\"><title>Page</title></head>\n<body>\n\n</body>\n</html>\n';

  @override
  String newTextCreateTitle(Object format) {
    return 'Create · $format';
  }

  @override
  String get newTextEnterFilename => 'Enter a file name.';

  @override
  String newTextAllowedExts(Object exts) {
    return 'Supported: $exts.';
  }

  @override
  String get newTextFileExists => 'A file with this name already exists.';

  @override
  String get newTextCreateFailed =>
      'Failed to create file. Check the name and folder access.';

  @override
  String newTextUntitled(Object ext) {
    return 'Untitled.$ext';
  }

  @override
  String get newTextCreateAndOpen => 'Create & open';

  @override
  String get diagGroupCrypto => 'Cryptography';

  @override
  String get diagGroupDeviceKey => 'Device key';

  @override
  String get diagGroupProcess => 'Process protection';

  @override
  String get diagCheckDeviceKey => 'Device key sealing';

  @override
  String get diagCheckJournalIntact => 'Journal integrity';

  @override
  String get diagCheckJournalSealed => 'Journal sealed';

  @override
  String get diagCheckJournalUnfinished => 'Unfinished operations';

  @override
  String get diagCheckJournalAttention => 'Needs attention';

  @override
  String get diagCheckConnected => 'Connected';

  @override
  String get diagCheckWritable => 'Writable';

  @override
  String get diagCheckNoReplace => 'Write without overwrite';

  @override
  String get diagCheckLeftovers => 'Leftovers from interrupted operations';

  @override
  String get diagCheckAppSpools => 'App temporary files';

  @override
  String get diagCheckNoCoreDumps => 'No core dumps';

  @override
  String get diagCheckNotDumpable => 'Memory shielded from other processes';

  @override
  String get diagCheckPdfWorker => 'Isolated document worker';

  @override
  String get diagCheckServerHttps => 'Secure connection';

  @override
  String get diagCheckServerReachable => 'Server reachable';

  @override
  String diagCheckSelfTest(Object name) {
    return 'Self-test: $name';
  }

  @override
  String get diagAttnWriteInterrupted =>
      'Operation was interrupted while writing (crash or app closed)';

  @override
  String get diagAttnOldVersionBackup =>
      'When replacing a file, the old version was kept in a hidden copy';

  @override
  String get diagAttnTransferMidway =>
      'Folder or move operation stopped halfway';

  @override
  String get diagAttnStagedPublish =>
      'Prepared publication (trash, archive or encrypted folder) did not finish';

  @override
  String get diagAttnAwaitingConfirm =>
      'Core operation is awaiting your confirmation';

  @override
  String diagClosedNoticesCount(Object count) {
    return 'Notices dismissed: $count';
  }

  @override
  String diagSelfTestFailed(Object check) {
    return 'Self-test failed: $check';
  }

  @override
  String get diagSelfTestCrash => 'Core self-test failed to run';

  @override
  String get diagFullReportCopied => 'Full diagnostics report copied';

  @override
  String get diagCopyReportFailed => 'Failed to copy report';

  @override
  String diagReportSavedAt(Object path) {
    return 'Report saved: $path';
  }

  @override
  String get diagSaveReportFailed => 'Failed to save report to file';

  @override
  String get diagLogsCleared => 'Error log and core report cleared';

  @override
  String get diagAndroidLayerError => 'Android layer error';

  @override
  String get diagScreenTitle => 'Diagnostics & errors';

  @override
  String diagSubAttentionAndErrors(Object attn, Object errs) {
    return 'Needs attention: $attn · errors: $errs';
  }

  @override
  String diagSubAttentionOnly(Object attn) {
    return 'Needs attention: $attn';
  }

  @override
  String get diagSubNoErrors => 'No errors recorded in this session';

  @override
  String diagSubErrorsCount(Object count) {
    return 'Errors in session: $count';
  }

  @override
  String diagHeroErrors(Object count) {
    return 'Errors recorded: $count';
  }

  @override
  String diagHeroAttention(Object count) {
    return 'Open notices: $count';
  }

  @override
  String get diagHeroHealthy => 'System is operating normally';

  @override
  String get diagEnvFlutter => 'Environment: Flutter';

  @override
  String get diagAllFilesOk => 'All files: OK';

  @override
  String get diagNoFileAccess => 'No file access';

  @override
  String diagRamUsage(Object used, Object max) {
    return 'RAM $used/$max MB';
  }

  @override
  String diagAttentionSection(Object count) {
    return 'Needs attention ($count)';
  }

  @override
  String get diagDismissAll => 'dismiss all';

  @override
  String get diagCoreOperation => 'Core operation';

  @override
  String diagPathLabel(Object path) {
    return 'Path: $path';
  }

  @override
  String get diagNoticeDismissed => 'Notice dismissed';

  @override
  String get diagCopyReportAction => 'Copy report';

  @override
  String get diagSavingProgress => 'Saving…';

  @override
  String get diagSaveTxtAction => 'Save .txt';

  @override
  String get diagClearAllAction => 'Clear error log and diagnostics report';

  @override
  String diagErrorLogHeader(Object count) {
    return 'Error log ($count)';
  }

  @override
  String get commonClearLower => 'clear';

  @override
  String get diagFilterErrors => 'Errors';

  @override
  String get diagFilterCoreAndroid => 'Core / Android';

  @override
  String get diagFilterUiTools => 'UI / Tools';

  @override
  String get diagLogEmptyNote =>
      'No errors in this category. Any failure in UI, scanner, archives, files or Android layer will appear here with a code and hint.';

  @override
  String get diagSelfTestTitle => 'Core self-test';

  @override
  String diagSelfTestFailedCount(Object count) {
    return 'Failed: $count';
  }

  @override
  String diagSelfTestWarnCount(Object count) {
    return 'Warnings: $count';
  }

  @override
  String get diagSelfTestAllPassed => 'All checks passed';

  @override
  String get diagAttentionAboveHint =>
      'Details and dismiss button are in \"Needs attention\" above';

  @override
  String get diagPlaceBadge => 'place';

  @override
  String get diagBadgeWarn => 'warning';

  @override
  String get diagBadgeError => 'error';

  @override
  String get diagBadgeInfo => 'info';

  @override
  String get diagRunChecksAction => 'Check core';

  @override
  String get diagIncludeServersToggle => 'Include servers (network)';

  @override
  String get diagHideReportText => 'Hide report text';

  @override
  String get diagShowFullReport => 'Show full report';

  @override
  String get diagPrivacyFooter =>
      'Privacy: passwords, keys, file names and contents are never included in the log or report. Data stays in memory only.';

  @override
  String diagReportCause(Object summary) {
    return '  Cause: $summary';
  }

  @override
  String diagReportDetail(Object detail) {
    return '  Details: $detail';
  }

  @override
  String diagReportHint(Object hint) {
    return '  Hint: $hint';
  }

  @override
  String diagReportStack(Object stack) {
    return '  Stack:\n$stack';
  }

  @override
  String get diagHintAllFilesPerm =>
      'Check \"All files access\" permission in Android Settings.';

  @override
  String get diagHintNoSpace => 'Not enough free space on storage.';

  @override
  String get diagHintWorkerLimit =>
      'File exceeds the isolated worker\'s safety limit (size or resolution).';

  @override
  String get diagHintAlreadyExists =>
      'An item with this name already exists in this folder.';

  @override
  String get diagHintWrongPassword =>
      'Wrong password or file is password-protected.';

  @override
  String get diagHintTimeout =>
      'Operation took too long and was safely cancelled.';

  @override
  String get diagHintNetwork =>
      'Check your local network, server address and HTTPS certificate.';

  @override
  String diagUiRenderFail(Object library) {
    return 'UI render error ($library)';
  }

  @override
  String get diagUncaughtAsync => 'Uncaught asynchronous error';

  @override
  String diagReportRecentErrors(Object count) {
    return 'Recent errors ($count):';
  }

  @override
  String diagReportLocalTime(Object time) {
    return 'Time (local): $time';
  }

  @override
  String diagReportPlatform(Object platform) {
    return 'Platform: $platform';
  }

  @override
  String diagReportSessionErrors(Object errors, Object events) {
    return 'Session errors (UI/App): $errors (total events: $events)';
  }

  @override
  String get diagReportAndroidSection => '\n--- Device (Android) ---';

  @override
  String diagReportModel(
    Object manufacturer,
    Object model,
    Object release,
    Object sdk,
  ) {
    return 'Model: $manufacturer $model · Android $release (SDK $sdk)';
  }

  @override
  String diagReportJvmHeap(Object used, Object max) {
    return 'JVM Heap: $used / $max MB';
  }

  @override
  String get commonYesLower => 'yes';

  @override
  String diagReportHwKey(Object label, Object level) {
    return 'Hardware key (L1): $label ($level)';
  }

  @override
  String diagReportThreatProbe(
    Object level,
    Object sig,
    Object debug,
    Object hooks,
    Object root,
  ) {
    return 'ThreatProbe (L2): $level · sig=$sig · debug=$debug · hooks=$hooks · root=$root';
  }

  @override
  String diagReportAndroidErrors(Object count) {
    return '\n--- Android layer errors ($count) ---';
  }

  @override
  String get diagReportRustCore => '\n--- Rust core ---';

  @override
  String diagReportCoreFailed(Object error) {
    return 'Failed to get core report: $error';
  }

  @override
  String diagReportAppEvents(Object count) {
    return '\n--- App event log ($count) ---';
  }

  @override
  String get diagReportNoEvents => 'No errors or events yet.';

  @override
  String get diagReportFooter =>
      '\n=== END OF REPORT (no passwords, keys or file names) ===';

  @override
  String get deleteDefaultWarning => 'This item will be permanently deleted.';

  @override
  String get bioEnableTitle => 'Enable quick unlock';

  @override
  String get bioSignInTitle => 'Unlock Paranoic';

  @override
  String get bioUsePassword => 'Use password';

  @override
  String get noticeChannelName => 'Work and open folders';

  @override
  String get noticeChannelDesc =>
      'Encryption or copying in progress, an encrypted folder is open';

  @override
  String get noticeOneOpen => 'Encrypted folder open';

  @override
  String noticeManyOpen(Object count) {
    return 'Encrypted folders open: $count';
  }

  @override
  String get lockDeviceKeyUnavailable =>
      'Device key is unavailable. Data copied from another phone cannot be unlocked.';

  @override
  String get vaultHeavyCostTitle => 'Heavy protection parameters';

  @override
  String get vaultHeavyCostSub => 'Opening requires more memory and time';

  @override
  String vaultHeavyCostBody(
    Object memoryMb,
    Object lowSec,
    Object highSec,
    Object iterations,
    Object lanes,
  ) {
    return 'Checking the password for this folder requires about $memoryMb MB of memory and roughly $lowSec–$highSec s ($iterations passes, $lanes lanes). Continue?';
  }

  @override
  String get vaultHeavyCostTooLarge =>
      'Opening this folder requires more memory than this device allows.';

  @override
  String get encModeTitle => 'Protection mode';

  @override
  String get encModePasswordOnly => 'Password only';

  @override
  String get encModeKeyAndPassword => 'Key + password';

  @override
  String get encModePasswordOnlyWarn =>
      'Security depends solely on password strength. A simple password may be guessed if the file or folder is copied.';

  @override
  String get encModeKeyAndPasswordWarn =>
      'Both the key and password are required to unlock. If you lose the key file or QR card, access cannot be recovered — keep the key stored separately.';

  @override
  String get keyCardTitle => 'Protection key';

  @override
  String get keyCardSub =>
      'Save the key file or print/store the QR card separately';

  @override
  String get keyCardSaveFile => 'Save key file (.key)';

  @override
  String get keyCardSavedNotice => 'Key file saved';

  @override
  String get keyCardGenerateNew => 'Create new key';

  @override
  String get keyCardPickFile => 'Choose key file (.key)';

  @override
  String get keyCardPasteHint => 'Or paste PRNKEY1:... code';

  @override
  String get keyCardLoaded => 'Key loaded';

  @override
  String get keyCardInvalid =>
      'Not a Paranoic key (expected a .key file or PRNKEY1: QR card).';

  @override
  String get keyCardRequired => 'A key file or QR card is required to unlock.';

  @override
  String get keyCardConfirmSaved => 'I saved the key separately';

  @override
  String get keyCardPointAtQr => 'Point at a Paranoic key QR card';

  @override
  String get fileEncryptAction => 'Encrypt file';

  @override
  String get fileEncryptTitle => 'Encrypt file';

  @override
  String get fileEncryptSub => 'Paranoic format (.paranoic)';

  @override
  String get fileEncryptDeleteOriginal => 'Delete original';

  @override
  String get fileEncryptDeleteOriginalSub =>
      'Original is deleted only after verifying the encrypted copy';

  @override
  String get fileEncryptButton => 'Encrypt';

  @override
  String fileEncryptedDeletedNotice(Object name) {
    return 'File encrypted: $name. Original deleted after verification.';
  }

  @override
  String fileEncryptedKeptNotice(Object name) {
    return 'File encrypted: $name. Original kept.';
  }

  @override
  String fileEncryptedKeepWarnNotice(Object name) {
    return 'File encrypted: $name. Original could not be deleted and was kept.';
  }

  @override
  String get fileDecryptOpenTitle => 'Encrypted file';

  @override
  String get fileDecryptViewInMemory => 'Open preview (in memory)';

  @override
  String get fileDecryptSaveCopy => 'Save decrypted copy';

  @override
  String fileDecryptCopySaved(Object name) {
    return 'Decrypted copy saved: $name';
  }

  @override
  String get fileDecryptClosedNotice => 'File closed, keys wiped from memory';

  @override
  String get cloudPasswordModeTitle => 'Server password';

  @override
  String get cloudPasswordRemember => 'Remember';

  @override
  String get cloudPasswordAskEveryTime => 'Ask every time';

  @override
  String get cloudPasswordRememberNote =>
      'Password is stored sealed with the device key. Tapping the server connects right away.';

  @override
  String get cloudPasswordAskNote =>
      'Password is never written to disk and is cleared on lock or exit.';

  @override
  String get cloudTapToConnect => 'Tap to connect';

  @override
  String get cloudAskPasswordSub => 'Password not saved · tap to sign in';

  @override
  String get cloudOpenInFiles => 'Open in Files';

  @override
  String get cloudDisconnect => 'Disconnect';

  @override
  String get cloudDisconnectSub =>
      'Close connection without forgetting the server';

  @override
  String cloudDisconnectedNotice(Object name) {
    return '“$name” disconnected';
  }

  @override
  String cloudDisconnectBusy(Object name) {
    return 'Cannot disconnect “$name”: file transfer in progress';
  }

  @override
  String get cloudEnterPasswordTitle => 'Sign in to server';

  @override
  String cloudEnterPasswordSub(Object label, Object user) {
    return '$label · user $user';
  }

  @override
  String get cloudCertCustomTitle => 'Custom server certificate';

  @override
  String get cloudCertCustomSub =>
      'Not signed by a public certificate authority';

  @override
  String cloudCertCustomBody(Object host, Object port) {
    return 'Verify the SHA-256 fingerprint on your server $host:$port. If you trust it, Paranoic will pin this exact certificate and block any future connection if it changes.';
  }

  @override
  String get cloudCertFingerprintLabel => 'SHA-256 fingerprint';

  @override
  String get cloudCertTrustButton => 'Trust this certificate';

  @override
  String get cloudCertPinnedLabel => 'Pinned custom certificate';

  @override
  String get cloudCertMismatchTitle => 'Server certificate changed';

  @override
  String get cloudCertMismatchSub =>
      'Connection blocked — possible interception';

  @override
  String cloudCertMismatchBody(Object label) {
    return '“$label” presented a different certificate. Neither your password nor any files were sent. Unless you replaced the server certificate yourself, do not reconnect — this may be an interception (MitM) attack. To reconnect after an intentional rotation, forget the server first and verify the new fingerprint.';
  }

  @override
  String get cloudCertExpectedLabel => 'Expected (pinned)';

  @override
  String get cloudCertActualLabel => 'Presented by server now';

  @override
  String cloudSavedCount(Object count) {
    return 'Saved: $count';
  }

  @override
  String get deleteServerWarning => 'The file goes to the trash on the server.';

  @override
  String get secBoundsA11yProtectTitle => 'Screen hidden from accessibility';

  @override
  String get secBoundsA11yProtectOn =>
      'Active (ACCESSIBILITY_DATA_SENSITIVE) — non-assistive services cannot read the screen';

  @override
  String get secBoundsA11yProtectOff => 'Not confirmed on this platform';

  @override
  String get secBoundsOverlayProtectTitle => 'Third-party overlays hidden';

  @override
  String get secBoundsOverlayProtectOn =>
      'Active (setHideOverlayWindows) — foreign overlays are hidden';

  @override
  String get secBoundsOverlayProtectOff => 'Not confirmed on this platform';

  @override
  String get secBoundsA11yServicesTitle => 'Suspicious accessibility services';

  @override
  String get secBoundsA11yServicesClean =>
      'No suspicious third-party accessibility services active';

  @override
  String secBoundsA11yServicesWarn(Object count) {
    return 'Active suspicious services: $count — tap to review in settings';
  }

  @override
  String get secBoundsA11yWarnBannerTitle =>
      'Third-party accessibility service active';

  @override
  String get secBoundsA11yWarnBannerBody =>
      'The app is not blocked, but third-party accessibility services with screen or input access can observe activity. Review and disable any you do not trust.';

  @override
  String get secBoundsA11yOpenSettings => 'Accessibility settings';

  @override
  String get secBoundsCapReadScreen => 'screen reading';

  @override
  String get secBoundsCapScreenshot => 'screenshots';

  @override
  String get secBoundsCapKeys => 'key events';

  @override
  String get secBoundsCapGestures => 'gestures';

  @override
  String get viewerMetaTitle => 'Title';

  @override
  String get viewerMetaPlace => 'Location';

  @override
  String get viewerMetaPlaceHint => 'City or coordinates (52.52, 13.40)';

  @override
  String get viewerMetaSoftware => 'Software';

  @override
  String get viewerMetaExtraTitle => 'Hidden metadata';

  @override
  String get viewerMetaExtraPresent =>
      'Contains XMP, thumbnail, or extra properties';

  @override
  String get viewerMetaNone => 'No metadata found';

  @override
  String get viewerDocMetaAction => 'Metadata';

  @override
  String get viewerDocMetaSub => 'View, strip, or replace tags into a new copy';

  @override
  String get scannerSaveInternal => 'In app · Scans';

  @override
  String scannerSaveOpenFolder(String folder) {
    return 'Open folder ($folder)';
  }

  @override
  String get scannerSaveWhere => 'Save to';

  @override
  String get scannerOcrToggle => 'Recognize text (OCR)';

  @override
  String get scannerOcrSub => 'Search words inside the saved PDF · offline';

  @override
  String get scannerOcrLangAuto => 'Rus + Eng';

  @override
  String get scannerOcrLangRu => 'Russian';

  @override
  String get scannerOcrLangEn => 'English';

  @override
  String scannerOcrRunning(int current, int total) {
    return 'Recognizing text: page $current of $total…';
  }

  @override
  String scannerOcrSummary(int count) {
    return 'Text recognized on $count p. — PDF search ready';
  }

  @override
  String get scannerOcrUnavailable =>
      'OCR is unavailable on this device — saved as image PDF';

  @override
  String get scannerOcrEmpty => 'No text detected — saved as image PDF';

  @override
  String get scannerViewText => 'Recognized text';

  @override
  String get viewerOcrPageAction => 'Recognize text (OCR)';

  @override
  String get viewerOcrPageSub =>
      'Extract text offline or save a searchable copy';

  @override
  String get viewerOcrRunning => 'Recognizing page text…';

  @override
  String get viewerOcrTitle => 'Recognized text';

  @override
  String get viewerOcrEmpty =>
      'No text recognized on this page, or OCR is unavailable.';

  @override
  String get viewerOcrSaveSearchable => 'Save searchable PDF copy';

  @override
  String viewerOcrBuildingPdf(int current, int total) {
    return 'Recognizing pages ($current/$total)…';
  }

  @override
  String viewerOcrSavedPdf(String name) {
    return 'Saved searchable PDF: $name';
  }

  @override
  String get documentsSearchHint => 'Search documents and scans…';

  @override
  String get documentsSearchContentAction => 'Search inside PDFs';

  @override
  String documentsSearchingPdfs(int done, int total) {
    return 'Searching inside PDFs ($done/$total)…';
  }

  @override
  String documentsMatchPages(String pages) {
    return 'Found in text · p. $pages';
  }

  @override
  String get documentsScanAction => 'Scanner';

  @override
  String get safModeTitle => 'Mode: selected folders only';

  @override
  String get safModeBody =>
      'You can use private app storage and folders you connect manually. Without full access, these are unavailable: system photo gallery, device-wide search, storage breakdown by file type, and automatic USB/SD detection.';

  @override
  String get safConnectAction => '+ Connect folder';

  @override
  String get safFullAccessAction => 'Full access in Settings';

  @override
  String safConnectedNotice(String name) {
    return 'Folder \"$name\" connected via SAF';
  }

  @override
  String get safPartialCleanupNote =>
      'Partial access: scanning only private app storage and connected folders.';

  @override
  String get homeStoragePartialNote => 'Partial access · total space only';

  @override
  String get homeStoragePhoneTab => 'Phone';

  @override
  String get homeStorageSdBadge => 'SD card';

  @override
  String get homeStorageUsbBadge => 'USB drive';

  @override
  String get filesFolderMenuTitle => 'Folder actions';

  @override
  String get filesMenuGroupCreate => 'Create';

  @override
  String get filesMenuGroupView => 'View & selection';

  @override
  String get filesMenuGroupTools => 'Tools';

  @override
  String get filesMenuGroupOpen => 'Open';

  @override
  String get filesMenuGroupOrganize => 'Actions';

  @override
  String get filesMenuGroupProtect => 'Protection & archive';

  @override
  String get filesMenuGroupOther => 'Info & delete';

  @override
  String get filesMenuSelectAll => 'Select all';

  @override
  String get filesMenuClearSelection => 'Clear selection';

  @override
  String get filesMenuRefresh => 'Refresh';

  @override
  String get shareIncomingTitle => 'Received via Share';

  @override
  String shareIncomingCount(int count) {
    return 'Files to verify: $count';
  }

  @override
  String get shareIncomingChecking => 'Checking content and safety…';

  @override
  String get shareIncomingDestination => 'Save to';

  @override
  String get shareIncomingChooseHere => 'Save here';

  @override
  String shareIncomingSaveCount(int count) {
    return 'Save ($count)';
  }

  @override
  String get shareIncomingSaving => 'Saving…';

  @override
  String shareIncomingSaved(int count) {
    return 'Saved files: $count';
  }

  @override
  String get shareIncomingImportFailed => 'Failed to save one of the files';

  @override
  String get shareVerdictOk => 'Verified';

  @override
  String get shareVerdictWarning => 'Needs review';

  @override
  String get shareVerdictBlocked => 'Blocked';

  @override
  String get shareIssueBidiSpoof =>
      'Hidden BiDi filename spoofing characters removed';

  @override
  String get shareIssuePathName =>
      'Path traversal characters in filename stripped';

  @override
  String get shareIssueExtMismatch =>
      'File extension does not match actual content';

  @override
  String get shareIssueExecutable => 'Executable file or script';

  @override
  String get shareIssueZipBomb =>
      'Archive bomb detected (excessive unpacked size)';

  @override
  String get shareIssueArchiveTraversal =>
      'Archive contains unsafe traversal paths (\"..\") — blocked';

  @override
  String get shareIssueArchiveCorrupt =>
      'Archive is corrupted or structurally invalid';

  @override
  String get shareIssueSizeLimit =>
      'File exceeds the 512 MB incoming size limit';

  @override
  String get shareIssueEmpty => 'Empty file (0 bytes)';

  @override
  String get shareKindText => 'Text';

  @override
  String get shareKindExecutable => 'Executable';

  @override
  String get driveUnavailable => 'Removable drive is unavailable';

  @override
  String get driveSheetSubtitle => 'Removable drive';

  @override
  String get driveActionsGroup => 'Removable drive';

  @override
  String get driveManageAction => 'Manage drive';

  @override
  String get driveManageSub => 'Safe eject and formatting';

  @override
  String get driveSafeEjectAction => 'Safe eject';

  @override
  String get driveSafeEjectSub => 'Close encrypted folders and finish writing';

  @override
  String get driveSafeEjectConfirmBody =>
      'Paranoic closes encrypted folders, finishes writing to the drive and releases it.';

  @override
  String get driveSafeEjectConfirmButton => 'Flush and eject';

  @override
  String driveEjectedDone(String name) {
    return '\"$name\" safely ejected — you can unplug it now';
  }

  @override
  String driveEjectSystemHandoff(String name) {
    return '“$name” is ready. Tap Eject in Android settings';
  }

  @override
  String get driveEjectFailed => 'Could not prepare drive for ejection';

  @override
  String get driveFormatAction => 'Format';

  @override
  String get driveFormatSub => 'In the system settings';

  @override
  String get driveFormatWarning =>
      'Formatting erases every file and encrypted folder on the drive. They cannot be recovered.';

  @override
  String get driveFormatFailed => 'Could not prepare the drive';

  @override
  String get driveSystemFormatNote =>
      'Android does the formatting. Paranoic closes encrypted folders, finishes writing and opens the right settings.';

  @override
  String get driveSystemFormatButton => 'Format in system settings';

  @override
  String get driveSystemFormatOpened =>
      'Folders are closed. Choose formatting in the settings';

  @override
  String get backupTitle => 'Backup';

  @override
  String get backupSub => 'The app folder in one encrypted file';

  @override
  String get backupWarningTitle => 'Uninstalling the app erases the app folder';

  @override
  String get backupWarningBody =>
      'Everything inside «App folder» is erased when the app is uninstalled. External folders (phone storage, SD card, USB drive, and server) remain untouched. Android may offer to keep app data on uninstall, but do not rely on it — make an encrypted backup in advance.';

  @override
  String get backupFilesBannerText =>
      'The app folder is erased if you uninstall the app. Save an encrypted backup externally.';

  @override
  String get backupFilesBannerAction => 'Backup';

  @override
  String get backupStatusNever => 'No backup created yet';

  @override
  String backupStatusLast(String date) {
    return 'Last backup: $date';
  }

  @override
  String get backupCreateTitle => 'Create backup';

  @override
  String get backupCreateSub =>
      'Pack the app folder into one encrypted .paranoic file — to phone, USB/SD, or server';

  @override
  String get backupRestoreTitle => 'Restore from backup';

  @override
  String get backupRestoreSub =>
      'Decrypt a .paranoic backup and restore files without overwriting existing ones';

  @override
  String get backupReminderTitle => 'Monthly reminder';

  @override
  String get backupReminderSub =>
      'Remind on the Home screen every 30 days to back up the app folder';

  @override
  String get backupNoExternalTarget =>
      'No external folder available. Connect a folder, USB/SD drive, or server to store the backup outside the app.';

  @override
  String get backupTargetCannotBeInternal =>
      'Cannot save a backup inside the app folder — choose phone storage, USB/SD, or a server.';

  @override
  String get backupPickFolderTitle => 'Where to save backup';

  @override
  String get backupPickFolderAction => 'Save here';

  @override
  String get backupPickFileTitle => 'Choose backup file (.paranoic)';

  @override
  String get backupPickFileAction => 'Choose';

  @override
  String get backupNotParanoicFile =>
      'Choose a backup file ending with .paranoic';

  @override
  String get backupSheetCreateTitle => 'Encrypted backup';

  @override
  String backupSheetCreateSub(String where) {
    return 'Destination: $where';
  }

  @override
  String get backupFileNameLabel => 'File name';

  @override
  String get backupPasswordLabel => 'Encryption password (8+ characters)';

  @override
  String get backupPasswordConfirmLabel => 'Repeat password';

  @override
  String get backupPasswordNote =>
      'Without this password, the backup cannot be decrypted. Store it separately.';

  @override
  String get backupPasswordShort => 'Password must be at least 8 characters';

  @override
  String get backupPasswordMismatch => 'Passwords do not match';

  @override
  String get backupCreatingBusy => 'Encrypting and verifying backup…';

  @override
  String backupCreatedDone(String name, int files, String size) {
    return 'Backup \"$name\" saved ($files files, $size)';
  }

  @override
  String get backupCreateFailed => 'Failed to create backup';

  @override
  String get backupCreateNoSpace =>
      'Not enough space. While the backup is being made, the device needs about twice the size of the App folder free, and the destination needs room for the backup itself';

  @override
  String get backupCreateLimit =>
      'The backup does not fit: the drive cannot hold a file this large (FAT32 allows up to 4 GB) or the folder has more than 100,000 files';

  @override
  String get backupSheetRestoreTitle => 'Restore from backup';

  @override
  String get backupSheetRestoreSub =>
      'Existing files are never overwritten; differing copies are saved side-by-side.';

  @override
  String get backupPasswordEnterLabel => 'Backup password';

  @override
  String get backupRestoringBusy => 'Decrypting and restoring…';

  @override
  String backupRestoredDone(int restored, int skipped) {
    return 'Restored $restored files, skipped identical: $skipped';
  }

  @override
  String get backupWrongPassword => 'Wrong backup password';

  @override
  String get backupInvalidFile =>
      'This .paranoic file is not an internal-memory backup';

  @override
  String get backupRestoreFailed => 'Failed to restore backup';

  @override
  String get backupRestoreNoSpace =>
      'Not enough space. Restoring needs room for the backup itself and for the files in it';

  @override
  String get backupHomeBannerTitle => 'Time for a backup';

  @override
  String get backupHomeBannerBody =>
      'The app folder is erased on uninstall. Save an encrypted backup to phone, USB/SD, or server.';

  @override
  String get backupHomeBannerAction => 'Create backup';

  @override
  String get backupHomeBannerSnooze => 'In a month';

  @override
  String get backupHomeBannerDisable => 'Turn off';

  @override
  String get backupHomeSnoozedNotice =>
      'We will remind you about backup in 30 days';

  @override
  String get backupHomeDisabledNotice => 'Monthly backup reminders turned off';

  @override
  String get photoEditorResizeTitle => 'Photo size';

  @override
  String get photoEditorQualityTitle => 'JPEG quality';

  @override
  String get photoEditorQualityHigh => 'High';

  @override
  String get photoEditorQualityMedium => 'Medium';

  @override
  String get photoEditorQualityLight => 'Light';

  @override
  String get photoEditorMetadataTitle => 'Metadata';

  @override
  String get photoEditorStripMeta => 'Strip metadata';

  @override
  String get photoEditorKeepMeta => 'Keep metadata';

  @override
  String get photoEditorSaveTitle => 'Save photo';

  @override
  String get photoEditorSaveAsCopy => 'Save as copy';

  @override
  String get photoEditorSaveAsCopySub =>
      'Keep the original untouched next to it';

  @override
  String get photoEditorReplaceOriginal => 'Replace original';

  @override
  String get photoEditorReplaceOriginalSub =>
      'Overwrite the source file with the edited image';

  @override
  String get photoEditorReplaceConfirmTitle => 'Replace original?';

  @override
  String photoEditorReplaceConfirmBody(String name) {
    return 'The source file \"$name\" will be replaced with the edited image. This cannot be undone.';
  }

  @override
  String photoEditorReplacedDone(String name) {
    return 'Original \"$name\" updated';
  }

  @override
  String get photoEditorZoomHint => 'Pinch to zoom';

  @override
  String get photoEditorSaveAction => 'Save';

  @override
  String get vaultExportEncryptedAction => 'Export encrypted (.paranoic)';

  @override
  String get vaultExportEncryptedSub =>
      'Streams directly to .paranoic with no plaintext on disk';

  @override
  String get vaultExportEncryptedPickTitle => 'Where to save .paranoic';

  @override
  String get vaultExportEncryptedSheetTitle => 'Export as .paranoic';

  @override
  String vaultExportEncryptedDone(String name) {
    return 'Saved encrypted: $name';
  }

  @override
  String get vaultExportEncryptedFailed => 'Failed to export as .paranoic';

  @override
  String get transferTargetLabel => 'Receive folder';

  @override
  String get transferTargetChange => 'Change';

  @override
  String get transferPickFolderTitle => 'Where to save received files';

  @override
  String get transferFilterNote =>
      'Channel uses X25519 + ML-KEM-768 + ChaCha20-Poly1305; every incoming file is screened (BiDi, archive bombs, ..) before saving.';

  @override
  String get deleteForeverWarning =>
      'Will be permanently deleted — this location does not support Trash.';

  @override
  String get kdfProfileTitle => 'Password hardening (Argon2id)';

  @override
  String get kdfProfileStandard => '128 MB';

  @override
  String get kdfProfileStrong => '256 MB';

  @override
  String get kdfProfileStandardNote =>
      'Standard (128 MB RAM, ~0.4 s) — works on any phone.';

  @override
  String get kdfProfileStrongNote =>
      'Strong (256 MB RAM, ~0.8 s) — recommended for 6–16 GB phones and PC.';

  @override
  String get passGenPhrase => 'Passphrase (7 words)';

  @override
  String get passGenSymbols => 'Password (20 chars)';

  @override
  String get passGenGeneratedHint =>
      'Write down or save this password — without it, data cannot be recovered.';

  @override
  String get vaultChangePasswordSub =>
      'Re-wraps header only. Older copies of this folder still unlock with the old password.';

  @override
  String get vaultRekeyTitle => 'Rotate master key (Re-key)';

  @override
  String get vaultRekeySub =>
      'Create a new folder with a fresh master key and re-encrypt every file';

  @override
  String get vaultRekeyBanner =>
      'Every file is streamed into a new folder with a fresh master key and per-file keys (no plaintext touches disk). The old folder stays untouched until you explicitly choose to delete it.';

  @override
  String get vaultRekeyNewName => 'New folder name';

  @override
  String get vaultRekeyAction => 'Re-encrypt into new folder';

  @override
  String get vaultRekeyRunning => 'Re-encrypting and verifying…';

  @override
  String get vaultRekeyPasswordReused =>
      'These credentials already open the old folder — choose a new password or key.';

  @override
  String get vaultRekeyDoneTitle => 'New folder created and verified';

  @override
  String get vaultRekeyDoneSub =>
      'All files verified; the old master key cannot open the new folder.';

  @override
  String vaultRekeyDoneBody(String name) {
    return 'The new folder \"$name\" is ready. Set up a fresh recovery key on it if needed. You can delete the old folder now or keep it.';
  }

  @override
  String get vaultRekeyDeleteOld => 'Delete old folder';

  @override
  String get vaultRekeyKeepOld => 'Keep old folder';

  @override
  String get vaultRekeyOldDeleted => 'Old folder deleted';

  @override
  String vaultRekeyDoneNotice(String name) {
    return 'Created new folder \"$name\"';
  }

  @override
  String get vaultDeviceBindTitle => 'Bind to this phone\'s security chip';

  @override
  String get vaultDeviceBindSub =>
      'Mixes a non-exportable StrongBox/TEE chip secret into the vault key';

  @override
  String get vaultDeviceBindUnavailable =>
      'Hardware Keystore binding is not available on this device';

  @override
  String get vaultDeviceBindWarn =>
      'Offline brute-force on another computer is impossible even with the password. A mandatory recovery key will be generated — save it in case you replace this phone.';

  @override
  String get vaultDeviceBindUnlockBadge =>
      'This folder is bound to a device security chip. If moved from another phone, unlock it using the recovery key.';

  @override
  String get vaultDeviceKeyMissing =>
      'This folder is bound to another device\'s security chip. Unlock it using the recovery key.';

  @override
  String get vaultMandatoryRecoveryTitle => 'Save your recovery key';

  @override
  String get vaultMandatoryRecoverySub =>
      'Required for chip-bound encrypted folders';

  @override
  String get vaultMandatoryRecoveryBody =>
      'If this phone is lost, damaged, or reinstalled, your password alone cannot unlock this folder without the chip. Write this key down now — it is shown only once.';

  @override
  String get vaultMandatoryRecoveryConfirm => 'I have saved the recovery key';

  @override
  String get vaultServerConnectToOpen => 'Tap to connect server and open';

  @override
  String get newVaultServerNote =>
      'The encrypted folder will be created directly on your server — files are uploaded already encrypted.';

  @override
  String get vaultBioRowTitle => 'Fingerprint for this folder';

  @override
  String get vaultBioRowOn => 'Enabled on this phone · tap to turn off';

  @override
  String get vaultBioRowOff => 'Off · password required every time';

  @override
  String get vaultBioEnableTitle => 'Enable fingerprint for folder';

  @override
  String get vaultBioEnableWarn =>
      'This folder will unlock with your fingerprint on this phone without typing the password. The key lives in the hardware keystore and automatically resets if a new fingerprint is enrolled. Optional — for your most sensitive folders, password-only is safer.';

  @override
  String get vaultBioEnableAction => 'Confirm with fingerprint';

  @override
  String vaultBioPromptEnable(String name) {
    return 'Enable fingerprint for \"$name\"';
  }

  @override
  String vaultBioPromptOpen(String name) {
    return 'Open \"$name\"';
  }

  @override
  String get vaultBioEnabledNotice => 'Fingerprint enabled for this folder';

  @override
  String get vaultBioDisabledNotice => 'Fingerprint turned off for this folder';

  @override
  String get vaultBioVerifyPass =>
      'Enter the folder\'s current password to seal quick unlock in the hardware chip';

  @override
  String get vaultNewDocAction => 'New document';

  @override
  String get vaultNewDocTitle => 'New document in vault';

  @override
  String get vaultNewDocSub =>
      'Created and encrypted directly inside the vault — never touches plain storage';

  @override
  String get vaultNewDocNameHint => 'File name (e.g. note.md)';

  @override
  String get vaultNewDocBodyHint => 'Document text…';

  @override
  String get vaultNewDocSave => 'Save to vault';

  @override
  String vaultNewDocCreated(String name) {
    return 'Saved \"$name\" to encrypted folder';
  }

  @override
  String get vaultBioTipTitle => 'Fingerprint unlock for this folder';

  @override
  String get vaultBioTipBody =>
      'You can enable quick fingerprint unlock separately for this folder (key button at top → \"Fingerprint for this folder\"). Off by default.';

  @override
  String get vaultBioTipSetup => 'Set up';

  @override
  String get vaultBioTipDismiss => 'Got it';

  @override
  String get protectionSingleFileTitle => 'Encrypt a file';

  @override
  String get protectionSingleFileSub =>
      'Standalone .paranoic file without a vault';

  @override
  String get protectionSingleFilePickerTitle => 'Choose a file to encrypt';

  @override
  String get protectionSingleFilePickerAction => 'Encrypt';

  @override
  String get protectionSingleFileAlready =>
      'This file is already encrypted (.paranoic)';

  @override
  String get settingsHwSecuritySection => 'Device hardware security';

  @override
  String get settingsHwChipStrongBox => 'Dedicated security chip (StrongBox)';

  @override
  String settingsHwChipStrongBoxVendor(String vendor) {
    return 'Dedicated chip · $vendor';
  }

  @override
  String get settingsHwChipTee => 'Standard hardware chip (TEE)';

  @override
  String get settingsHwChipSoftware => 'Software Keystore (no dedicated chip)';

  @override
  String get settingsHwStrongBoxDetail =>
      'Keys are isolated in a dedicated security chip. Supports hardware vault binding, hardware app-lock mixing, and strong biometrics.';

  @override
  String get settingsHwTeeDetail =>
      'Keys live in the CPU Trusted Execution Environment (TEE) without a discrete StrongBox chip. Vault binding and app lock run in TEE.';

  @override
  String get settingsHwSoftwareDetail =>
      'This device did not confirm hardware key isolation. Rely on a strong passphrase and a separate key file.';

  @override
  String get settingsHwSupportsRow => 'Supported on this device';

  @override
  String get settingsHwCapStrongBox => 'StrongBox chip';

  @override
  String get settingsHwCapTee => 'Hardware TEE';

  @override
  String get settingsHwCapDeviceBind => 'Hardware vault binding';

  @override
  String get settingsHwCapBiometric => 'Strong biometrics';

  @override
  String get settingsHwCapNone => 'Software protection only';

  @override
  String cleanupShowMore(int count) {
    return 'Show more ($count)';
  }

  @override
  String get trashTitle => 'Trash';

  @override
  String trashEmptyNote(int days) {
    return 'Deleted files and folders stay here for $days days on the same drive before automatic cleanup.';
  }

  @override
  String get trashPrivacyBanner =>
      'Files in Trash are not encrypted and stay on the same drive. Use encrypted folders for sensitive data.';

  @override
  String get trashVolumeOffline => 'Drive not connected';

  @override
  String trashExpiresInDays(int days) {
    return 'Deletes in $days d';
  }

  @override
  String get trashExpiresToday => 'Deletes today';

  @override
  String trashRestored(Object name) {
    return 'Restored: “$name”';
  }

  @override
  String trashPurgedCount(int count) {
    return 'Permanently deleted: $count';
  }

  @override
  String get trashActionFailed => 'Trash action failed';

  @override
  String get trashEmptyAllConfirm =>
      'All available items in Trash will be permanently deleted and cannot be recovered.';

  @override
  String get trashPurgeOneConfirm =>
      'This item will be permanently deleted from Trash and cannot be recovered.';

  @override
  String trashDaysOption(int days) {
    return '$days d';
  }

  @override
  String get settingsTrashRetentionTitle => 'Keep in Trash';

  @override
  String get settingsTrashRetentionSub =>
      'How long deleted files and folders stay before automatic cleanup';

  @override
  String deleteToTrashWarning(int days) {
    return 'Moves to Trash on the same drive (kept for $days days). You can restore anytime.';
  }

  @override
  String deleteMixedTrashBreakdown(int toTrash, int forever) {
    return 'To Trash: $toTrash. Permanently (server, connected folders): $forever.';
  }

  @override
  String get deleteBypassTrash => 'Delete permanently right away';

  @override
  String get fileEncryptHideName => 'Hide filename';

  @override
  String get fileEncryptHideNameSub =>
      'Saves as pnc-XXXX.paranoic. The real filename stays encrypted inside and is restored on open.';

  @override
  String get vaultRekeyDeviceBindTitle => 'Hardware device binding';

  @override
  String get vaultRekeyDeviceBindKeepSub =>
      'The new folder stays bound to this phone\'s chip and receives a fresh recovery key.';

  @override
  String get vaultRekeyDeviceBindEnableSub =>
      'Bind the new folder to this phone\'s hardware chip (issues a mandatory recovery key).';

  @override
  String get vaultRekeyDeviceBindDropWarn =>
      'Warning: removing hardware binding lowers protection for the new folder — copies can be brute-forced on another device.';

  @override
  String get vaultRekeyKeyDropWarn =>
      'Warning: switching from Key + Password to Password Only lowers protection for the new folder — the external 256-bit key will no longer be required.';

  @override
  String get vaultRekeyReduceTitle => 'Lower protection level';

  @override
  String get vaultRekeyReduceSub =>
      'Confirm weaker protection for the new folder';

  @override
  String get vaultRekeyReduceBothBody =>
      'The new folder will lose two protection factors: the external 256-bit key and hardware device binding. Continue anyway?';

  @override
  String get vaultRekeyReduceKeyBody =>
      'The new folder will unlock with a password only, without the external 256-bit key. Continue anyway?';

  @override
  String get vaultRekeyReduceBindBody =>
      'The new folder will lose hardware binding to this device\'s chip and become portable. Continue anyway?';

  @override
  String get vaultRekeyReduceConfirm => 'Yes, lower protection';

  @override
  String get trashUnavailableAbort =>
      'Trash is temporarily unavailable — deletion stopped so files are not deleted permanently. Try again later.';

  @override
  String get trashSectionRecent => 'Recently deleted';

  @override
  String get trashSectionOffline => 'Unavailable drives';

  @override
  String get trashSectionOrphaned => 'Recovered files';

  @override
  String get trashOrphanedHint =>
      'Found in .pfm-trash without a catalog record. Auto-purge never deletes these files.';

  @override
  String get trashRestoreToAction => 'Restore to folder';

  @override
  String get trashSizePending => 'Calculating size…';

  @override
  String get trashLockedTitle => 'Trash catalog is locked';

  @override
  String get trashLockedBody =>
      'The device key is temporarily unavailable. Your files are safe and auto-purge is paused.';

  @override
  String get trashRetryAction => 'Retry';

  @override
  String get trashCorruptTitle => 'Trash catalog is damaged';

  @override
  String get trashCorruptBody =>
      'Auto-purge is blocked and files in .pfm-trash are untouched. You can scan and recover found files.';

  @override
  String get trashRecoverOrphansAction => 'Find and recover files';

  @override
  String get trashClockJumpTitle => 'Auto-purge paused';

  @override
  String get trashClockJumpBody =>
      'The system clock jumped forward significantly. Confirm before purging expired files.';

  @override
  String get trashClockJumpConfirm => 'Confirm purge';

  @override
  String trashLoadMore(int remaining) {
    return 'Show more ($remaining)';
  }

  @override
  String get lockCheckingState => 'Checking lock state…';

  @override
  String get lockKeyUnavailableTitle => 'Device key unavailable';

  @override
  String get lockKeyUnavailableBody =>
      'Android Keystore is temporarily unavailable. The interface stays closed and the lock record is preserved.';

  @override
  String get lockCorruptTitle => 'Lock record is damaged';

  @override
  String get lockCorruptBody =>
      'Could not verify the lock record. Access stays closed — reinstall the app or clear its data to recover. Encrypted folders in device storage remain intact.';

  @override
  String get lockRetryButton => 'Retry check';

  @override
  String get settingsHwPerKeyTitle => 'Per-key hardware protection';

  @override
  String get settingsHwKeyLock => 'App lock';

  @override
  String get settingsHwKeyJournal => 'Journal & catalog';

  @override
  String get settingsHwKeyQuick => 'Quick unlock';

  @override
  String get settingsHwKeyVaultBio => 'Folder biometrics';

  @override
  String get settingsHwKeyVaultBind => 'Device-bound folders';

  @override
  String get settingsHwLevelStrongBox => 'StrongBox';

  @override
  String get settingsHwLevelTee => 'TEE';

  @override
  String get settingsHwLevelSoftware => 'Software';

  @override
  String get settingsHwLevelUnavailable => 'Not created';

  @override
  String get settingsHwLevelUnknown => 'Unknown';

  @override
  String get shareVerdictUninspectable => 'Not inspected inside';

  @override
  String get shareIssueEncryptedArchive =>
      'Archive is password-protected. Inner contents were not inspected.';

  @override
  String transferShowAllFiles(int count) {
    return 'Show all files ($count)';
  }

  @override
  String get transferAllFilesTitle => 'All transfer files';

  @override
  String get transferManifestTooLarge =>
      'The file list is too large for a single batch. Split the transfer into smaller batches.';

  @override
  String get transferPartialTitle => 'Transfer interrupted';

  @override
  String transferPartialSummary(int saved, int total, int missing) {
    return 'Saved $saved of $total files. $missing not received.';
  }

  @override
  String transferShowSaved(int count) {
    return 'Show saved ($count)';
  }

  @override
  String get transferSavedFilesTitle => 'Saved files';

  @override
  String get transferWarningTitle => 'Review incoming file';

  @override
  String transferWarningPrompt(String name) {
    return 'File \"$name\" requires confirmation before saving.';
  }

  @override
  String get transferAllowFile => 'Save file';

  @override
  String get transferSkipFile => 'Decline';

  @override
  String get cloudCertTofuWarning =>
      'Verify this fingerprint directly on your server on first connection — until pinned, interception cannot be ruled out.';

  @override
  String get viewerStripDocBasic => 'Clean basic metadata';

  @override
  String get viewerStripDocExtended => 'Extended privacy cleanup';

  @override
  String get viewerStripDocExtendedHint =>
      'Extended cleanup also strips reviewer names, initials, and dates from Office comments and tracked changes.';

  @override
  String get viewerMetaCommentsTitle => 'Comments & revisions';

  @override
  String get viewerMetaCommentsPresent =>
      'May contain editor names and initials';

  @override
  String get viewerMetaAttachmentsTitle => 'Embedded attachments';

  @override
  String get viewerMetaAttachmentsPresent =>
      'Embedded files are not cleaned automatically';

  @override
  String get viewerMetaSignaturesTitle => 'Digital signature';

  @override
  String get viewerMetaSignaturesPresent =>
      'Cleaning metadata will invalidate the signature';

  @override
  String get viewerMetaRevisionsTitle => 'PDF incremental revisions';

  @override
  String get viewerMetaRevisionsPresent =>
      'Will be rebuilt into a single clean revision';

  @override
  String driveBlockedByActiveJobs(int count) {
    return 'Operation blocked: $count active job(s) running. Wait for them to finish or cancel them first.';
  }

  @override
  String get driveLockFailed =>
      'Could not lock open vaults — operation stopped to protect data';

  @override
  String get driveDetachFailed => 'Could not release the drive. Stopped';

  @override
  String get driveVolumeChanged =>
      'The drive was disconnected or replaced — operation cancelled';

  @override
  String get driveSyncFailed =>
      'Could not finish writing. Check the drive before unplugging it';

  @override
  String get vaultLengthUnconfirmedShort => 'length unconfirmed by format';

  @override
  String get vaultLengthUnconfirmedTitle =>
      'File length not confirmed by Cryptomator';

  @override
  String get vaultLengthUnconfirmedBody =>
      'Every Cryptomator chunk read is authenticated, but the format itself cannot prove whether whole trailing chunks were removed. This also occurs naturally for empty files or files whose size is an exact multiple of 32 KiB, and is not proof of corruption.';

  @override
  String get vaultLengthUnconfirmedOpenAction => 'Open';

  @override
  String get vaultLengthUnconfirmedExportAction => 'Export';

  @override
  String get vaultLengthUnconfirmedSaveCopyAction => 'Edit as separate copy';

  @override
  String get vaultLengthUnconfirmedCopyTitle => 'Save separate copy';

  @override
  String get vaultLengthUnconfirmedCopySub =>
      'The original Cryptomator file remains untouched';

  @override
  String get cleanupModeQuick => 'Quick';

  @override
  String get cleanupModeDeep => 'Deep';

  @override
  String get cleanupPartialBannerTitle => 'Partial scan';

  @override
  String get cleanupPartialBannerBody =>
      'The scan stopped at its safety time or I/O budget — some files or duplicate groups were not checked.';

  @override
  String get cleanupRunDeepAction => 'Run deep scan';

  @override
  String get cleanupCancelScan => 'Cancel scan';

  @override
  String get cleanupKeeperBadge => 'Keep';

  @override
  String get cleanupKeepOneCopyNotice =>
      'At least one copy in every duplicate group must remain unselected';

  @override
  String get cleanupVerifyingDuplicates => 'Re-verifying duplicate contents…';

  @override
  String cleanupDupsSkippedChanged(int count) {
    return 'Skipped $count: file or kept copy changed since the scan';
  }

  @override
  String cleanupMovedToTrashSummary(int count, String size) {
    return 'Moved to Trash: $count ($size) · space frees when Trash is emptied';
  }

  @override
  String cleanupFreedSummary(int count, String size) {
    return 'Deleted permanently: $count · freed $size';
  }

  @override
  String get transferKeyCopiedSensitive => 'Key copied (clears in 60 s)';

  @override
  String get editorDiscardedOnLock => 'Unsaved text edits were cleared on lock';

  @override
  String get trashRebindVolumeAction => 'This is the same drive';

  @override
  String get trashRebindVolumeConfirm =>
      'If the drive marker was damaged by power loss, Paranoic will rebind only entries whose files are physically present in this drive\'s trash.';

  @override
  String trashRebindVolumeDone(int count) {
    return 'Rebound entries to this drive: $count';
  }

  @override
  String get trashRebindVolumeNone =>
      'No matching trash files were found on the mounted drive';

  @override
  String get deleteNestedVaultRefused =>
      'This folder contains an encrypted folder — move or delete it separately first';

  @override
  String get errNoSpace => 'Not enough storage space';

  @override
  String get errLimit =>
      'The file is too large for this drive, or there are too many files';

  @override
  String get placeDisconnectAction => 'Disconnect folder';

  @override
  String get placeDisconnectSub => 'Remove from places (files stay untouched)';

  @override
  String placeDisconnectConfirmTitle(String name) {
    return 'Disconnect folder «$name»?';
  }

  @override
  String get placeDisconnectConfirmBody =>
      'The folder will be removed from Paranoic\'s places list. Your files on the device will not be touched.';

  @override
  String placeDisconnectedNotice(String name) {
    return 'Folder «$name» disconnected';
  }

  @override
  String get usageSystemAndAppData => 'System & app data';

  @override
  String get vaultCopyOnlyNotice =>
      'Encrypted folder copied in closed form. Verify the copy opens, then delete the original manually';

  @override
  String get vaultCopyOnlyHint =>
      'Transferred by copying in closed form — the original stays until you verify the copy';

  @override
  String get filesImportFiles => 'Import file…';

  @override
  String get filesImportSub => 'Copy into current folder';

  @override
  String get filesImportFromPlaces => 'From connected places';

  @override
  String get filesImportFromSystem => 'Choose via system picker';

  @override
  String filesImportedCount(int count) {
    return 'Imported files: $count';
  }

  @override
  String get filesImportBlocked => 'File blocked by security check';

  @override
  String get vaultSafReadOnlyTitle => 'Read-only in SAF mode';

  @override
  String get vaultSafReadOnlyBody =>
      'Opening, viewing, and exporting work normally. To add or edit files in an external encrypted folder, enable All files access (Android SAF cannot guarantee atomic manifest replacement) or use a vault inside the App folder.';

  @override
  String vaultUnavailableSaf(String format) {
    return '$format · requires full storage access';
  }

  @override
  String get filesSafGrantStorageHint =>
      'Connect the folder via SAF or enable All files access in settings';

  @override
  String get vaultFileExported => 'File exported';

  @override
  String get homeStorageAnalyzeAction => 'Cleanup';

  @override
  String get settingsGroupSecurityAccess => 'Security & access';

  @override
  String get settingsGroupInterfaceFiles => 'Interface & files';

  @override
  String get settingsGroupSystemAbout => 'System & app';

  @override
  String get toolsSearchCut => 'Not all matches are shown — refine the search';

  @override
  String deleteHasVault(String name) {
    return 'There is an encrypted folder “$name” inside. It never goes to Trash: it is deleted permanently and cannot be recovered.';
  }

  @override
  String deleteVaultUnknown(String name) {
    return '“$name” has too many folders to check them all. If there is an encrypted folder inside, it is deleted with the rest.';
  }

  @override
  String deleteOriginalsQuestion(int count) {
    return 'Delete the readable originals ($count)?';
  }

  @override
  String deleteOriginalsWarning(int days) {
    return 'The files are encrypted, but readable copies are still where they were. Trash erases them in $days days; Trash is not encrypted.';
  }

  @override
  String get deleteOriginalsKeep => 'Keep';

  @override
  String vaultAddStopped(int added, int total) {
    return 'Stopped. Added $added of $total';
  }

  @override
  String vaultAddLocked(int added, int total) {
    return 'Interrupted by a lock. Added $added of $total';
  }

  @override
  String vaultAddNoSpace(int added, int total) {
    return 'Not enough space. Added $added of $total';
  }

  @override
  String vaultAddPartly(int added, int total) {
    return 'Added $added of $total. The rest were refused: the name is taken or the file is unavailable';
  }

  @override
  String jobEncrypting(String name) {
    return 'Encrypting · $name';
  }

  @override
  String jobEncryptingDetail(int done, int total, int percent) {
    return '$done of $total · $percent%';
  }

  @override
  String get shareToApp => 'Another app';

  @override
  String get shareToAppSub => 'Messenger, mail, printing';

  @override
  String get shareByQr => 'To your own device by QR';

  @override
  String get shareByQrSub => 'Over the local network, not the internet';

  @override
  String get shareEncryptedCopy => 'Password-protected copy';

  @override
  String get shareEncryptedCopySub => 'A .paranoic file you can send anywhere';

  @override
  String get toEncryptedFolder => 'To an encrypted folder';

  @override
  String get toEncryptedFolderSub => 'Add to your password-protected folder';

  @override
  String get shareNoApp =>
      'Could not share: the file changed or no app can take it';

  @override
  String get shareCopyFirst =>
      'This file is not on the phone. Copy it to the phone first';

  @override
  String get shareFilesOnly =>
      'Choose files: a folder can be sent as an archive';

  @override
  String get shareIncomingToVault => 'Save and encrypt into a folder';

  @override
  String vaultAddHere(int count) {
    return 'Add here ($count)';
  }

  @override
  String get favoritesHint => 'Places, folders and files at hand';

  @override
  String get filesHashCompareHint =>
      'Paste the checksum from the author’s site';

  @override
  String get filesHashSame => 'Matches: the file is unchanged';

  @override
  String get filesHashDifferent =>
      'Does not match: a different or damaged file';

  @override
  String get filesHashShort => 'A SHA-256 checksum has 64 characters';

  @override
  String get cleanupNothing => 'Nothing to clean up';

  @override
  String get newVaultMore => 'More options';

  @override
  String cleanupCanFree(String size) {
    return 'You can free $size';
  }

  @override
  String get workStop => 'Stop';

  @override
  String get workStopped => 'Stopped';

  @override
  String get workEncrypting => 'Encrypting';

  @override
  String get workPacking => 'Packing an archive';

  @override
  String get workUnpacking => 'Unpacking an archive';

  @override
  String get workBackup => 'Backup';

  @override
  String get workRestore => 'Restoring from a backup';

  @override
  String get workTransfer => 'Transferring files';

  @override
  String get workRunning => 'Working with files';

  @override
  String get noticeLock => 'Lock';

  @override
  String get noticeTapToOpen => 'Tap to return to the app';

  @override
  String workMore(int count) {
    return '$count more';
  }

  @override
  String get filesDocWord => 'Word document';

  @override
  String get filesDocExcel => 'Excel spreadsheet';

  @override
  String get filesDocOdt => 'OpenDocument text';

  @override
  String get toolsFormatsOfficeSub =>
      'View. DOCX, ODT and XLSX can be created and edited; files from other programs are view only';

  @override
  String get editorLeaveTitle => 'Save changes?';

  @override
  String get editorLeaveWithoutSaving => 'Leave without saving';

  @override
  String get sheetSubtitle => 'Table · no formulas';

  @override
  String get sheetCellHint => 'Text or number';

  @override
  String sheetInsertRow(String name) {
    return 'Insert a row before $name';
  }

  @override
  String sheetInsertColumn(String name) {
    return 'Insert a column before $name';
  }

  @override
  String sheetDeleteRow(String name) {
    return 'Delete row $name';
  }

  @override
  String sheetDeleteColumn(String name) {
    return 'Delete column $name';
  }

  @override
  String diagReportBuild(Object sha) {
    return 'build=$sha';
  }

  @override
  String diagReportNativeHeap(Object mb) {
    return 'Native Heap: $mb MB';
  }

  @override
  String diagReportStorage(Object free, Object total) {
    return 'Internal storage: $free / $total MB free';
  }

  @override
  String diagReportSaf(Object read, Object write) {
    return 'SAF sessions: read=$read, write=$write';
  }

  @override
  String diagReportKeys(Object keys) {
    return 'Keystore by key: $keys';
  }

  @override
  String get diagReportSubsystems => '--- Subsystems ---';

  @override
  String diagReportLock(Object state, Object set) {
    return 'App lock: state=$state, set=$set';
  }

  @override
  String diagReportLockFailed(Object error) {
    return 'App lock: error ($error)';
  }

  @override
  String diagReportTrash(Object stats) {
    return 'Trash: $stats';
  }

  @override
  String diagReportTrashFailed(Object error) {
    return 'Trash: error ($error)';
  }

  @override
  String diagReportPlaces(
    Object places,
    Object servers,
    Object vaults,
    Object trash,
  ) {
    return 'Places and encrypted folders: places=$places, servers=$servers, encrypted folders=$vaults, in trash=$trash';
  }

  @override
  String diagReportJobs(Object count, Object stats) {
    return 'Task journal ($count): $stats';
  }

  @override
  String diagReportJobsFailed(Object error) {
    return 'Task journal: error ($error)';
  }

  @override
  String diagReportChecks(Object count) {
    return '--- Core self-check ($count) ---';
  }

  @override
  String diagReportChecksTotal(Object stats) {
    return 'Total: $stats';
  }

  @override
  String diagBadgeNative(Object mb) {
    return 'Native: $mb MB';
  }

  @override
  String diagBadgeFree(Object gb) {
    return 'Free: $gb GB';
  }

  @override
  String diagBadgeTrash(Object state, Object count) {
    return 'Trash: $state ($count)';
  }

  @override
  String diagBadgeJobs(Object active, Object failed) {
    return 'Tasks: active $active · failed $failed';
  }

  @override
  String diagBadgeBuild(Object sha) {
    return 'build $sha';
  }

  @override
  String get vaultDeleteFailedDiag => 'Could not delete the encrypted folder';

  @override
  String get safFolderUnnamed => 'Folder';

  @override
  String get categoryVaults => 'Encrypted';

  @override
  String get vaultSearchHint => 'Search the whole encrypted folder';

  @override
  String get vaultSearchNarrow => 'Not everything is shown: narrow the search.';

  @override
  String vaultSearchUnread(int count) {
    return 'Folders that could not be read: $count';
  }

  @override
  String get vaultMoveTitle => 'Move where';

  @override
  String vaultMovedCount(int count) {
    return 'Moved: $count';
  }

  @override
  String vaultDeletedCount(int count) {
    return 'Deleted: $count';
  }

  @override
  String vaultExportedCount(int count) {
    return 'Unencrypted copies saved: $count';
  }

  @override
  String vaultDonePartly(int done, int total, String reason) {
    return 'Done $done of $total. $reason';
  }

  @override
  String get vaultDeleteManyWarning =>
      'There is no trash inside an encrypted folder: the selection will be deleted forever.';

  @override
  String get vaultNoSubfolders => 'No folders here';

  @override
  String get vaultAlreadyHere => 'Already here';

  @override
  String get vaultTakePhoto => 'Take a photo';

  @override
  String vaultPhotoHint(String name) {
    return 'Straight into “$name”, not the gallery';
  }

  @override
  String vaultPhotosTaken(int count) {
    return 'Photos encrypted: $count';
  }

  @override
  String get openedFailed =>
      'The file could not be received: it is too large, or the other app did not hand it over';

  @override
  String get openedChangesKept => 'Your changes are saved in the app’s folder';

  @override
  String get openedAfterTitle => 'What to do with the file?';

  @override
  String get openedReturn => 'Go back';

  @override
  String get openedReturnSub => 'The copy in Paranoic is deleted';

  @override
  String get openedKeep => 'Save';

  @override
  String get openedKeepSub => 'Choose a folder';

  @override
  String get batchRenameTitle => 'Rename in order';

  @override
  String get batchRenameHint => 'Common name, for example “Vacation”';

  @override
  String get batchRenameClash =>
      'These names are already taken here. Choose another.';

  @override
  String batchRenamed(int count) {
    return 'Renamed: $count';
  }

  @override
  String get batchRenamePartly => 'Not every file was renamed';

  @override
  String mediaResumedAt(String time) {
    return 'Continuing from $time';
  }

  @override
  String get shortcutScanner => 'Scanner';

  @override
  String get shortcutNote => 'New note';

  @override
  String get shortcutLock => 'Lock everything';

  @override
  String get defaultsTitle => 'Open in Paranoic';

  @override
  String get defaultsSub => 'Default app for file formats';

  @override
  String get defaultsHow =>
      'Tap a format. In the Android dialog pick Paranoic, then “Always”. Android keeps each format separately and lets only you choose.';

  @override
  String get defaultsBooks => 'Books';

  @override
  String get defaultsOwn => 'Opens in Paranoic';

  @override
  String get defaultsAsk => 'Android asks each time';

  @override
  String defaultsAlready(String format) {
    return '$format already opens in Paranoic';
  }

  @override
  String get defaultsNoDialog => 'Android did not show the app choice';

  @override
  String defaultsOtherTitle(String format, String app) {
    return '$format opens in $app';
  }

  @override
  String get defaultsOtherHow =>
      'Android does not let one app change another app’s choice. On its page open “Open by default” and clear the defaults. Then come back and tap the format again.';

  @override
  String defaultsOpenPage(String app) {
    return 'Page of “$app”';
  }

  @override
  String get defaultsClear => 'Stop opening in Paranoic';

  @override
  String get defaultsCleared => 'Choice cleared. Android will ask again';

  @override
  String get defaultsNotCleared =>
      'Android did not clear the choice. You can do it on the app’s page in system settings';
}
