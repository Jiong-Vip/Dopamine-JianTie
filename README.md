# 简贴 JianTie V0.2.0

简贴只在 SpringBoard 中轮询系统剪贴板，保存最近 50 条文字或链接。控制中心模块打开面板：点条目自动输入到当前输入框（模拟 Cmd+V），长按条目只复制不上屏；左滑删除，清空需二次确认。简贴自己读取剪贴板触发的「允许粘贴」弹窗会被自动放行（只放行自己那一次，其他 App 的弹窗不受影响），复制图片等无文字内容不读取、不记录。图片、富文本、文件和网络同步不在范围内。键盘区域上滑手势尚未接通，计划 V0.2.1 单独攻。

## 安装

GitHub Actions（macos-15）构建 `dist/*.deb`，或在具备 Theos rootless 环境中运行 `make package FINALPACKAGE=1`。把 deb 安装到 Dopamine/Sileo，依赖由 `control` 声明，安装后 respring。覆盖安装保留历史记录。

## 验证清单

- 设置 → 控制中心添加「简贴」，点击模块能显示面板。
- 在微信、备忘录或浏览器复制文字，不再弹「允许粘贴」，新记录置顶，重复记录去重。
- 在输入框聚焦时开面板点一条记录，文字自动填入；长按记录只复制、手动粘贴成功。
- 左滑删除和清空二次确认有效。
- 复制图片不记录、不弹窗、不崩溃；锁屏解锁和 respring 后历史仍在。
- 检查 `/var/mobile/Library/JianTie/history.json` 权限为 600，目录权限为 700。

## 卸载

通过 Sileo 卸载。`postrm` 在 `remove` 或 `purge` 删除 `/var/mobile/Library/JianTie`，升级操作保留该目录。
