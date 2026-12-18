import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../app/home_palette.dart';
import '../../../app/routes.dart';
import '../../library/presentation/widgets/home_shell.dart';
import '../application/library_providers.dart';

class LibrarySearchDelegate extends SearchDelegate<void> {
  LibrarySearchDelegate()
    : super(searchFieldLabel: 'Search notebooks and folders');

  @override
  ThemeData appBarTheme(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.home;

    return theme.copyWith(
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: theme.appBarTheme.copyWith(
        backgroundColor: Colors.transparent,
        elevation: 0,
        foregroundColor: palette.muted,
        iconTheme: IconThemeData(color: palette.muted),
        actionsIconTheme: IconThemeData(color: palette.muted),
      ),
      textTheme: theme.textTheme.copyWith(
        bodyLarge: theme.textTheme.bodyLarge?.copyWith(color: palette.text),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: palette.accent,
        selectionColor: palette.accent.withValues(alpha: 0.25),
        selectionHandleColor: palette.accent,
      ),
      inputDecorationTheme: theme.inputDecorationTheme.copyWith(
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        hintStyle: TextStyle(
          color: palette.muted,
          fontSize: 20,
          fontWeight: FontWeight.w400,
        ),
      ),
    );
  }

  @override
  TextStyle? get searchFieldStyle {
    final context = _searchContext;
    if (context == null) return null;

    return TextStyle(
      color: context.home.text,
      fontSize: 20,
      fontWeight: FontWeight.w400,
    );
  }

  BuildContext? get _searchContext => _currentContext;

  BuildContext? _currentContext;

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(icon: const Icon(Icons.clear), onPressed: () => query = ''),
  ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    icon: const Icon(Icons.arrow_back),
    onPressed: () => close(context, null),
  );

  @override
  Widget buildResults(BuildContext context) => _body();

  @override
  Widget buildSuggestions(BuildContext context) {
    _currentContext = context;
    return _body();
  }

  Widget _body() => Builder(
    builder: (context) => HomeBackground(
      child: Consumer(
        builder: (context, ref, _) {
          final q = query.trim();
          final muted = context.home.muted;

          if (q.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.search, size: 44, color: muted),
                  const SizedBox(height: 12),
                  Text('Type to search', style: TextStyle(color: muted)),
                ],
              ),
            );
          }

          return ref
              .watch(searchProvider(q))
              .when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, s) => const Center(child: Text('Search failed.')),
                data: (r) {
                  if (r.folders.isEmpty && r.notebooks.isEmpty) {
                    return Center(
                      child: Text('No results', style: TextStyle(color: muted)),
                    );
                  }

                  void open(String location) {
                    final router = GoRouter.of(context);
                    close(context, null);
                    router.push(location);
                  }

                  return ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      for (final f in r.folders)
                        ListTile(
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(f.name),
                          onTap: () => open(AppRoutes.folder(f.id)),
                        ),
                      for (final n in r.notebooks)
                        ListTile(
                          leading: n.pdfPath != null
                              ? const Icon(Icons.picture_as_pdf_outlined)
                              : SvgPicture.asset(
                                  'assets/icon/notebook-of-paper-with-spring.svg',
                                  width: 24,
                                  height: 24,
                                  colorFilter: ColorFilter.mode(
                                    Theme.of(context).colorScheme.onSurface,
                                    BlendMode.srcIn,
                                  ),
                                ),
                          title: Text(n.title),
                          onTap: () => open(AppRoutes.notebook(n.id)),
                        ),
                    ],
                  );
                },
              );
        },
      ),
    ),
  );
}
