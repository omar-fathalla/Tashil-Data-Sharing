import 'dart:math';

/// Cryptographically secure temporary password generator (TDS-34).
///
/// Uses [Random.secure] (never wall-clock timestamps or fixed strings) and guarantees
/// character variety across uppercase, lowercase, digits, and symbols.
class SecurePasswordGenerator {
  SecurePasswordGenerator._();

  static const int defaultLength = 16;
  static const int minLength = 12;

  // Unambiguous ASCII sets (omits 0/O, 1/l/I so passwords are easy to read/copy).
  static const String _upper = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  static const String _lower = 'abcdefghijkmnopqrstuvwxyz';
  static const String _digits = '23456789';
  static const String _symbols = '!@#\$%^&*-_=+?';
  static const String _all = '$_upper$_lower$_digits$_symbols';

  /// Generates a random password of [length] characters (at least [minLength])
  /// containing at least one uppercase letter, lowercase letter, digit, and symbol.
  static String generate({int length = defaultLength, Random? random}) {
    if (length < minLength) {
      throw ArgumentError.value(length, 'length', 'must be at least $minLength');
    }
    final rng = random ?? Random.secure();
    final chars = <String>[
      _pick(_upper, rng),
      _pick(_lower, rng),
      _pick(_digits, rng),
      _pick(_symbols, rng),
      for (var i = 4; i < length; i++) _pick(_all, rng),
    ];
    // Fisher-Yates shuffle using the same CSPRNG so class positions aren't fixed.
    for (var i = chars.length - 1; i > 0; i--) {
      final j = rng.nextInt(i + 1);
      final tmp = chars[i];
      chars[i] = chars[j];
      chars[j] = tmp;
    }
    return chars.join();
  }

  static String _pick(String alphabet, Random rng) =>
      alphabet[rng.nextInt(alphabet.length)];
}
