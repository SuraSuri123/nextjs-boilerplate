import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'dart:async';

import 'api.dart';
import 'screens/login.dart';
import 'screens/sell.dart';
import 'screens/stock.dart';
import 'screens/summary.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.white,
      statusBarIconBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.white,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );
  final configured = supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
  if (configured) {
    await Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
  }
  runApp(StockApp(configured: configured));
}

class StockApp extends StatelessWidget {
  final bool configured;
  const StockApp({super.key, required this.configured});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'สต็อกร้าน',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: configured
          ? const Gate()
          : const Scaffold(
              body: Center(child: Text('แอปนี้ยังไม่ได้ตั้งค่าฐานข้อมูล', style: TextStyle(fontSize: 16))),
            ),
    );
  }
}

/// Signed in → the shop; otherwise the sign-in screen. Switching an account
/// off in the back office ends its session here at the next request.
class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool ready = false;
  StreamSubscription<bool>? sub;

  @override
  void initState() {
    super.initState();
    sub = sessionEnded.listen((_) {
      me = null;
      if (mounted) setState(() {});
    });
    _start();
  }

  Future<void> _start() async {
    if (signedIn) {
      try {
        if (await loadProfile() == null) await signOut();
      } catch (_) {
        // offline: keep the session; screens show their own errors
      }
    }
    if (mounted) setState(() => ready = true);
  }

  @override
  void dispose() {
    sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!ready) return const Scaffold(body: SizedBox());
    if (!signedIn || me == null) {
      return LoginScreen(onSignedIn: () => setState(() {}));
    }
    return Shell(key: ValueKey(me!.userId));
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  final store = ProductStore();
  int tab = 0;
  final visited = {0};

  @override
  void initState() {
    super.initState();
    store.init();
  }

  @override
  void dispose() {
    store.dispose();
    super.dispose();
  }

  void go(int t) {
    setState(() {
      tab = t;
      visited.add(t);
    });
    // Coming back to sell or stock: pick up changes made on another phone.
    if (t != 2) store.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: IndexedStack(
          index: tab,
          children: [
            SellScreen(store: store),
            visited.contains(1) ? StockSection(store: store) : const SizedBox(),
            visited.contains(2) && me!.canViewReports ? const SummaryScreen() : const SizedBox(),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          border: Border(top: BorderSide(color: line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                _navItem(0, Icons.shopping_cart_outlined, 'ขาย'),
                _navItem(1, Icons.inventory_2_outlined, 'สต็อก'),
                if (me!.canViewReports) _navItem(2, Icons.bar_chart, 'สรุปรายได้'),
                _accountItem(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Who is signed in, and the way out.
  Widget _accountItem() {
    return Expanded(
      child: InkWell(
        onTap: () => openSheet(
          context,
          (c) => SheetFrame(
            title: me!.displayName,
            body: Text(
              '${me!.storeName} · ${me!.isOwner ? 'เจ้าของ' : 'พนักงาน'} · ${me!.username}',
              style: const TextStyle(color: muted),
            ),
            footer: OutlinedButton(
              onPressed: () async {
                Navigator.pop(c);
                await signOut();
              },
              child: const Text('ออกจากระบบ'),
            ),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.person_outline, color: muted, size: 26),
            const SizedBox(height: 2),
            Text(
              me!.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: muted, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }

  Widget _navItem(int t, IconData icon, String label) {
    final on = tab == t;
    final color = on ? brand : muted;
    return Expanded(
      child: InkWell(
        onTap: () => go(t),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: 26),
            const SizedBox(height: 2),
            Text(
              label,
              style: TextStyle(fontSize: 12, color: color, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}
