import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_l10n_en.dart';
import 'app_l10n_he.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppL10n
/// returned by `AppL10n.of(context)`.
///
/// Applications need to include `AppL10n.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_l10n.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppL10n.localizationsDelegates,
///   supportedLocales: AppL10n.supportedLocales,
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
/// be consistent with the languages listed in the AppL10n.supportedLocales
/// property.
abstract class AppL10n {
  AppL10n(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppL10n of(BuildContext context) {
    return Localizations.of<AppL10n>(context, AppL10n)!;
  }

  static const LocalizationsDelegate<AppL10n> delegate = _AppL10nDelegate();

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
    Locale('he'),
  ];

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @remove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get remove;

  /// No description provided for @accounts.
  ///
  /// In en, this message translates to:
  /// **'Mail accounts'**
  String get accounts;

  /// No description provided for @addAccount.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get addAccount;

  /// No description provided for @editAccount.
  ///
  /// In en, this message translates to:
  /// **'Edit account'**
  String get editAccount;

  /// No description provided for @noAccountsTitle.
  ///
  /// In en, this message translates to:
  /// **'Add your first mail account'**
  String get noAccountsTitle;

  /// No description provided for @noAccountsBody.
  ///
  /// In en, this message translates to:
  /// **'Use the mail you already have: Gmail, Outlook, iCloud or any other provider. Your password stays on this phone.'**
  String get noAccountsBody;

  /// No description provided for @passwordNeeded.
  ///
  /// In en, this message translates to:
  /// **'Password needed on this phone'**
  String get passwordNeeded;

  /// No description provided for @protocolImap.
  ///
  /// In en, this message translates to:
  /// **'IMAP'**
  String get protocolImap;

  /// No description provided for @protocolJmap.
  ///
  /// In en, this message translates to:
  /// **'JMAP'**
  String get protocolJmap;

  /// No description provided for @protocolZtMailbox.
  ///
  /// In en, this message translates to:
  /// **'ZT Mail mailbox'**
  String get protocolZtMailbox;

  /// No description provided for @yourName.
  ///
  /// In en, this message translates to:
  /// **'Your name'**
  String get yourName;

  /// No description provided for @yourNameHint.
  ///
  /// In en, this message translates to:
  /// **'Shown to people you write to'**
  String get yourNameHint;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email address'**
  String get email;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @passwordKeep.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to keep the saved password'**
  String get passwordKeep;

  /// No description provided for @appPasswordHint.
  ///
  /// In en, this message translates to:
  /// **'{provider} needs an app password, not your normal one. Create it in your {provider} account\'s security settings.'**
  String appPasswordHint(String provider);

  /// No description provided for @serverSettings.
  ///
  /// In en, this message translates to:
  /// **'Server settings'**
  String get serverSettings;

  /// No description provided for @incomingServer.
  ///
  /// In en, this message translates to:
  /// **'Incoming server (IMAP)'**
  String get incomingServer;

  /// No description provided for @outgoingServer.
  ///
  /// In en, this message translates to:
  /// **'Outgoing server (SMTP)'**
  String get outgoingServer;

  /// No description provided for @port.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get port;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Sign-in name'**
  String get username;

  /// No description provided for @usernameHint.
  ///
  /// In en, this message translates to:
  /// **'Only if it differs from your email address'**
  String get usernameHint;

  /// No description provided for @invalidEmail.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid email address'**
  String get invalidEmail;

  /// No description provided for @invalidHost.
  ///
  /// In en, this message translates to:
  /// **'Enter a server name, like imap.example.com'**
  String get invalidHost;

  /// No description provided for @invalidPort.
  ///
  /// In en, this message translates to:
  /// **'Enter a port from 1 to 65535'**
  String get invalidPort;

  /// No description provided for @passwordRequired.
  ///
  /// In en, this message translates to:
  /// **'Enter the password'**
  String get passwordRequired;

  /// No description provided for @accountExists.
  ///
  /// In en, this message translates to:
  /// **'This account is already added'**
  String get accountExists;

  /// No description provided for @accountSaved.
  ///
  /// In en, this message translates to:
  /// **'Account saved'**
  String get accountSaved;

  /// No description provided for @removeAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Remove this account?'**
  String get removeAccountTitle;

  /// No description provided for @removeAccountBody.
  ///
  /// In en, this message translates to:
  /// **'{email} is removed from ZT Mail on all your devices. Your mail stays with your provider.'**
  String removeAccountBody(String email);

  /// No description provided for @accountRemoved.
  ///
  /// In en, this message translates to:
  /// **'Account removed'**
  String get accountRemoved;

  /// No description provided for @saveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save. Try again.'**
  String get saveFailed;

  /// No description provided for @inbox.
  ///
  /// In en, this message translates to:
  /// **'Inbox'**
  String get inbox;

  /// No description provided for @drafts.
  ///
  /// In en, this message translates to:
  /// **'Drafts'**
  String get drafts;

  /// No description provided for @sent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get sent;

  /// No description provided for @archive.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archive;

  /// No description provided for @allMail.
  ///
  /// In en, this message translates to:
  /// **'All mail'**
  String get allMail;

  /// No description provided for @junk.
  ///
  /// In en, this message translates to:
  /// **'Spam'**
  String get junk;

  /// No description provided for @trash.
  ///
  /// In en, this message translates to:
  /// **'Trash'**
  String get trash;

  /// No description provided for @folders.
  ///
  /// In en, this message translates to:
  /// **'Folders'**
  String get folders;

  /// No description provided for @noMessages.
  ///
  /// In en, this message translates to:
  /// **'No messages here'**
  String get noMessages;

  /// No description provided for @loadingMail.
  ///
  /// In en, this message translates to:
  /// **'Getting your mail…'**
  String get loadingMail;

  /// No description provided for @failureOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Showing the mail saved on this phone.'**
  String get failureOffline;

