// The only file that talks to the database, mirroring lib/api.ts of the website.
// Every write goes through the SQL functions in supabase/schema.sql, so the
// app and the website keep the same rules for stock and money.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'local_copies.dart';
import 'models.dart';
import 'net.dart';

export 'net.dart' show supabaseUrl, supabaseKey, sessionEnded, initAuth, netOnline, sessionUserId, isConnectionError;

/// Page on our website that shows the Cloudflare Turnstile bot check and hands
/// the token back to the app. Empty = sign in without it.
const captchaUrl = String.fromEnvironment('CAPTCHA_URL');

/// Staff sign in with a username; behind it is the email `username@staff.local`.
const staffDomain = 'staff.local';
const _bucket = 'product-images';
const _productCache = 'stock_products_v1';
const _deviceTagKey = 'device_tag';
const _receiptSeqKey = 'receipt_seq';
const _profileKey = 'profile_v1';

List<Map<String, dynamic>> _rows(Object? data) => ((data as List?) ?? const []).cast<Map<String, dynamic>>();

/// Error text a person can read: the database's own Thai message when there is one.
String errorText(Object e) {
  if (e is ApiError) return e.message;
  final s = e.toString();
  if (s.contains('SocketException') || s.contains('ClientException')) {
    return 'ต่ออินเทอร์เน็ตไม่ได้';
  }
  return s.replaceFirst('Exception: ', '');
}

// ---------------------------------------------------------------------
// Sign-in (v5): everyone signs in; the database checks every call.
// ---------------------------------------------------------------------

/// The signed-in person: shop and permissions. Set after sign-in.
Profile? me;

bool get signedIn => hasSession;

/// Loads who is signed in. Null = this account is not a member of a shop.
Future<Profile?> loadProfile() async {
  final r = await rpc('my_profile');
  me = r is Map<String, dynamic> ? Profile.fromJson(r) : null;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (me != null) {
      await prefs.setString(_profileKey, jsonEncode(r));
    } else {
      await prefs.remove(_profileKey);
    }
  } catch (_) {}
  if (me != null) unawaited(registerDevice());
  return me;
}

/// The profile loaded last time on this phone, so the app opens without
/// internet. Only for the account whose session is saved here.
Future<Profile?> savedProfile() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_profileKey);
    if (raw == null) return null;
    final p = Profile.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    if (p.userId != sessionUserId) return null;
    return me = p;
  } catch (_) {
    return null;
  }
}

Future<Profile> signIn(String login, String pin, {String? captchaToken}) async {
  final id = login.trim().toLowerCase();
  final email = id.contains('@') ? id : '$id@$staffDomain';
  try {
    await signInWithPassword(email, pin, captchaToken: captchaToken);
  } on ApiError catch (e) {
    final m = '${e.code} ${e.message}'.toLowerCase();
    if (m.contains('invalid')) throw Exception('ชื่อผู้ใช้หรือ PIN ไม่ถูกต้อง');
    if (m.contains('banned')) throw Exception('บัญชีนี้ถูกปิดแล้ว');
    if (m.contains('captcha')) throw Exception('ยืนยันว่าไม่ใช่บอทไม่ผ่าน ลองอีกครั้ง');
    if (e.status == 429) throw Exception('ลองเข้าสู่ระบบบ่อยเกินไป รอสักครู่แล้วลองใหม่');
    rethrow;
  }
  final p = await loadProfile();
  if (p == null) {
    await signOut();
    throw Exception('บัญชีนี้ยังไม่ได้รับสิทธิ์ใช้งานร้าน');
  }
  return p;
}

Future<void> signOut() async {
  final user = me?.userId ?? sessionUserId;
  me = null;
  reportBranch = null;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_productCache);
    await prefs.remove(_profileKey);
    LocalCopies.instance.close();
    if (user != null) await LocalCopies.instance.forget(user);
  } catch (_) {}
  await signOutSession();
}

