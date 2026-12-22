/// Validates the shape of a Super Admin session token on the client.
///
/// Super Admin identity, email, and role are enforced exclusively on the server
/// (JWT claims and `/api/v1/me`); no email salt or cryptographic digest is
/// compiled into the web bundle (TDS-32).
class ZeroTrustDigest {
  ZeroTrustDigest._();

  /// Returns true only when [token] looks like a backend-issued 3-part JWT
  /// (rejecting empty strings, demo tokens, and legacy locally-minted `zt-sa-*`
  /// tokens). Actual signature and role enforcement happen on the server.
  static bool isVerifiedSuperAdminToken(String? token) {
    if (token == null || token.trim().isEmpty) return false;
    final clean = token.trim();
    if (clean == 'demo-superadmin-token') return false;
    if (clean.startsWith('zt-sa-')) return false;
    final jwtParts = clean.split('.');
    return jwtParts.length == 3 &&
        jwtParts[0].isNotEmpty &&
        jwtParts[1].isNotEmpty &&
        jwtParts[2].isNotEmpty;
  }
}
