# 五型新机体（U1299、U1280 至 U1283），未合

可飞的歼轰‑7A，AI 驾驶的 747‑400、C909、C‑17 和 F‑16A 早期型。这是原 `dev/new-fleet-20270101` 分支的全部改动，到提交 `70dfe090`，由 Codex 新机体专项制作。

底座：`4a45776c`。用法：

```
git switch -c new-fleet 4a45776c
git apply --index wip/new-fleet/change.patch
git commit -m "五型新机体"
git rebase main
```

第二步之前先把补丁复制到仓库外，因为 4a45776c 里还没有这个目录。已核对，套用后的整棵文件树与原分支最后一个提交相同。

没做完：之后主线改过断裂、机身板厚和重心，变基后要按新的做法重算板厚，再做实拍对照和完整测试。歼轰‑7A 以外的四型只给 AI 用。验证边界和修形清单在补丁里的 `docs/new-aircraft.md`。

Windows 电脑上 `local/new-aircraft-20270101/` 的五个工作树还各有 32 到 44 处没提交的改动，不在这个补丁里，不要清理。
