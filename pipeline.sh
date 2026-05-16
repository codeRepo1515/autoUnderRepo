#!/usr/bin/env bash
# =============================================================================
# pipeline.sh — Full code-understand pipeline
#
# Usage:
#   bash pipeline.sh <repo_name> [options]
#
# Stages:
#   0. Session Generation (dual Claude Q&A)
#   1. ZIP Generation (init data, copy code, metadata, zip)
#   2. QC (Trajectory QC + Session AI QC)
#
# Options:
#   --generate-only     Run session generation only, then stop
#   --skip-session      Skip session generation (needs --session-id)
#   --qc-only           Run QC only on existing data
#   --session-id <id>   Provide session ID directly
#   --github <url>      GitHub URL for metadata
#   --max-rounds <n>    Max Q&A rounds (default 50)
# =============================================================================

set -euo pipefail

# ======================= CONFIGURABLE PATHS ==================================
PROJECT_ROOT="$HOME/Documents/result"
GITHUB_DIR="$HOME/Documents/github"
TOOLS_DIR="$HOME/Documents/tools/code_understand_script1.1.5"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# =============================================================================

if [[ ! -d "$TOOLS_DIR" ]]; then
    echo "[FAIL] Tools directory not found: $TOOLS_DIR"
    exit 1
fi

# ---------------------------------------------------------------------------
# Color helpers
# ---------------------------------------------------------------------------
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

info()  { echo -e "${CYAN}[INFO]${NC}  $*"; }
ok()    { echo -e "${GREEN}[OK]${NC}    $*"; }
warn()  { echo -e "${YELLOW}[WARN]${NC}  $*"; }
fail()  { echo -e "${RED}[FAIL]${NC}  $*"; }

# ---------------------------------------------------------------------------
# Parse arguments
# ---------------------------------------------------------------------------
REPO_NAME=""
SESSION_ID=""
GITHUB_URL=""
MAX_ROUNDS=50
GENERATE_ONLY=false
SKIP_SESSION=false
QC_ONLY=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --generate-only)  GENERATE_ONLY=true; shift ;;
        --skip-session)   SKIP_SESSION=true; shift ;;
        --qc-only)        QC_ONLY=true; shift ;;
        --session-id)     SESSION_ID="$2"; shift 2 ;;
        --github)         GITHUB_URL="$2"; shift 2 ;;
        --max-rounds)     MAX_ROUNDS="$2"; shift 2 ;;
        -*)               fail "Unknown option: $1"; exit 1 ;;
        *)
            if [[ -z "$REPO_NAME" ]]; then
                REPO_NAME="$1"
            else
                fail "Unexpected argument: $1"
                exit 1
            fi
            shift
            ;;
    esac
done

if [[ -z "$REPO_NAME" ]]; then
    echo -e "${BOLD}Usage:${NC} bash pipeline.sh <repo_name> [options]"
    echo ""
    echo "Options:"
    echo "  --generate-only     Session generation only"
    echo "  --skip-session      Skip session, run ZIP + QC"
    echo "  --qc-only           QC only on existing data"
    echo "  --session-id <id>   Provide session ID"
    echo "  --github <url>      GitHub URL for metadata"
    echo "  --max-rounds <n>    Max Q&A rounds (default 50)"
    exit 1
fi

# ---------------------------------------------------------------------------
# Derive paths
# ---------------------------------------------------------------------------
PROJECT_DIR="$GITHUB_DIR/$REPO_NAME"
EXEC_PATH="$PROJECT_ROOT/code-understand-$REPO_NAME"
PROJECT_NAME="code-understand-$REPO_NAME"

if [[ ! -d "$PROJECT_DIR" ]]; then
    fail "Project directory does not exist: $PROJECT_DIR"
    exit 1
fi

# Determine which stages to run
RUN_SESSION=true
RUN_ZIP=true
RUN_QC=true

if [[ "$GENERATE_ONLY" == true ]]; then
    RUN_ZIP=false
    RUN_QC=false
fi
if [[ "$SKIP_SESSION" == true ]]; then
    RUN_SESSION=false