  /// No description provided for @failureSignIn.
  ///
  /// In en, this message translates to:
  /// **'The server refused the password. Tap to fix it.'**
  String get failureSignIn;

  /// No description provided for @failureCertificate.
  ///
  /// In en, this message translates to:
  /// **'The server\'s security certificate can\'t be trusted, so ZT Mail didn\'t connect.'**
  String get failureCertificate;

  /// No description provided for @failureServer.
  ///
  /// In en, this message translates to:
  /// **'The mail server had a problem. Pull down to try again.'**
  String get failureServer;

  /// No description provided for @loadOlder.
  ///
  /// In en, this message translates to:
  /// **'Load older messages'**
  String get loadOlder;

  /// No description provided for @archiveAction.
  ///
  /// In en, this message translates to:
  /// **'Archive'**
  String get archiveAction;

  /// No description provided for @deleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAction;

  /// No description provided for @deleteForever.
  ///
  /// In en, this message translates to:
  /// **'Delete forever'**
  String get deleteForever;

  /// No description provided for @markUnread.
  ///
  /// In en, this message translates to:
  /// **'Mark as unread'**
  String get markUnread;

  /// No description provided for @markRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get markRead;

  /// No description provided for @star.
  ///
  /// In en, this message translates to:
  /// **'Star'**
  String get star;

  /// No description provided for @unstar.
  ///
  /// In en, this message translates to:
  /// **'Remove star'**
  String get unstar;

  /// No description provided for @archived.
  ///
  /// In en, this message translates to:
  /// **'Archived'**
  String get archived;

  /// No description provided for @movedToTrash.
  ///
  /// In en, this message translates to:
  /// **'Moved to Trash'**
  String get movedToTrash;

  /// No description provided for @deletedForever.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get deletedForever;

  /// No description provided for @noSubject.
  ///
  /// In en, this message translates to:
  /// **'(no subject)'**
  String get noSubject;

  /// No description provided for @unknownSender.
  ///
  /// In en, this message translates to:
  /// **'(unknown sender)'**
  String get unknownSender;

  /// No description provided for @toLabel.
  ///
  /// In en, this message translates to:
  /// **'To'**
  String get toLabel;

  /// No description provided for @ccLabel.
  ///
  /// In en, this message translates to:
  /// **'Cc'**
  String get ccLabel;

  /// No description provided for @attachments.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 attachment} other{{count} attachments}}'**
  String attachments(int count);

  /// No description provided for @plainTextNote.
  ///
  /// In en, this message translates to:
  /// **'Shown as plain text. Nothing is loaded from the sender\'s servers.'**
  String get plainTextNote;

  /// No description provided for @bodyFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this message. Check the connection and try again.'**
  String get bodyFailed;

  /// No description provided for @tryAgain.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get tryAgain;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @newMessage.
  ///
  /// In en, this message translates to:
  /// **'New message'**
  String get newMessage;

  /// No description provided for @replyAction.
  ///
  /// In en, this message translates to:
  /// **'Reply'**
  String get replyAction;

  /// No description provided for @replyAllAction.
  ///
  /// In en, this message translates to:
  /// **'Reply all'**
  String get replyAllAction;

  /// No description provided for @forwardAction.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get forwardAction;

  /// No description provided for @fromLabel.
  ///
  /// In en, this message translates to:
  /// **'From'**
  String get fromLabel;

  /// No description provided for @bccLabel.
  ///
  /// In en, this message translates to:
  /// **'Bcc'**
  String get bccLabel;

  /// No description provided for @showCcBcc.
  ///
  /// In en, this message translates to:
  /// **'Add Cc and Bcc'**
  String get showCcBcc;

  /// No description provided for @subjectLabel.
  ///
  /// In en, this message translates to:
  /// **'Subject'**
  String get subjectLabel;

  /// No description provided for @bodyHint.
  ///
  /// In en, this message translates to:
  /// **'Write your message'**
  String get bodyHint;

  /// No description provided for @sendAction.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get sendAction;

  /// No description provided for @attachAction.
  ///
  /// In en, this message translates to:
  /// **'Attach files'**
  String get attachAction;

  /// No description provided for @removeAttachment.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String removeAttachment(String name);

  /// No description provided for @messageSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get messageSent;

  /// No description provided for @noRecipients.
  ///
  /// In en, this message translates to:
  /// **'Add at least one recipient.'**
  String get noRecipients;

  /// No description provided for @badAddresses.
  ///
  /// In en, this message translates to:
  /// **'Check these addresses: {list}'**
  String badAddresses(String list);

  /// No description provided for @noSubjectTitle.
  ///
  /// In en, this message translates to:
  /// **'Send without a subject?'**
  String get noSubjectTitle;

  /// No description provided for @noSubjectBody.
  ///
  /// In en, this message translates to:
  /// **'The message has no subject line.'**
  String get noSubjectBody;

  /// No description provided for @discardTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard this message?'**
  String get discardTitle;

  /// No description provided for @discardBody.
  ///
  /// In en, this message translates to:
  /// **'What you wrote here will be lost.'**
  String get discardBody;

  /// No description provided for @discardAction.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discardAction;

  /// No description provided for @keepWriting.
  ///
  /// In en, this message translates to:
  /// **'Keep writing'**
  String get keepWriting;

  /// No description provided for @sendFailedOffline.
  ///
  /// In en, this message translates to:
  /// **'Not sent: no connection. Your message is still here, try again.'**
  String get sendFailedOffline;

  /// No description provided for @sendFailedSignIn.
  ///
  /// In en, this message translates to:
  /// **'Not sent: the server refused the password. Check the account in Mail accounts.'**
  String get sendFailedSignIn;

  /// No description provided for @sendFailedCertificate.
  ///
  /// In en, this message translates to:
  /// **'Not sent: the server\'s security certificate can\'t be trusted.'**
  String get sendFailedCertificate;

  /// No description provided for @sendFailedServer.
  ///
  /// In en, this message translates to:
  /// **'Not sent: the server refused the message. {detail}'**
  String sendFailedServer(String detail);

