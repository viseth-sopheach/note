import 'dart:developer' as developer;
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../app/glass/glass_button.dart';
import '../../../app/home_palette.dart';
import '../../../app/routes.dart';
import '../../settings/application/settings_providers.dart';
import '../../settings/domain/layout_density.dart';
import '../../sharing/application/sharing_providers.dart';
import '../../sharing/presentation/export_options_dialog.dart';
import '../application/library_actions.dart';
import '../application/library_providers.dart';
import '../application/library_sort_provider.dart';
import '../application/pinned_notes.dart';
import '../domain/folder.dart';
import '../domain/library_sort.dart';
import '../domain/name_rules.dart';
import '../domain/notebook.dart';
import 'dialogs/confirm_delete_dialog.dart';
import 'dialogs/move_notebook_dialog.dart';
import 'dialogs/new_folder_dialog.dart';
import 'dialogs/new_notebook_dialog.dart';
import 'dialogs/rename_dialog.dart';
import 'library_search_delegate.dart';
import 'widgets/home_shell.dart';
import 'widgets/item_actions_menu.dart';
import 'widgets/library_content.dart';

class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key, this.folderId});

  /// `null` shows the root of the library.
  final String? folderId;

  bool get _isRoot => folderId == null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folderAsync = _isRoot ? null : ref.watch(folderProvider(folderId!));
    if (folderAsync != null &&
        folderAsync.hasValue &&
        folderAsync.value == null) {
      return const _FolderNotFoundView();
    }

    final folders = ref.watch(foldersProvider(folderId));
    final notebooks = ref.watch(notebooksProvider(folderId));
    final pinned = ref.watch(pinnedNotesProvider);
    final showCovers = ref.watch(
      appSettingsProvider.select((s) => s.showCovers),
    );
    final compact = ref.watch(
      appSettingsProvider.select((s) => s.density == LayoutDensity.compact),
    );
    final sort = ref.watch(librarySortProvider);
    final title = _isRoot
        ? 'Viseth\'s Library'
        : (folderAsync?.value?.name ?? '');

    void search() =>
        showSearch<void>(context: context, delegate: LibrarySearchDelegate());

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () =>
            _createNotebook(context, ref),
        const SingleActivator(
          LogicalKeyboardKey.keyN,
          control: true,
          shift: true,
        ): () =>
            _createFolder(context, ref),
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): search,
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final mobile = w < 600;
            final rail = w >= 600 && w < 1000;

            return Scaffold(
              backgroundColor: context.home.bg,
              drawer: mobile
                  ? Drawer(
                      backgroundColor: Colors.transparent,
                      elevation: 0,
                      width: 288,
                      child: Builder(
                        builder: (dctx) => Padding(
                          padding: const EdgeInsets.all(8),
                          child: HomeSidebar(
                            compact: false,
                            isRoot: _isRoot,
                            afterTap: () => Navigator.of(dctx).pop(),
                          ),
                        ),
                      ),
                    )
                  : null,
              floatingActionButton: mobile
                  ? GlassFab(
                      tooltip: 'New notebook',
                      label: 'New note',
                      icon: Icons.add,
                      onPressed: () => _createNotebook(context, ref),
                    )
                  : null,
              body: HomeBackground(
                child: SafeArea(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (!mobile)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: HomeSidebar(compact: rail, isRoot: _isRoot),
                        ),
                      Expanded(
                        child: Column(
                          children: [
                            Builder(
                              builder: (hctx) => HomeHeader(
                                title: title,
                                isRoot: _isRoot,
                                mobile: mobile,
                                onMenu: mobile
                                    ? () => Scaffold.of(hctx).openDrawer()
                                    : null,
                                onSearch: search,
                                onNewNote: () => _createNotebook(context, ref),
                                onNewFolder: () => _createFolder(context, ref),
                                onImportImages: () =>
                                    _importImages(context, ref),
                                onImportPdf: () => _importPdf(context, ref),
                                sort: sort,
                                onSortChanged: ref
                                    .read(librarySortProvider.notifier)
                                    .set,
                              ),
                            ),
                            Expanded(
                              child: folders.when(
                                data: (folderList) => notebooks.when(
                                  data: (notebookList) => LibraryContent(
                                    isRoot: _isRoot,
                                    folders: sortFolders(folderList, sort),
                                    notebooks: sortNotebooks(
                                      notebookList,
                                      sort,
                                    ),
                                    pinnedIds: pinned,
                                    showCovers: showCovers,
                                    compact: compact,
                                    onNewNotebook: () =>
                                        _createNotebook(context, ref),
                                    onNewFolder: () =>
                                        _createFolder(context, ref),
                                    onFolderAction: (folder, action) =>
                                        _onFolderAction(
                                          context,
                                          ref,
                                          folder,
                                          action,
                                        ),
                                    onNotebookAction: (notebook, action) =>
                                        _onNotebookAction(
                                          context,
                                          ref,
                                          notebook,
                                          action,
                                        ),
                                  ),
                                  loading: () => const Center(
                                    child: CircularProgressIndicator(),
                                  ),
                                  error: (error, stack) =>
                                      _ErrorView(onRetry: () => _reload(ref)),
                                ),
                                loading: () => const Center(
                                  child: CircularProgressIndicator(),
                                ),
                                error: (error, stack) =>
                                    _ErrorView(onRetry: () => _reload(ref)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  void _reload(WidgetRef ref) {
    ref.invalidate(foldersProvider);
    ref.invalidate(notebooksProvider);
    ref.invalidate(folderProvider);
  }

  Set<String> _folderKeys(WidgetRef ref, {String? except}) => {
    for (final f
        in ref.read(foldersProvider(folderId)).value ?? const <Folder>[])
      if (f.id != except) normalizeNameKey(f.name),
  };

  Set<String> _notebookKeys(WidgetRef ref, {String? parent, String? except}) =>
      {
        for (final n
            in ref.read(notebooksProvider(parent)).value ?? const <Notebook>[])
          if (n.id != except) normalizeNameKey(n.title),
      };

  Future<void> _createNotebook(BuildContext context, WidgetRef ref) async {
    final result = await NewNotebookDialog.show(
      context,
      initialTemplate: ref.read(appSettingsProvider).defaultTemplate,
      takenNames: _notebookKeys(ref, parent: folderId),
    );
    if (result == null || !context.mounted) return;

    try {
      final notebook = await ref
          .read(libraryActionsProvider)
          .createNotebook(
            title: result.title,
            coverColorValue: result.coverColorValue,
            template: result.template,
            folderId: folderId,
          );
      if (!context.mounted) return;
      await context.push(AppRoutes.notebook(notebook.id));
    } catch (error, stack) {
      if (!context.mounted) return;
      _logAndShowError(
        context,
        'Failed to create notebook',
        'Could not create the notebook.',
        error,
        stack,
      );
    }
  }

  Future<void> _createFolder(BuildContext context, WidgetRef ref) async {
    final name = await NewFolderDialog.show(
      context,
      takenNames: _folderKeys(ref),
    );
    if (name == null || !context.mounted) return;

    try {
      await ref
          .read(libraryActionsProvider)
          .createFolder(name: name, parentId: folderId);
    } catch (error, stack) {
      if (!context.mounted) return;
      _logAndShowError(
        context,
        'Failed to create folder',
        'Could not create the folder.',
        error,
        stack,
      );
    }
  }

  Future<void> _importImages(BuildContext context, WidgetRef ref) async {
    final files = await ImagePicker().pickMultiImage();
    final paths = [for (final f in files) f.path];
    if (paths.isEmpty || !context.mounted) return;

    await _guard(context, 'Could not import the images.', () async {
      final notebook = await ref
          .read(importServiceProvider)
          .importImages(paths, folderId: folderId);
      if (notebook == null) throw StateError('No readable images.');
      if (context.mounted) {
        await context.push(AppRoutes.notebook(notebook.id));
      }
    });
  }

  Future<void> _importPdf(BuildContext context, WidgetRef ref) async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pdf'],
    );
    final path = files.isEmpty ? null : files.first.path;
    if (path == null || !context.mounted) return;

    await _guard(context, 'Could not import the PDF.', () async {
      final notebook = await ref
          .read(importServiceProvider)
          .importPdf(path, folderId: folderId);
      if (notebook == null) throw StateError('PDF not found.');
      if (context.mounted) {
        await context.push(AppRoutes.notebook(notebook.id));
      }
    });
  }

  Future<File?> _exportFile(
    BuildContext context,
    WidgetRef ref,
    Notebook notebook,
  ) async {
    final options = await ExportOptionsDialog.show(context);
    if (options == null || !context.mounted) return null;
    return ref
        .read(exportServiceProvider)
        .exportNotebookPdf(
          notebookId: notebook.id,
          title: notebook.title,
          template: notebook.template,
          pdfPath: notebook.pdfPath,
          options: options,
        );
  }

  Future<void> _onFolderAction(
    BuildContext context,
    WidgetRef ref,
    Folder folder,
    ItemAction action,
  ) async {
    final actions = ref.read(libraryActionsProvider);

    switch (action) {
      case ItemAction.rename:
        final name = await RenameDialog.show(
          context,
          title: 'Rename folder',
          label: 'Folder name',
          initialValue: folder.name,
          takenNames: _folderKeys(ref, except: folder.id),
        );
        if (name == null || name == folder.name || !context.mounted) return;
        await _guard(
          context,
          'Could not rename the folder.',
          () => actions.renameFolder(folder.id, name),
        );
      case ItemAction.delete:
        final confirmed = await ConfirmDeleteDialog.show(
          context,
          title: 'Delete folder?',
          message:
              '"${folder.name}" and everything inside it will be deleted. This cannot be undone.',
        );
        if (!confirmed || !context.mounted) return;
        await _guard(
          context,
          'Could not delete the folder.',
          () => actions.deleteFolder(folder.id),
        );
      case ItemAction.move:
      case ItemAction.export:
      case ItemAction.drive:
      case ItemAction.telegram:
      case ItemAction.pin:
        break; // Moving folders is not supported yet.
    }
  }

  Future<void> _onNotebookAction(
    BuildContext context,
    WidgetRef ref,
    Notebook notebook,
    ItemAction action,
  ) async {
    final actions = ref.read(libraryActionsProvider);

    switch (action) {
      case ItemAction.rename:
        final title = await RenameDialog.show(
          context,
          title: 'Rename notebook',
          label: 'Title',
          initialValue: notebook.title,
          takenNames: _notebookKeys(
            ref,
            parent: notebook.folderId,
            except: notebook.id,
          ),
        );
        if (title == null || title == notebook.title || !context.mounted) {
          return;
        }
        await _guard(
          context,
          'Could not rename the notebook.',
          () => actions.renameNotebook(notebook.id, title),
        );
      case ItemAction.move:
        final target = await MoveNotebookDialog.show(
          context,
          currentFolderId: notebook.folderId,
        );
        if (target == null || !context.mounted) return;
        await _guard(
          context,
          'Could not move the notebook.',
          () => actions.moveNotebook(notebook.id, toFolderId: target.folderId),
        );
      case ItemAction.delete:
        final confirmed = await ConfirmDeleteDialog.show(
          context,
          title: 'Delete notebook?',
          message:
              '"${notebook.title}" will be deleted. This cannot be undone.',
        );
        if (!confirmed || !context.mounted) return;
        await _guard(
          context,
          'Could not delete the notebook.',
          () => actions.deleteNotebook(notebook.id),
        );
      case ItemAction.export:
        await _guard(context, 'Could not export the notebook.', () async {
          final file = await _exportFile(context, ref, notebook);
          if (file == null) return;
          await ref.read(shareServiceProvider).shareFile(file, notebook.title);
        });
      case ItemAction.drive:
        await _guard(context, 'Could not upload to Google Drive.', () async {
          final file = await _exportFile(context, ref, notebook);
          if (file == null) return;
          await ref.read(driveServiceProvider).upload(file);
          if (context.mounted) _toast(context, 'Uploaded to Google Drive');
        });
      case ItemAction.telegram:
        await _guard(context, 'Could not send to Telegram.', () async {
          final file = await _exportFile(context, ref, notebook);
          if (file == null) return;
          await ref.read(telegramServiceProvider).sendDocument(file);
          if (context.mounted) _toast(context, 'Sent to Telegram');
        });
      case ItemAction.pin:
        await ref.read(pinnedNotesProvider.notifier).toggle(notebook.id);
    }
  }

  Future<void> _guard(
    BuildContext context,
    String userMessage,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on DuplicateNameException catch (e) {
      if (context.mounted) _toast(context, e.message);
    } catch (error, stack) {
      if (!context.mounted) return;
      _logAndShowError(context, userMessage, userMessage, error, stack);
    }
  }

  void _logAndShowError(
    BuildContext context,
    String logMessage,
    String userMessage,
    Object error,
    StackTrace stack,
  ) {
    developer.log(logMessage, name: 'library', error: error, stackTrace: stack);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(userMessage)));
  }

  void _toast(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Something went wrong while loading your library.'),
          const SizedBox(height: 16),
          GlassButton(label: 'Retry', onPressed: onRetry),
        ],
      ),
    );
  }
}

class _FolderNotFoundView extends StatelessWidget {
  const _FolderNotFoundView();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Folder')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('This folder no longer exists.'),
            const SizedBox(height: 16),
            GlassButton(
              label: 'Back to library',
              onPressed: () => context.canPop()
                  ? context.pop()
                  : context.go(AppRoutes.library),
            ),
          ],
        ),
      ),
    );
  }
}
