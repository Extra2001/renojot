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

class _MutableFinanceController extends FinanceController {
  _MutableFinanceController(this._initial);
  final FinanceState _initial;
  final List<String> calls = <String>[];

  @override
  FinanceState build() => _initial;

  @override
  Future<LedgerTransaction> updateTransaction({
    required String transactionId,
    String itemId = '',
    String contractId = '',
    String category = '',
    String txType = 'expense',
    String paymentStage = 'full',
    required int amountCents,
    String status = 'settled',
    String refundKind = '',
    String originalTransactionId = '',
    bool adjustItemConfirmedTotal = false,
    required String occurredAt,
    String note = '',
  }) async {
    calls.add('update:$transactionId');
    final existing = state.transactions.firstWhere(
      (t) => t.id == transactionId,
    );
    final updated = LedgerTransaction(
      id: existing.id,
      projectId: existing.projectId,
      itemId: itemId,
      contractId: contractId,
      itemName: existing.itemName,
      authorName: existing.authorName,
      category: category,
      txType: txType,
      paymentStage: paymentStage,
      amountCents: amountCents,
      status: status,
      refundKind: refundKind,
      originalTransactionId: originalTransactionId,
      occurredAt: occurredAt,
      note: note,
      reversedByName: existing.reversedByName,
      reversedAt: existing.reversedAt,
      reverseReason: existing.reverseReason,
      keepItemPrice: existing.keepItemPrice,
      itemPriceBeforeCents: existing.itemPriceBeforeCents,
      itemPriceAfterCents: existing.itemPriceAfterCents,
    );
    state = state.copyWith(
      transactions: [
        for (final t in state.transactions)
          if (t.id == transactionId) updated else t,
      ],
    );
    return updated;
  }

  @override
  Future<void> deleteTransaction(String transactionId) async {
    calls.add('delete:$transactionId');
    state = state.copyWith(
      transactions: state.transactions
          .where((t) => t.id != transactionId)
          .toList(growable: false),
    );
  }

  @override
  Future<void> updateContract({
    required String contractId,
    required String title,
    String vendorName = '',
    String category = '',
    required int baseAmountCents,
    int softFurnishingAllowanceCents = 0,
    String notes = '',
  }) async {
    calls.add('update-contract:$contractId');
    final existing = state.contracts.firstWhere((c) => c.id == contractId);
    final updated = ProjectContract(
      id: existing.id,
      title: title,
      vendorName: vendorName,
      category: category,
      baseAmountCents: baseAmountCents,
      softFurnishingAllowanceCents: softFurnishingAllowanceCents,
      status: existing.status,
      notes: notes,
      rowBudget: existing.rowBudget,
      changes: existing.changes,
      voidedByName: existing.voidedByName,
      voidedAt: existing.voidedAt,
      voidReason: existing.voidReason,
    );
    state = state.copyWith(
      contracts: [
        for (final c in state.contracts)
          if (c.id == contractId) updated else c,
      ],
    );
  }

  @override
  Future<void> deleteContract(String contractId) async {
    calls.add('delete-contract:$contractId');
    state = state.copyWith(
      contracts: state.contracts
          .where((c) => c.id != contractId)
          .toList(growable: false),
    );
  }
}

class _FakeSiteController extends SiteController {
  _FakeSiteController(this._initial);
  final SiteState _initial;

  @override
  SiteState build() => _initial;
}

class _MutableSiteController extends SiteController {
  _MutableSiteController(this._initial);
  final SiteState _initial;
  final List<String> calls = <String>[];

  @override
  SiteState build() => _initial;

  @override
  Future<void> updateInspection({
    required String inspectionId,
    required String stageName,
    String roomName = '',
    String wallLabel = '',
    required String title,
    required String result,
    String recordId = '',
    String notes = '',
  }) async {
    calls.add('update-inspection:$inspectionId');
    final existing = state.inspections.firstWhere((i) => i.id == inspectionId);
    final updated = SiteInspection(
      id: existing.id,
      authorName: existing.authorName,
      stageName: stageName,
      roomName: roomName,
      wallLabel: wallLabel,
      title: title,
      result: result,
      isReinspection: existing.isReinspection,
      parentInspectionId: existing.parentInspectionId,
      recordId: recordId,
      visibility: existing.visibility,
      notes: notes,
      created: existing.created,
      evidence: recordId == existing.recordId ? existing.evidence : null,
    );
    state = state.copyWith(
      inspections: [
        for (final i in state.inspections)
          if (i.id == inspectionId) updated else i,
      ],
    );
  }

