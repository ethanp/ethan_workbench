import 'package:powersync_core/powersync_core.dart';

/// Client mirror of `db/init.sql`. PowerSync adds `id` automatically.
final Schema workbenchSchema = Schema([
  Table('deploy_runs', [
    Column.text('project_id'),
    Column.text('project_name'),
    Column.text('platform'),
    Column.integer('force'),
    Column.text('status'),
    Column.text('source_hash'),
    Column.integer('started_at'),
    Column.integer('finished_at'),
    Column.integer('exit_code'),
    Column.text('log'),
    Column.text('stage_durations'),
    Column.text('batch_id'),
    Column.text('queue_wait'),
    Column.integer('requested_at'),
    Column.integer('dispatched_at'),
    Column.text('checklist'),
    Column.text('requested_by'),
    Column.text('changes'),
  ]),
  Table('deploy_state', [
    Column.text('project_id'),
    Column.text('platform'),
    Column.text('source_hash'),
    Column.text('last_status'),
    Column.integer('last_deployed_at'),
    Column.text('last_run_id'),
  ]),
  Table('mac_status', [Column.text('report'), Column.integer('changed_at')]),
  Table('project_icons', [Column.text('png_base64')]),
]);
