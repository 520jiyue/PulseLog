import '../../../core/widgets/record_time.dart';

import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/providers/app_providers.dart';
import 'visit_models.dart';

class _PendingAttachment {
  const _PendingAttachment({
    required this.bytes,
    required this.fileName,
    required this.mimeType,
    required this.category,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
  final AttachmentCategory category;
}

/// 新建 / 编辑病历页面（含标签编辑与附件选取）。
class VisitFormScreen extends ConsumerStatefulWidget {
  const VisitFormScreen({super.key, this.initialTime, this.existing});

  final MedicalVisit? existing;

  final DateTime? initialTime;
  @override
  ConsumerState<VisitFormScreen> createState() => _VisitFormScreenState();
}

class _VisitFormScreenState extends ConsumerState<VisitFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _hospitalCtrl = TextEditingController();
  final _deptCtrl = TextEditingController();
  final _doctorCtrl = TextEditingController();
  final _complaintCtrl = TextEditingController();
  final _diagnosisCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();
  final _tagInputCtrl = TextEditingController();

  late DateTime _visitDate;
  late int _tzOffsetMinutes;
  late VisitType _visitType;
  late List<String> _tags;
  final List<_PendingAttachment> _pendingAttachments = [];
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _hospitalCtrl.text = e.hospital;
      _deptCtrl.text = e.department;
      _doctorCtrl.text = e.doctorName;
      _complaintCtrl.text = e.chiefComplaint;
      _diagnosisCtrl.text = e.diagnosis;
      _notesCtrl.text = e.notes;
      _visitDate = DateTime.fromMillisecondsSinceEpoch(
        e.visitDate,
        isUtc: true,
      ).add(Duration(minutes: e.tzOffsetMinutes));
      _tzOffsetMinutes = e.tzOffsetMinutes;
      _visitType = VisitType.fromCode(e.visitType);
      _tags = List<String>.from(decodeTags(e.tagsJson));
    } else {
      final now = widget.initialTime ?? DateTime.now();
      _visitDate = DateTime(now.year, now.month, now.day, now.hour, now.minute);
      _tzOffsetMinutes = now.timeZoneOffset.inMinutes;
      _visitType = VisitType.outpatient;
      _tags = [];
    }
  }

  @override
  void dispose() {
    _hospitalCtrl.dispose();
    _deptCtrl.dispose();
    _doctorCtrl.dispose();
    _complaintCtrl.dispose();
    _diagnosisCtrl.dispose();
    _notesCtrl.dispose();
    _tagInputCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _visitDate,
      firstDate: DateTime(1950),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      _visitDate = DateTime(
        picked.year,
        picked.month,
        picked.day,
        _visitDate.hour,
        _visitDate.minute,
      );
    });
  }

  void _addTag() {
    final value = _tagInputCtrl.text.trim();
    if (value.isEmpty) return;
    if (!_tags.contains(value)) {
      setState(() => _tags.add(value));
    }
    _tagInputCtrl.clear();
  }

  Future<void> _pickImage(ImageSource source) async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(source: source, imageQuality: 92);
    if (xfile == null) return;
    final bytes = await xfile.readAsBytes();
    final name = xfile.name.isEmpty ? '病历图片.jpg' : xfile.name;
    final ext = p.extension(name).toLowerCase();
    final mime = switch (ext) {
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    setState(() {
      _pendingAttachments.add(
        _PendingAttachment(
          bytes: bytes,
          fileName: name,
          mimeType: mime,
          category: AttachmentCategory.report,
        ),
      );
    });
  }

  Future<void> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
    );
    if (file == null) return;
    final bytes = await file.readAsBytes();
    final ext = p.extension(file.name).toLowerCase();
    final mime = switch (ext) {
      '.pdf' => 'application/pdf',
      '.png' => 'image/png',
      '.webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    setState(() {
      _pendingAttachments.add(
        _PendingAttachment(
          bytes: bytes,
          fileName: file.name,
          mimeType: mime,
          category: ext == '.pdf' ? AttachmentCategory.report : AttachmentCategory.imaging,
        ),
      );
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final repo = ref.read(visitRepositoryProvider);
    final profileId = ref.read(activeProfileIdProvider);
    if (repo == null || profileId == null) return;

    setState(() => _saving = true);
    try {
      final utcDate = wallClockToUtc(_visitDate, _tzOffsetMinutes);
      final draft = VisitDraft(
        visitDate: utcDate,
        tzOffsetMinutes: _tzOffsetMinutes,
        hospital: _hospitalCtrl.text,
        department: _deptCtrl.text,
        doctorName: _doctorCtrl.text,
        visitType: _visitType,
        chiefComplaint: _complaintCtrl.text,
        diagnosis: _diagnosisCtrl.text,
        notes: _notesCtrl.text,
        tags: _tags,
      );

      final String visitId;
      if (widget.existing == null) {
        visitId = await repo.createVisit(profileId: profileId, draft: draft);
      } else {
        visitId = widget.existing!.id;
        await repo.updateVisit(visitId: visitId, draft: draft);
      }

      for (final a in _pendingAttachments) {
        await repo.attachBytes(
          visitId: visitId,
          bytes: a.bytes,
          fileName: a.fileName,
          mimeType: a.mimeType,
          category: a.category,
        );
      }

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final dateText = DateFormat('yyyy年MM月dd日').format(_visitDate);

    return Scaffold(
      appBar: AppBar(
        title: Text(isEdit ? '编辑病历' : '新建病历'),
        actions: [
          TextButton(
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('保存'),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            Text('就诊类型', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final t in VisitType.values)
                  ChoiceChip(
                    label: Text(t.label),
                    avatar: Icon(t.icon, size: 16),
                    selected: _visitType == t,
                    onSelected: (_) => setState(() => _visitType = t),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(12),
              child: InputDecorator(
                decoration: const InputDecoration(
                  labelText: '就诊日期',
                  suffixIcon: Icon(Icons.calendar_today_outlined),
                ),
                child: Text(dateText),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _hospitalCtrl,
              decoration: const InputDecoration(labelText: '医院名称 *', hintText: '例如：北京协和医院'),
              validator: (v) => (v == null || v.trim().isEmpty) ? '请输入医院名称' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _deptCtrl,
                    decoration: const InputDecoration(labelText: '科室', hintText: '例如：呼吸内科'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: _doctorCtrl,
                    decoration: const InputDecoration(labelText: '医生姓名', hintText: '选填'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _complaintCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '主诉 / 症状', hintText: '例如：咳嗽 3 天，伴低热'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _diagnosisCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '诊断结论', hintText: '例如：急性上呼吸道感染'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _notesCtrl,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '医嘱 / 备注',
                hintText: '可记录复查要点、用药提醒或个人感受',
              ),
            ),
            const SizedBox(height: 16),
            Text('标签', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _tagInputCtrl,
                    decoration: const InputDecoration(hintText: '输入标签后点击添加（如：感冒、复查）'),
                    onSubmitted: (_) => _addTag(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(onPressed: _addTag, icon: const Icon(Icons.add)),
              ],
            ),
            if (_tags.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final tag in _tags)
                    InputChip(label: Text(tag), onDeleted: () => setState(() => _tags.remove(tag))),
                ],
              ),
            ],
            const SizedBox(height: 20),
            Text('新增附件（加密保存）', style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.camera),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('拍照'),
                ),
                OutlinedButton.icon(
                  onPressed: () => _pickImage(ImageSource.gallery),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: const Text('相册'),
                ),
                OutlinedButton.icon(
                  onPressed: _pickFile,
                  icon: const Icon(Icons.picture_as_pdf_outlined),
                  label: const Text('选择 PDF/文件'),
                ),
              ],
            ),
            if (_pendingAttachments.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (var i = 0; i < _pendingAttachments.length; i++)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(_pendingAttachments[i].category.icon),
                  title: Text(
                    _pendingAttachments[i].fileName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    '${(_pendingAttachments[i].bytes.length / 1024).toStringAsFixed(1)} KB',
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => setState(() => _pendingAttachments.removeAt(i)),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
