/// Pastel fills chosen to keep dark foreground text legible in either theme.
final class StickyNoteColor {
  const StickyNoteColor(this.name, this.value);

  final String name;
  final int value;
}

const stickyNoteColors = <StickyNoteColor>[
  StickyNoteColor('Yellow', 0xFFFFF3A6),
  StickyNoteColor('Pink', 0xFFFFD6E7),
  StickyNoteColor('Blue', 0xFFD6EAFE),
  StickyNoteColor('Green', 0xFFD8F3DC),
  StickyNoteColor('Purple', 0xFFE7D9FA),
  StickyNoteColor('Orange', 0xFFFFE0B2),
  StickyNoteColor('Teal', 0xFFCDEFEA),
];
