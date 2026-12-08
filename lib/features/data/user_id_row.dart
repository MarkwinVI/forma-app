import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_colors.dart';
import '../../core/widgets/type_led.dart';

/// The account's id, in Profile under Support, so someone writing in can be
/// told where to find it. The whole row copies it; the label on the right
/// reads Copied for a moment afterwards.
class UserIdRow extends StatefulWidget {
  final String userId;

  const UserIdRow({super.key, required this.userId});

  @override
  State<UserIdRow> createState() => _UserIdRowState();
}

class _UserIdRowState extends State<UserIdRow> {
  bool _copied = false;
  Timer? _reset;

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.userId));
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: _copied ? 'User ID copied' : 'User ID, copy',
      value: widget.userId,
      excludeSemantics: true,
      child: TypeContentRow(
        chevron: false,
        last: true,
        onTap: _copy,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'User ID',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                      letterSpacing: -0.42,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 6),
                  // A UUID is 36 characters; scaled down rather than cut,
                  // because a truncated id is no use to support.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      widget.userId,
                      maxLines: 1,
                      softWrap: false,
                      style: monoStyle(
                        size: 12,
                        weight: FontWeight.w500,
                        color: AppColors.textSecondary,
                        letterSpacing: 0,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              _copied ? Icons.check_rounded : Icons.copy_rounded,
              size: 16,
              color: AppColors.accentPrimary,
            ),
            const SizedBox(width: 6),
            Text(
              _copied ? 'Copied' : 'Copy',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: AppColors.accentPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
