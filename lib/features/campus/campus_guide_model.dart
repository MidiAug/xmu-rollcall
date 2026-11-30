enum CampusGuideKind { service, steps, choices, directory }

class CampusGuideLink {
  const CampusGuideLink({
    required this.title,
    required this.url,
    this.detail = '',
  });
  final String title, url, detail;
}

class CampusGuideFact {
  const CampusGuideFact({required this.label, required this.value});
  final String label, value;
}

class CampusGuideSection {
  const CampusGuideSection({required this.title, required this.paragraphs});
  final String title;
  final List<String> paragraphs;
}

/// Curated summaries and routes; the original pages remain the source of policy.
class CampusGuide {
  const CampusGuide({
    required this.id,
    required this.title,
    required this.category,
    required this.audience,
    required this.summary,
    required this.steps,
    required this.keywords,
    required this.source,
    required this.sourceUrl,
    required this.checkedAt,
    this.serviceTitle,
    this.serviceUrl,
    this.community = false,
    this.kind = CampusGuideKind.steps,
    this.links = const [],
    this.facts = const [],
    this.factsTitle = '基本信息',
    this.stepsTitle,
    this.sections = const [],
  });
  final String id,
      title,
      category,
      audience,
      summary,
      keywords,
      source,
      sourceUrl;
  final List<String> steps;
  final String? serviceTitle, serviceUrl;
  final bool community;
  final CampusGuideKind kind;
  final List<CampusGuideLink> links;
  final List<CampusGuideFact> facts;
  final String factsTitle;
  final String? stepsTitle;
  final String checkedAt;
  final List<CampusGuideSection> sections;
  String get searchText =>
      '$title $category $audience $summary $keywords $factsTitle ${stepsTitle ?? ''} ${steps.join(' ')} ${sections.map((e) => '${e.title} ${e.paragraphs.join(' ')}').join(' ')} $source ${links.map((e) => '${e.title} ${e.detail}').join(' ')} ${facts.map((e) => '${e.label} ${e.value}').join(' ')}';
}