fi
if [[ "$QC_ONLY" == true ]]; then
    RUN_SESSION=false
    RUN_ZIP=false
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo -e "${BOLD}============================================================${NC}"
echo -e "${BOLD}  Code-Understand Pipeline${NC}"
echo -e "${BOLD}============================================================${NC}"
echo ""
echo -e "  ${BOLD}Repo:${NC}          $REPO_NAME"
echo -e "  ${BOLD}Project Dir:${NC}   $PROJECT_DIR"
echo -e "  ${BOLD}Exec Path:${NC}     $EXEC_PATH"
[[ -n "$SESSION_ID" ]] && echo -e "  ${BOLD}Session ID:${NC}    $SESSION_ID"
[[ -n "$GITHUB_URL" ]] && echo -e "  ${BOLD}GitHub URL:${NC}    $GITHUB_URL"
echo ""
echo -e "  ${BOLD}Stages:${NC}"
[[ "$RUN_SESSION" == true ]] && echo -e "    [x] Session Generation (max $MAX_ROUNDS rounds)" || echo -e "    [ ] Session Generation (skipped)"
[[ "$RUN_ZIP" == true ]]     && echo -e "    [x] ZIP Generation" || echo -e "    [ ] ZIP Generation (skipped)"
[[ "$RUN_QC" == true ]]      && echo -e "    [x] QC Checks" || echo -e "    [ ] QC Checks (skipped)"
echo ""

# ---------------------------------------------------------------------------
# Timing
# ---------------------------------------------------------------------------
PIPELINE_START=$SECONDS
TIME_SESSION=0
TIME_ZIP=0
TIME_QC=0

# ═══════════════════════════════════════════════════════════════════════════════
# STAGE 0: SESSION GENERATION
# ═══════════════════════════════════════════════════════════════════════════════
if [[ "$RUN_SESSION" == true ]]; then
    STAGE_START=$SECONDS
    echo ""
    echo -e "${BOLD}┌──────────────────────────────────────────────────────────────┐${NC}"
    echo -e "${BOLD}│          STAGE 0: SESSION GENERATION                        │${NC}"
    echo -e "${BOLD}└──────────────────────────────────────────────────────────────┘${NC}"

    info "Starting dual session (Q&A)..."
    echo ""

    SESSION_ID_FILE=$(mktemp /tmp/pipeline_ids_XXXXXX.txt)
    python3 "$SCRIPT_DIR/claude_dual_session.py" \
        --dir-q "$PROJECT_DIR" \
        --dir-a "$PROJECT_DIR" \
        --auto \
        --max-rounds "$MAX_ROUNDS" \
        --output-ids "$SESSION_ID_FILE" || true

    # Read session ID from temp file
    if [[ -z "$SESSION_ID" && -f "$SESSION_ID_FILE" ]]; then
        SESSION_ID=$(grep '^SESSION_A=' "$SESSION_ID_FILE" | tail -1 | cut -d= -f2)
        if [[ -n "$SESSION_ID" ]]; then
            ok "Got A session ID: $SESSION_ID"
        fi
    fi
    rm -f "$SESSION_ID_FILE"

    if [[ -z "$SESSION_ID" ]]; then
        echo -e "${BOLD}Enter the A Session ID manually:${NC}"
        read -rp "> " SESSION_ID
    fi
    TIME_SESSION=$((SECONDS - STAGE_START))
fi

