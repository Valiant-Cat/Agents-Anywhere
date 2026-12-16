import 'dart:convert';
import 'dart:io';

import 'package:agents_anywhere_mobile/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a session summary and keeps runtime identity separate', () {
    final session = SessionSummary.fromJson(<String, dynamic>{
      'id': 'session-1',
      'connectorId': 'connector-1',
      'projectId': 'project-1',
      'runtime': 'codex',
      'runtimeId': 'runtime-1',
      'runtimeName': '工作机 Codex',
      'title': '修复登录',
      'status': 'running',
      'takeover': true,
      'connectorStatus': 'online',
      'unread': false,
      'updatedSeq': 42,
    });

    expect(session.id, 'session-1');
    expect(session.runtimeKind, 'codex');
    expect(session.runtimeId, 'runtime-1');
    expect(session.status, SessionStatus.running);
    expect(session.status.isBusy, isTrue);
    expect(session.takeover, isTrue);
  });

  test(
    'local user delivery state is visible through the left gutter model',
    () {
      final entry = TimelineEntry.localUserMessage(
        sessionId: 'session-1',
        clientMessageId: 'client-1',
        text: '继续处理',
      );

      expect(entry.isLocal, isTrue);
      expect(entry.isUser, isTrue);
      expect(entry.deliveryState, DeliveryState.sending);
      expect(entry.displayText, '继续处理');
      expect(
        entry.copyWith(deliveryState: DeliveryState.failed).deliveryState,
        DeliveryState.failed,
      );
    },
  );

  test('dashboard snapshot accepts runtimes without changing the schema', () {
    final dashboard = DashboardData.fromSnapshot(<String, dynamic>{
      'connectors': <dynamic>[
        <String, dynamic>{
          'id': 'connector-1',
          'name': 'Mac Studio',
          'connectorKind': 'desktop',
          'status': 'online',
        },
      ],
      'projects': <dynamic>[
        <String, dynamic>{
          'id': 'project-1',
          'connectorId': 'connector-1',
          'name': 'Agents Anywhere',
          'workspacePath': '/workspace/Agents-Anywhere',
        },
      ],
      'sessions': <dynamic>[],
      'runtimes': <dynamic>[
        <String, dynamic>{
          'connectorId': 'connector-1',
          'runtimeId': 'runtime-1',
          'runtimeType': 'codex',
          'displayName': 'Codex',
          'status': 'running',
          'configured': true,
          'active': true,
        },
      ],
    });

    expect(dashboard.connectors.single.name, 'Mac Studio');
    expect(dashboard.projects.single.name, 'Agents Anywhere');
    expect(dashboard.runtimes.single.runtimeKind, 'codex');
    expect(dashboard.runtimes.single.usable, isTrue);
  });

  test('capability usability requires supported, available, and allowed', () {
    final capabilities = CapabilitySet.fromJson(<String, dynamic>{
      'revision': 12,
      'capabilities': <dynamic>[
        <String, dynamic>{
          'capabilityId': 'session.queue',
          'runtime': 'codex',
          'runtimeId': 'runtime-1',
          'supported': true,
          'available': true,
          'allowed': true,
        },
        <String, dynamic>{
          'capabilityId': 'session.interrupt',
          'runtime': 'codex',
          'runtimeId': 'runtime-1',
          'supported': true,
          'available': false,
          'allowed': true,
        },
      ],
    });

    expect(capabilities.revision, 12);
    expect(
      capabilities.allows(
        'session.queue',
        runtimeId: 'runtime-1',
        runtimeType: 'codex',
      ),
      isTrue,
    );
    expect(
      capabilities.allows('session.interrupt', runtimeId: 'runtime-1'),
      isFalse,
    );
    expect(
      capabilities.allows('session.queue', runtimeId: 'runtime-2'),
      isFalse,
    );
  });

  test('missing effective capabilities default to an empty capability set', () {
    final capabilities = CapabilitySet.fromJson(const <String, dynamic>{});

    expect(capabilities.revision, 0);
    expect(capabilities.capabilities, isEmpty);
    expect(capabilities.allows('session.queue'), isFalse);
  });

  test(
    'server timeline reconciles a local message from source.clientMessageId',
    () {
      final fixture =
          jsonDecode(
                File('test/fixtures/session_snapshot.json').readAsStringSync(),
              )
              as Map<String, dynamic>;
      final timeline = asJsonMap(fixture['timeline']);
      final serverItems = asJsonList(
        timeline['items'],
      ).map(asJsonMap).map(TimelineEntry.fromJson).toList(growable: false);
      final local = TimelineEntry.localUserMessage(
        sessionId: 'session',
        clientMessageId: 'client-live',
        text: '继续处理',
      );

      expect(serverItems.first.echoClientMessageId, 'client-live');

      final reconciled = reconcileTimelineSnapshot(
        serverItems: serverItems,
        localItems: <TimelineEntry>[local],
      );

      expect(reconciled, hasLength(2));
      expect(reconciled.first.id, 'item-user');
      expect(reconciled.where((item) => item.id == local.id), isEmpty);
    },
  );
}
