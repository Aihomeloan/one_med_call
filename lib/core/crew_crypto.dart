import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'package:cryptography/cryptography.dart';

/// All locking and unlocking happens here, on the phone.
///
/// • Job key: 32 random bytes (AES-256-GCM). Everything in a job is locked
///   with it. A new key ("epoch") is made whenever someone is removed.
/// • Phone identity: an X25519 key pair per job. The private part never
///   leaves this phone; the relay only ever sees the public part.
/// • Locked blobs look like `v1.<epoch>.<base64>` so a phone knows which
///   job key opens them.
class CrewCrypto {
  static final _aes = AesGcm.with256bits();
  static final _x25519 = X25519();
  static final _rng = Random.secure();

  static Uint8List randomBytes(int n) =>
      Uint8List.fromList(List<int>.generate(n, (_) => _rng.nextInt(256)));

  static Uint8List newJobKey() => randomBytes(32);

  // ── Lock / unlock job content ──────────────────────────────────────────

  static Future<String> seal(String plain, Uint8List jobKey, int epoch) async {
    final box = await _aes.encrypt(
      utf8.encode(plain),
      secretKey: SecretKey(jobKey),
      nonce: randomBytes(12),
    );
    return 'v1.$epoch.${base64Encode(box.concatenation())}';
  }

  static int? blobEpoch(String blob) {
    final p = blob.split('.');
    if (p.length != 3 || p[0] != 'v1') return null;
    return int.tryParse(p[1]);
  }

  static Future<String> open(String blob, Uint8List jobKey) async {
    final p = blob.split('.');
    if (p.length != 3 || p[0] != 'v1') {
      throw const FormatException('Not a 1MedCall locked blob');
    }
    final box = SecretBox.fromConcatenation(
      base64Decode(p[2]),
      nonceLength: 12,
      macLength: 16,
    );
    final clear = await _aes.decrypt(box, secretKey: SecretKey(jobKey));
    return utf8.decode(clear);
  }

  // ── Phone identity ─────────────────────────────────────────────────────

  static Future<({Uint8List seed, String pubB64})> newIdentity() async {
    final seed = randomBytes(32);
    final kp = await _x25519.newKeyPairFromSeed(seed);
    final pub = await kp.extractPublicKey();
    return (seed: seed, pubB64: base64Encode(pub.bytes));
  }

  // ── Lock a job key to one specific phone ───────────────────────────────

  static Future<String> wrapForMember(
      Uint8List jobKey, String recipientPubB64) async {
    final eph = await _x25519.newKeyPair();
    final ephPub = await eph.extractPublicKey();
    final shared = await _x25519.sharedSecretKey(
      keyPair: eph,
      remotePublicKey: SimplePublicKey(
        base64Decode(recipientPubB64),
        type: KeyPairType.x25519,
      ),
    );
    final k = await _hkdf(await shared.extractBytes(),
        salt: ephPub.bytes, info: 'crewcall-wrap');
    final box = await _aes.encrypt(jobKey,
        secretKey: SecretKey(k), nonce: randomBytes(12));
    return 'w1.${base64Encode([...ephPub.bytes, ...box.concatenation()])}';
  }

  static Future<Uint8List> unwrapForMe(String wrapped, Uint8List mySeed) async {
    if (!wrapped.startsWith('w1.')) {
      throw const FormatException('Not a member key');
    }
    final raw = base64Decode(wrapped.substring(3));
    final ephPub = raw.sublist(0, 32);
    final me = await _x25519.newKeyPairFromSeed(mySeed);
    final shared = await _x25519.sharedSecretKey(
      keyPair: me,
      remotePublicKey: SimplePublicKey(ephPub, type: KeyPairType.x25519),
    );
    final k = await _hkdf(await shared.extractBytes(),
        salt: ephPub, info: 'crewcall-wrap');
    final box = SecretBox.fromConcatenation(raw.sublist(32),
        nonceLength: 12, macLength: 16);
    return Uint8List.fromList(
        await _aes.decrypt(box, secretKey: SecretKey(k)));
  }

  // ── Lock a job key inside a one-time code ──────────────────────────────

  static Future<String> wrapForInvite(
      Uint8List jobKey, String secret, String lookupId) async {
    final k = await _hkdf(utf8.encode(secret),
        salt: utf8.encode(lookupId), info: 'crewcall-invite');
    final box = await _aes.encrypt(jobKey,
        secretKey: SecretKey(k), nonce: randomBytes(12));
    return 'i1.${base64Encode(box.concatenation())}';
  }

  static Future<Uint8List> unwrapInvite(
      String wrapped, String secret, String lookupId) async {
    if (!wrapped.startsWith('i1.')) {
      throw const FormatException('Not an invite key');
    }
    final k = await _hkdf(utf8.encode(secret),
        salt: utf8.encode(lookupId), info: 'crewcall-invite');
    final box = SecretBox.fromConcatenation(
      base64Decode(wrapped.substring(3)),
      nonceLength: 12,
      macLength: 16,
    );
    return Uint8List.fromList(
        await _aes.decrypt(box, secretKey: SecretKey(k)));
  }

  // ── Helpers ────────────────────────────────────────────────────────────

  static Future<String> sha256Hex(String s) async {
    final h = await Sha256().hash(utf8.encode(s));
    return h.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static Future<List<int>> _hkdf(List<int> ikm,
      {required List<int> salt, required String info}) async {
    final hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    final k = await hkdf.deriveKey(
      secretKey: SecretKey(ikm),
      nonce: salt,
      info: utf8.encode(info),
    );
    return k.extractBytes();
  }

  static bool sameBytes(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var r = 0;
    for (var i = 0; i < a.length; i++) {
      r |= a[i] ^ b[i];
    }
    return r == 0;
  }
}
