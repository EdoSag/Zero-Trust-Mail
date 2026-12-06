// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_l10n.dart';

// ignore_for_file: type=lint

/// The translations for Hebrew (`he`).
class AppL10nHe extends AppL10n {
  AppL10nHe([String locale = 'he']) : super(locale);

  @override
  String get settings => 'הגדרות';

  @override
  String get cancel => 'ביטול';

  @override
  String get save => 'שמירה';

  @override
  String get remove => 'הסרה';

  @override
  String get accounts => 'חשבונות דואר';

  @override
  String get addAccount => 'הוספת חשבון';

  @override
  String get editAccount => 'עריכת חשבון';

  @override
  String get noAccountsTitle => 'הוסיפו את חשבון הדואר הראשון';

  @override
  String get noAccountsBody =>
      'אפשר להשתמש בדואר שכבר יש לכם: Gmail, Outlook, iCloud או כל ספק אחר. הסיסמה נשארת בטלפון הזה.';

  @override
  String get passwordNeeded => 'נדרשת סיסמה בטלפון הזה';

  @override
  String get protocolImap => 'IMAP';

  @override
  String get protocolJmap => 'JMAP';

  @override
  String get protocolZtMailbox => 'תיבת ZT Mail';

  @override
  String get yourName => 'השם שלכם';

  @override
  String get yourNameHint => 'מוצג לאנשים שאתם כותבים להם';

  @override
  String get email => 'כתובת אימייל';

  @override
  String get password => 'סיסמה';

  @override
  String get passwordKeep => 'השאירו ריק כדי לשמור על הסיסמה הקיימת';

  @override
  String appPasswordHint(String provider) {
    return '$provider דורש סיסמת אפליקציה ולא את הסיסמה הרגילה. יוצרים אותה בהגדרות האבטחה של חשבון $provider.';
  }

  @override
  String get serverSettings => 'הגדרות שרת';

  @override
  String get incomingServer => 'שרת דואר נכנס (IMAP)';

  @override
  String get outgoingServer => 'שרת דואר יוצא (SMTP)';

  @override
  String get port => 'פורט';

  @override
  String get username => 'שם כניסה';

  @override
  String get usernameHint => 'רק אם הוא שונה מכתובת האימייל';

  @override
  String get invalidEmail => 'הזינו כתובת אימייל תקינה';

  @override
  String get invalidHost => 'הזינו שם שרת, למשל imap.example.com';

  @override
  String get invalidPort => 'הזינו פורט בין 1 ל-65535';

  @override
  String get passwordRequired => 'הזינו את הסיסמה';

  @override
  String get accountExists => 'החשבון הזה כבר נוסף';

  @override
  String get accountSaved => 'החשבון נשמר';

  @override
  String get removeAccountTitle => 'להסיר את החשבון?';

  @override
  String removeAccountBody(String email) {
    return '$email יוסר מ-ZT Mail בכל המכשירים שלכם. הדואר נשאר אצל הספק.';
  }

  @override
  String get accountRemoved => 'החשבון הוסר';

  @override
  String get saveFailed => 'השמירה נכשלה. נסו שוב.';

  @override
  String get inbox => 'דואר נכנס';

  @override
  String get drafts => 'טיוטות';

  @override
  String get sent => 'נשלח';

  @override
  String get archive => 'ארכיון';

  @override
  String get allMail => 'כל הדואר';

  @override
  String get junk => 'ספאם';

  @override
  String get trash => 'אשפה';

  @override
  String get folders => 'תיקיות';

  @override
  String get noMessages => 'אין כאן הודעות';

  @override
  String get loadingMail => 'מביאים את הדואר שלכם…';

  @override
  String get failureOffline => 'אין חיבור. מוצג הדואר השמור בטלפון הזה.';

  @override
  String get failureSignIn => 'השרת דחה את הסיסמה. הקישו כדי לתקן.';

  @override
  String get failureCertificate =>
      'אי אפשר לסמוך על תעודת האבטחה של השרת, ולכן ZT Mail לא התחבר.';

  @override
  String get failureServer => 'הייתה בעיה בשרת הדואר. משכו למטה כדי לנסות שוב.';

  @override
  String get loadOlder => 'טעינת הודעות ישנות יותר';

  @override
  String get archiveAction => 'העברה לארכיון';