  @override
  Future<void> deleteInspection(String inspectionId) async {
    calls.add('delete-inspection:$inspectionId');
    state = state.copyWith(
      inspections: state.inspections
          .where((i) => i.id != inspectionId)
          .toList(growable: false),
    );
  }

  @override
  Future<void> updateIssueDetails({
    required String issueId,
    required String title,
    String description = '',
    String stageName = '',
    String roomName = '',
    String wallLabel = '',
    String assigneeId = '',
    String dueDate = '',
    String beforeRecordId = '',
  }) async {
    calls.add('update-issue:$issueId');
    final existing = state.issues.firstWhere((i) => i.id == issueId);
    final updated = SiteIssue(
      id: existing.id,
      inspectionId: existing.inspectionId,
      stageName: stageName,
      roomName: roomName,
      wallLabel: wallLabel,
      title: title,
      description: description,
      assigneeId: assigneeId,
      assigneeName: assigneeId == existing.assigneeId
          ? existing.assigneeName
          : (assigneeId.isEmpty ? '' : '家人甲'),
      dueDate: dueDate,
      status: existing.status,
      beforeRecordId: beforeRecordId,
      afterRecordId: existing.afterRecordId,
      feedbackNote: existing.feedbackNote,
      reinspectionNote: existing.reinspectionNote,
      visibility: existing.visibility,
      created: existing.created,
      history: [
        ...existing.history,
        const IssueHistoryItem(
          action: 'edited',
          actorName: '家人甲',
          note: '更新整改信息',
          at: '2026-12-26T04:40:00Z',
        ),
      ],
      beforeEvidence: beforeRecordId == existing.beforeRecordId
          ? existing.beforeEvidence
          : null,
      afterEvidence: existing.afterEvidence,
    );
    state = state.copyWith(
      issues: [
        for (final i in state.issues)
          if (i.id == issueId) updated else i,
      ],
    );
  }

  @override
  Future<void> deleteIssue(String issueId) async {
    calls.add('delete-issue:$issueId');
    state = state.copyWith(
      issues: state.issues
          .where((i) => i.id != issueId)
          .toList(growable: false),
    );
  }
}

const _siteStages = [
  SiteStage(
    id: 's1',
    name: '拆改',
    sortOrder: 1,
    status: 'in_progress',
    visibility: 'shared',
    notes: '',
  ),
  SiteStage(
    id: 's2',
    name: '水电',
    sortOrder: 2,
    status: 'pending',
    visibility: 'shared',
    notes: '',
  ),
];

const _sampleEvidence = EvidenceRecordSummary(
  id: 'r1',
  authorName: '家人乙',
  content: '主卧北墙封槽前冷热水管实拍',
  roomName: '主卧',
  wallLabel: '北墙',
  stageName: '水电',
  created: '2026-12-21T09:00:00Z',
  attachments: [],
);

const _sampleInspection = SiteInspection(
  id: 'ins1',
  authorName: '家人甲',
  stageName: '拆改',
  roomName: '主卧',
  wallLabel: '北墙',
  title: '拆除验收',
  result: 'pass',
  isReinspection: false,
  parentInspectionId: '',
  recordId: 'r1',
  visibility: 'shared',
  notes: '墙体拆除到位',
  created: '2026-12-26T04:20:00Z',
  evidence: _sampleEvidence,
);

