bool campusSearchMatches(String query, String content) {
  String clean(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[\s，。？！?、（）()]'), '');
  final normalized = clean(content);
  final terms = query
      .split(RegExp(r'[\s，。？！?、（）()]+'))
      .map(
        (term) => clean(term).replaceAll(
          RegExp('怎么算|怎么用|在哪里|在哪儿|在哪|哪里|多长时间|多久|怎么|如何|打开|查询|使用|我要|帮我|设置|说明|帮助'),
          '',
        ),
      )
      .where((term) => term.isNotEmpty);
  return terms.every((term) {
    if (normalized.contains(term)) return true;
    // Chinese questions have no spaces: allow complete words occurring in
    // different fields, e.g. 图书馆 + 暂离, without matching single characters.
    if (term.length < 4 ||
        term.length > 32 ||
        !RegExp(r'^[\u4e00-\u9fff]+$').hasMatch(term)) {
      return false;
    }
    final matched = List<bool>.filled(term.length + 1, false)..[0] = true;
    for (var end = 2; end <= term.length; end++) {
      for (var start = 0; start <= end - 2; start++) {
        if (matched[start] && normalized.contains(term.substring(start, end))) {
          matched[end] = true;
          break;
        }
      }
    }
    return matched.last;
  });
}
