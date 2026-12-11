part of '../client.dart';

enum AnythinkPaymentPlatform { ios, android, web }

final class AnythinkSubscriptionPlan {
  AnythinkSubscriptionPlan._(AnythinkJson json)
    : id = json['id'] as int,
      name = json['plan_name'] as String,
      displayName = json['name'] as String?,
      description = json['description'] as String?,
      amount = json['amount'] as num,
      currency = json['currency'] as String,
      interval = json['billing_interval'] as String,
      intervalCount = json['interval_count'] as int,
      trialPeriodDays = json['trial_period_days'] as int?,
      appleProductId = json['apple_product_id'] as String?,
      isActive = json['is_active'] as bool;

  final int id;
  final String name;
  final String? displayName;
  final String? description;

  /// Catalog amount in major currency units, for display.
  final num amount;
  final String currency;
  final String interval;
  final int intervalCount;
  final int? trialPeriodDays;
  final String? appleProductId;
  final bool isActive;
}

final class AnythinkBalance {
  AnythinkBalance._(AnythinkJson json)
    : unitType = json['unit_type'] as String,
      currency = json['currency'] as String?,
      total = json['total'] as int;

  final String unitType;
  final String? currency;

  /// Whole points, or minor currency units for credit balances.
  final int total;
}

final class AnythinkPaymentOptions {
  AnythinkPaymentOptions._(AnythinkJson json)
    : primaryProvider = json['primary_provider'] as String,
      providers = List.unmodifiable(
        (json['providers'] as List<Object?>).cast<String>(),
      ),
      webCheckoutAllowed = json['web_checkout_allowed'] as bool,
      storefront = json['storefront'] as String?;

  final String primaryProvider;
  final List<String> providers;
  final bool webCheckoutAllowed;
  final String? storefront;
}

final class AnythinkEntitlement {
  AnythinkEntitlement._(AnythinkJson json)
    : hasAccess = json['has_access'] as bool,
      subscriptionId = json['subscription_id'] as String?,
      provider = json['provider'] as String?,
      planName = json['product_id'] as String?,
      status = json['status'] as String?,
      expiresAt = _timestamp(json['expires_at']),
      autoCancelAt = _timestamp(json['auto_cancel_at']),
      cancelledAt = _timestamp(json['cancelled_at']),
      isTrial = json['is_trial'] as bool?,
      trialEndsAt = _timestamp(json['trial_ends_at']),
      trialDaysRemaining = json['trial_days_remaining'] as int?,
      trialLengthDays = json['trial_length_days'] as int?,
      trialBaseDays = json['trial_base_days'] as int?,
      trialBonusDays = json['trial_bonus_days'] as int?,
      pendingPlanName = json['pending_product_id'] as String?,
      pendingAt = _timestamp(json['pending_at']);

  final bool hasAccess;
  final String? subscriptionId;
  final String? provider;
  final String? planName;
  final String? status;
  final DateTime? expiresAt;
  final DateTime? autoCancelAt;
  final DateTime? cancelledAt;
  final bool? isTrial;
  final DateTime? trialEndsAt;
  final int? trialDaysRemaining;
  final int? trialLengthDays;
  final int? trialBaseDays;
  final int? trialBonusDays;
  final String? pendingPlanName;
  final DateTime? pendingAt;
}

final class AnythinkAppleVerification {
  AnythinkAppleVerification._(AnythinkJson json)
    : subscriptionId = json['subscription_id'] as String,
      boundUserId = json['bound_user_id'] as int,
      productId = json['product_id'] as String?,
      planId = json['plan_id'] as int?,
      planName = json['plan_name'] as String?,
      status = json['status'] as String?,
      expiresAt = _timestamp(json['expires_at']),
      hasAccess = json['has_access'] as bool,
      matchedKnownPlan = json['matched_known_plan'] as bool;

  final String subscriptionId;
  final int boundUserId;
  final String? productId;
  final int? planId;
  final String? planName;
  final String? status;
  final DateTime? expiresAt;
  final bool hasAccess;
  final bool matchedKnownPlan;

  /// Apple access also requires that Anythink recognized the product.
  bool get grantsAccess => hasAccess && matchedKnownPlan;
}

