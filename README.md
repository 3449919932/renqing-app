# 人情簿（v1.0.4）

老人友好的家庭礼金往来账本：**首页只有“待回礼”“已回礼”两个大按钮**，其余功能收进右上角“功能”，设置放在左上角。

- 一套 Flutter 代码，同时构建 **iOS（巨魔商店 TrollStore 安装）** 与 **Android（APK 安装）**。
- 数据只保存在自己控制的 **Gitee 私有仓库**：账本用 AES-256-GCM 加密后提交，仓库里只有密文；本机密码用 Argon2id 哈希保存。
- 角色：管理员（自己）、编辑成员（家人）、只读成员（家人，共用代注册的观察者账号令牌）。管理员在 Gitee 仓库「管理 → 仓库成员管理」邀请成员即可让对方看到并读写仓库。

## 功能

| 页面 | 说明 |
| --- | --- |
| 首页 | 两个大按钮：待回礼（红）、已回礼（绿），显示笔数/待还合计；同步出错时用大白话提示并指向“设置 → 同步诊断” |
| 待回礼 | 顶部大字搜索框可搜姓名/事由/备注，也可点绿色话筒直接说姓名搜索；显示姓名、金额（还欠多少 = 他给我 − 我给他，同时显示人民币大写）、备注；点头像朗读“姓名，还差多少元” |
| 已回礼 | 同样支持大字搜索和语音说姓名搜索；显示什么事情、回礼日期、他给我、我给他（同时显示大写，我方多送会标出）；点头像朗读双方金额 |
| 新增/编辑 | 支持拍照识别小票自动填姓名、金额、日期、事由，保存前可手动修改；支持选相册图片 |
| 功能（右上角） | 新增记录、待审核/待提交、回收站、统计、导入导出、同步刷新 |
| 设置（左上角） | 本机身份、修改编辑/回收站密码（仅管理员可见）、同步诊断、退出人情簿、重置本机配置、说明 |

## 角色与权限

| 角色 | 能做什么 | 怎么提交 |
| --- | --- | --- |
| 管理员 admin | 查看、新增、编辑、删除（移入回收站）、恢复/彻底删除、审核通过/驳回、导入导出、立即同步 | 直接更新正式分支的 `data/main.json` |
| 编辑成员 member | 查看、新增、编辑、申请删除 | 写入 `pending/` 分支的加密申请，等管理员审核 |
| 只读成员 viewer | 查看、同步刷新 | 不能写入（观察者令牌只能读） |

每次保存修改/删除都需要输入「编辑密码」，进入回收站需要「回收站密码」。已移除查看密码和锁屏页：打开软件直接进首页。

## Gitee 仓库准备（数据仓库，建议私有）

1. 用主账号（管理员）在 Gitee 新建**私有**仓库，例如 `renqing-data`；初始化 README 或不初始化均可，程序会自动识别默认分支名（`master`/`main`）。
2. 成员管理：在仓库「管理 → 仓库成员管理」把编辑成员账号加为「开发者」；把只读账号加为「观察者」。免费私有仓库协作人数上限 5。
3. 分支保护：建议把默认分支设为保护分支，只允许管理员推送；`pending` 分支不用保护（成员要能写），管理员首次在 App 完成配置时会自动创建。
4. 令牌：
   - 管理员：主账号私人令牌（要有仓库读写权限）。
   - 编辑成员：自己账号的私人令牌。
   - 只读设备：代注册的观察者账号私人令牌（只读）。
5. 同步密钥：管理员首次配置时点“生成”，把整串密钥发给其他设备粘贴（每台设备核对密钥指纹一致）。

> 仓库里只会有 `data/main.json`（正式库，密文）和 `pending/*.json`（待审申请，密文）。**任何数据、令牌、密码、同步密钥都不要提交到 GitHub 源码仓库。**

## 首次配置

1. 管理员：填称呼、`用户名/仓库名`、令牌 → 点“识别身份”自动识别为管理员 → 生成同步密钥并保存，填写编辑密码、回收站密码 → 完成配置并连接。
2. 编辑成员：填同一个仓库、自己账号令牌 → 点“识别身份”自动识别为编辑成员 → 粘贴管理员给的同步密钥 → 填管理员给的编辑密码。
3. 只读成员：填同一个仓库、观察者账号令牌 → 点“识别身份”自动识别为只读成员 → 粘贴同步密钥，无需密码。

## 数据模型

记录字段：`id`（UUID v4）、`name`、`relation`、`event`（结婚/丧礼/寿宴/生子/乔迁/接收…）、`eventDate`、`moneyIn`（对方送来，整数分）、`moneyBack`（我方送出，整数分）、`backDate`（回礼日期）、`remark`、`createTime`、`updateTime`、`isDeleted`。