# ═══════════════════════════════════════════════════════════════════════════════
# STAGE 1: ZIP GENERATION
# ═══════════════════════════════════════════════════════════════════════════════
if [[ "$RUN_ZIP" == true ]]; then
    STAGE_START=$SECONDS
    echo ""
    echo -e "${BOLD}┌──────────────────────────────────────────────────────────────┐${NC}"
    echo -e "${BOLD}│          STAGE 1: ZIP GENERATION                            │${NC}"
    echo -e "${BOLD}└──────────────────────────────────────────────────────────────┘${NC}"

    # Need session ID for ZIP stage
    if [[ -z "$SESSION_ID" ]]; then
        echo -e "${BOLD}Enter Claude Session ID (comma-separated for multiple):${NC}"
        read -rp "> " SESSION_ID
        if [[ -z "$SESSION_ID" ]]; then
            fail "Session ID is required for ZIP generation."
            exit 1
        fi
    fi

    # Prompt for GitHub URL if not provided
    if [[ -z "$GITHUB_URL" ]]; then
        echo -e "${BOLD}Enter GitHub URL (optional, press Enter to skip):${NC}"
        read -rp "> " GITHUB_URL
    fi

    mkdir -p "$EXEC_PATH"

    # --- Step 1/5: Init Data ---
    echo ""
    echo -e "${BOLD}--- Step 1/5: Init Data ---${NC}"
    info "Running run_doc_gen_claude_v2.py..."

    if python3 "$TOOLS_DIR/run_doc_gen_claude_v2.py" \
        --dir "$EXEC_PATH" \
        --project-dir "$PROJECT_DIR" \
        --session "$SESSION_ID" 2>&1; then
        ok "Init data completed."
    else
        warn "Init data exited with non-zero status."
    fi

    # Write empty questions.json for ZIP (matches web browser output)
    echo '[]' > "$EXEC_PATH/questions.json"

    # Clean up per-session artifacts
    find "$EXEC_PATH/sessions" -name "questions.json" -delete 2>/dev/null || true
    find "$EXEC_PATH/sessions" -name "token_stats.json" -delete 2>/dev/null || true

    # --- Step 2/5: Copy Code ---
    echo ""
    echo -e "${BOLD}--- Step 2/5: Copy Code ---${NC}"
    CODE_TARGET="$EXEC_PATH/code/$(basename "$PROJECT_DIR")"
    mkdir -p "$CODE_TARGET"
    info "Copying $PROJECT_DIR -> $CODE_TARGET..."
    rsync -a --exclude='.*' "$PROJECT_DIR/" "$CODE_TARGET/"
    ok "Code copied."

    # --- Step 3/5: Generate Metadata ---
    echo ""
    echo -e "${BOLD}--- Step 3/5: Generate Metadata ---${NC}"
    METADATA_CMD=(python3 "$TOOLS_DIR/generate_metadata.py" --target "$EXEC_PATH")
    if [[ -n "$GITHUB_URL" ]]; then
        METADATA_CMD+=(--github "$GITHUB_URL")
    fi

    if "${METADATA_CMD[@]}" 2>&1; then
        ok "metadata.json generated."
    else
        warn "Metadata generation exited with non-zero status."
    fi

    # Set basic_info.cwd
    python3 -c "
import json
from pathlib import Path
mp = Path('$EXEC_PATH/metadata.json')
if mp.exists():
    d = json.loads(mp.read_text(encoding='utf-8'))
    bi = d.setdefault('basic_info', {})
    bi['cwd'] = '$PROJECT_DIR'
    mp.write_text(json.dumps(d, ensure_ascii=False, indent=2), encoding='utf-8')
    print('Set basic_info.cwd')
" 2>&1 || true

    # --- Step 4/5: Fix Metadata ---
    echo ""
    echo -e "${BOLD}--- Step 4/5: Fix Metadata ---${NC}"

    TRAJECTORY="$EXEC_PATH/trajectory.json"
    if [[ ! -f "$TRAJECTORY" ]]; then
        SESSION_JSONL=""
        while IFS= read -r -d '' f; do
            SESSION_JSONL="$f"
            break
        done < <(find "$EXEC_PATH/sessions" -name "*.jsonl" -type f -print0 2>/dev/null)

        if [[ -n "$SESSION_JSONL" ]]; then
            info "Converting session to trajectory.json..."
            python3 "$TOOLS_DIR/convert_ai_session.py" \
                -i "$SESSION_JSONL" \
                -o "$TRAJECTORY" 2>&1 || true
        fi
    fi

    python3 -c "
import json, re, sys
from pathlib import Path

exec_dir = Path('$EXEC_PATH')
meta_fp = exec_dir / 'metadata.json'
traj_fp = exec_dir / 'trajectory.json'
github_url = '$GITHUB_URL'

