import 'dart:convert';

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

  /// What the user says to it: a session at work on the investigation reads it,
  /// a finished campaign takes another round, and one under way at level
  /// Campaign keeps it for its next step.
  Future<Campaign> redirectCampaign(String id, String note) => _campaignAnswer(
    'POST',
    '/campaigns/$id/note',
    {'id': randomId(), 'text': note},
  );

  /// One that had run out of them goes on.
  Future<Campaign> limitCampaign(String id, CampaignLimits limits) =>
      _campaignAnswer('POST', '/campaigns/$id/limits', limits.toJson());

  /// What its account says now is no longer new.
  Future<void> markCampaignSeen(String id) =>
      request('POST', '/campaigns/$id/seen');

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
