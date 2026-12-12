// Copies kept on this phone so receipts and history still show without
// internet. Two kinds:
//  - the bills this phone made (its own journal), as their receipts, for the
//    last few days: a bill sold offline shows at once and stays visible after
//    it was sent, even while the list from the database is an older copy;
//  - the last answer the database gave for a list (bills of a day, stock
//    history, totals), shown with its time when the internet is gone.
// Only this phone sees them; the database stays the real record.

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// An answer kept on the phone, and when it was loaded.
class Saved {
  final Object? data;
  final DateTime at;
  const Saved(this.data, this.at);
}

class LocalCopies {
  LocalCopies._();
  static final instance = LocalCopies._();

  /// Days of own bills kept (today and the days before).
  static const journalDays = 3;
  static const journalMax = 600;

  /// Lists kept; the oldest goes first. Each at most [entryMaxChars].
  static const answersMax = 16;
  static const entryMaxChars = 400000;

  String? _user;
  SharedPreferences? _prefs;
  List<Map<String, dynamic>> _journal = [];

  String get _journalKey => 'journal_v1_$_user';
  String get _indexKey => 'saved_v1_$_user';
  String _answerKey(String k) => 'saved_v1_${_user}_$k';

  Future<void> open(String userId) async {
    _user = userId;
    _prefs = await SharedPreferences.getInstance();
    _journal = [];
    try {
      final raw = _prefs!.getString(_journalKey);
      if (raw != null) _journal = (jsonDecode(raw) as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
    } catch (_) {
      // a broken copy only loses the offline view
    }
  }

  void close() {
    _user = null;
    _journal = [];
  }

  /// Forgets everything kept for [userId] (signing out).
  Future<void> forget(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().toList()) {
      if (k == 'journal_v1_$userId' || k.startsWith('saved_v1_$userId')) await prefs.remove(k);
    }
    if (_user == userId) _journal = [];
  }

  // ---------------------------------------------------------------- own bills

  /// Keeps [receipt] (a bill as receipt JSON) as one of this phone's bills;
  /// a newer copy of the same receipt number replaces the older one.
  /// [day] is its Thai day (yyyy-mm-dd); [oldestDay] the first day kept.
  Future<void> keepBill(Map<String, dynamic> receipt, {required String day, required String oldestDay}) async {
    if (_user == null) return;
    final no = receipt['receipt_no'];
    _journal.removeWhere((e) => no != null && e['receipt_no'] == no);
    // a JSON copy, so it reads back the same after the app restarts
    final copy = (jsonDecode(jsonEncode(receipt)) as Map).cast<String, dynamic>();
    _journal.add({...copy, '_day': day, '_at': DateTime.now().millisecondsSinceEpoch});
    _journal.removeWhere((e) => ((e['_day'] as String?) ?? '').compareTo(oldestDay) < 0);
    if (_journal.length > journalMax) _journal = _journal.sublist(_journal.length - journalMax);
    try {
      await _prefs?.setString(_journalKey, jsonEncode(_journal));
    } catch (_) {}
  }

  /// This phone's bills of Thai day [day], each with '_at' (when kept, ms).
  List<Map<String, dynamic>> billsOf(String day) => [
    for (final e in _journal)
      if (e['_day'] == day) e,
  ];

  // ------------------------------------------------------------------ answers

  /// Keeps the database's answer for list [key].
  Future<void> put(String key, Object? data) async {
    final prefs = _prefs;
    if (_user == null || prefs == null) return;
    try {
      final raw = jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, 'data': data});
      if (raw.length > entryMaxChars) return;
      final index = (prefs.getStringList(_indexKey) ?? [])..remove(key);
      index.add(key);
      while (index.length > answersMax) {
        await prefs.remove(_answerKey(index.removeAt(0)));
      }
      await prefs.setString(_answerKey(key), raw);
      await prefs.setStringList(_indexKey, index);
    } catch (_) {}
  }

  /// The last answer kept for [key], or null.
  Saved? get(String key) {
    final prefs = _prefs;
    if (_user == null || prefs == null) return null;
    try {
      final raw = prefs.getString(_answerKey(key));
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return Saved(j['data'], DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()));
    } catch (_) {
      return null;
    }
  }
}
