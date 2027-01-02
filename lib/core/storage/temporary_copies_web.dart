import 'temporary_copies.dart';

TemporaryCopies createTemporaryCopies() => const _NoTemporaryCopies();

/// En Web los archivos elegidos no pasan por disco.
class _NoTemporaryCopies implements TemporaryCopies {
  const _NoTemporaryCopies();

  @override
  Future<void> delete(Iterable<String?> paths) async {}

  @override
  Future<void> deletePickerLeftovers() async {}
}
