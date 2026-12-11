import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../api.dart';
import '../ui.dart';

/// Sign in with a username (or the owner's email) and PIN.
class LoginScreen extends StatefulWidget {
  final VoidCallback onSignedIn;
  const LoginScreen({super.key, required this.onSignedIn});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final login = TextEditingController();
  final pin = TextEditingController();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    login.dispose();
    pin.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (login.text.trim().isEmpty || pin.text.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      String? token;
      if (captchaUrl.isNotEmpty) {
        token = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const _Captcha()));
        if (token == null) {
          setState(() => busy = false);
          return;
        }
      }
      await signIn(login.text, pin.text, captchaToken: token);
      widget.onSignedIn();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = errorText(e);
        busy = false;
        pin.clear();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 64, 24, 24),
          children: [
            const Text('สต็อกร้าน', style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('เข้าสู่ระบบ', style: TextStyle(color: muted)),
            const SizedBox(height: 32),
            Labeled(
              'ชื่อผู้ใช้',
              TextField(
                controller: login,
                autocorrect: false,
                enableSuggestions: false,
                keyboardType: TextInputType.visiblePassword,
                textInputAction: TextInputAction.next,
                autofillHints: const [AutofillHints.username],
              ),
            ),
            const SizedBox(height: 16),
            Labeled(
              'PIN',
              TextField(
                controller: pin,
                obscureText: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.password],
                onSubmitted: (_) => submit(),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.only(left: 10),
                decoration: const BoxDecoration(
                  border: Border(left: BorderSide(color: danger, width: 2)),
                ),
                child: Text(error!, style: const TextStyle(color: danger)),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(onPressed: busy ? null : submit, child: Text(busy ? 'กำลังเข้าสู่ระบบ…' : 'เข้าสู่ระบบ')),
            const SizedBox(height: 16),
            const Text('ลืม PIN ให้เจ้าของร้านตั้งใหม่ในเว็บหลังบ้าน', style: TextStyle(fontSize: 13, color: muted)),
          ],
        ),
      ),
    );
  }
}

/// The bot check page on our website, in the phone's own WebView. It hands
/// the Turnstile token back through the "Captcha" channel.
class _Captcha extends StatefulWidget {
  const _Captcha();
  @override
  State<_Captcha> createState() => _CaptchaState();
}

class _CaptchaState extends State<_Captcha> {
  late final WebViewController web = WebViewController()
    ..setJavaScriptMode(JavaScriptMode.unrestricted)
    ..setBackgroundColor(Colors.white)
    ..addJavaScriptChannel(
      'Captcha',
      onMessageReceived: (m) {
        if (mounted && m.message.isNotEmpty) Navigator.of(context).pop(m.message);
      },
    )
    ..setNavigationDelegate(
      NavigationDelegate(
        // Stay on the bot check: nothing else opens in here.
        onNavigationRequest: (r) =>
            r.url.startsWith(captchaUrl) || r.url.startsWith('https://challenges.cloudflare.com')
            ? NavigationDecision.navigate
            : NavigationDecision.prevent,
      ),
    )
    ..loadRequest(Uri.parse(captchaUrl));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('ยืนยันว่าไม่ใช่บอท'),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('ยกเลิก'))],
      ),
      body: WebViewWidget(controller: web),
    );
  }
}
