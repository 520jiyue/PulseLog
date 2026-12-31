import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../core/database/app_database.dart';

/// 就诊类型。
enum VisitType {
  outpatient('outpatient', '门诊', Icons.medical_services_outlined),
  emergency('emergency', '急诊', Icons.emergency_outlined),
  inpatient('inpatient', '住院', Icons.local_hospital_outlined),
  checkup('checkup', '体检', Icons.fact_check_outlined),
  followUp('follow_up', '复查', Icons.event_repeat_outlined);

  const VisitType(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static VisitType fromCode(String code) => VisitType.values.firstWhere(
        (e) => e.code == code,
        orElse: () => VisitType.outpatient,
      );
}

/// 附件分类。
enum AttachmentCategory {
  report('report', '化验单', Icons.biotech_outlined),
  prescription('prescription', '处方', Icons.medication_outlined),
  imaging('imaging', '影像', Icons.image_outlined),
  receipt('receipt', '票据', Icons.receipt_long_outlined),
  other('other', '其他', Icons.attach_file);

  const AttachmentCategory(this.code, this.label, this.icon);

  final String code;
  final String label;
  final IconData icon;

  static AttachmentCategory fromCode(String code) =>
      AttachmentCategory.values.firstWhere(
        (e) => e.code == code,
        orElse: () => AttachmentCategory.other,
      );
}

/// 病历列表项聚合视图（含附件数量）。
class VisitSummary {
  const VisitSummary({
    required this.visit,
    required this.attachmentCount,
  });

  final MedicalVisit visit;
  final int attachmentCount;

  VisitType get type => VisitType.fromCode(visit.visitType);

  List<String> get tags => decodeTags(visit.tagsJson);

  DateTime get localDateTime =>
      DateTime.fromMillisecondsSinceEpoch(visit.visitDate, isUtc: true)
          .add(Duration(minutes: visit.tzOffsetMinutes));
}

/// 附件详情（关联 Blob 的内容寻址路径）。
class VisitAttachmentItem {
  const VisitAttachmentItem({
    required this.attachment,
    required this.blob,
  });

  final MedicalAttachment attachment;
  final Blob blob;

  AttachmentCategory get category =>
      AttachmentCategory.fromCode(attachment.category);

  bool get isImage => attachment.mimeType.startsWith('image/');

  bool get isPdf =>
      attachment.mimeType == 'application/pdf' ||
      attachment.fileName.toLowerCase().endsWith('.pdf');
}

/// 新建/更新病历表单输入。
class VisitDraft {
  const VisitDraft({
    required this.visitDate,
    required this.tzOffsetMinutes,
    required this.hospital,
    this.department = '',
    this.doctorName = '',
    this.visitType = VisitType.outpatient,
    this.chiefComplaint = '',
    this.diagnosis = '',
    this.notes = '',
    this.tags = const [],
  });

  final DateTime visitDate;
  final int tzOffsetMinutes;
  final String hospital;
  final String department;
  final String doctorName;
  final VisitType visitType;
  final String chiefComplaint;
  final String diagnosis;
  final String notes;
  final List<String> tags;
}

List<String> decodeTags(String rawJson) {
  try {
    final decoded = jsonDecode(rawJson);
    if (decoded is List) {
      return decoded
          .whereType<String>()
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
    }
  } catch (_) {}
  return const [];
}

String encodeTags(List<String> tags) {
  final cleaned = tags
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toSet()
      .toList();
  return jsonEncode(cleaned);
}
