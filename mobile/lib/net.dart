// Plain HTTPS calls to Supabase: sign-in (Auth), SQL functions (PostgREST)
// and photo files (Storage). Replaces the supabase_flutter package, which
// pulled in realtime, deep links and more that this app never uses.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseKey = String.fromEnvironment('SUPABASE_KEY');

const _sessionKey = 'auth_session_v1';
const _timeout = Duration(seconds: 20);

/// An error from the server, with the message a person can read.
class ApiError implements Exception {
  final int status;
  final String message;
  final String? code;
  const ApiError(this.status, this.message, [this.code]);
  @override
  String toString() => message;
}

class _Session {
  final String access;
  final String refresh;
  final int expiresAt; // seconds since epoch
  final String userId;
  const _Session(this.access, this.refresh, this.expiresAt, this.userId);

  factory _Session.fromAuth(Map<String, dynamic> j) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return _Session(
      j['access_token'] as String,
      j['refresh_token'] as String,
      (j['expires_at'] as num?)?.toInt() ?? now + ((j['expires_in'] as num?)?.toInt() ?? 3600),
      ((j['user'] as Map?)?['id'] ?? '') as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'access_token': access,
    'refresh_token': refresh,
    'expires_at': expiresAt,
    'user': {'id': userId},
  };
}

final _client = http.Client();
_Session? _session;
Future<void>? _refreshing;
final _ended = StreamController<bool>.broadcast();

/// Fires when the session ends: signed out, or the account was switched off.
Stream<bool> get sessionEnded => _ended.stream;

bool get hasSession => _session != null;

/// The account whose session is saved on this phone.
String? get sessionUserId => _session?.userId;

/// Reads the saved session. Call once before runApp.
Future<void> initAuth() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_sessionKey);
    if (raw != null) _session = _Session.fromAuth(jsonDecode(raw) as Map<String, dynamic>);
  } catch (_) {
    _session = null;
  }
}

Future<void> _save(_Session? s) async {
  _session = s;
  final prefs = await SharedPreferences.getInstance();
  if (s == null) {
    await prefs.remove(_sessionKey);
  } else {
    await prefs.setString(_sessionKey, jsonEncode(s.toJson()));
  }
}

Future<void> _end() async {
  if (_session == null) return;
  await _save(null);
  _ended.add(true);
}

Map<String, String> _headers(String? token, {String type = 'application/json'}) => {
  'apikey': supabaseKey,
  'Authorization': 'Bearer ${token ?? supabaseKey}',
  'Content-Type': type,
};

Object? _decode(http.Response r) {
  if (r.body.isEmpty) return null;
  try {
    return jsonDecode(utf8.decode(r.bodyBytes));
  } catch (_) {
    return r.body;
  }
}

ApiError _error(http.Response r) {
  final b = _decode(r);
  if (b is Map) {
    final msg = b['message'] ?? b['msg'] ?? b['error_description'] ?? b['error'];
    final code = b['error_code'] ?? b['code'];
    return ApiError(r.statusCode, '${msg ?? 'เกิดข้อผิดพลาด (${r.statusCode})'}', code?.toString());
  }
  return ApiError(r.statusCode, 'เกิดข้อผิดพลาด (${r.statusCode})');
}

Future<void> _refresh() async {
  final s = _session;
  if (s == null) return;
  final r = await _client
      .post(
        Uri.parse('$supabaseUrl/auth/v1/token?grant_type=refresh_token'),
        headers: _headers(null),
        body: jsonEncode({'refresh_token': s.refresh}),
      )
      .timeout(_timeout);
  if (r.statusCode == 200) {
    await _save(_Session.fromAuth(_decode(r) as Map<String, dynamic>));
  } else if (r.statusCode >= 400 && r.statusCode < 500) {
    await _end(); // refresh token revoked or account switched off
    throw const ApiError(401, 'กรุณาเข้าสู่ระบบใหม่');
  } else {
    throw _error(r);
  }
}

