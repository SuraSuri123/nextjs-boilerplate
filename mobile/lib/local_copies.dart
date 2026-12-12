// Copies kept on this phone so receipts and history still show without
// internet. Two kinds:
//  - the bills this phone made (its own journal), as their receipts, for the
//    last few days: a bill sold offline shows at once and stays visible after
//    it was sent, even while the list from the database is an older copy;
//  - the last answer the database gave for a list (bills of a day, stock
//    history, totals), shown with its time when the internet is gone.
// Only this phone sees them; the database stays the real record.
//
// They live in their own store (SharedPreferencesAsync: DataStore on
// Android), apart from the cart, queue and shift, so their size never slows
// the writes a sale waits for. Writes are not waited for.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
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

  /// Kept answers: at most this many characters in all; the oldest go first.
  static const answersBudget = 1500000;
  static const entryMaxChars = 400000;

  String? _user;
  SharedPreferencesAsync? _store;
  List<Map<String, dynamic>> _journal = [];

  /// Kept answers, oldest first: key → size in characters.
  final Map<String, int> _index = {};
  Timer? _journalSave;

  /// What each kept answer held and when it was written, so a list loaded
  /// again and again (the overview every 15 s) is not written each time.
  final Map<String, ({int hash, DateTime at})> _written = {};
  static const rewriteUnchangedAfter = Duration(minutes: 5);

  SharedPreferencesAsync get _prefs => _store ??= SharedPreferencesAsync();
  String get _journalKey => 'journal_v1_$_user';
  String get _indexKey => 'saved_v1_$_user';
  String _answerKey(String k) => 'saved_v1_${_user}_$k';

  Future<void> open(String userId) async {
    _journalSave?.cancel();
    _user = userId;
    _journal = [];
    _index.clear();
    _written.clear();
    try {
      final raw = await _prefs.getString(_journalKey);
      if (raw != null) _journal = (jsonDecode(raw) as List).map((e) => (e as Map).cast<String, dynamic>()).toList();
      final ix = await _prefs.getString(_indexKey);
      if (ix != null) _index.addAll((jsonDecode(ix) as Map).cast<String, int>());
    } catch (_) {
      // a broken copy only loses the offline view
    }
  }

  /// Stops keeping anything (signed out). Answers still on their way are dropped.
  void close() {
    _journalSave?.cancel();
    _user = null;
    _journal = [];
    _index.clear();
    _written.clear();
  }

  /// Forgets everything kept for [userId] (signed out, or the account was switched off).
  Future<void> forget(String userId) async {
    if (_user == userId) close();
    try {
      final keys = await _prefs.getKeys();
      for (final k in keys) {
        if (k == 'journal_v1_$userId' || k.startsWith('saved_v1_$userId')) await _prefs.remove(k);
      }
    } catch (_) {}
  }

  // ---------------------------------------------------------------- own bills

  /// Keeps [receipt] (a bill as receipt JSON) as one of this phone's bills;
  /// a newer copy of the same receipt number replaces the older one.
  /// [day] is its Thai day (yyyy-mm-dd); [oldestDay] the first day kept.
  void keepBill(Map<String, dynamic> receipt, {required String day, required String oldestDay}) {
    if (_user == null) return;
    final no = receipt['receipt_no'];
    _journal.removeWhere((e) => no != null && e['receipt_no'] == no);
    // a JSON copy, so it reads back the same after the app restarts
    final copy = (jsonDecode(jsonEncode(receipt)) as Map).cast<String, dynamic>();
    _journal.add({...copy, '_day': day, '_at': DateTime.now().millisecondsSinceEpoch});
    _journal.removeWhere((e) => ((e['_day'] as String?) ?? '').compareTo(oldestDay) < 0);
    if (_journal.length > journalMax) _journal = _journal.sublist(_journal.length - journalMax);
    _saveJournalSoon();
  }

  /// Forgets one of this phone's bills (one the database refused and the owner dropped).
  void dropBill(String receiptNo) {
    final before = _journal.length;
    _journal.removeWhere((e) => e['receipt_no'] == receiptNo);
    if (_journal.length != before) _saveJournalSoon();
  }

  // Several bills sent in a row are written once.
  void _saveJournalSoon() {
    _journalSave?.cancel();
    _journalSave = Timer(const Duration(milliseconds: 800), flush);
  }

  /// Writes the journal now.
  Future<void> flush() async {
    _journalSave?.cancel();
    if (_user == null) return;
    try {
      await _prefs.setString(_journalKey, jsonEncode(_journal));
    } catch (_) {}
  }

  /// This phone's bills of Thai day [day], each with '_at' (when kept, ms).
  List<Map<String, dynamic>> billsOf(String day) => [
    for (final e in _journal)
      if (e['_day'] == day) e,
  ];

  /// This phone's bills kept after [after] (any day), oldest first.
  List<Map<String, dynamic>> billsKeptAfter(DateTime after) => [
    for (final e in _journal)
      if (((e['_at'] as num?) ?? 0) > after.millisecondsSinceEpoch) e,
  ];

  // ------------------------------------------------------------------ answers

  /// Keeps the database's answer for list [key].
  Future<void> put(String key, Object? data) async {
    final user = _user;
    if (user == null) return;
    try {
      final body = jsonEncode(data);
      final hash = body.hashCode, nowAt = DateTime.now();
      final last = _written[key];
      // the same answer as a few minutes ago: the kept copy is still right
      if (last != null && last.hash == hash && nowAt.difference(last.at) < rewriteUnchangedAfter) return;
      final raw = '{"at":${nowAt.millisecondsSinceEpoch},"data":$body}';
      if (raw.length > entryMaxChars) return;
      _written[key] = (hash: hash, at: nowAt);
      _index.remove(key);
      _index[key] = raw.length;
      var total = _index.values.fold(0, (a, b) => a + b);
      while (total > answersBudget && _index.length > 1) {
        final oldest = _index.keys.first;
        total -= _index.remove(oldest)!;
        _written.remove(oldest);
        await _prefs.remove(_answerKey(oldest));
      }
      if (_user != user) return; // signed out meanwhile
      await _prefs.setString(_answerKey(key), raw);
      await _prefs.setString(_indexKey, jsonEncode(_index));
    } catch (_) {}
  }

  /// The last answer kept for [key], or null.
  Future<Saved?> get(String key) async {
    if (_user == null || !_index.containsKey(key)) return null;
    try {
      final raw = await _prefs.getString(_answerKey(key));
      if (raw == null) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return Saved(j['data'], DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()));
    } catch (_) {
      return null;
    }
  }

  @visibleForTesting
  int get answersSize => _index.values.fold(0, (a, b) => a + b);
}
