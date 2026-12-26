import '../core/format.dart';

/// 本机角色。
enum AppRole {
  admin,
  member,
  viewer;

  static AppRole parse(String? v) {
    switch (v) {
      case 'admin':
        return AppRole.admin;
      case 'member':
        return AppRole.member;
      default:
        return AppRole.viewer;
    }
  }

  String get key {
    switch (this) {
      case AppRole.admin:
        return 'admin';
      case AppRole.member:
        return 'member';
      case AppRole.viewer:
        return 'viewer';
    }
  }

  String get label => roleLabel(key);
}

/// 一条记录的修改历史（管理员/成员操作留痕）。
class RecordChange {
  String time;
  String user;
  String action;
  String detail;

  RecordChange({
    required this.time,
    required this.user,
    required this.action,
    required this.detail,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'time': time,
    'user': user,
    'action': action,
    'detail': detail,
  };

  factory RecordChange.fromJson(Map<String, dynamic> j) => RecordChange(
    time: (j['time'] ?? '').toString(),
    user: (j['user'] ?? '').toString(),
    action: (j['action'] ?? '').toString(),
    detail: (j['detail'] ?? '').toString(),
  );
}

class RecordModel {
  String id;
  String name;
  String relation;
  String event;
  String eventDate;
  int moneyIn; // 对方送来，单位：分
  int moneyBack; // 我方送出，单位：分
  String backDate; // 回礼日期，可空
  String remark;
  String remindDate; // 回礼提醒日期（yyyy-MM-dd，可空）
  String photo; // 凭证照片（压缩后的 JPEG base64，可空）
  List<RecordChange> history; // 修改历史
  String createTime;
  String updateTime;
  bool isDeleted;

  RecordModel({
    required this.id,
    required this.name,
    this.relation = '',
    this.event = '',
    required this.eventDate,
    required this.moneyIn,
    required this.moneyBack,
    this.backDate = '',
    this.remark = '',
    this.remindDate = '',
    this.photo = '',
    List<RecordChange>? history,
    required this.createTime,
    required this.updateTime,
    this.isDeleted = false,
  }) : history = history ?? <RecordChange>[];

  int get balance => moneyIn - moneyBack;

  /// 待回礼：我方还欠对方。
  bool get isDue => !isDeleted && balance > 0;

  /// 已回礼：双方结清（差额为 0）。
  bool get isReturned =>
      !isDeleted && balance == 0 && (moneyIn > 0 || moneyBack > 0);

  /// 兼容旧代码：isDone 现在只表示已回礼（结清）。
  bool get isDone => isReturned;

  /// 已送礼：我给他多于他给我（包括他给 0 的纯送礼）。
  bool get isGiftGiven => !isDeleted && balance < 0;

  String get statusLabel {
    if (balance > 0) {
      return moneyBack > 0 ? '部分回礼' : '待回礼';
    }
    if (balance == 0) return '已回礼';
    return '已送礼';
  }

  /// 已回礼列表显示的“回礼时间”。
  String get displayBackDate {
    if (backDate.isNotEmpty) return backDate;
    final u = dateOnly(updateTime);
    if (u.isNotEmpty) return u;
    return eventDate;
  }

  RecordModel copyWith({
    String? id,
    String? name,
    String? relation,
    String? event,
    String? eventDate,
    int? moneyIn,
    int? moneyBack,
    String? backDate,
    String? remark,
    String? remindDate,
    String? photo,
    List<RecordChange>? history,
    String? createTime,
    String? updateTime,
    bool? isDeleted,
  }) {
    return RecordModel(
      id: id ?? this.id,
      name: name ?? this.name,
      relation: relation ?? this.relation,
      event: event ?? this.event,
      eventDate: eventDate ?? this.eventDate,
      moneyIn: moneyIn ?? this.moneyIn,
      moneyBack: moneyBack ?? this.moneyBack,
      backDate: backDate ?? this.backDate,
      remark: remark ?? this.remark,
      remindDate: remindDate ?? this.remindDate,
      photo: photo ?? this.photo,
      history: history ?? this.history,
      createTime: createTime ?? this.createTime,
      updateTime: updateTime ?? this.updateTime,
      isDeleted: isDeleted ?? this.isDeleted,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'name': name,
    'relation': relation,
    'event': event,
    'eventDate': eventDate,
    'moneyIn': moneyIn,
    'moneyBack': moneyBack,
    'backDate': backDate,
    'remark': remark,
    'remindDate': remindDate,
    'photo': photo,
    'history': history.map((e) => e.toJson()).toList(),
    'createTime': createTime,
    'updateTime': updateTime,
    'isDeleted': isDeleted,
  };

  factory RecordModel.fromJson(Map<String, dynamic> j) {
    int asInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.round();
      if (v is String) return int.tryParse(v) ?? 0;
      return 0;
    }

    return RecordModel(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '').toString(),
      relation: (j['relation'] ?? '').toString(),
      event: (j['event'] ?? '').toString(),
      eventDate: (j['eventDate'] ?? '').toString(),
      moneyIn: asInt(j['moneyIn']),
      moneyBack: asInt(j['moneyBack']),
      backDate: (j['backDate'] ?? '').toString(),
      remark: (j['remark'] ?? '').toString(),
      remindDate: (j['remindDate'] ?? '').toString(),
      photo: (j['photo'] ?? '').toString(),
      history: (j['history'] is List)
          ? (j['history'] as List)
                .whereType<Map>()
                .map((e) => RecordChange.fromJson(e.cast<String, dynamic>()))
                .toList()
          : <RecordChange>[],
      createTime: (j['createTime'] ?? '').toString(),
      updateTime: (j['updateTime'] ?? '').toString(),
      isDeleted: j['isDeleted'] == true,
    );
  }
}

