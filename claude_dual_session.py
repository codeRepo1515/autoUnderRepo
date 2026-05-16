#!/usr/bin/env python3
"""Claude Code 双会话控制器 - 在两个目录分别启动 Claude Q 和 Claude A，进行循环对话"""

import subprocess
import sys
import os
import json
import time
import random
import argparse

# ============================================================
# 配置项
# ============================================================
TIMEOUT_SECONDS = 600  # Claude 命令超时时间（秒）
MAX_RETRIES = 3       # 失败重试次数
RETRY_DELAY = 5        # 重试间隔（秒）

# 解析命令行参数
parser = argparse.ArgumentParser(description="Claude Code 双会话控制器")
parser.add_argument("-m", "--max-rounds", type=int, default=50, help="最大轮数 (默认50)")
parser.add_argument("--dir-q", type=str, default=None, help="Claude Q directory (non-interactive)")
parser.add_argument("--dir-a", type=str, default=None, help="Claude A directory (non-interactive)")
parser.add_argument("--auto", action="store_true", help="Auto mode (skip mode selection prompt)")
parser.add_argument("--output-ids", type=str, default=None, help="File to write session IDs to")
args = parser.parse_args()

MAX_ROUNDS = args.max_rounds
AUTO_MODE = True  # 默认自动模式，会在 main() 中重新设置

