# 代码理解流水线 (Code Understanding Pipeline)

一个自动化系统，通过 AI 驱动的双会话对话，为源代码仓库生成完整的文档和质量分析报告。最终产出一个结构化的 ZIP 包，内含文档、元数据和经过验证的对话轨迹。

## 工作原理

流水线自动完成以下流程：

1. **两个 AI 智能体围绕你的代码进行对话** —— 一个负责提出针对性问题，另一个通过阅读源码进行回答。
2. **将对话结果打包**为结构化文档（概述、架构、实现细节、使用指南），同时附带源码副本和项目元数据。
3. **质量控制检查**验证对话深度是否足够、文档内容是否准确。

最终产出一个包含所有内容的 ZIP 文件。

## 架构概览

```
源代码仓库（磁盘上的代码目录）
       |
       v
[阶段 0] 会话生成
  claude_dual_session.py
  两个 Claude 实例围绕代码进行问答对话
  产出: 会话 JSONL 文件 + 会话 ID
       |
       v
[阶段 1] ZIP 打包
  run_doc_gen_claude_v2.py   -- 提取会话数据，生成 4 份文档
  generate_metadata.py       -- 检测语言、项目类型、难度
  + 复制源代码到包内
  + 创建 ZIP 压缩包
  产出: code-understand-<仓库名>.zip
       |
       v
[阶段 2] 质量控制
  convert_ai_session.py      -- 将会话格式标准化为 OpenAI 格式
  code_understand_qc.py      -- 6 步轨迹验证
  session_ai_qc.py           -- AI 驱动的会话质量审查
  产出: quality_report.md, qc_summary.json 等
```

## 环境要求

运行流水线之前，请确保具备以下条件：

### 1. Python 3.8 或更高版本

```bash
python3 --version
# 输出应为 3.8 或以上，例如：Python 3.10.12
```

### 2. Claude Code CLI（命令行工具）

阶段 0（会话生成）需要调用 Claude Code CLI。必须已安装并完成登录认证。

```bash
claude --version
# 应输出版本号，例如：1.0.16
# 如果提示 command not found，说明尚未安装
```

### 3. 系统工具：zip、rsync

大多数 Linux/macOS 系统已预装。验证方法：

```bash
which zip rsync
# 两个命令都应返回路径，例如：
# /usr/bin/zip
# /usr/bin/rsync
```

如果缺失，安装方式：
```bash
# Ubuntu/Debian
sudo apt install zip rsync

# macOS (Homebrew)
brew install rsync    # zip 在 macOS 上已预装
```

### 4. API 访问

流水线会调用 OpenAI 兼容的 LLM API。需要设置 API Key 环境变量：

```bash
export OPENAI_API_KEY="你的API密钥"
```

