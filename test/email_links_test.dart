import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zerotrust_mail/app/mail_config.dart';

/// The account emails' links go through the core's ZtEmailLinks, with the
/// addresses the account server already knows for Mail.
void main() {
  test('the reset and confirm links keep their addresses', () {
    expect(
      ZtEmailLinks.passwordResetFor(mailAppConfig.appId),
      'https://zerotrust.bz/auth/mail/',
    );
    expect(ZtEmailLinks.confirmed, 'https://zerotrust.bz/auth/confirmed/');
  });

  test('a reset link to Mail is read, any other link is not', () {
    expect(
      ZtEmailLinks.recoveryTokenOf(
        Uri.parse(
          'https://zerotrust.bz/auth/mail/#token_hash=abc&type=recovery',
        ),
      ),
      'abc',
    );
    expect(
      ZtEmailLinks.recoveryTokenOf(Uri.parse('mailto:noa@example.com')),
      isNull,
    );
  });
}
