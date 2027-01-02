import 'dart:convert';

import 'package:ethan_sync/ethan_sync.dart';

import '../feedback_service/campaign.dart';

/// Every campaign as it stands, and every repo one can cover.
class const CampaignsReading({
  required final List<Campaign> campaigns,
  required final List<String> repos,
}) {
  factory _of(String body) {
    final json = jsonDecode(body) as Map<String, dynamic>;
    return CampaignsReading(
      campaigns: [
        for (final campaign in json['campaigns'] as List<dynamic>)
          Campaign.fromJson(campaign as Map<String, dynamic>),
      ],
      // Left out by a service from before campaigns kept lists.
      repos: (json['repos'] as List<dynamic>? ?? const []).cast<String>(),
    );
  }
}

/// What the apps ask of the feedback service about campaigns. Each throws as
/// [FeedbackService.request] does, and each change answers with how all then
/// stand.
extension CampaignRequests on FeedbackService {
  Future<CampaignsReading> fetchCampaigns() async =>
      CampaignsReading._of((await request('GET', '/campaigns')).body);

  /// With its design.
  Future<Win> fetchWin(String campaignId, String winId) async => Win.fromJson(
    jsonDecode(
      (await request('GET', '/campaigns/$campaignId/wins/$winId')).body,
    ) as Map<String, dynamic>,
  );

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
  ]) async => CampaignsReading._of(
    (await request(
      method,
      '/campaigns/$campaignId$action',
      body: body == null ? null : jsonEncode(body),
    )).body,
  );
}
