import 'package:ethan_ui/ethan_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../deploy/deploy.dart';
import '../deploy/deploy_errors.dart';
import '../deploy/deploy_job.dart';
import '../deploy/deploy_platform.dart';
import '../deploy/deploy_trigger.dart';
import '../deploy/job_screen.dart';
import '../phone/deploy_http_client.dart';
import 'active_deploy_watch.dart';
import 'workbench_project.dart';

/// Starts deploys, or enqueues them when busy, and shows an ongoing one.
class ProjectDeployFlow({
  required final DeployTrigger trigger,
  required final ActiveDeployWatch activeDeploy,

  /// Shows an ongoing deploy in the Deploys tab (the Mac). A deploy started
  /// there then leaves the project list on screen. Null shows both a started
  /// and an ongoing deploy on [JobScreen] (the phone).
  final void Function(DeployJob job)? showInDeploysTab,
}) {
  Future<void> showOngoingDeploy(
    BuildContext context,
    DeployJob job, {
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    activeDeploy.remember(job);
    if (showInDeploysTab != null) {
      showInDeploysTab!(job);
      return;
    }
    await _showJobScreen(
      context,
      job,
      afterJobScreenClosed: afterJobScreenClosed,
    );
  }

  Future<void> _showStartedDeploy(
    BuildContext context,
    DeployJob job, {
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    activeDeploy.remember(job);
    if (showInDeploysTab != null) return;
    await _showJobScreen(
      context,
      job,
      afterJobScreenClosed: afterJobScreenClosed,
    );
  }

  Future<void> _showJobScreen(
    BuildContext context,
    DeployJob job, {
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => JobScreen(trigger: trigger, initialJob: job),
      ),
    );
    await afterJobScreenClosed();
  }

  Future<void> startChangedDeploys(
    BuildContext context, {
    required List<WorkbenchProject> projects,
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    final changedDeploys = [
      for (final project in projects)
        for (final platform in project.changedPlatforms)
          _ChangedDeploy(project: project, platform: platform),
    ];
    if (changedDeploys.isEmpty) {
      if (context.mounted) {
        context.textSnackBar('No changed deploys.');
      }
      return;
    }

    final batchId = DeployJob.newId();
    DeployJob? firstStarted;
    for (final changedDeploy in changedDeploys) {
      if (!context.mounted) return;
      if (activeDeploy.ongoing?.status.isActiveRunner == true &&
          activeDeploy.ongoing?.projectId == changedDeploy.project.projectId &&
          activeDeploy.ongoing?.platform == changedDeploy.platform) {
        continue;
      }
      final DeployJob? alreadyWaiting = activeDeploy.waitingFor(
        projectId: changedDeploy.project.projectId,
        platformName: changedDeploy.platform.name,
      );
      if (alreadyWaiting != null && !alreadyWaiting.isHeld) continue;
      try {
        final job = await trigger.startDeploy(
          projectId: changedDeploy.project.projectId,
          deploy: Deploy.full(
            platform: changedDeploy.platform,
            batchId: batchId,
          ),
        );
        if (!job.status.isWaiting) firstStarted ??= job;
        await activeDeploy.refresh();
      } on DeployAlreadyQueued {
        await activeDeploy.refresh();
      } on DeployAlreadyRunning {
        await activeDeploy.refresh();
      } on ServerRequestException catch (error) {
        if (!context.mounted) return;
        if (error.isUnauthorized) {
          await trigger.onUnauthorized?.call();
          return;
        }
        context.textSnackBar(error.message);
        return;
      } catch (error) {
        if (!context.mounted) return;
        context.textSnackBar(error.toString());
        return;
      }
    }

    if (!context.mounted) return;
    if (firstStarted != null) {
      await _showStartedDeploy(
        context,
        firstStarted,
        afterJobScreenClosed: afterJobScreenClosed,
      );
    }
  }

  Future<void> startDeploy(
    BuildContext context, {
    required WorkbenchProject project,
    required DeployPlatform platform,
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    final ongoing = activeDeploy.ongoing;
    if (ongoing != null &&
        ongoing.status.isActiveRunner &&
        ongoing.projectId == project.projectId &&
        ongoing.platform == platform) {
      await showOngoingDeploy(
        context,
        ongoing,
        afterJobScreenClosed: afterJobScreenClosed,
      );
      return;
    }

    final alreadyWaiting = activeDeploy.waitingFor(
      projectId: project.projectId,
      platformName: platform.name,
    );
    // One held for other sessions begins when a person asks for it.
    if (alreadyWaiting != null &&
        !alreadyWaiting.isHeld &&
        alreadyWaiting.asDeploy.batchId == null) {
      if (!context.mounted) return;
      context.textSnackBar(
        'Already queued: ${project.name} (${platform.label})',
      );
      return;
    }

    try {
      final job = await trigger.startDeploy(
        projectId: project.projectId,
        deploy: Deploy.full(platform: platform),
      );
      if (!context.mounted) return;
      if (job.status.isWaiting) {
        await activeDeploy.refresh();
        return;
      }
      await _showStartedDeploy(
        context,
        job,
        afterJobScreenClosed: afterJobScreenClosed,
      );
    } on DeployAlreadyQueued catch (error) {
      if (!context.mounted) return;
      await activeDeploy.refresh();
      if (!context.mounted) return;
      context.textSnackBar(error.toString());
    } on DeployAlreadyRunning catch (error) {
      if (!context.mounted) return;
      await _showConflictingJob(
        context,
        error,
        afterJobScreenClosed: afterJobScreenClosed,
      );
    } on ServerRequestException catch (error) {
      if (!context.mounted) return;
      if (error.isUnauthorized) {
        await trigger.onUnauthorized?.call();
        return;
      }
      if (error.statusCode == 409) {
        await activeDeploy.refresh();
        if (!context.mounted) return;
        final refreshed = activeDeploy.ongoing;
        if (refreshed != null) {
          await showOngoingDeploy(
            context,
            refreshed,
            afterJobScreenClosed: afterJobScreenClosed,
          );
          return;
        }
      }
      if (!context.mounted) return;
      context.textSnackBar(error.message);
    } catch (error) {
      if (!context.mounted) return;
      context.textSnackBar(error.toString());
    }
  }

  Future<void> _showConflictingJob(
    BuildContext context,
    DeployAlreadyRunning error, {
    required Future<void> Function() afterJobScreenClosed,
  }) async {
    final knownJob = error.job;
    if (knownJob != null) {
      await showOngoingDeploy(
        context,
        knownJob,
        afterJobScreenClosed: afterJobScreenClosed,
      );
      return;
    }
    try {
      final job = await trigger.fetchJob(error.jobId);
      if (!context.mounted) return;
      await showOngoingDeploy(
        context,
        job,
        afterJobScreenClosed: afterJobScreenClosed,
      );
    } catch (_) {
      await activeDeploy.refresh();
      final ongoing = activeDeploy.ongoing;
      if (ongoing != null && context.mounted) {
        await showOngoingDeploy(
          context,
          ongoing,
          afterJobScreenClosed: afterJobScreenClosed,
        );
      }
    }
  }
}

class const _ChangedDeploy({
  required final WorkbenchProject project,
  required final DeployPlatform platform,
});
