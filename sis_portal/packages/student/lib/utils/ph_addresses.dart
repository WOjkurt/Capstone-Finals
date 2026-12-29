import 'dart:convert';
import 'package:flutter/services.dart';

const _accents = {
  'á': 'a', 'à': 'a', 'â': 'a', 'ä': 'a', 'ã': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e',
  'í': 'i', 'ì': 'i', 'î': 'i', 'ï': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ö': 'o', 'õ': 'o',
  'ú': 'u', 'ù': 'u', 'û': 'u', 'ü': 'u', 'ñ': 'n', 'ç': 'c',
};

const _shortWords = {'sto': 'santo', 'sta': 'santa', 'brgy': 'barangay', 'gen': 'general'};

/// The words of [text] in one plain spelling: "Sto. Niño" and "SANTO NINO" give the same.
List<String> plainWords(String text) {
  final plain = text.toLowerCase().split('').map((c) => _accents[c] ?? c).join();
  return [
    for (final w in plain.replaceAll(RegExp(r"['’.]"), '').split(RegExp(r'[^a-z0-9]+')))
      if (w.isNotEmpty) _shortWords[w] ?? w,
  ];
}

/// Whether two spellings are the same answer, whatever their capitals, accents and punctuation.
bool sameAnswer(String a, String b) {
  if (a == b) return true;
  final plain = plainWords(a).join();
  return plain.isNotEmpty && plain == plainWords(b).join();
}

/// "Mandaue", "Mandaue City" and "City of Mandaue" are one place.
String _place(String name) {
  final words = plainWords(name);
  final core = words.where((w) => !const {'city', 'of', 'municipality', 'province'}.contains(w)).toList();
  return (core.isEmpty ? words : core).join();
}

/// The provinces, cities and barangays of the Philippines, and the ZIP code of each city that has
/// a single one. From assets/data/ph_addresses.json; tool/ADDRESS_DATA.md says where that comes from.
class PhAddresses {
  final Map<String, dynamic> _all;
  const PhAddresses(this._all);

  static PhAddresses? _kept;

  /// Read once and kept. A failed read is tried again the next time it is asked for.
  static Future<PhAddresses> load() async => _kept ??= await _read();

  static Future<PhAddresses> _read() async {
    const file = 'assets/data/ph_addresses.json';
    ByteData data;
    try {
      // Where the portal keeps it. In this package's own tests it is not under packages/.
      data = await rootBundle.load('packages/sis_student_app/$file');
    } catch (_) {
      data = await rootBundle.load(file);
    }
    return PhAddresses(jsonDecode(utf8.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)))
        as Map<String, dynamic>);
  }

  static T? _find<T>(Map<String, dynamic> among, String name) {
    if (among[name] case final T exact) return exact;
    final wanted = _place(name);
    if (wanted.isEmpty) return null;
    for (final e in among.entries) {
      if (_place(e.key) == wanted) return e.value as T;
    }
    return null;
  }

  List<dynamic>? _city(String province, String city) {
    final cities = _find<Map<String, dynamic>>(_all, province);
    return cities == null ? null : _find<List<dynamic>>(cities, city);
  }

  List<String> get provinces => _all.keys.toList();

  /// Empty when [province] is not one we know, as is [barangays] for a city.
  List<String> cities(String province) => _find<Map<String, dynamic>>(_all, province)?.keys.toList() ?? const [];

  List<String> barangays(String province, String city) => _city(province, city)?.skip(1).cast<String>().toList() ?? const [];

  /// The ZIP code of a city, or null when it is not known or the city has several.
  String? zipCode(String province, String city) {
    final zip = _city(province, city)?.first as String?;
    return zip == null || zip.isEmpty ? null : zip;
  }
}
