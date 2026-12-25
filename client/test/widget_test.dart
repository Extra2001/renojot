import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:renojot/app.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/core/format/money_format.dart';
import 'package:renojot/data/models/m2_models.dart';
import 'package:renojot/data/models/m3_models.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/finance/finance_controller.dart';
import 'package:renojot/features/items/item_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/records/compose_record_page.dart';
import 'package:renojot/features/records/record_controller.dart';
import 'package:renojot/features/site/site_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeAuthController extends AuthController {
  _FakeAuthController(this._initial);
  final AuthState _initial;

  @override
  AuthState build() => _initial;
}

class _FakeProjectController extends ProjectController {
  _FakeProjectController(this._initial);
  final ProjectState _initial;

  @override
  ProjectState build() => _initial;
}

class _FakeRecordController extends RecordController {
  _FakeRecordController(this._initial);
  final RecordListState _initial;

  @override
  RecordListState build() => _initial;
}

class _UploadingController extends _FakeRecordController {
  _UploadingController()
    : super(
        const RecordListState(
          projectId: 'p1',
          composeDraft: ComposeDraft(content: '照片说明', roomName: '餐厅'),
        ),
      );

  final submitted = Completer<void>();

  @override
  Future<({bool synced, bool queued, String? error})> submitRecord({
    required String content,
    required String roomName,
    String wallLabel = '',
    required String stageName,
    String visibility = 'family',
    required List<PickedAttachment> files,
    String? existingClientOpId,
  }) async {
    await submitted.future;
    return (synced: false, queued: false, error: '上传失败');
  }
}

class _FakeItemController extends ItemController {
  _FakeItemController(this._initial);
  final ItemListState _initial;

  @override
  ItemListState build() => _initial;
}

class _FakeFinanceController extends FinanceController {
  _FakeFinanceController(this._initial);
  final FinanceState _initial;

  @override
  FinanceState build() => _initial;
}

class _FakeSiteController extends SiteController {
  _FakeSiteController(this._initial);
  final SiteState _initial;

