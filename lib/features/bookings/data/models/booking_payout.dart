import 'package:intl/intl.dart';

String _money(num v) => NumberFormat.currency(symbol: r'$').format(v);

double _toDouble(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString()) ?? 0;
}

class PayoutConfigRef {
  PayoutConfigRef({required this.id, required this.name, required this.isActive});
  final int id;
  final String name;
  final bool isActive;

  factory PayoutConfigRef.fromJson(Map<String, dynamic> j) => PayoutConfigRef(
        id: (j['id'] as num).toInt(),
        name: j['name'] as String? ?? '',
        isActive: (j['is_active'] as bool?) ?? false,
      );
}

String _signedMoney(double v) {
  final s = _money(v.abs());
  if (v < 0) return '-$s';
  if (v > 0) return '+$s';
  return s;
}

/// One individual adjustment as applied to a person's payout line.
class AppliedAdjustment {
  AppliedAdjustment({required this.amount, required this.sourceLabel, this.reason});
  final double amount;
  final String sourceLabel;
  final String? reason;

  String get displayAmount => _signedMoney(amount);

  factory AppliedAdjustment.fromJson(Map<String, dynamic> j) => AppliedAdjustment(
        amount: _toDouble(j['amount']),
        sourceLabel: j['source_label'] as String? ?? '',
        reason: j['reason'] as String?,
      );
}

class MemberPayout {
  MemberPayout({
    required this.name,
    this.role,
    required this.amount,
    this.userId,
    this.eventsAttended,
    this.totalEvents,
    this.adjustments = const [],
    this.adjustmentDeduction = 0,
  });
  final String name;
  final String? role;
  final double amount;
  final int? userId;
  final int? eventsAttended;
  final int? totalEvents;

  /// Individual adjustments paid to this person.
  final List<AppliedAdjustment> adjustments;

  /// How much was taken from this person to fund other people's adjustments.
  final double adjustmentDeduction;

  String get displayAmount => _money(amount);
  String get displayAdjustmentDeduction => _signedMoney(-adjustmentDeduction);
  String? get attendanceLabel =>
      (eventsAttended != null && totalEvents != null) ? '$eventsAttended/$totalEvents' : null;

  factory MemberPayout.fromJson(Map<String, dynamic> j) => MemberPayout(
        name: j['name'] as String? ?? (j['user_name'] as String? ?? ''),
        role: j['role'] as String?,
        amount: _toDouble(j['amount']),
        userId: (j['user_id'] as num?)?.toInt(),
        eventsAttended: (j['events_attended'] as num?)?.toInt(),
        totalEvents: (j['total_events'] as num?)?.toInt(),
        adjustments: (j['adjustments'] is List)
            ? (j['adjustments'] as List)
                .map((e) => AppliedAdjustment.fromJson(e as Map<String, dynamic>))
                .toList()
            : const [],
        adjustmentDeduction: _toDouble(j['adjustment_deduction']),
      );
}

/// Where an individual adjustment's money comes from.
class AdjustmentSource {
  AdjustmentSource({required this.source, this.nodeId, required this.label});

  static const extraIncome = 'extra_income';
  static const bandCut = 'band_cut';
  static const payoutGroup = 'payout_group';
  static const everyoneElse = 'everyone_else';

  final String source;
  final String? nodeId;
  final String label;

  /// One-line explanation shown under the label in the source picker.
  String get explanation => switch (source) {
        extraIncome => 'New money, not part of the gross. Nobody else changes.',
        bandCut => "Paid out of the band's cut.",
        payoutGroup => 'The others in this group split less.',
        everyoneElse => 'Everyone else being paid gives up a share, in proportion to their pay.',
        _ => '',
      };

  factory AdjustmentSource.fromJson(Map<String, dynamic> j) => AdjustmentSource(
        source: j['source'] as String? ?? '',
        nodeId: j['node_id'] as String?,
        label: j['label'] as String? ?? '',
      );
}

/// A stored individual (per-person) payout adjustment.
class MemberPayoutAdjustment {
  MemberPayoutAdjustment({
    required this.id,
    this.eventMemberId,
    required this.recipientName,
    required this.amount,
    required this.source,
    this.sourceNodeId,
    required this.sourceLabel,
    this.reason,
    this.createdBy,
  });

  final int id;
  final int? eventMemberId;
  final String recipientName;
  final double amount;
  final String source;
  final String? sourceNodeId;
  final String sourceLabel;
  final String? reason;
  final String? createdBy;

  String get displayAmount => _signedMoney(amount);

