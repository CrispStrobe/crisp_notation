/// The page a source file sets its music on (MusicXML `<defaults>`).
library;

/// A page as a source file sets it up: the paper, the staff size and the
/// margins in millimetres, and the distances between systems and staves in
/// staff spaces. Readers fill it from the file; the layout uses it through
/// `PageSetupMetrics` (`physical_size.dart`), and writers put it back.
class PageSetup {
  /// Paper width in millimetres.
  final double width;

  /// Paper height in millimetres.
  final double height;

  /// One staff space in millimetres (a quarter of the staff height).
  final double staffSpace;

  /// Top margin in millimetres.
  final double marginTop;

  /// Bottom margin in millimetres.
  final double marginBottom;

  /// Left margin in millimetres.
  final double marginLeft;

  /// Right margin in millimetres.
  final double marginRight;

  /// Space between one system's bottom staff and the next system's top
  /// staff, in staff spaces, or null for the layout's own.
  final double? systemDistance;

  /// Space from the top margin to the first system on a page, in staff
  /// spaces, or null for the layout's own.
  final double? topSystemDistance;

  /// Space between the staves of a system, in staff spaces, or null for the
  /// layout's own.
  final double? staffDistance;

  /// Creates a page setup.
  const PageSetup({
    required this.width,
    required this.height,
    required this.staffSpace,
    this.marginTop = 15,
    this.marginBottom = 15,
    this.marginLeft = 15,
    this.marginRight = 15,
    this.systemDistance,
    this.topSystemDistance,
    this.staffDistance,
  })  : assert(width > 0 && height > 0, 'paper must be positive'),
        assert(staffSpace > 0, 'a staff space must be positive');

  @override
  bool operator ==(Object other) =>
      other is PageSetup &&
      other.width == width &&
      other.height == height &&
      other.staffSpace == staffSpace &&
      other.marginTop == marginTop &&
      other.marginBottom == marginBottom &&
      other.marginLeft == marginLeft &&
      other.marginRight == marginRight &&
      other.systemDistance == systemDistance &&
      other.topSystemDistance == topSystemDistance &&
      other.staffDistance == staffDistance;

  @override
  int get hashCode => Object.hash(
      width,
      height,
      staffSpace,
      marginTop,
      marginBottom,
      marginLeft,
      marginRight,
      systemDistance,
      topSystemDistance,
      staffDistance);

  @override
  String toString() => 'PageSetup(${width}x${height}mm, '
      'staff space ${staffSpace}mm)';
}
