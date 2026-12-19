#!/usr/bin/env python3
"""Estimate Elo of ada_chess by playing against Stockfish.

Self-contained: no external dependencies. Includes minimal board
tracking for checkmate/stalemate/draw detection.

Usage:
  python3 elo_estimate.py --games 10 --sf-elo 1500

Requires: python3, stockfish, and the ada_chess binary built.
"""

import argparse
import subprocess
import math
import sys

# ---------------------------------------------------------------------------
# Minimal chess board for game-end detection
# ---------------------------------------------------------------------------

PIECES = "PNBRQKpnbrqk"

def square_name(idx):
    """0=a1, 63=h8 -> 'a1'..'h8'."""
    return chr(ord('a') + idx % 8) + str(idx // 8 + 1)

def parse_square(s):
    return (ord(s[0]) - ord('a')) + (int(s[1]) - 1) * 8

class Board:
    def __init__(self):
        self.squares = [None] * 64
        self.turn = 'w'
        self.castling = set('KQkq')
        self.ep_square = None  # en passant target square index
        self.halfmove = 0
        self.history = []  # list of position keys for repetition
        self._setup_start()

    def _setup_start(self):
        back = "RNBQKBNR"
        for i, p in enumerate(back):
            self.squares[i] = p            # rank 1 (white)
            self.squares[56 + i] = p.lower()  # rank 8 (black)
        for i in range(8):
            self.squares[8 + i] = 'P'
            self.squares[48 + i] = 'p'
        self._record_history()

    def _position_key(self):
        """FEN-like key for repetition detection (pieces + turn + castling + ep)."""
        pieces = ''.join(p if p else '.' for p in self.squares)
        cast = ''.join(sorted(self.castling)) or '-'
        ep = square_name(self.ep_square) if self.ep_square is not None else '-'
        return f"{pieces} {self.turn} {cast} {ep}"

    def _record_history(self):
        self.history.append(self._position_key())

    def piece_at(self, name):
        return self.squares[parse_square(name)]

    def _is_attacked(self, sq_idx, by_color):
        """Check if square sq_idx is attacked by by_color ('w' or 'b')."""
        f, r = sq_idx % 8, sq_idx // 8
        # Pawn attacks
        pawn = 'P' if by_color == 'w' else 'p'
        dr = -1 if by_color == 'w' else 1
        for df in (-1, 1):
            nf, nr = f + df, r + dr
            if 0 <= nf < 8 and 0 <= nr < 8:
                if self.squares[nr * 8 + nf] == pawn:
                    return True
        # Knight attacks
        knight = 'N' if by_color == 'w' else 'n'
        for df, dr in ((1,2),(2,1),(2,-1),(1,-2),(-1,-2),(-2,-1),(-2,1),(-1,2)):
            nf, nr = f + df, r + dr
            if 0 <= nf < 8 and 0 <= nr < 8:
                if self.squares[nr * 8 + nf] == knight:
                    return True
        # King attacks
        king = 'K' if by_color == 'w' else 'k'
        for df in (-1,0,1):
            for dr in (-1,0,1):
                if df == 0 and dr == 0:
                    continue
                nf, nr = f + df, r + dr
                if 0 <= nf < 8 and 0 <= nr < 8:
                    if self.squares[nr * 8 + nf] == king:
                        return True
        # Sliding attacks (bishop, rook, queen)
        # Diagonal sliders
        for df, dr in ((1,1),(1,-1),(-1,1),(-1,-1)):
            nf, nr = f + df, r + dr
            while 0 <= nf < 8 and 0 <= nr < 8:
                p = self.squares[nr * 8 + nf]
                if p is not None:
                    if p in ("BQ" if by_color=='w' else "bq"):
                        return True
                    break
                nf += df; nr += dr
        # Orthogonal sliders
        for df, dr in ((1,0),(-1,0),(0,1),(0,-1)):
            nf, nr = f + df, r + dr
            while 0 <= nf < 8 and 0 <= nr < 8:
                p = self.squares[nr * 8 + nf]
                if p is not None:
                    if p in ("RQ" if by_color=='w' else "rq"):
                        return True
                    break
                nf += df; nr += dr
        return False

    def _king_square(self, color):
        king = 'K' if color == 'w' else 'k'
        for i, p in enumerate(self.squares):
            if p == king:
                return i
        return None

    def in_check(self, color=None):
        if color is None:
            color = self.turn
        ks = self._king_square(color)
        if ks is None:
            return False
        return self._is_attacked(ks, 'b' if color == 'w' else 'w')

    def _pseudo_legal_moves(self, color):
        """Generate pseudo-legal moves as UCI strings."""
        moves = []
        for idx, p in enumerate(self.squares):
            if p is None:
                continue
            is_white = p.isupper()
            if (color == 'w') != is_white:
                continue
            f, r = idx % 8, idx // 8
            lower = p.lower()

            if lower == 'p':
                dr = 1 if is_white else -1
                start_rank = 1 if is_white else 6
                promo_rank = 7 if is_white else 0
                # Forward push
                nr = r + dr
                if 0 <= nr < 8 and self.squares[nr * 8 + f] is None:
                    moves.append(square_name(idx) + square_name(nr * 8 + f))
                    if r == start_rank:
                        nr2 = r + 2 * dr
                        if self.squares[nr2 * 8 + f] is None:
                            moves.append(square_name(idx) + square_name(nr2 * 8 + f))
                # Captures
                for df in (-1, 1):
                    nf, nr = f + df, r + dr
                    if 0 <= nf < 8 and 0 <= nr < 8:
                        target = self.squares[nr * 8 + nf]
                        if target is not None and target.isupper() != is_white:
                            m = square_name(idx) + square_name(nr * 8 + nf)
                            if nr == promo_rank:
                                for promo in "qrbn":
                                    moves.append(m + promo)
                            else:
                                moves.append(m)
                        # En passant
                        if self.ep_square is not None and nr * 8 + nf == self.ep_square:
                            m = square_name(idx) + square_name(nr * 8 + nf)
                            moves.append(m)
                # Promotions on push
                nr = r + dr
                if 0 <= nr < 8 and nr == promo_rank and self.squares[nr * 8 + f] is None:
                    m = square_name(idx) + square_name(nr * 8 + f)
                    # Remove the non-promo version, add promo versions
                    moves = [x for x in moves if x != m]
                    for promo in "qrbn":
                        moves.append(m + promo)

            elif lower == 'n':
                for df, dr in ((1,2),(2,1),(2,-1),(1,-2),(-1,-2),(-2,-1),(-2,1),(-1,2)):
                    nf, nr = f + df, r + dr
                    if 0 <= nf < 8 and 0 <= nr < 8:
                        target = self.squares[nr * 8 + nf]
                        if target is None or target.isupper() != is_white:
                            moves.append(square_name(idx) + square_name(nr * 8 + nf))

            elif lower == 'k':
                for df in (-1,0,1):
                    for dr in (-1,0,1):
                        if df == 0 and dr == 0:
                            continue
                        nf, nr = f + df, r + dr
                        if 0 <= nf < 8 and 0 <= nr < 8:
                            target = self.squares[nr * 8 + nf]
                            if target is None or target.isupper() != is_white:
                                moves.append(square_name(idx) + square_name(nr * 8 + nf))
                # Castling
                if is_white and idx == 4:  # e1
                    if 'K' in self.castling and self.squares[7] == 'R' \
                       and self.squares[5] is None and self.squares[6] is None:
                        moves.append("e1g1")
                    if 'Q' in self.castling and self.squares[0] == 'R' \
                       and self.squares[1] is None and self.squares[2] is None \
                       and self.squares[3] is None:
                        moves.append("e1c1")
                elif not is_white and idx == 60:  # e8
                    if 'k' in self.castling and self.squares[63] == 'r' \
                       and self.squares[61] is None and self.squares[62] is None:
                        moves.append("e8g8")
                    if 'q' in self.castling and self.squares[56] == 'r' \
                       and self.squares[57] is None and self.squares[58] is None \
                       and self.squares[59] is None:
                        moves.append("e8c8")

            elif lower in "brq":
                dirs = []
                if lower in "bq":
                    dirs += [(1,1),(1,-1),(-1,1),(-1,-1)]
                if lower in "rq":
                    dirs += [(1,0),(-1,0),(0,1),(0,-1)]
                for df, dr in dirs:
                    nf, nr = f + df, r + dr
                    while 0 <= nf < 8 and 0 <= nr < 8:
                        target = self.squares[nr * 8 + nf]
                        if target is None:
                            moves.append(square_name(idx) + square_name(nr * 8 + nf))
                        elif target.isupper() != is_white:
                            moves.append(square_name(idx) + square_name(nr * 8 + nf))
                            break
                        else:
                            break
                        nf += df; nr += dr
        return moves

    def legal_moves(self, color=None):
        """Filter pseudo-legal moves to exclude those leaving king in check."""
        if color is None:
            color = self.turn
        result = []
        for m in self._pseudo_legal_moves(color):
            saved = self._clone()
            self._apply_move_uci(m)
            if not self.in_check(color):
                result.append(m)
            self._restore(saved)
        return result

    def _clone(self):
        b = Board.__new__(Board)
        b.squares = self.squares.copy()
        b.turn = self.turn
        b.castling = self.castling.copy()
        b.ep_square = self.ep_square
        b.halfmove = self.halfmove
        b.history = self.history.copy()
        return b

    def _restore(self, saved):
        self.squares = saved.squares
        self.turn = saved.turn
        self.castling = saved.castling
        self.ep_square = saved.ep_square
        self.halfmove = saved.halfmove
        self.history = saved.history

    def _apply_move_uci(self, uci):
        """Apply a UCI move to the board. Returns captured piece or None."""
        from_sq = parse_square(uci[0:2])
        to_sq = parse_square(uci[2:4])
        promo = uci[4] if len(uci) > 4 else None

        piece = self.squares[from_sq]
        captured = self.squares[to_sq]
        is_white = piece.isupper() if piece else True
        lower = piece.lower() if piece else ''

        # En passant capture
        if lower == 'p' and to_sq == self.ep_square and captured is None:
            cap_sq = to_sq - 8 if is_white else to_sq + 8
            captured = self.squares[cap_sq]
            self.squares[cap_sq] = None

        # Castling: move the rook too
        if lower == 'k' and abs(to_sq - from_sq) == 2:
            if to_sq > from_sq:  # kingside
                rook_from, rook_to = from_sq + 3, from_sq + 1
            else:  # queenside
                rook_from, rook_to = from_sq - 4, from_sq - 1
            self.squares[rook_to] = self.squares[rook_from]
            self.squares[rook_from] = None

        # Update castling rights
        if lower == 'k':
            self.castling.discard('K' if is_white else 'k')
            self.castling.discard('Q' if is_white else 'q')
        if from_sq == 0 or to_sq == 0:
            self.castling.discard('Q')
        if from_sq == 7 or to_sq == 7:
            self.castling.discard('K')
        if from_sq == 56 or to_sq == 56:
            self.castling.discard('q')
        if from_sq == 63 or to_sq == 63:
            self.castling.discard('k')

        # Move the piece
        self.squares[to_sq] = piece
        self.squares[from_sq] = None

        # Promotion
        if promo:
            self.squares[to_sq] = promo.upper() if is_white else promo

        # En passant target
        self.ep_square = None
        if lower == 'p' and abs(to_sq - from_sq) == 16:
            self.ep_square = (from_sq + to_sq) // 2

        # Halfmove clock
        if lower == 'p' or captured is not None:
            self.halfmove = 0
        else:
            self.halfmove += 1

        # Flip turn
        self.turn = 'b' if self.turn == 'w' else 'w'
        self._record_history()
        return captured

    def push_uci(self, uci):
        self._apply_move_uci(uci)

    def is_checkmate(self):
        return self.in_check() and len(self.legal_moves()) == 0

    def is_stalemate(self):
        return not self.in_check() and len(self.legal_moves()) == 0

    def is_insufficient_material(self):
        pieces = [p for p in self.squares if p is not None]
        # KvK
        if len(pieces) == 2:
            return True
        # K+minor v K
        if len(pieces) == 3:
            non_kings = [p for p in pieces if p.lower() != 'k']
            if len(non_kings) == 1 and non_kings[0].lower() in 'nb':
                return True
        # K+B v K+B (same color bishops)
        if len(pieces) == 4:
            bishops = [(i, p) for i, p in enumerate(self.squares)
                       if p is not None and p.lower() == 'b']
            if len(bishops) == 2:
                # Check if bishops are on same color squares
                colors = set((i % 8 + i // 8) % 2 for i, _ in bishops)
                if len(colors) == 1:
                    return True
        return False

    def is_fifty_move(self):
        return self.halfmove >= 100

    def is_threefold(self):
        key = self._position_key()
        return self.history.count(key) >= 3

    def result(self):
        """Return (result_string, reason) or None if game continues."""
        if self.is_checkmate():
            winner = 'b' if self.turn == 'w' else 'w'
            return ("0-1" if winner == 'b' else "1-0", "checkmate")
        if self.is_stalemate():
            return ("1/2-1/2", "stalemate")
        if self.is_insufficient_material():
            return ("1/2-1/2", "insufficient material")
        if self.is_fifty_move():
            return ("1/2-1/2", "50-move rule")
        if self.is_threefold():
            return ("1/2-1/2", "threefold repetition")
        return None

# ---------------------------------------------------------------------------
# UCI engine interface
# ---------------------------------------------------------------------------

class UCIEngine:
    def __init__(self, cmd, name):
        self.name = name
        self.proc = subprocess.Popen(
            cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL, text=True, bufsize=1)

    def send(self, cmd):
        try:
            self.proc.stdin.write(cmd + "\n")
            self.proc.stdin.flush()
        except BrokenPipeError:
            pass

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

# ---------------------------------------------------------------------------
# Game playing
# ---------------------------------------------------------------------------

def play_game(ada_cmd, sf_cmd, sf_elo, ada_white, max_moves=300):
    """Play one game. Returns (score, reason) where score is 1.0/0.5/0.0."""
    ada = UCIEngine(ada_cmd, "ada")
    sf = UCIEngine(sf_cmd, "sf")
    board = Board()
    moves = []

    try:
        ada.init()
        sf.init()
        sf.set_option("UCI_LimitStrength", "true")
        sf.set_option("UCI_Elo", str(sf_elo))
        sf.send("isready")
        sf.read_until("readyok")

        for move_num in range(max_moves):
            # Check for game end
            result = board.result()
            if result:
                res_str, reason = result
                if res_str == "1-0":
                    score = 1.0 if ada_white else 0.0
                elif res_str == "0-1":
                    score = 0.0 if ada_white else 1.0
                else:
                    score = 0.5
                return score, reason

            is_ada_turn = (board.turn == 'w') == ada_white
            engine = ada if is_ada_turn else sf

            engine.set_position(moves)
            go_cmd = "go movetime 500" if is_ada_turn else "go depth 10"
            move = engine.go(go_cmd)

            if move is None:
                # Engine returned 0000 — should be checkmate/stalemate
                # but board doesn't agree. Treat as loss for that engine.
                return (0.0 if is_ada_turn else 1.0), "engine returned 0000"

            # Validate and apply move
            legal = board.legal_moves()
            if move not in legal:
                return (0.0 if is_ada_turn else 1.0), f"illegal move: {move}"

            board.push_uci(move)
            moves.append(move)

        return 0.5, "move limit"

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

    ada_cmd = [args.ada_path, "--uci"]
    sf_cmd = ["env", "-i", "PATH=/usr/bin:/bin", args.sf_path]

    print(f"ada_chess vs Stockfish @ UCI_Elo {args.sf_elo}")
    print(f"Playing {args.games * 2} games (alternating colors)...\n")

    total = 0.0
    n = 0
    for i in range(args.games):
        for ada_white in (True, False):
            color = "white" if ada_white else "black"
            print(f"  Game {n+1} (ada as {color}): ", end="", flush=True)
            score, reason = play_game(ada_cmd, sf_cmd, args.sf_elo, ada_white)
            total += score
            n += 1
            result_str = {1.0: "WIN", 0.5: "DRAW", 0.0: "LOSS"}[score]
            print(f"{result_str} ({reason})")

    diff = elo_diff(total, n)
    pct = total / n * 100 if n > 0 else 0
    print(f"\nScore: {total}/{n} ({pct:.1f}%)")
    print(f"Elo difference: {diff:+.0f}")
    print(f"Estimated ada_chess Elo: ~{args.sf_elo + diff:.0f}")
    print(f"\nNote: Use --games 20+ for reliable estimates.")

if __name__ == "__main__":
    main()
