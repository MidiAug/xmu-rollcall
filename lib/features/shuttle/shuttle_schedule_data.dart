import 'shuttle_models.dart';

/// Reference notice shown alongside shuttle timetables.
const shuttleScheduleNotice = '常规教学周参考时刻，以翔安校区管委会最新通知为准';

/// Official Xiang'an Campus Management Committee portal for latest notices.
final Uri shuttleOfficialInfoUrl = Uri.parse('https://xaxq.xmu.edu.cn');

/// Student boarding rules displayed in the collapsible disclosure section.
const shuttleStudentBoardingRules = <String>[
  '跨校区班车以教职工优先，有余座时学生可在末站排队刷卡乘车。',
  '乘车前请准备好本人校园卡，并配合车队现场引导有序候车与上下车。',
  '表内发车时间为始发站参考时刻，途经站点到站时间会随路况浮动，建议提前 5 至 10 分钟候车。',
  '寒暑假、法定节假日及学校调休期间班次可能临时调整，出行前请核对翔安校区管委会最新通知。',
];

const _simingEastStops = <String>[
  '思明东区',
  '海滨',
  '白城',
  '建文楼',
  '西校门',
  '名仕园',
  '海韵',
  '仓里',
  '高林',
  '能源学院',
  '学武楼',
  '德旺图书馆',
  '生科院',
  '医学院',
  '药学院',
  '信息学院',
  '新工科大楼',
];

const _simingQianpuStops = <String>[
  '前埔南区',
  '会展',
  '五缘湾',
  '肖厝',
  '能源学院',
  '学武楼',
  '德旺图书馆',
  '生科院',
  '医学院',
  '药学院',
  '信息学院',
  '新工科大楼',
];

const _xianganToSimingEastStops = <String>[
  '新工科大楼',
  '信息学院',
  '药学院',
  '医学院',
  '生科院',
  '德旺图书馆',
  '学武楼',
  '能源学院',
  '高林',
  '仓里',
  '海韵',
  '名仕园',
  '西校门',
  '建文楼',
  '白城',
  '海滨',
  '思明东区',
];

const _xianganToSimingQianpuStops = <String>[
  '新工科大楼',
  '信息学院',
  '药学院',
  '医学院',
  '生科院',
  '德旺图书馆',
  '学武楼',
  '能源学院',
  '肖厝',
  '五缘湾',
  '会展',
  '前埔南区',
];

/// Reference shuttle routes between Siming and Xiang'an campuses.
const shuttleRoutes = <ShuttleRoute>[
  ShuttleRoute(
    id: 'siming_east_to_xiangan',
    name: '东区线',
    direction: ShuttleDirection.simingToXiangan,
    stops: _simingEastStops,
    weekdayTimes: <String>[
      '06:40',
      '07:00',
      '07:30',
      '08:20',
      '09:30',
      '11:30',
      '13:00',
      '14:30',
      '16:20',
      '17:30',
      '19:30',
      '21:10',
    ],
    weekendTimes: <String>[
      '07:30',
      '09:00',
      '11:30',
      '14:00',
      '17:00',
      '20:30',
    ],
    note: '经思明校内主要站点与海韵园区，直达翔安校区各教学楼及学院',
  ),
  ShuttleRoute(
    id: 'siming_qianpu_to_xiangan',
    name: '前埔线',
    direction: ShuttleDirection.simingToXiangan,
    stops: _simingQianpuStops,
    weekdayTimes: <String>[
      '06:50',
      '07:20',
      '08:30',
      '12:00',
      '13:30',
      '17:00',
      '20:00',
    ],
    weekendTimes: <String>[
      '08:00',
      '13:30',
      '17:30',
    ],
    note: '经前埔南区、会展与五缘湾片区，适合岛内东侧乘车前往翔安校区',
  ),
  ShuttleRoute(
    id: 'xiangan_to_siming_east',
    name: '东区线（返程）',
    direction: ShuttleDirection.xianganToSiming,
    stops: _xianganToSimingEastStops,
    weekdayTimes: <String>[
      '07:10',
      '08:30',
      '10:30',
      '12:15',
      '13:40',
      '15:30',
      '16:50',
      '17:40',
      '18:30',
      '20:00',
      '21:20',
      '22:00',
    ],
    weekendTimes: <String>[
      '08:30',
      '10:30',
      '13:00',
      '16:00',
      '18:30',
      '21:30',
    ],
    note: '自翔安新工科大楼始发，依次经德旺图书馆、学武楼与海韵返回思明东区',
  ),
  ShuttleRoute(
    id: 'xiangan_to_siming_qianpu',
    name: '前埔线（返程）',
    direction: ShuttleDirection.xianganToSiming,
    stops: _xianganToSimingQianpuStops,
    weekdayTimes: <String>[
      '08:00',
      '12:15',
      '16:50',
      '17:50',
      '19:00',
      '21:30',
    ],
    weekendTimes: <String>[
      '09:30',
      '15:30',
      '19:30',
    ],
    note: '自翔安校区始发，经肖厝、五缘湾与会展返回前埔南区',
  ),
];

/// Returns all routes matching [direction].
List<ShuttleRoute> shuttleRoutesForDirection(ShuttleDirection direction) =>
    shuttleRoutes
        .where((route) => route.direction == direction)
        .toList(growable: false);