  /// No description provided for @attachmentsTooBig.
  ///
  /// In en, this message translates to:
  /// **'Attachments can be 18 MB together at most. Most mail servers refuse more.'**
  String get attachmentsTooBig;

  /// No description provided for @filesTooBig.
  ///
  /// In en, this message translates to:
  /// **'Too big to attach: {names}'**
  String filesTooBig(String names);

  /// No description provided for @attachFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read that file.'**
  String get attachFailed;

  /// No description provided for @quoteHeader.
  ///
  /// In en, this message translates to:
  /// **'On {date}, {sender} wrote:'**
  String quoteHeader(String date, String sender);

  /// No description provided for @forwardedMessage.
  ///
  /// In en, this message translates to:
  /// **'Forwarded message'**
  String get forwardedMessage;

  /// No description provided for @sending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get sending;

  /// No description provided for @dateLabel.
  ///
  /// In en, this message translates to:
  /// **'Date'**
  String get dateLabel;

  /// No description provided for @importMail.
  ///
  /// In en, this message translates to:
  /// **'Import mail'**
  String get importMail;

  /// No description provided for @importInto.
  ///
  /// In en, this message translates to:
  /// **'Into'**
  String get importInto;

  /// No description provided for @importFromAccount.
  ///
  /// In en, this message translates to:
  /// **'From another account'**
  String get importFromAccount;

  /// No description provided for @importNeedTwo.
  ///
  /// In en, this message translates to:
  /// **'Add the account you\'re moving from in Mail accounts, then copy its mail here.'**
  String get importNeedTwo;

  /// No description provided for @importFoldersHint.
  ///
  /// In en, this message translates to:
  /// **'All mail is copied last, into Archive, and only with what no other folder has (in Gmail, your archived mail). Spam and Trash are left out unless you tick them.'**
  String get importFoldersHint;

  /// No description provided for @importStart.
  ///
  /// In en, this message translates to:
  /// **'Start import'**
  String get importStart;

  /// No description provided for @importNoFolders.
  ///
  /// In en, this message translates to:
  /// **'Pick at least one folder.'**
  String get importNoFolders;

  /// No description provided for @importOutlook.
  ///
  /// In en, this message translates to:
  /// **'Outlook.com and Hotmail need Microsoft sign-in, which isn\'t ready yet.'**
  String get importOutlook;

  /// No description provided for @importFromFile.
  ///
  /// In en, this message translates to:
  /// **'From a file'**
  String get importFromFile;

  /// No description provided for @importFileHint.
  ///
  /// In en, this message translates to:
  /// **'Google Takeout gives your Gmail as an .mbox file: its labels become folders, and read and starred marks are kept. Other .mbox and .eml files go to a folder called {folder}.'**
  String importFileHint(String folder);

  /// No description provided for @importedFolder.
  ///
  /// In en, this message translates to:
  /// **'Imported'**
  String get importedFolder;

  /// No description provided for @importChooseFiles.
  ///
  /// In en, this message translates to:
  /// **'Choose .mbox or .eml files'**
  String get importChooseFiles;

  /// No description provided for @importKeepOpen.
  ///
  /// In en, this message translates to:
  /// **'Keep ZT Mail open while it copies. If it stops, start the same import again: it carries on where it stopped and never copies a message twice.'**
  String get importKeepOpen;

  /// No description provided for @importPreparing.
  ///
  /// In en, this message translates to:
  /// **'Getting ready…'**
  String get importPreparing;

  /// No description provided for @importRunning.
  ///
  /// In en, this message translates to:
  /// **'Importing…'**
  String get importRunning;

  /// No description provided for @importPaused.
  ///
  /// In en, this message translates to:
  /// **'Paused. Start the same import again to carry on.'**
  String get importPaused;

  /// No description provided for @importDone.
  ///
  /// In en, this message translates to:
  /// **'Import finished'**
  String get importDone;

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'Import stopped'**
  String get importFailed;

  /// No description provided for @importFailOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. Start the same import again to carry on.'**
  String get importFailOffline;

  /// No description provided for @importFailSignIn.
  ///
  /// In en, this message translates to:
  /// **'A server refused the password. Check Mail accounts, then start it again.'**
  String get importFailSignIn;

  /// No description provided for @importFailCertificate.
  ///
  /// In en, this message translates to:
  /// **'A server\'s security certificate can\'t be trusted.'**
  String get importFailCertificate;

  /// No description provided for @importFailServer.
  ///
  /// In en, this message translates to:
  /// **'The server had a problem. {detail}'**
  String importFailServer(String detail);

  /// No description provided for @importCounts.
  ///
  /// In en, this message translates to:
  /// **'{copied} copied · {skipped} already there or left out · {failed} refused by the server'**
  String importCounts(String copied, String skipped, String failed);

  /// No description provided for @importPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get importPause;

  /// No description provided for @importClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get importClose;

  /// No description provided for @notifySetting.
  ///
  /// In en, this message translates to:
  /// **'New mail notifications'**
  String get notifySetting;

  /// No description provided for @notifySettingHint.
  ///
  /// In en, this message translates to:
  /// **'This phone checks each inbox about every 15 minutes. Your passwords and mail never leave it.'**
  String get notifySettingHint;

  /// No description provided for @notifyDetails.
  ///
  /// In en, this message translates to:
  /// **'Show sender and subject'**
  String get notifyDetails;

  /// No description provided for @notifyDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Off: notifications only say how many new messages there are.'**
  String get notifyDetailsHint;

  /// No description provided for @notifyRefused.
  ///
  /// In en, this message translates to:
  /// **'Notifications are off for ZT Mail. Turn them on in the phone\'s settings.'**
  String get notifyRefused;

  /// No description provided for @notifyChannel.
  ///
  /// In en, this message translates to:
  /// **'New mail'**
  String get notifyChannel;

