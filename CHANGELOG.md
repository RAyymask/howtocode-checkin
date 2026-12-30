# Changelog

## 2026-12-30

- 从 `~/.howtocode/` 迁移为独立仓库 `~/Projects/howtocode-checkin`：脚本、日志、状态集中到项目目录。
- 脚本改为按自身位置定位 `state/`、`logs/`，不再写死用户目录；自动探测最新的 nvm Node 路径。
- 新增：签到失败且报错属于 CLI 版本过旧时，自动执行 `npm install -g howtocode@latest` 并补签一次（只更新一次，不循环）。
- 修复：CLI 从 1.3.0 升级到 1.3.3 后签到恢复（`claimed +$5.00 for today`）。
- LaunchAgent 的脚本路径与标准输出/错误日志指向新位置。
- 补充 README、LICENSE、LaunchAgent 模板。