if not meta_fp.exists():
    print('No metadata.json, skipping fix')
    sys.exit(0)

metadata = json.loads(meta_fp.read_text(encoding='utf-8'))

ci = metadata.get('category_info')
if isinstance(ci, dict):
    mt = ci.get('main_type')
    if isinstance(mt, str) and mt.strip():
        s = mt.strip()
        if all((not ch.isalpha()) or ('A' <= ch <= 'Z') or ('a' <= ch <= 'z') for ch in s):
            if any('A' <= ch <= 'Z' for ch in s):
                ci['main_type'] = s.lower()

extra = metadata.setdefault('extra_info', {})
extra.pop('token_cost', None)

if traj_fp.exists():
    traj = json.loads(traj_fp.read_text(encoding='utf-8'))

    def count_tokens(data, key):
        total = 0
        def walk(obj):
            nonlocal total
            if isinstance(obj, dict):
                m = obj.get('_metadata')
                if isinstance(m, dict):
                    t = m.get('tokens')
                    if isinstance(t, dict):
                        v = t.get(key)
                        if isinstance(v, (int, float)):
                            total += v
                        if key == 'input':
                            c = t.get('cache')
                            if isinstance(c, dict):
                                for ck in ('read', 'write'):
                                    cv = c.get(ck)
                                    if isinstance(cv, (int, float)):
                                        total += cv
                for val in obj.values():
                    walk(val)
            elif isinstance(obj, list):
                for item in obj:
                    walk(item)
        walk(data)
        return int(total)

    extra['input_token'] = count_tokens(traj, 'input')
    extra['output_token'] = count_tokens(traj, 'output')
    print(f'Token counts: input={extra[\"input_token\"]}, output={extra[\"output_token\"]}')
else:
    print('No trajectory.json, skipping token counts')

if github_url:
    bi = metadata.setdefault('basic_info', {})
    gh = bi.setdefault('github', {})
    if 'url' not in gh:
        gh['url'] = github_url
    if 'star' not in gh:
        try:
            import requests
            m = re.search(r'github\.com/([^/]+)/([^/?#]+)', gh.get('url', ''))
            if m:
                resp = requests.get(f'https://api.github.com/repos/{m.group(1)}/{m.group(2)}', timeout=10)
                if resp.status_code == 200:
                    gh['star'] = int(resp.json().get('stargazers_count', 0))
                else:
                    gh['star'] = 0
            else:
                gh['star'] = 0
        except Exception:
            gh['star'] = 0
    print(f'GitHub: url={gh.get(\"url\",\"\")}, star={gh.get(\"star\",0)}')

diff = metadata.get('difficulty')
if isinstance(diff, dict):
    if 'github' in diff and diff['github']:
        bi = metadata.setdefault('basic_info', {})
        if not isinstance(bi.get('github'), dict) or not bi.get('github'):
            bi['github'] = dict(diff['github']) if isinstance(diff['github'], dict) else diff['github']
    diff.pop('code_lines', None)
    diff.pop('github', None)

meta_fp.write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding='utf-8')
print('metadata.json fixed')
" 2>&1
    ok "Metadata fixed."

    # --- Step 5/6: Sanitize Session JSONL ---
    echo ""
    echo -e "${BOLD}--- Step 5/6: Sanitize Session JSONL ---${NC}"
    info "Cleaning JSONL files..."
    SANITIZED_COUNT=0
    while IFS= read -r -d '' jsonl_file; do
        python3 -c "
import json, sys

inpath = sys.argv[1]
lines = []
with open(inpath, 'r', encoding='utf-8') as f:
    for raw in f:
        raw = raw.strip()
        if not raw:
            continue
        try:
            obj = json.loads(raw)
        except Exception:
            lines.append(raw)
            continue
        # Strip all queue-operation lines
        if obj.get('type') == 'queue-operation':
            continue
        lines.append(json.dumps(obj, ensure_ascii=False))

# Keep only the last last-prompt line
final = []
last_prompt_idx = None
for i, raw in enumerate(lines):
    try:
        obj = json.loads(raw)
        if obj.get('type') == 'last-prompt':
            last_prompt_idx = i
    except Exception:
        pass
