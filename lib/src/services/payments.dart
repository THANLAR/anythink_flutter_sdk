part of '../client.dart';

/// App platforms recognized by Anythink's provider routing.
enum AnythinkPaymentPlatform {
  /// An iOS or iPadOS application.
  ios,

  /// An Android application.
  android,

  /// A browser application.
  web,
}

/// A plan from the project catalog used to display subscription options.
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

  /// The numeric plan ID in the project's catalog.
  final int id;

  /// The internal plan name used by entitlement responses.
  final String name;

  /// The customer-facing catalog name, if configured.
  final String? displayName;

  /// The optional catalog description.
  final String? description;

  /// Catalog amount in major currency units, for display.
  final num amount;

  /// The currency code for [amount].
  final String currency;

  /// The server's billing interval unit, such as `month`.
  final String interval;

  /// The number of [interval] units per billing period.
  final int intervalCount;

  /// The plan-specific trial length in days, if configured.
  final int? trialPeriodDays;

  /// The StoreKit product identifier mapped to the plan, if configured.
  final String? appleProductId;

  /// Whether this plan is active in the project catalog.
  final bool isActive;
}

/// One points or credit balance belonging to the active subscriber.
final class AnythinkBalance {
  AnythinkBalance._(AnythinkJson json)
    : unitType = json['unit_type'] as String,
      currency = json['currency'] as String?,
      total = json['total'] as int;

  /// The server's balance unit, such as credit or points.
  final String unitType;

  /// The currency code for monetary credit, when applicable.
  final String? currency;

  /// Whole points, or minor currency units for credit balances.
  final int total;
}

/// Project-configured billing providers for a platform and storefront.
final class AnythinkPaymentOptions {
  AnythinkPaymentOptions._(AnythinkJson json)
    : primaryProvider = json['primary_provider'] as String,
      providers = List.unmodifiable(
        (json['providers'] as List<Object?>).cast<String>(),
      ),
      webCheckoutAllowed = json['web_checkout_allowed'] as bool,
      storefront = json['storefront'] as String?;

  /// The provider Anythink prefers for this platform and storefront.
  final String primaryProvider;

  /// The provider identifiers available for this request.
  final List<String> providers;

  /// Whether the project permits web checkout for the supplied context.
  final bool webCheckoutAllowed;

  /// The storefront code considered by the server, if reported.
  final String? storefront;
}

/// The server's access decision and the subscription or trial behind it.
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

  /// The server decision to use when gating access.
  final bool hasAccess;

  /// The subscription ID behind the decision, when applicable.
  final String? subscriptionId;

  /// The billing provider associated with the decision, if present.
  final String? provider;

  /// The internal Anythink plan name, carried as `product_id` on this route.
  final String? planName;

  /// The server status behind the access decision, if present.
  final String? status;

  /// When the current access period ends, if known.
  final DateTime? expiresAt;

  /// The scheduled cancellation time, if reported.
  final DateTime? autoCancelAt;

  /// When cancellation was recorded, if reported.
  final DateTime? cancelledAt;

  /// Whether the response represents a trial, if reported.
  final bool? isTrial;

  /// When the trial ends, if applicable.
  final DateTime? trialEndsAt;

  /// The server's remaining trial days, if applicable.
  final int? trialDaysRemaining;

  /// The total trial length, if reported.
  final int? trialLengthDays;

  /// The trial days provided by the project's base setting, if reported.
  final int? trialBaseDays;

  /// The extra trial days awarded through an offer, if reported.
  final int? trialBonusDays;

  /// The internal name of a pending plan change, if present.
  final String? pendingPlanName;

  /// When the pending plan change takes effect, if reported.
  final DateTime? pendingAt;
}

/// The result of verifying or restoring an Apple transaction with Anythink.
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

  /// The Anythink subscription ID returned for the verified proof.
  final String subscriptionId;

  /// The project user Anythink associated with this transaction.
  final int boundUserId;

  /// The Apple product identifier carried by the transaction, if present.
  final String? productId;

  /// The numeric Anythink plan ID, if the Apple product matched a plan.
  final int? planId;

  /// The internal Anythink plan name, if matched.
  final String? planName;

  /// The subscription status returned after verification, if present.
  final String? status;

  /// When the verified subscription period expires, if known.
  final DateTime? expiresAt;

  /// Whether the verified subscription state grants access. See [grantsAccess].
  final bool hasAccess;

  /// Whether Anythink matched the Apple product to a configured plan.
  final bool matchedKnownPlan;

  /// Apple access also requires that Anythink recognized the product.
  bool get grantsAccess => hasAccess && matchedKnownPlan;
}

/// The business outcome of applying an offer code as the current user.
final class AnythinkOfferRedemption {
  AnythinkOfferRedemption._(AnythinkJson json)
    : success = json['success'] as bool,
      rejectionReason = json['rejection_reason'] as String?,
      redemptionId = json['redemption_id'] as String?,
      rewardSummary = json['redeemer_reward_summary'] as String?,
      referrerRewardQueued = json['referrer_reward_queued'] as bool?;

  /// Whether the server accepted the offer for this user.
  final bool success;

  /// The server's reason when the redemption was rejected, if supplied.
  final String? rejectionReason;

  /// The ID of the redemption recorded by the server, if supplied.
  final String? redemptionId;

  /// The server's description of the redeemer's reward, if supplied.
  final String? rewardSummary;

  /// Whether the server queued a reward for a referrer, if reported.
  final bool? referrerRewardQueued;
}

/// Subscriber-facing operations using the current project's user session.
final class AnythinkPayments {
  AnythinkPayments._(this._client);
  final AnythinkClient _client;
  static const _path = ['integrations', 'anythinkpay'];

  /// Returns the project catalog visible to the active user.
  /// [activeOnly] filters out inactive plans after the server returns the catalog.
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

  /// Lists points and credit balances for the active user.
  Future<List<AnythinkBalance>> listMyBalances() async => _decode(
    await _client._request(AnythinkMethod.get, [..._path, 'balances', 'me']),
    (json) => _objects(json, AnythinkBalance._),
  );

  /// Gets available providers for the app's platform and optional storefront.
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
