/// Age in full years, or null when [dob] is missing or in the future.
int? ageFromDob(DateTime? dob, DateTime now) {
  if (dob == null || dob.isAfter(now)) return null;
  var age = now.year - dob.year;
  if (now.month < dob.month || (now.month == dob.month && now.day < dob.day)) {
    age--;
  }
  return age;
}

/// yyyy-MM-dd
String formatIsoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';
