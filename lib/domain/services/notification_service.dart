abstract interface class NotificationService {
  Future<void> initialize();
  Future<bool> isSubscribedToFareUpdates();
  Future<void> subscribeToFareUpdates();
  Future<void> unsubscribeFromFareUpdates();
  String get statusLabel;
}

class StubNotificationService implements NotificationService {
  bool _subscribed = false;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> isSubscribedToFareUpdates() async => _subscribed;

  @override
  Future<void> subscribeToFareUpdates() async {
    _subscribed = true;
  }

  @override
  Future<void> unsubscribeFromFareUpdates() async {
    _subscribed = false;
  }

  @override
  String get statusLabel =>
      'Notifications stub (Firebase Cloud Messaging will be added in Phase 4)';
}