/// Active products, shared by the sell and stock screens.
/// Starts from the copy saved on the phone so the first screen is instant.
class ProductStore extends ChangeNotifier {
  List<Product> products = const [];
  bool loading = true;
  String? error;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_productCache);
      if (raw != null) {
        products = (jsonDecode(raw) as List).map((e) => Product.fromJson(e as Map<String, dynamic>)).toList();
        loading = false;
        notifyListeners();
      }
    } catch (_) {
      // a broken cache only costs the instant first screen
    }
    await refresh();
  }

  Future<void> refresh() async {
    try {
      final data = await rpc('list_products', {'p_active': true});
      products = _rows(data).map(Product.fromJson).toList();
      error = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_productCache, jsonEncode(products.map((p) => p.toJson()).toList()));
    } catch (e) {
      // Without internet the copy on the phone is what we have; the offline
      // band already says so. Other errors (and an empty copy) are shown.
      error = isConnectionError(e) && products.isNotEmpty ? null : errorText(e);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Takes a sale made offline out of the stock shown on this phone, until
  /// the next load from the database brings the real numbers.
  Future<void> applyLocalSale(Map<int, double> sold) async {
    products = [for (final p in products) sold.containsKey(p.id) && p.trackStock ? p.withStock(p.stock - sold[p.id]!) : p];
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_productCache, jsonEncode(products.map((p) => p.toJson()).toList()));
    } catch (_) {}
  }

  /// The product with this barcode (or, failing that, this SKU), if any.
  Product? byCode(String code) {
    final c = code.trim().toLowerCase();
    if (c.isEmpty) return null;
    for (final p in products) {
      if ((p.barcode ?? '').toLowerCase() == c) return p;
    }
    for (final p in products) {
      if ((p.sku ?? '').toLowerCase() == c) return p;
    }
    return null;
  }

  List<String> get categories {
    final s = products.map((p) => p.category).toSet().toList()..sort();
    return s;
  }
}

Future<List<Product>> listHiddenProducts() async {
  final data = await rpc('list_products', {'p_active': false});
  return _rows(data).map(Product.fromJson).toList();
}

Future<int> saveProduct({
  int? id,
  required String name,
  required String category,
  required String unit,
  required double price,
  required double cost,
  required double lowAt,
  String? sku,
  double initialStock = 0,
  bool? vatExempt,
  Map<String, dynamic>? extra,
}) async {
  final r = await rpc('save_product', {
    'p_product_id': id,
    'p_name': name,
    'p_category': category,
    'p_unit': unit,
    'p_price': price,
    'p_cost_price': cost,
    'p_low_stock_at': lowAt,
    'p_sku': sku,
    'p_initial_stock': initialStock,
    'p_vat_exempt': ?vatExempt,
    // v9: barcode, track_stock, mode, color, shape
    'p_extra': ?extra,
  });
  return i(r);
}

Future<void> archiveProduct(int id) => rpc('archive_product', {'p_product_id': id});
Future<void> restoreProduct(int id) => rpc('restore_product', {'p_product_id': id});

Future<int> renameCategory(String from, String to) async =>
    i(await rpc('rename_category', {'p_old': from, 'p_new': to}));

Future<void> receiveStock(int id, double qty, double? unitCost, String? note) =>
    rpc('receive_stock', {'p_product_id': id, 'p_quantity': qty, 'p_unit_cost': unitCost, 'p_note': note});

Future<void> adjustStock(int id, double counted, String? note) =>
    rpc('adjust_stock', {'p_product_id': id, 'p_counted': counted, 'p_note': note});

Future<void> removeStock(int id, double qty, String reason, String? note) =>
    rpc('remove_stock', {'p_product_id': id, 'p_quantity': qty, 'p_reason': reason, 'p_note': note});

/// lines: product_id, quantity, unit_cost (null = keep cost)
Future<int> receiveStockBatch(List<Map<String, dynamic>> lines, String? note) async =>
    i(await rpc('receive_stock_batch', {'p_items': lines, 'p_note': note}));

/// Short random tag for this phone, made once: the first part of every
/// receipt number it prints (no 0/O or 1/I, which look alike on paper).
Future<String> deviceTag() async {
  final prefs = await SharedPreferences.getInstance();
  var tag = prefs.getString(_deviceTagKey);
  if (tag == null) {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final r = Random.secure();
    tag = List.generate(4, (_) => chars[r.nextInt(chars.length)]).join();
    await prefs.setString(_deviceTagKey, tag);
  }
  return tag;
}

/// Tells the shop this phone sells, so the owner can give it its machine
/// number on the website. Best effort: selling works without it.
Future<void> registerDevice() async {
  try {
    await rpc('register_device', {'p_tag': await deviceTag()});
  } catch (_) {}
}