  @override
  String get deleteAction => 'מחיקה';

  @override
  String get deleteForever => 'מחיקה לצמיתות';

  @override
  String get markUnread => 'סימון כלא נקרא';

  @override
  String get markRead => 'סימון כנקרא';

  @override
  String get star => 'סימון בכוכב';

  @override
  String get unstar => 'הסרת כוכב';

  @override
  String get archived => 'הועבר לארכיון';

  @override
  String get movedToTrash => 'הועבר לאשפה';

  @override
  String get deletedForever => 'נמחק';

  @override
  String get noSubject => '(ללא נושא)';

  @override
  String get unknownSender => '(שולח לא ידוע)';

  @override
  String get toLabel => 'אל';

  @override
  String get ccLabel => 'עותק';

  @override
  String attachments(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count קבצים מצורפים',
      one: 'קובץ מצורף אחד',
    );
    return '$_temp0';
  }

  @override
  String get plainTextNote =>
      'מוצג כטקסט פשוט. שום דבר לא נטען מהשרתים של השולח.';

  @override
  String get bodyFailed =>
      'לא הצלחנו לפתוח את ההודעה. בדקו את החיבור ונסו שוב.';

  @override
  String get tryAgain => 'ניסיון נוסף';

  @override
  String get yesterday => 'אתמול';

  @override
  String get newMessage => 'הודעה חדשה';

  @override
  String get replyAction => 'השב';

  @override
  String get replyAllAction => 'השב לכולם';

  @override
  String get forwardAction => 'העבר';

  @override
  String get fromLabel => 'מאת';

  @override
  String get bccLabel => 'עותק מוסתר';

  @override
  String get showCcBcc => 'הוספת עותק ועותק מוסתר';

  @override
  String get subjectLabel => 'נושא';

  @override
  String get bodyHint => 'כתבו את ההודעה';

  @override
  String get sendAction => 'שליחה';

  @override
  String get attachAction => 'צירוף קבצים';

  @override
  String removeAttachment(String name) {
    return 'הסרת $name';
  }

  @override
  String get messageSent => 'נשלח';

  @override
  String get noRecipients => 'צריך להוסיף לפחות נמען אחד.';

  @override
  String badAddresses(String list) {
    return 'כדאי לבדוק את הכתובות האלה: $list';
  }

  @override
  String get noSubjectTitle => 'לשלוח בלי נושא?';

  @override
  String get noSubjectBody => 'אין להודעה שורת נושא.';

  @override
  String get discardTitle => 'למחוק את ההודעה?';

  @override
  String get discardBody => 'מה שכתבתם כאן יימחק.';

  @override
  String get discardAction => 'מחיקה';

  @override
  String get keepWriting => 'להמשיך לכתוב';

  @override
  String get sendFailedOffline =>
      'לא נשלח: אין חיבור. ההודעה נשארה כאן, אפשר לנסות שוב.';

  @override
  String get sendFailedSignIn =>
      'לא נשלח: השרת דחה את הסיסמה. כדאי לבדוק את החשבון בחשבונות הדואר.';

  @override
  String get sendFailedCertificate =>
      'לא נשלח: אי אפשר לסמוך על אישור האבטחה של השרת.';

  @override
  String sendFailedServer(String detail) {
    return 'לא נשלח: השרת דחה את ההודעה. $detail';
  }

  @override
  String get attachmentsTooBig =>
      'אפשר לצרף עד 18MB ביחד. רוב שרתי הדואר דוחים יותר מזה.';

  @override
  String filesTooBig(String names) {
    return 'גדול מדי לצירוף: $names';
  }

  @override
  String get attachFailed => 'לא הצלחנו לקרוא את הקובץ.';

  @override
  String quoteHeader(String date, String sender) {
    return 'ב-$date, $sender כתב/ה:';
  }

  @override
  String get forwardedMessage => 'הודעה שהועברה';

  @override
  String get sending => 'שולח…';

  @override
  String get dateLabel => 'תאריך';

  @override
  String get importMail => 'ייבוא דואר';

  @override
  String get importInto => 'אל';

  @override
  String get importFromAccount => 'מחשבון אחר';

  @override
  String get importNeedTwo =>
      'צריך להוסיף בחשבונות הדואר את החשבון שעוברים ממנו, ואז להעתיק את הדואר שלו לכאן.';

  @override
  String get importFoldersHint =>
      '\"כל הדואר\" מועתק אחרון, לארכיון, ורק עם מה שאין בשום תיקייה אחרת (ב-Gmail, הדואר שהעברתם לארכיון). ספאם ואשפה לא מועתקים אלא אם מסמנים אותם.';

  @override
  String get importStart => 'התחלת ייבוא';

  @override
  String get importNoFolders => 'צריך לבחור לפחות תיקייה אחת.';

  @override
  String get importOutlook =>
      'חשבונות Outlook.com ו-Hotmail צריכים כניסה של Microsoft, שעוד לא מוכנה.';

  @override
  String get importFromFile => 'מקובץ';

  @override
  String importFileHint(String folder) {
    return 'Google Takeout נותן את ה-Gmail כקובץ ‎.mbox: התוויות הופכות לתיקיות, וסימוני נקרא וכוכב נשמרים. קבצי ‎.mbox ו-‎.eml אחרים נכנסים לתיקייה בשם $folder.';
  }

  @override
  String get importedFolder => 'מיובא';

  @override
  String get importChooseFiles => 'בחירת קבצי ‎.mbox או ‎.eml';

  @override
  String get importKeepOpen =>
      'צריך להשאיר את ZT Mail פתוחה בזמן ההעתקה. אם היא נעצרת, מתחילים שוב את אותו ייבוא: הוא ממשיך מאיפה שנעצר ואף פעם לא מעתיק הודעה פעמיים.';

  @override
  String get importPreparing => 'מתכוננים…';

  @override
  String get importRunning => 'מייבאים…';

  @override
  String get importPaused => 'מושהה. כדי להמשיך מתחילים שוב את אותו ייבוא.';

  @override
  String get importDone => 'הייבוא הסתיים';

  @override
  String get importFailed => 'הייבוא נעצר';

  @override
  String get importFailOffline =>
      'אין חיבור. כדי להמשיך מתחילים שוב את אותו ייבוא.';

  @override
  String get importFailSignIn =>
      'שרת דחה את הסיסמה. כדאי לבדוק את חשבונות הדואר ולהתחיל שוב.';

  @override
  String get importFailCertificate => 'אי אפשר לסמוך על אישור האבטחה של שרת.';

  @override
  String importFailServer(String detail) {
    return 'לשרת הייתה בעיה. $detail';
  }

  @override
  String importCounts(String copied, String skipped, String failed) {
    return '$copied הועתקו · $skipped כבר היו או לא הועתקו · $failed נדחו על ידי השרת';
  }

  @override
  String get importPause => 'השהיה';

  @override
  String get importClose => 'סגירה';

  @override
  String get notifySetting => 'התראות על דואר חדש';

  @override
  String get notifySettingHint =>
      'הטלפון בודק כל תיבת דואר נכנס בערך כל 15 דקות. הסיסמאות והדואר לא יוצאים ממנו.';

  @override
  String get notifyDetails => 'הצגת שולח ונושא';

  @override
  String get notifyDetailsHint => 'כבוי: ההתראה אומרת רק כמה הודעות חדשות יש.';

  @override
  String get notifyRefused =>
      'ההתראות של ZT Mail כבויות. אפשר להפעיל אותן בהגדרות הטלפון.';

  @override
  String get notifyChannel => 'דואר חדש';

  @override
  String get notifyTitle => 'דואר חדש';

  @override
  String notifyCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count הודעות חדשות',
      one: 'הודעה חדשה אחת',
    );
    return '$_temp0';
  }

  @override
  String get draftSaved => 'נשמר בטיוטות';

  @override
  String get draftNotSaved => 'הטיוטה לא נשמרה';

  @override
  String get saveAttachment => 'שמירה בטלפון';

  @override
  String get attachmentSaved => 'נשמר';

  @override
  String get attachmentNoApp =>
      'אין בטלפון אפליקציה שפותחת קובץ מהסוג הזה. אפשר לשמור אותו במקום.';

  @override
  String get attachmentOpenFailed => 'לא ניתן לפתוח את הקובץ.';

  @override
  String get attachmentDownloadFailed =>
      'לא ניתן להוריד את הקובץ. כדאי לבדוק את החיבור ולנסות שוב.';

  @override
  String get search => 'חיפוש';

  @override
  String get searchHint => 'חיפוש בדואר';

  @override
  String get searchNoResults => 'לא נמצאו הודעות';

  @override
  String get searchSavedOnly =>
      'מוצג רק דואר שנשמר בטלפון הזה. לא ניתן היה להתחבר לשרת.';

  @override
  String get searchSearching => 'מחפש בשרת…';

  @override
  String get allInboxes => 'כל תיבות הדואר הנכנס';

  @override
  String get moveToFolder => 'העברה לתיקייה';

  @override
  String movedTo(String folder) {
    return 'הועבר אל $folder';
  }

  @override
  String get openMessage => 'פתיחת ההודעה';

  @override
  String get conversationsSetting => 'קיבוץ לפי שיחה';

  @override
  String get conversationsSettingHint =>
      'תשובות מוצגות בשורה אחת עם ההודעה שהן עונות לה.';

  @override
  String get undoAction => 'ביטול';

  @override
  String get sendLater => 'שליחה מאוחר יותר';

  @override
  String sendLaterQueued(String time) {
    return 'תישלח $time';
  }

  @override
  String get sendLaterTomorrowMorning => 'מחר בבוקר';

  @override
  String get sendLaterTomorrowAfternoon => 'מחר אחר הצהריים';

  @override
  String get sendLaterNextWeek => 'בשבוע הבא';

  @override
  String get sendLaterPick => 'בחירת תאריך ושעה';

  @override
  String get sendLaterPast => 'השעה הזו כבר עברה. צריך לבחור שעה מאוחרת יותר.';

  @override
  String get outbox => 'דואר יוצא';

  @override
  String get outboxEmpty => 'אין הודעות שמחכות לשליחה.';

  @override
  String outboxSendsAt(String time) {
    return 'תישלח $time';
  }

  @override
  String outboxRetry(String reason, String time) {
    return 'לא נשלחה: $reason. ניסיון נוסף $time.';
  }

  @override
  String outboxHeld(String reason) {
    return 'לא נשלחה: $reason. אחרי התיקון אפשר להקיש על שליחה עכשיו.';
  }

  @override
  String outboxFailedSnack(String reason) {
    return 'לא נשלחה: $reason. ההודעה מחכה בדואר היוצא.';
  }

  @override
  String get outboxReasonOffline => 'אין חיבור';

  @override
  String get outboxReasonSignIn => 'השרת דחה את הסיסמה';

  @override
  String get outboxReasonCertificate => 'אי אפשר לסמוך על אישור האבטחה של השרת';

  @override
  String get outboxReasonServer => 'השרת דחה אותה';

  @override
  String get outboxSendNow => 'שליחה עכשיו';

  @override
  String get outboxEdit => 'עריכה';

  @override
  String get outboxDeleteTitle => 'למחוק את ההודעה?';

  @override
  String get outboxDeleteBody => 'היא לא תישלח.';

  @override
  String get outboxDeleted => 'נמחקה. היא לא תישלח.';

  @override
  String get outboxNotifyTitle => 'הודעה לא נשלחה';

  @override
  String get outboxNotifyChannel => 'הודעות שלא נשלחו';

  @override
  String get undoSetting => 'ביטול שליחה';

  @override
  String get undoSettingHint => 'כמה זמן אפשר להחזיר הודעה אחרי השליחה';

  @override
  String get undoOff => 'כבוי';

  @override
  String undoSeconds(int n) {
    return '$n שניות';
  }

  @override
  String get showFormatted => 'הצגה מעוצבת';

  @override
  String get showPlainText => 'הצגה כטקסט פשוט';

  @override
  String get imagesBlocked =>
      'תמונות מהאינטרנט מוסתרות, כדי שהשולח לא יידע שפתחת את ההודעה.';

  @override
  String get showImages => 'הצגת תמונות';

  @override
  String alwaysShowImages(String sender) {
    return 'תמיד מ-$sender';
  }

  @override
  String trackersRemoved(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: 'הוסרו $n רכיבי מעקב',
      one: 'הוסר רכיב מעקב אחד',
    );
    return '$_temp0';
  }

  @override
  String get openLinkTitle => 'לפתוח את הקישור?';

  @override
  String get openLinkAction => 'פתיחה';

  @override
  String get copyLink => 'העתקה';

  @override
  String get linkCopied => 'הקישור הועתק';

  @override
  String get linkOpenFailed => 'אין בטלפון אפליקציה שפותחת את הקישור.';

  @override
  String get formattedSetting => 'הצגת הודעות בעיצוב המקורי';

  @override
  String get formattedSettingHint =>
      'תמונות מהאינטרנט מוסתרות עד שמאשרים אותן. כבוי: טקסט פשוט.';

  @override
  String get reportSpam => 'דיווח כספאם';

  @override
  String get notSpam => 'לא ספאם';

  @override
  String get reportSpamTitle => 'לדווח כספאם?';

  @override
  String get reportSpamBody =>
      'ההודעה תעבור לספאם, והטלפון ילמד איך נראה הספאם שלך. שום דבר לא נשלח לשום מקום.';

  @override
  String blockSenderCheck(String sender) {
    return 'לחסום גם את $sender';
  }

  @override
  String get reportedSpam => 'הועברה לספאם';

  @override
  String get reportedSpamNoJunk =>
      'דווח. לחשבון אין תיקיית ספאם, לכן ההודעה נשארת כאן.';

  @override
  String get markedNotSpam => 'הועברה לדואר הנכנס';

  @override
  String get blockSender => 'חסימת השולח';

  @override
  String blockedSender(String sender) {
    return '$sender נחסם/ה. דואר חדש ממנו/ה יעבור לספאם.';
  }

  @override
  String get blockedSenders => 'שולחים חסומים';

  @override
  String get blockedSendersHint => 'דואר חדש מהם עובר ישר לספאם';

  @override
  String get blockedNone => 'אין שולחים חסומים.';

  @override
  String get unblock => 'ביטול חסימה';

  @override
  String senderVerified(String domain) {
    return 'השולח אומת על ידי $domain';
  }

  @override
  String get warnTitle => 'כדאי להיזהר עם ההודעה הזו';

  @override
  String warnAuthFailed(String domain) {
    return '$domain מודיע שההודעה הזו לא נשלחה ממנו.';
  }

  @override
  String get warnNameAddress =>
      'השם של השולח מציג כתובת אחרת מזו שממנה ההודעה באמת הגיעה.';

  @override
  String warnLookAlike(String domain, String real) {
    return '$domain נראה כמו $real אבל הוא לא.';
  }

  @override
  String warnReplyTo(String domain) {
    return 'תשובה תישלח אל $domain ולא אל השולח.';
  }

  @override
  String get pgpLockedTitle => 'דואר מוצפן';

  @override
  String get pgpLockedBody =>
      'ההודעה הוצפנה למפתח שאין בטלפון הזה, לכן אי אפשר לפתוח אותה כאן.';

  @override
  String get pgpEncrypted => 'מוצפן מקצה לקצה';

  @override
  String get pgpSigned => 'חתום בידי השולח';

  @override
  String get pgpSignedUnknown => 'חתום במפתח שהטלפון עוד לא מכיר';

  @override
  String get pgpSignedBad => 'החתימה לא תואמת: ייתכן שההודעה שונתה בדרך';

  @override
  String get encryptOn => 'מוצפן מקצה לקצה';

  @override
  String get encryptOff => 'לא מוצפן';

  @override
  String get encryptNeedsKeys => 'אפשר להצפין רק כשלכל הנמענים יש מפתח';

  @override
  String get encryptionKeys => 'מפתחות הצפנה';

  @override
  String get encryptionKeysHint => 'המפתחות שלך, ומפתחות של מי שכותבים אליהם';

  @override
  String get encryptionIntro =>
      'דואר בין אנשים שיש להם מפתחות מוצפן בטלפון הזה ונפתח רק אצלם. המפתח שלך מצורף לכל דואר שנשלח, ומפתחות מחפשים בדומיין של הנמען.';

  @override
  String get yourKeys => 'המפתחות שלך';

  @override
  String get othersKeys => 'מפתחות של אחרים';

  @override
  String get noOthersKeys =>
      'עדיין אין. מפתחות מגיעים עם דואר מאפליקציות שמצרפות אותם.';

  @override
  String get noKeyYet => 'עדיין אין מפתח. הוא נוצר עם הדואר הראשון שלך.';

  @override
  String get makeKey => 'יצירת מפתח';

  @override
  String get copyPublicKey => 'העתקת המפתח הציבורי';

  @override
  String get publicKeyCopied => 'המפתח הציבורי הועתק';

  @override
  String get addAction => 'הוספה';

  @override
  String get addPublicKey => 'הוספת מפתח ציבורי';

  @override
  String get addPublicKeyHint =>
      'הדביקו מפתח שמתחיל ב- -----BEGIN PGP PUBLIC KEY BLOCK-----';

  @override
  String get publicKeyInvalid => 'זה לא מפתח ציבורי עם כתובת דואר';

  @override
  String publicKeyAdded(String email) {
    return 'המפתח של $email נוסף';
  }

  @override
  String get keyFromMail => 'מהדואר שלהם';

  @override
  String get keyFromDirectory => 'מספריית המפתחות של הדומיין שלהם';

  @override
  String get keyAddedByYou => 'נוסף על ידך';

  @override
  String get forgetKey => 'שכחת המפתח';

  @override
  String get mailingList => 'מרשימת תפוצה';

  @override
  String get unsubscribeAction => 'ביטול הרשמה';

  @override
  String unsubscribeTitle(String sender) {
    return 'לבטל את ההרשמה ל-$sender?';
  }

  @override
  String get unsubscribeBody =>
      'הרשימה תתבקש להפסיק לשלוח לך דואר. זה עשוי לקחת כמה ימים.';

  @override
  String get unsubscribed => 'ההרשמה בוטלה';

  @override
  String get unsubscribeSent => 'בקשת ביטול ההרשמה נשלחה';

  @override
  String get exportFolder => 'ייצוא התיקייה (‎.mbox)';

  @override
  String exportingFolder(String folder) {
    return 'מייצאים את $folder';
  }

  @override
  String exportProgress(int done, int total) {
    return '$done מתוך $total הודעות';
  }

  @override
  String exportDone(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count הודעות יוצאו',
      one: 'הודעה אחת יוצאה',
    );
    return '$_temp0';
  }

  @override
  String get exportNotSaved => 'לא נשמר';

  @override
  String get exportFailed => 'הייצוא נכשל. בדקו את החיבור ונסו שוב.';

  @override
  String get saveAsEml => 'שמירה כקובץ (‎.eml)';

  @override
  String get insertTemplate => 'הוספת תבנית';

  @override
  String get saveAsTemplate => 'שמירה כתבנית';

  @override
  String get templateName => 'שם התבנית';

  @override
  String templateSaved(String name) {
    return 'התבנית \"$name\" נשמרה';
  }

  @override
  String get noTemplates => 'עדיין אין תבניות. כתבו הודעה ובחרו שמירה כתבנית.';

  @override
  String get templates => 'תבניות';

  @override
  String get templatesHint => 'הודעות שנשלחות לעיתים קרובות';

  @override
  String get deleteTemplate => 'מחיקת התבנית';

  @override
  String get snooze => 'נודניק';

  @override
  String get snoozeUntil => 'נודניק עד';

  @override
  String get snoozeLaterToday => 'מאוחר יותר היום';

  @override
  String get snoozeThisEvening => 'הערב';

  @override
  String snoozedUntil(String when) {
    return 'ההודעה תחזור ב-$when';
  }

  @override
  String get snoozeFailed => 'לא ניתן להשהות. בדקו את החיבור ונסו שוב.';

  @override
  String get unsnooze => 'החזרה עכשיו';

  @override
  String get unsnoozed => 'ההודעה חזרה למקומה';

  @override
  String snoozedNote(String when) {
    return 'עד $when';
  }

  @override
  String get backFromSnooze => 'חזרו מנודניק';

  @override
  String get rules => 'כללים';

  @override
  String get rulesHint => 'מיון דואר חדש בטלפון';

  @override
  String get rulesExplained =>
      'הכללים פועלים בטלפונים שלכם כשדואר חדש מגיע לתיבת הדואר הנכנס. הם נשמרים בכספת המוצפנת, כך שכל הטלפונים שלכם מפעילים את אותם כללים.';

  @override
  String get noRules =>
      'עדיין אין כללים. כלל יכול לסמן דואר חדש כנקרא, לסמן בכוכב או להעביר אותו, לפי שולח, נמען או נושא.';

  @override
  String get newRule => 'כלל חדש';

  @override
  String get editRule => 'עריכת כלל';

  @override
  String get deleteRule => 'מחיקת הכלל';

  @override
  String get makeRule => 'יצירת כלל';

  @override
  String get ruleName => 'שם (לא חובה)';

  @override
  String get ruleAccount => 'חשבון';

  @override
  String get allAccounts => 'כל החשבונות';

  @override
  String get ruleWhen => 'כשבדואר חדש';

  @override
  String get ruleFrom => 'השולח מכיל';

  @override
  String get ruleTo => 'הנמען מכיל';

  @override
  String get ruleSubject => 'הנושא מכיל';

  @override
  String get ruleThen => 'אז';

  @override
  String get ruleMarkRead => 'סימון כנקרא';

  @override
  String get ruleStar => 'סימון בכוכב';

  @override
  String get ruleMove => 'העברה אל';

  @override
  String get ruleDontMove => 'השארה בדואר הנכנס';

  @override
  String get ruleOtherFolder => 'תיקייה אחרת…';

  @override
  String get ruleFolderNeedsAccount =>
      'כדי להעביר לתיקייה משלכם, בחרו קודם חשבון אחד.';

  @override
  String get ruleNeedsCondition => 'מלאו שולח, נמען או נושא';

  @override
  String get ruleNeedsAction => 'בחרו מה הכלל עושה';

  @override
  String get saveRule => 'שמירת הכלל';

  @override
  String ruleFromIs(String text) {
    return 'מאת: $text';
  }

  @override
  String ruleToIs(String text) {
    return 'אל: $text';
  }

  @override
  String ruleSubjectIs(String text) {
    return 'נושא: $text';
  }

  @override
  String ruleMoveTo(String folder) {
    return 'אל $folder';
  }

  @override
  String get invite => 'הזמנה';

  @override
  String get inviteAllDay => 'כל היום';

  @override
  String get inviteCanceled => 'האירוע בוטל';

  @override
  String inviteOrganizer(String name) {
    return 'מארגן: $name';
  }

  @override
  String inviteGuests(int count) {
    return '$count מוזמנים';
  }

  @override
  String get inviteGoing => 'מגיעים?';

  @override
  String get inviteYes => 'כן';

  @override
  String get inviteMaybe => 'אולי';

  @override
  String get inviteNo => 'לא';

  @override
  String inviteYouAnswered(String answer) {
    return 'עניתם: $answer';
  }

  @override
  String get inviteAdd => 'הוספה ליומן';

  @override
  String get inviteOpenCalendar => 'פתיחה ביומן';

  @override
  String get inviteAnswerSent => 'התשובה נשלחה';

  @override
  String get inviteNoOrganizer => 'בהזמנה לא כתוב למי לענות';

  @override
  String get inviteNoCalendar => 'התקינו את ZT Calendar כדי להוסיף אותה';

  @override
  String inviteAcceptedSubject(String title) {
    return 'אושר: $title';
  }

  @override
  String inviteMaybeSubject(String title) {
    return 'אולי: $title';
  }

  @override
  String inviteDeclinedSubject(String title) {
    return 'נדחה: $title';
  }

  @override
  String inviteAcceptedText(String name) {
    return '$name אישר/ה את ההזמנה.';
  }

  @override
  String inviteMaybeText(String name) {
    return '$name אולי יגיע/תגיע.';
  }

  @override
  String inviteDeclinedText(String name) {
    return '$name דחה/דחתה את ההזמנה.';
  }

  @override
  String get turnIntoTask => 'הפיכה למשימה';

  @override
  String get noTasksApp => 'התקינו את ZT Tasks כדי ליצור משימות מדואר';

  @override
  String get contactsLookupSetting => 'כתובות מ-ZT Contacts';

  @override
  String get contactsLookupHint =>
      'הצעת אנשים מ-ZT Contacts בזמן הקלדת נמען. ZT Contacts צריך להעתיק אותם לטלפון (ההגדרה אנשי קשר בטלפון).';

  @override
  String get contactsLookupDenied =>
      'לדואר אין הרשאה לקרוא את אנשי הקשר בטלפון. אפשרו זאת בהגדרות Android.';

  @override
  String get widgetDetails => 'הצגת פרטים במסך הבית';

  @override
  String get widgetDetailsHint =>
      'כבוי: הווידג\'ט מציג רק כמה הודעות לא נקראו. מופעל: שולחים ונושאים נשמרים בטלפון הזה ללא הצפנה בשביל מסך הבית.';
}
