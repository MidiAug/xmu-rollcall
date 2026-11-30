import 'package:flutter/material.dart';
import 'package:xmu_rollcall/core/theme/app_tokens.dart';

/// 生活服务的模块目录。现在只有小灵龙（校园卡、宿舍电费），以后接入别的服务
/// 就往这里加模块；页面按顺序渲染，不存在空壳占位模块。
class LifeServiceAction {
  const LifeServiceAction({
    required this.label,
    this.path,
    this.notice,
    this.cardDetail = false,
  });

  final String label;

  /// 已知的小灵龙 H5 路径；为空时落到服务大厅，由学校下发的菜单去找。
  final String? path;

  /// 已知路径缺失时给一句原因，避免点了没反应。
  final String? notice;

  /// 打开原生「校园卡详情」，留在软件里处理，不跳网页。
  final bool cardDetail;
}

class LifeServiceModule {
  const LifeServiceModule({
    required this.id,
    required this.source,
    required this.title,
    required this.icon,
    required this.actions,
  });

  final String id;

  /// 数据来源，如「小灵龙」。
  final String source;
  final String title;
  final IconData icon;
  final List<LifeServiceAction> actions;
}

const lifeServiceModules = <LifeServiceModule>[
  LifeServiceModule(
    id: 'xiaolinglong-card',
    source: '小灵龙',
    title: '校园卡',
    icon: AppIcons.serviceCard,
    actions: [
      LifeServiceAction(label: '账户与余额', cardDetail: true),
      LifeServiceAction(label: '充值', path: '/PPage/Account'),
      LifeServiceAction(
        label: '使用记录',
        notice: '流水由学校 H5 渲染，进服务大厅后按菜单进入',
      ),
      LifeServiceAction(
        label: '我的账单',
        notice: '账单页由学校 H5 渲染，进服务大厅后按菜单进入',
      ),
      LifeServiceAction(
        label: '修改密码',
        notice: '改密在官方 H5 内完成，进服务大厅后按菜单进入',
      ),
      LifeServiceAction(
        label: '挂失',
        notice: '挂失入口由学校 H5 下发，进服务大厅后按菜单进入',
      ),
    ],
  ),
  LifeServiceModule(
    id: 'xiaolinglong-power',
    source: '小灵龙',
    title: '宿舍电费',
    icon: AppIcons.battery,
    actions: [
      LifeServiceAction(
        label: '电量与缴费',
        notice: '电费页由学校 H5 下发，进服务大厅后按菜单进入',
      ),
      LifeServiceAction(
        label: '使用记录',
        notice: '用电记录由学校 H5 渲染，进服务大厅后按菜单进入',
      ),
    ],
  ),
  LifeServiceModule(
    id: 'xiaolinglong-rice',
    source: '小灵龙',
    title: '免费米饭',
    icon: AppIcons.serviceGuides,
    actions: [
      LifeServiceAction(
        label: '米饭账单',
        notice: '学校定制的米饭账单页，进服务大厅后按菜单进入',
      ),
    ],
  ),
  LifeServiceModule(
    id: 'elec-app',
    source: '企业微信',
    title: '宿舍电量明细',
    icon: AppIcons.battery,
    actions: [
      LifeServiceAction(
        label: '电费应用',
        path: 'https://elec-app.xmu.edu.cn/sdk/bill',
        notice: '这套电费应用只在企业微信里放行（微信 OAuth），浏览器打开会停在授权页',
      ),
    ],
  ),
];

LifeServiceModule? lifeServiceModuleById(String id) {
  for (final module in lifeServiceModules) {
    if (module.id == id) return module;
  }
  return null;
}


