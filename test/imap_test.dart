import 'package:enough_mail/enough_mail.dart' as em;
import 'package:flutter_test/flutter_test.dart';
import 'package:zerotrust_mail/protocol/imap_backend.dart';
import 'package:zerotrust_mail/protocol/mail_backend.dart';
import 'package:zerotrust_mail/ui/html_text.dart';

const _raw =
    'From: "Noa Cohen" <noa@example.com>\r\n'
    'To: Dana <dana@example.com>, team@example.com\r\n'
    'Subject: =?UTF-8?B?16nXnNeV150=?= report\r\n'
    'Date: Mon, 30 Nov 2026 09:15:00 +0200\r\n'
    'Message-ID: <abc@example.com>\r\n'
    'In-Reply-To: <first@example.com>\r\n'
    'MIME-Version: 1.0\r\n'
    'Content-Type: multipart/mixed; boundary="b1"\r\n'
    '\r\n'
    '--b1\r\n'
    'Content-Type: multipart/alternative; boundary="b2"\r\n'
    '\r\n'
    '--b2\r\n'
    'Content-Type: text/plain; charset=utf-8\r\n'
    '\r\n'
    'The plain text.\r\n'
    '--b2\r\n'
    'Content-Type: text/html; charset=utf-8\r\n'
    '\r\n'
    '<p>The <b>html</b> text.</p>\r\n'
    '--b2--\r\n'
    '--b1\r\n'
    'Content-Type: application/pdf; name="report.pdf"\r\n'
    'Content-Disposition: attachment; filename="report.pdf"\r\n'
    'Content-Transfer-Encoding: base64\r\n'
    '\r\n'
    'JVBERi0xLjQK\r\n'
    '--b1--\r\n';