  /// No description provided for @notifyTitle.
  ///
  /// In en, this message translates to:
  /// **'New mail'**
  String get notifyTitle;

  /// No description provided for @notifyCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String notifyCount(int count);

  /// No description provided for @draftSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved to Drafts'**
  String get draftSaved;

  /// No description provided for @draftNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Draft not saved'**
  String get draftNotSaved;

  /// No description provided for @saveAttachment.
  ///
  /// In en, this message translates to:
  /// **'Save to phone'**
  String get saveAttachment;

  /// No description provided for @attachmentSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get attachmentSaved;

  /// No description provided for @attachmentNoApp.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone opens this kind of file. Save it instead.'**
  String get attachmentNoApp;

  /// No description provided for @attachmentOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open this file.'**
  String get attachmentOpenFailed;

  /// No description provided for @attachmentDownloadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t download this file. Check the connection and try again.'**
  String get attachmentDownloadFailed;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search mail'**
  String get searchHint;

  /// No description provided for @searchNoResults.
  ///
  /// In en, this message translates to:
  /// **'No messages found'**
  String get searchNoResults;

  /// No description provided for @searchSavedOnly.
  ///
  /// In en, this message translates to:
  /// **'Showing only mail saved on this phone. The server couldn\'t be reached.'**
  String get searchSavedOnly;

  /// No description provided for @searchSearching.
  ///
  /// In en, this message translates to:
  /// **'Searching the server…'**
  String get searchSearching;

  /// No description provided for @allInboxes.
  ///
  /// In en, this message translates to:
  /// **'All inboxes'**
  String get allInboxes;

  /// No description provided for @moveToFolder.
  ///
  /// In en, this message translates to:
  /// **'Move to folder'**
  String get moveToFolder;

  /// No description provided for @movedTo.
  ///
  /// In en, this message translates to:
  /// **'Moved to {folder}'**
  String movedTo(String folder);

  /// No description provided for @openMessage.
  ///
  /// In en, this message translates to:
  /// **'Open message'**
  String get openMessage;

  /// No description provided for @conversationsSetting.
  ///
  /// In en, this message translates to:
  /// **'Group by conversation'**
  String get conversationsSetting;

  /// No description provided for @conversationsSettingHint.
  ///
  /// In en, this message translates to:
  /// **'Replies share one row with the message they answer.'**
  String get conversationsSettingHint;

  /// No description provided for @undoAction.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undoAction;

  /// No description provided for @sendLater.
  ///
  /// In en, this message translates to:
  /// **'Send later'**
  String get sendLater;

  /// No description provided for @sendLaterQueued.
  ///
  /// In en, this message translates to:
  /// **'Will be sent {time}'**
  String sendLaterQueued(String time);

  /// No description provided for @sendLaterTomorrowMorning.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow morning'**
  String get sendLaterTomorrowMorning;

  /// No description provided for @sendLaterTomorrowAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Tomorrow afternoon'**
  String get sendLaterTomorrowAfternoon;

  /// No description provided for @sendLaterNextWeek.
  ///
  /// In en, this message translates to:
  /// **'Next week'**
  String get sendLaterNextWeek;

  /// No description provided for @sendLaterPick.
  ///
  /// In en, this message translates to:
  /// **'Pick a date and time'**
  String get sendLaterPick;

  /// No description provided for @sendLaterPast.
  ///
  /// In en, this message translates to:
  /// **'That time has passed. Pick a later one.'**
  String get sendLaterPast;

  /// No description provided for @outbox.
  ///
  /// In en, this message translates to:
  /// **'Outbox'**
  String get outbox;

  /// No description provided for @outboxEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing is waiting to go.'**
  String get outboxEmpty;

  /// No description provided for @outboxSendsAt.
  ///
  /// In en, this message translates to:
  /// **'Sends {time}'**
  String outboxSendsAt(String time);

  /// No description provided for @outboxRetry.
  ///
  /// In en, this message translates to:
  /// **'Not sent: {reason}. Tries again {time}.'**
  String outboxRetry(String reason, String time);

  /// No description provided for @outboxHeld.
  ///
  /// In en, this message translates to:
  /// **'Not sent: {reason}. Fix it, then tap Send now.'**
  String outboxHeld(String reason);

  /// No description provided for @outboxFailedSnack.
  ///
  /// In en, this message translates to:
  /// **'Not sent: {reason}. It waits in the Outbox.'**
  String outboxFailedSnack(String reason);

  /// No description provided for @outboxReasonOffline.
  ///
  /// In en, this message translates to:
  /// **'no connection'**
  String get outboxReasonOffline;

  /// No description provided for @outboxReasonSignIn.
  ///
  /// In en, this message translates to:
  /// **'the server refused the password'**
  String get outboxReasonSignIn;

  /// No description provided for @outboxReasonCertificate.
  ///
  /// In en, this message translates to:
  /// **'the server\'s certificate can\'t be trusted'**
  String get outboxReasonCertificate;

  /// No description provided for @outboxReasonServer.
  ///
  /// In en, this message translates to:
  /// **'the server refused it'**
  String get outboxReasonServer;

  /// No description provided for @outboxSendNow.
  ///
  /// In en, this message translates to:
  /// **'Send now'**
  String get outboxSendNow;

  /// No description provided for @outboxEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get outboxEdit;

  /// No description provided for @outboxDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this message?'**
  String get outboxDeleteTitle;

  /// No description provided for @outboxDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'It won\'t be sent.'**
  String get outboxDeleteBody;

  /// No description provided for @outboxDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted. It won\'t be sent.'**
  String get outboxDeleted;

  /// No description provided for @outboxNotifyTitle.
  ///
  /// In en, this message translates to:
  /// **'A message wasn\'t sent'**
  String get outboxNotifyTitle;

  /// No description provided for @outboxNotifyChannel.
  ///
  /// In en, this message translates to:
  /// **'Messages not sent'**
  String get outboxNotifyChannel;

