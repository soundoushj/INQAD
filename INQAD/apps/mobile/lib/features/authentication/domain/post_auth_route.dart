/// Where to go once [verifiedPhone] is authenticated.
///
/// * nothing saved on this device  -> onboarding (`/permissions`)
/// * saved profile has the same phone -> `/home`
/// * saved profile belongs to ANOTHER phone -> null (blocked): the saved
///   profile and its medical data are never shown to, or replaced by,
///   someone else.
String? routeAfterAuthentication({
  required String verifiedPhone,
  required String? savedPhone,
}) {
  if (savedPhone == null) return '/permissions';
  return savedPhone == verifiedPhone ? '/home' : null;
}