void main() {
  group('ImapWindow', () {
    test('round trips and ignores other formats', () {
      const w = ImapWindow(7, [12, 11, 10]);
      final back = ImapWindow.decode(w.encode())!;
      expect(back.uidValidity, 7);
      expect(back.uids, [12, 11, 10]);
      expect(ImapWindow.decode(null), isNull);
      expect(ImapWindow.decode('s3'), isNull);
      expect(ImapWindow.decode('imap1:x:1'), isNull);
      expect(ImapWindow.decode('imap1:5:')!.uids, isEmpty);
    });

    test('finds deleted messages only inside the window', () {
      const before = ImapWindow(7, [20, 19, 18, 17, 3]);
      // 19 was deleted; 3 scrolled out of the window, it isn't deleted.
      const now = ImapWindow(7, [22, 21, 20, 18, 17]);
      expect(before.removedIn(now), [19]);
      // Renumbered folder: nothing to compare.
      expect(before.removedIn(const ImapWindow(8, [1])), isEmpty);
      // Folder emptied.
      expect(before.removedIn(const ImapWindow(7, [])), [20, 19, 18, 17, 3]);
    });

    test('a window holding the whole folder removes below its lowest', () {
      const before = ImapWindow(7, [12, 11, 10]);
      const now = ImapWindow(7, [12, 11]);
      expect(before.removedIn(now), isEmpty);
      expect(before.removedIn(now, complete: true), [10]);
    });

    test('a full window above the last one leaves a gap', () {
      const before = ImapWindow(7, [100, 99, 98]);
      expect(before.leavesGapTo(const ImapWindow(7, [250, 249, 201])), isTrue);
      expect(before.leavesGapTo(const ImapWindow(7, [102, 101, 100])), isFalse);
      expect(const ImapWindow(7, []).leavesGapTo(before), isFalse);
    });
  });

  test('folder roles from flags, then from usual names', () {
    expect(folderRoleOf(path: 'INBOX'), FolderRole.inbox);
    expect(folderRoleOf(path: 'Inbox'), FolderRole.inbox);
    expect(
      folderRoleOf(path: '[Gmail]/Sent Mail', sent: true),
      FolderRole.sent,
    );
    expect(folderRoleOf(path: '[Gmail]/All Mail', all: true), FolderRole.all);
    expect(folderRoleOf(path: 'INBOX.Trash'), FolderRole.trash);
    expect(folderRoleOf(path: 'Deleted Items'), FolderRole.trash);
    expect(folderRoleOf(path: 'Junk E-mail'), FolderRole.junk);
    expect(folderRoleOf(path: 'Sent Items'), FolderRole.sent);
    expect(folderRoleOf(path: 'Receipts'), FolderRole.other);
  });

  test('a full message becomes a summary and a body', () {
    final m = em.MimeMessage.parseFromText(_raw)
      ..uid = 42
      ..flags = [em.MessageFlags.seen, em.MessageFlags.flagged];
    final s = summaryOf(m, 'INBOX');
    expect(s.id, '42');
    expect(s.from, const MailAddress('noa@example.com', 'Noa Cohen'));
    expect(s.to.map((a) => a.email), ['dana@example.com', 'team@example.com']);
    expect(s.subject, 'שלום report');
    expect(s.date.toUtc(), DateTime.utc(2026, 11, 30, 7, 15));
    expect(s.messageIdHeader, '<abc@example.com>');
    expect(s.references, ['<first@example.com>']);
    expect(s.seen, isTrue);
    expect(s.flagged, isTrue);
    expect(s.answered, isFalse);

    final body = bodyOf(m);
    expect(body.text?.trim(), 'The plain text.');
    expect(body.html, contains('<b>html</b>'));
    expect(body.attachments.single.fileName, 'report.pdf');
    expect(body.attachments.single.mimeType, 'application/pdf');
    expect(body.attachments.single.inline, isFalse);
  });

  test('a picture sent inside the mail is put into its HTML', () {
    const raw =
        'From: shop@example.com\r\n'
        'Subject: Logo\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: multipart/related; boundary="b1"\r\n'
        '\r\n'
        '--b1\r\n'
        'Content-Type: text/html; charset=utf-8\r\n'
        '\r\n'
        '<p>Hi <img src="cid:logo@shop"></p>\r\n'
        '--b1\r\n'
        'Content-Type: image/png\r\n'
        'Content-ID: <logo@shop>\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        'Content-Disposition: inline\r\n'
        '\r\n'
        'AQID\r\n'
        '--b1--\r\n';
    final body = bodyOf(em.MimeMessage.parseFromText(raw));
    expect(body.html, contains('src="data:image/png;base64,AQID"'));
  });

  test('outgoing mail keeps recipients, threading and both text forms', () {
    final mime = mimeOf(
      const OutgoingMessage(
        from: MailAddress('dana@example.com', 'Dana Levi'),
        to: [MailAddress('noa@example.com')],
        cc: [MailAddress('team@example.com', 'Team')],
        subject: 'Re: report',
        text: 'Thanks!',
        html: '<p>Thanks!</p>',
        inReplyTo: '<abc@example.com>',
        references: ['<first@example.com>', '<abc@example.com>'],
      ),
    );
    final text = mime.renderMessage();
    final back = em.MimeMessage.parseFromText(text);
    expect(back.from!.single.email, 'dana@example.com');
    expect(back.to!.single.email, 'noa@example.com');
    expect(back.cc!.single.email, 'team@example.com');
    expect(back.decodeSubject(), 'Re: report');
    expect(back.getHeaderValue('in-reply-to'), '<abc@example.com>');
    expect(
      back.getHeaderValue('references'),
      '<first@example.com> <abc@example.com>',
    );
    expect(back.decodeTextPlainPart()?.trim(), 'Thanks!');
    expect(back.decodeTextHtmlPart(), contains('<p>Thanks!</p>'));
    // Bcc never travels in the headers.
    expect(text.toLowerCase(), isNot(contains('bcc:')));
  });

  test('a reply keeps its whole References line', () {
    final m = em.MimeMessage.parseFromText(
      'From: dana@example.com\r\n'
      'Subject: Re: plans\r\n'
      'Message-ID: <d1@example.com>\r\n'
      'In-Reply-To: <parent@example.com>\r\n'
      'References: <root@example.com>\r\n <parent@example.com>\r\n'
      '\r\n'
      'Hi\r\n',
    )..uid = 3;
    expect(summaryOf(m, 'Drafts').references, [
      '<root@example.com>',
      '<parent@example.com>',
    ]);
  });

  test('a draft keeps its Message-ID and Bcc', () {
    final text = mimeOf(
      const OutgoingMessage(
        from: MailAddress('dana@example.com'),
        to: [MailAddress('noa@example.com')],
        bcc: [MailAddress('boss@example.com', 'Boss')],
        subject: 'Plans',
        text: 'Half written',
        messageIdHeader: '<d1@example.com>',
      ),
    ).renderMessage();
    final back = em.MimeMessage.parseFromText(text);
    expect(back.getHeaderValue('message-id'), '<d1@example.com>');
    expect(back.bcc!.single.email, 'boss@example.com');
  });

  group('htmlToText', () {
    test('keeps paragraphs, lists and entities, drops code', () {
      final text = htmlToText(
        '<html><head><title>T</title><style>.a{}</style></head><body>'
        '<script>alert(1)</script>'
        '<h1>News</h1><p>Line one<br>Line   two</p>'
        '<ul><li>First</li><li>Second</li></ul>'
        '<p>Fish &amp; chips &lt;3 &#8364;5 &#x263A; &unknown;</p>'
        '<!-- hidden --><img src="https://t.example.com/p.gif"></body></html>',
      );
      expect(
        text,
        'News\n\nLine one\nLine two\n\n• First\n• Second\n\n'
        'Fish & chips <3 €5 ☺ &unknown;',
      );
    });
  });

  test('search text: quoted, or a UTF-8 literal for Hebrew', () {
    expect(imapSearchCriteria('lunch'), 'TEXT "lunch"');
    expect(imapSearchCriteria('say "hi"'), r'TEXT "say \"hi\""');
    final hebrew = imapSearchCriteria('שלום');
    expect(hebrew, startsWith('CHARSET "UTF-8" TEXT {8}'));
    expect(hebrew, endsWith('שלום'));
  });
}
