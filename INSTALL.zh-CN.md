# 网易邮箱连接器安装指南（零基础版）

这份文档假设你从没配置过类似工具。照着做，大约 5 分钟装好。

装好之后，你可以在 WorkBuddy 里直接说：

- 「看看网易邮箱有没有未读邮件」
- 「把主题带【教研】的未读邮件列出来」
- 「下载最新那封邮件的附件」
- 「发邮件给 a@b.com，主题 XX，正文 XX」（发之前会弹确认卡片，你点确认才会真的发出去）

支持 163、126、yeah.net 邮箱。Mac、Windows、Linux 都能装。

---

## 一、先搞懂它是什么（30 秒）

这个连接器不是把你的邮箱密码交给某个网站，而是：

1. **代码**：从 GitHub 仓库自动下载，固定版本，可随时查看源码。
2. **凭据**：你的邮箱地址和授权码存在**你自己电脑的系统安全存储**里（Mac 存钥匙串，Windows 用 DPAPI 加密，Linux 用 keyring）。配置文件里没有明文密码。
3. **收信发信**：直接从你的电脑连网易的 IMAP/SMTP 服务器，不经过任何第三方中转。

所以换电脑时要重新安装一次，但你的邮件内容不会留在别的机器上。

---

## 二、准备工作：拿到网易邮箱「授权码」（最关键的一步）

**授权码不等于邮箱登录密码。** 这是网易给第三方客户端用的专用密码，必须自己生成。如果你直接填登录密码，一定连不上。

操作步骤（以 163 网页版为例，126 / yeah.net 类似）：

1. 浏览器打开 <https://mail.163.com>，用你的邮箱登录。
2. 点顶部 **「设置」** → **「POP3/SMTP/IMAP」**。
3. 找到 **「IMAP/SMTP服务」**，点 **开启**。按提示用手机扫码验证。
4. 开启后会让你新增一个**授权码**，点 **新增授权码** 或 **获取授权码**。
5. 复制那串 16 位左右的字符，先粘贴到备忘录里暂存。**它通常只完整显示一次**，关掉窗口可能就看不到了。
6. 记下你的完整邮箱地址，例如 `你的名字@163.com`。

> 如果之前已经生成过授权码但不记得了，就在同一页面删除旧码、重新生成一个。

---

## 三、安装（二选一）

### 方式 A：自己动手，一条命令

#### 第 1 步：打开终端

- **Mac**：按 `Command + 空格`，输入 `终端` 或 `Terminal`，回车打开。
- **Windows**：按 `Win + X`，选 **Windows PowerShell**（或「终端」）。
- **Linux**：直接打开你的终端应用。

#### 第 2 步：复制命令，粘贴回车

**Mac / Linux：**
```bash
curl -fsSL https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.sh | bash
```

**Windows（PowerShell）：**
```powershell
irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex
```

粘贴后按回车。如果 Windows 提示「无法加载脚本，因为在此系统上禁止运行脚本」，说明你复制的是 `.\install.ps1` 这种本地运行方式；用上面 `irm ... | iex` 这条就不会遇到该限制。

#### 第 3 步：按提示输入

脚本会依次问你：

1. `NetEase email address` → 输入完整邮箱，如 `你的名字@163.com`，回车。
2. `App password` → 粘贴第二步拿到的**授权码**，回车。
   - **注意：输入授权码时屏幕不会显示任何字符，包括星号，这是正常的**，不是没反应。输完直接回车。
3. 之后脚本会自动：安装 uv（如果电脑没有）→ 保存凭据 → 写配置文件 → 预热缓存。

过程中看到这几行就对了：

```
==> Credentials saved to macOS Keychain
==> Registered 'netease-mail' in /Users/你的用户名/.workbuddy/mcp.json
DONE. Restart WorkBuddy, then trust the 'netease-mail' connector if prompted.
```

看到 `DONE` 就是装好了。中间如果出现 `Pre-warm skipped`（预热跳过），不用管，首次使用时会自动补上，只是第一次稍慢几秒。新版脚本还会**自动完成信任授权**，所以结尾会显示 `Pre-approved connector`，不需要你再去面板里点信任。

Windows 用户注意：脚本会自动找到 PowerShell 7 或 5.1，并用隐藏窗口方式启动连接器，**不会再有黑色命令行窗口一直挂着**。如果用的是 Windows PowerShell 5.1，Windows 脚本会自动改用无 BOM 的 UTF-8 写配置，避免配置读不出来。

#### 第 4 步：以后换授权码怎么办

重新跑一遍上面那条命令。邮箱保留原来的，授权码那一步直接回车留空，就会沿用旧码；或者输入新码覆盖。

---

### 方式 B：让 WorkBuddy 助手直接装

如果你不想碰终端，把下面这段话**整段复制**发给 WorkBuddy 助手，它会自动完成安装，并在需要你输入邮箱和授权码时提示你。

