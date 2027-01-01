/// The names of the backup problems that both the Mac and the home server can
/// see. Both name an alert by them, so that one cause is pushed once.
library;

const lastBackupFailed = 'Last backup failed';
const restoreCheckFailed = 'Restore check failed';
const nightlyBackupsStopped = 'Nightly backups have stopped';
const restoreCheckOverdue = 'Restore check overdue';
const homeServerWarning = 'Home server warning';

/// [databaseName] is null for a problem with all of them.
String backupAlertCause(String? databaseName, String label) =>
    'backup:$databaseName:$label';