- 状态不落库，实时计算：`balance = moneyIn − moneyBack`
  - `balance > 0` → 待回礼
  - `balance == 0` 且有金额 → 已回礼
  - `balance < 0` → 已回礼（我方多送）
- 金额精确到分，输入支持 `800`、`800.5`、`800.50`、`¥1,234.56`，输入框下方实时显示人民币大写。
- 回收站的「彻底删除」只从 App 的账本里移除；Git 历史里仍保留旧的密文。

## 仓库文件格式

- 正式库：默认分支 `data/main.json`，内容为 `rq-envelope-v1` 信封（AES-256-GCM，nonce 12 字节，ciphertext+tag，aad=`main`）。
- 待审申请：`pending` 分支 `pending/YYYYMMDD_HHMMSS_<6位随机>.json`，同样加密，aad=`pending`。内容：`applyId`、`submitUser`、`submitTime`、`changeType`（create/update/delete）、`baseVersion`、`data`。
- 更新/删除前都会先读取远端最新文件 sha，再带最新 sha 写入；遇到 sha 冲突（400/409/422）自动重取最新 sha 重试一次，不会覆盖别人的新提交。

## 构建（GitHub Actions 同时构建 iOS + 安卓）

推送源码到 GitHub `main` 分支（或手动运行 workflow）会触发 `.github/workflows/ios-build.yml`，并行构建：

1. `meta`：读取 `pubspec.yaml` 版本号。
2. `build-ios`（macos-15-intel）：`flutter pub get` / `flutter analyze --no-fatal-infos` / `flutter test` → `flutter build ios --release --no-codesign` → `codesign --force --deep --sign - Runner.app` → 打包 `renqing-ios-v<版本>.ipa` 与 SHA-256。
3. `build-android`（ubuntu-latest，Java 17）：同样的检查与测试 → `flutter build apk --release --target-platform android-arm64,android-arm` → 输出 `renqing-android-v<版本>.apk` 与 SHA-256。
4. `release`：两个平台都成功后创建同一个 Release（tag：`build-<运行序号>`，标题带版本号），同时附上 iOS/安卓安装包及校验文件。

> 安卓 release 目前使用 Flutter 模板默认的 debug 签名（方便直接安装测试）；iOS 为 ad-hoc 签名，适合 TrollStore 安装。

## 搜索与朗读（v1.0.4）

- 待回礼/已回礼列表顶部新增大字搜索框，输入姓名、关系、事由或备注即时筛选，并显示“找到 N 笔（共 M 笔）”。
- 搜索框右侧绿色话筒支持语音搜索：安卓调起系统语音识别（不需要额外申请录音权限），iOS 使用系统中文语音识别（首次会询问麦克风和语音识别权限）；听不出或手机不支持时会给出中文提示，仍可手动输入。

## 安卓朗读说明（v1.0.4）

- `AndroidManifest.xml` 的 `<queries>` 已声明 `android.intent.action.TTS_SERVICE`，Android 11+ 才能发现讯飞等系统 TTS 引擎。
- 初始化失败、中文语言不可用、朗读失败都会把具体原因返回给界面，点击头像朗读失败时会弹出“朗读失败：……”提示，不再静默无声。
- 若系统没有中文语音，请到 系统设置 → 无障碍 → 文字转语音设置 检查首选引擎和语言。

## 目录结构

```
lib/
  main.dart                  入口，按 AppPhase 切换 配置/首页
  app_state.dart             全局状态：配置、同步、提交审核、合并、导入导出
  core/
    format.dart              金额（分/元/大写/朗读文案）、日期、UUID、角色名
    crypto.dart              AES-256-GCM 信封、Argon2id 密码哈希、同步密钥解析
    native_bridge.dart       原生通道：朗读、拍照/相册 OCR、退出软件
    ocr_parser.dart          OCR 文本解析姓名/金额/日期/事由
  data/
    models.dart              RecordModel / MainData / PendingApply / AppConfig / Cache
    local_store.dart         本机配置、缓存、待提交队列、安全存储
  domain/
    ledger.dart              差异对比、审核合并、统计
  sync/
    gitee_client.dart        Gitee OpenAPI v5 Contents/Branches
    sync_service.dart        正式库拉推、待审提交、列待审、删除待审
  ui/                        各页面（首页/列表/编辑/审核/回收站/统计/导入导出/设置/首次配置）
test/logic_test.dart         金额/模型/统计/加解密/审核合并/Gitee 同步（模拟 HTTP）单测
```

## 暂缓/后续

- 按人汇总页未做（统计页已给总收/总送/待还/多送）。
- 多管理员并发推送冲突时目前自动重试一次，仍失败则提示重试，不做自动合并。
- 安卓包关闭了 R8 压缩（体积约 68MB），后续可在稳定网络构建环境重新评估是否开启。