  /// No description provided for @undoSetting.
  ///
  /// In en, this message translates to:
  /// **'Undo send'**
  String get undoSetting;

  /// No description provided for @undoSettingHint.
  ///
  /// In en, this message translates to:
  /// **'How long you can take a message back after Send'**
  String get undoSettingHint;

  /// No description provided for @undoOff.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get undoOff;

  /// No description provided for @undoSeconds.
  ///
  /// In en, this message translates to:
  /// **'{n} seconds'**
  String undoSeconds(int n);

  /// No description provided for @showFormatted.
  ///
  /// In en, this message translates to:
  /// **'Show formatted'**
  String get showFormatted;

  /// No description provided for @showPlainText.
  ///
  /// In en, this message translates to:
  /// **'Show as plain text'**
  String get showPlainText;

  /// No description provided for @imagesBlocked.
  ///
  /// In en, this message translates to:
  /// **'Pictures from the internet are hidden, so the sender can\'t tell that you opened this.'**
  String get imagesBlocked;

  /// No description provided for @showImages.
  ///
  /// In en, this message translates to:
  /// **'Show pictures'**
  String get showImages;

  /// No description provided for @alwaysShowImages.
  ///
  /// In en, this message translates to:
  /// **'Always from {sender}'**
  String alwaysShowImages(String sender);

  /// No description provided for @trackersRemoved.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 tracker removed} other{{n} trackers removed}}'**
  String trackersRemoved(int n);

  /// No description provided for @openLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Open this link?'**
  String get openLinkTitle;

  /// No description provided for @openLinkAction.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openLinkAction;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copyLink;

  /// No description provided for @linkCopied.
  ///
  /// In en, this message translates to:
  /// **'Link copied'**
  String get linkCopied;

  /// No description provided for @linkOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'No app on this phone opens this link.'**
  String get linkOpenFailed;

  /// No description provided for @formattedSetting.
  ///
  /// In en, this message translates to:
  /// **'Show mail formatted'**
  String get formattedSetting;

  /// No description provided for @formattedSettingHint.
  ///
  /// In en, this message translates to:
  /// **'Pictures from the internet stay hidden until you allow them. Off: plain text.'**
  String get formattedSettingHint;

  /// No description provided for @reportSpam.
  ///
  /// In en, this message translates to:
  /// **'Report spam'**
  String get reportSpam;

  /// No description provided for @notSpam.
  ///
  /// In en, this message translates to:
  /// **'Not spam'**
  String get notSpam;

  /// No description provided for @reportSpamTitle.
  ///
  /// In en, this message translates to:
  /// **'Report as spam?'**
  String get reportSpamTitle;

  /// No description provided for @reportSpamBody.
  ///
  /// In en, this message translates to:
  /// **'It moves to Spam, and this phone learns what your spam looks like. Nothing is sent anywhere.'**
  String get reportSpamBody;

  /// No description provided for @blockSenderCheck.
  ///
  /// In en, this message translates to:
  /// **'Also block {sender}'**
  String blockSenderCheck(String sender);

  /// No description provided for @reportedSpam.
  ///
  /// In en, this message translates to:
  /// **'Moved to Spam'**
  String get reportedSpam;

  /// No description provided for @reportedSpamNoJunk.
  ///
  /// In en, this message translates to:
  /// **'Reported. This account has no Spam folder, so it stays here.'**
  String get reportedSpamNoJunk;

  /// No description provided for @markedNotSpam.
  ///
  /// In en, this message translates to:
  /// **'Moved to Inbox'**
  String get markedNotSpam;

  /// No description provided for @blockSender.
  ///
  /// In en, this message translates to:
  /// **'Block sender'**
  String get blockSender;

  /// No description provided for @blockedSender.
  ///
  /// In en, this message translates to:
  /// **'{sender} is blocked. New mail from them goes to Spam.'**
  String blockedSender(String sender);

  /// No description provided for @blockedSenders.
  ///
  /// In en, this message translates to:
  /// **'Blocked senders'**
  String get blockedSenders;

  /// No description provided for @blockedSendersHint.
  ///
  /// In en, this message translates to:
  /// **'New mail from them goes straight to Spam'**
  String get blockedSendersHint;

  /// No description provided for @blockedNone.
  ///
  /// In en, this message translates to:
  /// **'No one is blocked.'**
  String get blockedNone;

  /// No description provided for @unblock.
  ///
  /// In en, this message translates to:
  /// **'Unblock'**
  String get unblock;

  /// No description provided for @senderVerified.
  ///
  /// In en, this message translates to:
  /// **'Sender confirmed by {domain}'**
  String senderVerified(String domain);

  /// No description provided for @warnTitle.
  ///
  /// In en, this message translates to:
  /// **'Be careful with this message'**
  String get warnTitle;

  /// No description provided for @warnAuthFailed.
  ///
  /// In en, this message translates to:
  /// **'{domain} says this message did not come from it.'**
  String warnAuthFailed(String domain);

  /// No description provided for @warnNameAddress.
  ///
  /// In en, this message translates to:
  /// **'The sender\'s name shows another address than the one it really came from.'**
  String get warnNameAddress;

  /// No description provided for @warnLookAlike.
  ///
  /// In en, this message translates to:
  /// **'{domain} looks like {real} but is not.'**
  String warnLookAlike(String domain, String real);

  /// No description provided for @warnReplyTo.
  ///
  /// In en, this message translates to:
  /// **'A reply would go to {domain}, not to the sender.'**
  String warnReplyTo(String domain);

  /// No description provided for @pgpLockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Encrypted mail'**
  String get pgpLockedTitle;

  /// No description provided for @pgpLockedBody.
  ///
  /// In en, this message translates to:
  /// **'It was encrypted to a key this phone doesn\'t have, so it can\'t be opened here.'**
  String get pgpLockedBody;

  /// No description provided for @pgpEncrypted.
  ///
  /// In en, this message translates to:
  /// **'Encrypted end to end'**
  String get pgpEncrypted;

