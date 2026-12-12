// Work done on the phone that has not reached the database yet: bills sold
// while there was no internet, and shift steps (open, cash in/out, close).
// Kept on the phone in order and sent in that order as soon as the internet
// is back. Each item carries its own id (client_id), so sending one twice
// saves it once.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'local_copies.dart';
import 'net.dart';

class OutboxItem {
  /// sale, shift_open, shift_cash or shift_close
  final String kind;
  final Map<String, dynamic> payload;
  final String at;
  String? error;
  OutboxItem(this.kind, this.payload, {String? at, this.error}) : at = at ?? DateTime.now().toUtc().toIso8601String();

  Map<String, dynamic> toJson() => {'kind': kind, 'payload': payload, 'at': at, 'error': ?error};
  factory OutboxItem.fromJson(Map<String, dynamic> j) => OutboxItem(
    j['kind'] as String,
    (j['payload'] as Map).cast<String, dynamic>(),
    at: j['at'] as String?,
    error: j['error'] as String?,
  );
}

class Outbox extends ChangeNotifier {
  Outbox._();
  static final instance = Outbox._();

  String? _user;
  final List<OutboxItem> pending = [];

  /// Refused by the database (not a connection problem). Kept to show the owner.
  final List<OutboxItem> failed = [];

  /// False after a call failed for lack of internet; true after one got an
  /// answer (any call of the app, see netOnline).
  bool get online => netOnline.value;
  set online(bool v) => netOnline.value = v;
  bool sending = false;

  /// Bills on their way right now (not queued yet): signing out waits for them.
  int salesInFlight = 0;
  Timer? _timer;

  /// Called after something was sent, so screens can reload from the database.
  VoidCallback? onSent;

  String get _key => 'outbox_v1_$_user';

  int get pendingSales => pending.where((e) => e.kind == 'sale').length;
  bool get isEmpty => pending.isEmpty;

  /// Loads the queue of the person signed in on this phone and starts sending.
  Future<void> open(String userId) async {
    _user = userId;
    pending.clear();
    failed.clear();
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        pending.addAll((j['pending'] as List).map((e) => OutboxItem.fromJson((e as Map).cast<String, dynamic>())));
        failed.addAll((j['failed'] as List).map((e) => OutboxItem.fromJson((e as Map).cast<String, dynamic>())));
      }
    } catch (_) {
      // A broken file would only lose the queue view; keep going.
    }
    notifyListeners();
    _timer?.cancel();
    // Every 15 seconds: send what is waiting, or (without internet) check
    // whether it is back.
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => check());
    netOnline.removeListener(_netChanged);
    netOnline.addListener(_netChanged);
    send();
  }

  // The internet is back (any call got an answer): send at once.
  void _netChanged() {
    notifyListeners();
    if (online && pending.isNotEmpty) send();
  }

  bool _checking = false;

  /// Sends what is waiting; with nothing waiting and no internet, makes one
  /// small call to find out whether the internet is back.
  Future<void> check() async {
    if (_user == null || _checking) return;
    if (pending.isNotEmpty) return send();
    if (online) return;
    _checking = true;
    try {
      await rpc('my_profile');
    } catch (_) {
      // still offline (netOnline says so)
    } finally {
      _checking = false;
    }
  }

  void close() {
    _timer?.cancel();
    _timer = null;
    netOnline.removeListener(_netChanged);
    _user = null;
    pending.clear();
    failed.clear();
  }

  Future<void> _save() async {
    if (_user == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'pending': [for (final e in pending) e.toJson()],
        'failed': [for (final e in failed) e.toJson()],
      }),
    );
  }

  Future<void> add(String kind, Map<String, dynamic> payload) async {
    pending.add(OutboxItem(kind, payload));
    await _save();
    notifyListeners();
    send();
  }

  Future<Object?> _call(OutboxItem e) => switch (e.kind) {
    'sale' => rpc('checkout_sale', {'p_sale': e.payload}),
    'shift_open' => rpc('shift_open', {'p': e.payload}),
    'shift_cash' => rpc('shift_cash', {'p': e.payload}),
    'shift_close' => rpc('shift_close', {'p': e.payload}),
    _ => throw ApiError(400, 'ไม่รู้จักรายการ ${e.kind}'),
  };

  /// A refusal from the database that sending again will not fix.
  static bool isRefusal(Object e) =>
      e is ApiError && e.status >= 400 && e.status < 500 && e.status != 401 && e.status != 408 && e.status != 429;

  /// Sends everything waiting, oldest first. Stops at the first connection problem.
  Future<void> send() async {
    if (sending || pending.isEmpty || _user == null) return;
    sending = true;
    notifyListeners();
    var sent = 0;
    try {
      while (pending.isNotEmpty) {
        final e = pending.first;
        try {
          final r = await _call(e);
          if (e.kind == 'sale' && r is Map) keepBill(r.cast<String, dynamic>());
          online = true;
          pending.removeAt(0);
          sent++;
        } catch (err) {
          if (!isRefusal(err)) {
            // netOnline already says whether it was the internet or the server
            break;
          }
          e.error = errorText(err);
          failed.add(pending.removeAt(0));
        }
        await _save();
        notifyListeners();
      }
    } finally {
      sending = false;
      notifyListeners();
      if (sent > 0) onSent?.call();
    }
  }

  Future<void> retryFailed(OutboxItem e) async {
    failed.remove(e);
    e.error = null;
    pending.add(e);
    await _save();
    notifyListeners();
    send();
  }

  Future<void> dropFailed(OutboxItem e) async {
    failed.remove(e);
    final no = e.payload['receipt_no'];
    if (e.kind == 'sale' && no is String) LocalCopies.instance.dropBill(no);
    await _save();
    notifyListeners();
  }

  @visibleForTesting
  void reset() => close();
}
