/// A product category, used to group products in the cashier interface.
///
/// Categories come from ERPNext `Item Group` records. [id] is the stable
/// identifier the backend uses; [name] is the human-readable label.
class Category {
  const Category({
    required this.id,
    required this.name,
  });

  /// Stable identifier, intended to map to the ERPNext `Item Group` name.
  final String id;

  /// Display label shown on category filter controls.
  final String name;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Category && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);

  @override
  String toString() => 'Category($id, $name)';
}
