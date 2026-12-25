import 'package:flutter/material.dart';

import '../theme/josiejam_theme.dart';

class ToastMessage {
  final int id;
  final String text;
  final bool error;

  const ToastMessage(this.id, this.text, {this.error = false});
}

/// Entspricht `.toast-container` / `.toast` aus main/static/style.css:
/// unten zentriert, max. 420px, Fehlerrot vs. Erfolgsgrün, schließbar.
class ToastOverlay extends StatelessWidget {
  const ToastOverlay({
    super.key,
    required this.toasts,
    required this.onDismiss,
  });

  final List<ToastMessage> toasts;
  final void Function(int id) onDismiss;

  @override
  Widget build(BuildContext context) {
    if (toasts.isEmpty) return const SizedBox.shrink();
    return Positioned(
      left: 0,
      right: 0,
      bottom: 18,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: toasts.map((toast) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: _ToastCard(
                  toast: toast,
                  onDismiss: () => onDismiss(toast.id),
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({required this.toast, required this.onDismiss});

  final ToastMessage toast;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final bg = toast.error ? JColors.toastErrorBg : JColors.toastSuccessBg;
    final fg = toast.error ? JColors.toastErrorFg : JColors.toastSuccessFg;
    final border =
        toast.error ? JColors.toastErrorBorder : JColors.toastSuccessBorder;
    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: border),
          borderRadius: BorderRadius.circular(12),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40101B17),
              blurRadius: 30,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                toast.text,
                style: JTextStyles.body.copyWith(
                  color: fg,
                  fontSize: 14,
                  height: 1.35,
                ),
              ),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close, size: 18, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
