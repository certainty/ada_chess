with Ada.Text_IO;
with Ada.Command_Line;
with Chess;
with Chess.Engine;
with Chess.Engine.Eval;
with Chess.Engine.Zobrist;
with Chess.Polyglot;
with Interfaces;

procedure Ada_Chess is
   use Chess;
   use Chess.Engine;
   use Interfaces;

   Pos   : Position_Type;
   Moves : Move_Array;
   Count : Natural;

   procedure Test_Eval is
      Score : Integer;
   begin
      Pos := Start_Position;
      Score := Chess.Engine.Eval.Evaluate (Pos);
      Ada.Text_IO.Put_Line ("Eval startpos:" & Integer'Image (Score));

      -- After 1.e4, the position should be roughly equal (small bonus for white)
      declare
         P2 : Position_Type := Start_Position;
         M  : constant Move_Type := Mk_Move ((E, 2), (E, 4));
      begin
         Apply_Move (P2, M);
         Score := Chess.Engine.Eval.Evaluate (P2);
         Ada.Text_IO.Put_Line ("Eval after e4 (dark to move):" & Integer'Image (Score));
      end;

      -- Material test: remove a pawn, eval should shift
      declare
         P3 : Position_Type := Start_Position;
      begin
         Clear_Square (P3, (A, 2));  -- remove white a-pawn
         Score := Chess.Engine.Eval.Evaluate (P3);
         Ada.Text_IO.Put_Line ("Eval minus white a-pawn:" & Integer'Image (Score));
      end;
   end Test_Eval;

   procedure Test_Zobrist is
      H1, H2 : Unsigned_64;
   begin
      Pos := Start_Position;
      H1 := Chess.Engine.Zobrist.Hash (Pos);
      Ada.Text_IO.Put_Line ("Zobrist startpos:" & Unsigned_64'Image (H1));

      -- Same position should give same hash
      H2 := Chess.Engine.Zobrist.Hash (Pos);
      if H1 = H2 then
         Ada.Text_IO.Put_Line ("Zobrist deterministic: OK");
      else
         Ada.Text_IO.Put_Line ("Zobrist deterministic: FAIL");
      end if;

      -- Different position should give different hash
      declare
         P2 : Position_Type := Start_Position;
         M  : constant Move_Type := Mk_Move ((E, 2), (E, 4));
      begin
         Apply_Move (P2, M);
         H2 := Chess.Engine.Zobrist.Hash (P2);
         if H1 /= H2 then
            Ada.Text_IO.Put_Line ("Zobrist different pos: OK");
         else
            Ada.Text_IO.Put_Line ("Zobrist different pos: FAIL");
         end if;
      end;
   end Test_Zobrist;

   procedure Test_Polyglot is
      Raw   : Unsigned_16;
      M     : Move_Type;
      OK    : Boolean;
      M2    : Move_Type;
      Raw2  : Unsigned_16;
      OK2   : Boolean;
   begin
      -- Test encode/decode roundtrip: e2e4
      M := Mk_Move ((E, 2), (E, 4));
      Chess.Polyglot.Encode_Book_Move (M, Raw, OK);
      if OK then
         Ada.Text_IO.Put_Line ("Polyglot encode e2e4: OK raw=" & Unsigned_16'Image (Raw));
         Chess.Polyglot.Decode_Book_Move (Raw, M2, OK2);
         if OK2 and then M2.Source = M.Source and then M2.Target = M.Target then
            Ada.Text_IO.Put_Line ("Polyglot decode roundtrip: OK");
         else
            Ada.Text_IO.Put_Line ("Polyglot decode roundtrip: FAIL");
         end if;
      else
         Ada.Text_IO.Put_Line ("Polyglot encode e2e4: FAIL");
      end if;

      -- Test castling normalization: e1h1 should decode to e1g1
      -- Polyglot encodes castling as king captures own rook
      declare
         Castle_Raw : constant Unsigned_16 :=
           Unsigned_16 (Square_Index ((H, 1)))  -- to = h1
           or Shift_Left (Unsigned_16 (Square_Index ((E, 1))), 6);  -- from = e1
         CM : Move_Type;
         COK : Boolean;
      begin
         Chess.Polyglot.Decode_Book_Move (Castle_Raw, CM, COK);
         if COK and then CM.Source = (E, 1) and then CM.Target = (G, 1) then
            Ada.Text_IO.Put_Line ("Polyglot castling e1h1->e1g1: OK");
         else
            Ada.Text_IO.Put_Line ("Polyglot castling e1h1->e1g1: FAIL");
         end if;
      end;
   end Test_Polyglot;

begin
   Initialize;

   if Ada.Command_Line.Argument_Count >= 1
     and then Ada.Command_Line.Argument (1) = "--test-modules"
   then
      Test_Eval;
      Ada.Text_IO.New_Line;
      Test_Zobrist;
      Ada.Text_IO.New_Line;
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
   else
      Pos := Start_Position;
      Legal_Moves (Pos, Moves, Count);
      Ada.Text_IO.Put_Line ("Legal moves from start:" & Natural'Image (Count));
      for I in 0 .. Count - 1 loop
         Ada.Text_IO.Put_Line ("  "
           & File_Char (Moves (I).Source.File)
           & Rank_Type'Image (Moves (I).Source.Rank)
           & " -> "
           & File_Char (Moves (I).Target.File)
           & Rank_Type'Image (Moves (I).Target.Rank));
      end loop;
   end if;
end Ada_Chess;
