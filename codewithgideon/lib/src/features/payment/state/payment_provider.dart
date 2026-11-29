import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../home/state/dashboard_provider.dart'
    show catalogRepositoryProvider, studentRepositoryProvider;
import '../data/payment_repository.dart';

final paymentRepositoryProvider = Provider<PaymentRepository>((ref) {
  return PaymentRepository(
    studentRepository: ref.watch(studentRepositoryProvider),
    catalogRepository: ref.watch(catalogRepositoryProvider),
  );
});