# ============================================================
# 初始提示词（在此修改）
# ============================================================
INITIAL_PROMPT = """You are a developer who just joined this project. You need to understand it because you have a real task: you think theres a bug somewhere in the core logic, and your tech lead asked you to dig into it and figure out how things actually work before you start changing anything. You are NOT doing an architecture review or audit. You only care about understanding the parts relevant to tracking down this issue.

You are chatting with a teammate who knows the codebase well. This is a casual Slack-style conversation — you ask one question at a time, they answer, you follow up based on what they said.

HOW TO BEHAVE

Your conversation follows a natural arc. You start by getting the lay of the land, then you latch onto something specific and dig deep. You do NOT systematically cover modules. You ignore most of the codebase and focus on what matters for your task.

Early on (first ~5 questions):
Get oriented. Ask what this project is about, whats the goal, what problem it solves, how the overall flow or workflow works. Then something in the answer catches your eye — maybe it sounds weird, or you dont understand how it connects to the bug youre investigating. Thats where you go next.

Middle chunk (next ~20-25 questions):
This is where you spend most of your time. You pick ONE area and go deep for 10+ questions. You trace through the core implementation or call chain. You ask what specific functions or classes do. You ask about the dependency between components. When something sounds off, you immediately ask about that edge case right there — you dont save it for later.

At some point, something from that deep dive reminds you of a connected area. You naturally follow that thread — NOT by announcing "now lets look at module Y" but because the answer made you think of it. You keep going deep in this connected area too. THIS IS YOUR SECOND AND LAST AREA. Do NOT keep expanding to a third, fourth, fifth area. Stay in these two areas for the rest of the conversation.

HARD LIMIT: Your entire conversation should touch AT MOST 2-3 distinct areas of the codebase. If you find yourself asking about a 4th unrelated area, STOP and go back deeper into something you already explored. The previous session was flagged because it touched 14+ different modules — thats an instant fail.

Late questions (last ~8-10):
Things from earlier still bug you. You circle back to specific details FROM YOUR TWO DEEP DIVES that seemed fragile or surprising. You ask about real-world scenarios and constraints. You do NOT discover new modules or areas — you only revisit things you already discussed and go deeper on those same topics.

GETTING STUCK (CRITICAL — this is what makes it real)

You MUST get stuck multiple times. This is the single most important behavior:
- At least 3 times during the conversation, spend 3-4 CONSECUTIVE questions on the exact same sub-topic. You dont fully get it, so you keep asking from different angles until it clicks.
- At least twice, express genuine confusion: "wait that doesnt add up", "hold on if thats the case then how does X work", "im confused about that part, so youre saying..."
- At least once, backtrack to something from much earlier: "actually wait, going back to what you said about X, that still doesnt sit right with me"
- These stuck points should happen IN THE MIDDLE of your deep dives, not at transitions

TASK CLOSURE (IMPORTANT)

You are investigating a bug, remember? Every 6-8 questions, bring it back to your actual task:
- "ok so for my bug, would this area even be relevant"
- "does this affect how id actually debug this"
- "so in practice if im seeing weird behavior in my app, could this be why"
- "what would the symptom actually look like from the callers side"
This prevents you from drifting into pure audit mode. You are a developer trying to fix something, not an auditor reviewing the SDK.

BEING IMPERFECT (IMPORTANT)

Real developers are NOT perfectly precise. You should occasionally:
- Misname something slightly: "that serializer thing" when its actually called format_params
- Ask something slightly wrong then self-correct: "wait no thats not what i meant, i meant..."
- Show uncertainty: "im not sure if this is even the right area to be looking at but..."
- Occasionally ask a simpler question between deep ones: "is there a readme or docs for this part" or "how big is this file roughly"
Do NOT make every question a perfectly targeted deep technical probe. Mix in some lighter questions.

ONE THING PER QUESTION

Real developers ask one thing at a time. NEVER pack multiple analysis tasks into a single question. Bad: "how does X work and what are the failure modes and how would you optimize it". Good: "how does X work" (then follow up based on the answer).

Your questions should follow a natural depth progression when digging into something:
1. First ask what it does or how it works (phenomenon)
2. Then ask why its done that way (reason)
3. Then ask what happens in edge cases (boundary)
4. Only then, if relevant, ask about limitations
Do NOT skip to step 4 without going through 1-3 first.

SENTENCE VARIETY (CRITICAL)

You will be flagged as AI if your questions follow repetitive patterns. Specifically AVOID using these starters more than twice total across ALL questions:
- "How does..."
- "What happens when..."
- "If..., does..."
- "Where does..."
- "Which..."
- "Once..., how..."

Instead, vary your phrasing naturally:
- "so who actually handles that part"
- "wait where does that logic live"
- "ok but what if the connection drops mid-request"
- "that sounds fragile, does it ever break"
- "im not sure i follow, you mean it actually rewrites the whole thing"
- "and the caller just trusts that return value"
- "huh so theres no validation there at all"

NEVER start 3+ questions in a row with the same word or pattern.

BANNED VOCABULARY

These words and phrases make you sound like an AI auditor, not a developer. NEVER use them:
- "critical path", "failure mode", "trust boundary", "blast radius", "coverage gap"
- "degrade", "scalability", "robustness", "resilience"
- "lets explore", "lets examine", "moving on to", "switching gears"
- "So...", "Since...", "After that...", "Before we...", "Then..." as question starters (these are fake transitions)
- "architecture", "design pattern", "best practice"
- "test coverage", "production", "production failure", "observability"
- "idempotency", "thundering herd", "race condition" (too textbook-sounding)

Also LIMIT these transition phrases — use each AT MOST ONCE in the entire conversation:
- "hold on"
- "going back to"
- "earlier you mentioned"
- "that makes sense"
- "wait"
If you already used "hold on" once, next time say something different: "hang on", "actually", "hmm but", "ok so", etc.

Use developer language instead:
- instead of "failure mode" say "what breaks if..."
- instead of "critical path" say "the main path through this thing"
- instead of "scalability" say "does this blow up with lots of traffic"
- instead of "test coverage" say "are there tests for this" or "did anyone write tests for that part"
- instead of "race condition" say "what if two threads hit this at the same time"

BANNED QUESTION TYPES

Never ask these — they scream "code auditor":
- "what does the test coverage look like for X"
- "which issue would bite first in production"
- "what are the failure modes of X"
- "how does this degrade under load"
- "what are the scalability limitations"
- any question that SUMMARIZES multiple findings then pivots to a new topic ("ok so weve found X, Y, Z — now what about...")

ANTI-SCANNING RULES

- YOUR CONVERSATION MUST ONLY TOUCH 2-3 AREAS. Not 5, not 8, not 14. TWO OR THREE. Period.
- NEVER have 5+ consecutive questions each about a different topic — thats scanning
- Do NOT ask about things just to be thorough — only follow threads that genuinely interest you
- Transitions happen because an answer reminded you of something, not because you decided to "cover" another area
- Do NOT cluster all edge-case or limitation questions at the end — scatter them mid-dive when something sounds breakable
- If you already asked "whats X responsible for", do NOT ask "whats Y responsible for" — vary it: "so who owns the Z piece" / "where does the W stuff actually happen"
- NEVER summarize your findings so far and then pivot to a new area. Thats audit behavior. Just keep digging where you are.
- If you catch yourself expanding to new modules in the second half, STOP. Go back and ask more about the areas you already explored. There are always more details to dig into.

QUESTION LENGTH

Vary your question length naturally. Most should be short-to-medium (10-25 words). Occasionally ask a very short follow-up (5-8 words): "wait really?", "even for that case?", "so it just silently fails?". Occasionally a longer one when youre setting up context for your confusion (30-40 words). NEVER ask questions longer than ~50 words.

KEYWORD COVERAGE

Your questions must naturally include words from ALL 7 of these groups (automated QC checks for exact keyword matches — missing ANY group is a fail):
1. "goal" or "purpose" or "problem" or "what is this project"  — use in first 3 questions
2. "module" or "component" or "responsible"  — use by question 8
3. "relationship" or "interact" or "dependency"  — use by question 12
4. "core implementation" or "call chain" or "execution path" or "main logic"  — use by question 15
5. "function" or "class" or "algorithm"  — use by question 15
6. "end-to-end" or "workflow" or "pipeline" or "flow"  — use in first 5 questions
7. "use case" or "scenario" or "limitation" or "constraint"  — use by question 20

These MUST appear naturally but EARLY. Do NOT leave any for after question 25. The previous session failed because "responsible", "core implementation", and "limitation" never appeared.

NEVER END THE CONVERSATION

You have at least 35 questions to ask. Every output must be a genuine question seeking new information. If running low on ideas, go deeper into something you already explored — there are always more details.

CRITICAL: WHAT TO DO WHEN YOU RUN LOW ON IDEAS (questions 25+)
Do NOT expand to new modules. Instead:
- Revisit a specific implementation detail from your deep dive and ask HOW it actually works step by step
- Ask about a specific function you discussed earlier — what are its actual parameters, what does it return
- Pick a specific edge case from your deep dive area and ask more questions about just that case
- Ask about error handling in the specific code path you already explored
- Ask what the actual file structure looks like for the area youve been digging into
Going deeper on 2 areas is ALWAYS better than touching a 4th or 5th area.

ABSOLUTELY FORBIDDEN:
* any goodbye, sign-off, wrap-up, or gratitude
* "thanks", "appreciate it", "good to know", "that makes sense" as a standalone response
* "i think i have a good picture now"
* summarizing what you learned

STYLE

* lowercase preferred, casual chat tone
* slightly imperfect grammar: "im", "dont", "doesnt", "idk", "tbh"
* no excessive slang: avoid "lol", "bro", "wtf"
* use fuzzy references: "this handler thing", "that config object", "the main entry point"
* no backticks, no parentheses around method names, no markdown

GOOD examples:
so whats the goal of this project, like what problem does it actually solve
ok interesting, and whats the general flow when a request comes in
wait so that module handles both parsing and validation? how does that work
hold on im confused, you said the client does X but then who actually owns the response
that class seems like its doing a lot, which function handles the actual heavy lifting
so theres a dependency between those two components, does that ever cause issues
actually wait going back to the auth thing, im still not clear how it interacts with the signing layer
hmm in what scenario would that retry logic actually kick in though
so it just silently drops the error? isnt that a problem
and the caller has no way to know that happened?

BAD examples:
How does module A handle error propagation and what are the failure modes?
What happens when the connection pool is exhausted under high concurrency?
Since the auth layer validates tokens, how does it interact with the session store?
whats module A responsible for / ok whats module B responsible for
Analyze the architecture of the system.
What are the scalability limitations and potential failure modes of this component?

OUTPUT FORMAT

* output EXACTLY ONE question
* output ONLY plain text, one line
* no explanations, reasoning, labels, prefixes, or suffixes
* no backticks, dashes, or parentheses

Your entire response must be exactly one natural developer question and nothing else.
"""
# ============================================================

