import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_providers.dart';
import 'attachment_preview_screen.dart';
import 'visit_form_screen.dart';
import 'visit_models.dart';

/// 病历详情页：展示完整就诊信息、加密附件墙与编辑/软删除入口。
class VisitDetailScreen extends ConsumerWidget {
  const VisitDetailScreen({super.key, required this.visitId});

  final String visitId;

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除病历'),
        content: const Text('删除后将移出病历列表与时间线（保留软删除标记供同步与后续恢复）。确定继续吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final repo = ref.read(visitRepositoryProvider);
    if (repo == null) return;
    await repo.softDeleteVisit(visitId);
    if (context.mounted) Navigator.of(context).pop();
  }

  Future<void> _addAttachment(BuildContext context, WidgetRef ref) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('拍照上传检查单'),
              onTap: () => Navigator.of(ctx).pop('camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('从相册选择图片'),
              onTap: () => Navigator.of(ctx).pop('gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('选择 PDF 或图片文件'),
              onTap: () => Navigator.of(ctx).pop('file'),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    final repo = ref.read(visitRepositoryProvider);
    if (repo == null) return;

    Uint8List? bytes;
    String fileName = '';
    String mime = 'application/octet-stream';

    if (choice == 'camera' || choice == 'gallery') {
      final picker = ImagePicker();
      final xfile = await picker.pickImage(
        source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
        imageQuality: 92,
      );
      if (xfile == null) return;
      bytes = await xfile.readAsBytes();
      fileName = xfile.name.isEmpty ? '病历图片.jpg' : xfile.name;
      mime = p.extension(fileName).toLowerCase() == '.png'
          ? 'image/png'
          : 'image/jpeg';
    } else {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      );
      if (file == null) return;
      bytes = await file.readAsBytes();
      fileName = file.name;
      final ext = p.extension(fileName).toLowerCase();
      mime = switch (ext) {
        '.pdf' => 'application/pdf',
        '.png' => 'image/png',
        '.webp' => 'image/webp',
        _ => 'image/jpeg',
      };
    }

    await repo.attachBytes(
      visitId: visitId,
      bytes: bytes,
      fileName: fileName,
      mimeType: mime,
      category: mime == 'application/pdf'
          ? AttachmentCategory.report
          : AttachmentCategory.imaging,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visitsAsync = ref.watch(allVisitsStreamProvider);
    final attachmentsAsync = ref.watch(visitAttachmentsProvider(visitId));
    final theme = Theme.of(context);

    final visitSummary = visitsAsync.value
        ?.where((e) => e.visit.id == visitId)
        .firstOrNull;

    if (visitSummary == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('病历详情')),
        body: const Center(child: Text('未找到该病历记录')),
      );
    }

    final MedicalVisit v = visitSummary.visit;
    final dateText =
        DateFormat('yyyy年MM月dd日').format(visitSummary.localDateTime);
    final tags = visitSummary.tags;

    return Scaffold(
      appBar: AppBar(
        title: const Text('病历详情'),
        actions: [
          IconButton(
            tooltip: '编辑',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => VisitFormScreen(existing: v),
              ),
            ),
          ),
          IconButton(
            tooltip: '删除',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _confirmDelete(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Chip(
                        avatar: Icon(visitSummary.type.icon, size: 16),
                        label: Text(visitSummary.type.label),
                      ),
                      const Spacer(),
                      Text(
                        dateText,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    v.hospital,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (v.department.isNotEmpty || v.doctorName.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (v.department.isNotEmpty) v.department,
                        if (v.doctorName.isNotEmpty) '${v.doctorName} 医生',
                      ].join(' · '),
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ],
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final tag in tags)
                          Chip(
                            label: Text(tag),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          if (v.chiefComplaint.isNotEmpty)
            _SectionCard(title: '主诉 / 症状', body: v.chiefComplaint),
          if (v.diagnosis.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SectionCard(title: '诊断结论', body: v.diagnosis),
          ],
          if (v.notes.isNotEmpty) ...[
            const SizedBox(height: 12),
            _SectionCard(title: '医嘱 / 备注', body: v.notes),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              Text('病历附件', style: theme.textTheme.titleMedium),
              const Spacer(),
              TextButton.icon(
                onPressed: () => _addAttachment(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('添加附件'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          attachmentsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('加载附件失败：$e'),
            data: (items) {
              if (items.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      '暂无附件，可添加化验单、处方或检查报告（均经 AES-256-GCM 静态加密存储）。',
                      style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                );
              }
              return Column(
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor:
                                theme.colorScheme.primaryContainer,
                            child: Icon(
                              item.isPdf
                                  ? Icons.picture_as_pdf_outlined
                                  : item.category.icon,
                              color: theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                          title: Text(
                            item.attachment.fileName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${item.category.label} · ${(item.attachment.fileSize / 1024).toStringAsFixed(1)} KB',
                          ),
                          trailing: IconButton(
                            tooltip: '移除附件',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () => ref
                                .read(visitRepositoryProvider)
                                ?.removeAttachment(item.attachment.id),
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  AttachmentPreviewScreen(item: item),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 6),
            Text(body, style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}
