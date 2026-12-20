with Ada.Text_IO;
with Ada.Command_Line;
with Ada.Strings.Unbounded;
with Ada.Real_Time;
with Chess;
with Chess.Engine;
with Chess.Engine.Eval;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.FEN;
with Chess.Polyglot;
with Chess.UCI;
with Chess.Benchmark;
with Ui.Gui;
with Ui.Config;
with Interfaces;

procedure Ada_Chess is
   use Chess;
   use Chess.Engine;
   use Interfaces;

   Pos   : Position_Type;
   Moves : Move_Array;
   Count : Natural;

   -- Minimal en passant test:
   -- White: king a1, pawn e5. Black: king h8, pawn d7.
   -- White plays e5-e6 (not a double push). Then black plays d7-d5 (double push).
   -- Now white can capture en passant: e5xd6 e.p.
   -- perft from the position after d7-d5 should include the EP capture.
   procedure Test_En_Passant is
      P : Position_Type := Empty_Position (Player_A);
      M : Move_Type;
   begin
      -- Set up: white king a1, white pawn e5, black king h8, black pawn d7
      Set_Piece (P, (A, 1), WHT (King));
      Set_Piece (P, (E, 5), WHT (Pawn));
      Set_Piece (P, (H, 8), BLK (King));
      Set_Piece (P, (D, 7), BLK (Pawn));
      P.Side_To_Move := Player_A;
      P.Castling := No_Castling_Rights;
      P.En_Passant_Valid := False;

      -- White plays some waiting move (king a1-a2)
      M := Mk_Move ((A, 1), (A, 2));
      Apply_Move (P, M);
      -- Now black to move. Black plays d7-d5 (double push).
      M := Mk_Move ((D, 7), (D, 5));
      Apply_Move (P, M);
      -- Now white to move. En passant target should be d6.
      -- White pawn on e5 can capture en passant on d6.

      if P.En_Passant_Valid then
         Ada.Text_IO.Put_Line ("EP target set: "
           & File_Char (P.En_Passant_Target.File)
           & Rank_Type'Image (P.En_Passant_Target.Rank));
      else
         Ada.Text_IO.Put_Line ("EP target NOT set (BUG!)");
      end if;

      -- Count legal moves - should include exd6 e.p.
      Legal_Moves (P, Moves, Count);
      Ada.Text_IO.Put_Line ("Legal moves:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank));
      end loop;

      -- The EP capture e5xd6 should be in the list
      declare
         Found_EP : Boolean := False;
      begin
         for I in 0 .. Count - 1 loop
            if Moves (I).Source = (E, 5) and then Moves (I).Target = (D, 6) then
               Found_EP := True;
            end if;
         end loop;
         if Found_EP then
            Ada.Text_IO.Put_Line ("EP capture e5xd6 found: OK");
         else
            Ada.Text_IO.Put_Line ("EP capture e5xd6 NOT found (BUG!)");
         end if;
      end;
   end Test_En_Passant;

   -- Minimal promotion test:
   -- White: king a1, pawn a7. Black: king h8.
   -- White to move. Pawn can promote on a8 (4 moves) or capture on b8 (empty, can't).
   procedure Test_Promotion is
      P : Position_Type := Empty_Position (Player_A);
      N : Unsigned_64;
   begin
      Set_Piece (P, (A, 1), WHT (King));
      Set_Piece (P, (A, 7), WHT (Pawn));
      Set_Piece (P, (H, 8), BLK (King));
      P.Side_To_Move := Player_A;
      P.Castling := No_Castling_Rights;
      P.En_Passant_Valid := False;

      Legal_Moves (P, Moves, Count);
      Ada.Text_IO.Put_Line ("Promotion test - legal moves:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank)
           & " promo=" & Promotion_Type'Image (Moves (I).Promotion));
      end loop;

      -- Should have: 3 king moves (a1-a2, a1-b1, a1-b2) + 4 promotions (a7-a8=Q/R/B/N) = 7
      -- But wait: a8 promotion - is a8 empty? Yes. So 4 promotion moves.
      -- King on a1: can go to a2, b1, b2. But b2 is attacked by... nothing. So 3 king moves.
      -- Total: 7 moves.
      N := Perft (P, 1);
      Ada.Text_IO.Put_Line ("perft(1) =" & Unsigned_64'Image (N) & " (expect 7)");
   end Test_Promotion;

   procedure Test_Eval is
      Score : Integer;
   begin
      Pos := Start_Position;
      Score := Chess.Engine.Eval.Evaluate (Pos);
      Ada.Text_IO.Put_Line ("Eval startpos:" & Integer'Image (Score));
   end Test_Eval;

   procedure Test_Search is
      TT_Access : constant access Chess.Engine.Search.TT_Type :=
        new Chess.Engine.Search.TT_Type;
      M       : Move_Type;
      OK      : Boolean;
      S       : Integer;
      PV      : Move_Array;
      PV_Len  : Natural;
   begin
      Chess.Engine.Search.Init_TT (TT_Access.all);
      Pos := Start_Position;

      Ada.Text_IO.Put_Line ("Searching depth 3...");
      Chess.Engine.Search.Best_Move (TT_Access.all, Pos, 3, M, OK, S);
      if OK then
         Ada.Text_IO.Put_Line ("Score:" & Integer'Image (S));
         Ada.Text_IO.Put_Line ("Best move: "
           & File_Char (M.Source.File)
           & Rank_Type'Image (M.Source.Rank)
           & " -> "
           & File_Char (M.Target.File)
           & Rank_Type'Image (M.Target.Rank));

         -- Verify it's a legal move
         if Is_Legal_Move (Pos, M) then
            Ada.Text_IO.Put_Line ("Move is legal: OK");
         else
            Ada.Text_IO.Put_Line ("Move is legal: FAIL");
         end if;

         -- Extract PV
         Chess.Engine.Search.Extract_PV (TT_Access.all, Pos, 10, PV, PV_Len);
         Ada.Text_IO.Put_Line ("PV length:" & Natural'Image (PV_Len));
         for I in 0 .. PV_Len - 1 loop
            Ada.Text_IO.Put ("  "
              & File_Char (PV (I).Source.File)
              & Rank_Type'Image (PV (I).Source.Rank)
              & File_Char (PV (I).Target.File)
              & Rank_Type'Image (PV (I).Target.Rank));
         end loop;
         Ada.Text_IO.New_Line;
      else
         Ada.Text_IO.Put_Line ("No best move found (FAIL)");
      end if;
   end Test_Search;

   procedure Test_Parallel_Scaling is
      use type Ada.Real_Time.Time;
      use type Ada.Real_Time.Time_Span;
      M       : Move_Type;
      OK      : Boolean;
      D       : Natural;
      S       : Integer;
      Start_T : Ada.Real_Time.Time;
      Elapsed : Duration;
   begin
      Pos := Start_Position;
      -- Use a middlegame position for meaningful search.
      Chess.FEN.Parse
        ("r1bqkbnr/pppp1ppp/2n5/4p3/2B1P3/5N2/PPPP1PPP/RNBQK2R b KQkq - 3 3",
         Pos, OK);
      if not OK then
         Ada.Text_IO.Put_Line ("FEN parse failed");
         return;
      end if;

      Ada.Text_IO.Put_Line ("Parallel scaling test (depth 99, 2000ms time budget)");
      Ada.Text_IO.Put_Line ("Higher depth reached = better scaling");
      Ada.Text_IO.New_Line;

      for T in 1 .. 8 loop
         Start_T := Ada.Real_Time.Clock;
         Chess.Engine.Search.Best_Move_Parallel
           (Pos, 99, 2000, T, M, OK, D, S);
         Elapsed := Ada.Real_Time.To_Duration
           (Ada.Real_Time.Clock - Start_T);
         Ada.Text_IO.Put_Line
           ("Threads:" & Natural'Image (T) &
            "  Time:" & Duration'Image (Elapsed) & "s" &
            "  Depth:" & Natural'Image (D) &
            "  Score:" & Integer'Image (S) &
            "  OK:" & Boolean'Image (OK));
      end loop;
   end Test_Parallel_Scaling;

   procedure Test_Zobrist is
      H1, H2 : Unsigned_64;
   begin
      Pos := Start_Position;
      H1 := Chess.Engine.Zobrist.Hash (Pos);
      H2 := Chess.Engine.Zobrist.Hash (Pos);
      if H1 = H2 then
         Ada.Text_IO.Put_Line ("Zobrist deterministic: OK");
      else
         Ada.Text_IO.Put_Line ("Zobrist deterministic: FAIL");
      end if;
   end Test_Zobrist;

   procedure Test_Polyglot is
      Raw   : Unsigned_16;
      M     : Move_Type;
      OK    : Boolean;
      M2    : Move_Type;
      OK2   : Boolean;
   begin
      M := Mk_Move ((E, 2), (E, 4));
      Chess.Polyglot.Encode_Book_Move (M, Raw, OK);
      if OK then
         Chess.Polyglot.Decode_Book_Move (Raw, M2, OK2);
         if OK2 and then M2.Source = M.Source and then M2.Target = M.Target then
            Ada.Text_IO.Put_Line ("Polyglot roundtrip: OK");
         else
            Ada.Text_IO.Put_Line ("Polyglot roundtrip: FAIL");
         end if;
      end if;
   end Test_Polyglot;

   -- Scan all arguments for a flag and return its value.
   -- Returns an empty string if the flag is not present.
   function Find_Arg (Flag : String) return String is
   begin
      for I in 1 .. Ada.Command_Line.Argument_Count loop
         if Ada.Command_Line.Argument (I) = Flag
           and then I < Ada.Command_Line.Argument_Count
         then
            return Ada.Command_Line.Argument (I + 1);
         end if;
      end loop;
      return "";
   end Find_Arg;

   -- Apply custom paths from CLI flags to a config.
   procedure Apply_CLI_Paths (C : in out Ui.Config.Config_Type) is
      Book_Path : constant String := Find_Arg ("--book");
      UCI_Path  : constant String := Find_Arg ("--uci-engine");
      Elo_Str   : constant String := Find_Arg ("--uci-elo");
      Thr_Str   : constant String := Find_Arg ("--threads");
   begin
      if Book_Path'Length > 0 then
         C.Book_Path := Ada.Strings.Unbounded.To_Unbounded_String (Book_Path);
      end if;
      if UCI_Path'Length > 0 then
         C.UCI_Engine_Path :=
           Ada.Strings.Unbounded.To_Unbounded_String (UCI_Path);
      end if;
      if Elo_Str'Length > 0 then
         begin
            C.UCI_Elo := Natural'Value (Elo_Str);
         exception
            when Constraint_Error =>
               Ada.Text_IO.Put_Line
                 ("Invalid Elo value: " & Elo_Str & " (expected integer)");
         end;
      end if;
      if Thr_Str'Length > 0 then
         begin
            C.Search_Threads := Positive'Value (Thr_Str);
         exception
            when Constraint_Error =>
               Ada.Text_IO.Put_Line
                 ("Invalid threads value: " & Thr_Str & " (expected positive integer)");
         end;
      end if;
   end Apply_CLI_Paths;

begin
   Initialize;

   if Ada.Command_Line.Argument_Count >= 1
     and then (Ada.Command_Line.Argument (1) = "--help"
               or else Ada.Command_Line.Argument (1) = "-h")
   then
      Ada.Text_IO.Put_Line ("ada_chess - Ada chess engine with raylib GUI");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Usage: ada_chess [OPTION]");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Options:");
      Ada.Text_IO.Put_Line ("  (no args)       Launch GUI, human vs human");
      Ada.Text_IO.Put_Line ("  --gui           Launch GUI, human vs human");
      Ada.Text_IO.Put_Line ("  --gui-engine    Launch GUI, human vs engine (default strength)");
      Ada.Text_IO.Put_Line ("  --self-play     Launch GUI, engine vs engine");
      Ada.Text_IO.Put_Line ("  --level N       Launch GUI vs engine at strength N (1-10)");
      Ada.Text_IO.Put_Line ("  --book PATH     Use PATH as Polyglot opening book (fallback: books/openings.bin)");
      Ada.Text_IO.Put_Line ("  --uci-engine PATH  Path to external UCI engine (default: /usr/bin/stockfish)");
      Ada.Text_IO.Put_Line ("  --uci-elo N      Cap UCI engine strength at Elo N (e.g. 1500; 0 = full strength)");
      Ada.Text_IO.Put_Line ("  --engine-vs-uci PATH  Internal engine (Light) vs UCI engine at PATH (Dark)");
      Ada.Text_IO.Put_Line ("  --uci           Run as UCI engine (for external GUIs)");
      Ada.Text_IO.Put_Line ("  --perft N       Count leaf nodes at depth N from startpos");
      Ada.Text_IO.Put_Line ("  --benchmark N   Play N headless games (alternating colors)");
      Ada.Text_IO.Put_Line ("  --bench-depth D Search depth for internal engine (default 5)");
      Ada.Text_IO.Put_Line ("  --bench-time MS Time budget per move in ms (default 1000)");
      Ada.Text_IO.Put_Line ("  --bench-opponent PATH  UCI engine opponent (default: self-play)");
      Ada.Text_IO.Put_Line ("  --bench-elo N   Opponent Elo cap (default: full strength)");
      Ada.Text_IO.Put_Line ("  --threads N     Parallel search threads (default: 1)");
      Ada.Text_IO.Put_Line ("  --help, -h      Show this help");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("Strength levels (--level N):");
      Ada.Text_IO.Put_Line ("   1  depth 1,   50ms, no book   (beginner)");
      Ada.Text_IO.Put_Line ("   3  depth 2,  200ms, no book   (casual)");
      Ada.Text_IO.Put_Line ("   5  depth 3,  500ms, book      (club)");
      Ada.Text_IO.Put_Line ("   7  depth 5, 1000ms, book      (expert)");
      Ada.Text_IO.Put_Line ("  10  depth 99, 5000ms, book     (full strength)");
      Ada.Text_IO.New_Line;
      Ada.Text_IO.Put_Line ("GUI controls:");
      Ada.Text_IO.Put_Line ("  Click piece    Select / show legal targets");
      Ada.Text_IO.Put_Line ("  Click target   Make move");
      Ada.Text_IO.Put_Line ("  F              Flip board orientation");
      Ada.Text_IO.Put_Line ("  Ctrl+Z / BkSp  Undo last move");
      Ada.Text_IO.Put_Line ("  H              Show hint (best move arrow)");
      Ada.Text_IO.Put_Line ("  Right-drag     Draw analysis arrow (click w/o drag clears)");
      Ada.Text_IO.Put_Line ("  Ctrl+click     Draw arrow (source, then target)");
      Ada.Text_IO.Put_Line ("  Esc            Close dialog / clear arrows");
      Ada.Text_IO.Put_Line ("  Space          Pause/resume self-play");
      Ada.Text_IO.Put_Line ("  Menu bar       Game / View menus, Settings dialog");
      Ada.Text_IO.Put_Line ("  Game > New Game...  Pick opponent and side");
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--uci"
   then
      Chess.UCI.Run_UCI;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--gui"
   then
      declare
         C : Ui.Config.Config_Type := Ui.Config.Default_Config;
      begin
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      end;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--gui-engine"
   then
      declare
         C : Ui.Config.Config_Type := Ui.Config.Engine_Config;
      begin
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      end;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--self-play"
   then
      -- Engine vs engine at default strength; Space pauses.
      declare
         C : Ui.Config.Config_Type := Ui.Config.Engine_Config;
      begin
         C.Self_Play := True;
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      end;
   elsif Ada.Command_Line.Argument_Count >= 2
     and then Ada.Command_Line.Argument (1) = "--engine-vs-uci"
   then
      -- Internal engine (Light) vs external UCI engine (Dark).
      declare
         C : Ui.Config.Config_Type := Ui.Config.Engine_Config;
      begin
         C.Self_Play     := True;   -- both sides engine-controlled
         C.Engine_Vs_UCI := True;   -- but one side uses the UCI client
         C.UCI_Side      := Dark;   -- UCI plays Dark, internal plays Light
         C.UCI_Engine_Path := Ada.Strings.Unbounded.To_Unbounded_String
           (Ada.Command_Line.Argument (2));
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      end;
   elsif Ada.Command_Line.Argument_Count >= 2
     and then Ada.Command_Line.Argument (1) = "--level"
   then
      -- --level N: launch GUI vs engine at strength level N (1-10).
      declare
         Level : Positive;
         C     : Ui.Config.Config_Type;
      begin
         Level := Positive'Value (Ada.Command_Line.Argument (2));
         C := Ui.Config.Level_Config (Level);
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      exception
         when Constraint_Error =>
            Ada.Text_IO.Put_Line ("Invalid level. Usage: --level N (1-10)");
      end;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--test-ep"
   then
      Test_En_Passant;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--test-promo"
   then
      Test_Promotion;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--test-search"
   then
      Test_Search;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--bench-threads"
   then
      Test_Parallel_Scaling;
   elsif Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--test-modules"
   then
      Test_Eval;
      Test_Zobrist;
      Test_Polyglot;
   elsif Ada.Command_Line.Argument_Count >= 2
     and then Ada.Command_Line.Argument (1) = "--perft"
   then
      declare
         Depth : constant Natural :=
           Natural'Value (Ada.Command_Line.Argument (2));
         Nodes : Unsigned_64;
      begin
         Pos := Start_Position;
         Nodes := Perft (Pos, Depth);
         Ada.Text_IO.Put_Line ("perft(" & Natural'Image (Depth) & ") ="
                               & Unsigned_64'Image (Nodes));
      end;
   elsif Ada.Command_Line.Argument_Count >= 2
     and then Ada.Command_Line.Argument (1) = "--benchmark"
   then
      declare
         Games    : constant Positive :=
           Positive'Value (Ada.Command_Line.Argument (2));
         Depth_Str : constant String := Find_Arg ("--bench-depth");
         Time_Str  : constant String := Find_Arg ("--bench-time");
         Opp_Str   : constant String := Find_Arg ("--bench-opponent");
         Elo_Str   : constant String := Find_Arg ("--bench-elo");
         Book_Str  : constant String := Find_Arg ("--book");
         Thr_Str   : constant String := Find_Arg ("--threads");
         Depth     : Positive := 5;
         Time_MS   : Positive := 1000;
         Elo       : Natural := 0;
         Threads   : Positive := 1;
         Bench_Res : Chess.Benchmark.Benchmark_Result;
      begin
         if Depth_Str'Length > 0 then
            Depth := Positive'Value (Depth_Str);
         end if;
         if Time_Str'Length > 0 then
            Time_MS := Positive'Value (Time_Str);
         end if;
         if Elo_Str'Length > 0 then
            Elo := Natural'Value (Elo_Str);
         end if;
         if Thr_Str'Length > 0 then
            Threads := Positive'Value (Thr_Str);
         end if;

         Chess.Benchmark.Run
           (Games       => Games,
            Depth       => Depth,
            Time_MS     => Time_MS,
            Book_Path   => Book_Str,
            Book_Random => True,
            Opp_Path    => Opp_Str,
            Opp_Elo     => Elo,
            Opp_Depth   => Depth,
            Opp_Time_MS => Time_MS,
            Threads     => Threads,
            Result      => Bench_Res);

         Chess.Benchmark.Print_Result
           (Bench_Res, Games,
            (if Opp_Str'Length > 0 then Opp_Str else "self-play"));
      exception
         when Constraint_Error =>
            Ada.Text_IO.Put_Line ("Invalid benchmark arguments");
      end;
   else
      --  No arguments: launch the GUI (human vs human).
      declare
         C : Ui.Config.Config_Type := Ui.Config.Default_Config;
      begin
         Apply_CLI_Paths (C);
         Ui.Gui.Run_GUI (C);
      end;
   end if;
end Ada_Chess;