  /// No description provided for @pgpSigned.
  ///
  /// In en, this message translates to:
  /// **'signed by the sender'**
  String get pgpSigned;

  /// No description provided for @pgpSignedUnknown.
  ///
  /// In en, this message translates to:
  /// **'signed with a key this phone doesn\'t know yet'**
  String get pgpSignedUnknown;

  /// No description provided for @pgpSignedBad.
  ///
  /// In en, this message translates to:
  /// **'the signature doesn\'t match: it may have been changed on the way'**
  String get pgpSignedBad;

  /// No description provided for @encryptOn.
  ///
  /// In en, this message translates to:
  /// **'Encrypted end to end'**
  String get encryptOn;

  /// No description provided for @encryptOff.
  ///
  /// In en, this message translates to:
  /// **'Not encrypted'**
  String get encryptOff;

  /// No description provided for @encryptNeedsKeys.
  ///
  /// In en, this message translates to:
  /// **'Can be encrypted only when every recipient has a key'**
  String get encryptNeedsKeys;

  /// No description provided for @encryptionKeys.
  ///
  /// In en, this message translates to:
  /// **'Encryption keys'**
  String get encryptionKeys;

  /// No description provided for @encryptionKeysHint.
  ///
  /// In en, this message translates to:
  /// **'Your keys, and keys of people you write to'**
  String get encryptionKeysHint;

  /// No description provided for @encryptionIntro.
  ///
  /// In en, this message translates to:
  /// **'Mail between people who have keys is encrypted on this phone and opened only on theirs. Your key is offered in every mail you send, and keys are looked up in the recipient\'s domain.'**
  String get encryptionIntro;

  /// No description provided for @yourKeys.
  ///
  /// In en, this message translates to:
  /// **'Your keys'**
  String get yourKeys;

  /// No description provided for @othersKeys.
  ///
  /// In en, this message translates to:
  /// **'Other people\'s keys'**
  String get othersKeys;

  /// No description provided for @noOthersKeys.
  ///
  /// In en, this message translates to:
  /// **'None yet. Keys come with mail from apps that offer them.'**
  String get noOthersKeys;

  /// No description provided for @noKeyYet.
  ///
  /// In en, this message translates to:
  /// **'No key yet. One is made with your first mail.'**
  String get noKeyYet;

  /// No description provided for @makeKey.
  ///
  /// In en, this message translates to:
  /// **'Make key'**
  String get makeKey;

  /// No description provided for @copyPublicKey.
  ///
  /// In en, this message translates to:
  /// **'Copy public key'**
  String get copyPublicKey;

  /// No description provided for @publicKeyCopied.
  ///
  /// In en, this message translates to:
  /// **'Public key copied'**
  String get publicKeyCopied;

  /// No description provided for @addAction.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get addAction;

  /// No description provided for @addPublicKey.
  ///
  /// In en, this message translates to:
  /// **'Add a public key'**
  String get addPublicKey;

  /// No description provided for @addPublicKeyHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a key that starts with -----BEGIN PGP PUBLIC KEY BLOCK-----'**
  String get addPublicKeyHint;

  /// No description provided for @publicKeyInvalid.
  ///
  /// In en, this message translates to:
  /// **'That is not a public key with an email address'**
  String get publicKeyInvalid;

  /// No description provided for @publicKeyAdded.
  ///
  /// In en, this message translates to:
  /// **'Key of {email} added'**
  String publicKeyAdded(String email);

  /// No description provided for @keyFromMail.
  ///
  /// In en, this message translates to:
  /// **'From their mail'**
  String get keyFromMail;

  /// No description provided for @keyFromDirectory.
  ///
  /// In en, this message translates to:
  /// **'From their domain\'s key directory'**
  String get keyFromDirectory;

  /// No description provided for @keyAddedByYou.
  ///
  /// In en, this message translates to:
  /// **'Added by you'**
  String get keyAddedByYou;

  /// No description provided for @forgetKey.
  ///
  /// In en, this message translates to:
  /// **'Forget key'**
  String get forgetKey;

  /// No description provided for @mailingList.
  ///
  /// In en, this message translates to:
  /// **'From a mailing list'**
  String get mailingList;

  /// No description provided for @unsubscribeAction.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribe'**
  String get unsubscribeAction;

  /// No description provided for @unsubscribeTitle.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribe from {sender}?'**
  String unsubscribeTitle(String sender);

  /// No description provided for @unsubscribeBody.
  ///
  /// In en, this message translates to:
  /// **'The list is asked to stop sending you mail. It may take a few days.'**
  String get unsubscribeBody;

  /// No description provided for @unsubscribed.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribed'**
  String get unsubscribed;

  /// No description provided for @unsubscribeSent.
  ///
  /// In en, this message translates to:
  /// **'Unsubscribe request sent'**
  String get unsubscribeSent;

  /// No description provided for @exportFolder.
  ///
  /// In en, this message translates to:
  /// **'Export folder (.mbox)'**
  String get exportFolder;

  /// No description provided for @exportingFolder.
  ///
  /// In en, this message translates to:
  /// **'Exporting {folder}'**
  String exportingFolder(String folder);

  /// No description provided for @exportProgress.
  ///
  /// In en, this message translates to:
  /// **'{done} of {total} messages'**
  String exportProgress(int done, int total);

  /// No description provided for @exportDone.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 message exported} other{{count} messages exported}}'**
  String exportDone(int count);

  /// No description provided for @exportNotSaved.
  ///
  /// In en, this message translates to:
  /// **'Not saved'**
  String get exportNotSaved;

  /// No description provided for @exportFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t export. Check your connection and try again.'**
  String get exportFailed;

  /// No description provided for @saveAsEml.
  ///
  /// In en, this message translates to:
  /// **'Save as file (.eml)'**
  String get saveAsEml;

  /// No description provided for @insertTemplate.
  ///
  /// In en, this message translates to:
  /// **'Insert template'**
  String get insertTemplate;

