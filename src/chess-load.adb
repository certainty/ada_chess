------------------------------------------------------------------------------
-- Loading a playable position from a PGN file.
-- Ported from Haskell Chess/Load.hs.
------------------------------------------------------------------------------

with Chess.SAN;

package body Chess.Load
   with SPARK_Mode => On
is

   ---------------------------------------------------------------------------
   -- Game_Label
   ---------------------------------------------------------------------------

   procedure Game_Label
     (Game      : Chess.PGN.PGN_Game;
      Label     : out String;
      Label_Len : out Natural)
   is
      Event_Found : Boolean := False;
      White_Found : Boolean := False;
      Black_Found : Boolean := False;
      Event_Idx   : Natural := 0;
      White_Idx   : Natural := 0;
      Black_Idx   : Natural := 0;
      Pos         : Natural := 1;

      procedure Append_Str (S : String; S_Len : Natural) is
      begin
         for I in 1 .. S_Len loop
            if Pos <= Label'Length then
               Label (Pos) := S (S'First + I - 1);
               Pos := Pos + 1;
            end if;
         end loop;
      end Append_Str;

   begin
      Label := [others => ' '];
      Label_Len := 0;
      Pos := 1;

      -- Look for Event, White, Black headers.
      for I in 1 .. Game.Header_Count loop
         if Game.Headers (I).Name_Len = 5
           and then Game.Headers (I).Name (1 .. 5) = "Event"
         then
            Event_Found := True;
            Event_Idx := I;
         elsif Game.Headers (I).Name_Len = 5
           and then Game.Headers (I).Name (1 .. 5) = "White"
         then
            White_Found := True;
            White_Idx := I;
         elsif Game.Headers (I).Name_Len = 5
           and then Game.Headers (I).Name (1 .. 5) = "Black"
         then
            Black_Found := True;
            Black_Idx := I;
         end if;
      end loop;

      if Event_Found then
         Append_Str (Game.Headers (Event_Idx).Value,
                     Game.Headers (Event_Idx).Value_Len);
      elsif White_Found and then Black_Found then
         Append_Str (Game.Headers (White_Idx).Value,
                     Game.Headers (White_Idx).Value_Len);
         Append_Str (" vs ", 4);
         Append_Str (Game.Headers (Black_Idx).Value,
                     Game.Headers (Black_Idx).Value_Len);
      else
         Append_Str ("PGN game", 9);
      end if;

      Label_Len := Pos - 1;
   end Game_Label;

   ---------------------------------------------------------------------------
   -- Replay_To_Ply
   ---------------------------------------------------------------------------

   procedure Replay_To_Ply
     (Game       : Chess.PGN.PGN_Game;
      Target_Ply : Natural;
      Result     : out Loaded_Position;
      Success    : out Boolean)
   is
      P       : Position_Type;
      M       : Move_Type;
      OK      : Boolean;
      L       : Natural;
      Lab     : String (1 .. Max_Label_Len);
      Lab_Len : Natural;
   begin
      Result.Pos := Start_Position;
      Result.Move_History := [others => (others => ' ')];
      Result.History_Len := 0;
      Result.Ply := 0;
      Result.Game_Label := [others => ' '];
      Result.Label_Len := 0;
      Result.Valid := False;
      Success := False;

      P := Start_Position;
      Game_Label (Game, Lab, Lab_Len);

      for I in 1 .. Game.Move_Count loop
         exit when Result.Ply >= Target_Ply;

         -- Trim the space-padded stored SAN.
         L := Chess.PGN.Max_SAN_Len;
         while L > 0 and then Game.Moves (I) (L) = ' ' loop
            L := L - 1;
         end loop;
         if L = 0 then
            Result.Pos := P;
            Result.Game_Label := Lab;
            Result.Label_Len := Lab_Len;
            return;
         end if;

         Chess.SAN.SAN_To_Move (P, Game.Moves (I) (1 .. L), M, OK);
         if not OK then
            Result.Pos := P;
            Result.Game_Label := Lab;
            Result.Label_Len := Lab_Len;
            return;
         end if;

         Apply_Move (P, M);
         Result.Ply := Result.Ply + 1;
         if Result.History_Len < Chess.PGN.Max_Moves then
            Result.History_Len := Result.History_Len + 1;
            Result.Move_History (Result.History_Len) := Game.Moves (I);
         end if;
      end loop;

      Result.Pos := P;
      Result.Game_Label := Lab;
      Result.Label_Len := Lab_Len;
      Result.Valid := True;
      Success := True;
   end Replay_To_Ply;

end Chess.Load;
