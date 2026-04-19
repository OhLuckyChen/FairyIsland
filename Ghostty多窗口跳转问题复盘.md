# Ghostty 多窗口跳转问题复盘

## 问题现象

在同一台 Mac 上同时打开两个 `Ghostty` 窗口，并分别运行两个不同的 Claude Code 会话时，fairyisland 会话列表里点击某一条 session 卡片，无法稳定跳转到正确的 Ghostty 窗口。

复现场景很明确：

- 两个窗口都属于 `Ghostty`
- 两个窗口都在跑 `Claude Code`
- 两个会话可能用户名相同、项目名接近，甚至工作目录相同
- fairyisland UI 能看到两条 session，但点击后无法准确命中目标窗口

## 原因分析

这次问题不是单点故障，而是两个匹配假设同时失效。

### 1. Ghostty 标题匹配条件过严

原来的 Ghostty 跳转逻辑要求窗口标题同时满足两类条件：

- 标题里包含会话 id 片段
- 标题里还要包含 `claude` / `codex` 这类 source 关键字

但实际抓到的 Ghostty 窗口标题并不稳定包含 source 关键字。结果是即便标题里已经有足够区分会话的 id token，也会因为缺少 `claude` 这类关键词而整条匹配失败。

### 2. 跳转时用了内部 sessionId，而不是 Claude providerSessionId

fairyisland 内部有自己的 `sessionId`，Claude 侧还有一个真实 provider session id。  
UI 上展示的短会话号，本质上来自 Claude 的 provider session id，而不是 fairyisland 内部追踪 id。

这带来一个后果：

- 用户看到卡片上的短 id 是一套值
- Ghostty 标题里真实出现的是另一套值的截断形式
- 跳转逻辑如果优先拿内部 `sessionId` 去匹配，就会和用户看到的卡片信息对不上

在这次排查里，实际观察到的 Ghostty 标题后缀与 Claude transcript 文件名能一一对应，证明 Ghostty 侧真正可用的识别锚点就是 provider session id。

## 修复方案

这次修复分成两部分。

### 1. 调整 Ghostty 的匹配主键

修改 `Sources/FairyIsland/TerminalActivator.swift`：

- `activate(session:sessionId:)` 在 Ghostty 跳转路径下，优先使用 `session.providerSessionId`
- 只有 provider session id 不存在时，才回退到内部 `sessionId`
- Ghostty 标题匹配不再强依赖 source 关键字
- 匹配 token 扩展为多种形式：
  - 完整 session id
  - 前 18 位
  - 前 8 位
  - 去掉连字符后的前缀
  - UI 同款短 session token

这样可以兼容 Ghostty 标题截断、UI 短 id 展示和 Claude transcript 命名三种形态。

### 2. 主动给 Ghostty 写入更稳定的标题

修改 `Sources/FairyIslandBridge/main.swift`：

- bridge 在接收到会话事件后，会尝试给 Ghostty 写入 OSC 标题
- 标题中包含项目名、source、短 session token
- 这样 Ghostty 窗口本身就携带更稳定、更适合 fairyisland 匹配的标识

这一步的意义不是替代匹配逻辑，而是让窗口标题从“偶然可匹配”变成“明确为跳转服务”。

## 为什么这次能修好

这次修复的关键不是“多加几个字符串 contains”，而是把识别链路统一到了同一套标识上：

- UI 展示的短 id
- Ghostty 标题里写入的 token
- Claude transcript 对应的 provider session id

当这三者统一后，点击 session 卡片时，fairyisland 就能稳定把“用户看到的这条会话”映射回“Ghostty 里的那个窗口”。

## 验证结果

修复后已完成以下验证：

- `swift build` 编译通过
- fairyisland debug 版已重启
- 在两个 Ghostty 窗口分别运行不同 Claude Code 会话时，点击对应 session 可跳到正确窗口

## 后续建议

这次修复的是“点击跳转”链路。后续如果继续提升 Ghostty 体验，优先级最高的是两项：

1. 智能通知抑制也改成按 provider session id 精确判断，而不是只看终端应用是否前台
2. 把窗口标题写入策略抽成统一能力，后续给其他终端复用
