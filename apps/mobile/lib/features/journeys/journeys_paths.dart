import 'package:ourney_core/ourney_core.dart';

import '../../app/app_routes.dart';
import 'data/journeys_providers.dart';

/// Sub-paths of the journeys feature that have no `AppRoutes` constant.
/// They live under the feature's own prefixes (`/journeys`, `/journey`).
abstract final class JourneysPaths {
  /// Create form seeded from a template: `/journeys/new/<template wire name>`.
  static String newFromTemplate(TemplateId id) =>
      '${AppRoutes.journeyNew}/${id.wireName}';

  /// Create form seeded with the Couple Rituals preset (`TemplateId.custom`
  /// with `💞` emoji): `/journeys/new/couple`.
  static String get newCoupleRitual => '${AppRoutes.journeyNew}/couple';

  /// Full-screen photo of one day: `/journey/<id>/day/<YYYY-MM-DD>`.
  static String day(
    String journeyId,
    LocalDate date, {
    String? photoId,
    String? milestoneId,
  }) => Uri(
    path: '${AppRoutes.journey(journeyId)}/day/$date',
    queryParameters: photoId == null && milestoneId == null
        ? null
        : {'photo': ?photoId, 'milestone': ?milestoneId},
  ).toString();

  /// Journey home (same as `AppRoutes.journey`).
  static String home(String journeyId) => AppRoutes.journey(journeyId);

  static String search(String journeyId) => '${home(journeyId)}/search';

  static String milestones(String journeyId, [String? milestoneId]) =>
      '${home(journeyId)}/milestones${milestoneId == null ? '' : '/$milestoneId'}';

  static String addToMilestone(String journeyId, String photoId) => Uri(
    path: milestones(journeyId),
    queryParameters: {'photo': photoId},
  ).toString();

  /// Edit screen (Figma `JourneyEditScreen`): `/journey/<id>/edit`.
  static String edit(String journeyId) =>
      '${AppRoutes.journey(journeyId)}/edit';

  /// End-of-journey story (Figma `JourneyWrappedScreen`):
  /// `/journey/<id>/wrapped`.
  static String wrapped(String journeyId) =>
      '${AppRoutes.journey(journeyId)}/wrapped';

  /// Camera with [journeyId] preselected (also stored in
  /// `camera.lastJourneyId`, see README.md).
  static String captureFor(String journeyId) => Uri(
    path: AppRoutes.capture,
    queryParameters: {captureJourneyParam: journeyId},
  ).toString();
}
