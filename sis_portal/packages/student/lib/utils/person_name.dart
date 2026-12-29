/// Same rules as the API (Api/Common/PersonNameAttribute.cs), so the student sees the problem before sending.
library;

// The API drops accent marks before it checks, so "José" is fine. These are the letters that have a plain form.
final _name = RegExp(r"^[A-Za-zÀ-ÅÇ-ÏÑ-ÖÙ-Ýà-åç-ïñ-öù-ýÿ '’.\-]+$");

/// Letters, spaces, hyphens, apostrophes and periods, or "N/A". Empty is left to the "required" check.
String? nameError(String? value) {
  final v = value?.trim() ?? '';
  if (v.isEmpty || v.toUpperCase() == 'N/A') return null;
  return _name.hasMatch(v) ? null : 'Letters only, for example Juan or Dela Cruz Jr.';
}

/// Empty, or 12 digits. Spaces and dashes are fine, as in the API (Api/Common/LrnHelper.cs).
String? lrnError(String? value) {
  final digits = (value ?? '').replaceAll(RegExp(r'[\s-]'), '');
  return digits.isEmpty || RegExp(r'^\d{12}$').hasMatch(digits) ? null : 'LRN must be 12 digits';
}
