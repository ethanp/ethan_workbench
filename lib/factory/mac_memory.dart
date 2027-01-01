/// How much memory and swap this Mac has and uses, in binary gigabytes.
class const MacMemory({
  required final double totalGB,

  /// App, wired and compressed memory, as Activity Monitor counts it. The rest,
  /// cached files included, is free for a new process.
  required final double usedGB,
  required final double swapTotalGB,
  required final double swapUsedGB,
}) {
  /// From `vm_stat` and `sysctl -n hw.memsize vm.swapusage`.
  factory fromSystemOutput({required String vmStat, required String sysctl}) {
    int pages(String name) =>
        int.parse(RegExp('$name:\\s+(\\d+)').firstMatch(vmStat)![1]!);
    final int pageBytes = int.parse(
      RegExp(r'page size of (\d+) bytes').firstMatch(vmStat)![1]!,
    );
    final swap = RegExp(r'total = ([\d.]+)M\s+used = ([\d.]+)M')
        .firstMatch(sysctl)!;
    final int usedPages =
        pages('Anonymous pages') -
        pages('Pages purgeable') +
        pages('Pages wired down') +
        pages('Pages occupied by compressor');
    return MacMemory(
      totalGB: int.parse(sysctl.split('\n').first) / (1 << 30),
      usedGB: usedPages * pageBytes / (1 << 30),
      swapTotalGB: double.parse(swap[1]!) / 1024,
      swapUsedGB: double.parse(swap[2]!) / 1024,
    );
  }
}