  factory MemberPayoutAdjustment.fromJson(
    Map<String, dynamic> j, {
    String Function(String source, String? nodeId)? labelFor,
  }) {
    final source = j['source'] as String? ?? '';
    final nodeId = j['source_node_id'] as String?;
    return MemberPayoutAdjustment(
      id: (j['id'] as num).toInt(),
      eventMemberId: (j['event_member_id'] as num?)?.toInt(),
      recipientName: j['recipient_name'] as String? ?? '',
      amount: _toDouble(j['amount']),
      source: source,
      sourceNodeId: nodeId,
      sourceLabel: labelFor?.call(source, nodeId) ?? source,
      reason: j['reason'] as String?,
      createdBy: j['created_by'] as String?,
    );
  }
}

/// Someone on the booking who can receive an individual adjustment.
class AdjustmentRecipient {
  AdjustmentRecipient({required this.eventMemberId, required this.name});
  final int eventMemberId;
  final String name;
}

class PayoutGroup {
  PayoutGroup({required this.groupName, required this.total, required this.members});
  final String groupName;
  final double total;
  final List<MemberPayout> members;

  String get displayTotal => _money(total);

  factory PayoutGroup.fromJson(Map<String, dynamic> j) => PayoutGroup(
        groupName: j['group_name'] as String? ?? '',
        total: _toDouble(j['total']),
        members: (j['payouts'] is List)
            ? (j['payouts'] as List).map((e) => MemberPayout.fromJson(e as Map<String, dynamic>)).toList()
            : <MemberPayout>[],
      );
}

class PayoutAdjustment {
  PayoutAdjustment({required this.id, required this.amount, required this.description, this.notes});
  final int id;
  final double amount;
  final String description;
  final String? notes;

  String get displayAmount {
    final s = _money(amount.abs());
    return amount < 0 ? '-$s' : s;
  }

  factory PayoutAdjustment.fromJson(Map<String, dynamic> j) => PayoutAdjustment(
        id: (j['id'] as num).toInt(),
        amount: _toDouble(j['amount']),
        description: j['description'] as String? ?? '',
        notes: j['notes'] as String?,
      );
}

class PayoutEventMember {
  PayoutEventMember({
    required this.id,
    this.userId,
    this.rosterMemberId,
    required this.name,
    required this.attendanceStatus,
  });
  final int id;
  final int? userId;
  final int? rosterMemberId;
  final String name;
  final String attendanceStatus;

  factory PayoutEventMember.fromJson(Map<String, dynamic> j) => PayoutEventMember(
        id: (j['id'] as num).toInt(),
        userId: (j['user_id'] as num?)?.toInt(),
        rosterMemberId: (j['roster_member_id'] as num?)?.toInt(),
        name: j['name'] as String? ?? '',
        attendanceStatus: j['attendance_status'] as String? ?? 'confirmed',
      );
}

class PayoutEvent {
  PayoutEvent({required this.id, required this.label, required this.value, required this.members});
  final int id;
  final String label;
  final double value;
  final List<PayoutEventMember> members;

  String get displayValue => _money(value);

  factory PayoutEvent.fromJson(Map<String, dynamic> j) => PayoutEvent(
        id: (j['id'] as num).toInt(),
        label: j['label'] as String? ?? '',
        value: _toDouble(j['value']),
        members: (j['members'] is List)
            ? (j['members'] as List).map((e) => PayoutEventMember.fromJson(e as Map<String, dynamic>)).toList()
            : <PayoutEventMember>[],
      );
}

class BookingPayout {
  BookingPayout({
    required this.basePrice,
    required this.adjustedTotal,
    double? calculatedTotal,
    required this.bandCut,
    required this.distributable,
    required this.config,
    required this.availableConfigs,
    required this.members,
    required this.groups,
    required this.adjustments,
    required this.events,
    this.memberAdjustments = const [],
    this.adjustmentSources = const [],
    this.adjustmentWarnings = const [],
  }) : calculatedTotal = calculatedTotal ?? adjustedTotal;

  final double basePrice;
  final double adjustedTotal;

  /// The total actually paid out: the gross plus any extra income from
  /// individual adjustments (e.g. a tip). Falls back to [adjustedTotal].
  final double calculatedTotal;
  final double bandCut;
  final double distributable;
  final PayoutConfigRef? config;
  final List<PayoutConfigRef> availableConfigs;
  final List<MemberPayout> members;
  final List<PayoutGroup> groups;
  final List<PayoutAdjustment> adjustments;
  final List<PayoutEvent> events;

