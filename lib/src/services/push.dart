part of '../client.dart';

/// The delivery provider associated with a device registration.
enum AnythinkPushProvider {
  /// Firebase Cloud Messaging for a native app registration token.
  fcm,

  /// The browser's Web Push subscription.
  webPush,
}

/// The server's acknowledgement of a notification action.
enum AnythinkPushActionResult {
  /// The server accepted a new action event.
  received,

  /// The server already received this signed action.
  duplicate,
}

/// The acknowledgement returned after registering a device for push messages.
final class AnythinkPushDevice {
  AnythinkPushDevice._(AnythinkJson json)
    : id = json['id'] as int,
      registeredAt = DateTime.parse(json['registered_at'] as String).toUtc();

  /// The numeric ID assigned to the registered device.
  final int id;

  /// The UTC registration timestamp returned by Anythink.
  final DateTime registeredAt;
}

/// Sends app device registrations and receipts for notification actions.
final class AnythinkPush {
  AnythinkPush._(this._client);
  final AnythinkClient _client;

  /// Fetches the project's public VAPID key for a browser push subscription.
  ///
  /// The request works without a session. Pass the returned string as the
  /// service worker push manager's application server key when subscribing.
  Future<String> getVapidPublicKey() async => _decode(
    await _client._request(AnythinkMethod.get, [
      'push',
      'vapid-public-key',
    ], authMode: AnythinkAuthMode.anonymous),
    (json) {
      final key = _object(json)['public_key'] as String;
      if (key.trim().isEmpty) {
        throw const FormatException('Missing VAPID public key.');
      }
      return key;
    },
  );

  /// Registers a token for the signed-in user. iOS and Android use FCM.
  Future<AnythinkPushDevice> registerDevice({
    required AnythinkPushProvider provider,
    required String token,
    AnythinkJson? metadata,
  }) async {
    _nonBlank(token, 'token');
    final response = await _client._request(
      AnythinkMethod.post,
      ['push', 'devices'],
      body: {
        'provider': provider == AnythinkPushProvider.fcm ? 'fcm' : 'web_push',
        'token': token,
        'metadata': ?metadata,
      },
    );
    return _decode(response, (json) => AnythinkPushDevice._(_object(json)));
  }

  /// Reports a tap using the signed notification ID as its credential.
  Future<AnythinkPushActionResult> reportAction({
    required String notificationId,
    required String category,
    required String actionId,
    DateTime? receivedAt,
    DateTime? respondedAt,
    Map<String, String>? data,
  }) async {
    _nonBlank(notificationId, 'notificationId');
    _nonBlank(category, 'category');
    _nonBlank(actionId, 'actionId');
    final response = await _client._request(
      AnythinkMethod.post,
      ['push', 'action-events'],
      authMode: AnythinkAuthMode.anonymous,
      body: {
        'notification_id': notificationId,
        'category': category,
        'action_id': actionId,
        'received_at': ?receivedAt?.toUtc().toIso8601String(),
        'responded_at': ?respondedAt?.toUtc().toIso8601String(),
        'data': ?data,
      },
    );
    _expectStatus(response, 202);
    return _decode(
      response,
      (json) => switch (_object(json)) {
        {'duplicate': true} => AnythinkPushActionResult.duplicate,
        {'received': true} => AnythinkPushActionResult.received,
        _ => throw const FormatException('Unknown push action outcome.'),
      },
    );
  }
}
