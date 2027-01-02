import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';

import '../feedback_service/campaign.dart';
import '../version_skew/home_server_answers.dart';
import '../version_skew/known_names.dart';

/// Every campaign as it stands, and every repo one can cover.
class const CampaignsReading({
  required final List<Campaign> campaigns,
  required final List<String> repos,
}) {
  factory fromJson(Map<String, dynamic> json) => CampaignsReading(
    campaigns: (json['campaigns'] as List<dynamic>).readEach(Campaign.fromJson),
    // Left out by a service from before campaigns kept lists.
    repos: (json['repos'] as List<dynamic>? ?? const []).cast<String>(),
  );
}

/// What the apps ask of the feedback service about campaigns. Each throws as
/// [FeedbackService.request] does, and each change answers with how all then
/// stand.
extension CampaignRequests on FeedbackService {
  Future<CampaignsReading> fetchCampaigns() =>
      requestJson('GET', '/campaigns', CampaignsReading.fromJson);

  /// With its design.
  Future<Win> fetchWin(String campaignId, String winId) =>
      requestJson('GET', '/campaigns/$campaignId/wins/$winId', Win.fromJson);

  /// Makes the campaign when there is none with its id.
  Future<CampaignsReading> saveCampaign(Campaign campaign) =>
      _change('PUT', campaign.id, '', {
        'name': campaign.name,
        'words': campaign.words,
        'weekdays': campaign.schedule.weekdays.toList(),
        'minuteOfDay': campaign.schedule.minuteOfDay,
        'leftOutRepos': campaign.leftOutRepos.toList(),
        'isOn': campaign.isOn,
      });

  Future<CampaignsReading> deleteCampaign(String campaignId) =>
      _change('DELETE', campaignId, '');

  /// The Mac then files the updates within a minute, when it is awake.
  Future<CampaignsReading> updateListsNow(String campaignId) =>
      _change('POST', campaignId, '/request-run', const {});

  /// Files the wins of [repo] named by [winIds] as the user's feedback, as one
  /// item or one each, with their [words]. Without [winIds], the words alone
  /// say what of the list to file. The same [requestId] files once.
  Future<CampaignsReading> fileWins(
    String campaignId, {
    required String requestId,
    required String repo,
    required List<String> winIds,
    required String words,
    required bool isOne,
  }) => _change('POST', campaignId, '/file', {
    'id': requestId,
    'repo': repo,
    'winIds': winIds,
    'words': words,
    'isOne': isOne,
  });

  /// It never comes back on a list.
  Future<CampaignsReading> takeWinOff(
    String campaignId,
    String winId, {
    required String reason,
  }) =>
      _change('POST', campaignId, '/wins/$winId/take-off', {'reason': reason});

  Future<CampaignsReading> _change(
    String method,
    String campaignId,
    String action, [
    Map<String, Object?>? body,
  ]) => requestJson(
    method,
    '/campaigns/$campaignId$action',
    CampaignsReading.fromJson,
    body: body == null ? null : jsonEncode(body),
  );
}
