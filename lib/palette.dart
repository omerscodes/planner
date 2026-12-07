import 'package:flutter/material.dart';

/// The few colours and icons a user can pick from.
class Swatch {
  const Swatch(this.id, this.name, this.color);
  final String id;
  final String name;
  final Color color;
}

const swatches = [
  Swatch('violet', 'Violet', Color(0xFF7C5CFF)),
  Swatch('blue', 'Blue', Color(0xFF3B82F6)),
  Swatch('teal', 'Teal', Color(0xFF14B8A6)),
  Swatch('green', 'Green', Color(0xFF22C55E)),
  Swatch('orange', 'Orange', Color(0xFFF59E0B)),
  Swatch('pink', 'Pink', Color(0xFFEC4899)),
];

Color swatchColor(String? id, {Color fallback = const Color(0xFF7C5CFF)}) {
  for (final s in swatches) {
    if (s.id == id) return s.color;
  }
  return fallback;
}

const Map<String, IconData> listIcons = {
  'star': Icons.star_rounded,
  'sun': Icons.wb_sunny_rounded,
  'list': Icons.checklist_rounded,
  'folder': Icons.folder_outlined,
  'work': Icons.work_outline,
  'home': Icons.home_outlined,
  'heart': Icons.favorite_border,
  'cart': Icons.shopping_cart_outlined,
  'fitness': Icons.fitness_center,
  'book': Icons.menu_book_outlined,
};

IconData listIcon(String? id) => listIcons[id] ?? Icons.folder_outlined;
