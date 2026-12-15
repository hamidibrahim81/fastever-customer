import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showLoginSupport(BuildContext context) async {
  await showModalBottomSheet<void>(context: context, isScrollControlled: true,
    builder: (_) => const _LoginSupportSheet());
}

class _LoginSupportSheet extends StatefulWidget {
  const _LoginSupportSheet();
  @override
  State<_LoginSupportSheet> createState() => _LoginSupportSheetState();
}
class _LoginSupportSheetState extends State<_LoginSupportSheet> {
  static const _fallbackPhone = '+919961689691';
  static const _fallbackEmail = 'bloohostgroup.official@gmail.com';
  String phone = _fallbackPhone;
  String email = _fallbackEmail;
  bool loading = true;
  @override
  void initState() { super.initState(); _load(); }
  Future<void> _load() async {
    try {
      final snapshot = await FirebaseFirestore.instance.collection('customer_supprt')
        .doc('kuOMdYITTQE2OrAPdWAj').get().timeout(const Duration(seconds: 4));
      final data = snapshot.data();
      final p = data?['support_call'];
      final e = data?['support_mail'];
      if (!mounted) return;
      setState(() {
        if (p is String && RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(p.trim())) phone = p.trim();
        if (e is String && RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(e.trim())) email = e.trim();
      });
    } catch (_) { /* Keep fallback contacts. */ }
    finally { if (mounted) setState(() => loading = false); }
  }
  Future<void> _open(Uri uri) async {
    try { if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return; } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to open. Please use the contact details shown.')));
  }
  @override
  Widget build(BuildContext context) => SafeArea(child: SingleChildScrollView(child: Padding(
    padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text("Didn't receive your OTP?", style: TextStyle(fontSize: 23, fontWeight: FontWeight.bold)),
      const SizedBox(height: 12),
      const Text('Check your mobile number, network signal and SMS spam folder. Wait for the resend timer before trying again. Never share your OTP with anyone, including support.'),
      const SizedBox(height: 16),
      const Text('FASTever Customer Support', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
      if (loading) const LinearProgressIndicator(),
      SelectableText(phone), SelectableText(email),
      const SizedBox(height: 12),
      ElevatedButton.icon(style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF187B45), foregroundColor: Colors.white), onPressed: () => _open(Uri.https('wa.me', '/${phone.replaceAll(RegExp(r"[^0-9]"), "")}', {'text': 'Hello FASTever, I need help receiving my login OTP.'})), icon: const Icon(Icons.chat), label: const Text('WhatsApp Support')),
      OutlinedButton.icon(onPressed: () => _open(Uri(scheme: 'tel', path: phone)), icon: const Icon(Icons.call), label: const Text('Call Support')),
      OutlinedButton.icon(onPressed: () => _open(Uri(scheme: 'mailto', path: email, query: 'subject=FASTever%20OTP%20Support')), icon: const Icon(Icons.email_outlined), label: const Text('Email Support')),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Close')),
    ]),
  )));
}