for i, raw in enumerate(lines):
    try:
        obj = json.loads(raw)
        if obj.get('type') == 'last-prompt' and i != last_prompt_idx:
            continue
    except Exception:
        pass
    final.append(raw)

with open(inpath, 'w', encoding='utf-8') as f:
    for line in final:
        f.write(line + '\n')
" "$jsonl_file"
        SANITIZED_COUNT=$((SANITIZED_COUNT + 1))
    done < <(find "$EXEC_PATH/sessions" -name "*.jsonl" -type f -print0 2>/dev/null)
    ok "Sanitized $SANITIZED_COUNT JSONL file(s)."

    # --- Step 6/6: Create ZIP ---
    echo ""
    echo -e "${BOLD}--- Step 6/6: Create ZIP ---${NC}"

    # Remove trajectory.json before zipping (not included in web browser ZIP)
    [[ -f "$EXEC_PATH/trajectory.json" ]] && rm "$EXEC_PATH/trajectory.json"

    # Remove project_info.txt (consumed by generate_metadata.py, should already be deleted)
    [[ -f "$EXEC_PATH/doc/project_info.txt" ]] && rm "$EXEC_PATH/doc/project_info.txt"

    # Remove subagents directories
    find "$EXEC_PATH/sessions" -type d -name "subagents" -exec rm -rf {} + 2>/dev/null || true

    EXEC_NAME="$(basename "$EXEC_PATH")"
    ZIP_PATH="$(dirname "$EXEC_PATH")/$EXEC_NAME.zip"

    [[ -f "$ZIP_PATH" ]] && rm "$ZIP_PATH"

    info "Creating $ZIP_PATH ..."
    (cd "$(dirname "$EXEC_PATH")" && zip -r "$EXEC_NAME.zip" "$EXEC_NAME" \
        -x "$EXEC_NAME/.*" \
        -x "$EXEC_NAME/*/.*" \
        -x "*/.DS_Store" \
        -x "*/__MACOSX/*" \
    ) > /dev/null 2>&1
    ok "ZIP created: $ZIP_PATH"

    echo ""
    echo -e "${BOLD}ZIP Contents:${NC}"
    [[ -d "$EXEC_PATH/sessions" ]] && echo -e "  sessions/          ${GREEN}OK${NC}"
    [[ -d "$EXEC_PATH/code" ]]     && echo -e "  code/              ${GREEN}OK${NC}"
    [[ -d "$EXEC_PATH/doc" ]]      && echo -e "  doc/               ${GREEN}OK${NC}"
    [[ -f "$EXEC_PATH/metadata.json" ]]   && echo -e "  metadata.json      ${GREEN}OK${NC}"
    [[ -f "$EXEC_PATH/questions.json" ]]  && echo -e "  questions.json     ${GREEN}OK${NC}"
    TIME_ZIP=$((SECONDS - STAGE_START))
fi

# ---------------------------------------------------------------------------
# Post-ZIP: Generate questions.json for QC (not included in ZIP)
# ---------------------------------------------------------------------------
if [[ "$RUN_QC" == true && -d "$EXEC_PATH/sessions" ]]; then
    info "Generating questions.json for QC..."
    python3 -c "
import json, re, sys
from pathlib import Path

exec_dir = Path('$EXEC_PATH')
sessions_dir = exec_dir / 'sessions'

def extract_questions(jsonl_path):
    questions = []
    with open(jsonl_path, 'r', encoding='utf-8') as f:
        for raw in f:
            line = raw.strip()
            if not line:
                continue
            try:
                obj = json.loads(line)
            except Exception:
                continue
            if not isinstance(obj, dict) or obj.get('type') != 'user':
                continue
            msg = obj.get('message')
            if not isinstance(msg, dict) or msg.get('role') != 'user':
                continue
            content = msg.get('content')
            text = ''
            if isinstance(content, str):
                text = content
            elif isinstance(content, list):
                parts = []
                for it in content:
                    if not isinstance(it, dict):
                        continue
                    if it.get('type') == 'tool_result':
                        text = ''
                        break
                    if it.get('type') == 'text' and it.get('text'):
                        parts.append(str(it['text']))
                else:
                    text = '\n'.join(p for p in parts if p.strip())
            text = text.strip()
            if not text:
                continue
            if text.startswith('[Request interrupted by user for tool use]'):
                continue
            if text.startswith('This session is being continued'):
                continue
            questions.append(text)
    return questions

