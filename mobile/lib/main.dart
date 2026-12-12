import 'package:material_ui/material_ui.dart';

import 'dart:async';

import 'api.dart';
import 'outbox.dart';
import 'layout.dart';
import 'local_copies.dart';
import 'looks.dart';
import 'shift.dart';
import 'screens/login.dart';
import 'screens/sell.dart';
import 'screens/stock.dart';
import 'screens/summary.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Looks.instance.init();
  final configured = supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
  if (configured) {
    await initAuth();
  }
  runApp(StockApp(configured: configured));
}

class StockApp extends StatefulWidget {
  final bool configured;
  const StockApp({super.key, required this.configured});
  @override
  State<StockApp> createState() => _StockAppState();
}

class _StockAppState extends State<StockApp> {
  bool get configured => widget.configured;

  @override
  void initState() {
    super.initState();
    Looks.instance.addListener(_changed);
  }

  @override
  void dispose() {
    Looks.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    setState(() {});
    // after this frame the theme is new; redraw the screens that read colours directly
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) redrawAll(context);
    });
  }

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
      // the account was switched off (or signed out): nothing of it stays here
      final user = me?.userId;
      if (user != null) LocalCopies.instance.forget(user);
      me = null;
      if (mounted) setState(() {});
    });
    _start();
  }

  Future<void> _start() async {
    if (signedIn) {
      try {
        if (await loadProfile() == null) await signOut();
      } catch (e) {
        // offline: keep the session and open with the profile kept on the
        // phone last time; screens show their own errors
        if (isConnectionError(e)) await savedProfile();
      }
    }
    await _openCopies();
    if (mounted) setState(() => ready = true);
  }

  Future<void> _openCopies() async {
    if (me != null) await LocalCopies.instance.open(me!.userId);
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
      return LoginScreen(
        onSignedIn: () async {
          await _openCopies();
          if (mounted) setState(() {});
        },
      );
    }
    return Shell(key: ValueKey(me!.userId));
  }
}

class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  final store = ProductStore();
  int tab = 0;

  /// The tab pages move between two layouts when the screen turns (bottom
  /// tabs under 600px, side tabs above): this key keeps them alive, cart and
  /// all, instead of building them anew.
  final pagesKey = GlobalKey();
  final visited = {0};

  @override
  void initState() {
    super.initState();
    store.init();
    Outbox.instance.onSent = () {
      store.refresh();
      _refreshProfile();
    };
    Outbox.instance.open(me!.userId);
    ShiftStore.instance.open(me!.userId);
    WidgetsBinding.instance.addObserver(this);
  }

  // Back at the front: pick up shop settings the owner changed meanwhile
  // (VAT, tax invoice mode, machine numbers), which go on every bill.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshProfile();
      Outbox.instance.check();
    }
  }

  Future<void> _refreshProfile() async {
    final old = me;
    try {
      if (await loadProfile() == null) me = old; // removed from the shop: the next sign-in check handles it
    } catch (_) {
      me = old; // offline: keep what we have
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    Outbox.instance.close();
    ShiftStore.instance.close();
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
    final pages = Column(
      children: [
        const OfflineBar(),
        Expanded(
          child: IndexedStack(
            key: pagesKey,
            index: tab,
            children: [
              SellScreen(store: store),
              visited.contains(1) ? Readable(child: StockSection(store: store)) : const SizedBox(),
              visited.contains(2) && me!.canViewReports ? Readable(child: SummaryScreen()) : const SizedBox(),
            ],
          ),
        ),
      ],
    );
    // Tablets and phones on their side: tabs down the left, so the screen's
    // height goes to the products.
    if (useRail(context)) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              Container(
                width: 88,
                decoration: BoxDecoration(
                  border: Border(right: BorderSide(color: line)),
                ),
                // Scrolls when short (a phone on its side with the keyboard up).
                child: CustomScrollView(
                  slivers: [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Column(
                        children: [
                          _navItem(0, 'ขาย', side: true),
                          _navItem(1, 'สต็อก', side: true),
                          if (me!.canViewReports) _navItem(2, 'สรุป', side: true),
                          const Spacer(),
                          SizedBox(height: 64, child: _accountItem(side: true)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: pages),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(bottom: false, child: pages),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: paper,
          border: Border(top: BorderSide(color: line)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 60,
            child: Row(
              children: [
                _navItem(0, 'ขาย'),
                _navItem(1, 'สต็อก'),
                if (me!.canViewReports) _navItem(2, 'สรุป'),
                _accountItem(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Who is signed in, and the way out.
  Widget _accountItem({bool side = false}) {
    final item = InkWell(
      onTap: () => openSheet(
        context,
        (c) => SheetFrame(
          title: me!.displayName,
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                [
                  me!.storeName,
                  if (me!.branchName.isNotEmpty) me!.branchName,
                  me!.isOwner ? 'เจ้าของ' : 'พนักงาน',
                  me!.username,
                ].join(' · '),
                style: TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
              const Text('หน้าจอ', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              ListenableBuilder(
                listenable: Looks.instance,
                builder: (_, _) => ChoiceGrid<String>(
                  columns: 3,
                  items: [for (final e in lookLabels.entries) (e.key, e.value)],
                  selected: Looks.instance.choice,
                  color: brand,
                  onTap: Looks.instance.choose,
                ),
              ),
            ],
          ),
          footer: Outbox.instance.pending.isNotEmpty || Outbox.instance.salesInFlight > 0
              ? Text(
                  'ยังมีรายการรอส่งเข้าระบบ ต่อเน็ตให้ส่งครบก่อนจึงออกจากระบบได้',
                  style: TextStyle(color: danger),
                )
              : OutlinedButton(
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Text(
              me!.displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 15, color: muted, fontWeight: FontWeight.w500),
            ),
          ),
          // v10: staff of another branch always see where they are selling
          if (!me!.branchMain && me!.branchName.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                me!.branchName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ),
        ],
      ),
    );
    return side ? item : Expanded(child: item);
  }

  Widget _navItem(int t, String label, {bool side = false}) {
    final on = tab == t;
    final color = on ? brand : muted;
    final item = InkWell(
      onTap: () => go(t),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(fontSize: 16, color: color, fontWeight: on ? FontWeight.w700 : FontWeight.w500),
          ),
          const SizedBox(height: 6),
          // Underline marks the open tab, like the website's text tabs.
          Container(height: 2, width: 28, color: on ? brand : Colors.transparent),
        ],
      ),
    );
    return side ? SizedBox(height: 72, width: double.infinity, child: item) : Expanded(child: item);
  }
}

/// A band across the top while the internet is gone: selling goes on, bills
/// stay on this phone and are sent by themselves when it is back.
class OfflineBar extends StatelessWidget {
  const OfflineBar({super.key});
  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: netOnline,
      builder: (_, online, _) => online
          ? const SizedBox.shrink()
          : Container(
              width: double.infinity,
              color: ink,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(
                'ไม่มีอินเทอร์เน็ต · ขายต่อได้ บิลจะส่งเข้าระบบเองเมื่อต่อเน็ต',
                style: TextStyle(color: paper, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
    );
  }
}
