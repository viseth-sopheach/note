import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'app_database.steps.dart';

import '../../features/editor/data/tables/editor_tables.dart';
import '../../features/library/data/tables/library_tables.dart';
import '../../features/library/domain/name_rules.dart';
import '../../features/library/domain/paper_template.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [FolderRows, NotebookRows, PageRows])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'quill_notes'));

  @override
  int get schemaVersion => 8;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (migrator) => migrator.createAll(),
    onUpgrade: stepByStep(
      from1To2: (migrator, schema) async {
        await migrator.createTable(schema.pages);
      },
      from2To3: (migrator, schema) async {
        await migrator.addColumn(schema.pages, schema.pages.template);
      },
      from3To4: (migrator, schema) async {
        await migrator.addColumn(schema.notebooks, schema.notebooks.pdfPath);
      },
      from4To5: (migrator, schema) async {
        await migrator.addColumn(schema.pages, schema.pages.imagePath);
      },
      from5To6: (migrator, schema) async {
        final columns = await migrator.database
            .customSelect('PRAGMA table_info(pages)')
            .get();
        if (!columns.any((row) => row.read<String>('name') == 'images')) {
          await migrator.addColumn(schema.pages, schema.pages.images);
        }
      },
      from6To7: (migrator, schema) async {
        await migrator.addColumn(schema.pages, schema.pages.texts);
      },
      from7To8: (migrator, schema) async {
        await migrator.addColumn(schema.folders, schema.folders.scopeKey);
        await migrator.addColumn(schema.folders, schema.folders.nameKey);
        await migrator.addColumn(schema.notebooks, schema.notebooks.scopeKey);
        await migrator.addColumn(schema.notebooks, schema.notebooks.nameKey);
        await _backfillKeys('folders', 'parent_id');
        await _backfillKeys('notebooks', 'folder_id');
        await migrator.createIndex(schema.uqFoldersScopeName);
        await migrator.createIndex(schema.uqNotebooksScopeName);
      },
    ),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _backfillKeys(String table, String parentCol) async {
    final titleCol = table == 'folders' ? 'name' : 'title';
    final rows = await customSelect(
      'SELECT id, $titleCol AS n, $parentCol AS p FROM $table ORDER BY created_at, id',
    ).get();
    final seen = <String, Set<String>>{};
    for (final r in rows) {
      final scope = r.read<String?>('p') ?? '';
      final taken = seen.putIfAbsent(scope, () => <String>{});
      final name = uniqueName(r.read<String>('n'), taken);
      taken.add(normalizeNameKey(name));
      await customUpdate(
        'UPDATE $table SET $titleCol = ?, scope_key = ?, name_key = ? WHERE id = ?',
        variables: [
          Variable.withString(name),
          Variable.withString(scope),
          Variable.withString(normalizeNameKey(name)),
          Variable.withString(r.read<String>('id')),
        ],
      );
    }
  }
}
