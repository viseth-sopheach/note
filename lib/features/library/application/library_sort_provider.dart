import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/library_sort.dart';
import 'pinned_notes.dart' show sharedPrefsProvider;

class LibrarySortNotifier extends Notifier<LibrarySort> {
  static const _key = 'library_sort';

  @override
  LibrarySort build() =>
      LibrarySort.fromName(ref.read(sharedPrefsProvider)?.getString(_key));

  Future<void> set(LibrarySort s) async {
    state = s;
    await ref.read(sharedPrefsProvider)?.setString(_key, s.name);
  }
}

final librarySortProvider = NotifierProvider<LibrarySortNotifier, LibrarySort>(
  LibrarySortNotifier.new,
);
