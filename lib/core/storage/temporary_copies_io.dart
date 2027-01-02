import 'dart:io';

import 'package:flutter/foundation.dart';

import 'temporary_copies.dart';

TemporaryCopies createTemporaryCopies() => const _IoTemporaryCopies();

class _IoTemporaryCopies implements TemporaryCopies {
  const _IoTemporaryCopies();

  static const String _pickerFolder = 'file_picker';

  @override
  Future<void> delete(Iterable<String?> paths) async {
    for (final path in paths.nonNulls.toSet()) {
      try {
        await _deleteCopy(path);
      } catch (error) {
        _logFailure(error);
      }
    }
  }

  @override
  Future<void> deletePickerLeftovers() async {
    if (!Platform.isAndroid) {
      // En iOS las copias quedan sueltas en `tmp/`, mezcladas con archivos de
      // otros componentes: no se puede saber cuales son.
      return;
    }

    final startedAt = DateTime.now().millisecondsSinceEpoch;
    try {
      final root = await _copiesRoot();
      if (root == null) {
        return;
      }

      final picker = Directory('$root/$_pickerFolder');
      if (!await picker.exists()) {
        return;
      }

      await for (final entry in picker.list(followLinks: false)) {
        // La carpeta lleva la hora en que se eligio el archivo: una posterior
        // es de esta ejecucion y todavia puede estar en uso.
        final pickedAt = int.tryParse(_nameOf(entry.path));
        if (entry is! Directory || pickedAt == null || pickedAt >= startedAt) {
          continue;
        }

        try {
          await entry.delete(recursive: true);
        } catch (error) {
          _logFailure(error);
        }
      }
    } catch (error) {
      _logFailure(error);
    }
  }

  Future<void> _deleteCopy(String path) async {
    final file = File(path);
    if (!file.isAbsolute ||
        await FileSystemEntity.type(path, followLinks: false) !=
            FileSystemEntityType.file) {
      return;
    }

    final root = await _copiesRoot();
    if (root == null) {
      return;
    }

    // Carpeta real, sin `..` ni enlaces.
    final folder = Directory(await file.parent.resolveSymbolicLinks());
    if (folder.path == root) {
      await file.delete();
      return;
    }

    final isPickerFolder =
        Platform.isAndroid &&
        folder.parent.path == '$root/$_pickerFolder' &&
        int.tryParse(_nameOf(folder.path)) != null;
    if (isPickerFolder) {
      await file.delete();
      // Sin `recursive`: si quedara otro archivo, la carpeta se conserva.
      await folder.delete();
    }
  }

  /// Carpeta donde los plugins dejan las copias, o `null` si no se reconoce y
  /// por lo tanto no hay que borrar nada.
  Future<String?> _copiesRoot() async {
    final temp = Directory.systemTemp;
    if (Platform.isIOS) {
      return temp.resolveSymbolicLinks();
    }

    // En Android `systemTemp` es `code_cache`, hermana de `cache`
    // (`Context.cacheDir`), que es la que usan los plugins.
    if (Platform.isAndroid && _nameOf(temp.path) == 'code_cache') {
      final cache = Directory('${temp.parent.path}/cache');
      return await cache.exists() ? cache.resolveSymbolicLinks() : null;
    }

    return null;
  }

  static String _nameOf(String path) =>
      path.split('/').lastWhere((part) => part.isNotEmpty, orElse: () => '');

  /// Sin rutas: el nombre del archivo es privado.
  static void _logFailure(Object error) {
    debugPrint(
      '[TEMP_COPIES] no se pudo borrar una copia: ${error.runtimeType}',
    );
  }
}
