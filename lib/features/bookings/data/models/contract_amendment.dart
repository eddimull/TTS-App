/// An amendment to a booking contract the client has already signed: a
/// short addendum (new times, new price, extra terms) the client signs on
/// its own. The booking only changes once it is signed.
class ContractAmendment {
  const ContractAmendment({
    required this.id,
    required this.number,
    required this.title,
    required this.status,
    this.summary = const [],
    this.note,
    this.hasPdf = false,
    this.signedAt,
    this.createdAt,
    this.author,
  });

  final int id;
  final int number;

  /// e.g. "Amendment No. 1".
  final String title;

  /// draft | sent | completed | cancelled
  final String status;

  /// One line per change, e.g. "Price: $5,000.00 → $5,500.00".
  final List<String> summary;

  /// Free-text additional terms.
  final String? note;
  final bool hasPdf;
  final DateTime? signedAt;
  final DateTime? createdAt;
  final String? author;

  /// Still waiting on the client: can be cancelled, and blocks a new one.
  bool get isOpen => status == 'draft' || status == 'sent';

  String get statusLabel => switch (status) {
        'draft' => 'Preparing',
        'sent' => 'Awaiting signature',
        'completed' => 'Signed',
        'cancelled' => 'Cancelled',
        _ => status,
      };

  factory ContractAmendment.fromJson(Map<String, dynamic> json) {
    DateTime? date(Object? raw) =>
        raw is String ? DateTime.tryParse(raw) : null;

    return ContractAmendment(
      id: json['id'] as int,
      number: (json['number'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? 'Amendment',
      status: json['status'] as String? ?? 'draft',
      summary: (json['summary'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      note: json['note'] as String?,
      hasPdf: json['has_pdf'] as bool? ?? false,
      signedAt: date(json['signed_at']),
      createdAt: date(json['created_at']),
      author: json['author'] as String?,
    );
  }
}

/// A requested time change for one event in a new amendment. Null means
/// "leave as is".
class AmendmentEventChange {
  const AmendmentEventChange({
    required this.eventId,
    this.startTime,
    this.endTime,
  });

  final int eventId;

  /// "HH:mm", 24-hour.
  final String? startTime;
  final String? endTime;

  Map<String, dynamic> toJson() => {
        'id': eventId,
        'start_time': startTime,
        'end_time': endTime,
      };
}
