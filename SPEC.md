# 简贴 JianTie — SPEC

极简剪贴板历史插件。Jiong 自用，iPhone 13 / iOS 16.2 / Dopamine rootless / TrollStore 2.1。
CopyLog 太重且已停更；简贴只做一件事：记住最近复制的文字，快速找回。

## 产品原则

- 只记文字和链接（NSString），不记图片/富文本/文件。
- 点条目 = 复制到剪贴板 + 关闭面板 + 模拟 Cmd+V 自动输入当前输入框（V0.2.0 起，不注入目标 App）；长按条目 = 只复制不上屏。
- 无账号、无同步、无网络。数据只存本机。
- 无收藏/标签/备注/片段库。搜索后续再议。

## 安全红线（不可违反）

- 绝不损坏设备/TrollStore；不做图标缓存/LaunchServices 重建，不操纵 App 注册。
- Tweak 只注入 SpringBoard（Filter Bundles = com.apple.springboard），不注入其他 App。
- 不联网；代码中不得出现 NSURLSession/NSURLConnection/socket 等网络 API。
- 日志绝不记录剪贴板内容，只记时间、changeCount、字符长度、事件类型。
- 历史文件权限 600，目录 700。卸载（postrm remove/purge）删除整个数据目录；升级保留。

## V0.1 技术验证版范围

验证四件事，任一失败都可停损：
1. SpringBoard 内轮询 UIPasteboard 能否可靠记录（不漏记、不弹权限提示）。
2. 键盘上滑手势能否在不注入 App 的前提下调出面板且不误触。
3. 控制中心模块能否调出同一面板。
4. 面板点选复制后手动粘贴流程是否顺手。

### 组件

1. **Tweak dylib**（Theos tweak，rootless，ARCHS=arm64 arm64e，TARGET iphone:clang:16.5:15.0）
   - Filter: com.apple.springboard。
   - 记录器：NSTimer 每 0.7s 检查 `[UIPasteboard generalPasteboard].changeCount`；
     变化时读 `.string`，nil/空/纯空白跳过；单条上限 10000 字符（超限截断并标记）；
     与已有条目完全相同则去重置顶；最多保留 50 条，超出删最旧。
   - 持久化：`/var/mobile/Library/JianTie/history.json`（数组：text + ts），原子写；
     目录 700、文件 600。启动时加载；文件损坏则备份为 history.json.bad 后重建空表，不崩溃。
   - 自写回环：面板点选/复制日志写剪贴板后记录其 changeCount，轮询跳过自读；点选时由面板直接 recordText 去重置顶。
   - 粘贴弹窗：简贴自己读取剪贴板触发的「允许粘贴」弹窗（来源 pasted、读取窗口内、仅第一个）自动放行，其他弹窗走原流程（V0.2.0，adapted from NoPasteAlerts16 MIT）。无文字内容（图片等）先查 hasStrings 跳过，不读取。
   - 面板：UIWindow（windowScene 取主 scene，windowLevel = UIWindowLevelAlert + 10000，
     SnapLearn 已真机验证此层级），底部 sheet 高度约屏幕 55%，圆角，半透明深色背景，
     标题「简贴」+ 条数、清空按钮（需二次确认）、关闭按钮；
     UITableView 列表，cell 显示文字前 2 行 + 相对时间；点选复制+关闭+轻震动；
     左滑删除单条；空状态文案「暂无记录，复制一段文字试试」。
     点面板外区域关闭。面板打开期间暂停手势重复触发。点条目关面板后延迟约 0.45s 经 IOHID 模拟 Cmd+V 自动输入；无聚焦输入框时为空操作，手动粘贴兜底。长按条目只复制。
   - 入口 A 键盘上滑：通过 SpringBoard 系统手势通道观察单指上滑
     （优先 `_UISystemGestureManager` / `SBSystemGestureManager` 动态运行时接入，
     全部用 NSClassFromString + performSelector/IMP，找不到就记日志并放弃该入口，
     绝不因此崩溃或影响控制中心入口）。
     触发条件：起始点 y > 屏幕高 55%、上滑距离 > 80pt、横向偏移 < 50pt、时长 < 0.6s、单指。
     recognizer 不得取消/拦截触摸（cancelsTouchesInView=NO，允许同时识别），
     打字、选词、滑动输入、下滑收键盘、Home 手势都不能被破坏。
   - 入口 B 控制中心：监听 Darwin 通知 `com.jiong.jiantie.toggle`，收到则切换面板；
     若控制中心正打开，先尝试动态调用 SBControlCenterController 关闭它再显示面板，
     失败则直接显示（面板层级在控制中心之上）。
   - 诊断日志：`/var/mobile/Library/JianTie/debug.log`，上限约 256KB 轮转；
     记录启动、记录事件（长度）、面板开关来源（gesture/cc）、手势接入结果、错误。
     面板内提供「复制日志」小按钮（方便回传），复制日志不进历史（自写抑制）。
   - 所有私有 API 动态解析，任一失败降级而非崩溃；SpringBoard 崩溃是不可接受的。