/// Next receipt number of this phone, e.g. K7Q2-000124. A number is used up
/// even when saving fails, so there can be gaps but never two bills with one number.
Future<String> nextReceiptNo() async {
  final prefs = await SharedPreferences.getInstance();
  final n = (prefs.getInt(_receiptSeqKey) ?? 0) + 1;
  await prefs.setInt(_receiptSeqKey, n);
  return '${await deviceTag()}-${n.toString().padLeft(6, '0')}';
}

/// Random UUID (v4) for a bill, so sending it twice saves it once.
String newClientId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Saves one bill. pay: cash, transfer or mixed (transfer = the part paid by transfer).
/// Returns the bill as the database saved it, ready to show as a receipt.
Future<Sale> checkoutSale({
  required List<Map<String, dynamic>> items,
  required String pay,
  double discount = 0,
  double transfer = 0,
  double? cashReceived,
  String? clientId,
  String? receiptNo,
}) async {
  final r = await rpc('checkout_sale', {
    'p_sale': {
      'items': items,
      'pay': pay,
      'discount': discount,
      if (pay == 'mixed') 'transfer': transfer,
      'cash_received': ?cashReceived,
      'client_id': clientId ?? newClientId(),
      'receipt_no': receiptNo ?? await nextReceiptNo(),
    },
  });
  return Sale.fromJson((r as Map).cast<String, dynamic>());
}

/// Sends one bill (see checkout_sale in schema.sql). Throws on failure.
/// The saved bill is also kept on this phone (see [keepBill]).
Future<Sale> sendSale(Map<String, dynamic> sale) async {
  final r = (await rpc('checkout_sale', {'p_sale': sale}) as Map).cast<String, dynamic>();
  keepBill(r);
  return Sale.fromJson(r);
}

/// Keeps a bill this phone made (receipt JSON) for the offline lists.
void keepBill(Map<String, dynamic> receipt) {
  final at = receipt['sale_date'] as String?;
  LocalCopies.instance.keepBill(
    receipt,
    day: at == null ? todayTH() : thaiDayOf(at),
    oldestDay: addDays(todayTH(), 1 - LocalCopies.journalDays),
  );
}

/// A list from the database. [savedAt] is set when the internet was gone and
/// this is the copy kept on the phone from that time.
class Fetched<T> {
  final List<T> rows;
  final DateTime? savedAt;
  const Fetched(this.rows, [this.savedAt]);
  bool get fromPhone => savedAt != null;
}

/// Calls [fn]; keeps the answer on the phone under [key]. Without internet,
/// gives the kept answer instead (or throws when there is none).
Future<Fetched<Map<String, dynamic>>> _cached(String key, String fn, Map<String, Object?> params) async {
  try {
    final data = await rpc(fn, params);
    unawaited(LocalCopies.instance.put(key, data));
    return Fetched(_rows(data));
  } catch (e) {
    if (!isConnectionError(e)) rethrow;
    final s = await LocalCopies.instance.get(key);
    if (s == null) rethrow;
    return Fetched(_rows(s.data), s.at);
  }
}

/// One Thai day's bills as receipts, newest first (for reprinting). Without
/// internet: the copy kept on the phone. Bills this phone made are added in
/// [mergeOwnBills].
Future<Fetched<Sale>> receiptsOfDay(String day) async {
  final f = await _cached('receipts_$day', 'receipts_of_day', {'p_day': day});
  return Fetched(f.rows.map(Sale.fromJson).toList(), f.savedAt);
}

/// The shop's name and receipt text (owner only; set on the website too).
Future<void> saveStoreSettings(Map<String, String?> s) => rpc('save_store_settings', {'p': s});

Future<void> voidSale(int saleId) => rpc('void_sale', {'p_sale_id': saleId});

/// Gives back some or all of a bill (v9). [items]: quantity by sale_item_id;
/// null = everything not yet given back. Needs the internet.
/// Returns the bill with its refunds.
Future<Sale> refundSale({
  required int saleId,
  Map<int, double>? items,
  required String pay,
  String? reason,
  required String clientId,
  String? shiftId,
}) async {
  final r = await rpc('refund_sale', {
    'p': {
      'sale_id': saleId,
      if (items != null) 'items': [for (final e in items.entries) {'sale_item_id': e.key, 'quantity': e.value}],
      'pay': pay,
      'reason': ?reason,
      'client_id': clientId,
      'shift_id': ?shiftId,
    },
  });
  final j = (r as Map).cast<String, dynamic>();
  keepBill(j);
  return Sale.fromJson(j);
}