  /// Individual (per-person) adjustments on this booking.
  final List<MemberPayoutAdjustment> memberAdjustments;

  /// Where an individual adjustment can take its money from, for this
  /// booking's payout config.
  final List<AdjustmentSource> adjustmentSources;

  /// Adjustments the server could not fund as asked (e.g. an empty group).
  final List<String> adjustmentWarnings;

  /// Everyone on the booking's performances, once each (a person on two
  /// performances of the same booking is one payout line).
  List<AdjustmentRecipient> get adjustmentRecipients {
    final seen = <String>{};
    final out = <AdjustmentRecipient>[];
    for (final e in events) {
      for (final m in e.members) {
        // Same identity order as the server's payout lines: roster member,
        // then account, then the event member itself (an unlinked sub).
        final key = m.rosterMemberId != null
            ? 'r${m.rosterMemberId}'
            : m.userId != null
                ? 'u${m.userId}'
                : 'e${m.id}';
        if (m.name.isEmpty || !seen.add(key)) continue;
        out.add(AdjustmentRecipient(eventMemberId: m.id, name: m.name));
      }
    }
    out.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  bool get hasAdjustments => adjustments.isNotEmpty;
  String get displayBasePrice => _money(basePrice);
  String get displayAdjustedTotal => _money(adjustedTotal);
  String get displayCalculatedTotal => _money(calculatedTotal);
  String get displayBandCut => _money(bandCut);
  String get displayDistributable => _money(distributable);

  // Net signed delta from adjustments (adjustedTotal - basePrice).
  // Negative when adjustments reduce the total, positive when they add to it.
  double get adjustmentDelta => adjustedTotal - basePrice;

  // Signed display string: negative → "-$250.00", positive → "+$250.00".
  // Matches the sign idiom used by PayoutAdjustment.displayAmount and adds
  // an explicit "+" prefix on positive deltas for clarity in the summary row.
  String get displayAdjustmentDelta {
    final abs = _money(adjustmentDelta.abs());
    if (adjustmentDelta < 0) return '-$abs';
    if (adjustmentDelta > 0) return '+$abs';
    return abs; // zero: no sign prefix
  }

  factory BookingPayout.fromJson(Map<String, dynamic> json) {
    final payout = (json['payout'] as Map<String, dynamic>?) ?? const {};
    final result = json['result'] as Map<String, dynamic>?;

    List<T> list<T>(dynamic raw, T Function(Map<String, dynamic>) f) =>
        raw is List ? raw.map((e) => f(e as Map<String, dynamic>)).toList() : <T>[];

    final sources = list(json['adjustment_sources'], AdjustmentSource.fromJson);
    // Prefer the label the calculation used (it knows when a payout group
    // has left the config), then the config's current source list.
    final appliedLabels = <int, String>{
      for (final a in (result?['member_adjustments'] as List? ?? const []))
        if (a is Map && a['id'] is num && a['source_label'] is String)
          (a['id'] as num).toInt(): a['source_label'] as String,
    };
    String sourceLabel(String source, String? nodeId) =>
        sources
            .where((s) => s.source == source && s.nodeId == nodeId)
            .map((s) => s.label)
            .firstOrNull ??
        source;

    return BookingPayout(
      basePrice: _toDouble(payout['base_amount']),
      adjustedTotal: _toDouble(payout['adjusted_amount']),
      calculatedTotal: result?['total_amount'] != null ? _toDouble(result!['total_amount']) : null,
      bandCut: _toDouble(result?['band_cut']),
      distributable: _toDouble(result?['distributable_amount']),
      config: json['config'] is Map
          ? PayoutConfigRef.fromJson(json['config'] as Map<String, dynamic>)
          : null,
      availableConfigs: list(json['available_configs'], PayoutConfigRef.fromJson),
      members: list(result?['member_payouts'], MemberPayout.fromJson),
      groups: list(result?['payment_group_payouts'], PayoutGroup.fromJson),
      adjustments: list(json['adjustments'], PayoutAdjustment.fromJson),
      events: list(json['events'], PayoutEvent.fromJson),
      memberAdjustments: list(json['member_adjustments'], (j) {
        final adj = MemberPayoutAdjustment.fromJson(j, labelFor: sourceLabel);
        final applied = appliedLabels[adj.id];
        return applied == null
            ? adj
            : MemberPayoutAdjustment.fromJson(j, labelFor: (_, __) => applied);
      }),
      adjustmentSources: sources,
      adjustmentWarnings: (result?['adjustment_warnings'] as List? ?? const [])
          .whereType<String>()
          .toList(),
    );
  }
}
