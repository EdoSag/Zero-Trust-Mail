import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/accounts/accounts_store.dart';
import 'package:zerotrust_mail/accounts/credential_store.dart';
import 'package:zerotrust_mail/accounts/mail_account.dart';
import 'package:zerotrust_mail/attachments/attachment_files.dart';
import 'package:zerotrust_mail/app/mail_config.dart';
import 'package:zerotrust_mail/compose/file_pick.dart';
import 'package:zerotrust_mail/crypto/pgp.dart';
import 'package:zerotrust_mail/crypto/pgp_keys.dart';
import 'package:zerotrust_mail/import/import_files.dart';
import 'package:zerotrust_mail/l10n/l10n.dart';
import 'package:zerotrust_mail/notify/notify_host.dart';
import 'package:zerotrust_mail/notify/notify_providers.dart';
import 'package:zerotrust_mail/outbox/outbox.dart';
import 'package:zerotrust_mail/outbox/outbox_providers.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/protect/unsubscribe.dart';
import 'package:zerotrust_mail/rules/rules.dart';
import 'package:zerotrust_mail/snooze/snooze.dart';
import 'package:zerotrust_mail/suite/suite_host.dart';
import 'package:zerotrust_mail/store/item_list.dart';
import 'package:zerotrust_mail/templates/templates.dart';
import 'package:zerotrust_mail/sync/mail_service.dart';
import 'package:zerotrust_mail/ui/html_text.dart';
import 'package:zerotrust_mail/ui/html_view.dart';
import 'package:zerotrust_mail/widget/home_widget.dart';
import 'package:zerotrust_mail/widget/launch.dart';

import 'fake_mail.dart';

export 'fake_mail.dart';

/// Keeps accounts in memory, in place of the encrypted store.
class MemoryAccounts extends AccountsRepository {
  MemoryAccounts(super.ref, this.secrets, List<MailAccount> accounts) {
    for (final a in accounts) {
      _accounts[a.id] = a;
    }
  }

  final InMemoryCredentialStore secrets;
  final _accounts = <String, MailAccount>{};
  final _changes = StreamController<void>.broadcast();

  List<MailAccount> get accounts =>
      _accounts.values.toList()..sort((a, b) => a.order.compareTo(b.order));

  Stream<List<MailAccount>> watch() async* {
    yield accounts;
    yield* _changes.stream.map((_) => accounts);
  }

  @override
  Future<List<MailAccount>> all() async => accounts;

  @override
  Future<void> save(MailAccount account, {String? secret}) async {
    if (secret != null) await secrets.write(account.id, secret);
    _accounts[account.id] = account;
    _changes.add(null);
  }

  @override
  Future<void> delete(String id) async {
    _accounts.remove(id);
    await secrets.delete(id);
    _changes.add(null);
  }

  @override
  Future<bool> hasSecret(String id) async =>
      (await secrets.read(id))?.isNotEmpty ?? false;
}

late MemoryAccounts repo;

/// The mail server behind every account of the last [app].
late FakeMailServer server;

/// Records what the app hands to the phone, in place of other apps and the
/// save dialog.
class FakeAttachmentFiles implements AttachmentFiles {
  final opened = <(String, String, String)>[];
  final saved = <(String, String)>[];
  OpenOutcome outcome = OpenOutcome.opened;
  bool saveAccepted = true;

  @override
  Future<OpenOutcome> open(
    String fileName,
    String mimeType,
    Uint8List bytes,
  ) async {
    opened.add((fileName, mimeType, utf8.decode(bytes)));
    return outcome;
  }

  @override
  Future<bool> save(String fileName, String mimeType, Uint8List bytes) async {
    if (!saveAccepted) return false;
    saved.add((fileName, utf8.decode(bytes)));
    return true;
  }

  @override
  Future<void> clearOpened() async {}
}

/// What the last [app] handed to the phone.
late FakeAttachmentFiles files;

/// Records when the outbox asked Android to run it.
class FakeOutboxScheduler implements OutboxScheduler {
  final wakes = <DateTime?>[];

  @override
  Future<void> wakeAt(DateTime? at) async => wakes.add(at);
}

/// What the web view of the last [app] was given, and the links opened
/// outside the app.
final shownHtml = <String>[];
final openedLinks = <Uri>[];

