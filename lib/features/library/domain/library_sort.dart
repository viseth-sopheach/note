import 'folder.dart';
import 'notebook.dart';

enum LibrarySort {
  defaultOrder('Default'),
  nameAsc('Name A–Z'),
  nameDesc('Name Z–A'),
  newest('Newest first'),
  oldest('Oldest first');

  const LibrarySort(this.label);
  final String label;

  static LibrarySort fromName(String? n) =>
      values.firstWhere((v) => v.name == n, orElse: () => defaultOrder);
}

int _ci(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());

List<Folder> sortFolders(List<Folder> l, LibrarySort s) => switch (s) {
  LibrarySort.defaultOrder ||
  LibrarySort.nameAsc => [...l]..sort((a, b) => _ci(a.name, b.name)),
  LibrarySort.nameDesc => [...l]..sort((a, b) => _ci(b.name, a.name)),
  LibrarySort.newest => [
    ...l,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  LibrarySort.oldest => [
    ...l,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
};

List<Notebook> sortNotebooks(List<Notebook> l, LibrarySort s) => switch (s) {
  LibrarySort.defaultOrder => [
    ...l,
  ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
  LibrarySort.nameAsc => [...l]..sort((a, b) => _ci(a.title, b.title)),
  LibrarySort.nameDesc => [...l]..sort((a, b) => _ci(b.title, a.title)),
  LibrarySort.newest => [
    ...l,
  ]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  LibrarySort.oldest => [
    ...l,
  ]..sort((a, b) => a.createdAt.compareTo(b.createdAt)),
};
