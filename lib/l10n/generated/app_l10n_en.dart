// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppL10nEn extends AppL10n {
  AppL10nEn([String locale = 'en']) : super(locale);

  @override
  String get settings => 'Settings';

  @override
  String get cancel => 'Cancel';

  @override
  String get save => 'Save';

  @override
  String get remove => 'Remove';

  @override
  String get accounts => 'Mail accounts';

  @override
  String get addAccount => 'Add account';

  @override
  String get editAccount => 'Edit account';

  @override
  String get noAccountsTitle => 'Add your first mail account';

  @override
  String get noAccountsBody =>
      'Use the mail you already have: Gmail, Outlook, iCloud or any other provider. Your password stays on this phone.';

  @override
  String get passwordNeeded => 'Password needed on this phone';

  @override
  String get protocolImap => 'IMAP';

  @override
  String get protocolJmap => 'JMAP';

  @override
  String get protocolZtMailbox => 'ZT Mail mailbox';

  @override
  String get yourName => 'Your name';

  @override
  String get yourNameHint => 'Shown to people you write to';

  @override
  String get email => 'Email address';

  @override
  String get password => 'Password';

  @override
  String get passwordKeep => 'Leave empty to keep the saved password';

  @override
  String appPasswordHint(String provider) {
    return '$provider needs an app password, not your normal one. Create it in your $provider account\'s security settings.';
  }

  @override
  String get serverSettings => 'Server settings';

  @override
  String get incomingServer => 'Incoming server (IMAP)';

  @override
  String get outgoingServer => 'Outgoing server (SMTP)';

  @override
  String get port => 'Port';

  @override
  String get username => 'Sign-in name';

  @override
  String get usernameHint => 'Only if it differs from your email address';

  @override
  String get invalidEmail => 'Enter a valid email address';

  @override
  String get invalidHost => 'Enter a server name, like imap.example.com';

  @override
  String get invalidPort => 'Enter a port from 1 to 65535';

  @override
  String get passwordRequired => 'Enter the password';

  @override
  String get accountExists => 'This account is already added';

  @override
  String get accountSaved => 'Account saved';

  @override
  String get removeAccountTitle => 'Remove this account?';

  @override
  String removeAccountBody(String email) {
    return '$email is removed from ZT Mail on all your devices. Your mail stays with your provider.';
  }

  @override
  String get accountRemoved => 'Account removed';

  @override
  String get saveFailed => 'Could not save. Try again.';

  @override
  String get inbox => 'Inbox';

  @override
  String get drafts => 'Drafts';

  @override
  String get sent => 'Sent';

  @override
  String get archive => 'Archive';

  @override
  String get allMail => 'All mail';

  @override
  String get junk => 'Spam';

  @override
  String get trash => 'Trash';

  @override
  String get folders => 'Folders';

  @override
  String get noMessages => 'No messages here';

  @override
  String get loadingMail => 'Getting your mail…';

  @override
  String get failureOffline =>
      'No connection. Showing the mail saved on this phone.';

  @override
  String get failureSignIn => 'The server refused the password. Tap to fix it.';

  @override
  String get failureCertificate =>
      'The server\'s security certificate can\'t be trusted, so ZT Mail didn\'t connect.';

  @override
  String get failureServer =>
      'The mail server had a problem. Pull down to try again.';

  @override
  String get loadOlder => 'Load older messages';

  @override
  String get archiveAction => 'Archive';

  @override
  String get deleteAction => 'Delete';

  @override
  String get deleteForever => 'Delete forever';

  @override
  String get markUnread => 'Mark as unread';

  @override
  String get markRead => 'Mark as read';

  @override
  String get star => 'Star';

  @override
  String get unstar => 'Remove star';

  @override
  String get archived => 'Archived';

  @override
  String get movedToTrash => 'Moved to Trash';

  @override
  String get deletedForever => 'Deleted';

  @override
  String get noSubject => '(no subject)';

  @override
  String get unknownSender => '(unknown sender)';

  @override
  String get toLabel => 'To';

  @override
  String get ccLabel => 'Cc';

  @override
  String attachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count attachments',
      one: '1 attachment',
    );
    return '$_temp0';
  }

  @override
  String get plainTextNote =>
      'Shown as plain text. Nothing is loaded from the sender\'s servers.';

  @override
  String get bodyFailed =>
      'Couldn\'t open this message. Check the connection and try again.';

  @override
  String get tryAgain => 'Try again';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get newMessage => 'New message';

  @override
  String get replyAction => 'Reply';

  @override
  String get replyAllAction => 'Reply all';

  @override
  String get forwardAction => 'Forward';

  @override
  String get fromLabel => 'From';

  @override
  String get bccLabel => 'Bcc';

  @override
  String get showCcBcc => 'Add Cc and Bcc';

  @override
  String get subjectLabel => 'Subject';

  @override
  String get bodyHint => 'Write your message';

  @override
  String get sendAction => 'Send';

  @override
  String get attachAction => 'Attach files';

  @override
  String removeAttachment(String name) {
    return 'Remove $name';
  }

  @override
  String get messageSent => 'Sent';

  @override
  String get noRecipients => 'Add at least one recipient.';

  @override
  String badAddresses(String list) {
    return 'Check these addresses: $list';
  }

  @override
  String get noSubjectTitle => 'Send without a subject?';

  @override
  String get noSubjectBody => 'The message has no subject line.';

  @override
  String get discardTitle => 'Discard this message?';

  @override
  String get discardBody => 'What you wrote here will be lost.';

  @override
  String get discardAction => 'Discard';

  @override
  String get keepWriting => 'Keep writing';

  @override
  String get sendFailedOffline =>
      'Not sent: no connection. Your message is still here, try again.';

  @override
  String get sendFailedSignIn =>
      'Not sent: the server refused the password. Check the account in Mail accounts.';

  @override
  String get sendFailedCertificate =>
      'Not sent: the server\'s security certificate can\'t be trusted.';

  @override
  String sendFailedServer(String detail) {
    return 'Not sent: the server refused the message. $detail';
  }

  @override
  String get attachmentsTooBig =>
      'Attachments can be 18 MB together at most. Most mail servers refuse more.';

  @override
  String filesTooBig(String names) {
    return 'Too big to attach: $names';
  }

  @override
  String get attachFailed => 'Couldn\'t read that file.';

  @override
  String quoteHeader(String date, String sender) {
    return 'On $date, $sender wrote:';
  }

  @override
  String get forwardedMessage => 'Forwarded message';

  @override
  String get sending => 'Sending…';

  @override
  String get dateLabel => 'Date';

  @override
  String get importMail => 'Import mail';

  @override
  String get importInto => 'Into';

  @override
  String get importFromAccount => 'From another account';

  @override
  String get importNeedTwo =>
      'Add the account you\'re moving from in Mail accounts, then copy its mail here.';

  @override
  String get importFoldersHint =>
      'All mail is copied last, into Archive, and only with what no other folder has (in Gmail, your archived mail). Spam and Trash are left out unless you tick them.';

  @override
  String get importStart => 'Start import';

  @override
  String get importNoFolders => 'Pick at least one folder.';

  @override
  String get importOutlook =>
      'Outlook.com and Hotmail need Microsoft sign-in, which isn\'t ready yet.';

  @override
  String get importFromFile => 'From a file';

  @override
  String importFileHint(String folder) {
    return 'Google Takeout gives your Gmail as an .mbox file: its labels become folders, and read and starred marks are kept. Other .mbox and .eml files go to a folder called $folder.';
  }

  @override
  String get importedFolder => 'Imported';

  @override
  String get importChooseFiles => 'Choose .mbox or .eml files';

  @override
  String get importKeepOpen =>
      'Keep ZT Mail open while it copies. If it stops, start the same import again: it carries on where it stopped and never copies a message twice.';

  @override
  String get importPreparing => 'Getting ready…';

  @override
  String get importRunning => 'Importing…';

  @override
  String get importPaused => 'Paused. Start the same import again to carry on.';

  @override
  String get importDone => 'Import finished';

  @override
  String get importFailed => 'Import stopped';

  @override
  String get importFailOffline =>
      'No connection. Start the same import again to carry on.';

  @override
  String get importFailSignIn =>
      'A server refused the password. Check Mail accounts, then start it again.';

  @override
  String get importFailCertificate =>
      'A server\'s security certificate can\'t be trusted.';

  @override
  String importFailServer(String detail) {
    return 'The server had a problem. $detail';
  }

  @override
  String importCounts(String copied, String skipped, String failed) {
    return '$copied copied · $skipped already there or left out · $failed refused by the server';
  }

  @override
  String get importPause => 'Pause';

  @override
  String get importClose => 'Close';

  @override
  String get notifySetting => 'New mail notifications';

  @override
  String get notifySettingHint =>
      'This phone checks each inbox about every 15 minutes. Your passwords and mail never leave it.';

  @override
  String get notifyDetails => 'Show sender and subject';

  @override
  String get notifyDetailsHint =>
      'Off: notifications only say how many new messages there are.';

  @override
  String get notifyRefused =>
      'Notifications are off for ZT Mail. Turn them on in the phone\'s settings.';

  @override
  String get notifyChannel => 'New mail';

  @override
  String get notifyTitle => 'New mail';

  @override
  String notifyCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count new messages',
      one: '1 new message',
    );
    return '$_temp0';
  }

  @override
  String get draftSaved => 'Saved to Drafts';

  @override
  String get draftNotSaved => 'Draft not saved';

  @override
  String get saveAttachment => 'Save to phone';

  @override
  String get attachmentSaved => 'Saved';

  @override
  String get attachmentNoApp =>
      'No app on this phone opens this kind of file. Save it instead.';

  @override
  String get attachmentOpenFailed => 'Couldn\'t open this file.';

  @override
  String get attachmentDownloadFailed =>
      'Couldn\'t download this file. Check the connection and try again.';

  @override
  String get search => 'Search';

  @override
  String get searchHint => 'Search mail';

  @override
  String get searchNoResults => 'No messages found';

  @override
  String get searchSavedOnly =>
      'Showing only mail saved on this phone. The server couldn\'t be reached.';

  @override
  String get searchSearching => 'Searching the server…';

  @override
  String get allInboxes => 'All inboxes';

  @override
  String get moveToFolder => 'Move to folder';

  @override
  String movedTo(String folder) {
    return 'Moved to $folder';
  }

  @override
  String get openMessage => 'Open message';

  @override
  String get conversationsSetting => 'Group by conversation';

  @override
  String get conversationsSettingHint =>
      'Replies share one row with the message they answer.';

  @override
  String get undoAction => 'Undo';

  @override
  String get sendLater => 'Send later';

  @override
  String sendLaterQueued(String time) {
    return 'Will be sent $time';
  }

  @override
  String get sendLaterTomorrowMorning => 'Tomorrow morning';

  @override
  String get sendLaterTomorrowAfternoon => 'Tomorrow afternoon';

  @override
  String get sendLaterNextWeek => 'Next week';

  @override
  String get sendLaterPick => 'Pick a date and time';

  @override
  String get sendLaterPast => 'That time has passed. Pick a later one.';

  @override
  String get outbox => 'Outbox';

  @override
  String get outboxEmpty => 'Nothing is waiting to go.';

  @override
  String outboxSendsAt(String time) {
    return 'Sends $time';
  }

  @override
  String outboxRetry(String reason, String time) {
    return 'Not sent: $reason. Tries again $time.';
  }

  @override
  String outboxHeld(String reason) {
    return 'Not sent: $reason. Fix it, then tap Send now.';
  }

  @override
  String outboxFailedSnack(String reason) {
    return 'Not sent: $reason. It waits in the Outbox.';
  }

  @override
  String get outboxReasonOffline => 'no connection';

  @override
  String get outboxReasonSignIn => 'the server refused the password';

  @override
  String get outboxReasonCertificate =>
      'the server\'s certificate can\'t be trusted';

  @override
  String get outboxReasonServer => 'the server refused it';

  @override
  String get outboxSendNow => 'Send now';

  @override
  String get outboxEdit => 'Edit';

  @override
  String get outboxDeleteTitle => 'Delete this message?';

  @override
  String get outboxDeleteBody => 'It won\'t be sent.';

  @override
  String get outboxDeleted => 'Deleted. It won\'t be sent.';

  @override
  String get outboxNotifyTitle => 'A message wasn\'t sent';

  @override
  String get outboxNotifyChannel => 'Messages not sent';

  @override
  String get undoSetting => 'Undo send';

  @override
  String get undoSettingHint =>
      'How long you can take a message back after Send';

  @override
  String get undoOff => 'Off';

  @override
  String undoSeconds(int n) {
    return '$n seconds';
  }

  @override
  String get showFormatted => 'Show formatted';

  @override
  String get showPlainText => 'Show as plain text';

  @override
  String get imagesBlocked =>
      'Pictures from the internet are hidden, so the sender can\'t tell that you opened this.';

  @override
  String get showImages => 'Show pictures';

  @override
  String alwaysShowImages(String sender) {
    return 'Always from $sender';
  }

  @override
  String trackersRemoved(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n trackers removed',
      one: '1 tracker removed',
    );
    return '$_temp0';
  }

  @override
  String get openLinkTitle => 'Open this link?';

  @override
  String get openLinkAction => 'Open';

  @override
  String get copyLink => 'Copy';

  @override
  String get linkCopied => 'Link copied';

  @override
  String get linkOpenFailed => 'No app on this phone opens this link.';

  @override
  String get formattedSetting => 'Show mail formatted';

  @override
  String get formattedSettingHint =>
      'Pictures from the internet stay hidden until you allow them. Off: plain text.';

  @override
  String get reportSpam => 'Report spam';

  @override
  String get notSpam => 'Not spam';

  @override
  String get reportSpamTitle => 'Report as spam?';

  @override
  String get reportSpamBody =>
      'It moves to Spam, and this phone learns what your spam looks like. Nothing is sent anywhere.';

  @override
  String blockSenderCheck(String sender) {
    return 'Also block $sender';
  }

  @override
  String get reportedSpam => 'Moved to Spam';

  @override
  String get reportedSpamNoJunk =>
      'Reported. This account has no Spam folder, so it stays here.';

  @override
  String get markedNotSpam => 'Moved to Inbox';

  @override
  String get blockSender => 'Block sender';

  @override
  String blockedSender(String sender) {
    return '$sender is blocked. New mail from them goes to Spam.';
  }

  @override
  String get blockedSenders => 'Blocked senders';

  @override
  String get blockedSendersHint => 'New mail from them goes straight to Spam';

  @override
  String get blockedNone => 'No one is blocked.';

  @override
  String get unblock => 'Unblock';

  @override
  String senderVerified(String domain) {
    return 'Sender confirmed by $domain';
  }

  @override
  String get warnTitle => 'Be careful with this message';

  @override
  String warnAuthFailed(String domain) {
    return '$domain says this message did not come from it.';
  }

  @override
  String get warnNameAddress =>
      'The sender\'s name shows another address than the one it really came from.';

  @override
  String warnLookAlike(String domain, String real) {
    return '$domain looks like $real but is not.';
  }

  @override
  String warnReplyTo(String domain) {
    return 'A reply would go to $domain, not to the sender.';
  }

  @override
  String get pgpLockedTitle => 'Encrypted mail';

  @override
  String get pgpLockedBody =>
      'It was encrypted to a key this phone doesn\'t have, so it can\'t be opened here.';

  @override
  String get pgpEncrypted => 'Encrypted end to end';

  @override
  String get pgpSigned => 'signed by the sender';

  @override
  String get pgpSignedUnknown =>
      'signed with a key this phone doesn\'t know yet';

  @override
  String get pgpSignedBad =>
      'the signature doesn\'t match: it may have been changed on the way';

  @override
  String get encryptOn => 'Encrypted end to end';

  @override
  String get encryptOff => 'Not encrypted';

  @override
  String get encryptNeedsKeys =>
      'Can be encrypted only when every recipient has a key';

  @override
  String get encryptionKeys => 'Encryption keys';

  @override
  String get encryptionKeysHint => 'Your keys, and keys of people you write to';

  @override
  String get encryptionIntro =>
      'Mail between people who have keys is encrypted on this phone and opened only on theirs. Your key is offered in every mail you send, and keys are looked up in the recipient\'s domain.';

  @override
  String get yourKeys => 'Your keys';

  @override
  String get othersKeys => 'Other people\'s keys';

  @override
  String get noOthersKeys =>
      'None yet. Keys come with mail from apps that offer them.';

  @override
  String get noKeyYet => 'No key yet. One is made with your first mail.';

  @override
  String get makeKey => 'Make key';

  @override
  String get copyPublicKey => 'Copy public key';

  @override
  String get publicKeyCopied => 'Public key copied';

  @override
  String get addAction => 'Add';

  @override
  String get addPublicKey => 'Add a public key';

  @override
  String get addPublicKeyHint =>
      'Paste a key that starts with -----BEGIN PGP PUBLIC KEY BLOCK-----';

  @override
  String get publicKeyInvalid =>
      'That is not a public key with an email address';

  @override
  String publicKeyAdded(String email) {
    return 'Key of $email added';
  }

  @override
  String get keyFromMail => 'From their mail';

  @override
  String get keyFromDirectory => 'From their domain\'s key directory';

  @override
  String get keyAddedByYou => 'Added by you';

  @override
  String get forgetKey => 'Forget key';

  @override
  String get mailingList => 'From a mailing list';

  @override
  String get unsubscribeAction => 'Unsubscribe';

  @override
  String unsubscribeTitle(String sender) {
    return 'Unsubscribe from $sender?';
  }

  @override
  String get unsubscribeBody =>
      'The list is asked to stop sending you mail. It may take a few days.';

  @override
  String get unsubscribed => 'Unsubscribed';

  @override
  String get unsubscribeSent => 'Unsubscribe request sent';

  @override
  String get exportFolder => 'Export folder (.mbox)';

  @override
  String exportingFolder(String folder) {
    return 'Exporting $folder';
  }

  @override
  String exportProgress(int done, int total) {
    return '$done of $total messages';
  }

  @override
  String exportDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count messages exported',
      one: '1 message exported',
    );
    return '$_temp0';
  }

  @override
  String get exportNotSaved => 'Not saved';

  @override
  String get exportFailed =>
      'Couldn\'t export. Check your connection and try again.';

  @override
  String get saveAsEml => 'Save as file (.eml)';

  @override
  String get insertTemplate => 'Insert template';

  @override
  String get saveAsTemplate => 'Save as template';

  @override
  String get templateName => 'Template name';

  @override
  String templateSaved(String name) {
    return 'Template \"$name\" saved';
  }

  @override
  String get noTemplates =>
      'No templates yet. Write a message and choose Save as template.';

  @override
  String get templates => 'Templates';

  @override
  String get templatesHint => 'Messages you send often';

  @override
  String get deleteTemplate => 'Delete template';

  @override
  String get snooze => 'Snooze';

  @override
  String get snoozeUntil => 'Snooze until';

  @override
  String get snoozeLaterToday => 'Later today';

  @override
  String get snoozeThisEvening => 'This evening';

  @override
  String snoozedUntil(String when) {
    return 'Snoozed until $when';
  }

  @override
  String get snoozeFailed =>
      'Couldn\'t snooze. Check your connection and try again.';

  @override
  String get unsnooze => 'Unsnooze';

  @override
  String get unsnoozed => 'Back where it was';

  @override
  String snoozedNote(String when) {
    return 'Until $when';
  }

  @override
  String get backFromSnooze => 'Back from snooze';

  @override
  String get rules => 'Rules';

  @override
  String get rulesHint => 'Sort new mail on this phone';

  @override
  String get rulesExplained =>
      'Rules run on your phones when new mail reaches the inbox. They are kept in your encrypted vault, so each of your phones applies the same ones.';

  @override
  String get noRules =>
      'No rules yet. A rule can mark new mail read, star it or move it, by sender, recipient or subject.';

  @override
  String get newRule => 'New rule';

  @override
  String get editRule => 'Edit rule';

  @override
  String get deleteRule => 'Delete rule';

  @override
  String get makeRule => 'Make a rule';

  @override
  String get ruleName => 'Name (optional)';

  @override
  String get ruleAccount => 'Account';

  @override
  String get allAccounts => 'All accounts';

  @override
  String get ruleWhen => 'When new mail has';

  @override
  String get ruleFrom => 'Sender contains';

  @override
  String get ruleTo => 'Recipient contains';

  @override
  String get ruleSubject => 'Subject contains';

  @override
  String get ruleThen => 'Then';

  @override
  String get ruleMarkRead => 'Mark as read';

  @override
  String get ruleStar => 'Star';

  @override
  String get ruleMove => 'Move to';

  @override
  String get ruleDontMove => 'Leave in the inbox';

  @override
  String get ruleOtherFolder => 'Another folder…';

  @override
  String get ruleFolderNeedsAccount =>
      'To move to a folder of your own, pick one account first.';

  @override
  String get ruleNeedsCondition => 'Fill in a sender, recipient or subject';

  @override
  String get ruleNeedsAction => 'Choose what the rule does';

  @override
  String get saveRule => 'Save rule';

  @override
  String ruleFromIs(String text) {
    return 'From: $text';
  }

  @override
  String ruleToIs(String text) {
    return 'To: $text';
  }

  @override
  String ruleSubjectIs(String text) {
    return 'Subject: $text';
  }

  @override
  String ruleMoveTo(String folder) {
    return 'To $folder';
  }

  @override
  String get invite => 'Invitation';

  @override
  String get inviteAllDay => 'All day';

  @override
  String get inviteCanceled => 'This event was canceled';

  @override
  String inviteOrganizer(String name) {
    return 'Organizer: $name';
  }

  @override
  String inviteGuests(int count) {
    return '$count guests';
  }

  @override
  String get inviteGoing => 'Going?';

  @override
  String get inviteYes => 'Yes';

  @override
  String get inviteMaybe => 'Maybe';

  @override
  String get inviteNo => 'No';

  @override
  String inviteYouAnswered(String answer) {
    return 'You answered: $answer';
  }

  @override
  String get inviteAdd => 'Add to calendar';

  @override
  String get inviteOpenCalendar => 'Open in calendar';

  @override
  String get inviteAnswerSent => 'Answer sent';

  @override
  String get inviteNoOrganizer => 'This invite doesn\'t say whom to answer';

  @override
  String get inviteNoCalendar => 'Install ZT Calendar to add it';

  @override
  String inviteAcceptedSubject(String title) {
    return 'Accepted: $title';
  }

  @override
  String inviteMaybeSubject(String title) {
    return 'Tentative: $title';
  }

  @override
  String inviteDeclinedSubject(String title) {
    return 'Declined: $title';
  }

  @override
  String inviteAcceptedText(String name) {
    return '$name accepted this invitation.';
  }

  @override
  String inviteMaybeText(String name) {
    return '$name might attend.';
  }

  @override
  String inviteDeclinedText(String name) {
    return '$name declined this invitation.';
  }

  @override
  String get turnIntoTask => 'Turn into task';

  @override
  String get noTasksApp => 'Install ZT Tasks to make tasks from mail';

  @override
  String get contactsLookupSetting => 'Addresses from ZT Contacts';

  @override
  String get contactsLookupHint =>
      'Suggest people from ZT Contacts while you type a recipient. ZT Contacts must copy them to the phone (its Phone contacts setting).';

  @override
  String get contactsLookupDenied =>
      'Mail can\'t read the phone\'s contacts. Allow it in Android settings.';

  @override
  String get widgetDetails => 'Show details on the home screen';

  @override
  String get widgetDetailsHint =>
      'Off: the widget shows only how many unread messages there are. On: senders and subjects are stored unencrypted on this phone for the home screen.';
}