> 请帮我安装网易邮箱连接器（netease-mail），按以下步骤操作：
>
> 1. 先问我两个信息：完整的网易邮箱地址（如 xxx@163.com）、网易邮箱网页版生成的授权码（不是登录密码）。拿到之前不要开始安装。
> 2. 根据我的系统选一条命令执行：macOS / Linux 用 `curl -fsSL https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.sh | bash`；Windows PowerShell 用 `irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex`。执行时以非交互方式把邮箱和授权码喂给脚本（macOS/Linux 可以用管道输入两行），不要在对话里回显授权码，也不要把授权码写进任何文件。
> 3. 检查 `~/.workbuddy/mcp.json` 里是否出现 `netease-mail` 条目，以及 `~/.workbuddy/mcp-approvals.json` 里是否有以 `::netease-mail` 结尾的授权记录（新版脚本会自动写入，无需我手动点信任）。
> 4. 告诉我安装完成，并提醒我：彻底重启 WorkBuddy 一次 → **新开一个对话窗口**，然后试着问「看看网易邮箱未读邮件」。如果面板里 netease-mail 显示为未信任，再去左下角「+」→ 连接器管理 → 自定义连接器 → 点「信任」。
>
> 如果脚本报错，把报错贴出来并给出解决办法，不要重复盲跑。

**关于隐私的提醒**：方式 B 需要把授权码发给助手，对话记录里会有痕迹。如果你介意，用方式 A 在自己终端里输入，授权码不会出现在任何对话里。

---

## 四、在 WorkBuddy 里启用

**新版脚本已经自动写好信任授权**，你只需要两步：

1. **彻底重启 WorkBuddy 一次**：Mac 按 `Command + Q` 完全退出再打开（只关窗口不算）；Windows 从托盘图标退出再打开。
2. **新开一个对话窗口**再使用。

WorkBuddy 的工具列表是在**会话创建时**固定下来的，所以在旧对话里可能一直看不到新装的工具，新开一个对话就好了。

**只有当你发现面板里 netease-mail 显示为「未信任」时**，才需要手动补一次：左下角「+」→ 连接器管理 → 自定义连接器 / Custom MCP → 找到 `netease-mail` → 点 **信任 / Trust**。正常情况下不需要这一步。

> 老版本脚本装的用户：如果面板里找不到这个连接器，重新跑一遍最新的一键安装命令即可，新版会补写信任记录。

---

## 五、验证是否成功

在新对话里说：

> 看看网易邮箱未读邮件

正常的话，助手会列出你的邮箱地址和未读邮件清单。如果提示找不到工具，看下一节的排查。

想确认底层链路是否通，也可以在终端里直接跑（把邮箱和授权码换成你自己的）：

```bash
NETEASE_MAIL_EMAIL='你的名字@163.com' NETEASE_MAIL_AUTH_CODE='你的授权码' \
uvx --from 'git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b' \
workbuddy-netease-mail-mcp
```

这个命令会进入等待输入状态，没有报错就说明服务能启动。按 `Ctrl + C` 退出。

---

## 六、日常使用举例

装好之后不需要记任何命令，直接说人话：

| 你想做的事 | 可以这样说 |
|---|---|
| 查未读 | 「看看网易邮箱未读邮件」 |
| 按条件筛选 | 「找一下最近一周主题带【物理】的邮件」 |
| 读正文 | 「读一下那封教研活动的邮件」 |
| 下附件 | 「把最新那封邮件的附件下载下来」 |
| 发邮件 | 「发邮件给 xx@xx.com，主题是……，正文是……」 |

发邮件时会先给你一张确认卡片，列出收件人、主题和附件数量，你确认后才会真正发送。确认令牌 5 分钟内有效。

读取邮件默认会标成已读；如果你只是想扫一眼，可以补一句「别标已读」。

---

## 七、常见问题排查

**Q：Windows 上连接器面板找不到 netease-mail、新对话也用不了**
A：这是信任授权缺失导致的（旧版脚本的遗留问题）。**重新跑一遍最新的一键安装命令**，新版会自动把信任写进 `mcp-approvals.json`，面板里就会显示。跑完彻底重启 WorkBuddy 并新开对话。如果还不行，检查 `WORKBUDDY_CONFIG_DIR` 环境变量——如果设了它，配置会写到它指定的目录而不是默认的 `C:\Users\你的用户名\.workbuddy`，安装脚本已自动兼容这个变量。

**Q：Windows 上一直弹出黑色命令行窗口关不掉**
A：旧版脚本用 PowerShell 直接当启动器，窗口会一直挂着。新版已在启动命令里加了 `-WindowStyle Hidden`，重跑安装命令即可消除。如果仍出现，说明是首次拉取 GitHub 包耗时，等它完成或换个网络即可。

