import 'dart:convert';

enum LiteraryForm {
  freeform('Freeform'),
  poetry('Poetry'),
  shortStory('Short story'),
  novel('Novel'),
  article('Article'),
  essay('Essay'),
  journal('Journal'),
  diary('Diary'),
  letter('Letter'),
  script('Script');

  const LiteraryForm(this.label);

  final String label;

  static LiteraryForm fromName(Object? value) => LiteraryForm.values.firstWhere(
    (form) => form.name == value,
    orElse: () => LiteraryForm.freeform,
  );
}

/// Metadata shared by all local pieces. The body remains in the existing
/// block, legacy text, and legacy image fields.
class DocumentMetadata {
  const DocumentMetadata({
    this.schemaVersion = 1,
    this.form = LiteraryForm.freeform,
    this.entryDate,
    this.position,
    this.revision = 0,
    this.publishedRevision,
  });

  final int schemaVersion;
  final LiteraryForm form;
  final DateTime? entryDate;
  final int? position;
  final int revision;
  final int? publishedRevision;

  DocumentMetadata withForm(LiteraryForm form) => DocumentMetadata(
    schemaVersion: schemaVersion,
    form: form,
    entryDate: entryDate,
    position: position,
    revision: revision,
    publishedRevision: publishedRevision,
  );

  DocumentMetadata withEntryDate(DateTime date) => DocumentMetadata(
    schemaVersion: schemaVersion,
    form: form,
    entryDate: date,
    position: position,
    revision: revision,
    publishedRevision: publishedRevision,
  );

  DocumentMetadata withPosition(int? position) => DocumentMetadata(
    schemaVersion: schemaVersion,
    form: form,
    entryDate: entryDate,
    position: position,
    revision: revision,
    publishedRevision: publishedRevision,
  );

  DocumentMetadata withPublishedRevision(int? revision) => DocumentMetadata(
    schemaVersion: schemaVersion,
    form: form,
    entryDate: entryDate,
    position: position,
    revision: this.revision,
    publishedRevision: revision,
  );

  DocumentMetadata nextRevision() => DocumentMetadata(
    schemaVersion: schemaVersion,
    form: form,
    entryDate: entryDate,
    position: position,
    revision: revision + 1,
    publishedRevision: publishedRevision,
  );

  String encode() => jsonEncode({
    'schemaVersion': schemaVersion,
    'form': form.name,
    if (entryDate != null) 'entryDate': entryDate!.toIso8601String(),
    if (position != null) 'position': position,
    'revision': revision,
    if (publishedRevision != null) 'publishedRevision': publishedRevision,
  });

  static DocumentMetadata decode(Object? value) {
    if (value is! String || value.isEmpty) return const DocumentMetadata();
    final Object? decoded;
    try {
      decoded = jsonDecode(value);
    } on FormatException {
      return const DocumentMetadata();
    }
    if (decoded is! Map<String, dynamic>) return const DocumentMetadata();
    final entryDate = decoded['entryDate'];
    final formName = decoded['form'];
    return DocumentMetadata(
      schemaVersion: decoded['schemaVersion'] is int
          ? decoded['schemaVersion'] as int
          : 1,
      form: LiteraryForm.fromName(formName),
      entryDate: entryDate is String ? DateTime.tryParse(entryDate) : null,
      position: decoded['position'] is int ? decoded['position'] as int : null,
      revision: decoded['revision'] is int ? decoded['revision'] as int : 0,
      publishedRevision: decoded['publishedRevision'] is int
          ? decoded['publishedRevision'] as int
          : null,
    );
  }
}