  @override
  SiteState build() => _initial;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('上传期间锁定正文和三个选填字段，失败后恢复编辑', (tester) async {
    final controller = _UploadingController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          projectControllerProvider.overrideWith(
            () => _FakeProjectController(const ProjectState()),
          ),
          recordControllerProvider.overrideWith(() => controller),
        ],
        child: const MaterialApp(home: ComposeRecordPage()),
      ),
    );
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(4));
    await tester.ensureVisible(find.text('保存记录'));
    await tester.tap(find.text('保存记录'));
    await tester.pump();
    expect(tester.widgetList<TextField>(fields).map((f) => f.enabled), [
      false,
      false,
      false,
      false,
    ]);
    controller.submitted.complete();
    await tester.pumpAndSettle();
    expect(tester.widgetList<TextField>(fields).map((f) => f.enabled), [
      true,
      true,
      true,
      true,
    ]);
    expect(find.text('餐厅'), findsOneWidget);
  });

  test('AppConfig 保存并规范化服务端地址', () async {
    final prefs = await SharedPreferences.getInstance();
    await AppConfig.saveBaseUrl(prefs, 'http://192.168.1.50:8090///');
    expect(AppConfig.loadBaseUrl(prefs), 'http://192.168.1.50:8090');
  });

  test('人民币整数分格式化与解析无浮点误差，区分 null 与 0', () {
    expect(formatYuanFromCents(null), '待定');
    expect(formatYuanFromCents(0), '¥0.00');
    expect(formatYuanFromCents(4345800), '¥43,458.00');
    expect(formatYuanFromCents(-70000), '-¥700.00');
    expect(parseYuanInputToCents(''), isNull);
    expect(parseYuanInputToCents('0'), 0);
    expect(parseYuanInputToCents('5,299.5'), 529950);
    expect(parseYuanInputToCents('4800.05'), 480005);
    expect(parseYuanInputToCents('-10'), -1);
  });

  test('SiteRecord 与角色映射解析正确', () {
    final rec = SiteRecord.fromJson({
      'id': 'rec1',
      'projectId': 'proj1',
      'createdBy': 'u2',
      'authorName': '家人乙',
      'content': '餐岛 4500',
      'roomName': '餐厅',
      'wallLabel': '北墙',
      'stageName': '定制',
      'visibility': 'family',
      'revision': 2,
      'clientOpId': 'op-1',
      'created': '2026-12-21T10:00:00Z',
      'updated': '2026-12-21T10:05:00Z',
      'attachments': [
        {
          'id': 'att1',
          'collectionId': 'col_att',
          'projectId': 'proj1',
          'recordId': 'rec1',
          'fileName': 'island.png',
          'originalName': '餐岛实拍.png',
          'mimeType': 'image/png',
          'sizeBytes': 12345,
          'created': '2026-12-21T10:00:00Z',
        },
      ],
    });
    expect(rec.content, '餐岛 4500');
    expect(rec.wallLabel, '北墙');
    expect(rec.revision, 2);
    expect(rec.attachments.length, 1);
    expect(rec.attachments.first.isImage, isTrue);
    expect(roleDisplayName('owner'), '所有者');
    expect(roleDisplayName('family_admin'), '家庭管理员');
    expect(roleDisplayName('collaborator'), '外部协作者');
    expect(roleDisplayName('guest'), '访客');
  });

  testWidgets('登录页在窄屏 360px 与 2.0x 大字号下不发生溢出且无技术术语', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
        child: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 800),
            textScaler: TextScaler.linear(2.0),
          ),
          child: const RenoJotApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新家记'), findsOneWidget);
    expect(find.text('登录'), findsWidgets);
    expect(find.text('忘记密码？'), findsOneWidget);
    expect(find.textContaining('当前服务器'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M4 我的页（所有者）展示 XLSX/ZIP 导出、容量与项目安全管理', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(1280, 900), 1.0);
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('导出完整项目表格（XLSX）'), findsOneWidget);
    expect(find.text('导出完整项目档案（ZIP，含全部原图）'), findsOneWidget);
    expect(find.text('附件存储容量'), findsOneWidget);
    expect(find.text('转让项目所有权'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('隐私与数据说明'), findsOneWidget);
    expect(find.text('注销账号'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M4 我的页（工长）隐藏家庭 XLSX/ZIP 导出与项目管理，保留阶段报告与隐私说明', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(1280, 900),
      1.0,
      role: 'collaborator',
    );
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();

    expect(find.text('导出完整项目表格（XLSX）'), findsNothing);
    expect(find.text('导出完整项目档案（ZIP，含全部原图）'), findsNothing);
    expect(find.text('删除当前项目'), findsNothing);
    expect(find.text('复制阶段施工报告（CSV）'), findsOneWidget);
    expect(find.text('隐私与数据说明'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 家庭成员在 360px 窄屏展示 5 入口、优先 4 条待办且无技术术语', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(360, 800), 1.5);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('物品'), findsOneWidget);
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('账本'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.textContaining('实时同步'), findsNothing);
    expect(find.textContaining('SSE'), findsNothing);
    expect(find.text('¥42,958.00'), findsOneWidget);

    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(find.text('当前优先待办'), findsOneWidget);
    expect(find.text('水电前确认洗烘尺寸'), findsOneWidget);
    expect(find.text('第5条不应占满首页'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 家庭成员在 360px 窄屏进入各主导航与施工页无溢出', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(360, 800), 1.5);

    for (final tab in ['物品', '记录', '账本', '我的']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (tab == '物品') {
        expect(find.text('加物品'), findsOneWidget);
        await tester.tap(find.text('洗烘一体机').first);
        await tester.pumpAndSettle();
        expect(find.text('候选型号'), findsOneWidget);
        expect(find.byTooltip('添加型号'), findsOneWidget);
        expect(find.byTooltip('更多操作'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      } else if (tab == '记录') {
        expect(find.text('随手拍'), findsOneWidget);
      } else if (tab == '账本') {
        expect(find.byTooltip('新增合同'), findsOneWidget);
        expect(find.byTooltip('调整预算上限'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.byTooltip('作废合同'), findsOneWidget);
        expect(find.byTooltip('作废变更单'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.byTooltip('冲正流水'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
    expect(find.byTooltip('输入邀请码'), findsOneWidget);
    expect(find.byTooltip('新建项目'), findsOneWidget);
    expect(find.byTooltip('重命名项目'), findsOneWidget);
    expect(find.byTooltip('邀请成员'), findsOneWidget);
    expect(find.text('重命名项目'), findsNothing);

    await tester.tap(find.text('首页').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('施工与验收'));
    await tester.pumpAndSettle();
    expect(find.text('阶段'), findsOneWidget);
    expect(find.text('验收'), findsOneWidget);
    expect(find.textContaining('整改'), findsOneWidget);
    expect(find.byTooltip('新增阶段'), findsOneWidget);
    expect(find.text('加载常用 8 阶段'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('M3 宽屏 1280px 深色模式下物品、合同变更单与施工验收正常渲染', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.prefThemeModeKey, 'dark');
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(1280, 800), 1.3);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    await tester.tap(find.text('物品'));
    await tester.pumpAndSettle();
    expect(find.text('洗烘一体机'), findsWidgets);
    await tester.tap(find.text('洗烘一体机').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('状态与价格'), findsOneWidget);
    expect(find.byTooltip('基本信息'), findsOneWidget);
    expect(find.text('候选型号'), findsOneWidget);
    expect(find.byTooltip('添加型号'), findsOneWidget);
    expect(find.byTooltip('更多操作'), findsOneWidget);
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pumpAndSettle();
    expect(find.text('删除物品'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    expect(find.text('已付净额'), findsOneWidget);
    expect(find.text('预计结余'), findsOneWidget);
    expect(find.text('整装施工合同'), findsOneWidget);
    expect(find.text('全屋水电升级大管径'), findsOneWidget);
    expect(find.byTooltip('记合同付款'), findsOneWidget);
    expect(find.byTooltip('发起变更单'), findsOneWidget);
    expect(find.byTooltip('作废合同'), findsOneWidget);
    expect(find.byTooltip('作废变更单'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.byTooltip('冲正流水'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('外部协作者（工长）隐藏物品与账本入口及预算信息，仅保留共享施工记录能力', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      role: 'collaborator',
    );

    expect(find.text('首页'), findsOneWidget);
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('物品'), findsNothing);
    expect(find.text('账本'), findsNothing);
    expect(find.text('可用余额'), findsNothing);
    expect(find.byTooltip('记一笔'), findsNothing);
    expect(find.byTooltip('加物品'), findsNothing);
    expect(find.text('随手拍'), findsOneWidget);
    expect(find.byTooltip('施工与验收'), findsOneWidget);
    expect(find.text('邀请家人'), findsNothing);
    expect(find.text('加入其他项目'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('访客隐藏物品、账本与全部写入入口（包括随手拍）', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      role: 'guest',
    );

    expect(find.text('物品'), findsNothing);
    expect(find.text('账本'), findsNothing);
    expect(find.text('随手拍'), findsNothing);
    expect(find.byTooltip('记一笔'), findsNothing);
    expect(find.byTooltip('加物品'), findsNothing);
    expect(find.byTooltip('施工与验收'), findsOneWidget);

    await tester.tap(find.text('记录'));
    await tester.pumpAndSettle();
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('家庭管理员不显示仅所有者可见的邀请家人入口，且暂未发出记录显式标红提醒', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const user = UserProfile(id: 'u2', email: 'yi@example.test', name: '家人乙');
    const project = ProjectSummary(
      id: 'p1',
      name: '幸福里 1202',
      currency: 'CNY',
      timezone: 'Asia/Shanghai',
      status: 'active',
      role: 'family_admin',
      membershipId: 'm2',
      created: '2026-12-21T08:00:00Z',
      updated: '2026-12-21T08:00:00Z',
    );
    final pending = PendingRecordDraft(
      clientOpId: 'op-offline-1',
      projectId: 'p1',
      content: '客厅灯位待发',
      roomName: '客厅',
      stageName: '',
      files: const [],
      createdAt: DateTime(2026, 12, 21, 10, 0),
      errorMessage: '当前网络不太稳定',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authControllerProvider.overrideWith(
            () => _FakeAuthController(
              const AuthState(
                user: user,
                isInitializing: false,
                serverUrl: 'http://127.0.0.1:8090',
              ),
            ),
          ),
          projectControllerProvider.overrideWith(
            () => _FakeProjectController(
              const ProjectState(projects: [project], activeProjectId: 'p1'),
            ),
          ),
          recordControllerProvider.overrideWith(
            () => _FakeRecordController(
              RecordListState(
                projectId: 'p1',
                pendingDrafts: [pending.summary()],
              ),
            ),
          ),
          itemControllerProvider.overrideWith(
            () => _FakeItemController(const ItemListState(projectId: 'p1')),
          ),
          financeControllerProvider.overrideWith(
            () => _FakeFinanceController(const FinanceState(projectId: 'p1')),
          ),
          siteControllerProvider.overrideWith(
            () => _FakeSiteController(const SiteState(projectId: 'p1')),
          ),
        ],
        child: const RenoJotApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('邀请家人'), findsNothing);
    expect(find.textContaining('暂未发出'), findsOneWidget);

    await tester.tap(find.text('记录'));
    await tester.pumpAndSettle();
    expect(find.text('暂未发出 · 保存在本机'), findsOneWidget);
    expect(find.text('重新发送'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('施工阶段与待办在窄屏下分层展示并保留编辑删除操作', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      stages: const [
        SiteStage(
          id: 's1',
          name: '原状与拆除',
          sortOrder: 1,
          status: 'done',
          visibility: 'shared',
          notes: '',
        ),
        SiteStage(
          id: 's2',
          name: '水电物业垃圾清运与拆改',
          sortOrder: 2,
          status: 'pending',
          visibility: 'shared',
          notes: '',
        ),
      ],
    );
    await tester.tap(find.byTooltip('施工与验收'));
    await tester.pumpAndSettle();

    expect(find.text('原状与拆除'), findsOneWidget);
    expect(find.text('水电物业垃圾清运与拆改'), findsOneWidget);
    expect(find.byTooltip('切换阶段状态'), findsNWidgets(2));
    expect(find.byTooltip('编辑阶段'), findsNWidgets(2));
    expect(find.byTooltip('删除阶段'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('核对厨房台面高度'), findsOneWidget);
    expect(find.byTooltip('编辑待办'), findsWidgets);
    expect(find.byTooltip('删除待办'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('物品列表按房间分组并在组内按进度、金额和名称排序', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      items: [
        _testItem(
          id: 'a',
          name: 'B 客厅灯',
          roomName: '客厅',
          progress: 'ordered',
          expectedCents: 30000,
        ),
        _testItem(
          id: 'b',
          name: 'A 客厅开关',
          roomName: '客厅',
          progress: 'researching',
          expectedCents: 10000,
        ),
        _testItem(
          id: 'c',
          name: 'C 阳台洗衣机',
          roomName: '阳台',
          progress: 'decided',
          expectedCents: 20000,
        ),
        _testItem(
          id: 'd',
          name: '无房间音箱',
          roomName: '',
          progress: 'researching',
          expectedCents: 5000,
        ),
      ],
    );
    await tester.tap(find.text('物品'));
    await tester.pumpAndSettle();

    expect(find.byType(Card), findsNWidgets(3));
    expect(find.text('未分房间'), findsOneWidget);
    expect(find.text('2 项'), findsOneWidget);
    expect(find.byTooltip('排序方式'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('A 客厅开关')).dy <
          tester.getTopLeft(find.text('B 客厅灯')).dy,
      isTrue,
    );

    await tester.tap(find.byTooltip('排序方式'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<ItemSortMode>, '按金额'),
    );
    await tester.pumpAndSettle();
    expect(find.text('按金额'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('B 客厅灯')).dy <
          tester.getTopLeft(find.text('A 客厅开关')).dy,
      isTrue,
    );

    await tester.tap(find.byTooltip('排序方式'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(CheckedPopupMenuItem<ItemSortMode>, '按名称'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('A 客厅开关')).dy <
          tester.getTopLeft(find.text('B 客厅灯')).dy,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('账本流水按日期分组并以紧凑行展示', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      transactions: const [
        LedgerTransaction(
          id: 'tx1',
          projectId: 'p1',
          itemId: '',
          itemName: '',
          authorName: 'Extra2001',
          category: '水电物业垃圾清运',
          txType: 'expense',
          paymentStage: 'full',
          amountCents: 22000,
          status: 'settled',
          refundKind: '',
          originalTransactionId: '',
          occurredAt: '2026-12-25T10:00:00Z',
          note: '物业管家',
        ),
        LedgerTransaction(
          id: 'tx2',
          projectId: 'p1',
          itemId: 'it1',
          itemName: '洗烘一体机',
          authorName: '家人甲',
          category: '家电',
          txType: 'expense',
          paymentStage: 'deposit',
          amountCents: 50000,
          status: 'settled',
          refundKind: '',
          originalTransactionId: '',
          occurredAt: '2026-12-25T11:00:00Z',
          note: '定金',
        ),
        LedgerTransaction(
          id: 'tx3',
          projectId: 'p1',
          itemId: 'it1',
          itemName: '洗烘一体机',
          authorName: '家人甲',
          category: '家电',
          txType: 'refund',
          paymentStage: 'deposit',
          amountCents: 10000,
          status: 'pending_refund',
          refundKind: 'price_drop',
          originalTransactionId: 'tx2',
          occurredAt: '2026-12-23T10:00:00Z',
          note: '降价待退',
        ),
      ],
    );
    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();

    expect(find.text('2 笔'), findsOneWidget);
    expect(find.text('物业管家'), findsOneWidget);
    expect(find.text('全款 · 水电物业垃圾清运'), findsOneWidget);
    expect(find.byTooltip('冲正流水'), findsNWidgets(2));
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('1 笔'), findsOneWidget);
    expect(find.text('退款（待退） · 家电'), findsOneWidget);
    expect(find.byTooltip('冲正退款'), findsOneWidget);
    expect(find.byTooltip('标记已到账'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

ProcurementItem _testItem({
  required String id,
  required String name,
  required String roomName,
  required String progress,
  required int expectedCents,
}) {
  return ProcurementItem(
    id: id,
    projectId: 'p1',
    name: name,
    category: '',
    roomName: roomName,
    source: 'self_buy',
    progress: progress,
    planStatus: 'active',
    excludeFromPlan: false,
    quantity: 1,
    budgetCents: expectedCents,
    confirmedTotalCents: null,
    selectedCandidateId: '',
    selectionReason: '',
    notes: '',
    sourceRowId: id,
    revision: 1,
    rowBudget: RowBudgetSummary(
      itemId: id,
      netPaidCents: 0,
      pendingRefundCents: 0,
      expectedTotalCents: expectedCents,
      remainingReserveCents: expectedCents,
      estimateIncomplete: false,
    ),
  );
}

Future<void> _pumpSignedInApp(
  WidgetTester tester,
  SharedPreferences prefs,
  Size size,
  double textScale, {
  String role = 'owner',
  List<ProcurementItem>? items,
  List<LedgerTransaction>? transactions,
  List<SiteStage>? stages,
}) async {
  const user = UserProfile(id: 'u1', email: 'jia@example.test', name: '家人甲');
  final project = ProjectSummary(
    id: 'p1',
    name: '幸福里 1202',
    currency: 'CNY',
    timezone: 'Asia/Shanghai',
    status: 'active',
    role: role,
    membershipId: 'm1',
    created: '2026-12-21T08:00:00Z',
    updated: '2026-12-21T08:00:00Z',
  );
  const record = SiteRecord(
    id: 'r1',
    projectId: 'p1',
    createdBy: 'u2',
    authorName: '家人乙',
    content: '主卧北墙封槽前冷热水管实拍',
    roomName: '主卧',
    wallLabel: '北墙',
    stageName: '水电',
    visibility: 'shared',
    revision: 1,
    clientOpId: 'op-1',
    created: '2026-12-21T09:00:00Z',
    updated: '2026-12-21T09:00:00Z',
    attachments: [],
  );
  const sampleItem = ProcurementItem(
    id: 'it1',
    projectId: 'p1',
    name: '洗烘一体机',
    category: '家电',
    roomName: '阳台',
    source: 'self_buy',
    progress: 'ordered',
    planStatus: 'active',
    excludeFromPlan: false,
    quantity: 1,
    budgetCents: 529900,
    confirmedTotalCents: 500000,
    selectedCandidateId: '',
    selectionReason: '',
    notes: '',
    sourceRowId: 'example-001',
    revision: 1,
    rowBudget: RowBudgetSummary(
      itemId: 'it1',
      netPaidCents: 50000,
      pendingRefundCents: 0,
      expectedTotalCents: 500000,
      remainingReserveCents: 450000,
      estimateIncomplete: false,
    ),
  );
  const sampleContract = ProjectContract(
    id: 'ct1',
    title: '整装施工合同',
    vendorName: '示例装饰公司',
    category: '装修合同',
    baseAmountCents: 15600000,
    softFurnishingAllowanceCents: 3500000,
    status: 'active',
    notes: '',
    rowBudget: RowBudgetSummary(
      itemId: 'ct1',
      netPaidCents: 5000000,
      pendingRefundCents: 0,
      expectedTotalCents: 16300000,
      remainingReserveCents: 11300000,
      estimateIncomplete: false,
    ),
    changes: [
      ContractChangeOrder(
        id: 'ch1',
        contractId: 'ct1',
        title: '全屋水电升级大管径',
        originalPlan: '常规 4 分管',
        proposedPlan: '升级 6 分热水管',
        reason: '提升大流量花洒水压',
        deltaCents: 700000,
        status: 'approved',
        decidedByName: '家人甲',
        decidedAt: '2026-12-21T09:30:00Z',
      ),
    ],
  );
  const budget = ProjectBudgetSummary(
    budgetCapCents: 4345800,
    netPaidCents: 50000,
    availableBalanceCents: 4295800,
    remainingReserveCents: 4265900,
    projectedFinalSpendCents: 4315900,
    projectedBalanceCents: 29900,
  );
  const sampleTasks = [
    SiteTask(
      id: 't1',
      title: '水电前确认洗烘尺寸',
      stageName: '水电',
      dueDate: '2026-12-25',
      priority: 1,
      status: 'open',
      visibility: 'shared',
      assigneeId: '',
      assigneeName: '',
      relatedItemId: 'it1',
      notes: '',
    ),
    SiteTask(
      id: 't2',
      title: '核对厨房台面高度',
      stageName: '水电',
      dueDate: '',
      priority: 2,
      status: 'open',
      visibility: 'shared',
      assigneeId: '',
      assigneeName: '',
      relatedItemId: '',
      notes: '',
    ),
    SiteTask(
      id: 't3',
      title: '预约48小时闭水验收',
      stageName: '防水',
      dueDate: '',
      priority: 2,
      status: 'open',
      visibility: 'shared',
      assigneeId: '',
      assigneeName: '',
      relatedItemId: '',
      notes: '',
    ),
    SiteTask(
      id: 't4',
      title: '复核卫生间坡度',
      stageName: '泥瓦',
      dueDate: '',
      priority: 2,
      status: 'open',
      visibility: 'shared',
      assigneeId: '',
      assigneeName: '',
      relatedItemId: '',
      notes: '',
    ),
    SiteTask(
      id: 't5',
      title: '第5条不应占满首页',
      stageName: '油漆',
      dueDate: '',
      priority: 3,
      status: 'open',
      visibility: 'shared',
      assigneeId: '',
      assigneeName: '',
      relatedItemId: '',
      notes: '',
    ),
  ];

  final effectiveItems = items ?? const <ProcurementItem>[sampleItem];

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authControllerProvider.overrideWith(
          () => _FakeAuthController(
            const AuthState(
              user: user,
              isInitializing: false,
              serverUrl: 'http://127.0.0.1:8090',
            ),
          ),
        ),
        projectControllerProvider.overrideWith(
          () => _FakeProjectController(
            ProjectState(
              projects: [project],
              activeProjectId: 'p1',
              members: [
                ProjectMember(
                  id: 'm1',
                  projectId: 'p1',
                  userId: 'u1',
                  name: '家人甲',
                  role: role,
                  status: 'active',
                  isSelf: true,
                  joinedAt: '2026-12-21T08:00:00Z',
                ),
              ],
            ),
          ),
        ),
        recordControllerProvider.overrideWith(
          () => _FakeRecordController(
            const RecordListState(projectId: 'p1', records: [record]),
          ),
        ),
        itemControllerProvider.overrideWith(
          () => _FakeItemController(
            ItemListState(
              projectId: 'p1',
              items: effectiveItems,
              selectedItemId: effectiveItems.isEmpty
                  ? null
                  : effectiveItems.first.id,
              selectedDetail: effectiveItems.isEmpty
                  ? null
                  : effectiveItems.first,
            ),
          ),
        ),
        financeControllerProvider.overrideWith(
          () => _FakeFinanceController(
            FinanceState(
              projectId: 'p1',
              budget: budget,
              contracts: const [sampleContract],
              transactions:
                  transactions ??
                  const [
                    LedgerTransaction(
                      id: 'tx1',
                      projectId: 'p1',
                      itemId: 'it1',
                      itemName: '洗烘一体机',
                      authorName: '家人甲',
                      category: '家电',
                      txType: 'expense',
                      paymentStage: 'deposit',
                      amountCents: 50000,
                      status: 'settled',
                      refundKind: '',
                      originalTransactionId: '',
                      occurredAt: '2026-12-21T10:00:00Z',
                      note: '定金',
                    ),
                  ],
            ),
          ),
        ),
        siteControllerProvider.overrideWith(
          () => _FakeSiteController(
            SiteState(
              projectId: 'p1',
              stages: stages ?? const [],
              tasks: sampleTasks,
              unresolvedIssueCount: 1,
            ),
          ),
        ),
      ],
      child: MediaQuery(
        data: MediaQueryData(
          size: size,
          textScaler: TextScaler.linear(textScale),
        ),
        child: const RenoJotApp(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}
