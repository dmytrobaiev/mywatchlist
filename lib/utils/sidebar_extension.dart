import 'package:flutter/material.dart';

/// One extra destination item (legacy sidebar entry model still referenced by
/// notification/message tile helpers).
class SidebarMenuItem {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Widget? trailing;
  final bool isActive;

  const SidebarMenuItem({
    required this.icon,
    required this.title,
    required this.onTap,
    this.trailing,
    this.isActive = false,
  });
}