/// Stands in for the web view: the page as text, its links as buttons.
Widget fakeHtmlView(String html, void Function(Uri) onLink) {
  shownHtml.add(html);
  final links = RegExp(
    r'<a\b[^>]*href="([^"]*)"[^>]*>([\s\S]*?)</a>',
  ).allMatches(html);
  return ListView(
    key: const Key('html-view'),
    children: [
      Text(htmlToText(html)),
      for (final m in links)
        TextButton(
          onPressed: () => onLink(Uri.parse(m[1]!.replaceAll('&amp;', '&'))),
          child: Text('link: ${htmlToText(m[2]!)}'),
        ),
    ],
  );
}

/// Key pairs made once per test run (making one takes a moment).
final _testKeys = <String, PgpKeyPair>{};
PgpKeyPair testKey(String email) => _testKeys[email] ??= generatePgpKey(
  email: email,
  name: '',
  passphrase: 'test-$email',
);

/// The keys of the last [app].
late MemoryPgpKeyStore pgpKeyStore;

/// Directory keys the last [app] finds, by address.
final wkdKeys = <String, Uint8List>{};

/// Templates of the last [app].
late MemoryItemList<MailTemplate> templateList;

/// Snoozes and rules of the last [app]; [notifyPrefs] is its Keystore
/// store (snooze alarms, new-mail settings).
late MemoryItemList<Snooze> snoozeList;
late MemoryItemList<MailRule> ruleList;
late PreferencesStore notifyPrefs;

/// Stands in for the other Zero-Trust apps on the phone.
class FakeSuiteHost implements SuiteHost {
  final shared = <(String, String, String)>[];
  var installed = true;
  var allowed = false;
  var grants = true;
  final contacts = <MailAddress>[];

  @override
  Future<bool> shareText(String package, String subject, String text) async {
    if (!installed) return false;
    shared.add((package, subject, text));
    return true;
  }

  @override
  Future<bool> contactsAllowed() async => allowed;

  @override
  Future<bool> askContacts() async => allowed = allowed || grants;

  @override
  Future<List<MailAddress>> findContacts(String query, {int limit = 8}) async {
    if (!allowed) return const [];
    final q = query.toLowerCase();
    return [
      for (final c in contacts)
        if (c.email.toLowerCase().contains(q) ||
            c.name.toLowerCase().contains(q))
          c,
    ].take(limit).toList();
  }
}

/// The other apps of the last [app].
late FakeSuiteHost suite;

/// Stands in for the home screen widget: what each account last showed.
class FakeWidgetHost implements WidgetHost {
  final shown = <String, ({int unread, List<WidgetRow> rows, bool more})>{};
  var cleared = 0;

  @override
  Future<void> show(
    String accountId,
    int unread,
    List<WidgetRow> rows, {
    bool more = false,
  }) async {
    shown[accountId] = (unread: unread, rows: rows, more: more);
  }

  @override
  Future<void> keepOnly(Set<String> keep) async {
    shown.removeWhere((id, _) => !keep.contains(id));
  }

  @override
  Future<void> clear() async {
    cleared++;
    shown.clear();
  }
}

/// Stands in for Android opening the app with a link or a widget tap.
class FakeLaunchHost implements LaunchHost {
  void Function(LaunchRequest request)? _onRequest;

  /// Android opens the app with [request].
  void open(LaunchRequest request) => _onRequest?.call(request);

  @override
  void listen(void Function(LaunchRequest request) onRequest) =>
      _onRequest = onRequest;
}

/// The home screen widget and launches of the last [app].
late FakeWidgetHost homeWidget;
late FakeLaunchHost launches;

/// One-click unsubscribe requests the last [app] sent; [oneClickWorks]
/// says whether the list takes them.
final oneClickPosts = <Uri>[];
var oneClickWorks = true;

/// The outbox of the last [app], and its Android runs.
late MemoryOutboxStore outboxStore;
late FakeOutboxScheduler outboxScheduler;