  /// No description provided for @saveAsTemplate.
  ///
  /// In en, this message translates to:
  /// **'Save as template'**
  String get saveAsTemplate;

  /// No description provided for @templateName.
  ///
  /// In en, this message translates to:
  /// **'Template name'**
  String get templateName;

  /// No description provided for @templateSaved.
  ///
  /// In en, this message translates to:
  /// **'Template \"{name}\" saved'**
  String templateSaved(String name);

  /// No description provided for @noTemplates.
  ///
  /// In en, this message translates to:
  /// **'No templates yet. Write a message and choose Save as template.'**
  String get noTemplates;

  /// No description provided for @templates.
  ///
  /// In en, this message translates to:
  /// **'Templates'**
  String get templates;

  /// No description provided for @templatesHint.
  ///
  /// In en, this message translates to:
  /// **'Messages you send often'**
  String get templatesHint;

  /// No description provided for @deleteTemplate.
  ///
  /// In en, this message translates to:
  /// **'Delete template'**
  String get deleteTemplate;

  /// No description provided for @snooze.
  ///
  /// In en, this message translates to:
  /// **'Snooze'**
  String get snooze;

  /// No description provided for @snoozeUntil.
  ///
  /// In en, this message translates to:
  /// **'Snooze until'**
  String get snoozeUntil;

  /// No description provided for @snoozeLaterToday.
  ///
  /// In en, this message translates to:
  /// **'Later today'**
  String get snoozeLaterToday;

  /// No description provided for @snoozeThisEvening.
  ///
  /// In en, this message translates to:
  /// **'This evening'**
  String get snoozeThisEvening;

  /// No description provided for @snoozedUntil.
  ///
  /// In en, this message translates to:
  /// **'Snoozed until {when}'**
  String snoozedUntil(String when);

  /// No description provided for @snoozeFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t snooze. Check your connection and try again.'**
  String get snoozeFailed;

  /// No description provided for @unsnooze.
  ///
  /// In en, this message translates to:
  /// **'Unsnooze'**
  String get unsnooze;

  /// No description provided for @unsnoozed.
  ///
  /// In en, this message translates to:
  /// **'Back where it was'**
  String get unsnoozed;

  /// No description provided for @snoozedNote.
  ///
  /// In en, this message translates to:
  /// **'Until {when}'**
  String snoozedNote(String when);

  /// No description provided for @backFromSnooze.
  ///
  /// In en, this message translates to:
  /// **'Back from snooze'**
  String get backFromSnooze;

  /// No description provided for @rules.
  ///
  /// In en, this message translates to:
  /// **'Rules'**
  String get rules;

  /// No description provided for @rulesHint.
  ///
  /// In en, this message translates to:
  /// **'Sort new mail on this phone'**
  String get rulesHint;

  /// No description provided for @rulesExplained.
  ///
  /// In en, this message translates to:
  /// **'Rules run on your phones when new mail reaches the inbox. They are kept in your encrypted vault, so each of your phones applies the same ones.'**
  String get rulesExplained;

  /// No description provided for @noRules.
  ///
  /// In en, this message translates to:
  /// **'No rules yet. A rule can mark new mail read, star it or move it, by sender, recipient or subject.'**
  String get noRules;

  /// No description provided for @newRule.
  ///
  /// In en, this message translates to:
  /// **'New rule'**
  String get newRule;

  /// No description provided for @editRule.
  ///
  /// In en, this message translates to:
  /// **'Edit rule'**
  String get editRule;

  /// No description provided for @deleteRule.
  ///
  /// In en, this message translates to:
  /// **'Delete rule'**
  String get deleteRule;

  /// No description provided for @makeRule.
  ///
  /// In en, this message translates to:
  /// **'Make a rule'**
  String get makeRule;

  /// No description provided for @ruleName.
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get ruleName;

  /// No description provided for @ruleAccount.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get ruleAccount;

  /// No description provided for @allAccounts.
  ///
  /// In en, this message translates to:
  /// **'All accounts'**
  String get allAccounts;

  /// No description provided for @ruleWhen.
  ///
  /// In en, this message translates to:
  /// **'When new mail has'**
  String get ruleWhen;

  /// No description provided for @ruleFrom.
  ///
  /// In en, this message translates to:
  /// **'Sender contains'**
  String get ruleFrom;

  /// No description provided for @ruleTo.
  ///
  /// In en, this message translates to:
  /// **'Recipient contains'**
  String get ruleTo;

  /// No description provided for @ruleSubject.
  ///
  /// In en, this message translates to:
  /// **'Subject contains'**
  String get ruleSubject;

  /// No description provided for @ruleThen.
  ///
  /// In en, this message translates to:
  /// **'Then'**
  String get ruleThen;

  /// No description provided for @ruleMarkRead.
  ///
  /// In en, this message translates to:
  /// **'Mark as read'**
  String get ruleMarkRead;

  /// No description provided for @ruleStar.
  ///
  /// In en, this message translates to:
  /// **'Star'**
  String get ruleStar;

  /// No description provided for @ruleMove.
  ///
  /// In en, this message translates to:
  /// **'Move to'**
  String get ruleMove;

  /// No description provided for @ruleDontMove.
  ///
  /// In en, this message translates to:
  /// **'Leave in the inbox'**
  String get ruleDontMove;

  /// No description provided for @ruleOtherFolder.
  ///
  /// In en, this message translates to:
  /// **'Another folder…'**
  String get ruleOtherFolder;

  /// No description provided for @ruleFolderNeedsAccount.
  ///
  /// In en, this message translates to:
  /// **'To move to a folder of your own, pick one account first.'**
  String get ruleFolderNeedsAccount;

  /// No description provided for @ruleNeedsCondition.
  ///
  /// In en, this message translates to:
  /// **'Fill in a sender, recipient or subject'**
  String get ruleNeedsCondition;

