import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/api/chat_api_service.dart';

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
