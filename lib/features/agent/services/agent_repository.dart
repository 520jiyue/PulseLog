import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../models/agent_models.dart';
import 'action_draft_parser.dart';

/// 本地 AI 会话与消息仓储（仅本地持久化，不存 API Key）。
class AgentRepository {
  AgentRepository(this._db);

  final AppDatabase _db;
  static const _uuid = Uuid();

  Future<AgentConversation> getOrCreateDefaultConversation(
    String profileId, {
    String? service,
  }) async {
    final existing =
        await (_db.select(_db.agentConversations)
              ..where(
                (t) =>
                    t.profileId.equals(profileId) &
                    t.deletedAt.isNull() &
                    (service == null ? const Constant(true) : t.id.like('$service:%')),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return existing;
    return createConversation(profileId, service: service);
  }

  Future<AgentConversation> createConversation(
    String profileId, {
    String title = '新对话',
    String? service,
  }) async {
    final id = service == null ? _uuid.v4() : '$service:${_uuid.v4()}';
    final now = _db.nowMs();
    await _db
        .into(_db.agentConversations)
        .insert(
          AgentConversationsCompanion.insert(
            id: id,
            profileId: profileId,
            title: Value(title),
            createdAt: now,
            updatedAt: now,
          ),
        );
    return (_db.select(_db.agentConversations)..where((t) => t.id.equals(id))).getSingle();
  }

  Future<List<AgentConversation>> conversations(String profileId, String service) =>
      (_db.select(_db.agentConversations)
            ..where(
              (t) => t.profileId.equals(profileId) & t.deletedAt.isNull() & t.id.like('$service:%'),
            )
            ..orderBy([(t) => OrderingTerm.desc(t.updatedAt), (t) => OrderingTerm.desc(t.rowId)])
            ..limit(50))
          .get();

  Future<bool> resume(String id, String profileId, String service) async {
    if (!id.startsWith('$service:')) return false;
    final n =
        await (_db.update(
              _db.agentConversations,
            )..where((t) => t.id.equals(id) & t.profileId.equals(profileId) & t.deletedAt.isNull()))
            .write(AgentConversationsCompanion(updatedAt: Value(_db.nowMs())));
    return n == 1;
  }

  // Page from the newest end of the conversation index, including ties by rowid.
  Stream<List<AgentMessage>> watchMessages(String conversationId, {required int limit}) {
    return (_db.select(_db.agentMessages)
          ..where((t) => t.conversationId.equals(conversationId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.rowId)])
          ..limit(limit))
        .watch()
        .map((rows) => rows.reversed.toList(growable: false));
  }

  Future<List<AgentMessage>> listRecentMessages(String conversationId, {int limit = 16}) async {
    final rows =
        await (_db.select(_db.agentMessages)
              ..where((t) => t.conversationId.equals(conversationId))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt), (t) => OrderingTerm.desc(t.rowId)])
              ..limit(limit))
            .get();
    return rows.reversed.toList();
  }

  Future<String> appendMessage({
    required String conversationId,
    required String role,
    required String content,
    String? imageBlobId,
    List<AgentDraftEnvelope> drafts = const [],
    String? modelName,
  }) async {
    final id = _uuid.v4();
    final now = _db.nowMs();
    await _db.transaction(() async {
      await _db
          .into(_db.agentMessages)
          .insert(
            AgentMessagesCompanion.insert(
              id: id,
              conversationId: conversationId,
              role: role,
              content: content,
              imageBlobId: Value(imageBlobId),
              draftsJson: Value(drafts.isEmpty ? null : ActionDraftParser.encodeDrafts(drafts)),
              modelName: Value(modelName),
              createdAt: now,
            ),
          );
      if (role == 'user' && content.trim().isNotEmpty) {
        final title = String.fromCharCodes(
          content.trim().replaceAll(RegExp(r'\s+'), ' ').runes.take(30),
        );
        await (_db.update(_db.agentConversations)
              ..where((t) => t.id.equals(conversationId) & t.title.equals('新对话')))
            .write(AgentConversationsCompanion(title: Value(title)));
      }
      await (_db.update(_db.agentConversations)..where((t) => t.id.equals(conversationId))).write(
        AgentConversationsCompanion(updatedAt: Value(now)),
      );
    });
    return id;
  }

  Future<void> attachMealPhoto(String messageId, String blobId) async {
    await (_db.update(_db.agentMessages)
          ..where((t) => t.id.equals(messageId) & t.role.equals('user')))
        .write(AgentMessagesCompanion(imageBlobId: Value(blobId)));
  }

  // One transaction claims the pending draft, writes the health row and
  // updates only the selected card. Concurrent confirmations see its new status.
  Future<bool> updateDraft({
    required String messageId,
    required String draftId,
    required DraftStatus status,
    AgentDraftAction? updatedAction,
    Future<void> Function()? writeRecord,
  }) => _db.transaction(() async {
    final row = await (_db.select(
      _db.agentMessages,
    )..where((t) => t.id.equals(messageId))).getSingleOrNull();
    if (row == null) return false;
    final drafts = ActionDraftParser.decodeDrafts(row.draftsJson);
    final target = drafts.where((e) => e.id == draftId).firstOrNull;
    if (target == null || target.status != DraftStatus.pending) return false;
    if (updatedAction != null && updatedAction.kind != target.action.kind) return false;
    if (writeRecord != null) await writeRecord();
    final next = [
      for (final d in drafts)
        if (d.id == draftId) d.copyWith(status: status, action: updatedAction ?? d.action) else d,
    ];
    await (_db.update(_db.agentMessages)..where((t) => t.id.equals(messageId))).write(
      AgentMessagesCompanion(draftsJson: Value(ActionDraftParser.encodeDrafts(next))),
    );
    return true;
  });
}
