// The shift of this phone (one phone = one cash drawer): opened with the
// float, cash in/out during the day, closed with the cash counted.
// Every step goes through the outbox, so it works without internet; the
// phone also keeps its own total so the drawer can be checked offline.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'format.dart';
import 'models.dart';
import 'net.dart';
import 'outbox.dart';

class ShiftStore extends ChangeNotifier {
  ShiftStore._();
  static final instance = ShiftStore._();

  String? _user;

  /// The open shift, or null. Keys: id, opened_at, opening_cash, cash_sales,
  /// transfer_sales, bills, cash_in, cash_out.
  Map<String, dynamic>? current;

  String get _key => 'shift_v1_$_user';

  bool get isOpen => current != null;
  String? get id => current?['id'] as String?;

  double _n(String k) => n(current?[k]);

  /// What should be in the drawer, by this phone's own count.
  double get expectedCash =>
      round2(_n('opening_cash') + _n('cash_sales') + _n('cash_in') - _n('cash_out') - _n('cash_refunds'));

  Future<void> open(String userId) async {
    _user = userId;
    current = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw != null) current = (jsonDecode(raw) as Map).cast<String, dynamic>();
    } catch (_) {}
    notifyListeners();
  }

  void close() {
    _user = null;
    current = null;
  }

  Future<void> _save() async {
    if (_user == null) return;
    final prefs = await SharedPreferences.getInstance();
    if (current == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, jsonEncode(current));
    }
    notifyListeners();
  }

  Future<void> start(double openingCash) async {
    final now = DateTime.now().toUtc().toIso8601String();
    current = {
      'id': newClientId(),
      'opened_at': now,
      'opening_cash': openingCash,
      'cash_sales': 0.0,
      'transfer_sales': 0.0,
      'bills': 0,
      'cash_in': 0.0,
      'cash_out': 0.0,
    };
    await _save();
    await Outbox.instance.add('shift_open', {
      'client_id': id,
      'opening_cash': openingCash,
      'opened_at': now,
      'device_tag': await deviceTag(),
    });
  }

  /// A sale made on this phone during the shift.
  Future<void> addSale(double cash, double transfer) async {
    if (current == null) return;
    current!['cash_sales'] = round2(_n('cash_sales') + cash);
    current!['transfer_sales'] = round2(_n('transfer_sales') + transfer);
    current!['bills'] = (current!['bills'] as num? ?? 0).toInt() + 1;
    await _save();
  }

  /// Cash given back to a customer during the shift (the database records
  /// the refund itself; this keeps the phone's own drawer count right).
  Future<void> addRefund(double cash) async {
    if (current == null || cash <= 0) return;
    current!['cash_refunds'] = round2(_n('cash_refunds') + cash);
    await _save();
  }

  Future<void> cash(String kind, double amount, String? note) async {
    if (current == null) return;
    current![kind == 'in' ? 'cash_in' : 'cash_out'] = round2(_n(kind == 'in' ? 'cash_in' : 'cash_out') + amount);
    await _save();
    await Outbox.instance.add('shift_cash', {
      'client_id': newClientId(),
      'shift_id': id,
      'kind': kind,
      'amount': amount,
      'note': note,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Closes the shift. Returns the summary: the database's when everything
  /// could be sent, otherwise this phone's own count (with 'local': true).
  Future<Map<String, dynamic>> finish(double counted, String? note) async {
    final local = {
      ...?current,
      'expected_cash': expectedCash,
      'counted_cash': counted,
      'difference': round2(counted - expectedCash),
      'closed_at': DateTime.now().toUtc().toIso8601String(),
      'local': true,
    };
    final payload = {'shift_id': id, 'counted_cash': counted, 'closed_at': local['closed_at'], 'note': note};
    current = null;
    await _save();
    await Outbox.instance.add('shift_close', payload);
    await Outbox.instance.send();
    if (Outbox.instance.isEmpty) {
      try {
        final r = await rpc('shift_close', {'p': payload}); // already closed: returns the saved summary
        return (r as Map).cast<String, dynamic>();
      } catch (_) {}
    }
    return local;
  }
}