aggregated = []
if sessions_dir.exists():
    folders = []
    for child in sessions_dir.iterdir():
        if child.is_dir() and child.name.startswith('session'):
            m = re.match(r'^session(\d+)$', child.name)
            if m:
                folders.append((int(m.group(1)), child))
    for _, folder in sorted(folders):
        for jsonl in sorted(folder.glob('*.jsonl')):
            qs = extract_questions(jsonl)
            aggregated.extend(qs)
            break

root_qf = exec_dir / 'questions.json'
root_qf.write_text(json.dumps(aggregated, ensure_ascii=False, indent=2), encoding='utf-8')
print(f'Generated questions.json with {len(aggregated)} questions')
" 2>&1 || warn "questions.json generation had issues."
fi

# ═══════════════════════════════════════════════════════════════════════════════
# STAGE 2: QC
# ═══════════════════════════════════════════════════════════════════════════════
if [[ "$RUN_QC" == true ]]; then
    STAGE_START=$SECONDS
    echo ""
    echo -e "${BOLD}┌──────────────────────────────────────────────────────────────┐${NC}"
    echo -e "${BOLD}│          STAGE 2: QC CHECKS                                 │${NC}"
    echo -e "${BOLD}└──────────────────────────────────────────────────────────────┘${NC}"

    PARENT_DIR="$(dirname "$EXEC_PATH")"

    TRAJ_QC_VERDICT="FAIL"
    TRAJ_QC_SCORE="N/A"
    SESSION_QC_VERDICT="SKIP"

    # --- Helper: parse trajectory QC verdict ---
    parse_traj_qc() {
        local summary_json="$1"
        if [[ ! -f "$summary_json" ]]; then
            echo "FAIL|N/A"
            return
        fi

        python3 -c "
import json, re
d = json.load(open('$summary_json'))
r = d.get('results', {})
exec_fails = [k for k, v in r.items() if not v.get('ok', False)]
s1 = r.get('step1_quality', {}).get('detail', '')
score_m = re.search(r'score=(\d+)', s1)
score = score_m.group(1) + '/10' if score_m else 'N/A'
quality_pass = 'overall=通过' in s1 and 'overall=不通过' not in s1
if exec_fails:
    print(f'FAIL|{score}')
elif not quality_pass:
    print(f'FAIL|{score}')
else:
    print(f'PASS|{score}')
" 2>/dev/null || echo "FAIL|N/A"
    }

    # --- Helper: parse session AI QC verdict ---
    parse_session_qc() {
        local report="$1"
        if [[ ! -f "$report" ]]; then
            echo "NO_REPORT"
            return
        fi

        local conclusion
        conclusion=$(grep -oP '(?:综合结论|最终结论)\**[：:]\s*\**\s*\K[^\*\n]+' "$report" | head -1 | xargs)

        if [[ -n "$conclusion" ]]; then
            if echo "$conclusion" | grep -qi "打回"; then
                echo "REJECT"; return
            elif echo "$conclusion" | grep -qi "待优化"; then
                echo "NEEDS_OPT"; return
            elif echo "$conclusion" | grep -qi "合格"; then
                echo "PASS"; return
            fi
        fi

        local content
        content=$(cat "$report")
        if echo "$content" | grep -qi "reject"; then
            echo "REJECT"
        elif echo "$content" | grep -qi "pass"; then
            echo "PASS"
        else
            echo "UNKNOWN"
        fi
    }

    # --- QC Step A: Convert session to trajectory.json ---
    echo ""
    TRAJECTORY="$EXEC_PATH/trajectory.json"
    if [[ -f "$TRAJECTORY" ]]; then
        info "trajectory.json already exists."
    else
        SESSION_JSONL=""
        while IFS= read -r -d '' f; do
            SESSION_JSONL="$f"
            break
        done < <(find "$EXEC_PATH/sessions" -name "session.jsonl" -type f -print0 2>/dev/null)

        if [[ -z "$SESSION_JSONL" ]]; then
            while IFS= read -r -d '' f; do
                SESSION_JSONL="$f"
                break
            done < <(find "$EXEC_PATH/sessions" -name "*.jsonl" -type f -print0 2>/dev/null)
        fi

        if [[ -z "$SESSION_JSONL" ]]; then
            fail "No session JSONL found in $EXEC_PATH/sessions/"
        else
            info "Converting session to trajectory.json..."
            if python3 "$TOOLS_DIR/convert_ai_session.py" \
                -i "$SESSION_JSONL" \
                -o "$TRAJECTORY" 2>&1; then
                ok "trajectory.json created."
            else
                fail "Conversion failed."
            fi
        fi
    fi

    # --- QC Step B: Trajectory QC ---
    echo ""
    info "Running Trajectory QC..."
    if python3 "$TOOLS_DIR/QcScript/code_understand_qc.py" \
        "$PROJECT_NAME" \
        --base-dir "$PARENT_DIR" \
        --json 2>&1; then
        ok "Trajectory QC completed."
    else
        warn "Trajectory QC exited with non-zero status."
    fi

    QC_SUMMARY="$EXEC_PATH/qc_summary.json"
    TRAJ_RESULT=$(parse_traj_qc "$QC_SUMMARY")
    TRAJ_QC_VERDICT="${TRAJ_RESULT%%|*}"
    TRAJ_QC_SCORE="${TRAJ_RESULT##*|}"

    if [[ "$TRAJ_QC_VERDICT" == "PASS" ]]; then
        ok "Trajectory QC: PASS ($TRAJ_QC_SCORE)"
    else
        fail "Trajectory QC: FAIL ($TRAJ_QC_SCORE)"
    fi

    # --- QC Step C: Session AI QC ---
    echo ""
    SESSIONS_DIR="$EXEC_PATH/sessions"
    CODE_DIR="$EXEC_PATH/code"
    SESSION_REPORT="$EXEC_PATH/session_quality_report.md"

    if [[ ! -d "$SESSIONS_DIR" ]]; then
        warn "No sessions/ directory, skipping Session AI QC."
        SESSION_QC_VERDICT="SKIP"
    else
        info "Running Session AI QC... (this may take a while)"
        if python3 "$TOOLS_DIR/session_ai_qc.py" \
            "$SESSIONS_DIR" \
            --code-dir "$CODE_DIR" \
            --max-file-chars 800000 \
            --max-session-chars 800000 \
            --output "$SESSION_REPORT" 2>&1; then
            ok "Session AI QC completed."
        else
            warn "Session AI QC exited with non-zero status."
        fi
        SESSION_QC_VERDICT=$(parse_session_qc "$SESSION_REPORT")
    fi

    case "$SESSION_QC_VERDICT" in
        PASS)      ok   "Session AI QC: PASS" ;;
        REJECT)    fail "Session AI QC: REJECT" ;;
        NEEDS_OPT) warn "Session AI QC: NEEDS OPTIMIZATION" ;;
        *)         warn "Session AI QC: $SESSION_QC_VERDICT" ;;
    esac

    # --- Overall verdict ---
    if [[ "$TRAJ_QC_VERDICT" == "PASS" && "$SESSION_QC_VERDICT" == "PASS" ]]; then
        OVERALL="PASS"
    else
        OVERALL="FAIL"
    fi
    TIME_QC=$((SECONDS - STAGE_START))
