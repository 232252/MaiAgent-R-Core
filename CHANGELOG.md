# Changelog

## 1.0.1 (2026-06-21)
- 📝 文档: 添加 CHANGELOG.md
- 📋 优化: 整理 .gitignore,排除 model 文件 (*.onnx, *.pt, *.h5)
- 🔍 检查: 审查 R 代码,未发现严重 bug
  - adb_command 使用 system2 向量化参数,无 shell 注入风险
  - 全局 `.agent_instance` 在 single-user 场景下可接受,生产环境建议加锁

## 1.0.0 (2026-04-10)
- 初始版本