2. **控制中心模块 bundle**
   - Theos bundle 子工程，安装到 `/Library/ControlCenter/Bundles/JianTieCC.bundle`
     （rootless scheme 自动加 /var/jb 前缀）。
   - 主类继承 CCUIToggleModule（ControlCenterUIKit 私有框架，头文件自声明，
     PRIVATE_FRAMEWORKS 链接）；iconGlyph 用 SF Symbol `doc.on.clipboard`；
     点击发 Darwin 通知 `com.jiong.jiantie.toggle`，不保持选中态（瞬时按钮）。
   - Info.plist: CFBundleIdentifier=com.jiong.jiantie.cc，NSPrincipalClass 指向主类，
     CFBundlePackageType=BNDL。

3. **打包**
   - control: Package com.jiong.jiantie，Name 简贴，Version 0.1.0，
     Architecture iphoneos-arm64，Section Tweaks，
     Depends: firmware (>= 16.0), ellekit, com.opa334.ccsupport。
   - layout/DEBIAN/postrm：$1 为 remove/purge 时 rm -rf /var/mobile/Library/JianTie；
     upgrade 不删。
   - 构建：Oracle E5（161.33.52.208）nix-theos，
     `export THEOS=$HOME/.nix-profile/share/theos && make package FINALPACKAGE=1`，
     产物 packages/*.deb。参考 E5 上 ~/build-test 已验证的 Makefile 写法。

### 验收（Jiong 真机）

1. Sileo 安装 deb（依赖 CCSupport 自动装），respring 后无 Safe Mode，TrollStore App 正常打开。
2. 设置→控制中心 添加「简贴」模块；点模块弹出面板。
3. 在微信/备忘录/浏览器各复制几段文字，面板里都有，顺序最新在上，重复复制去重置顶。
4. 键盘打开时从键盘区域上滑调出面板；拼音打字选词、英文滑动输入、下滑收键盘不误触。
5. 点条目自动输入当前输入框；长按只复制、手动粘贴成功；左滑删除、清空（二次确认）有效。复制文字不再弹「允许粘贴」。
6. 复制图片不记录、不崩溃；锁屏/解锁、respring 后历史还在。
7. Sileo 卸载后面板/模块消失，/var/mobile/Library/JianTie 被删除，原生复制粘贴正常。

### 明确不做（V0.1）

图片历史、搜索、设置页、黑名单、同步、横屏优化（竖屏优先，横屏不崩即可）。（自动粘贴与粘贴弹窗放行 V0.2.0 加入；V0.2.1：键盘上滑手势经 _UISystemGestureManager addGestureRecognizer:toDisplayWithIdentity: 捕获系统参数注册、仅键盘可见时触发，左滑固定/删除、清空与上限淘汰豁免固定项，紧凑单行列表时间右侧，修复首次打开无记录叠加。内容仅限文本，不对图片生效、不做图片文字识别。）
