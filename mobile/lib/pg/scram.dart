/// SCRAM-SHA-256 (RFC 5802 / 7677) and md5 password exchange.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

class ScramClient {
  ScramClient(this.password, {String? nonce}) : _nonce = nonce ?? base64.encode(List.generate(18, (_) => Random.secure().nextInt(256)));

  final String password;
  final String _nonce;
  late String _authMessage;
  late List<int> _salted;

  String get _bare => 'n=,r=$_nonce';

  /// The first message. The user name is left empty: the server uses the one from the startup packet.
  String first() => 'n,,$_bare';

  /// Answers the server's challenge.
  String answer(String serverFirst) {
    final f = _fields(serverFirst);
    final nonce = f['r'], salt = f['s'], rounds = int.tryParse(f['i'] ?? '');
    if (nonce == null || salt == null || rounds == null || rounds < 1 || rounds > 10000000) {
      throw const FormatException('The server sent a login challenge that cannot be read.');
    }
    if (!nonce.startsWith(_nonce) || nonce.length == _nonce.length) {
      throw const FormatException('The server did not repeat our login nonce.');
    }
    _salted = _hi(utf8.encode(password), base64.decode(salt), rounds);
    final clientKey = _mac(_salted, utf8.encode('Client Key'));
    final storedKey = sha256.convert(clientKey).bytes;
    final withoutProof = 'c=biws,r=$nonce';
    _authMessage = '$_bare,$serverFirst,$withoutProof';
    final sig = _mac(storedKey, utf8.encode(_authMessage));
    final proof = [for (var i = 0; i < sig.length; i++) clientKey[i] ^ sig[i]];
    return '$withoutProof,p=${base64.encode(proof)}';
  }

  /// Checks that the server knows the password too, so a fake server is noticed.
  void verify(String serverFinal) {
    final expected = base64.encode(_mac(_mac(_salted, utf8.encode('Server Key')), utf8.encode(_authMessage)));
    if (_fields(serverFinal)['v'] != expected) {
      throw const FormatException('The server could not prove that it knows this password.');
    }
  }

  static Map<String, String> _fields(String s) => {
    for (final p in s.split(','))
      if (p.length > 1 && p[1] == '=') p[0]: p.substring(2),
  };

  static List<int> _mac(List<int> key, List<int> data) => Hmac(sha256, key).convert(data).bytes;

  static List<int> _hi(List<int> password, List<int> salt, int rounds) {
    final mac = Hmac(sha256, password);
    var u = mac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = Uint8List.fromList(u);
    for (var i = 1; i < rounds; i++) {
      u = mac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }
}

String md5Password(String user, String password, List<int> salt) {
  final inner = md5.convert(utf8.encode(password + user)).toString();
  return 'md5${md5.convert([...utf8.encode(inner), ...salt])}';
}
