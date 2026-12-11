// The only file that talks to the database, mirroring lib/api.ts of the website.
// Every write goes through the SQL functions in supabase/schema.sql, so the
// app and the website keep the same rules for stock and money.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'models.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY');

/// Page on our website that shows the Cloudflare Turnstile bot check and hands
/// the token back to the app. Empty = sign in without it.
const captchaUrl = String.fromEnvironment('CAPTCHA_URL');

/// Staff sign in with a username; behind it is the email `username@staff.local`.
const staffDomain = 'staff.local';
const _bucket = 'product-images';
const _productCache = 'stock_products_v1';

SupabaseClient get _db => Supabase.instance.client;

List<Map<String, dynamic>> _rows(Object? data) => ((data as List?) ?? const []).cast<Map<String, dynamic>>();

/// Error text a person can read: the database's own Thai message when there is one.
String errorText(Object e) {
  if (e is PostgrestException) return e.message;
  if (e is StorageException) return e.message;
  if (e is AuthException) return e.message;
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

bool get signedIn => _db.auth.currentSession != null;

/// Loads who is signed in. Null = this account is not a member of a shop.
Future<Profile?> loadProfile() async {
  final r = await _db.rpc('my_profile');
  me = r is Map<String, dynamic> ? Profile.fromJson(r) : null;
  return me;
}

Future<Profile> signIn(String login, String pin, {String? captchaToken}) async {
  final id = login.trim().toLowerCase();
  final email = id.contains('@') ? id : '$id@$staffDomain';
  try {
    await _db.auth.signInWithPassword(email: email, password: pin, captchaToken: captchaToken);
  } on AuthException catch (e) {
    if (e.message.toLowerCase().contains('invalid')) throw Exception('ชื่อผู้ใช้หรือ PIN ไม่ถูกต้อง');
    if (e.message.toLowerCase().contains('banned')) throw Exception('บัญชีนี้ถูกปิดแล้ว');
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
  me = null;
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_productCache);
  } catch (_) {}
  try {
    await _db.auth.signOut();
  } catch (_) {
    // offline: the local session is cleared anyway
  }
}

/// Fires when the session ends (signed out, or the account was switched off).
Stream<bool> get sessionEnded =>
    _db.auth.onAuthStateChange.where((s) => s.event == AuthChangeEvent.signedOut).map((_) => true);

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
      final data = await _db.rpc('list_products', params: {'p_active': true});
      products = _rows(data).map(Product.fromJson).toList();
      error = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_productCache, jsonEncode(products.map((p) => p.toJson()).toList()));
    } catch (e) {
      error = errorText(e);
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  List<String> get categories {
    final s = products.map((p) => p.category).toSet().toList()..sort();
    return s;
  }
}

Future<List<Product>> listHiddenProducts() async {
  final data = await _db.rpc('list_products', params: {'p_active': false});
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
}) async {
  final r = await _db.rpc(
    'save_product',
    params: {
      'p_product_id': id,
      'p_name': name,
      'p_category': category,
      'p_unit': unit,
      'p_price': price,
      'p_cost_price': cost,
      'p_low_stock_at': lowAt,
      'p_sku': sku,
      'p_initial_stock': initialStock,
    },
  );
  return i(r);
}

Future<void> archiveProduct(int id) => _db.rpc('archive_product', params: {'p_product_id': id});
Future<void> restoreProduct(int id) => _db.rpc('restore_product', params: {'p_product_id': id});

Future<int> renameCategory(String from, String to) async =>
    i(await _db.rpc('rename_category', params: {'p_old': from, 'p_new': to}));

Future<void> receiveStock(int id, double qty, double? unitCost, String? note) =>
    _db.rpc('receive_stock', params: {'p_product_id': id, 'p_quantity': qty, 'p_unit_cost': unitCost, 'p_note': note});

Future<void> adjustStock(int id, double counted, String? note) =>
    _db.rpc('adjust_stock', params: {'p_product_id': id, 'p_counted': counted, 'p_note': note});

Future<void> removeStock(int id, double qty, String reason, String? note) =>
    _db.rpc('remove_stock', params: {'p_product_id': id, 'p_quantity': qty, 'p_reason': reason, 'p_note': note});

/// lines: product_id, quantity, unit_cost (null = keep cost)
Future<int> receiveStockBatch(List<Map<String, dynamic>> lines, String? note) async =>
    i(await _db.rpc('receive_stock_batch', params: {'p_items': lines, 'p_note': note}));

/// Returns the bill total the database worked out.
Future<double> checkout(List<Map<String, dynamic>> items, String payment, double discount) async {
  final r = await _db.rpc(
    'process_checkout',
    params: {'p_items': items, 'p_payment_method': payment, 'p_discount_amount': discount},
  );
  final row = r is List ? (r.isEmpty ? null : r.first) : r;
  return row is Map ? n(row['total_amount']) : 0;
}

Future<void> voidSale(int saleId) => _db.rpc('void_sale', params: {'p_sale_id': saleId});

/// Sales of one Thai day, newest first.
Future<List<Sale>> salesOfDay(String day) async {
  final data = await _db.rpc('sales_of_day', params: {'p_day': day});
  return _rows(data).map(Sale.fromJson).toList();
}

Future<List<SummaryRow>> incomeSummary(String from, String to, String group) async {
  final data = await _db.rpc('income_summary', params: {'p_from': from, 'p_to': to, 'p_group': group});
  return _rows(data).map(SummaryRow.fromJson).toList();
}

/// Stock movements, newest first. Dates are Thai days, inclusive.
Future<List<StockMove>> listMoves(String from, String to, {List<String>? reasons, int limit = 300}) async {
  final data = await _db.rpc(
    'list_moves',
    params: {
      'p_from': from,
      'p_to': to,
      'p_product_id': null,
      'p_reasons': (reasons == null || reasons.isEmpty) ? null : reasons,
      'p_limit': limit,
    },
  );
  return _rows(data).map(StockMove.fromJson).toList();
}

Future<List<StockMove>> productMoves(int productId, {int limit = 50}) async {
  final data = await _db.rpc('product_moves', params: {'p_product_id': productId, 'p_limit': limit});
  return _rows(data).map(StockMove.fromJson).toList();
}

Future<List<StockReportRow>> stockReport(String from, String to) async {
  final data = await _db.rpc('stock_report', params: {'p_from': from, 'p_to': to});
  return _rows(data).map(StockReportRow.fromJson).toList();
}

Future<List<ProductSalesRow>> productSales(String from, String to) async {
  final data = await _db.rpc('product_sales', params: {'p_from': from, 'p_to': to});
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
  final store = _db.storage.from(_bucket);
  final path = 's${me!.storeId}/p$productId/${DateTime.now().millisecondsSinceEpoch}.jpg';
  await store.uploadBinary(
    path,
    image,
    fileOptions: const FileOptions(contentType: 'image/jpeg', cacheControl: '31536000'),
  );
  final url = store.getPublicUrl(path);
  await _db.rpc('set_product_image', params: {'p_product_id': productId, 'p_image_url': url});
  final old = _imagePath(oldUrl);
  if (old != null) {
    try {
      await store.remove([old]); // best effort: a leftover file only costs space
    } catch (_) {}
  }
  return url;
}

Future<void> removeProductImage(int productId, String? oldUrl) async {
  await _db.rpc('set_product_image', params: {'p_product_id': productId, 'p_image_url': null});
  final old = _imagePath(oldUrl);
  if (old != null) {
    try {
      await _db.storage.from(_bucket).remove([old]);
    } catch (_) {}
  }
}
