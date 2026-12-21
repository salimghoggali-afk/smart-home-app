import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../core/firebase_link_config.dart';
import '../core/i18n.dart';

/// Shows a QR code that links another phone to this home and fills in the
/// account's email on its sign-in screen. The password is never in it.
Future<void> showShareQr(
  BuildContext context, {
  required FirebaseLinkConfig config,
  required String email,
  String? name,
}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => ShareQrPage(config: config, email: email, name: name),
    ));

class ShareQrPage extends StatelessWidget {
  const ShareQrPage({super.key, required this.config, required this.email, this.name});

  final FirebaseLinkConfig config;
  final String email;
  final String? name;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final data = config.forEmail(email).encode();
    return Scaffold(
      appBar: AppBar(title: Text(tr('QR code'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          children: [
            if (name != null && name!.isNotEmpty)
              Text(name!,
                  textAlign: TextAlign.center,
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            Text(email,
                textAlign: TextAlign.center,
                style: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant)),
            const SizedBox(height: 20),
            Center(
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: QrImageView(
                  data: data,
                  size: 280,
                  backgroundColor: Colors.white,
                  errorCorrectionLevel: QrErrorCorrectLevel.L,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Card(
              child: Column(children: [
                ListTile(
                  leading: Icon(Icons.download_rounded, color: scheme.primary),
                  title: Text(tr('1. Install My Home on the other phone and open it.')),
                ),
                ListTile(
                  leading: Icon(Icons.qr_code_scanner_rounded, color: scheme.primary),
                  title: Text(tr('2. Tap "Scan QR code" and scan this code.')),
                ),
                ListTile(
                  leading: Icon(Icons.password_rounded, color: scheme.primary),
                  title: Text(tr('3. The email is filled in. Type the password.')),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Text(
              tr('The password is not in the QR code. Tell it to the person yourself.'),
              textAlign: TextAlign.center,
              style: text.bodyMedium?.copyWith(color: scheme.error),
            ),
          ],
        ),
      ),
    );
  }
}
