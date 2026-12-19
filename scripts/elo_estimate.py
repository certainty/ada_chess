#!/usr/bin/env python3
"""Estimate Elo of ada_chess by playing against Stockfish.

No external dependencies. Usage:
  python3 elo_estimate.py --games 10 --sf-elo 1500 --level 5

Plays ada_chess (UCI) against Stockfish (UCI, strength-limited),
alternating colors. Computes Elo difference from results.

Requires: python3, stockfish, and the ada_chess binary built.
"""

import argparse
import subprocess
import math
import sys

class UCIEngine:
    def __init__(self, cmd, name):
        self.name = name
        self.proc = subprocess.Popen(
            cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, bufsize=1)

    def send(self, cmd):
        self.proc.stdin.write(cmd + "\n")
        self.proc.stdin.flush()

    def read_until(self, prefix, timeout_lines=500):
        for _ in range(timeout_lines):
            line = self.proc.stdout.readline()
            if not line:
                return None
            line = line.strip()
            if line.startswith(prefix):
                return line
        return None

    def init(self):
        self.send("uci")
        self.read_until("uciok")
        self.send("isready")
        self.read_until("readyok")

    def set_option(self, name, value):
        self.send(f"setoption name {name} value {value}")

    def set_position(self, moves):
        if moves:
            self.send(f"position startpos moves {' '.join(moves)}")
        else:
            self.send("position startpos")

    def go(self, cmd):
        self.send(cmd)
        line = self.read_until("bestmove")
        if not line:
            return None
        parts = line.split()
        if len(parts) < 2 or parts[1] == "0000":
            return None
        return parts[1]

    def quit(self):
        try:
            self.send("quit")
            self.proc.wait(timeout=2)
        except Exception:
            self.proc.kill()

def play_game(ada_cmd, sf_cmd, sf_elo, ada_white, max_moves=300):
    """Play one game. Returns 1.0 (ada win), 0.5 (draw), 0.0 (ada loss)."""
    ada = UCIEngine(ada_cmd, "ada")
    sf = UCIEngine(sf_cmd, "sf")
    moves = []

    try:
        ada.init()
        sf.init()
        sf.set_option("UCI_LimitStrength", "true")
        sf.set_option("UCI_Elo", str(sf_elo))
        sf.send("isready")
        sf.read_until("readyok")

        for move_num in range(max_moves):
            is_ada_turn = (move_num % 2 == 0) == ada_white
            engine = ada if is_ada_turn else sf

            engine.set_position(moves)
            # Ada uses movetime, Stockfish uses depth (already Elo-limited)
            go_cmd = "go movetime 500" if is_ada_turn else "go depth 10"
            move = engine.go(go_cmd)

            if move is None:
                # Engine returned no move — loss by forfeit
                return 0.0 if is_ada_turn else 1.0

            moves.append(move)

            # Simple draw detection: 50-move rule approximation
            # (100 half-moves without capture/pawn move is complex to track
            # without a board representation; use move count as proxy)
            if move_num >= 200:
                return 0.5  # Adjudicate as draw

        return 0.5  # Move limit reached

    finally:
        ada.quit()
        sf.quit()

def elo_diff(score, n):
    if n == 0:
        return 0.0
    p = score / n
    if p <= 0.0:
        return -800.0
    if p >= 1.0:
        return 800.0
    return -400.0 * math.log10(1.0 / p - 1.0)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--games", type=int, default=10)
    ap.add_argument("--sf-elo", type=int, default=1500)
    ap.add_argument("--ada-path", default="./bin/ada_chess")
    ap.add_argument("--sf-path", default="/usr/bin/stockfish")
    args = ap.parse_args()

    # Static-linked: no mise needed for ada_chess anymore
    ada_cmd = [args.ada_path, "--uci"]
    # Stockfish needs clean env (GLIBCXX conflict with vibe appimage)
    sf_cmd = ["env", "-i", "PATH=/usr/bin:/bin", args.sf_path]

    print(f"ada_chess vs Stockfish @ UCI_Elo {args.sf_elo}")
    print(f"Playing {args.games * 2} games (alternating colors)...\n")

    total = 0.0
    n = 0
    for i in range(args.games):
        for ada_white in (True, False):
            color = "white" if ada_white else "black"
            print(f"  Game {n+1} (ada as {color}): ", end="", flush=True)
            score = play_game(ada_cmd, sf_cmd, args.sf_elo, ada_white)
            total += score
            n += 1
            print({1.0: "WIN", 0.5: "DRAW", 0.0: "LOSS"}[score])

    diff = elo_diff(total, n)
    pct = total / n * 100 if n > 0 else 0
    print(f"\nScore: {total}/{n} ({pct:.1f}%)")
    print(f"Elo difference: {diff:+.0f}")
    print(f"Estimated ada_chess Elo: ~{args.sf_elo + diff:.0f}")
    print(f"\nNote: Use --games 20+ for reliable estimates.")
    print(f"Stockfish UCI_Elo is approximate; for precise ratings,")
    print(f"play against multiple opponents at known strengths.")

if __name__ == "__main__":
    main()
