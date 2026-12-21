import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renojot/app.dart';
import 'package:renojot/core/config/app_config.dart';
import 'package:renojot/data/models/models.dart';
import 'package:renojot/features/auth/auth_controller.dart';
import 'package:renojot/features/projects/project_controller.dart';
import 'package:renojot/features/providers.dart';
import 'package:renojot/features/records/record_controller.dart';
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

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('AppConfig 保存并规范化服务端地址', () async {
    final prefs = await SharedPreferences.getInstance();
    await AppConfig.saveBaseUrl(prefs, 'http://192.168.1.50:8090///');
    expect(AppConfig.loadBaseUrl(prefs), 'http://192.168.1.50:8090');
  });

  test('SiteRecord 与角色映射解析正确', () {
    final rec = SiteRecord.fromJson({
      'id': 'rec1',
      'projectId': 'proj1',
      'createdBy': 'u2',
      'authorName': '家人乙',
      'content': '餐岛 4500',
      'roomName': '餐厅',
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
    expect(rec.revision, 2);
    expect(rec.attachments.length, 1);
    expect(rec.attachments.first.isImage, isTrue);
    expect(roleDisplayName('owner'), '所有者');
    expect(roleDisplayName('family_admin'), '家庭管理员');
  });

  testWidgets('登录页在窄屏 360px 与 2.0x 大字号下不发生溢出', (tester) async {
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
    // 面向普通业主的界面不展示服务器地址等技术信息
    expect(find.textContaining('当前服务器'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主界面在 360px 窄屏使用 NavigationBar，仅展示 M1 已实现入口', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(360, 800), 1.6);

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('首页'), findsOneWidget);
    expect(find.text('记录'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    // M2+ 未实现入口不应出现，技术状态文案也不应出现在界面上
    expect(find.text('物品'), findsNothing);
    expect(find.text('账本'), findsNothing);
    expect(find.textContaining('实时同步'), findsNothing);
    expect(find.textContaining('SSE'), findsNothing);
    expect(find.text('餐岛 4500'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('主界面在 1280px 宽屏与深色模式下使用 NavigationRail 且无溢出', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConfig.prefThemeModeKey, 'dark');
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(1280, 800), 1.4);

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('幸福里 1202'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('记录页与我的页在 360px 窄屏 + 2.0x 大字号下切换无溢出', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(360, 800), 2.0);

    await tester.tap(find.text('记录'));
    await tester.pumpAndSettle();
    expect(find.text('餐岛 4500'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('我的项目'), findsOneWidget);
    expect(find.textContaining('实时同步'), findsNothing);
    expect(find.textContaining('服务器'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('家庭管理员不显示仅所有者可见的邀请家人入口，且未同步记录显式标红提醒', (tester) async {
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
      content: '客厅灯位待同步',
      roomName: '客厅',
      stageName: '',
      files: const [],
      createdAt: DateTime(2026, 12, 21, 10, 0),
      errorMessage: '网络连接失败',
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
                pendingDrafts: [pending],
                isRealtimeConnected: false,
              ),
            ),
          ),
        ],
        child: const RenoJotApp(),
      ),
    );
    await tester.pumpAndSettle();

    // 家庭管理员看不到“邀请家人”按钮，且明确展示暂未发出提示
    expect(find.text('邀请家人'), findsNothing);
    expect(find.textContaining('暂未发出'), findsOneWidget);

    await tester.tap(find.text('记录'));
    await tester.pumpAndSettle();
    expect(find.text('暂未发出 · 保存在本机'), findsOneWidget);
    expect(find.text('重新发送'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

Future<void> _pumpSignedInApp(
  WidgetTester tester,
  SharedPreferences prefs,
  Size size,
  double textScale,
) async {
  const user = UserProfile(id: 'u1', email: 'jia@example.test', name: '家人甲');
  const project = ProjectSummary(
    id: 'p1',
    name: '幸福里 1202',
    currency: 'CNY',
    timezone: 'Asia/Shanghai',
    status: 'active',
    role: 'owner',
    membershipId: 'm1',
    created: '2026-12-21T08:00:00Z',
    updated: '2026-12-21T08:00:00Z',
  );
  const record = SiteRecord(
    id: 'r1',
    projectId: 'p1',
    createdBy: 'u2',
    authorName: '家人乙',
    content: '餐岛 4500',
    roomName: '餐厅',
    stageName: '',
    visibility: 'family',
    revision: 1,
    clientOpId: 'op-1',
    created: '2026-12-21T09:00:00Z',
    updated: '2026-12-21T09:00:00Z',
    attachments: [],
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
            const ProjectState(
              projects: [project],
              activeProjectId: 'p1',
              members: [
                ProjectMember(
                  id: 'm1',
                  projectId: 'p1',
                  userId: 'u1',
                  name: '家人甲',
                  role: 'owner',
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
            const RecordListState(
              projectId: 'p1',
              records: [record],
              isRealtimeConnected: true,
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
