import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:ethan_sync/ethan_sync.dart';

import '../feedback_service/campaign.dart';
import '../feedback_service/random_id.dart';

/// What the apps ask of the feedback service about campaigns. Each throws as
/// [FeedbackService.request] does.
extension CampaignRequests on FeedbackService {
  /// Newest first.
  Future<List<Campaign>> fetchCampaigns() async => [
    for (final campaign
        in (jsonDecode((await request('GET', '/campaigns')).body)
                as Map<String, dynamic>)['campaigns']
            as List<dynamic>)
      Campaign.fromJson(campaign as Map<String, dynamic>),
  ];

  Future<Campaign> fetchCampaign(String id) =>
      _campaignAnswer('GET', '/campaigns/$id');

  Future<Campaign> commissionCampaign({
    required String objective,
    required String app,
    required bool isFactory,
    required CampaignLevel level,
  }) => _campaignAnswer('PUT', '/campaigns/${randomId()}', {
    'objective': objective,
    'app': app,
    'isFactory': isFactory,
    'level': level.name,
  });

  Future<Campaign> pauseCampaign(String id) =>
      _campaignAnswer('POST', '/campaigns/$id/pause');

  Future<Campaign> resumeCampaign(String id) =>
      _campaignAnswer('POST', '/campaigns/$id/resume');

  Future<Campaign> stopCampaign(String id) =>
      _campaignAnswer('POST', '/campaigns/$id/stop');

  Future<Campaign> dismissOpportunity(
    String id,
    String opportunityId, {
    String reason = '',
  }) => _campaignAnswer(
    'POST',
    '/campaigns/$id/opportunities/$opportunityId/dismiss',
    {'reason': reason},
  );

  /// Files the reverting of what its change shipped.
  Future<Campaign> revertOpportunity(String id, String opportunityId) =>
      _campaignAnswer(
        'POST',
        '/campaigns/$id/opportunities/$opportunityId/revert',
      );

  /// Files it as feedback of the user's.
  Future<Campaign> fileOpportunity(String id, String opportunityId) =>
      _campaignAnswer(
        'POST',
        '/campaigns/$id/opportunities/$opportunityId/file',
      );

  /// A follow-up on its investigation: a session at work reads it, and a
  /// finished investigation takes another round.
  Future<void> redirectCampaign(Campaign campaign, String note) => request(
    'PUT',
    '/feedback/${campaign.itemId}/follow-ups/${randomId()}',
    body: jsonEncode({
      'text': note,
      'sentAt': clock.now().toUtc().toIso8601String(),
    }),
  );

  Future<Campaign> _campaignAnswer(
    String method,
    String path, [
    Map<String, Object?>? body,
  ]) async => Campaign.fromJson(
    jsonDecode(
      (await request(
        method,
        path,
        body: body == null ? null : jsonEncode(body),
      )).body,
    ) as Map<String, dynamic>,
  );
}