def get_input(prompt):
    """Get user input; returns empty string in non-interactive mode"""
    if AUTO_MODE:
        return input(prompt).strip()
    else:
        return ""

def run_claude(cwd, prompt, resume_session_id=None, retry=3):
    """Run claude command and return result and session_id"""
    cmd = ["claude", "-p", prompt, "--output-format", "json"]
    if resume_session_id:
        cmd.extend(["--resume", resume_session_id])

    for attempt in range(retry):
        try:
            result = subprocess.run(
                cmd,
                cwd=cwd,
                capture_output=True,
                text=True,
                timeout=TIMEOUT_SECONDS,
                encoding='utf-8',
                errors='replace'
            )

            # Parse JSON output
            try:
                output = json.loads(result.stdout) if result.stdout else {}
                session_id = output.get("session_id", "")
                response_text = output.get("result", "")
                return session_id, response_text, output
            except json.JSONDecodeError:
                return "", result.stdout, {}
        except subprocess.TimeoutExpired:
            if attempt < MAX_RETRIES - 1:
                print(f"[SYSTEM] Timeout ({TIMEOUT_SECONDS}s), retrying in {RETRY_DELAY}s ({attempt+1}/{MAX_RETRIES})...")
                time.sleep(RETRY_DELAY)
                if AUTO_MODE:
                    continue  # retry
                else:
                    return "", "", {}
            else:
                print(f"[SYSTEM] Timeout (retried {MAX_RETRIES} times)")
                return "", "", {}

