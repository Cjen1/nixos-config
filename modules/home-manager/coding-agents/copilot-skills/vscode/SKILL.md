---
name: vscode
description: Use to generate a link for opening a workspace, file or line in vscode
---

Default to the workspace root if the target is unclear. Resolve the target to an absolute path.

Use the `Host machine` table:

- Codespace: `vscode://vscode-remote/codespaces+<Codespace><path>`
- WSL: `vscode://vscode-remote/wsl+<WSL distro><path>`
- SSH: `vscode://vscode-remote/ssh-remote+<Machine><path>`
- Local desktop: `vscode://file<path>`

If the table is missing or generic, check `CODESPACE_NAME` and `WSL_DISTRO_NAME` first. Never guess an SSH alias.
URL-encode the path, preserving `/`. Append `?windowId=_blank` for folders or `:line[:col]` for a requested location.
In chat, output only the raw URI, without Markdown.
