import 'dart:convert';

import '../data/models.dart';
import 'format.dart';

/// 备份文件解析结果与预览信息。
class BackupInfo {
  final String exportedAt;
  final int activeCount;
  final int deletedCount;
  final int reminderCount;
  final MainData data;

  const BackupInfo({
    required this.exportedAt,
    required this.activeCount,
    required this.deletedCount,
    required this.reminderCount,
    required this.data,
  });
}

/// 生成完整备份 JSON（记录 + 凭证照片 + 回收站 + 提醒）。
String buildBackupJson(MainData data) {
  return const JsonEncoder.withIndent('  ').convert(<String, dynamic>{
    'app': 'renqing-backup',
    'version': 2,
    'exportedAt': nowIsoStr(),
    'data': data.toJson(),
  });
}

/// 解析备份文件：兼容新版 renqing-backup 与旧版导出的 renqing 格式。
BackupInfo parseBackupJson(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) throw const FormatException('备份文件是空的');
  dynamic obj;
  try {
    obj = jsonDecode(trimmed);
  } catch (_) {
    throw const FormatException('文件内容不是有效的备份文件（JSON 格式错误）');
  }
  if (obj is! Map) throw const FormatException('文件内容不是有效的人情簿备份');
  final map = obj.cast<String, dynamic>();
  final app = (map['app'] ?? '').toString();
  final dataRaw = map['data'] is Map
      ? (map['data'] as Map).cast<String, dynamic>()
      : map;
  if (dataRaw['list'] is! List) {
    throw const FormatException('备份文件里没有找到记录列表');
  }
  final data = MainData.fromJson(dataRaw);
  var active = 0;
  var deleted = 0;
  for (final r in data.list) {
    if (r.isDeleted) {
      deleted++;
    } else {
      active++;
    }
  }
  var exportedAt = (map['exportedAt'] ?? data.updatedAt).toString();
  if (exportedAt.isNotEmpty) exportedAt = exportedAt.replaceAll('T', ' ');
  return BackupInfo(
    exportedAt: exportedAt,
    activeCount: active,
    deletedCount: deleted,
    reminderCount: data.reminders.length,
    data: data,
  );
}