const _sampleIssue = SiteIssue(
  id: 'issue1',
  inspectionId: 'ins1',
  stageName: '拆改',
  roomName: '主卧',
  wallLabel: '北墙',
  title: '吊顶拆除重做',
  description: '原状与拆除',
  assigneeId: 'u1',
  assigneeName: '家人甲',
  dueDate: '2026-12-30',
  status: 'open',
  beforeRecordId: 'r1',
  afterRecordId: '',
  feedbackNote: '',
  reinspectionNote: '',
  visibility: 'shared',
  created: '2026-12-26T04:30:00Z',
  history: [
    IssueHistoryItem(
      action: 'created',
      actorName: '家人甲',
      note: '原状与拆除',
      at: '2026-12-26T04:30:00Z',
    ),
  ],
  beforeEvidence: _sampleEvidence,
);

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
          siteControllerProvider.overrideWith(
            () => _FakeSiteController(const SiteState()),
          ),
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
    expect(find.text('施工'), findsOneWidget);
    expect(find.text('账本'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.textContaining('实时同步'), findsNothing);
    expect(find.textContaining('SSE'), findsNothing);
    expect(find.text('¥42,958.00'), findsOneWidget);
    expect(find.text('随手拍'), findsOneWidget);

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

    for (final tab in ['物品', '施工', '账本', '我的']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      final err = tester.takeException();
      expect(err, isNull, reason: 'tab=$tab');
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
      } else if (tab == '施工') {
        expect(find.text('阶段'), findsOneWidget);
        expect(find.text('验收'), findsOneWidget);
        expect(find.textContaining('整改'), findsOneWidget);
        expect(find.byTooltip('新增阶段'), findsOneWidget);
        expect(find.text('加载常用 8 阶段'), findsOneWidget);
      } else if (tab == '账本') {
        expect(find.byTooltip('新增合同'), findsOneWidget);
        expect(find.byTooltip('调整预算上限'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.byTooltip('合同操作'), findsNothing);
        await tester.tap(find.text('变更单 1'));
        await tester.pumpAndSettle();
        expect(find.text('合同详情'), findsOneWidget);
        expect(find.byTooltip('编辑合同'), findsOneWidget);
        expect(find.byTooltip('删除合同'), findsOneWidget);
        expect(find.text('记合同付款'), findsOneWidget);
        expect(find.text('发起变更单'), findsOneWidget);
        expect(find.text('作废合同'), findsOneWidget);
        await tester.drag(find.byType(ListView).first, const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.text('全屋水电升级大管径'), findsOneWidget);
        expect(find.byTooltip('作废变更单'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(ListView).first, const Offset(0, -600));
        await tester.pumpAndSettle();
        expect(find.byTooltip('冲正流水'), findsNothing);
        expect(find.byTooltip('标记已到账'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    }
    expect(find.byTooltip('输入邀请码'), findsOneWidget);
    expect(find.byTooltip('新建项目'), findsOneWidget);
    expect(find.byTooltip('重命名项目'), findsOneWidget);
    expect(find.byTooltip('邀请成员'), findsOneWidget);
    expect(find.text('重命名项目'), findsNothing);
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
    expect(find.byTooltip('合同操作'), findsNothing);
    await tester.ensureVisible(find.text('变更单 1'));
    await tester.tap(find.text('变更单 1'));
    await tester.pumpAndSettle();
    expect(find.text('合同详情'), findsOneWidget);
    expect(find.text('记合同付款'), findsOneWidget);
    expect(find.text('发起变更单'), findsOneWidget);
    expect(find.text('作废合同'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('全屋水电升级大管径'), findsOneWidget);
    expect(find.byTooltip('作废变更单'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.byTooltip('冲正流水'), findsNothing);
    expect(find.byTooltip('标记已到账'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('验收与整改列表以紧凑卡片进入详情并保留完整操作', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      stages: _siteStages,
      inspections: const [_sampleInspection],
      issues: const [_sampleIssue],
    );

    await tester.tap(find.text('施工'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('验收'));
    await tester.pumpAndSettle();
    expect(find.text('拆除验收'), findsOneWidget);
    expect(find.byTooltip('删除验收'), findsNothing);
    expect(find.byTooltip('转整改事项'), findsNothing);
    expect(find.textContaining('验收留证'), findsNothing);
    expect(find.textContaining('现场记录'), findsNothing);
    await tester.tap(find.text('拆除验收'));
    await tester.pumpAndSettle();

    expect(find.text('验收详情'), findsOneWidget);
    expect(find.byTooltip('编辑验收'), findsOneWidget);
    expect(find.byTooltip('删除验收'), findsOneWidget);
    expect(find.text('施工阶段'), findsOneWidget);
    expect(find.text('拆改'), findsOneWidget);
    expect(find.text('主卧 · 北墙'), findsOneWidget);
    expect(find.text('墙体拆除到位'), findsOneWidget);
    expect(find.textContaining('现场记录 · 家人乙'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('整改 1'));
    await tester.pumpAndSettle();
    expect(find.text('吊顶拆除重做'), findsOneWidget);
    expect(find.byTooltip('删除整改事项'), findsNothing);
    expect(find.byTooltip('提交整改反馈'), findsNothing);
    expect(find.byTooltip('复验通过'), findsNothing);
    expect(find.textContaining('整改前证据'), findsNothing);
    expect(find.textContaining('整改后证据'), findsNothing);
    await tester.tap(find.text('吊顶拆除重做'));
    await tester.pumpAndSettle();

    expect(find.text('整改详情'), findsOneWidget);
    expect(find.byTooltip('编辑整改'), findsOneWidget);
    expect(find.byTooltip('删除整改'), findsOneWidget);
    expect(find.text('原状与拆除'), findsWidgets);
    expect(find.textContaining('整改前记录 · 家人乙'), findsOneWidget);
    expect(find.text('提交整改反馈'), findsOneWidget);
    expect(find.text('复验通过'), findsOneWidget);
    expect(find.text('退回重改'), findsOneWidget);
    expect(find.text('带遗留项交付'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('验收支持在详情页编辑字段并删除', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _MutableSiteController controller;
    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(1280, 900),
      1.0,
      stages: _siteStages,
      inspections: const [_sampleInspection],
      siteControllerFactory: (state) =>
          controller = _MutableSiteController(state),
    );

    await tester.tap(find.text('施工'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('验收'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('拆除验收'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑验收'));
    await tester.pumpAndSettle();

    expect(find.text('编辑节点验收'), findsOneWidget);
    expect(find.widgetWithText(TextField, '拆除验收'), findsOneWidget);
    expect(find.widgetWithText(TextField, '主卧'), findsOneWidget);
    expect(find.widgetWithText(TextField, '北墙'), findsOneWidget);
    expect(find.widgetWithText(TextField, '墙体拆除到位'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '拆除验收'), '拆除验收（复检）');
    await tester.enterText(find.widgetWithText(TextField, '墙体拆除到位'), '复查通过');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('update-inspection:ins1'));
    expect(find.text('已保存修改'), findsOneWidget);
    expect(find.text('拆除验收（复检）'), findsOneWidget);
    expect(find.text('复查通过'), findsOneWidget);

    await tester.tap(find.byTooltip('删除验收'));
    await tester.pumpAndSettle();
    expect(find.text('删除这条验收记录？'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('delete-inspection:ins1'));
    expect(find.text('已删除验收记录'), findsOneWidget);
    expect(find.text('验收详情'), findsNothing);
    expect(find.text('拆除验收（复检）'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('整改支持在详情页编辑字段并删除', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _MutableSiteController controller;
    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(1280, 900),
      1.0,
      stages: _siteStages,
      issues: const [_sampleIssue],
      siteControllerFactory: (state) =>
          controller = _MutableSiteController(state),
    );

    await tester.tap(find.text('施工'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('整改 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('吊顶拆除重做'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('编辑整改'));
    await tester.pumpAndSettle();

    expect(find.text('编辑整改事项'), findsOneWidget);
    expect(find.widgetWithText(TextField, '吊顶拆除重做'), findsOneWidget);
    expect(find.widgetWithText(TextField, '原状与拆除'), findsOneWidget);
    expect(find.widgetWithText(TextField, '主卧'), findsOneWidget);
    expect(find.widgetWithText(TextField, '北墙'), findsOneWidget);
    expect(find.widgetWithText(TextField, '2026-12-30'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextField, '吊顶拆除重做'),
      '吊顶拆除重做（调整）',
    );
    await tester.enterText(find.widgetWithText(TextField, '原状与拆除'), '调整后的整改描述');
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('update-issue:issue1'));
    expect(find.text('已保存修改'), findsOneWidget);
    expect(find.text('吊顶拆除重做（调整）'), findsOneWidget);
    expect(find.text('调整后的整改描述'), findsOneWidget);
    expect(find.text('更新整改信息'), findsOneWidget);

    await tester.tap(find.byTooltip('删除整改'));
    await tester.pumpAndSettle();
    expect(find.text('删除这条整改事项？'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('delete-issue:issue1'));
    expect(find.text('已删除整改事项'), findsOneWidget);
    expect(find.text('整改详情'), findsNothing);
    expect(find.text('吊顶拆除重做（调整）'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('合同详情页展示完整合同信息与变更单入口', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(tester, prefs, const Size(360, 800), 1.3);
    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('整装施工合同'));
    await tester.pumpAndSettle();

    expect(find.text('合同详情'), findsOneWidget);
    expect(find.byTooltip('编辑合同'), findsOneWidget);
    expect(find.byTooltip('删除合同'), findsOneWidget);
    expect(find.text('示例装饰公司'), findsOneWidget);
    expect(find.text('装修合同'), findsOneWidget);
    expect(find.text('内含软装额度'), findsOneWidget);
    expect(find.text('¥35,000.00'), findsOneWidget);
    expect(find.text('¥163,000.00'), findsWidgets);
    expect(find.text('记合同付款'), findsOneWidget);
    expect(find.text('发起变更单'), findsOneWidget);
    expect(find.text('作废合同'), findsOneWidget);
    expect(find.text('暂无变更单'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('全屋水电升级大管径'), findsOneWidget);
    expect(find.byTooltip('作废变更单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('合同支持在详情页编辑字段并删除，删除前提示变更单一并移除', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late _MutableFinanceController controller;
    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(1280, 900),
      1.0,
      financeControllerFactory: (state) =>
          controller = _MutableFinanceController(state),
    );

    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('整装施工合同'));
    await tester.tap(find.text('整装施工合同'));
    await tester.pumpAndSettle();
    expect(find.text('合同详情'), findsOneWidget);
    await tester.tap(find.byTooltip('编辑合同'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '整装施工合同'), findsOneWidget);
    expect(find.widgetWithText(TextField, '156000.00'), findsOneWidget);
    expect(find.widgetWithText(TextField, '示例装饰公司'), findsOneWidget);
    expect(find.widgetWithText(TextField, '装修合同'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, '整装施工合同'), '修改后的合同');
    await tester.enterText(
      find.widgetWithText(TextField, '156000.00'),
      '160000',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('update-contract:ct1'));
    expect(controller.state.contracts.single.title, '修改后的合同');
    expect(controller.state.contracts.single.baseAmountCents, 16000000);
    expect(find.text('合同详情'), findsOneWidget);
    expect(find.text('修改后的合同'), findsOneWidget);
    expect(find.text('已保存修改'), findsOneWidget);

    await tester.tap(find.byTooltip('删除合同'));
    await tester.pumpAndSettle();
    expect(find.text('删除这份合同？'), findsOneWidget);
    expect(find.textContaining('其 1 张变更单会一并移除'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('delete-contract:ct1'));
    expect(controller.state.contracts, isEmpty);
    expect(find.text('合同详情'), findsNothing);
    expect(find.text('暂无合同'), findsOneWidget);
    expect(find.text('合同已删除'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('合同已有付款或退款记录时客户端阻止删除', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    const linkedTx = LedgerTransaction(
      id: 'tx-contract',
      projectId: 'p1',
      itemId: '',
      contractId: 'ct1',
      itemName: '',
      authorName: '家人甲',
      category: '装修合同',
      txType: 'expense',
      paymentStage: 'deposit',
      amountCents: 5000000,
      status: 'settled',
      refundKind: '',
      originalTransactionId: '',
      occurredAt: '2026-12-21T10:00:00Z',
      note: '合同定金',
    );
    late _MutableFinanceController controller;
    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(1280, 900),
      1.0,
      transactions: const [linkedTx],
      financeControllerFactory: (state) =>
          controller = _MutableFinanceController(state),
    );

    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('整装施工合同'));
    await tester.tap(find.text('整装施工合同'));
    await tester.pumpAndSettle();
    expect(find.text('合同详情'), findsOneWidget);
    await tester.tap(find.byTooltip('删除合同'));
    await tester.pumpAndSettle();

    expect(find.text('无法删除'), findsOneWidget);
    expect(find.text('该合同已有付款或退款记录，请先删除相关流水。'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    expect(
      controller.calls.where((c) => c.startsWith('delete-contract')),
      isEmpty,
    );
    expect(controller.state.contracts, hasLength(1));
    expect(find.text('合同详情'), findsOneWidget);
    expect(find.text('整装施工合同'), findsOneWidget);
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
    expect(find.text('施工'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('物品'), findsNothing);
    expect(find.text('账本'), findsNothing);
    expect(find.text('可用余额'), findsNothing);
    expect(find.text('随手拍'), findsOneWidget);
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
    expect(find.text('施工'), findsOneWidget);
    expect(find.text('随手拍'), findsNothing);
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
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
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
    await tester.tap(find.text('施工'));
    await tester.pumpAndSettle();

    expect(find.text('原状与拆除'), findsOneWidget);
    expect(find.text('水电物业垃圾清运与拆改'), findsOneWidget);
    expect(find.byTooltip('切换阶段状态'), findsNWidgets(2));
    expect(find.byTooltip('阶段操作'), findsNWidgets(2));
    await tester.tap(find.byTooltip('阶段操作').first);
    await tester.pumpAndSettle();
    expect(find.text('编辑阶段'), findsOneWidget);
    expect(find.text('删除阶段'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -500));
    await tester.pumpAndSettle();
    expect(find.text('核对厨房台面高度'), findsOneWidget);
    expect(find.byTooltip('编辑待办'), findsWidgets);
    expect(find.byTooltip('删除待办'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('物品详情顶部按状态与位置分层展示且隐藏默认噪声', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.5,
      items: [
        _testItem(
          id: 'a',
          name: '洗烘一体机',
          roomName: '卫生间',
          category: '家电',
          progress: 'researching',
          planStatus: 'paused',
          excludeFromPlan: true,
          quantity: 2,
          expectedCents: 500000,
        ),
      ],
    );
    await tester.tap(find.text('物品'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('洗烘一体机').first);
    await tester.pumpAndSettle();

    expect(find.text('待研究'), findsOneWidget);
    expect(find.text('暂缓'), findsOneWidget);
    expect(find.text('不计入计划'), findsOneWidget);
    expect(find.text('卫生间'), findsOneWidget);
    expect(find.text('家电'), findsOneWidget);
    expect(find.text('× 2'), findsOneWidget);
    expect(find.text('自购'), findsNothing);
    expect(find.text('进行中'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(find.text('暂无型号，点 + 添加'), findsOneWidget);
    expect(find.byTooltip('基本信息'), findsOneWidget);
    expect(find.byTooltip('关联现场记录'), findsOneWidget);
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
    expect(find.textContaining('全款 · 水电物业垃圾清运'), findsNothing);
    expect(find.textContaining('Extra2001'), findsOneWidget);
    expect(find.byTooltip('冲正流水'), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(find.text('1 笔'), findsOneWidget);
    expect(find.textContaining('待退 · 家人甲'), findsOneWidget);
    expect(find.textContaining('待退 · 家电'), findsNothing);
    expect(find.byTooltip('冲正退款'), findsNothing);
    expect(find.byTooltip('标记已到账'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('合同付款详情不重复显示关联物品与关联合同', (tester) async {
    final prefs = await SharedPreferences.getInstance();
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
          contractId: 'ct1',
          itemName: '整装施工合同',
          authorName: '家人甲',
          category: '装修合同',
          txType: 'expense',
          paymentStage: 'install',
          amountCents: 4000000,
          status: 'settled',
          refundKind: '',
          originalTransactionId: '',
          occurredAt: '2026-12-26T11:10:00Z',
          note: '首款',
        ),
      ],
    );
    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('-¥40,000.00'));
    await tester.pumpAndSettle();

    expect(find.text('流水详情'), findsOneWidget);
    expect(find.text('关联物品'), findsNothing);
    expect(find.text('关联合同'), findsOneWidget);
    expect(find.text('整装施工合同'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('流水详情页展示完整信息并支持编辑和删除', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    late _MutableFinanceController controller;

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      transactions: const [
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
          note: '初始定金备注',
        ),
      ],
      financeControllerFactory: (state) {
        controller = _MutableFinanceController(state);
        return controller;
      },
    );
    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('-¥500.00'));
    await tester.pumpAndSettle();

    expect(find.text('流水详情'), findsOneWidget);
    expect(find.byTooltip('编辑流水'), findsOneWidget);
    expect(find.byTooltip('删除流水'), findsOneWidget);
    expect(find.text('洗烘一体机'), findsWidgets);
    expect(find.text('已入账'), findsOneWidget);
    expect(find.text('初始定金备注'), findsOneWidget);
    expect(find.textContaining('2026-12-21'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('编辑流水'));
    await tester.pumpAndSettle();
    expect(find.text('编辑流水'), findsOneWidget);
    expect(find.text('保存修改'), findsOneWidget);
    final fields = find.byType(TextField);
    expect(fields, findsNWidgets(3));
    expect(tester.widget<TextField>(fields.at(0)).controller?.text, '500.00');
    expect(tester.widget<TextField>(fields.at(1)).controller?.text, '家电');
    expect(tester.widget<TextField>(fields.at(2)).controller?.text, '初始定金备注');
    await tester.enterText(fields.at(2), '修改后的定金备注');
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('update:tx1'));
    expect(find.text('流水详情'), findsOneWidget);
    expect(find.text('修改后的定金备注'), findsOneWidget);

    await tester.tap(find.byTooltip('删除流水'));
    await tester.pumpAndSettle();
    expect(find.text('删除这笔支出？'), findsOneWidget);
    expect(find.textContaining('删除后不可恢复'), findsOneWidget);
    await tester.tap(find.text('确认删除'));
    await tester.pumpAndSettle();

    expect(controller.calls, contains('delete:tx1'));
    expect(find.text('流水详情'), findsNothing);
    expect(find.text('已删除流水'), findsOneWidget);
    expect(find.text('-¥500.00'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('流水详情页展示退款信息并阻止删除有退款的支出', (tester) async {
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    late _MutableFinanceController controller;

    await _pumpSignedInApp(
      tester,
      prefs,
      const Size(360, 800),
      1.3,
      transactions: const [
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
        LedgerTransaction(
          id: 'tx2',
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
          originalTransactionId: 'tx1',
          occurredAt: '2026-12-22T10:00:00Z',
          note: '降价待退',
        ),
      ],
      financeControllerFactory: (state) {
        controller = _MutableFinanceController(state);
        return controller;
      },
    );
    await tester.tap(find.text('账本'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('-¥500.00'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('删除流水'));
    await tester.pumpAndSettle();
    expect(find.text('无法删除'), findsOneWidget);
    expect(find.text('该支出已有退款记录，请先删除退款记录。'), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.text('流水详情'), findsOneWidget);
    expect(controller.calls, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+¥100.00'));
    await tester.pumpAndSettle();

    expect(find.text('流水详情'), findsOneWidget);
    expect(find.text('待退'), findsOneWidget);
    expect(find.text('降价退差'), findsOneWidget);
    expect(find.text('洗烘一体机 · ¥500.00'), findsOneWidget);
    expect(find.text('降价待退'), findsOneWidget);
    expect(find.text('标记已到账'), findsOneWidget);
    expect(find.text('冲正退款'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('删除流水'));
    await tester.pumpAndSettle();
    expect(find.text('删除这笔退款？'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('流水详情'), findsOneWidget);
    expect(controller.calls, isEmpty);
  });
}

ProcurementItem _testItem({
  required String id,
  required String name,
  required String roomName,
  required String progress,
  required int expectedCents,
  String category = '',
  String source = 'self_buy',
  String planStatus = 'active',
  bool excludeFromPlan = false,
  int quantity = 1,
}) {
  return ProcurementItem(
    id: id,
    projectId: 'p1',
    name: name,
    category: category,
    roomName: roomName,
    source: source,
    progress: progress,
    planStatus: planStatus,
    excludeFromPlan: excludeFromPlan,
    quantity: quantity,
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
  List<SiteInspection>? inspections,
  List<SiteIssue>? issues,
  SiteController Function(SiteState state)? siteControllerFactory,
  FinanceController Function(FinanceState state)? financeControllerFactory,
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

  final financeState = FinanceState(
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
  );

  final effectiveItems = items ?? const <ProcurementItem>[sampleItem];
  final resolvedIssues = issues ?? const <SiteIssue>[];
  final effectiveSiteState = SiteState(
    projectId: 'p1',
    stages: stages ?? const [],
    tasks: sampleTasks,
    inspections: inspections ?? const [],
    issues: resolvedIssues,
    unresolvedIssueCount: issues == null
        ? 1
        : resolvedIssues.where((i) => i.isUnresolved).length,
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
          () => financeControllerFactory != null
              ? financeControllerFactory(financeState)
              : _FakeFinanceController(financeState),
        ),
        siteControllerProvider.overrideWith(
          () => siteControllerFactory != null
              ? siteControllerFactory(effectiveSiteState)
              : _FakeSiteController(effectiveSiteState),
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
