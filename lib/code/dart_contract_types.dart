/// The names a checkout declares as interfaces and as abstract classes. A use
/// of one reads in its own color, and only its declaration, often in another
/// file, says which it is.
class const DartContractTypes({
  final Set<String> interfaces = const {},
  final Set<String> abstractClasses = const {},
}) {
  /// Matches the line that declares one, as `git grep -E` reads it too.
  static const declarationPattern =
      r'^ *((abstract|base|sealed) )*(interface|abstract|sealed)( (base|interface|mixin))* class [A-Za-z0-9_]+';

  factory fromDeclarations(Iterable<String> sourceLines) {
    final interfaces = <String>{};
    final abstractClasses = <String>{};
    for (final line in sourceLines) {
      final String? declaration = RegExp(declarationPattern).stringMatch(line);
      if (declaration == null) continue;
      final List<String> words = declaration.trim().split(' ');
      (words.contains('interface') ? interfaces : abstractClasses).add(
        words.last,
      );
    }
    return DartContractTypes(
      interfaces: interfaces,
      abstractClasses: abstractClasses,
    );
  }

  factory fromJson(Map<String, dynamic> json) => DartContractTypes(
    interfaces: (json['interfaces'] as List<dynamic>).cast<String>().toSet(),
    abstractClasses: (json['abstractClasses'] as List<dynamic>)
        .cast<String>()
        .toSet(),
  );

  Map<String, Object?> toJson() => {
    'interfaces': interfaces.toList(),
    'abstractClasses': abstractClasses.toList(),
  };

  DartContractTypes including(DartContractTypes other) => DartContractTypes(
    interfaces: interfaces.union(other.interfaces),
    abstractClasses: abstractClasses.union(other.abstractClasses),
  );
}
