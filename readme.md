# Code Understanding Pipeline

An automated system that generates comprehensive documentation and quality analysis for source code repositories through AI-driven dual-session conversations. The pipeline produces structured understanding packages (ZIP artifacts) containing documentation, metadata, and validated conversation trajectories.

## How It Works

The pipeline automates the following workflow:

1. **Two AI agents have a conversation about your code** -- one asks targeted questions, the other answers by reading the source code.
2. **The conversation is packaged** into structured documentation (overview, architecture, implementation, usage guide), along with a copy of the source code and project metadata.
3. **Quality control checks** validate that the conversation was deep enough and the documentation is accurate.

The final output is a single ZIP file containing everything.

## Architecture Overview

```
Source Repository (your code on disk)
       |
       v
[Stage 0] Session Generation
  claude_dual_session.py
  Two Claude instances have a Q&A conversation about the code.
  Output: session JSONL files + session ID
       |
       v
[Stage 1] ZIP Generation
  run_doc_gen_claude_v2.py   -- Extract session data, generate 4 doc files
  generate_metadata.py       -- Detect language, project type, difficulty
  + copy source code into package
  + create ZIP archive
  Output: code-understand-<repo_name>.zip
       |
       v
[Stage 2] Quality Control
  convert_ai_session.py      -- Normalize session format to OpenAI standard
  code_understand_qc.py      -- 6-step trajectory validation
  session_ai_qc.py           -- AI-powered session quality review
  Output: quality_report.md, qc_summary.json, etc.
```

## Prerequisites

Before running the pipeline, make sure you have:

1. **Python 3.8 or later**
   ```bash
   python3 --version   # should print 3.8+
   ```

2. **Claude Code CLI** installed and authenticated (used for session generation in Stage 0)
   ```bash
   claude --version     # verify it is installed
   ```

3. **System tools**: `zip`, `rsync` (pre-installed on most Linux/macOS systems)
   ```bash
   which zip rsync      # both should return a path
   ```