  /// No description provided for @ruleNeedsAction.
  ///
  /// In en, this message translates to:
  /// **'Choose what the rule does'**
  String get ruleNeedsAction;

  /// No description provided for @saveRule.
  ///
  /// In en, this message translates to:
  /// **'Save rule'**
  String get saveRule;

  /// No description provided for @ruleFromIs.
  ///
  /// In en, this message translates to:
  /// **'From: {text}'**
  String ruleFromIs(String text);

  /// No description provided for @ruleToIs.
  ///
  /// In en, this message translates to:
  /// **'To: {text}'**
  String ruleToIs(String text);

  /// No description provided for @ruleSubjectIs.
  ///
  /// In en, this message translates to:
  /// **'Subject: {text}'**
  String ruleSubjectIs(String text);

  /// No description provided for @ruleMoveTo.
  ///
  /// In en, this message translates to:
  /// **'To {folder}'**
  String ruleMoveTo(String folder);

  /// No description provided for @invite.
  ///
  /// In en, this message translates to:
  /// **'Invitation'**
  String get invite;

  /// No description provided for @inviteAllDay.
  ///
  /// In en, this message translates to:
  /// **'All day'**
  String get inviteAllDay;

  /// No description provided for @inviteCanceled.
  ///
  /// In en, this message translates to:
  /// **'This event was canceled'**
  String get inviteCanceled;

  /// No description provided for @inviteOrganizer.
  ///
  /// In en, this message translates to:
  /// **'Organizer: {name}'**
  String inviteOrganizer(String name);

  /// No description provided for @inviteGuests.
  ///
  /// In en, this message translates to:
  /// **'{count} guests'**
  String inviteGuests(int count);

  /// No description provided for @inviteGoing.
  ///
  /// In en, this message translates to:
  /// **'Going?'**
  String get inviteGoing;

  /// No description provided for @inviteYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get inviteYes;

  /// No description provided for @inviteMaybe.
  ///
  /// In en, this message translates to:
  /// **'Maybe'**
  String get inviteMaybe;

  /// No description provided for @inviteNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get inviteNo;

  /// No description provided for @inviteYouAnswered.
  ///
  /// In en, this message translates to:
  /// **'You answered: {answer}'**
  String inviteYouAnswered(String answer);

  /// No description provided for @inviteAdd.
  ///
  /// In en, this message translates to:
  /// **'Add to calendar'**
  String get inviteAdd;

  /// No description provided for @inviteOpenCalendar.
  ///
  /// In en, this message translates to:
  /// **'Open in calendar'**
  String get inviteOpenCalendar;

  /// No description provided for @inviteAnswerSent.
  ///
  /// In en, this message translates to:
  /// **'Answer sent'**
  String get inviteAnswerSent;

  /// No description provided for @inviteNoOrganizer.
  ///
  /// In en, this message translates to:
  /// **'This invite doesn\'t say whom to answer'**
  String get inviteNoOrganizer;

  /// No description provided for @inviteNoCalendar.
  ///
  /// In en, this message translates to:
  /// **'Install ZT Calendar to add it'**
  String get inviteNoCalendar;

  /// No description provided for @inviteAcceptedSubject.
  ///
  /// In en, this message translates to:
  /// **'Accepted: {title}'**
  String inviteAcceptedSubject(String title);

  /// No description provided for @inviteMaybeSubject.
  ///
  /// In en, this message translates to:
  /// **'Tentative: {title}'**
  String inviteMaybeSubject(String title);

  /// No description provided for @inviteDeclinedSubject.
  ///
  /// In en, this message translates to:
  /// **'Declined: {title}'**
  String inviteDeclinedSubject(String title);

  /// No description provided for @inviteAcceptedText.
  ///
  /// In en, this message translates to:
  /// **'{name} accepted this invitation.'**
  String inviteAcceptedText(String name);

  /// No description provided for @inviteMaybeText.
  ///
  /// In en, this message translates to:
  /// **'{name} might attend.'**
  String inviteMaybeText(String name);

  /// No description provided for @inviteDeclinedText.
  ///
  /// In en, this message translates to:
  /// **'{name} declined this invitation.'**
  String inviteDeclinedText(String name);

  /// No description provided for @turnIntoTask.
  ///
  /// In en, this message translates to:
  /// **'Turn into task'**
  String get turnIntoTask;

  /// No description provided for @noTasksApp.
  ///
  /// In en, this message translates to:
  /// **'Install ZT Tasks to make tasks from mail'**
  String get noTasksApp;

  /// No description provided for @contactsLookupSetting.
  ///
  /// In en, this message translates to:
  /// **'Addresses from ZT Contacts'**
  String get contactsLookupSetting;

  /// No description provided for @contactsLookupHint.
  ///
  /// In en, this message translates to:
  /// **'Suggest people from ZT Contacts while you type a recipient. ZT Contacts must copy them to the phone (its Phone contacts setting).'**
  String get contactsLookupHint;

  /// No description provided for @contactsLookupDenied.
  ///
  /// In en, this message translates to:
  /// **'Mail can\'t read the phone\'s contacts. Allow it in Android settings.'**
  String get contactsLookupDenied;

  /// No description provided for @widgetDetails.
  ///
  /// In en, this message translates to:
  /// **'Show details on the home screen'**
  String get widgetDetails;

  /// No description provided for @widgetDetailsHint.
  ///
  /// In en, this message translates to:
  /// **'Off: the widget shows only how many unread messages there are. On: senders and subjects are stored unencrypted on this phone for the home screen.'**
  String get widgetDetailsHint;
}

class _AppL10nDelegate extends LocalizationsDelegate<AppL10n> {
  const _AppL10nDelegate();

  @override
  Future<AppL10n> load(Locale locale) {
    return SynchronousFuture<AppL10n>(lookupAppL10n(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'he'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppL10nDelegate old) => false;
}

AppL10n lookupAppL10n(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppL10nEn();
    case 'he':
      return AppL10nHe();
  }

  throw FlutterError(
    'AppL10n.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
