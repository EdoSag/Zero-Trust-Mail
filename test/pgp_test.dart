import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' as em;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/crypto/autocrypt.dart';
import 'package:zerotrust_mail/crypto/pgp.dart';
import 'package:zerotrust_mail/crypto/pgp_keys.dart';
import 'package:zerotrust_mail/crypto/wkd.dart';
import 'package:zerotrust_mail/protocol/imap_backend.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/encryption_page.dart';

import 'compose_test.dart' show openHome, startNew, send, field;
import 'support/app.dart';

const noa = 'noa@example.com';

OutgoingMessage letter() => OutgoingMessage(
  from: MailAddress('dana@example.com', 'Dana Levi'),
  to: const [MailAddress(noa, 'Noa')],
  bcc: const [MailAddress('secret@example.com')],
  subject: 'The plan',
  text: 'Meet at the north gate.',
  messageIdHeader: '<plan@example.com>',
  attachments: [
    OutgoingAttachment(
      fileName: 'map.txt',
      mimeType: 'text/plain',
      bytes: Uint8List.fromList([104, 105]),
    ),
  ],
);

void main() {
  group('Web Key Directory', () {
    test('the address hash and both places, as the draft spec has them', () {
      final uris = wkdUris('Joe.Doe@Example.ORG');
      expect(
        uris.first.toString(),
        'https://openpgpkey.example.org/.well-known/openpgpkey/example.org/'
        'hu/iy9q119eutrkn8s1mk4r39qejnbu3n5q?l=Joe.Doe',
      );
      expect(
        uris.last.toString(),
        'https://example.org/.well-known/openpgpkey/hu/'
        'iy9q119eutrkn8s1mk4r39qejnbu3n5q?l=Joe.Doe',
      );
      expect(wkdUris('not an address'), isEmpty);
    });
  });

  group('Autocrypt', () {
    test('a header reads back; unknown attributes count only with _', () {
      final key = testKey(noa);
      final header = AutocryptHeader(
        addr: noa,
        keydata: publicKeyBytes(key.publicKey),
        mutual: true,
      ).format();
      final back = AutocryptHeader.parse(header)!;
      expect(back.addr, noa);
      expect(back.mutual, isTrue);
      expect(
        describePublicKey(armorPublicKey(back.keydata)!)!.fingerprint,
        key.fingerprint,
      );
      expect(AutocryptHeader.parse('$header; _extra=1'), isNotNull);
      expect(AutocryptHeader.parse('$header; critical=1'), isNull);
      expect(AutocryptHeader.parse('addr=$noa'), isNull);
    });
  });

  test('PGP/MIME: the server sees neither text, subject, file nor Bcc', () {
    final dana = testKey('dana@example.com');
    final noaKey = testKey(noa);
    final armored = pgpEncrypt(
      pgpInnerMime(letter()),
      recipients: [noaKey.publicKey, dana.publicKey],
      signer: dana,
    );
    final wire = mimeOf(letter().withPgp(pgp: armored)).renderMessage();
    expect(wire, isNot(contains('north gate')));
    expect(wire, isNot(contains('The plan')));
    expect(wire, isNot(contains('map.txt')));
    expect(wire, contains('multipart/encrypted'));
    expect(wire, contains('application/pgp-encrypted'));

    final received = bodyOf(em.MimeMessage.parseFromText(wire));
    expect(received.pgp, isNotNull);
    expect(received.text, isNull);

    final opened = pgpDecrypt(
      received.pgp!,
      keys: [noaKey],
      senderKeys: [dana.publicKey],
    );
    expect(opened.signature, PgpSignature.verified);
    expect(opened.content, isNot(contains('secret@example.com')));
    final body = openedBodyOf(opened.content, signature: opened.signature);
    expect(body.text?.trim(), 'Meet at the north gate.');
    expect(body.decrypted, isTrue);
    final file = body.attachments.single;
    expect(file.fileName, 'map.txt');
    expect(utf8.decode(file.data!), 'hi');

    // Someone else's key opens nothing.
    expect(
      () => pgpDecrypt(received.pgp!, keys: [testKey('eve@example.com')]),
      throwsA(anything),
    );
  });

  testWidgets('an encrypted mail opens on the phone, signed', (tester) async {
    final mail = FakeMailServer();
    final m = mail.add(
      'INBOX',
      from: noa,
      fromName: 'Noa',
      subject: '...',
      date: DateTime(2026, 12, 6, 9),
    );
    final noaKey = testKey(noa);
    final dana = testKey('dana@example.com');
    final inner = pgpInnerMime(
      const OutgoingMessage(
        from: MailAddress(noa, 'Noa'),
        to: [MailAddress('dana@example.com')],
        subject: 'Secret plans',
        text: 'Only for you.',
      ),
    );
    mail.bodies['INBOX/${m.id}'] = MessageBody(
      pgp: pgpEncrypt(inner, recipients: [dana.publicKey], signer: noaKey),
      sender: noa,
      autocrypt: PgpKeys.autocryptOf(noaKey),
    );
    await openHome(tester, mail: mail);
    await tester.tap(find.text('...'));
    await tester.pumpAndSettle();
    expect(find.text('Only for you.'), findsOneWidget);
    // Its key came with it (Autocrypt), so the signature checks out.
    expect(pgpKeyStore.peerKeys[noa]?.fingerprint, noaKey.fingerprint);
    expect(
      find.text('Encrypted end to end · signed by the sender'),
      findsOneWidget,
    );
  });

  testWidgets('mail to a key this phone lacks says so', (tester) async {
    final mail = FakeMailServer();
    final m = mail.add('INBOX', from: noa, subject: 'Locked');
    final inner = pgpInnerMime(
      const OutgoingMessage(
        from: MailAddress(noa),
        to: [MailAddress('dana@example.com')],
        subject: 'x',
        text: 'Not for this phone.',
      ),
    );
    final other = testKey('other@example.com');
    mail.bodies['INBOX/${m.id}'] = MessageBody(
      pgp: pgpEncrypt(inner, recipients: [other.publicKey], signer: other),
      sender: noa,
    );
    await openHome(tester, mail: mail);
    await tester.tap(find.text('Locked'));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted mail'), findsOneWidget);
    expect(find.textContaining('Not for this phone'), findsNothing);
  });

  testWidgets('to someone with a published key, mail goes encrypted', (
    tester,
  ) async {
    await openHome(tester, mail: FakeMailServer());
    wkdKeys[noa] = publicKeyBytes(testKey(noa).publicKey);
    await startNew(tester);
    await tester.enterText(field('to'), noa);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted end to end'), findsOneWidget);
    await tester.enterText(field('subject'), 'Hello');
    await tester.enterText(field('body'), 'Secret words');
    await send(tester);
    final sent = server.sent.single;
    expect(sent.pgp, isNotNull);
    expect(sent.autocrypt, contains('addr=dana@example.com'));
    final opened = pgpDecrypt(sent.pgp!, keys: [testKey(noa)]);
    expect(opened.content, contains('Secret words'));
    // Learned once, kept for next time.
    expect(pgpKeyStore.peerKeys[noa]?.source, PeerKeySource.wkd);
  });

  testWidgets('without a key it goes plain, and the switch says why', (
    tester,
  ) async {
    await openHome(tester, mail: FakeMailServer());
    await startNew(tester);
    await tester.enterText(field('to'), 'avi@example.com');
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Not encrypted'), findsOneWidget);
    expect(
      find.text('Can be encrypted only when every recipient has a key'),
      findsOneWidget,
    );
    await tester.enterText(field('subject'), 'Hello');
    await tester.enterText(field('body'), 'Plain words');
    await send(tester);
    final sent = server.sent.single;
    expect(sent.pgp, isNull);
    expect(sent.text, contains('Plain words'));
    // Still offers Dana's key, so Avi's app can answer encrypted.
    expect(sent.autocrypt, isNotNull);
  });

  testWidgets('the user can send plain even when a key exists', (tester) async {
    await openHome(tester, mail: FakeMailServer());
    wkdKeys[noa] = publicKeyBytes(testKey(noa).publicKey);
    await startNew(tester);
    await tester.enterText(field('to'), noa);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('compose-encrypt')));
    await tester.pumpAndSettle();
    expect(find.text('Not encrypted'), findsOneWidget);
    await tester.enterText(field('subject'), 'Hello');
    await send(tester);
    expect(server.sent.single.pgp, isNull);
  });

  testWidgets('Settings lists your key and the keys of others', (tester) async {
    await tester.pumpWidget(
      app(
        const EncryptionPage(),
        accounts: const [work],
        secrets: const {'a1': 'pw'},
      ),
    );
    await tester.pumpAndSettle();
    final mine = testKey('dana@example.com');
    expect(find.text(groupedFingerprint(mine.fingerprint)), findsOneWidget);

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), testKey(noa).publicKey);
    await tester.tap(find.widgetWithText(TextButton, 'Add').last);
    await tester.pumpAndSettle();
    expect(find.text('Key of $noa added'), findsOneWidget);
    expect(find.text(noa), findsOneWidget);
    expect(find.textContaining('Added by you'), findsOneWidget);

    await tester.tap(find.byTooltip('Forget key'));
    await tester.pumpAndSettle();
    expect(find.text(noa), findsNothing);
  });
}
