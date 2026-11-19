import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/providers/app_providers.dart';
import '../../domain/models/data_models.dart';

final fareHistoryProvider = FutureProvider<List<FareHistoryItem>>((ref) {
  return ref.watch(transitRepositoryProvider).getFareHistoryNewestFirst();
});

class FareUpdatesSubscriptionNotifier extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final service = ref.watch(notificationServiceProvider);
    await service.initialize();
    return service.isSubscribedToFareUpdates();
  }

  Future<void> toggle(bool enable) async {
    final service = ref.read(notificationServiceProvider);
    if (enable) {
      await service.subscribeToFareUpdates();
    } else {
      await service.unsubscribeFromFareUpdates();
    }
    state = AsyncData(await service.isSubscribedToFareUpdates());
  }
}

final fareUpdatesSubscriptionProvider =
    AsyncNotifierProvider<FareUpdatesSubscriptionNotifier, bool>(
  FareUpdatesSubscriptionNotifier.new,
);
