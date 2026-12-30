import 'package:agents_anywhere_mobile/core/models.dart';
import 'package:agents_anywhere_mobile/core/network/api_client.dart';
import 'package:agents_anywhere_mobile/core/theme/app_theme.dart';
import 'package:agents_anywhere_mobile/features/chat/chat_screen.dart';
import 'package:agents_anywhere_mobile/features/chat/session_composer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('composer stays inside narrow screens with the keyboard open', (
    tester,
  ) async {
    await _pumpComposer(
      tester,
      size: const Size(320, 568),
      keyboardInset: 240,
      session: _session(),
    );
    await tester.tap(find.byKey(const ValueKey('composer-input')));
    await tester.enterText(
      find.byKey(const ValueKey('composer-input')),
      '继续任务',
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    expect(tester.takeException(), isNull);
    final switchRect = tester.getRect(
      find.byKey(const ValueKey('composer-takeover-switch')),
    );
    final sendRect = tester.getRect(
      find.byKey(const ValueKey('composer-send')),
    );
    expect(switchRect.center.dx, greaterThan(160));
    expect(sendRect.center.dx, greaterThan(switchRect.center.dx));
  });

  testWidgets('empty draft while running shows the stop control', (
    tester,
  ) async {
    await _pumpComposer(
      tester,
      session: _session(status: SessionStatus.running),
      canQueueWhileBusy: true,
    );
    await tester.tap(find.byKey(const ValueKey('composer-input')));
    await tester.pump();

    expect(find.byKey(const ValueKey('composer-interrupt')), findsOneWidget);
    expect(find.byKey(const ValueKey('composer-send')), findsNothing);
  });

  testWidgets(
    'composer keeps the slash and closes suggestions when it is deleted',
    (tester) async {
      await _pumpComposer(tester, session: _session());
      final input = find.byKey(const ValueKey('composer-input'));

      await tester.enterText(input, '/');
      await tester.pump();

      expect(tester.widget<TextField>(input).controller?.text, '/');
      expect(
        find.byKey(const ValueKey('composer-suggestions')),
        findsOneWidget,
      );

      await tester.enterText(input, '');
      await tester.pump();

      expect(find.byKey(const ValueKey('composer-suggestions')), findsNothing);
    },
  );

  testWidgets(
    'selected command chip stays in the composer with a 44pt close target',
    (tester) async {
      await _pumpComposer(tester, session: _session());
      final input = find.byKey(const ValueKey('composer-input'));

      await tester.enterText(input, '/');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('composer-command-goal')));
      await tester.pump();

      expect(
        find.byKey(const ValueKey('composer-command-chip')),
        findsOneWidget,
      );
      final removeSize = tester.getSize(
        find.byKey(const ValueKey('composer-command-remove')),
      );
      expect(removeSize.width, greaterThanOrEqualTo(44));
      expect(removeSize.height, greaterThanOrEqualTo(44));

      await tester.tap(find.byKey(const ValueKey('composer-command-remove')));
      await tester.pump();
      expect(find.byKey(const ValueKey('composer-command-chip')), findsNothing);
    },
  );

  testWidgets('busy composer without queue keeps stop instead of send', (
    tester,
  ) async {
    await _pumpComposer(
      tester,
      session: _session(status: SessionStatus.running),
      canQueueWhileBusy: false,
    );

    await tester.enterText(
      find.byKey(const ValueKey('composer-input')),
      '排队继续',
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('composer-send')), findsNothing);
    final stop = tester.widget<InkWell>(
      find.descendant(
        of: find.byKey(const ValueKey('composer-interrupt')),
        matching: find.byType(InkWell),
      ),
    );
    expect(stop.onTap, isNotNull);
  });

  testWidgets('delivery indicators use the left gutter and sent is silent', (
    tester,
  ) async {
    final api = ApiClient(
      serverUrl: 'https://aa.xmfind.cn',
      token: 'test-token',
    );
    addTearDown(api.close);
    final sending = TimelineEntry.localUserMessage(
      sessionId: 'session',
      clientMessageId: 'client-1',
      text: '继续处理',
    );

    await _pumpMessage(tester, entry: sending, api: api);
    final sendingRect = tester.getRect(
      find.byKey(const ValueKey('message-delivery-sending')),
    );
    final textRect = tester.getRect(find.text('继续处理'));
    expect(sendingRect.right, lessThan(textRect.left));
    expect(find.text('发送成功'), findsNothing);

    await _pumpMessage(
      tester,
      entry: sending.copyWith(deliveryState: DeliveryState.failed),
      api: api,
    );
    expect(
      find.byKey(const ValueKey('message-delivery-failed')),
      findsOneWidget,
    );
    expect(find.text('发送失败'), findsNothing);

    await _pumpMessage(
      tester,
      entry: sending.copyWith(deliveryState: DeliveryState.sent),
      api: api,
    );
    final sentRect = tester.getRect(
      find.byKey(const ValueKey('message-delivery-sent')),
    );
    expect(sentRect.isEmpty, isTrue);
    expect(find.text('发送成功'), findsNothing);

    for (final state in <DeliveryState>[
      DeliveryState.accepted,
      DeliveryState.uncertain,
    ]) {
      await _pumpMessage(
        tester,
        entry: sending.copyWith(deliveryState: state),
        api: api,
      );
      expect(
        find.byKey(const ValueKey('message-delivery-sent')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('message-delivery-pending-confirmation')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('message-delivery-uncertain')),
        findsNothing,
      );
    }
  });
}

Future<void> _pumpComposer(
  WidgetTester tester, {
  required SessionSummary session,
  Size size = const Size(390, 844),
  double keyboardInset = 0,
  bool canQueueWhileBusy = true,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..viewInsets = FakeViewPadding(bottom: keyboardInset);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetViewInsets);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: Column(
          children: <Widget>[
            const Expanded(child: SizedBox.expand()),
            SessionComposer(
              session: session,
              commands: const <RuntimeCommand>[
                RuntimeCommand(
                  id: 'goal',
                  title: '目标',
                  description: '设置会话目标',
                  enabled: true,
                  acceptsArgs: true,
                ),
                RuntimeCommand(
                  id: 'plan',
                  title: '计划',
                  description: '先制定计划',
                  enabled: true,
                  acceptsArgs: true,
                ),
              ],
              sending: false,
              switchingTakeover: false,
              canQueueWhileBusy: canQueueWhileBusy,
              onSend: (_, _, _) async => true,
              onTakeover: (_) {},
              onInterrupt: () {},
              onRefresh: () async {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pump();
}

Future<void> _pumpMessage(
  WidgetTester tester, {
  required TimelineEntry entry,
  required ApiClient api,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: TimelineMessageRow(entry: entry, api: api, onRetry: () {}),
      ),
    ),
  );
  await tester.pump();
}

SessionSummary _session({SessionStatus status = SessionStatus.idle}) {
  return SessionSummary(
    id: 'session',
    connectorId: 'connector',
    projectId: 'project',
    runtimeId: 'runtime',
    runtimeKind: 'codex',
    runtimeName: 'Codex',
    externalSessionId: null,
    title: '统一移动端',
    cwd: '/workspace',
    status: status,
    takeover: true,
    connectorStatus: RuntimePresence.online,
    pinned: false,
    archived: false,
    unread: false,
    lastReadSeq: 0,
    updatedSeq: 1,
    lastActivityAt: null,
    sortAt: null,
    canRename: false,
  );
}