final class AnythinkOfferRedemption {
  AnythinkOfferRedemption._(AnythinkJson json)
    : success = json['success'] as bool,
      rejectionReason = json['rejection_reason'] as String?,
      redemptionId = json['redemption_id'] as String?,
      rewardSummary = json['redeemer_reward_summary'] as String?,
      referrerRewardQueued = json['referrer_reward_queued'] as bool?;

  final bool success;
  final String? rejectionReason;
  final String? redemptionId;
  final String? rewardSummary;
  final bool? referrerRewardQueued;
}

/// Subscriber-facing operations using the current project's user session.
final class AnythinkPayments {
  AnythinkPayments._(this._client);
  final AnythinkClient _client;
  static const _path = ['integrations', 'anythinkpay'];

  Future<List<AnythinkSubscriptionPlan>> listPlans({
    bool activeOnly = true,
  }) async {
    final response = await _client._request(AnythinkMethod.get, [
      ..._path,
      'subscription-plans',
    ]);
    final plans = _decode(
      response,
      (json) => _objects(json, AnythinkSubscriptionPlan._),
    );
    return activeOnly
        ? List.unmodifiable(plans.where((plan) => plan.isActive))
        : plans;
  }

  Future<List<AnythinkBalance>> listMyBalances() async => _decode(
    await _client._request(AnythinkMethod.get, [..._path, 'balances', 'me']),
    (json) => _objects(json, AnythinkBalance._),
  );

  Future<AnythinkPaymentOptions> getOptions({
    required AnythinkPaymentPlatform platform,
    String? storefront,
  }) async => _decode(
    await _client._request(
      AnythinkMethod.get,
      [..._path, 'payment-options'],
      query: {'platform': platform.name, 'storefront': ?storefront},
    ),
    (json) => AnythinkPaymentOptions._(_object(json)),
  );

  /// Evaluates the active user's access. This can start the app's free trial.
  Future<AnythinkEntitlement> getEntitlement() async => _decode(
    await _client._request(AnythinkMethod.get, [
      ..._path,
      'subscriptions',
      'me',
      'entitlement',
    ], retryUnauthorized: false),
    (json) => AnythinkEntitlement._(_object(json)),
  );

  /// Submits the StoreKit 2 signed transaction for server verification.
  ///
  /// Pass the user ID captured when starting a pending purchase so a late
  /// StoreKit update cannot bind the transaction after an account switch.
  Future<AnythinkAppleVerification> verifyAppleTransaction(
    String signedTransaction, {
    int? expectedUserId,
  }) => _verifyApple('signed_transaction', signedTransaction, expectedUserId);

  /// Restores using Apple's original transaction ID and the project's server configuration.
  Future<AnythinkAppleVerification> restoreAppleTransaction(
    String originalTransactionId, {
    int? expectedUserId,
  }) => _verifyApple(
    'original_transaction_id',
    originalTransactionId,
    expectedUserId,
  );

  Future<AnythinkAppleVerification> _verifyApple(
    String key,
    String value,
    int? expectedUserId,
  ) async {
    _nonBlank(value, key);
    if (expectedUserId != null) {
      final auth = _client.auth;
      final generation = auth._generation;
      final user = await auth.getCurrentUser();
      auth._checkGeneration(generation);
      if (user.id != expectedUserId) {
        throw const AnythinkException(AnythinkErrorKind.accountMismatch);
      }
    }
    final response = await _client._request(
      AnythinkMethod.post,
      [..._path, 'subscriptions', 'apple', 'verify'],
      body: {key: value},
    );
    final result = _decode(
      response,
      (json) => AnythinkAppleVerification._(_object(json)),
    );
    if (expectedUserId != null && result.boundUserId != expectedUserId) {
      throw AnythinkException(
        AnythinkErrorKind.protocol,
        statusCode: response.status,
      );
    }
    return result;
  }

  /// Redeems a code as the current user. A rejection is a normal result.
  ///
  /// Pass [subscriptionId] to apply the redemption to a specific subscription.
  Future<AnythinkOfferRedemption> redeemOffer(
    String code, {
    String? subscriptionId,
  }) async {
    if (subscriptionId != null) _nonBlank(subscriptionId, 'subscriptionId');
    final response = await _client._request(
      AnythinkMethod.post,
      [..._path, 'offers', 'me', 'redeem', code],
      query: subscriptionId == null
          ? null
          : {'subscription_id': subscriptionId},
    );
    return _decode(
      response,
      (json) => AnythinkOfferRedemption._(_object(json)),
    );
  }
}
