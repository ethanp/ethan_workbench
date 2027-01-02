import 'package:shelf/shelf.dart';

import '../version_skew/workbench_version.dart';

/// States the daemon's version on every answer, refusals and streams included,
/// so that an app of another version can tell why it cannot read one.
Middleware versionHeaderMiddleware() =>
    (innerHandler) =>
        (request) async =>
            (await innerHandler(request))
                .change(headers: WorkbenchVersion.headers);
