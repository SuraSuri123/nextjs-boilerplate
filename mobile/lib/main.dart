import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'api.dart';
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
          ? const Shell()
          : const Scaffold(
              body: Center(child: Text('แอปนี้ยังไม่ได้ตั้งค่าฐานข้อมูล', style: TextStyle(fontSize: 16))),
            ),
    );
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
            visited.contains(2) ? const SummaryScreen() : const SizedBox(),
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
                _navItem(2, Icons.bar_chart, 'สรุปรายได้'),
              ],
            ),
          ),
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