4. **API access**: The pipeline calls an OpenAI-compatible LLM API. The endpoint and API key are configured inside the Python scripts (see [Configuration](#configuration) below).

## Installation

```bash
# 1. Clone or copy this tools/ directory to ~/Documents/tools/

# 2. Install Python dependencies
cd ~/Documents/tools/code_understand_script1.1.5
pip install -r requirements.txt
```

The `requirements.txt` installs: Flask, Werkzeug, chardet, openai, requests, esdk-obs-python.

## Directory Layout (Important)

The pipeline expects a specific directory layout on disk. **You must create these directories before running**:

```
~/Documents/
├── github/                 # <-- Put source repos here (one folder per repo)
│   ├── my-project/         #     e.g. clone your repo into this folder
│   └── another-repo/
├── result/                 # <-- Pipeline writes output here (auto-created)
│   ├── code-understand-my-project/
│   └── code-understand-my-project.zip
└── tools/                  # <-- This repository (pipeline code lives here)
    ├── pipeline.sh
    ├── claude_dual_session.py
    └── code_understand_script1.1.5/
```

For example, to process a repo called `my-project`:

```bash
# Make sure the repo exists at this exact path:
ls ~/Documents/github/my-project/
# Should show the repo's files (README.md, src/, etc.)
```

## Usage

### Run the Full Pipeline (All 3 Stages)

```bash
cd ~/Documents/tools
bash pipeline.sh my-project --github https://github.com/user/my-project
```

This runs: Session Generation -> ZIP Generation -> QC Checks.

**What each argument means:**
- `my-project` -- The folder name under `~/Documents/github/`. This is NOT a URL, it is the directory name.
- `--github https://github.com/user/my-project` -- (Optional) The GitHub URL, used to fetch star count and populate metadata. If omitted, the pipeline will prompt you interactively.

### Run Session Generation Only

```bash
bash pipeline.sh my-project --generate-only --max-rounds 30
```

Runs only Stage 0 (the dual-agent Q&A conversation), then stops. Useful when you want to inspect the session before proceeding.

- `--max-rounds 30` -- Limit the conversation to 30 question-answer rounds (default: 50).

### Skip Session, Run ZIP + QC with an Existing Session

```bash
bash pipeline.sh my-project --skip-session --session-id 01234567-abcd-abcd-abcd-0123456789ab
```

Skips Stage 0 and jumps straight to ZIP generation + QC. You must provide a session ID from a previous run.

- `--session-id <id>` -- The Claude session UUID. You can find this in the terminal output of a previous `--generate-only` run, or from the Claude Code CLI.

### Run QC Only on Already-Generated Data

```bash
bash pipeline.sh my-project --qc-only --session-id 01234567-abcd-abcd-abcd-0123456789ab
```

Skips both Stage 0 and Stage 1. Only runs quality checks on data that already exists in `~/Documents/result/code-understand-my-project/`.

### All Options Reference

| Option | Required? | Description |
|---|---|---|
| `<repo_name>` (first argument) | **Yes** | Folder name under `~/Documents/github/`. Example: `my-project` |
| `--generate-only` | No | Run Stage 0 only, then stop |
| `--skip-session` | No | Skip Stage 0. Must be used with `--session-id` |
| `--qc-only` | No | Skip Stage 0 and Stage 1. Run QC only on existing data |
| `--session-id <id>` | Only with `--skip-session` or `--qc-only` | Claude session UUID from a previous run |
| `--github <url>` | No | Full GitHub URL (e.g. `https://github.com/user/repo`). Used for metadata |
| `--max-rounds <n>` | No | Max Q&A rounds for session generation. Default: `50` |

### Interactive Prompts

If you omit `--session-id` or `--github`, the pipeline will pause and prompt you to enter them interactively. You can press Enter to skip the GitHub URL prompt.

## Output Artifacts

After a successful full run, you will find these files:

### Inside the ZIP (`~/Documents/result/code-understand-<repo_name>.zip`)

```
code-understand-my-project/
├── sessions/
│   └── session1/
│       └── session.jsonl          # The AI conversation in JSONL format
├── code/
│   └── my-project/                # Full copy of the source repository
├── doc/
│   ├── overview.md                # High-level project summary
│   ├── architecture.md            # System architecture and design
│   ├── implementation.md          # Implementation details and key logic
│   └── usage_guide.md             # Usage instructions and examples
├── metadata.json                  # Project metadata (language, type, stars, etc.)
└── questions.json                 # Extracted questions from the conversation
```

### QC Reports (alongside the ZIP, not inside it)

| File | Description |
|---|---|
| `quality_report.md` | LLM-generated trajectory quality analysis with score (e.g. 8/10) |
| `trajectory_questions.md` | Extracted bilingual Q&A pairs from the conversation |
| `session_quality_report.md` | AI-powered session quality review with verdict |
| `qc_summary.json` | Machine-readable QC results (PASS/FAIL per check) |

### Exit Codes

- `0` -- Pipeline completed and QC passed
- `1` -- Pipeline completed but QC failed, or an error occurred

## Web Interface

The project also includes a Flask web UI for interactive use:

```bash
cd ~/Documents/tools/code_understand_script1.1.5
python3 main.py
# Server starts at http://localhost:1567
```

| Route | What It Does |
|---|---|
| `http://localhost:1567/` | Input form: enter project paths and trigger processing |
| `http://localhost:1567/process` | Live progress view during processing |
| `http://localhost:1567/validate` | Upload and validate a ZIP file against compliance rules |
| `http://localhost:1567/viewer` | Browse trajectory.json conversations, add annotations |

## Configuration

### Path Configuration

All paths are defined at the top of `pipeline.sh` (lines 25-27). Edit these if your directory layout differs:

```bash
# Where output ZIPs and working directories are written:
PROJECT_ROOT="$HOME/Documents/result"

# Where source repositories are located (one subfolder per repo):
GITHUB_DIR="$HOME/Documents/github"

# Where the Python scripts live:
TOOLS_DIR="$HOME/Documents/tools/code_understand_script1.1.5"
```

### API Configuration

The LLM API endpoint and model are configured inside individual Python scripts. Key defaults:

| Script | Setting | Default Value |
|---|---|---|
| `run_doc_gen_claude_v2.py` | API base URL | `https://ai.mindflow.com.cn/v1` |
| `run_doc_gen_claude_v2.py` | Model | `claude-opus-4-6` |
| `run_doc_gen_claude_v2.py` | Timeout | 600 seconds per API call |
| `generate_metadata.py` | Model | `gpt-5.4` |

To change these, edit the corresponding variables at the top of each Python file. The API key is read from the `OPENAI_API_KEY` environment variable (standard OpenAI SDK behavior):

```bash
export OPENAI_API_KEY="your-api-key-here"
```

## Core Components

### 1. Session Generation (`claude_dual_session.py`)

Orchestrates two concurrent Claude Code CLI sessions simulating a developer conversation:

- **Session Q (Questioner)**: Acts as a developer reviewing the codebase. Asks targeted questions about potential bugs, design decisions, and implementation details.
- **Session A (Answerer)**: Acts as a teammate. Reads the actual source code and provides in-depth answers.

The conversation is constrained to explore 2-3 distinct areas of the codebase in depth rather than doing a shallow sweep across all modules. This produces higher quality, more focused documentation.

### 2. Documentation Generation (`run_doc_gen_claude_v2.py`)

Extracts session data from Claude and generates four Markdown documentation files:

| File | Content |
|---|---|
| `overview.md` | High-level project summary: what the project does, key features |
| `architecture.md` | System architecture, module relationships, design patterns |
| `implementation.md` | Implementation details: algorithms, data structures, key logic |
| `usage_guide.md` | How to install, configure, and use the project |

For large sessions, the script splits data into 45KB chunks and processes each chunk with the LLM, then merges the results.

### 3. Metadata Generation (`generate_metadata.py`)

Analyzes the source code and produces a structured `metadata.json`:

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

- **Language detection**: Scans file extensions and build files to determine the primary language.
- **Project type**: One of `application`, `framework`, `library`, `tool`, `ai`, `game`, `media`, `security`, `middleware`, `sdk`.
- **Difficulty**: `easy`, `medium`, or `difficult` based on code size and complexity.
- **GitHub stars**: Fetched from the GitHub API if a URL is provided.

### 4. Session Format Converter (`convert_ai_session.py`)

Converts AI session data from multiple platforms into a standardized OpenAI-compatible `trajectory.json`. Supported input formats:

| Format | Source |
|---|---|
| Claude JSONL | Claude Desktop, Claude Code CLI |
| Codex JSONL | Codex CLI |
| Gemini JSON | Google Gemini |
| Kilocode JSON | Kilocode IDE plugin |
| OpenCode JSON | OpenCode editor |

The converter auto-detects the input format. No manual format specification is needed.

### 5. Trajectory QC (`QcScript/code_understand_qc.py`)

Six-step automated validation:

| Step | Check | What It Validates |
|---|---|---|
| 1 | Trajectory Quality | LLM scores the conversation quality (1-10). Must pass threshold. |
| 2 | Question Extraction | Extracts bilingual Q&A pairs from the trajectory |
| 3 | Question Scope | Verifies that questions actually relate to the project code |
| 4 | Metadata Integrity | Checks that repo name and GitHub URL are present and valid |
| 5 | Documentation Check | Verifies `doc/` contains exactly 4 Markdown files |
| 6 | Code Directory Check | Confirms `code/<repo_name>` exists and is non-empty |

### 6. Session AI QC (`session_ai_qc.py`)

An independent AI review of the raw session conversation. Evaluates:

- **Depth**: Did the conversation go deep enough into each topic?
- **Coverage**: Were enough areas of the codebase explored?
- **Accuracy**: Are the answers factually correct based on the actual code?

Produces a verdict: `PASS`, `REJECT`, or `NEEDS_OPT` (needs optimization).

## ZIP Validation Rules

The `validate_zip_to_report.py` standalone tool validates a ZIP against all compliance rules:

```bash
python3 code_understand_script1.1.5/validate_zip_to_report.py path/to/code-understand-my-project.zip
```

Rules enforced:

| Rule | Requirement |
|---|---|
| Filename | Must match pattern `code-understand-*.zip` |
| Directories | Must contain `code/` and `doc/` |
| Files | Must contain `trajectory.json` and `metadata.json` |
| Conversation length | Must have > 35 user message rounds |
| Content | No Chinese text in trajectory.json content |
| Clean packaging | No `__MACOSX` artifacts |

## Project File Structure

```
tools/
├── pipeline.sh                            # Master pipeline script (start here)
├── claude_dual_session.py                 # Dual-session Q&A controller
├── README.md                              # This file
│
└── code_understand_script1.1.5/           # Core application (v1.1.5)
    ├── main.py                            # Flask web UI (port 1567)
    ├── requirements.txt                   # Python dependencies
    │
    │  --- Core pipeline scripts ---
    ├── run_doc_gen_claude_v2.py            # Session data extraction & doc generation
    ├── generate_metadata.py                # Project metadata generator
    ├── classify_project_type.py            # Automated project type classifier
    ├── convert_ai_session.py               # Universal session format converter
    ├── session_ai_qc.py                    # AI-powered session quality checker
    ├── validate_zip_to_report.py           # Standalone ZIP validation tool
    │
    │  --- Quality control subsystem ---
    ├── QcScript/
    │   ├── code_understand_qc.py           # 6-step QC orchestrator
    │   ├── extract_single.sh               # Question extraction helper
    │   ├── check_trajectory_questions_in_project.py  # Scope validation
    │   ├── prompt_verfy_v2.2.txt           # LLM prompt for quality scoring
    │   └── prompt_verfy_3.txt              # Retry prompt for low scores
    │
    │  --- Web interface ---
    ├── templates/
    │   ├── index.html                      # Main processing form
    │   ├── validate.html                   # ZIP validation UI
    │   ├── viewer.html                     # Trajectory viewer & annotation
    │   └── process.html                    # Processing progress page
    ├── static/                             # CSS & JS assets
    │
    │  --- Utility scripts ---
    ├── check_json.py                       # JSON format & encoding validator
    ├── extract_questions_translate.py       # Question extraction & translation
    ├── generate_questions_json.py           # questions.json generator
    ├── process_zip_metadata.py             # ZIP metadata processor
    ├── claude_subagents_cleaning_combine.py # Multi-agent session cleaner
    │
    ├── qilist/                             # Inspection API endpoints
    └── packaged/                           # Pre-packaged distribution utilities
```

## Troubleshooting

### "Tools directory not found" error

Make sure `code_understand_script1.1.5/` exists under `~/Documents/tools/`. If you moved the tools directory, edit the `TOOLS_DIR` variable in `pipeline.sh`.

### "Project directory does not exist" error

The repo must be cloned into `~/Documents/github/<repo_name>/`. The `<repo_name>` you pass to `pipeline.sh` must exactly match the folder name (case-sensitive).

### Session generation hangs or times out

Session generation calls the Claude Code CLI, which requires authentication. Run `claude` in a terminal first to verify it works.

### API errors (401, 403, timeout)

Check that `OPENAI_API_KEY` is set and the API endpoint in the Python scripts is reachable from your network.

### QC verdict is FAIL

Read the generated `quality_report.md` and `session_quality_report.md` for details. Common causes:
- Conversation too shallow (increase `--max-rounds`)
- Questions not related to the actual code
- Documentation files missing from `doc/`

## License

MIT