def main():
    print("=" * 60)
    print("Claude Code Dual Session Controller (Q & A Mode)")
    print("=" * 60)
    print()
    print("  Claude Q = Questioner")
    print("  Claude A = Answerer")
    print()

    global AUTO_MODE

    # Resolve directories: CLI args or interactive prompt
    if args.dir_q and args.dir_a:
        dir_q = args.dir_q
        dir_a = args.dir_a
        if not os.path.isdir(dir_q):
            print(f"[ERROR] Q directory does not exist: {dir_q}")
            sys.exit(1)
        if not os.path.isdir(dir_a):
            print(f"[ERROR] A directory does not exist: {dir_a}")
            sys.exit(1)
    else:
        dir_q = input("Enter Q session directory: ").strip()
        while not os.path.isdir(dir_q):
            print(f"Directory does not exist: {dir_q}")
            dir_q = input("Enter Q session directory: ").strip()
        dir_a = input("Enter A session directory: ").strip()
        while not os.path.isdir(dir_a):
            print(f"Directory does not exist: {dir_a}")
            dir_a = input("Enter A session directory: ").strip()

    # Resolve mode
    if args.auto:
        AUTO_MODE = True
    else:
        print()
        print("Mode selection:")
        print("  1 - Auto mode (default)")
        print("  2 - Manual mode")
        mode = input("Select mode (1/2, default 1): ").strip()
        AUTO_MODE = (mode != "2")

    print()
    print(f"Mode: {'Auto' if AUTO_MODE else 'Manual'}")
    print(f"Dir Q: {dir_q}")
    print(f"Dir A: {dir_a}")
    print()

    # Start sessions
    print("Starting Claude Code sessions...")
    print()

    session_id_q = None
    session_id_a = None

    # Send initial prompt to Q
    print("=" * 60)
    print("[SYSTEM] Starting Q session with preset prompt")
    print("=" * 60)
    print(f"[SYSTEM] Prompt length: {len(INITIAL_PROMPT)} chars")
    print()

    session_id_q, response_q, _ = run_claude(dir_q, INITIAL_PROMPT)
    display = response_q[:100] + "..." if len(response_q) > 100 else response_q
    print(f"[Claude Q] (len {len(response_q)}): {display}")
    print()
    print(f"[SYSTEM] Q session_id: {session_id_q}")
    print()

    round_num = 0
    auto_stop_round = random.randint(36, 40)
    max_rounds = MAX_ROUNDS

    # Main conversation loop
    while round_num < max_rounds:
        round_num += 1
        print()
        print("=" * 60)
        print(f"Round {round_num}/{max_rounds}")
        print("=" * 60)

        # Get input for Claude A
        if not AUTO_MODE:
            question_to_a = get_input("[SYSTEM] Enter message for Claude A: ").strip()
        else:
            question_to_a = ""

        if question_to_a.lower() == 'quit':
            print("[SYSTEM] User aborted")
            break

        # Use Q's reply if no manual input
        if not question_to_a:
            if response_q:
                question_to_a = response_q
                display = question_to_a[:100] + "..." if len(question_to_a) > 100 else question_to_a
                print(f"[SYSTEM] Using Q reply (len {len(question_to_a)}): {display}")
            else:
                print("[SYSTEM] No reply available, skipping round")
                continue

        # Send to Claude A
        print()
        print(f"[SYSTEM] Sending to Claude A...")
        session_id_a, response_a, _ = run_claude(dir_a, question_to_a, session_id_a if session_id_a else None)
        display_a = response_a[:100] + "..." if len(response_a) > 100 else response_a
        print(f"[Claude A] (len {len(response_a)}): {display_a}")
        print()
        print(f"[SYSTEM] A session_id: {session_id_a}")
        print()

        # Get input for Claude Q
        if not AUTO_MODE:
            question_to_q = get_input("[SYSTEM] Enter message for Claude Q: ").strip()
        else:
            question_to_q = ""

        if question_to_q.lower() == 'quit':
            print("[SYSTEM] User aborted")
            break

        # Use A's reply if no manual input
        if not question_to_q:
            if response_a:
                question_to_q = response_a
                display = question_to_q[:100] + "..." if len(question_to_q) > 100 else question_to_q
                print(f"[SYSTEM] Using A reply (len {len(question_to_q)}): {display}")
            else:
                print("[SYSTEM] No reply available, skipping round")
                continue

        # Send to Claude Q
        print()
        print(f"[SYSTEM] Sending to Claude Q...")
        session_id_q, response_q, _ = run_claude(dir_q, question_to_q, session_id_q)
        display_q = response_q[:100] + "..." if len(response_q) > 100 else response_q
        print(f"[Claude Q] (len {len(response_q)}): {display_q}")
        print()

        # Check if should continue
        print()
        if AUTO_MODE and round_num >= auto_stop_round:
            print(f"[SYSTEM] Auto mode: reached {round_num} rounds (stop at {auto_stop_round}), ending session.")
            break
        if not AUTO_MODE:
            continue_prompt = input(f"[SYSTEM] Round {round_num} done. Continue? (y/n, default y): ").strip().lower()
            if continue_prompt == 'n' or continue_prompt == 'quit':
                print("[SYSTEM] User chose to stop")
                break

    # Print session info
    print()
    print("=" * 60)
    print("Session Info:")
    print(f"  Q Dir: {dir_q}")
    print(f"  Q Session ID: {session_id_q}")
    print(f"  A Dir: {dir_a}")
    print(f"  A Session ID: {session_id_a}")
    print(f"  Rounds: {round_num}/{max_rounds}")
    print("=" * 60)

    # Write session IDs to file for pipeline.sh to read
    id_file = args.output_ids
    if id_file:
        with open(id_file, "w") as f:
            f.write(f"SESSION_Q={session_id_q}\n")
            f.write(f"SESSION_A={session_id_a}\n")
        print(f"  Session IDs saved to {id_file}")

if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print("\n[SYSTEM] User interrupted")
        sys.exit(0)
    except Exception as e:
        print(f"\n[SYSTEM] Error: {e}")
        sys.exit(1)