------------------------------------------------------------------------------
-- Chess engine test suite body.
-- Ports key tests from Haskell test/*.hs with hardcoded expected values.
------------------------------------------------------------------------------

with AUnit.Assertions;  use AUnit.Assertions;
with Chess;
with Chess.Engine;
with Chess.Engine.Eval;
with Chess.Engine.Search;
with Chess.Engine.Zobrist;
with Chess.FEN;
with Chess.SAN;
with Chess.PGN;
with Chess.Polyglot;
with Interfaces;        use Interfaces;

package body Chess_Tests is

   use Chess;
   use Chess.Engine;

   ---------------------------------------------------------------------------
   -- Helpers
   ---------------------------------------------------------------------------

   procedure From_FEN (FEN : String; Pos : out Position_Type) is
      OK : Boolean;
   begin
      Chess.FEN.Parse (FEN, Pos, OK);
      Assert (OK, "FEN parse failed: " & FEN & " -- " & Chess.FEN.Last_Error);
   end From_FEN;

   ---------------------------------------------------------------------------
   -- Set_Up
   ---------------------------------------------------------------------------

   overriding procedure Set_Up (T : in out Test) is
      pragma Unreferenced (T);
   begin
      Initialize;
   end Set_Up;

   ---------------------------------------------------------------------------
   -- Test routines
   ---------------------------------------------------------------------------

   procedure Test_Square_Color (T : in out Test) is
      pragma Unreferenced (T);
   begin
      Assert (Square_Color ((A, 1)) = Dark, "A1 is dark");
      Assert (Square_Color ((H, 1)) = Light, "H1 is light");
      Assert (Square_Color ((A, 8)) = Light, "A8 is light");
      Assert (Square_Color ((H, 8)) = Dark, "H8 is dark");
      Assert (Square_Color ((B, 1)) = Light, "B1 is light");
      Assert (Square_Color ((C, 1)) = Dark, "C1 is dark");
      Assert (Square_Color ((A, 2)) = Light, "A2 is light");
      Assert (Square_Color ((A, 3)) = Dark, "A3 is dark");
   end Test_Square_Color;

   procedure Test_Flip_Color (T : in out Test) is
      pragma Unreferenced (T);
   begin
      Assert (Flip_Color (Light) = Dark, "flip Light = Dark");
      Assert (Flip_Color (Dark) = Light, "flip Dark = Light");
      Assert (Flip_Color (Flip_Color (Light)) = Light, "flip involution");
   end Test_Flip_Color;

   procedure Test_Square_Index (T : in out Test) is
      pragma Unreferenced (T);
   begin
      Assert (Square_Index ((A, 1)) = 0, "a1 = 0");
      Assert (Square_Index ((H, 1)) = 7, "h1 = 7");
      Assert (Square_Index ((A, 8)) = 56, "a8 = 56");
      Assert (Square_Index ((H, 8)) = 63, "h8 = 63");
      Assert (Square_Index ((E, 4)) = 28, "e4 = 28");
      Assert (Square_Index (Index_To_Square (0)) = 0, "roundtrip 0");
      Assert (Square_Index (Index_To_Square (63)) = 63, "roundtrip 63");
      Assert (Square_Index (Index_To_Square (28)) = 28, "roundtrip 28");
   end Test_Square_Index;

   procedure Test_Char_Piece (T : in out Test) is
      pragma Unreferenced (T);
      P   : Piece_Type;
      OK  : Boolean;
      C   : Character;
   begin
      Char_To_Piece ('P', P, OK);
      Assert (OK, "'P' parses");
      Assert (P.Color = Light, "'P' is Light");
      Assert (P.Kind = Pawn, "'P' is Pawn");

      Char_To_Piece ('k', P, OK);
      Assert (OK, "'k' parses");
      Assert (P.Color = Dark, "'k' is Dark");
      Assert (P.Kind = King, "'k' is King");

      C := Piece_To_Char (WHT (Queen));
      Assert (C = 'Q', "WHT Queen = 'Q'");
      C := Piece_To_Char (BLK (Knight));
      Assert (C = 'n', "BLK Knight = 'n'");
   end Test_Char_Piece;

   procedure Test_Perft_Startpos (T : in out Test) is
      pragma Unreferenced (T);
      Pos : constant Position_Type := Start_Position;
   begin
      Assert (Natural (Perft (Pos, 0)) = 1, "startpos perft(0) = 1");
      Assert (Natural (Perft (Pos, 1)) = 20, "startpos perft(1) = 20");
      Assert (Natural (Perft (Pos, 2)) = 400, "startpos perft(2) = 400");
      Assert (Natural (Perft (Pos, 3)) = 8902, "startpos perft(3) = 8902");
      Assert (Natural (Perft (Pos, 4)) = 197281, "startpos perft(4) = 197281");
   end Test_Perft_Startpos;

   procedure Test_Perft_Kiwipete (T : in out Test) is
      pragma Unreferenced (T);
      Pos : Position_Type;
   begin
      From_FEN ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", Pos);
      Assert (Natural (Perft (Pos, 1)) = 48, "kiwipete perft(1) = 48");
      Assert (Natural (Perft (Pos, 2)) = 2039, "kiwipete perft(2) = 2039");
      Assert (Natural (Perft (Pos, 3)) = 97862, "kiwipete perft(3) = 97862");
   end Test_Perft_Kiwipete;

   procedure Test_Perft_Pos3 (T : in out Test) is
      pragma Unreferenced (T);
      Pos : Position_Type;
   begin
      From_FEN ("8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1", Pos);
      Assert (Natural (Perft (Pos, 1)) = 14, "pos3 perft(1) = 14");
      Assert (Natural (Perft (Pos, 2)) = 191, "pos3 perft(2) = 191");
      Assert (Natural (Perft (Pos, 3)) = 2812, "pos3 perft(3) = 2812");
      Assert (Natural (Perft (Pos, 4)) = 43238, "pos3 perft(4) = 43238");
   end Test_Perft_Pos3;

   procedure Test_Perft_Pos4 (T : in out Test) is
      pragma Unreferenced (T);
      Pos : Position_Type;
   begin
      -- Position 4: tests promotions, castling rights, checks
      -- FEN: r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1
      From_FEN ("r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1", Pos);
      Assert (Natural (Perft (Pos, 1)) = 6, "pos4 perft(1) = 6");
      Assert (Natural (Perft (Pos, 2)) = 264, "pos4 perft(2) = 264");
      Assert (Natural (Perft (Pos, 3)) = 9467, "pos4 perft(3) = 9467");
   end Test_Perft_Pos4;

   procedure Test_FEN_Parse (T : in out Test) is
      pragma Unreferenced (T);
      Pos   : Position_Type;
      OK    : Boolean;
      Piece : Piece_Type;
      Found : Boolean;
   begin
      Chess.FEN.Parse ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1", Pos, OK);
      Assert (OK, "startpos FEN parses");

      Chess.FEN.Parse ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1", Pos, OK);
      Assert (OK, "kiwipete FEN parses");
      Get_Square (Pos, (E, 1), Piece, Found);
      Assert (Found and then Piece.Kind = King and then Piece.Color = Light,
              "kiwipete e1 = Light King");
      Get_Square (Pos, (E, 8), Piece, Found);
      Assert (Found and then Piece.Kind = King and then Piece.Color = Dark,
              "kiwipete e8 = Dark King");
      Assert (Pos.Side_To_Move = Player_A, "kiwipete side = Player_A");
      Assert (Pos.Castling.Light_Kingside, "kiwipete light kingside");
      Assert (Pos.Castling.Dark_Queenside, "kiwipete dark queenside");

      Chess.FEN.Parse ("8/8/8/8/8/8/8/8 w - - 0 1", Pos, OK);
      Assert (not OK, "FEN without kings rejected");

      Chess.FEN.Parse ("4K3/8/8/8/8/8/8/4K2k w - - 0 1", Pos, OK);
      Assert (not OK, "two white kings rejected");
   end Test_FEN_Parse;

   procedure Test_FEN_Roundtrip (T : in out Test) is
      pragma Unreferenced (T);
      Pos : Position_Type;
      OK  : Boolean;
   begin
      -- Startpos round-trip.
      Chess.FEN.Parse
        ("rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
         Pos, OK);
      Assert (OK, "roundtrip: startpos parses");
      declare
         S : constant String := Chess.FEN.Position_To_FEN (Pos);
      begin
         Assert
           (S = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1",
            "roundtrip: startpos FEN matches, got: " & S);
      end;

      -- Kiwipete round-trip.
      Chess.FEN.Parse
        ("r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
         Pos, OK);
      Assert (OK, "roundtrip: kiwipete parses");
      declare
         S : constant String := Chess.FEN.Position_To_FEN (Pos);
      begin
         Assert
           (S = "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1",
            "roundtrip: kiwipete FEN matches, got: " & S);
      end;
   end Test_FEN_Roundtrip;

   procedure Test_SAN (T : in out Test) is
      pragma Unreferenced (T);
      Pos : constant Position_Type := Start_Position;
      M   : Move_Type;
      OK  : Boolean;
      S   : String (1 .. Chess.SAN.Max_SAN_Len);
      Sq  : String (1 .. 2);
      Len : Natural;
   begin
      Sq := Chess.SAN.Square_To_String ((E, 4));
      Assert (Sq = "e4", "Square_To_String e4");
      Sq := Chess.SAN.Square_To_String ((A, 1));
      Assert (Sq = "a1", "Square_To_String a1");

      M := Mk_Move ((E, 2), (E, 4));
      Chess.SAN.Move_To_SAN (Pos, M, S);
      Len := S'Length;
      while Len > 0 and then S (Len) = ' ' loop Len := Len - 1; end loop;
      Assert (S (1 .. Len) = "e4", "Move_To_SAN e2e4 = e4");

      M := Mk_Move ((G, 1), (F, 3));
      Chess.SAN.Move_To_SAN (Pos, M, S);
      Len := S'Length;
      while Len > 0 and then S (Len) = ' ' loop Len := Len - 1; end loop;
      Assert (S (1 .. Len) = "Nf3", "Move_To_SAN g1f3 = Nf3");

      Chess.SAN.SAN_To_Move (Pos, "e4", M, OK);
      Assert (OK, "SAN_To_Move e4 succeeds");
      Assert (M.Source = (E, 2) and then M.Target = (E, 4), "SAN e4 = e2e4");

      Chess.SAN.SAN_To_Move (Pos, "Nf3", M, OK);
      Assert (OK, "SAN_To_Move Nf3 succeeds");
   end Test_SAN;

   procedure Test_Eval (T : in out Test) is
      pragma Unreferenced (T);
      Pos   : Position_Type;
      Score : Integer;
      Mob_C : Integer;
      Mob_K : Integer;
   begin
      Pos := Start_Position;
      Score := Chess.Engine.Eval.Evaluate (Pos);
      Assert (Score > -100 and then Score < 100, "startpos eval near zero");

      declare
         P2     : Position_Type := Start_Position;
         S1, S2 : Integer;
      begin
         S1 := Chess.Engine.Eval.Evaluate (P2);
         Clear_Square (P2, (A, 2));
         S2 := Chess.Engine.Eval.Evaluate (P2);
         Assert (S2 < S1, "removing pawn lowers eval");
      end;

      From_FEN ("4k3/8/8/8/3N4/8/8/4K3 w - - 0 1", Pos);
      Mob_C := Chess.Engine.Eval.Mobility_Score (Pos, Light);
      From_FEN ("4k3/8/8/8/8/8/8/N3K3 w - - 0 1", Pos);
      Mob_K := Chess.Engine.Eval.Mobility_Score (Pos, Light);
      Assert (Mob_C > Mob_K, "central knight outmobiles cornered");

      Assert (Chess.Engine.Eval.Piece_Value (Pawn) = 100, "pawn = 100");
      Assert (Chess.Engine.Eval.Piece_Value (Knight) = 300, "knight = 300");
      Assert (Chess.Engine.Eval.Piece_Value (Bishop) = 300, "bishop = 300");
      Assert (Chess.Engine.Eval.Piece_Value (Rook) = 500, "rook = 500");
      Assert (Chess.Engine.Eval.Piece_Value (Queen) = 900, "queen = 900");
      Assert (Chess.Engine.Eval.Piece_Value (King) = 0, "king = 0");

      -- Mate approach: in KQ vs K, eval should be higher when the
      -- losing king is pushed toward the corner and the kings are
      -- closer together.
      declare
         Corner   : Integer;
         Center   : Integer;
         Close    : Integer;
         Far      : Integer;
      begin
         -- Losing (dark) king in corner h8, winning king far away.
         From_FEN ("7k/8/8/8/8/8/6Q1/K7 w - - 0 1", Pos);
         Corner := Chess.Engine.Eval.Evaluate (Pos);

         -- Losing king centralized on e5, winning king far away.
         From_FEN ("8/8/8/4k3/8/8/6Q1/K7 w - - 0 1", Pos);
         Center := Chess.Engine.Eval.Evaluate (Pos);

         Assert (Corner > Center,
                 "mate approach: cornered king scores higher than central"
                 & Integer'Image (Corner) & " vs" & Integer'Image (Center));

         -- Kings close together, losing king on edge.
         From_FEN ("8/8/8/8/8/4k3/4Q3/4K3 w - - 0 1", Pos);
         Close := Chess.Engine.Eval.Evaluate (Pos);

         -- Kings far apart, losing king on same edge rank.
         From_FEN ("8/8/8/8/8/4k3/8/K3Q3 w - - 0 1", Pos);
         Far := Chess.Engine.Eval.Evaluate (Pos);

         Assert (Close > Far,
                 "mate approach: close kings score higher than far"
                 & Integer'Image (Close) & " vs" & Integer'Image (Far));
      end;
   end Test_Eval;

   procedure Test_Zobrist (T : in out Test) is
      pragma Unreferenced (T);
      Pos : constant Position_Type := Start_Position;
      H1  : Unsigned_64;
      H2  : Unsigned_64;
   begin
      H1 := Chess.Engine.Zobrist.Hash (Pos);
      H2 := Chess.Engine.Zobrist.Hash (Pos);
      Assert (H1 = H2, "zobrist deterministic");

      declare
         P2 : Position_Type := Start_Position;
      begin
         Apply_Move (P2, Mk_Move ((E, 2), (E, 4)));
         H2 := Chess.Engine.Zobrist.Hash (P2);
         Assert (H1 /= H2, "zobrist different after e4");
      end;

      declare
         PA, PB : Position_Type;
         HA, HB : Unsigned_64;
      begin
         PA := Start_Position;
         Apply_Move (PA, Mk_Move ((E, 2), (E, 4)));
         Apply_Move (PA, Mk_Move ((E, 7), (E, 5)));
         Apply_Move (PA, Mk_Move ((G, 1), (F, 3)));
         HA := Chess.Engine.Zobrist.Hash (PA);

         PB := Start_Position;
         Apply_Move (PB, Mk_Move ((G, 1), (F, 3)));
         Apply_Move (PB, Mk_Move ((E, 7), (E, 5)));
         Apply_Move (PB, Mk_Move ((E, 2), (E, 4)));
         HB := Chess.Engine.Zobrist.Hash (PB);

         Assert (HA = HB, "zobrist transposition same hash");
      end;
   end Test_Zobrist;

   procedure Test_Search (T : in out Test) is
      pragma Unreferenced (T);
      TT_Access : constant access Chess.Engine.Search.TT_Type :=
        new Chess.Engine.Search.TT_Type;
      Pos    : constant Position_Type := Start_Position;
      M      : Move_Type;
      OK     : Boolean;
      S      : Integer;
      PV     : Move_Array;
      PV_Len : Natural;
   begin
      Chess.Engine.Search.Init_TT (TT_Access.all);

      Chess.Engine.Search.Best_Move (TT_Access.all, Pos, 1, M, OK, S);
      Assert (OK, "search depth 1 finds move");
      Assert (Is_Legal_Move (Pos, M), "depth 1 move is legal");
      Assert (abs S < 200, "depth 1 score near zero from startpos");

      Chess.Engine.Search.Init_TT (TT_Access.all);
      Chess.Engine.Search.Best_Move (TT_Access.all, Pos, 3, M, OK, S);
      Assert (OK, "search depth 3 finds move");
      Assert (Is_Legal_Move (Pos, M), "depth 3 move is legal");

      Chess.Engine.Search.Extract_PV (TT_Access.all, Pos, 10, PV, PV_Len);
      Assert (PV_Len > 0, "PV extraction returns moves");
      Assert (PV_Len <= 10, "PV length within limit");
   end Test_Search;

   procedure Test_Draws (T : in out Test) is
      pragma Unreferenced (T);
      Pos : Position_Type;
      R   : Game_Result_Type;
   begin
      From_FEN ("4k3/8/8/8/8/8/8/4K3 w - - 0 1", Pos);
      Assert (Insufficient_Material (Pos), "KvK insufficient");
      R := Game_Result (Pos);
      Assert (R = Draw_Insufficient_Material, "KvK result");

      From_FEN ("4k3/8/8/8/8/8/8/2B1K3 w - - 0 1", Pos);
      Assert (Insufficient_Material (Pos), "K+BvK insufficient");

      From_FEN ("4k3/8/8/8/8/8/8/2N1K3 w - - 0 1", Pos);
      Assert (Insufficient_Material (Pos), "K+NvK insufficient");

      From_FEN ("4k3/8/8/8/8/8/8/2N1K1N1 w - - 0 1", Pos);
      Assert (not Insufficient_Material (Pos), "K+2NvK NOT insufficient");

      From_FEN ("4k3/8/8/8/8/8/8/2R1K3 w - - 0 1", Pos);
      Assert (not Insufficient_Material (Pos), "K+RvK NOT insufficient");

      From_FEN ("4k3/8/8/8/8/8/8/R3K2R w KQ - 100 80", Pos);
      R := Game_Result (Pos);
      Assert (R = Draw_50_Move, "100 halfmoves = 50-move draw");

      From_FEN ("7k/5Q2/6K1/8/8/8/8/8 b - - 0 1", Pos);
      R := Game_Result (Pos);
      Assert (R = Stalemate, "stalemate detected");

      From_FEN ("7k/6Q1/6K1/8/8/8/8/8 b - - 0 1", Pos);
      R := Game_Result (Pos);
      Assert (R = Checkmate_Light_Wins, "checkmate detected");
   end Test_Draws;

   procedure Test_PGN (T : in out Test) is
      pragma Unreferenced (T);
      Game : Chess.PGN.PGN_Game;
      OK   : Boolean;
      Pos  : Position_Type;
   begin
      Chess.PGN.Parse_PGN ("[Event ""Test""]" & ASCII.LF & ASCII.LF &
                            "1. e4 e5 2. Nf3 Nc6 3. Bb5 a6 1-0", Game, OK);
      Assert (OK, "simple PGN parses");
      Assert (Game.Move_Count = 6, "PGN has 6 moves");
      Assert (Game.Header_Count = 1, "PGN has 1 header");

      Chess.PGN.Parse_PGN ("1. e4 {best} e5 (1... c5) 2. Nf3 *", Game, OK);
      Assert (OK, "PGN with comments parses");
      Assert (Game.Move_Count = 3, "PGN comments: 3 moves");

      Chess.PGN.Parse_PGN ("1. e4 e5 2. Nf3 Nc6 *", Game, OK);
      Assert (OK, "replay PGN parses");
      Chess.PGN.Replay_PGN (Game, Pos, OK);
      Assert (OK, "PGN replay succeeds");
   end Test_PGN;

   procedure Test_Polyglot (T : in out Test) is
      pragma Unreferenced (T);
      M   : Move_Type;
      Raw : Unsigned_16;
      OK  : Boolean;
      M2  : Move_Type;
      OK2 : Boolean;
   begin
      M := Mk_Move ((E, 2), (E, 4));
      Chess.Polyglot.Encode_Book_Move (M, Raw, OK);
      Assert (OK, "Polyglot encode e2e4");
      Chess.Polyglot.Decode_Book_Move (Raw, M2, OK2);
      Assert (OK2, "Polyglot decode roundtrip");
      Assert (M2.Source = (E, 2) and then M2.Target = (E, 4),
              "roundtrip squares match");

      declare
         CRaw : constant Unsigned_16 :=
           Unsigned_16 (Square_Index ((H, 1)))
           or Shift_Left (Unsigned_16 (Square_Index ((E, 1))), 6);
         CM  : Move_Type;
         COK : Boolean;
      begin
         Chess.Polyglot.Decode_Book_Move (CRaw, CM, COK);
         Assert (COK, "castling decode succeeds");
         Assert (CM.Source = (E, 1) and then CM.Target = (G, 1),
                 "castling e1h1 normalized to e1g1");
      end;
   end Test_Polyglot;

end Chess_Tests;
