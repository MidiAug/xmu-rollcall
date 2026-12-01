import 'notice_models.dart';

/// Curated public XMU university and college notice feeds.
const List<NoticeSource> campusNoticeSources = <NoticeSource>[
  NoticeSource(
    id: 'jwc',
    title: '教务处',
    category: NoticeSourceCategory.university,
    listUrl: 'https://jwc.xmu.edu.cn/jwtz.htm',
    baseUrl: 'https://jwc.xmu.edu.cn/',
    defaultForUndergrad: true,
    defaultForGrad: false,
  ),
  NoticeSource(
    id: 'gs',
    title: '研究生院',
    category: NoticeSourceCategory.university,
    listUrl: 'https://gs.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://gs.xmu.edu.cn/',
    defaultForUndergrad: false,
    defaultForGrad: true,
  ),
  NoticeSource(
    id: 'xsc',
    title: '学生处',
    category: NoticeSourceCategory.university,
    listUrl: 'https://xsc.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://xsc.xmu.edu.cn/',
    defaultForUndergrad: true,
    defaultForGrad: true,
  ),
  NoticeSource(
    id: 'informatics',
    title: '信息学院',
    category: NoticeSourceCategory.college,
    listUrl: 'https://informatics.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://informatics.xmu.edu.cn/',
    collegeKeywords: <String>['信息', '计算机', '软件', '人工智能', '网络空间', '电子信息'],
  ),
  NoticeSource(
    id: 'soe',
    title: '经济学院',
    category: NoticeSourceCategory.college,
    listUrl: 'https://soe.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://soe.xmu.edu.cn/',
    collegeKeywords: <String>['经济', '王亚南', 'wise', '金融', '财政', '统计'],
  ),
  NoticeSource(
    id: 'law',
    title: '法学院',
    category: NoticeSourceCategory.college,
    listUrl: 'https://law.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://law.xmu.edu.cn/',
    collegeKeywords: <String>['法学', '法学院'],
  ),
  NoticeSource(
    id: 'cm',
    title: '材料学院',
    category: NoticeSourceCategory.college,
    listUrl: 'https://cm.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://cm.xmu.edu.cn/',
    collegeKeywords: <String>['材料'],
  ),
  NoticeSource(
    id: 'coe',
    title: '海洋与地球学院',
    category: NoticeSourceCategory.college,
    listUrl: 'https://coe.xmu.edu.cn/tzgg.htm',
    baseUrl: 'https://coe.xmu.edu.cn/',
    collegeKeywords: <String>['海洋', '地球'],
  ),
];

/// Looks up a registered source by its stable [id].
NoticeSource? noticeSourceById(String id) {
  for (final source in campusNoticeSources) {
    if (source.id == id) return source;
  }
  return null;
}

/// Computes the default subscribed source IDs based on cached student profile.
///
/// - Graduate students get graduate university feeds (`gs`, `xsc`).
/// - Undergraduate students get undergraduate university feeds (`jwc`, `xsc`).
/// - Unknown education level enables all university feeds (`jwc`, `gs`, `xsc`).
/// - Matching college feeds are added automatically when [college] is present.
Set<String> defaultSubscribedSourceIds({
  String college = '',
  String studentLevel = '',
}) {
  final level = studentLevel.trim().toLowerCase();
  final isGrad =
      level.contains('研') ||
      level.contains('硕') ||
      level.contains('博') ||
      level.contains('grad') ||
      level.contains('master') ||
      level.contains('phd');
  final isUndergrad =
      !isGrad &&
      (level.contains('本') ||
          level.contains('学士') ||
          level.contains('undergrad'));

  final ids = <String>{};
  for (final source in campusNoticeSources) {
    if (source.category == NoticeSourceCategory.university) {
      if (isGrad) {
        if (source.defaultForGrad) ids.add(source.id);
      } else if (isUndergrad) {
        if (source.defaultForUndergrad) ids.add(source.id);
      } else {
        ids.add(source.id);
      }
    } else if (source.matchesCollege(college)) {
      ids.add(source.id);
    }
  }
  return ids;
}
