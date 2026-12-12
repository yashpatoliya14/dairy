import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:dairy/core/api/api_service.dart';
import 'package:dairy/core/l10n/app_language.dart';
import 'package:dairy/features/milk_card/milk_card_share.dart';

/// Settings card: the dairy's UPI/payment QR, printed on monthly PDF bills.
class PaymentQrTile extends StatefulWidget {
  const PaymentQrTile({super.key});

  @override
  State<PaymentQrTile> createState() => _PaymentQrTileState();
}

class _PaymentQrTileState extends State<PaymentQrTile> {
  Uint8List? _qr;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    loadPaymentQr().then((b) {
      if (mounted) setState(() => _qr = b);
    });
  }

  Future<void> _pick() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1000, imageQuality: 90);
    if (file == null) return;
    setState(() => _busy = true);
    try {
      final bytes = await file.readAsBytes();
      await savePaymentQr(bytes);
      if (mounted) setState(() => _qr = bytes);
    } on ApiException catch (e) {
      // Saved per account on the server: say why it failed (no internet, too large...).
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(T.t('Could not read this image. Pick a clear photo of your QR.'))),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _remove() async {
    try {
      await removePaymentQr();
      if (mounted) setState(() => _qr = null);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xffe2e8f0)),
        ),
        color: Colors.white,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: const Color(0xffe8f5e9),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xffd7e3dc)),
              ),
              clipBehavior: Clip.antiAlias,
              child: _qr == null
                  ? const Icon(LucideIcons.qrCode, color: Color(0xff2d7a55), size: 28)
                  : Image.memory(_qr!, fit: BoxFit.contain, semanticLabel: T.t('Payment QR')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(T.t('Payment QR'),
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14, color: Color(0xff1f2937))),
                const SizedBox(height: 2),
                Text(T.t('Printed on monthly PDF bills so customers can scan and pay.'),
                    style: const TextStyle(fontSize: 12, color: Color(0xff64748b))),
                const SizedBox(height: 8),
                Wrap(spacing: 8, children: [
                  FilledButton.tonalIcon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(LucideIcons.imageUp, size: 16),
                    label: Text(T.t(_qr == null ? 'Upload QR' : 'Change QR')),
                    style: FilledButton.styleFrom(visualDensity: VisualDensity.compact),
                  ),
                  if (_qr != null)
                    TextButton.icon(
                      onPressed: _busy ? null : _remove,
                      icon: const Icon(LucideIcons.trash2, size: 16),
                      label: Text(T.t('Remove')),
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.red.shade700,
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
      );
}