fi

# ═══════════════════════════════════════════════════════════════════════════════
# FINAL SUMMARY
# ═══════════════════════════════════════════════════════════════════════════════
echo ""
echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════════════════════════════╗${NC}"
echo -e "${BOLD}║                         PIPELINE SUMMARY                                   ║${NC}"
echo -e "${BOLD}╠══════════════════════════════════════════════════════════════════════════════╣${NC}"
echo -e "  ${BOLD}Repo:${NC}           $REPO_NAME"
echo -e "  ${BOLD}Exec Path:${NC}      $EXEC_PATH"
[[ "$RUN_ZIP" == true && -n "${ZIP_PATH:-}" ]] && echo -e "  ${BOLD}ZIP:${NC}            $ZIP_PATH"
[[ "$RUN_QC" == true ]] && echo -e "  ${BOLD}QC Output:${NC}      $EXEC_PATH"
echo -e "${BOLD}╠══════════════════════════════════════════════════════════════════════════════╣${NC}"

if [[ "$RUN_SESSION" == true ]]; then
    echo -e "  Session Gen:    ${GREEN}DONE${NC}"
fi

if [[ "$RUN_ZIP" == true ]]; then
    echo -e "  ZIP:            ${GREEN}DONE${NC}"
fi

if [[ "$RUN_QC" == true ]]; then
    if [[ "$TRAJ_QC_VERDICT" == "PASS" ]]; then
        echo -e "  Trajectory QC:  ${GREEN}PASS${NC} ($TRAJ_QC_SCORE)"
    else
        echo -e "  Trajectory QC:  ${RED}FAIL${NC} ($TRAJ_QC_SCORE)"
    fi

    case "$SESSION_QC_VERDICT" in
        PASS)      echo -e "  Session AI QC:  ${GREEN}PASS${NC}" ;;
        REJECT)    echo -e "  Session AI QC:  ${RED}REJECT${NC}" ;;
        NEEDS_OPT) echo -e "  Session AI QC:  ${YELLOW}NEEDS OPTIMIZATION${NC}" ;;
        SKIP)      echo -e "  Session AI QC:  ${YELLOW}SKIP${NC}" ;;
        *)         echo -e "  Session AI QC:  ${YELLOW}${SESSION_QC_VERDICT}${NC}" ;;
    esac

    echo -e "${BOLD}╠══════════════════════════════════════════════════════════════════════════════╣${NC}"
    if [[ "$OVERALL" == "PASS" ]]; then
        echo -e "  ${BOLD}Overall:${NC}        ${GREEN}${BOLD}PASS${NC}"
    else
        echo -e "  ${BOLD}Overall:${NC}        ${RED}${BOLD}FAIL${NC}"
    fi
