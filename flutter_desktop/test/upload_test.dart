import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:hanasand_desktop/session.dart';
import 'package:hanasand_desktop/chat_upload.dart';

void main() {
  test('Private upload requests include privacy opt-in and validate owner', () {
    final jpeg = Uint8List.fromList([255, 216, 1, 255, 217]);
    final body = latin1.decode(chatUploadBody('boundary', 'image.jpg', jpeg));
    expect(body, contains('name="restorePrivate"\r\n\r\ntrue\r\n'));
    expect(body, contains('filename="upload"'));
    expect(body, endsWith('--boundary--\r\n'));
    expect(() => chatUploadBody('boundary', 'injected\r\n', Uint8List(0)),
        throwsFormatException);
    expect(() => chatUploadBody('boundary', 'bad\nname.jpg', jpeg),
        throwsFormatException);
    expect(() => privateUploadId({'id': 'abc', 'owner': 'other'}, 'qa'),
        throwsFormatException);
    expect(() => privateUploadId({'id': '../file', 'owner': 'qa'}, 'qa'),
        throwsFormatException);
    expect(privateUploadId({'id': 'abc', 'owner': 'qa'}, 'qa'), 'abc');
  });
  test('Cookie scope is limited to the CDN handlers requiring it', () {
    for (final path in ['albums', 'albums/a1', 'files/test/favorite']) {
      expect(
          needsCdnCookie(Uri.https('cdn.hanasand.com', '/api/$path')), isTrue);
    }
    for (final origin in [
      'http://cdn.hanasand.com',
      'https://cdn.hanasand.com.evil.test',
      'https://cdn.hanasand.com:8080'
    ]) {
      expect(needsCdnCookie(Uri.parse('$origin/api/albums')), isFalse);
    }
    expect(needsCdnCookie(Uri.https('cdn.hanasand.com', '/api/files/test')),
        isFalse);
    expect(desktopApiHost('mail/reminders', cdn: false), 'mail.hanasand.com');
    expect(desktopApiHost('mail/message/a/reactions', cdn: false),
        'mail.hanasand.com');
    expect(
        desktopApiHost('mail/reminders/wrong', cdn: false), 'api.hanasand.com');
  });
}
