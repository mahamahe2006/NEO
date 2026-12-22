import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/api/api_config.dart';
import '../../services/api/chat_api_service.dart';
import '../../services/api/dio_client.dart';

/// Prompts the user on mobile/web to set a reachable PHP backend URL (e.g. LAN IP)
/// and tests `/` health before saving it across app restarts.
Future<bool> showUpdateServerUrlDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final TextEditingController controller = TextEditingController(
    text: ApiConfig.baseUrl,
  );
  String? errorText;
  bool checking = false;

  final bool? saved = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return StatefulBuilder(
        builder: (BuildContext ctx, StateSetter setDialogState) {
          return AlertDialog(
            title: const Text('Connect Backend Server'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Enter your laptop PHP server address (same Wi-Fi/hotspot) or tunnel URL:',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: controller,
                  keyboardType: TextInputType.url,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'http://10.16.238.113:5000',
                    errorText: errorText,
                  ),
                ),
              ],
            ),
            actions: <Widget>[
              TextButton(
                onPressed:
                    checking ? null : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: checking
                    ? null
                    : () async {
                        final String url = controller.text.trim();
                        if (url.isEmpty) {
                          setDialogState(() => errorText = 'Enter a server URL.');
                          return;
                        }
                        setDialogState(() {
                          checking = true;
                          errorText = null;
                        });
                        final bool ok = await ref
                            .read(dioClientProvider)
                            .setCustomBaseUrl(url);
                        if (!dialogContext.mounted) {
                          return;
                        }
                        if (ok) {
                          Navigator.pop(dialogContext, true);
                        } else {
                          setDialogState(() {
                            checking = false;
                            errorText =
                                'Could not reach server. Ensure PHP is running on 0.0.0.0:5000.';
                          });
                        }
                      },
                child: Text(checking ? 'Checking...' : 'Connect'),
              ),
            ],
          );
        },
      );
    },
  );

  controller.dispose();
  if (saved == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Connected to ${ApiConfig.baseUrl}. Please try again.'),
      ),
    );
    return true;
  }
  return false;
}

/// Prompts the user to paste a fresh Kaggle Cloudflare tunnel URL (`https://...trycloudflare.com`)
/// and validates + saves it via PHP `POST /api/ai/tunnel`.
Future<bool> showUpdateAiTunnelDialog(BuildContext context, WidgetRef ref) async {
  final bool? updated = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => _UpdateAiTunnelDialog(ref: ref),
  );

  if (updated == true && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Kaggle AI tunnel connected! Try again.')),
    );
    return true;
  }
  return false;
}

class _UpdateAiTunnelDialog extends StatefulWidget {
  const _UpdateAiTunnelDialog({required this.ref});

  final WidgetRef ref;

  @override
  State<_UpdateAiTunnelDialog> createState() => _UpdateAiTunnelDialogState();
}

class _UpdateAiTunnelDialogState extends State<_UpdateAiTunnelDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  String? _errorText;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _focusNode.canRequestFocus && _focusNode.context != null) {
        _focusNode.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final String url = _controller.text.trim();
    if (url.isEmpty) {
      setState(() => _errorText = 'Enter a tunnel URL.');
      return;
    }
    setState(() {
      _saving = true;
      _errorText = null;
    });
    final res = await widget.ref
        .read(chatApiServiceProvider)
        .updateAiTunnelUrl(url);
    if (!mounted) {
      return;
    }
    if (res.success) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _errorText = res.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Update Kaggle AI Tunnel URL'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Paste the active tunnel URL from Kaggle (https://...trycloudflare.com or https://...loca.lt):',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            focusNode: _focusNode,
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              hintText: 'https://xxxx.trycloudflare.com or https://xxxx.loca.lt',
              errorText: _errorText,
            ),
          ),
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Checking...' : 'Connect'),
        ),
      ],
    );
  }
}
