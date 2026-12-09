import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/bookings_repository.dart';
import '../data/models/contract_amendment.dart';

typedef ContractAmendmentsKey = ({int bandId, int bookingId});

/// Amendments to a booking's signed contract. Invalidate after sending or
/// cancelling one; the booking detail itself changes only once an amendment
/// is signed (the backend broadcasts that like any booking change).
final contractAmendmentsProvider = FutureProvider.autoDispose
    .family<List<ContractAmendment>, ContractAmendmentsKey>((ref, key) {
  return ref
      .read(bookingsRepositoryProvider)
      .fetchContractAmendments(key.bandId, key.bookingId);
});