API 端点和模型在 Python 脚本中配置（详见下方 [配置说明](#配置说明)）。

## 安装步骤

```bash
# 第 1 步：将 tools/ 目录放到 ~/Documents/tools/ 下
# （如果是 git 仓库，clone 到该位置即可）

# 第 2 步：安装 Python 依赖
cd ~/Documents/tools/code_understand_script1.1.5
pip install -r requirements.txt
```

`requirements.txt` 包含以下依赖：Flask、Werkzeug、chardet、openai、requests、esdk-obs-python。

## 目录结构要求（重要，必读）

流水线对磁盘目录布局有**严格要求**。首次运行前，必须手动创建以下目录结构：

```
~/Documents/
├── github/                 # ← 在这里放置源代码仓库（每个仓库一个文件夹）
│   ├── my-project/         #    例如：把你的仓库 clone 到这个文件夹
│   └── another-repo/
├── result/                 # ← 流水线的输出目录（会自动创建）
│   ├── code-understand-my-project/
│   └── code-understand-my-project.zip
└── tools/                  # ← 本仓库（流水线代码在这里）
    ├── pipeline.sh
    ├── claude_dual_session.py
    └── code_understand_script1.1.5/
```

### 准备步骤示例

假设你要处理一个名为 `my-project` 的仓库：

```bash
# 1. 创建 github 目录（如果不存在）
mkdir -p ~/Documents/github

# 2. 将仓库 clone 到 github 目录下
cd ~/Documents/github
git clone https://github.com/user/my-project.git
# 此时仓库位于 ~/Documents/github/my-project/

# 3. 验证仓库已就位
ls ~/Documents/github/my-project/
# 应该看到仓库文件，例如：README.md  src/  package.json 等
```

> **注意**：`pipeline.sh` 接收的第一个参数（`<repo_name>`）必须和 `~/Documents/github/` 下的**文件夹名**完全一致（区分大小写）。它不是 URL，不是路径，只是文件夹名。

## 使用方法

### 运行完整流水线（全部 3 个阶段）

```bash
cd ~/Documents/tools
bash pipeline.sh my-project --github https://github.com/user/my-project
```

依次执行：会话生成 → ZIP 打包 → 质量控制检查。

**各参数含义：**
- `my-project` —— `~/Documents/github/` 下的文件夹名。**不是** URL，**不是**完整路径，只是文件夹名。
- `--github https://github.com/user/my-project` ——（可选）GitHub 仓库地址，用于获取 star 数量并填充元数据。如果不提供，流水线会在运行时交互式提示你输入。

### 仅运行会话生成（阶段 0）

```bash
bash pipeline.sh my-project --generate-only --max-rounds 30
```

只运行阶段 0（双智能体问答对话），然后停止。适用于你想先检查会话质量再继续的情况。

- `--max-rounds 30` —— 将问答轮数上限设为 30（默认值为 50）。

### 跳过会话生成，使用已有会话 ID 运行 ZIP + QC

```bash
bash pipeline.sh my-project --skip-session --session-id 01234567-abcd-abcd-abcd-0123456789ab
```

跳过阶段 0，直接运行 ZIP 打包 + 质量控制。此时**必须**通过 `--session-id` 提供一个已有的会话 ID。

- `--session-id <id>` —— Claude 会话的 UUID。可以在之前 `--generate-only` 运行的终端输出中找到，格式类似 `01234567-abcd-abcd-abcd-0123456789ab`。

### 仅运行质量检查（阶段 2）

```bash
bash pipeline.sh my-project --qc-only --session-id 01234567-abcd-abcd-abcd-0123456789ab
```

跳过阶段 0 和阶段 1，仅对 `~/Documents/result/code-understand-my-project/` 中已有的数据运行质量检查。

### 所有参数一览

| 参数 | 是否必填 | 说明 |
|---|---|---|
| `<repo_name>`（第一个参数） | **必填** | `~/Documents/github/` 下的文件夹名。例如：`my-project` |
| `--generate-only` | 否 | 仅运行阶段 0（会话生成），然后停止 |
| `--skip-session` | 否 | 跳过阶段 0。必须同时使用 `--session-id` |
| `--qc-only` | 否 | 跳过阶段 0 和阶段 1，仅运行质量检查 |
| `--session-id <id>` | 搭配 `--skip-session` 或 `--qc-only` 时必填 | 之前运行产生的 Claude 会话 UUID |
| `--github <url>` | 否 | 完整的 GitHub URL（例如 `https://github.com/user/repo`），用于元数据 |
| `--max-rounds <n>` | 否 | 会话生成的最大问答轮数。默认值：`50` |

### 交互式提示

如果你没有提供 `--session-id` 或 `--github`，流水线会暂停并提示你手动输入：

- **Session ID 提示**：输入 Claude 会话 UUID，然后回车。
- **GitHub URL 提示**：输入 GitHub 地址，或直接按回车跳过（不影响后续流程，但 metadata 中会缺少 GitHub 信息）。

## 产出文件说明

完整运行成功后，你会在 `~/Documents/result/` 下找到以下文件：

### ZIP 包内部结构（`~/Documents/result/code-understand-<repo_name>.zip`）

```
code-understand-my-project/
├── sessions/
│   └── session1/
│       └── session.jsonl          # AI 对话记录（JSONL 格式，每行一条消息）
├── code/
│   └── my-project/                # 源代码的完整副本
├── doc/
│   ├── overview.md                # 项目总体概述
│   ├── architecture.md            # 系统架构与设计
│   ├── implementation.md          # 实现细节与关键逻辑
│   └── usage_guide.md             # 使用说明与示例
├── metadata.json                  # 项目元数据（语言、类型、star 数等）
└── questions.json                 # 从对话中提取的问题列表
```

### QC 报告（与 ZIP 同级目录，**不在** ZIP 内部）

| 文件 | 说明 |
|---|---|
| `quality_report.md` | LLM 生成的轨迹质量分析，包含评分（例如 8/10） |
| `trajectory_questions.md` | 从对话中提取的双语问答对 |
| `session_quality_report.md` | AI 驱动的会话质量审查报告 |
| `qc_summary.json` | 机器可读的 QC 结果（每项检查的 PASS/FAIL 状态） |

### 退出码

| 退出码 | 含义 |
|---|---|
| `0` | 流水线完成且 QC 通过 |
| `1` | 流水线完成但 QC 未通过，或运行中出现错误 |

## Web 界面

项目还提供了一个基于 Flask 的 Web 界面，可以在浏览器中交互操作：

```bash
cd ~/Documents/tools/code_understand_script1.1.5
python3 main.py
# 服务启动后，在浏览器打开 http://localhost:1567
```

| 地址 | 功能 |
|---|---|
| `http://localhost:1567/` | 主页：输入项目路径，触发数据处理 |
| `http://localhost:1567/process` | 处理进度：实时查看流水线执行状态 |
| `http://localhost:1567/validate` | ZIP 验证：上传 ZIP 文件，检查是否符合规范 |
| `http://localhost:1567/viewer` | 轨迹查看器：浏览 trajectory.json 对话内容，添加标注 |

## 配置说明

### 路径配置

所有路径定义在 `pipeline.sh` 的顶部（第 25-27 行）。如果你的目录布局不同，需要修改这三个变量：

```bash
# 输出目录（ZIP 包和中间文件写入此处）：
PROJECT_ROOT="$HOME/Documents/result"

# 源代码仓库所在目录（每个仓库一个子文件夹）：
GITHUB_DIR="$HOME/Documents/github"

# Python 脚本所在目录：
TOOLS_DIR="$HOME/Documents/tools/code_understand_script1.1.5"
```

> **注意**：路径中使用 `$HOME` 而不是 `~`。在 bash 脚本的双引号内，`~` 不会被展开为用户主目录，必须使用 `$HOME`。

### API 配置

LLM API 端点和模型名在各 Python 脚本内部配置。默认值如下：

| 脚本 | 配置项 | 默认值 |
|---|---|---|
| `run_doc_gen_claude_v2.py` | API 基础 URL | `https://ai.mindflow.com.cn/v1` |
| `run_doc_gen_claude_v2.py` | 模型 | `claude-opus-4-6` |
| `run_doc_gen_claude_v2.py` | 超时时间 | 每次 API 调用 600 秒 |
| `generate_metadata.py` | 模型 | `gpt-5.4` |

修改方法：打开对应 Python 文件，找到文件顶部附近的变量定义，直接修改即可。

API Key 通过 `OPENAI_API_KEY` 环境变量读取（标准 OpenAI SDK 行为）：

```bash
# 临时设置（仅当前终端有效）
export OPENAI_API_KEY="你的API密钥"

# 永久设置（写入 shell 配置文件）
echo 'export OPENAI_API_KEY="你的API密钥"' >> ~/.bashrc
source ~/.bashrc
```

## 核心组件详解

### 1. 会话生成（`claude_dual_session.py`）

协调两个并发的 Claude Code CLI 会话，模拟开发者之间的技术对话：

- **Session Q（提问者）**：扮演一位正在 review 代码的开发者，针对潜在 bug、设计决策和实现细节提出深度问题。
- **Session A（回答者）**：扮演团队成员，阅读实际源码并给出详细回答。

对话被限制在代码库的 2-3 个不同区域进行深入探讨，而不是浅层地扫过所有模块。这样能产出更高质量、更聚焦的文档。

### 2. 文档生成（`run_doc_gen_claude_v2.py`）

从 Claude 会话中提取数据，生成 4 份 Markdown 文档：

| 文件 | 内容 |
|---|---|
| `overview.md` | 项目总体概述：做什么、核心功能、技术栈 |
| `architecture.md` | 系统架构：模块关系、设计模式、数据流 |
| `implementation.md` | 实现细节：核心算法、数据结构、关键逻辑 |
| `usage_guide.md` | 使用指南：如何安装、配置和使用该项目 |

对于大型会话，脚本会将数据分割成 45KB 的块，逐块交给 LLM 处理，最后合并结果。

### 3. 元数据生成（`generate_metadata.py`）

分析源代码目录，产出结构化的 `metadata.json`：

```json
{
  "basic_info": {
    "name": "my-project",
    "cwd": "/home/user/Documents/github/my-project",
    "github": { "url": "https://github.com/user/my-project", "star": 1234 }
  },
  "category_info": {
    "main_language": "python",
    "main_type": "application",
    "difficulty": "medium"
  },
  "extra_info": {
    "input_token": 150000,
    "output_token": 80000
  }
}
```

各字段含义：

| 字段 | 说明 | 可能的值 |
|---|---|---|
| `main_language` | 项目主要编程语言 | `python`, `javascript`, `typescript`, `go`, `java`, `c++`, `rust` 等 |
| `main_type` | 项目类型 | `application`, `framework`, `library`, `tool`, `ai`, `game`, `media`, `security`, `middleware`, `sdk` |
| `difficulty` | 项目难度 | `easy`, `medium`, `difficult` |
| `star` | GitHub star 数量 | 整数（如果提供了 GitHub URL，会自动从 API 获取） |
| `input_token` / `output_token` | 对话消耗的 token 数 | 整数 |

### 4. 会话格式转换器（`convert_ai_session.py`）

将多种 AI 平台的会话数据转换为标准化的 OpenAI 兼容 `trajectory.json` 格式。支持的输入格式：

| 格式 | 来源 |
|---|---|
| Claude JSONL | Claude Desktop、Claude Code CLI |
| Codex JSONL | Codex CLI |
| Gemini JSON | Google Gemini |
| Kilocode JSON | Kilocode IDE 插件 |
| OpenCode JSON | OpenCode 编辑器 |

转换器会自动检测输入格式，无需手动指定。

### 5. 轨迹质量控制（`QcScript/code_understand_qc.py`）

6 步自动化验证流程：

| 步骤 | 检查项 | 验证内容 |
|---|---|---|
| 1 | 轨迹质量 | LLM 对对话质量评分（1-10 分），必须达到阈值 |
| 2 | 问题提取 | 从轨迹中提取双语问答对 |
| 3 | 问题范围 | 验证提出的问题确实与项目代码相关 |
| 4 | 元数据完整性 | 检查仓库名称和 GitHub URL 是否存在且有效 |
| 5 | 文档检查 | 验证 `doc/` 目录包含恰好 4 个 Markdown 文件 |
| 6 | 代码目录检查 | 确认 `code/<repo_name>` 存在且非空 |

### 6. 会话 AI 质量审查（`session_ai_qc.py`）

独立的 AI 驱动质量审查，评估维度：

- **深度**：对话是否对每个话题进行了足够深入的探讨？
- **覆盖度**：是否探索了代码库中足够多的区域？
- **准确性**：回答是否基于实际代码且事实正确？

最终结论：

| 结论 | 含义 |
|---|---|
| `PASS` | 通过，会话质量合格 |
| `REJECT` | 打回，会话质量不达标 |
| `NEEDS_OPT` | 待优化，基本合格但有改进空间 |

## ZIP 验证规则

`validate_zip_to_report.py` 是一个独立的验证工具，可以单独使用：

```bash
python3 code_understand_script1.1.5/validate_zip_to_report.py path/to/code-understand-my-project.zip
```

执行的规则检查：

| 规则 | 要求 |
|---|---|
| 文件名 | 必须匹配模式 `code-understand-*.zip` |
| 目录结构 | 必须包含 `code/` 和 `doc/` 目录 |
| 必需文件 | 必须包含 `trajectory.json` 和 `metadata.json` |
| 对话长度 | 用户消息轮数必须 > 35 |
| 内容规范 | trajectory.json 中不得包含中文文本 |
| 打包规范 | 不得包含 `__MACOSX` 目录 |

## 项目文件结构

```
tools/
├── pipeline.sh                            # 主流水线脚本（从这里开始）
├── claude_dual_session.py                 # 双会话问答控制器
├── README.md                              # 英文文档
├── README_CN.md                           # 中文文档（本文件）
│
└── code_understand_script1.1.5/           # 核心应用（v1.1.5）
    ├── main.py                            # Flask Web 界面（端口 1567）
    ├── requirements.txt                   # Python 依赖列表
    │
    │  --- 核心流水线脚本 ---
    ├── run_doc_gen_claude_v2.py            # 会话数据提取与文档生成
    ├── generate_metadata.py                # 项目元数据生成器
    ├── classify_project_type.py            # 自动化项目类型分类器
    ├── convert_ai_session.py               # 通用会话格式转换器
    ├── session_ai_qc.py                    # AI 驱动的会话质量检查器
    ├── validate_zip_to_report.py           # 独立 ZIP 验证工具
    │
    │  --- 质量控制子系统 ---
    ├── QcScript/
    │   ├── code_understand_qc.py           # 6 步 QC 编排器
    │   ├── extract_single.sh               # 问题提取辅助脚本
    │   ├── check_trajectory_questions_in_project.py  # 问题范围验证
    │   ├── prompt_verfy_v2.2.txt           # 质量评分用的 LLM 提示词
    │   └── prompt_verfy_3.txt              # 低分重试用的 LLM 提示词
    │
    │  --- Web 界面 ---
    ├── templates/
    │   ├── index.html                      # 主处理表单
    │   ├── validate.html                   # ZIP 验证界面
    │   ├── viewer.html                     # 轨迹查看器与标注
    │   └── process.html                    # 处理进度页面
    ├── static/                             # CSS 和 JS 静态资源
    │
    │  --- 辅助工具脚本 ---
    ├── check_json.py                       # JSON 格式与编码验证器
    ├── extract_questions_translate.py       # 问题提取与翻译
    ├── generate_questions_json.py           # questions.json 生成器
    ├── process_zip_metadata.py             # ZIP 元数据处理器
    ├── claude_subagents_cleaning_combine.py # 多智能体会话清理与合并
    │
    ├── qilist/                             # 质检 API 接口
    └── packaged/                           # 预打包分发工具
```

## 常见问题排查

### 报错："Tools directory not found"

**原因**：流水线找不到 `code_understand_script1.1.5/` 目录。

**解决方法**：
1. 确认目录存在：`ls ~/Documents/tools/code_understand_script1.1.5/`
2. 如果你移动了 tools 目录，修改 `pipeline.sh` 中的 `TOOLS_DIR` 变量。

### 报错："Project directory does not exist"

**原因**：在 `~/Documents/github/` 下找不到你指定的仓库文件夹。

**解决方法**：
1. 确认仓库已 clone：`ls ~/Documents/github/<你传入的仓库名>/`
2. 仓库名**区分大小写**：`My-Project` 和 `my-project` 是不同的。
3. 传入的参数只能是文件夹名（如 `my-project`），不能是完整路径或 URL。

### 会话生成卡住或超时

**原因**：阶段 0 调用 Claude Code CLI，需要已认证的登录状态。

**解决方法**：
1. 先在终端运行 `claude` 确认它能正常工作。
2. 如果没有登录，运行 `claude login` 完成认证。
3. 检查网络连接是否正常。

### API 报错（401、403、超时）

**原因**：API Key 未设置或 API 端点不可达。

**解决方法**：
1. 确认环境变量已设置：`echo $OPENAI_API_KEY`（应输出你的 Key）
2. 检查 API 端点是否可访问：`curl -I https://ai.mindflow.com.cn/v1/models`
3. 如果使用的是其他 API 端点，修改对应 Python 脚本中的 `base_url`。

### QC 结论为 FAIL

**原因**：质量检查未通过。

**解决方法**：
1. 查看 `quality_report.md` 了解轨迹质量评分和扣分原因。
2. 查看 `session_quality_report.md` 了解会话质量审查详情。
3. 常见原因及对策：
   - 对话太浅 → 增大 `--max-rounds`（例如 `--max-rounds 80`）
   - 问题与代码无关 → 检查会话内容是否跑题
   - `doc/` 目录缺少文件 → 检查文档生成阶段是否报错

## 许可证

MIT