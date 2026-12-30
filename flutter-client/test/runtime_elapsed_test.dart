import 'package:agents_anywhere_mobile/core/models.dart';
import 'package:agents_anywhere_mobile/core/session_extensions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('latestUserMessageStartedAt', () {
    test('uses the latest authoritative user message', () {
      final earlier = _entry(
        id: 'earlier',
        role: 'user',
        createdAt: DateTime.utc(2026, 12, 21, 10),
      );
      final assistant = _entry(
        id: 'assistant',
        role: 'assistant',
        createdAt: DateTime.utc(2026, 12, 21, 10, 1),
      );
      final local = TimelineEntry.localUserMessage(
        sessionId: 'session',
        clientMessageId: 'pending',
        text: '继续',
      );

      expect(
        latestUserMessageStartedAt([earlier, assistant, local]),
        earlier.createdAt,
      );
    });

    test('ignores non-message entries', () {
      final tool = _entry(
        id: 'tool',
        role: 'user',
        type: 'tool',
        createdAt: DateTime.utc(2026, 12, 21, 10),
      );
      expect(latestUserMessageStartedAt([tool]), isNull);
    });
  });

  group('formatRuntimeElapsed', () {
    test('formats seconds, minutes and hours without leading empty units', () {
      expect(formatRuntimeElapsed(const Duration(seconds: 5)), '0:05');
      expect(
        formatRuntimeElapsed(const Duration(minutes: 2, seconds: 5)),
        '2:05',
      );
      expect(
        formatRuntimeElapsed(const Duration(hours: 1, minutes: 2, seconds: 5)),
        '1:02:05',
      );
    });

    test('never shows a negative clock', () {
      expect(formatRuntimeElapsed(const Duration(seconds: -3)), '0:00');
    });
  });

  group('hasAssistantResponseAfterLatestUser', () {
    final user = _entry(
      id: 'user',
      role: 'user',
      createdAt: DateTime.utc(2026, 12, 21, 10),
    );

    test('stays false until assistant response content arrives', () {
      expect(hasAssistantResponseAfterLatestUser([user]), isFalse);
      expect(
        hasAssistantResponseAfterLatestUser([
          user,
          _entry(
            id: 'empty',
            role: 'assistant',
            createdAt: DateTime.utc(2026, 12, 21, 10, 1),
            text: '',
          ),
        ]),
        isFalse,
      );
    });

    test('accepts assistant text, reasoning and tool activity', () {
      final assistant = _entry(
        id: 'assistant',
        role: 'assistant',
        createdAt: DateTime.utc(2026, 12, 21, 10, 1),
      );
      final reasoning = _entry(
        id: 'reasoning',
        role: 'assistant',
        type: 'reasoning',
        createdAt: DateTime.utc(2026, 12, 21, 10, 1),
      );
      final tool = _entry(
        id: 'tool',
        role: 'assistant',
        type: 'tool',
        createdAt: DateTime.utc(2026, 12, 21, 10, 1),
      );
      expect(hasAssistantResponseAfterLatestUser([user, assistant]), isTrue);
      expect(hasAssistantResponseAfterLatestUser([user, reasoning]), isTrue);
      expect(hasAssistantResponseAfterLatestUser([user, tool]), isTrue);
    });

    test('does not reuse an earlier turn while a local message is pending', () {
      final earlierAssistant = _entry(
        id: 'earlier-assistant',
        role: 'assistant',
        createdAt: DateTime.utc(2026, 12, 21, 10, 1),
      );
      final local = TimelineEntry.localUserMessage(
        sessionId: 'session',
        clientMessageId: 'pending',
        text: '继续',
      );
      expect(
        hasAssistantResponseAfterLatestUser([user, earlierAssistant, local]),
        isFalse,
      );
    });
  });

  group('shouldShowActiveTaskElapsed', () {
    final user = _entry(
      id: 'user',
      role: 'user',
      createdAt: DateTime.utc(2026, 12, 21, 10),
    );
    final assistant = _entry(
      id: 'assistant',
      role: 'assistant',
      createdAt: DateTime.utc(2026, 12, 21, 10, 1),
    );

    test('requires running status and visible assistant content', () {
      expect(
        shouldShowActiveTaskElapsed(SessionStatus.running, [user]),
        isFalse,
      );
      expect(
        shouldShowActiveTaskElapsed(SessionStatus.running, [user, assistant]),
        isTrue,
      );
      for (final status in [
        SessionStatus.idle,
        SessionStatus.pending,
        SessionStatus.waiting,
        SessionStatus.waitingApproval,
      ]) {
        expect(shouldShowActiveTaskElapsed(status, [user, assistant]), isFalse);
      }
    });

    test(
      'does not show the previous turn for a pending local user message',
      () {
        final local = TimelineEntry.localUserMessage(
          sessionId: 'session',
          clientMessageId: 'pending',
          text: '继续',
        );
        expect(
          shouldShowActiveTaskElapsed(SessionStatus.running, [
            user,
            assistant,
            local,
          ]),
          isFalse,
        );
      },
    );
  });
}

TimelineEntry _entry({
  required String id,
  required String role,
  required DateTime createdAt,
  String type = 'message',
  String? text,
}) {
  final timestamp = createdAt.toIso8601String();
  return TimelineEntry.fromJson(<String, dynamic>{
    'id': id,
    'sessionId': 'session',
    'type': type,
    'status': 'done',
    'role': role,
    'content': <String, dynamic>{'text': text ?? id},
    'orderSeq': 1,
    'revision': 1,
    'updatedSeq': 1,
    'createdAt': timestamp,
    'updatedAt': timestamp,
  });
}