**Q：对话里找不到网易邮箱工具**
A：按顺序试——新开一个对话 → 彻底重启 WorkBuddy → 检查左下角连接器管理里 `netease-mail` 是否已信任 → 确认 `~/.workbuddy/mcp.json` 里有 `netease-mail` 条目 → 确认 `~/.workbuddy/mcp-approvals.json` 里有以 `::netease-mail` 结尾的记录。全都不对就重跑安装脚本。

**Q：提示授权失败 / 登录被拒**
A：九成是授权码不对。确认你用的是网页版「设置 → POP3/SMTP/IMAP」里生成的**授权码**，不是登录密码，也不是过期旧码。重新生成一个，然后重跑安装脚本。

**Q：提示 IMAP 连接失败**
A：确认网页版里 IMAP/SMTP 服务是开启状态。公司或校园网络可能屏蔽 993/465 端口，换个网络试试。

**Q：安装时预热卡住很久**
A：脚本里预热有 90 秒超时，超时会自动跳过，不影响后续使用。如果你在国内网络且挂了代理，首次拉 GitHub 包可能慢，多等一会儿。

**Q：Windows 安装报「禁止运行脚本」**
A：确认用的是 `irm https://raw.githubusercontent.com/kiki91211/workbuddy-netease-mail-mcp/main/install.ps1 | iex` 这一条，而不是直接执行本地 `.ps1` 文件。

**Q：提示找不到 uvx**
A：uv 安装失败。手动安装：Mac/Linux 跑 `curl -LsSf https://astral.sh/uv/install.sh | sh`；Windows PowerShell 跑 `irm https://astral.sh/uv/install.ps1 | iex`，然后重跑连接器安装脚本。

**Q：想卸载**
A：三步：① 在 WorkBuddy 连接器管理里取消信任并删除 `netease-mail`；② 删除启动壳目录 `~/.workbuddy/connectors/netease-mail`（Windows 是 `%USERPROFILE%\.workbuddy\connectors\netease-mail`）；③ 删除系统凭据（Mac 钥匙串里搜索 `workbuddy-netease-mail` 删除，Windows 删除 `%LOCALAPPDATA%\netease-mail-mcp\credentials.dat`）。`~/.workbuddy/mcp.json` 里的 `netease-mail` 条目也一并删掉。

---

## 八、安全和隐私说明

- 邮箱地址和授权码只存在你本机的系统安全存储里；Mac 钥匙串 / Windows DPAPI 加密文件 / Linux keyring（没有 keyring 时退回权限为 600 的本地文件）。
- 代码来自公开 GitHub 仓库，锁定在固定 commit，可随时审阅源码。
- 邮件内容不经第三方服务器，直连网易 IMAP/SMTP。
- 发信必须二次确认，5 分钟内有效。
- 卸载后本机不留凭据。

---

## 九、附录：不用脚本的手动安装

如果你不想跑一键脚本，可以手动做四件事：

1. 安装 uv：<https://docs.astral.sh/uv/getting-started/installation/>
2. 设置环境变量（仅当前终端有效）：

   ```bash
   export NETEASE_MAIL_EMAIL='你的名字@163.com'
   export NETEASE_MAIL_AUTH_CODE='你的授权码'
   ```

3. 在 `~/.workbuddy/mcp.json` 的 `mcpServers` 里加一条：

   ```json
   "netease-mail": {
     "type": "stdio",
     "command": "uvx",
     "args": [
       "--from",
       "git+https://github.com/kiki91211/workbuddy-netease-mail-mcp@1a5e0a7455d24d616af08cc6b2f0c42fd50df22b",
       "workbuddy-netease-mail-mcp"
     ],
     "env": {
       "NETEASE_MAIL_EMAIL": "你的名字@163.com",
       "NETEASE_MAIL_AUTH_CODE": "你的授权码"
     },
     "_workbuddyMcpOrigin": "custom"
   }
   ```

   **注意**：这种方式把授权码明文写进了配置文件，只适合临时测试。正式用请用一键脚本。

4. 按第四节的方法重启 WorkBuddy 并点信任。

---

## 十、附录：给维护者

- 源码：<https://github.com/kiki91211/workbuddy-netease-mail-mcp>
- 安装脚本锁定的是固定 commit（`1a5e0a7`）。更新代码后需要打 tag、取新 commit hash，并同步修改 `install.sh` 和 `install.ps1` 里的 `REPO_SPEC` 与 wrapper heredoc。
- 可选环境变量：`NETEASE_MAIL_IMAP_HOST`、`NETEASE_MAIL_SMTP_HOST`（默认按邮箱域名推断）、`NETEASE_MAIL_DOWNLOAD_DIR`（默认 `~/Downloads/netease-mail`）、`NETEASE_MAIL_NAME`（发信显示名）。

最后更新：2026-12-14