// ---------------------------------------------------------------------
// Branches (v10). Selling, stock and history are always this person's own
// branch. The owner and main-branch staff can pick which branch the
// summary tab shows: null = their own, 0 = every branch together.
// ---------------------------------------------------------------------

int? reportBranch;

Map<String, Object?> get _reportBranchParam => reportBranch == null ? const {} : {'p_branch': reportBranch};
String get _reportBranchKey => reportBranch == null ? '' : '_b$reportBranch';

/// The shop's branches this person may see (only their own for branch staff).
Future<List<Branch>> branchList() async {
  final data = await rpc('branch_list');
  return _rows(data).map(Branch.fromJson).where((b) => b.isActive).toList();
}

/// Sales of one Thai day, newest first.
Future<Fetched<Sale>> salesOfDay(String day) async {
  final f = await _cached('sales_$day$_reportBranchKey', 'sales_of_day', {'p_day': day, ..._reportBranchParam});
  return Fetched(f.rows.map(Sale.fromJson).toList(), f.savedAt);
}

Future<Fetched<SummaryRow>> incomeSummary(String from, String to, String group) async {
  final f = await _cached('income_${from}_${to}_$group$_reportBranchKey', 'income_summary', {
    'p_from': from,
    'p_to': to,
    'p_group': group,
    ..._reportBranchParam,
  });
  return Fetched(f.rows.map(SummaryRow.fromJson).toList(), f.savedAt);
}

/// Stock movements, newest first. Dates are Thai days, inclusive.
Future<Fetched<StockMove>> listMoves(String from, String to, {List<String>? reasons, int limit = 300}) async {
  final rs = (reasons == null || reasons.isEmpty) ? null : reasons;
  final f = await _cached('moves_${from}_${to}_${rs?.join('.') ?? 'all'}', 'list_moves', {
    'p_from': from,
    'p_to': to,
    'p_product_id': null,
    'p_reasons': rs,
    'p_limit': limit,
  });
  return Fetched(f.rows.map(StockMove.fromJson).toList(), f.savedAt);
}

/// One product's history. Not kept on the phone (there would be one copy per
/// product, pushing out the day's bills); sales not sent yet are added on screen.
Future<Fetched<StockMove>> productMoves(int productId, {int limit = 50}) async {
  final data = await rpc('product_moves', {'p_product_id': productId, 'p_limit': limit});
  return Fetched(_rows(data).map(StockMove.fromJson).toList());
}

Future<List<StockReportRow>> stockReport(String from, String to) async {
  final data = await rpc('stock_report', {'p_from': from, 'p_to': to});
  return _rows(data).map(StockReportRow.fromJson).toList();
}

Future<List<ProductSalesRow>> productSales(String from, String to) async {
  final data = await rpc('product_sales', {'p_from': from, 'p_to': to, ..._reportBranchParam});
  return _rows(data).map(ProductSalesRow.fromJson).toList();
}

// ---------------------------------------------------------------------
// Product photos: Supabase Storage, public bucket "product-images".
// The picker already shrinks photos to 480px on the phone (always JPEG, quality 78).
// ---------------------------------------------------------------------

String? _imagePath(String? url) {
  if (url == null) return null;
  const mark = '/storage/v1/object/public/$_bucket/';
  final at = url.indexOf(mark);
  return at < 0 ? null : Uri.decodeComponent(url.substring(at + mark.length));
}

Future<String> setProductImage(int productId, Uint8List image, String? oldUrl) async {
  final path = 's${me!.storeId}/p$productId/${DateTime.now().millisecondsSinceEpoch}.jpg';
  await uploadFile(_bucket, path, image, 'image/jpeg');
  final url = publicUrl(_bucket, path);
  await rpc('set_product_image', {'p_product_id': productId, 'p_image_url': url});
  final old = _imagePath(oldUrl);
  if (old != null) {
    try {
      await removeFiles(_bucket, [old]); // best effort: a leftover file only costs space
    } catch (_) {}
  }
  return url;
}

Future<void> removeProductImage(int productId, String? oldUrl) async {
  await rpc('set_product_image', {'p_product_id': productId, 'p_image_url': null});
  final old = _imagePath(oldUrl);
  if (old != null) {
    try {
      await removeFiles(_bucket, [old]);
    } catch (_) {}
  }
}
