# Zero-Trust Mail

Private email for the Zero-Trust suite. One app for the mail accounts you
already have and for encrypted `@ztmail.me` mailboxes. On the phone it is
called **ZT Mail**; in stores and on release pages, **Zero-Trust Mail**.
Same account, settings and look as the other Zero-Trust apps, built on
[Zero-Trust-Core](https://github.com/EdoSag/Zero-Trust-Core). Part of the
[Zero-Trust suite](https://zerotrust.bz).

> **Status: early.** Mail can be read and sent from any IMAP account;
> `@ztmail.me` mailboxes are not open yet.

## What it does

What works today:

- The shared Zero-Trust account: sign in, unlock, recovery key, settings,
  English and Hebrew.
- **Mail accounts:** add, edit and remove accounts. Gmail, iCloud, Yahoo and
  Fastmail only need the address and an app password; other providers take
  their IMAP and SMTP servers.
- An account's address and servers sync end-to-end encrypted to your other
  devices (item kind `mail_account` of app `mail`). **Passwords never sync:**
  they stay in this phone's keystore, and another phone asks for them again.

- **Reading mail (IMAP):** the inbox opens as soon as an account exists.
  Folders and other accounts are in the side menu, with unread counts.
  Pull down to check for new mail, load older messages at the end of the
  list.
- **A message:** sender, recipients, date, text and the attachment list.
  HTML mail is shown as plain text: nothing is loaded from the sender's
  servers, so tracking pixels never fire. Opening a message marks it read.
- **Tidying:** star, mark as unread, archive and delete from the message,
  or swipe a row (towards the end to archive, towards the start to
  delete). In Trash, delete asks first and deletes for good.
- **Writing mail (SMTP):** new message from the pencil button; reply,
  reply all and forward from a message. Replies quote the text and stay in
  the same conversation; reply all leaves out your own addresses; forward
  carries the attached files. Attach files from the phone (18 MB together
  at most). Pick which account it is sent from. A copy goes to Sent
  (Gmail and Outlook keep their own). A failed send keeps the message open
  and says why.
- **Attachments:** tap a file to open it in another app on the phone, or
  use the download button to save it where you pick (Downloads, Drive and
  so on). A file opened in another app is copied to the app's private
  cache first, and those copies are deleted the next time Mail starts.
  Mail asks for no storage or media permission.
- **Drafts:** leaving a message you started saves it to the account's
  Drafts folder on the server (made if the account has none), so other
  mail apps see it too. Open it from Drafts to keep writing; saving again
  replaces the earlier copy, and sending removes it. The bin button
  throws a message away after asking. If saving fails (offline), the app
  asks before anything is lost.

- **Importing mail:** "Import mail" in the side menu copies whole folders
  from another account (Gmail and any IMAP provider) into any account,
  usually your `@ztmail.me` mailbox, keeping dates and read and starred
  marks. Or pick files: a Google Takeout `.mbox` (labels become folders,
  chats are left out) or other `.mbox` and `.eml` files (they go to a
  folder called Imported). Big files are read in pieces, never whole.
  Mail already there (same Message-ID) is skipped, and an import that
  stops carries on where it stopped when started again. It runs on its
  own connections, so reading mail stays quick meanwhile. The copying
  happens on the phone: no server of ours ever sees the other account's
  password. Outlook.com and Hotmail need Microsoft sign-in, not built yet.

- **Mail on the phone:** folders, message lists and the messages you
  opened are kept in one SQLite file encrypted as a whole
  (ChaCha20-Poly1305, key derived from the Mail app key), so the inbox
  shows at once after a restart and reads offline. Nothing in it is
  readable while the app is locked. The last 3,000 opened messages per
  account are kept (very large ones are fetched again); removing an
  account clears its copy. A file that can't be opened is replaced, since
  the server still has everything.

- **New-mail notifications** (Settings, off until switched on): about
  every 15 minutes, when there is a connection, the phone checks each
  inbox and posts one notification per account for new unread mail. By
  default it only says how many; "Show sender and subject" adds who and
  what. The check runs on the phone with the passwords already kept
  there; to run while the app is locked it keeps a copy of each
  account's server settings in the phone's Keystore, removed when
  notifications are switched off. Not instant push yet (that needs IMAP
  IDLE in a foreground service).

Not yet:
`@ztmail.me` mailboxes. How it is built:

- `lib/protocol/mail_backend.dart`: the one interface IMAP + SMTP and JMAP
  both implement, so screens and the cache never care which one an account
  uses. `lib/protocol/imap_backend.dart` is the IMAP + SMTP one
  ([enough_mail](https://pub.dev/packages/enough_mail)).
- `lib/store/mail_cache.dart`: the phone's copy of folders, message lists and
  opened bodies. In memory for now; the encrypted on-disk cache implements
  the same interface.
- `lib/sync/mail_service.dart`: shows the phone's copy at once, then asks
  the server what changed. Changes you make show at once and are sent to
  the server after.

## Privacy

Like every Zero-Trust app, it is zero-knowledge: your data is encrypted on
your device, with keys made from your password, before anything is sent.
The server stores only ciphertext and your password itself is never
sent, so neither we nor anyone who breaks into the server can read your
data. The recovery key shown at sign-up is the only way back in if you
forget the password. How the keys work:
[Zero-Trust-Core](https://github.com/EdoSag/Zero-Trust-Core#key-hierarchy) and
[zerotrust.bz/security](https://zerotrust.bz/security/).

- An account's address and servers sync end-to-end encrypted. Passwords
  never sync: they stay in this phone's keystore.

## One account, one core

One Zero-Trust account opens every app in the suite. Sign-in, unlock
(fingerprint or face, auto-lock), the recovery key, settings, the look,
sync and languages come from
[Zero-Trust-Core](https://github.com/EdoSag/Zero-Trust-Core), so they work
the same in every app. Accounts made before the core still sign in and
see their data.

## Install

Android: signed APKs are published on this repository's
[Releases](https://github.com/EdoSag/Zero-Trust-Mail/releases) page. GitHub Releases are the
main way the apps are published.

Builds from GitHub check for a newer release themselves (Settings > About,
one anonymous request a day, can be turned off). Every Zero-Trust app is signed
with the same key, and Android only installs an update signed with it.

ZT Mail is not on the zerotrust.bz install page yet.

## Languages

English and Hebrew, with right-to-left layout. Choose under
Settings > Appearance > Language.

## How it is built

```
lib/
  app/        gate (sign-in, unlock), app config, email links
  accounts/   account model, synced account list, password store, presets
  protocol/   MailBackend interface and message models
  store/      MailCache
  ui/         account list, add/edit account, settings
  l10n/       English and Hebrew strings
```

## Build from source

Flutter 3.47.9, the version CI pins (3.50 deprecates `material.dart` and
fails analyze).

First create a file named `.env` in the project folder. It is not committed
(CI writes its own) and it is bundled into the APK, so it holds public client
values only, never a service-role key:

```
SUPABASE_URL=https://<project>.supabase.co
SUPABASE_ANON_KEY=<publishable key>
```

Then:

```bash
flutter pub get
dart run zt_release_checks --app mail   # shared release checks
flutter analyze && flutter test test/
flutter run
```

Never add `cryptography_flutter`: it breaks the core's key derivation and
sign-in fails.

## Branches and releases

Work happens on `Dev`: pull requests target `Dev`, never `main`, and get a
test build. A release is one `Dev` → `main` pull request. Every push to
`main` runs the suite's release checks, builds a signed APK and a Google Play bundle
and publishes them as a GitHub Release named "Zero-Trust Mail"
(`.github/workflows/android-apk.yml`). The workflow needs the repository
secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEYSTORE_PASSWORD`, the
keystore shared by all Zero-Trust apps.

## Support and security

- Help centre: [zerotrust.bz/help](https://zerotrust.bz/help/). Questions and
  account deletion: support@zerotrust.bz.
- Security problems: please report them privately to cyber@zerotrust.bz. What
  the encryption does and doesn't protect against is on
  [zerotrust.bz/security](https://zerotrust.bz/security/).
- [Privacy policy](https://zerotrust.bz/privacy/) and
  [terms](https://zerotrust.bz/terms/).

## Support the project

The Zero-Trust apps are free and open source, built by one developer. If they're
useful to you, you can sponsor the work on
[GitHub Sponsors](https://github.com/sponsors/EdoSag), once or every month.
Sponsoring is a thank-you, not a purchase: it doesn't unlock features or change
your account. More on [zerotrust.bz/support](https://zerotrust.bz/support/#sponsor).

## License

Copyright (C) 2026 Edo Sagron (https://zerotrust.bz)

Zero-Trust is open source under the [GNU Affero General Public License v3.0](LICENSE)
(AGPL-3.0-only), the same licence Signal uses.

- You may use, study, change and share the code, including in your own projects.
- If you share a changed version, or run it for other people over a network, you must
  publish your full source code under the same licence.
- This program comes with no warranty; see the licence for details.

Third-party libraries keep their own licences; the app lists them under
Settings > Open-source licences.

### Name and logo

The AGPL covers the code, not the brand. "Zero-Trust", "ZT", the app names and icons are
reserved. If you publish a fork, give it a different name and icon so nobody mistakes it
for an official Zero-Trust app.

### Servers

The official apps use the Zero-Trust servers. A fork must use its own backend (for
example its own Supabase project) and must not connect to the official servers.

### Contributing

Pull requests are welcome. By sending one you agree that your contribution is licensed
under the AGPL-3.0 and that the copyright holder may also license it under other terms,
including commercially. This keeps the project able to offer paid plans and other licences.
