import 'dart:convert';

/// Current version of the structured document payload.
///
/// v1: early block list (text blocks, images, embeds, code, breaks).
/// v2: semantic block types, per-block alignment/indent, structured marks.
///     v1 payloads are compatible; migration normalises IDs/types and marks
///     the document as v2 without touching text, whitespace or content.
const int currentDocumentVersion = 2;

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
    this.schemaVersion = currentDocumentVersion,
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
    final rawRevision = decoded['revision'];
    final rawPosition = decoded['position'];
    final rawPublished = decoded['publishedRevision'];
    return DocumentMetadata(
      schemaVersion: decoded['schemaVersion'] is int
          ? decoded['schemaVersion'] as int
          : 1,
      form: LiteraryForm.fromName(formName),
      entryDate: entryDate is String ? DateTime.tryParse(entryDate) : null,
      position: rawPosition is num ? rawPosition.toInt() : null,
      revision: rawRevision is num ? rawRevision.toInt() : 0,
      publishedRevision: rawPublished is num ? rawPublished.toInt() : null,
    );
  }
}