/// A valid access token, refreshed a minute before it runs out.
Future<String?> _token() async {
  final s = _session;
  if (s == null) return null;
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  if (s.expiresAt - 60 > now) return s.access;
  await (_refreshing ??= _refresh().whenComplete(() => _refreshing = null));
  return _session?.access;
}

/// True while calls reach the server. Set by every call: false after one
/// failed for lack of internet, true again after one got an answer.
final netOnline = ValueNotifier<bool>(true);

/// The call never got an answer: no internet, no route to the server, or it
/// took too long. (A refusal from the server is an ApiError instead.)
bool isConnectionError(Object e) =>
    e is http.ClientException ||
    e is TimeoutException ||
    e.toString().contains('SocketException') ||
    e.toString().contains('HandshakeException') ||
    e.toString().contains('TlsException') ||
    (e is ApiError && e.status >= 502 && e.status <= 504);

Future<http.Response> _send(Future<http.Response> Function(String? token) call) async {
  try {
    var r = await call(await _token()).timeout(_timeout);
    if (r.statusCode == 401 && _session != null) {
      await (_refreshing ??= _refresh().whenComplete(() => _refreshing = null));
      r = await call(_session?.access).timeout(_timeout);
    }
    netOnline.value = r.statusCode < 502 || r.statusCode > 504;
    return r;
  } catch (e) {
    if (isConnectionError(e)) netOnline.value = false;
    rethrow;
  }
}

/// Calls one SQL function in supabase/schema.sql.
Future<Object?> rpc(String name, [Map<String, Object?> params = const {}]) async {
  final r = await _send(
    (t) => _client.post(Uri.parse('$supabaseUrl/rest/v1/rpc/$name'), headers: _headers(t), body: jsonEncode(params)),
  );
  if (r.statusCode >= 300) throw _error(r);
  return _decode(r);
}

/// Signs in with email and password (staff: the PIN). Throws ApiError.
Future<void> signInWithPassword(String email, String password, {String? captchaToken}) async {
  final r = await _client
      .post(
        Uri.parse('$supabaseUrl/auth/v1/token?grant_type=password'),
        headers: _headers(null),
        body: jsonEncode({
          'email': email,
          'password': password,
          if (captchaToken != null) 'gotrue_meta_security': {'captcha_token': captchaToken},
        }),
      )
      .timeout(_timeout);
  if (r.statusCode != 200) throw _error(r);
  await _save(_Session.fromAuth(_decode(r) as Map<String, dynamic>));
}

/// Ends the session here and on the server (best effort when offline).
Future<void> signOutSession() async {
  final s = _session;
  if (s == null) return;
  try {
    await _client
        .post(Uri.parse('$supabaseUrl/auth/v1/logout?scope=local'), headers: _headers(s.access))
        .timeout(const Duration(seconds: 5));
  } catch (_) {
    // offline: the local session is cleared anyway
  }
  await _end();
}

String publicUrl(String bucket, String path) => '$supabaseUrl/storage/v1/object/public/$bucket/$path';

Future<void> uploadFile(String bucket, String path, Uint8List bytes, String contentType) async {
  final r = await _send(
    (t) => _client.post(
      Uri.parse('$supabaseUrl/storage/v1/object/$bucket/$path'),
      headers: {
        ..._headers(t, type: contentType),
        'cache-control': 'max-age=31536000',
        'x-upsert': 'false',
      },
      body: bytes,
    ),
  );
  if (r.statusCode >= 300) throw _error(r);
}

Future<void> removeFiles(String bucket, List<String> paths) async {
  final r = await _send(
    (t) => _client.delete(
      Uri.parse('$supabaseUrl/storage/v1/object/$bucket'),
      headers: _headers(t),
      body: jsonEncode({'prefixes': paths}),
    ),
  );
  if (r.statusCode >= 300) throw _error(r);
}
