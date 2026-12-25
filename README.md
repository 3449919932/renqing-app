# 人情簿

老人友好的家庭礼金往来账本：**首页只有“待回礼”“已回礼”两个大按钮**，其余功能收进右上角“功能”，设置放在左上角。

- 一套 Flutter 代码，同时构建 **iOS（巨魔商店 TrollStore 安装）** 与 **Android（APK 安装）**。
- 数据只保存在自己控制的 **Gitee 私有仓库**：账本用 AES-256-GCM 加密后提交，仓库里只有密文；本机密码用 Argon2id 哈希保存。
- 角色：管理员（自己，iPhone SE3 / iOS 16.1 / TrollStore）、编辑成员（家人安卓）、只读访客（家人安卓，共用代注册的观察者令牌）。

## 功能

| 页面 | 说明 |
| --- | --- |
| 首页 | 两个大按钮：待回礼（红）、已回礼（绿），显示笔数/待还合计 |
| 待回礼 | 只显示：姓名、金额（还欠多少 = 他给我 − 我给他）、备注 |
| 已回礼 | 显示：什么事情、回礼日期、他给我、我给他（我方多送会标出） |
| 功能（右上角） | 新增记录、待审核/待提交、回收站、统计、导入导出、同步刷新 |
| 设置（左上角） | 本机身份、修改密码、同步状态、锁定、重置本机、说明 |

## 角色与权限

| 角色 | 能做什么 | 怎么提交 |
| --- | --- | --- |
| 管理员 admin | 查看、新增、编辑、删除（移入回收站）、恢复/彻底删除、审核通过/驳回、导入导出、立即同步 | 直接更新正式分支的 `data/main.json` |
| 编辑成员 member | 查看、新增、编辑、申请删除 | 写入 `pending/` 分支的加密申请，等管理员审核 |
| 只读访客 viewer | 查看、同步刷新 | 不能写入（观察者令牌只能读） |

每次保存修改/删除都需要输入「编辑密码」，解锁软件需要「查看密码」，进入回收站需要「回收站密码」。

## Gitee 仓库准备（数据仓库，建议私有）

1. 用你的主账号（管理员）在 Gitee 新建**私有**仓库，例如 `renqing-data`，初始化 README（默认分支通常是 `master`，程序会自动识别默认分支名）。
2. 成员管理：把另一位编辑的 Gitee 账号加为「开发者」；把代注册的只读账号加为「观察者」。免费私有仓库总协作人数上限 5。
3. 分支保护：在仓库「管理 → 分支保护」把默认分支（`master` 或 `main`）设为保护分支，只允许管理员推送。`pending` 分支不用保护（成员要能写），管理员第一次在 App 完成配置时会自动创建。
4. 令牌：
   - 管理员：主账号的私人令牌（要有仓库读写权限）。
   - 编辑成员：自己账号的私人令牌。
   - 只读设备：代注册的观察者账号的私人令牌（只能读，不能写）。
5. 同步密钥：管理员在 App 首次配置页点“生成”，把整串密钥发给其他设备粘贴（每台设备核对「密钥指纹」一致）。

> 仓库里只会有 `data/main.json`（正式库，密文）和 `pending/*.json`（待审申请，密文）。**任何数据、令牌、密码、同步密钥都不要提交到这个 GitHub 源码仓库。**

## 首次配置

1. 管理员先配置：身份选「管理员」→ 填称呼、`用户名/仓库名`、令牌、同步密钥（生成）、查看/编辑/回收站密码 → 完成配置并连接。首次会自动创建空的 `data/main.json` 与 `pending` 分支。
2. 其他设备：身份选「编辑成员」或「只读访客」→ 填同一个仓库、对应账号令牌、粘贴同一串同步密钥 → 设置密码即可看到同一本账。

## 数据模型

