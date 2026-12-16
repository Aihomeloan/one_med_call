import 'dart:math';

/// One-time join code, shown as "ABCD-EFGH-JKMN-PQRS-TUVW".
/// First 8 characters: lookup ID (the relay sees this).
/// Last 12 characters: secret (the relay never sees it — only a hash).
/// No 0/O, 1/I/L, so codes are easy to read out loud on a job site.
class InviteCode {
  static const alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

  final String lookupId;
  final String secret;

  const InviteCode(this.lookupId, this.secret);

  static InviteCode generate() {
    final r = Random.secure();
    String pick(int n) =>
        List.generate(n, (_) => alphabet[r.nextInt(alphabet.length)]).join();
    return InviteCode(pick(8), pick(12));
  }

  String get display {
    final all = lookupId + secret;
    return [for (var i = 0; i < all.length; i += 4) all.substring(i, i + 4)]
        .join('-');
  }

  /// Accepts any case, spaces or dashes. Fixes common mix-ups (O→… etc.)
  /// by rejecting characters that aren't in the alphabet.
  static InviteCode? parse(String input) {
    final clean = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (clean.length != 20) return null;
    for (final ch in clean.split('')) {
      if (!alphabet.contains(ch)) return null;
    }
    return InviteCode(clean.substring(0, 8), clean.substring(8));
  }
}
