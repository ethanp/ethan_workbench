/// Blanks out credentials in changed lines before they are sent to the
/// language model that drafts commit messages.
///
/// It goes by shape: well-known token formats, private key blocks, passwords
/// in URLs, and literals assigned to a name that says it is a secret. A
/// credential that looks like ordinary text is not recognized. It would rather
/// blank out too much, since a message never needs the value.
class SecretRedaction() {
  static const placeholder = '[redacted]';

  static final RegExp _privateKeyStart = RegExp(
    r'-----BEGIN [A-Z ]*PRIVATE KEY',
  );
  static final RegExp _privateKeyEnd = RegExp(r'-----END [A-Z ]*PRIVATE KEY');

  static final RegExp _knownToken = RegExp(
    r'\b(?:'
    r'sk-[\w-]{16,}|[sr]k_(?:live|test)_\w{16,}|gh[pousr]_\w{20,}|'
    r'github_pat_\w{20,}|glpat-[\w-]{16,}|xox[a-z]-[\w-]{10,}|'
    r'(?:AKIA|ASIA)[A-Z0-9]{16}|AIza[\w-]{30,}|'
    r'eyJ[\w-]{8,}\.[\w-]{8,}\.[\w-]*'
    r')',
  );

  /// `://user:password@host`
  static final RegExp _urlPassword = RegExp(
    r'(://[^\s/:@]*:)([^\s/@<>$]+)(?=@)',
  );

  static final RegExp _bearer = RegExp(
    r'\b((?:Bearer|Basic) )([\w.~+/=-]{8,})',
    caseSensitive: false,
  );

  static const _secretName =
      r'''[\w.-]*(?:secret|passw(?:or)?d|passphrase|token|api[_-]?key|access[_-]?key|private[_-]?key|credential)[\w.-]*["']?\]?''';

  /// `clientSecret: 'value'`, `"api_key" = "value"`.
  static final RegExp _quotedAssignment = RegExp(
    '($_secretName'
    r'''\s*(?::|=>|=)\s*)(["'])((?:\\.|(?!\2).)+)\2''',
    caseSensitive: false,
  );

  /// `SERVER_PASSWORD=value` as env files and scripts write it. Upper case
  /// only: in code, `token = value` names a variable.
  static final RegExp _environmentAssignment = RegExp(
    r'''(\b[A-Z0-9_]*(?:SECRET|PASSWORD|PASSWD|PASSPHRASE|TOKEN|API_?KEY|ACCESS_KEY|PRIVATE_KEY|CREDENTIAL)[A-Z0-9_]*=)([^\s"'<$][^\s"']*)''',
  );

  var _insidePrivateKey = false;

  /// [line] without its credentials. Call it with a file's lines in order: a
  /// private key spans several.
  String redact(String line) {
    if (_insidePrivateKey || _privateKeyStart.hasMatch(line)) {
      _insidePrivateKey = !_privateKeyEnd.hasMatch(line);
      return placeholder;
    }
    return line
        .replaceAll(_knownToken, placeholder)
        .replaceAllMapped(_urlPassword, _keepingName)
        .replaceAllMapped(_bearer, _keepingName)
        .replaceAllMapped(
          _quotedAssignment,
          // `<token>` and `$token` stand in for a value.
          (match) => match[3]!.startsWith(RegExp(r'[<$]'))
              ? match[0]!
              : '${match[1]}${match[2]}$placeholder${match[2]}',
        )
        .replaceAllMapped(_environmentAssignment, _keepingName);
  }

  static String _keepingName(Match match) => '${match[1]}$placeholder';
}