记录字段：`id`（UUID v4）、`name`、`relation`、`event`（结婚/丧礼/寿宴/生子/乔迁/接收…）、`eventDate`、`moneyIn`（对方送来，整数分）、`moneyBack`（我方送出，整数分）、`backDate`（回礼日期）、`remark`、`createTime`、`updateTime`、`isDeleted`。

- 状态不落库，实时计算：`balance = moneyIn − moneyBack`
  - `balance > 0` → 待回礼（待还礼 / 部分回礼）
  - `balance == 0` 且有金额 → 已回礼（已还礼）
  - `balance < 0` → 已回礼（我方多送）
- 金额精确到分，输入支持 `800`、`800.5`、`800.50`、`¥1,234.56`。
- 回收站的「彻底删除」只从 App 的账本里移除；Git 历史里仍保留旧的密文。

## 仓库文件格式

- 正式库：默认分支 `data/main.json`，内容为 `rq-envelope-v1` 信封（AES-256-GCM，nonce 12 字节，ciphertext+tag，aad=`main`）。
- 待审申请：`pending` 分支 `pending/YYYYMMDD_HHMMSS_<6位随机>.json`，同样加密，aad=`pending`。内容：`applyId`、`submitUser`、`submitTime`、`changeType`（create/update/delete）、`baseVersion`、`data`。
- 普通文件更新/删除都需要带上次读到的 `sha`，冲突会返回失败不会覆盖。

## 构建

### iOS（GitHub Actions 云端构建，免费公开仓库）

推送源码到 GitHub `main` 分支（或手动运行 workflow）即自动触发 `.github/workflows/ios-build.yml`：

1. `flutter pub get` / `flutter analyze` / `flutter test`
2. 从 `tools/app_icon_256.png.b64` 用 macOS 自带 `sips` 还原图标；`flutter build ios --release --no-codesign`
3. `codesign --force --deep --sign - Runner.app` 做 ad-hoc 签名并打成 `renqing-ios-unsigned.ipa`
4. 自动创建 Release（tag：`build-<运行序号>`）并附上 IPA 与 SHA-256

把 IPA 下载到手机（AirDrop/文件 App），用 **TrollStore（巨魔商店）** 打开安装即可。适用 iOS 14.0–16.6.1、16.7 RC、17.0（A12+ 机型）。GitHub 免费私有仓库的 macOS Actions 按 10 倍计费（约 200 分钟/月），公开仓库免费；稳定后可把源码仓库改为私有。

### Android（本地/云端 Linux 构建）

```bash
python3 tools/generate_icons.py   # 可选：重新生成图标（需要 Pillow）
flutter pub get
flutter build apk --release --target-platform android-arm64,android-arm
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

当前 Android release 使用 Flutter 模板默认的 debug 签名（方便直接安装测试），正式长期使用建议自行配置 keystore。

## 目录结构

```
lib/
  main.dart                  入口，按 AppPhase 切换 配置/锁屏/首页
  app_state.dart             全局状态：配置、解锁、同步、提交审核、合并、导入导出
  core/
    format.dart              金额（分/元）、日期、UUID、角色名
    crypto.dart              AES-256-GCM 信封、Argon2id 密码哈希、同步密钥解析
  data/
    models.dart              RecordModel / MainData / PendingApply / AppConfig / Cache
    local_store.dart         本机配置、缓存、待提交队列、安全存储
  domain/
    ledger.dart              差异对比、审核合并、统计
  sync/
    gitee_client.dart        Gitee OpenAPI v5 Contents/Branches
    sync_service.dart        正式库拉推、待审提交、列待审、删除待审
  ui/                        各页面（首页/列表/编辑/审核/回收站/统计/导入导出/设置/首次配置/锁屏）
test/logic_test.dart         金额/模型/统计/加解密/审核合并/Gitee 同步（模拟 HTTP）单测
```

## 暂缓/后续

- 语音播报暂缓（V1 预留文案接口）。
- 按人汇总页未做（统计页已给总收/总送/待还/多送）。
- 多管理员并发推送冲突时目前提示重试，不做自动合并。
