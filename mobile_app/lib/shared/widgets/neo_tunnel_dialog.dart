import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/api/chat_api_service.dart';

/// Prompts the user to paste a fresh Kaggle Cloudflare tunnel URL (`https://...trycloudflare.com`)
/// and validates + saves it via PHP `POST /api/ai/tunnel`.
Future<bool> showUpdateAiTunnelDialog(BuildContext context, WidgetRef ref) async {
  final TextEditingController controller = TextEditingController();
  String? errorText;
  bool saving = false;

  final bool? updated = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialogState) {
          return AlertDialog(
            title: const Text('Update Kaggle AI Tunnel URL'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Paste the active tunnel URL from Kaggle (https://...trycloudflare.com or https://...loca.lt):',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.url,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'https://xxxx.trycloudflare.com or https://xxxx.loca.lt',
                    errorText: errorText,
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving
                    ? null
                    : () async {
                        final String url = controller.text.trim();
                        if (url.isEmpty) {
                          setDialogState(() => errorText = 'Enter a tunnel URL.');
                          return;
                        }
                        setDialogState(() {
                          saving = true;
                          errorText = null;
                        });
                        final res = await ref
                            .read(chatApiServiceProvider)
                            .updateAiTunnelUrl(url);
                        if (!dialogContext.mounted) {
                          return;
                        }
                        if (res.success) {
                          Navigator.pop(dialogContext, true);
                        } else {
                          setDialogState(() {
                            saving = false;
                            errorText = res.message;
                          });
                        }
                      },
                child: Text(saving ? 'Checking...' : 'Connect'),
              ),
            ],
          );
        },
      );
    },
  );

  controller.dispose();
  if (updated == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kaggle AI tunnel connected! Try again.')),
    );
    return true;
  }
  return false;
}