/// 独立提醒：只记“什么事 + 日期”，到当天早上提醒。
class ReminderItem {
  String id;
  String title;
  String date; // yyyy-MM-dd
  String createTime;
  String updateTime;

  ReminderItem({
    required this.id,
    required this.title,
    required this.date,
    required this.createTime,
    required this.updateTime,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'date': date,
    'createTime': createTime,
    'updateTime': updateTime,
  };

  factory ReminderItem.fromJson(Map<String, dynamic> j) => ReminderItem(
    id: (j['id'] ?? '').toString(),
    title: (j['title'] ?? '').toString(),
    date: (j['date'] ?? '').toString(),
    createTime: (j['createTime'] ?? '').toString(),
    updateTime: (j['updateTime'] ?? '').toString(),
  );
}

class MainData {
  int version;
  String updatedAt;
  List<RecordModel> list;
  List<ReminderItem> reminders;

  MainData({
    required this.version,
    required this.updatedAt,
    required this.list,
    List<ReminderItem>? reminders,
  }) : reminders = reminders ?? <ReminderItem>[];

  factory MainData.empty() => MainData(
    version: 1,
    updatedAt: nowIso(),
    list: <RecordModel>[],
    reminders: <ReminderItem>[],
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'version': version,
    'updatedAt': updatedAt,
    'list': list.map((e) => e.toJson()).toList(),
    'reminders': reminders.map((e) => e.toJson()).toList(),
  };

  factory MainData.fromJson(Map<String, dynamic> j) {
    final rawList = j['list'];
    final records = <RecordModel>[];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map)
          records.add(RecordModel.fromJson(item.cast<String, dynamic>()));
      }
    }
    final rawReminders = j['reminders'];
    final reminders = <ReminderItem>[];
    if (rawReminders is List) {
      for (final item in rawReminders) {
        if (item is Map)
          reminders.add(ReminderItem.fromJson(item.cast<String, dynamic>()));
      }
    }
    return MainData(
      version: (j['version'] is num)
          ? (j['version'] as num).toInt()
          : int.tryParse('${j['version']}') ?? 0,
      updatedAt: (j['updatedAt'] ?? '').toString(),
      list: records,
      reminders: reminders,
    );
  }
}

/// 待审核申请（changeType: create / update / delete）。
class PendingApply {
  String applyId;
  String submitUser;
  String submitTime;
  String changeType;
  int baseVersion;
  RecordModel data;

  PendingApply({
    required this.applyId,
    required this.submitUser,
    required this.submitTime,
    required this.changeType,
    required this.baseVersion,
    required this.data,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'applyId': applyId,
    'submitUser': submitUser,
    'submitTime': submitTime,
    'changeType': changeType,
    'baseVersion': baseVersion,
    'data': data.toJson(),
  };

  factory PendingApply.fromJson(Map<String, dynamic> j) {
    final d = j['data'];
    return PendingApply(
      applyId: (j['applyId'] ?? '').toString(),
      submitUser: (j['submitUser'] ?? '').toString(),
      submitTime: (j['submitTime'] ?? '').toString(),
      changeType: (j['changeType'] ?? 'update').toString(),
      baseVersion: (j['baseVersion'] is num)
          ? (j['baseVersion'] as num).toInt()
          : 0,
      data: d is Map
          ? RecordModel.fromJson(d.cast<String, dynamic>())
          : RecordModel(
              id: '',
              name: '',
              eventDate: '',
              moneyIn: 0,
              moneyBack: 0,
              createTime: '',
              updateTime: '',
            ),
    );
  }
}

/// 本地配置（不含令牌与同步密钥，那两个放安全存储）。
class AppConfig {
  AppRole role;
  String nickname;
  String owner;
  String repo;
  String mainBranch; // 正式库所在分支（Gitee 默认分支，通常是 master）
  String viewHash;
  String? editHash;
  String? recycleHash;
  bool listPaging; // 待回礼/已回礼/已送礼名单是否分页显示
  int pageSize; // 每页显示条数
  String updateUrl; // 自定义更新源（latest.json 地址，空则用默认源）
  double speechRate; // 朗读语速 0.6~1.4（默认 1.0）
  double speechPitch; // 朗读音高 0.8~1.2（默认 1.0）