/// [secrets] maps account ids to the passwords this "phone" holds.
Widget app(
  Widget home, {
  List<MailAccount> accounts = const [],
  Map<String, String> secrets = const {},
  Locale locale = ZtLanguages.english,
  Key? key,
  FakeMailServer? mail,
  AttachmentPicker? picker,
  ImportFilePicker? importPicker,
  Map<String, FakeMailServer> servers = const {},
  NotifyHost? notifyHost,
  PreferencesStore? notifyStore,
}) {
  final fake = server = mail ?? FakeMailServer();
  final store = InMemoryCredentialStore()..secrets.addAll(secrets);
  final handed = files = FakeAttachmentFiles();
  final queued = outboxStore = MemoryOutboxStore();
  shownHtml.clear();
  openedLinks.clear();
  final wakes = outboxScheduler = FakeOutboxScheduler();
  // Each account already has its key, as after its first send.
  final keys = pgpKeyStore = MemoryPgpKeyStore(
    own: [for (final a in accounts) testKey(a.email.toLowerCase())],
  );
  wkdKeys.clear();
  final templates = templateList = MemoryItemList<MailTemplate>((t) => t.id);
  oneClickPosts.clear();
  oneClickWorks = true;
  final snoozes = snoozeList = MemoryItemList<Snooze>((s) => s.id);
  final rules = ruleList = MemoryItemList<MailRule>((r) => r.id);
  final apps = suite = FakeSuiteHost();
  final keystore = notifyPrefs = notifyStore ?? InMemoryPreferencesStore();
  final widgetHost = homeWidget = FakeWidgetHost();
  final launchHost = launches = FakeLaunchHost();
  return ProviderScope(
    key: key,
    overrides: [
      ztAppConfigProvider.overrideWithValue(mailAppConfig),
      ztPreferencesStoreProvider.overrideWithValue(InMemoryPreferencesStore()),
      credentialStoreProvider.overrideWithValue(store),
      mailBackendFactoryProvider.overrideWithValue(
        (account, secret) =>
            FakeBackend(servers[account.id] ?? fake, account, secret),
      ),
      attachmentFilesProvider.overrideWithValue(handed),
      outboxStoreProvider.overrideWithValue(queued),
      htmlViewBuilderProvider.overrideWithValue(fakeHtmlView),
      linkOpenerProvider.overrideWithValue((link) async {
        openedLinks.add(link);
        return true;
      }),
      outboxSchedulerProvider.overrideWithValue(wakes),
      pgpKeyStoreProvider.overrideWithValue(keys),
      offThreadProvider.overrideWithValue(<R>(task) async => task()),
      wkdLookupProvider.overrideWithValue((email) async => wkdKeys[email]),
      templateListProvider.overrideWithValue(templates),
      oneClickUnsubscribeProvider.overrideWithValue((uri) async {
        oneClickPosts.add(uri);
        return oneClickWorks;
      }),
      snoozeListProvider.overrideWithValue(snoozes),
      suiteHostProvider.overrideWithValue(apps),
      ruleListProvider.overrideWithValue(rules),
      notifyStoreProvider.overrideWithValue(keystore),
      widgetHostProvider.overrideWithValue(widgetHost),
      launchHostProvider.overrideWithValue(launchHost),
      if (notifyHost != null) notifyHostProvider.overrideWithValue(notifyHost),
      if (picker != null) attachmentPickerProvider.overrideWithValue(picker),
      if (importPicker != null)
        importFilePickerProvider.overrideWithValue(importPicker),
      accountsRepositoryProvider.overrideWith(
        (ref) => repo = MemoryAccounts(ref, store, accounts),
      ),
      accountsProvider.overrideWith(
        (ref) =>
            (ref.watch(accountsRepositoryProvider) as MemoryAccounts).watch(),
      ),
    ],
    child: MaterialApp(
      // The suite's real theme: its full-width buttons break rows that a
      // plain theme lets through.
      theme: ZtTheme.light(accent: mailAppConfig.accent),
      locale: locale,
      supportedLocales: ZtLanguages.supported,
      localizationsDelegates: const [
        AppL10n.delegate,
        ...ZtLanguages.delegates,
      ],
      home: home,
    ),
  );
}

const work = MailAccount(
  id: 'a1',
  email: 'dana@example.com',
  displayName: 'Dana Levi',
  protocol: MailProtocol.imap,
  incoming: MailServer(host: 'imap.example.com', port: 993),
  outgoing: MailServer(
    host: 'smtp.example.com',
    port: 587,
    security: MailSecurity.startTls,
  ),
);