fi

echo -e "${BOLD}╚══════════════════════════════════════════════════════════════════════════════╝${NC}"

# ---------------------------------------------------------------------------
# Time summary
# ---------------------------------------------------------------------------
PIPELINE_TOTAL=$((SECONDS - PIPELINE_START))

fmt_time() {
    local secs=$1
    if [[ $secs -ge 3600 ]]; then
        printf "%dh %dm %ds" $((secs/3600)) $(((secs%3600)/60)) $((secs%60))
    elif [[ $secs -ge 60 ]]; then
        printf "%dm %ds" $((secs/60)) $((secs%60))
    else
        printf "%ds" "$secs"
    fi
}

echo ""
echo -e "${BOLD}Time:${NC}"
[[ "$RUN_SESSION" == true ]] && echo -e "  Session Generation:  $(fmt_time $TIME_SESSION)"
[[ "$RUN_ZIP" == true ]]     && echo -e "  ZIP Generation:      $(fmt_time $TIME_ZIP)"
[[ "$RUN_QC" == true ]]      && echo -e "  QC Checks:           $(fmt_time $TIME_QC)"
echo -e "  ${BOLD}Total:                 $(fmt_time $PIPELINE_TOTAL)${NC}"

if [[ "$RUN_QC" == true ]]; then
    echo ""
    echo -e "${BOLD}QC Reports:${NC}"
    for f in quality_report.md quality_report_retry.md trajectory_questions.md session_quality_report.md qc_summary.json; do
        [[ -f "$EXEC_PATH/$f" ]] && echo "  - $EXEC_PATH/$f"
    done
    echo ""
    [[ "$OVERALL" == "PASS" ]] && exit 0 || exit 1
fi