  AppConfig({
    required this.role,
    required this.nickname,
    required this.owner,
    required this.repo,
    this.mainBranch = '',
    required this.viewHash,
    this.editHash,
    this.recycleHash,
    this.listPaging = true,
    this.pageSize = 20,
    this.updateUrl = '',
    this.speechRate = 1.0,
    this.speechPitch = 1.0,
  });

  String get repoFull => '$owner/$repo';

  Map<String, dynamic> toJson() => <String, dynamic>{
    'role': role.key,
    'nickname': nickname,
    'owner': owner,
    'repo': repo,
    'mainBranch': mainBranch,
    'viewHash': viewHash,
    'editHash': editHash,
    'recycleHash': recycleHash,
    'listPaging': listPaging,
    'pageSize': pageSize,
    'updateUrl': updateUrl,
    'speechRate': speechRate,
    'speechPitch': speechPitch,
  };

  factory AppConfig.fromJson(Map<String, dynamic> j) => AppConfig(
    role: AppRole.parse(j['role'] as String?),
    nickname: (j['nickname'] ?? '').toString(),
    owner: (j['owner'] ?? '').toString(),
    repo: (j['repo'] ?? '').toString(),
    mainBranch: (j['mainBranch'] ?? '').toString(),
    viewHash: (j['viewHash'] ?? '').toString(),
    editHash: j['editHash'] as String?,
    recycleHash: j['recycleHash'] as String?,
    listPaging: j['listPaging'] != false,
    pageSize: (j['pageSize'] as num?)?.toInt() ?? 20,
    updateUrl: (j['updateUrl'] ?? '').toString(),
    speechRate: ((j['speechRate'] as num?)?.toDouble() ?? 1.0).clamp(0.6, 1.4),
    speechPitch: ((j['speechPitch'] as num?)?.toDouble() ?? 1.0).clamp(0.8, 1.2),
  );
}

/// 本地缓存的正式库（带远端 sha）。
class MainCache {
  MainData data;
  String sha; // 远端 main.json 的 sha，空串表示远端还没有该文件
  String fetchedAt;
  bool dirty; // 管理员离线改了本机、还没推送成功
  int dirtyCount; // 本机尚未上传的修改次数（用于首页“待上传 X 条”）

  MainCache({
    required this.data,
    required this.sha,
    required this.fetchedAt,
    this.dirty = false,
    this.dirtyCount = 0,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'data': data.toJson(),
    'sha': sha,
    'fetchedAt': fetchedAt,
    'dirty': dirty,
    'dirtyCount': dirtyCount,
  };

  factory MainCache.fromJson(Map<String, dynamic> j) {
    final d = j['data'];
    final dirty = j['dirty'] == true;
    final cnt = (j['dirtyCount'] as num?)?.toInt() ?? 0;
    return MainCache(
      data: d is Map
          ? MainData.fromJson(d.cast<String, dynamic>())
          : MainData.empty(),
      sha: (j['sha'] ?? '').toString(),
      fetchedAt: (j['fetchedAt'] ?? '').toString(),
      dirty: dirty,
      dirtyCount: dirty ? (cnt > 0 ? cnt : 1) : 0,
    );
  }
}

/// 成员本机尚未成功上传的待审申请。
class OutboxItem {
  PendingApply apply;
  String fileName;
  String lastError;

  OutboxItem({
    required this.apply,
    required this.fileName,
    this.lastError = '',
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
    'apply': apply.toJson(),
    'fileName': fileName,
    'lastError': lastError,
  };

  factory OutboxItem.fromJson(Map<String, dynamic> j) => OutboxItem(
    apply: PendingApply.fromJson((j['apply'] as Map).cast<String, dynamic>()),
    fileName: (j['fileName'] ?? '').toString(),
    lastError: (j['lastError'] ?? '').toString(),
  );
}

/// 管理员拉取到的待审申请（带远端文件信息）。
class PendingRemote {
  PendingApply apply;
  String fileName;
  String sha;

  PendingRemote({
    required this.apply,
    required this.fileName,
    required this.sha,
  });
}
